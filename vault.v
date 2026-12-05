// Passwords in the desktop's keyring (libsecret), as Search keeps them in the
// macOS keychain. Only `passwords.json` (site and account name, never the
// password) is ours, so the lists can be drawn without unlocking anything.
module main

import json2

fn keep_password(h string, user string, pass string) bool {
	ok := C.search_keep(cs(h), cs(user), cs('Jñānadvāra: ${user} on ${h}'), cs(pass)) != 0
	if ok {
		mut list := load_accounts()
		if !list.any(it.host == h && it.user == user) {
			list << Account{h, user}
			save('passwords.json', list)
		}
	}
	return ok
}

fn lookup_password(h string, user string) ?string {
	p := C.search_lookup(cs(h), cs(user))
	if p == unsafe { nil } {
		return none
	}
	pass := vstr(p)
	C.secret_password_free(p)
	return pass
}

fn forget_password(h string, user string) {
	C.search_forget(cs(h), cs(user))
	save('passwords.json', load_accounts().filter(!(it.host == h && it.user == user)))
}

struct FormSaid {
	kind string
	user string
	pass string
}

// What the page's sign-in script says.
fn vault_message(id u64, text string) {
	m := json2.decode[FormSaid](text) or { return }
	t := tab(id) or { return }
	h := host(t.url)
	if h == '' || t.view == unsafe { nil } {
		return
	}
	match m.kind {
		'sent' {
			if !t.private {
				app.vault_pending = Pending{id, h, m.user, m.pass}
			}
		}
		'focus' {
			users := load_accounts().filter(it.host == h).map(it.user)
			run_js(t.view, 'window.__searchAccounts && window.__searchAccounts(${json2.encode(users)})',
				then_nothing, 0)
		}
		'fill' {
			pass := lookup_password(h, m.user) or { return }
			run_js(t.view, 'window.__searchFill && window.__searchFill(${json2.encode(m.user)}, ${json2.encode(pass)})',
				then_nothing, 0)
		}
		else {}
	}
}

// The page moved on after a sign-in was sent: that is when it is offered.
fn moved_on(id u64) {
	p := app.vault_pending
	if p.tab != id {
		return
	}
	app.vault_pending = Pending{}
	if saved := lookup_password(p.host, p.user) {
		if saved == p.pass {
			return
		}
	}
	who := if p.user == '' { 'this sign-in' } else { p.user }
	show_offer('Save the password for ${who} on ${p.host.trim_string_left('www.')}?', 'Save')
	app.save_offer = p
}

fn passwords_panel() {
	head := label('Passwords')
	add_class(head, 'head')
	pack(app.panel, head, false, 0)
	panel_list('Search passwords')
	hint := label('Kept in your desktop keyring. Jñānadvāra offers to save a sign-in once the page moves on.')
	add_class(hint, 'sub')
	C.gtk_label_set_line_wrap(hint, 1)
	pack(app.panel, hint, false, 0)
}

fn fill_passwords(text string) {
	low := text.to_lower()
	for acc in load_accounts() {
		if !'${acc.host} ${acc.user}'.to_lower().contains(low) {
			continue
		}
		r := C.gtk_list_box_row_new()
		b := hbox(6)
		pack(b, label('${acc.host.trim_string_left('www.')} · ${acc.user}'), true, 0)
		copy_button := flat_button('Copy Password')
		del := flat_button('Delete')
		for btn in [copy_button, del] {
			set_str(btn, c'host', acc.host)
			set_str(btn, c'user', acc.user)
			pack(b, btn, false, 0)
		}
		connect(copy_button, 'clicked', on_copy_password, unsafe { nil })
		connect(del, 'clicked', on_delete_password, unsafe { nil })
		C.gtk_container_add(r, b)
		C.gtk_container_add(app.panel_list, r)
	}
}

fn on_copy_password(b voidptr, _ voidptr) {
	pass := lookup_password(get_str(b, c'host'), get_str(b, c'user')) or { return }
	C.gtk_clipboard_set_text(clipboard(), cs(pass), -1)
	app.clip_pass = pass
	show_note('Copied. The clipboard forgets it in 30 seconds.')
	C.g_timeout_add_seconds(30, on_clipboard_forget, unsafe { nil })
}

fn on_clipboard_forget(_ voidptr) int {
	if take(C.gtk_clipboard_wait_for_text(clipboard())) == app.clip_pass {
		C.gtk_clipboard_set_text(clipboard(), c'', -1)
	}
	return 0
}

fn on_delete_password(b voidptr, _ voidptr) {
	forget_password(get_str(b, c'host'), get_str(b, c'user'))
	C.gtk_widget_destroy(row_of(b))
}
