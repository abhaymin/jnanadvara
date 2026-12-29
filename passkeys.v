// Passkeys kept in Bitwarden (SPEC.md › Password managers): shared/passkeys.js asks for a page, the core
// decides, makes and signs, and this puts its question to the person on a card of the browser's own.
module main

import json2
import rand

const passkeys_js = $embed_file('shared/passkeys.js').to_string()

@[heap]
struct PasskeyAsk {
	tab     u64
	n       u64 // the page's number for it
	kind    string
	url     string // the address the engine loaded the page from: what the passkey is for
	options json2.Any
mut:
	text     string
	password bool // the master password is wanted
	choices  [][]string // id, label
	fail     string = 'NotAllowedError' // what the page hears if the answer is no
	busy     bool = true
	say      string
}

// `https://host:port` of an address, small letters; '' if it has none.
fn page_origin(url string) string {
	if !url.contains('://') {
		return ''
	}
	place := url.all_after('://').split_any('/?#\\')[0].all_after_last('@')
	return if place == '' { '' } else { '${url.all_before('://')}://${place}'.to_lower() }
}

// A script that does nothing unless the page is really at `url`: the engine can say the address of a page
// that is still on its way, and what is said here is for that site alone. No page can change its `location`.
fn only_at(url string, js string) string {
	return 'if (location.origin === ${json2.encode(page_origin(url))}) { ${js} }'
}

// Whether the page in a tab now is one of `url`'s site: while a page is on its way the tab has its
// address already, and still the page before.
fn on_page(id u64, url string) bool {
	t := tab(id) or { return false }
	return page_origin(t.loaded) != '' && page_origin(t.loaded) == page_origin(url)
}

// Whether a tab's page can be seen: chosen, beside the chosen one, or in the peek.
fn in_front(id u64) bool {
	if app.peek != unsafe { nil } {
		return app.peek.id == id
	}
	return id in cur().shown()
}

// Answers the page, if it is still the page that asked.
fn passkey_reply(a &PasskeyAsk, said string) {
	if passkey_waiting(a) {
		app.passkey_waits.delete(a.tab.str())
	}
	if !on_page(a.tab, a.url) {
		return
	}
	run_js(view_of(a.tab), only_at(a.url, 'window.__searchPasskey && window.__searchPasskey(${a.n}, ${said})'),
		then_nothing, 0)
}

// Whether this is the request a page left for the list under its field.
fn passkey_waiting(a &PasskeyAsk) bool {
	w := app.passkey_waits[a.tab.str()] or { return false }
	return w.n == a.n
}

// Whether the list under a sign-in field has a passkey for the page in a tab. A locked vault may.
fn passkey_listed(id u64) bool {
	w := app.passkey_waits[id.str()] or { return false }
	if !on_page(id, w.url) || !core_available() {
		return false
	}
	own_vault_open(false)
	said := json2.decode[json2.Any](core_call(json2.Any({
		'op':      json2.Any('passkey_listed')
		'url':     json2.Any(w.url)
		'options': w.options
	}).json_str())) or { return false }
	return jbool(jat(said, 'yes')) or { false }
}

fn passkey_refuse(a &PasskeyAsk, name string) {
	why := if name == 'InvalidStateError' {
		'There is a passkey for this account already.'
	} else {
		'The request was not allowed.'
	}
	passkey_reply(a, json2.encode({
		'error': {
			'name':    name
			'message': why
		}
	}))
}

// Not now, Close, Escape: the page is told no, unless it only waits for one picked under its field.
fn passkey_decline() {
	a := app.passkey
	if a != unsafe { nil } {
		if !passkey_waiting(a) {
			passkey_refuse(a, a.fail)
		}
		passkey_end()
	}
}

fn passkey_end() {
	a := app.passkey
	app.passkey = unsafe { nil }
	passkey_soon()
	if a != unsafe { nil } && in_front(a.tab) && view_of(a.tab) != unsafe { nil } {
		C.gtk_widget_grab_focus(view_of(a.tab))
	}
}

// The page that asked is gone, and its question with it.
fn passkey_gone(id u64) {
	if app.passkey_code_tab == id {
		app.passkey_code = ''
	}
	app.passkey_waits.delete(id.str())
	if app.passkey != unsafe { nil } && app.passkey.tab == id {
		passkey_end()
	}
}

fn on_passkey(_ voidptr, result voidptr, data voidptr) {
	passkey_message(num(data), said(result))
}

// What a page's passkey script says. It is the page's own word, so only a question and never a fact.
fn passkey_message(id u64, text string) {
	m := json2.decode[json2.Any](text) or { return }
	kind, n := jstr(jat(m, 'kind')), u64(jat(m, 'id').i64())
	// Which of the page's frames spoke isn't known, so the top one is asked: only it hears the code,
	// and only if it is where the engine says.
	if kind == 'hello' {
		app.passkey_code, app.passkey_code_tab, app.passkey_code_url = rand.uuid_v4(), id, (tab(id) or { return }).loaded
		if view_of(id) != unsafe { nil } {
			run_js(view_of(id), only_at(app.passkey_code_url, "window.__searchPasskey && window.__searchPasskey(${n}, { send: '${app.passkey_code}' })"),
				then_nothing, 0)
		}
		return
	}
	if kind == 'cancel' {
		if w := app.passkey_waits[id.str()] {
			if w.n == n {
				app.passkey_waits.delete(id.str())
			}
		}
		// Once it is being saved it is done; the page just hears no more of it.
		if app.passkey != unsafe { nil } && app.passkey.tab == id && app.passkey.n == n {
			passkey_end()
		}
		return
	}
	if app.passkey_code == '' || app.passkey_code_tab != id || jstr(jat(m, 'code')) != app.passkey_code {
		return
	}
	app.passkey_code = ''
	a := &PasskeyAsk{
		tab:     id
		n:       n
		kind:    kind
		url:     app.passkey_code_url
		options: jat(m, 'options')
	}
	if kind == 'get' && jbool(jat(m, 'list')) or { false } {
		app.passkey_waits[id.str()] = a
		return
	}
	passkey_put(a)
}

// Puts a page's request to the person.
fn passkey_put(a &PasskeyAsk) {
	id := a.tab
	// Only a page in front asks, and not while another's is being answered.
	if !in_front(id) || keeper() == 'extension' || (app.passkey != unsafe { nil } && app.passkey.busy) {
		passkey_refuse(a, 'NotAllowedError')
		return
	}
	passkey_decline()
	app.passkey = &PasskeyAsk{
		tab:     a.tab
		n:       a.n
		kind:    a.kind
		url:     a.url
		options: a.options
	}
	passkey_look()
}

fn passkey_opened() {
	if keeps_key() {
		passkey_keep_key()
	}
}

fn keeps_key() bool {
	return !app.settings.passkey_password || app.settings.vault_stay_open
}

// Where passkeys work without the master password, or the vault stays open over a restart, the open vault's key goes to the system's keyring;
// where they don't (or nobody is signed in), it is taken out of there.
fn passkey_keep_key() {
	wanted := (app.settings.vault_stay_open && uses_bitwarden()) || (!app.settings.passkey_password && keeper() == 'bitwarden')
	if !wanted || !bw_status().bw_connected {
		C.search_forget(c'bitwarden', c'vault key')
		return
	}
	key := jstr(jat(json2.decode[json2.Any](core_call('{"op":"bw_key"}')) or { json2.null }, 'key'))
	if key != '' {
		C.search_keep(c'bitwarden', c'vault key', c'Jñānadvāra: Bitwarden vault key, for passkeys', cs(key))
	}
}

fn passkey_req(a &PasskeyAsk, op string, choice string) string {
	free := !app.settings.passkey_password
	return json2.Any({
		'free':    json2.Any(free)
		'key':     if free { lookup_password('bitwarden', 'vault key') or { '' } } else { '' }
		'op':      op
		'kind':    a.kind
		'url':     a.url
		'options': a.options
		'choice':  choice
	}).json_str()
}

// A core call for the question in front; `then` only if it is still in front.
fn passkey_do(req string, then fn (m json2.Any)) {
	mut a := app.passkey
	a.busy = true
	passkey_soon()
	core_do(req, fn [a, then] (out string, fail string) {
		if voidptr(app.passkey) != voidptr(a) {
			return
		}
		app.passkey.busy = false
		if fail != '' {
			say_fail(fail)
			passkey_decline()
			return
		}
		then(json2.decode[json2.Any](out) or { json2.Any(map[string]json2.Any{}) })
		passkey_soon()
	})
}

// Finds out what to put to the person, and shows it.
fn passkey_look() {
	own_vault_open(true)
	passkey_do(passkey_req(app.passkey, 'passkey_ask', ''), fn (m json2.Any) {
		mut a := app.passkey
		if jstr(jat(m, 'text')) == '' {
			// An object is for the page; anything else is a core too old to know passkeys.
			name := jstr(jat(jat(m, 'error'), 'name'))
			if name == '' {
				say_fail('missing')
				passkey_refuse(a, 'NotAllowedError')
			} else {
				passkey_reply(a, m.json_str())
			}
			passkey_end()
			return
		}
		with := jat(m, 'with')
		a.text = fill(jstr(jat(m, 'text')), {'site': jstr(jat(with, 'site')), 'who': jstr(jat(with, 'who'))})
		a.password = jbool(jat(m, 'password')) or { false }
		a.fail = jstr(jat(m, 'fail'))
		a.choices = jarr(jat(m, 'choices')).map([jstr(jat(it, 'id')), jstr(jat(it, 'label'))])
	})
}

fn on_passkey_no(_ voidptr, _ voidptr) {
	passkey_decline()
}

fn on_passkey_yes(b voidptr, _ voidptr) {
	mut a := app.passkey
	if a == unsafe { nil } || a.busy {
		return
	}
	if a.password {
		e := C.search_named(app.passkey_card, c'passkey-password')
		typed := entry_text(e).clone()
		C.gtk_entry_set_text(e, c'')
		a.say = tr('Checking…')
		target_keeper := if keeper() == 'bitwarden' { 'bitwarden' } else { 'self' }
		passkey_do(json2.encode({
			'op':       'vault_unlock'
			'keeper':   target_keeper
			'password': typed
		}), fn [target_keeper] (m json2.Any) {
			mut a := app.passkey
			why := jstr(jat(m, 'error'))
			keeper_label := if target_keeper == 'bitwarden' { 'Bitwarden' } else { 'Vault' }
			a.say = if why == '' { '' } else { '${keeper_label}: ${why}' }
			if why == '' {
				passkey_opened()
				passkey_look()
			}
		})
		return
	}
	passkey_do(passkey_req(a, 'passkey_answer', get_str(b, c'choice')), fn (m json2.Any) {
		a := app.passkey
		keeper_label := if keeper() == 'bitwarden' { 'Bitwarden' } else { 'Vault' }
		if jat(m, 'ok') is map[string]json2.Any {
			passkey_reply(a, m.json_str())
			passkey_end()
			if a.kind == 'create' {
				show_note(fill('Saved to {name}', {'name': keeper_label}))
			}
			return
		}
		why := jstr(jat(jat(m, 'error'), 'message'))
		if why == 'locked' {
			passkey_look()
			return
		}
		name := jstr(jat(jat(m, 'error'), 'name'))
		passkey_refuse(a, if name == '' { 'NotAllowedError' } else { name })
		passkey_end()
		show_note('${keeper_label}: ${why}')
	})
}

// Drawn again once the click that changed it is over.
fn passkey_soon() {
	C.g_idle_add(on_passkey_draw, unsafe { nil })
}

fn on_passkey_draw(_ voidptr) int {
	card := app.passkey_card
	a := app.passkey
	if a == unsafe { nil } || a.text == '' || !in_front(a.tab) {
		C.gtk_widget_hide(card)
		return 0
	}
	clear(card)
	l := label(a.text)
	C.gtk_label_set_line_wrap(l, 1)
	C.gtk_label_set_max_width_chars(l, 46)
	pack(card, l, false, 0)
	mut box := unsafe { nil }
	if a.password {
		box = secret_entry('passkey-password', 'Master password', on_passkey_yes)
		pack(card, box, false, 0)
	}
	if a.say != '' {
		s := label(a.say)
		C.gtk_label_set_line_wrap(s, 1)
		C.gtk_label_set_max_width_chars(s, 46)
		pack(card, s, false, 0)
	}
	// Several accounts: one under the other, and scrolled if they are very many.
	row := if a.choices.len > 1 { vbox(6) } else { hbox(6) }
	for c in a.choices {
		b := C.gtk_button_new_with_label(cs(tr(c[1])))
		part_name(b, 'button ${c[1]}')
		set_str(b, c'choice', c[0])
		connect(b, 'clicked', on_passkey_yes, unsafe { nil })
		pack(row, b, false, 0)
	}
	if a.choices.len > 5 {
		s := scrolled(row)
		C.gtk_widget_set_size_request(s, -1, 180)
		pack(card, s, false, 0)
	} else {
		pack(card, row, false, 0)
	}
	says_no := if a.choices.len == 0 { 'Close' } else { 'Not now' }
	no := C.gtk_button_new_with_label(cs(tr(says_no)))
	part_name(no, 'button ${says_no}')
	connect(no, 'clicked', on_passkey_no, unsafe { nil })
	pack(if a.choices.len > 1 { card } else { row }, no, false, 0)
	C.gtk_widget_set_halign(row, if a.choices.len > 1 { C.GTK_ALIGN_FILL } else { C.GTK_ALIGN_END })
	reveal(card)
	if box != unsafe { nil } {
		C.gtk_widget_grab_focus(box)
	}
	return 0
}
