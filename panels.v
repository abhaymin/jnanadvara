// The cards over the page: history, bookmarks, downloads, passwords, what is
// hidden here. Also the settings themselves, find, split view and downloads.
module main

import os
import time
import x.json2

fn close_panel() {
	was_open := visible(app.panel)
	C.gtk_widget_hide(app.panel)
	if was_open && blank_in_front() {
		field_open(.address)
	}
}

fn on_close_panel(_ voidptr, _ voidptr) {
	close_panel()
}

fn panel_head(title string) {
	line := hbox(6)
	l := label(tr(title))
	add_class(l, 'head')
	pack(line, l, true, 0)
	x := icon_button('close', 14, 'peekx')
	connect(x, 'clicked', on_close_panel, unsafe { nil })
	pack(line, x, false, 0)
	pack(app.panel, line, false, 0)
}

// A searchable list; fill_list draws its rows for what is typed.
fn panel_list(hint string) {
	entry := C.gtk_entry_new()
	C.gtk_entry_set_placeholder_text(entry, cs(tr(hint)))
	pack(app.panel, entry, false, 0)
	lb := C.gtk_list_box_new()
	add_class(lb, 'list')
	C.gtk_list_box_set_selection_mode(lb, C.GTK_SELECTION_NONE)
	pack(app.panel, scrolled(lb), true, 0)
	app.panel_list = lb
	connect(entry, 'changed', on_list_search, unsafe { nil })
	connect(lb, 'row-activated', on_list_row, unsafe { nil })
	fill_list('')
	C.gtk_widget_grab_focus(entry)
}

fn on_list_search(e voidptr, _ voidptr) {
	clear(app.panel_list)
	fill_list(entry_text(e))
	C.gtk_widget_show_all(app.panel_list)
}

fn on_list_row(_ voidptr, row voidptr, _ voidptr) {
	match app.panel_open {
		'history', 'bookmarks' { go_to(get_str(row, c'url')) }
		'downloads' {
			path := get_str(row, c'path')
			if app.download_scans[path] !in ['Scanning', 'Detection reported'] && direct_download(path) && os.is_file(path) && !os.is_link(path)
				&& app.downloads.any(it.done && it.path == path) {
				launch(path)
			} else {
				show_note('Direct open blocked. Review this download in its folder.')
			}
		}
		else {}
	}
}

fn fill_list(text string) {
	match app.panel_open {
		'history' { fill_history(text) }
		'bookmarks' { fill_bookmarks(text) }
		'downloads' { fill_downloads(text) }
		'hidden' { fill_hidden(text) }
		'passwords' { fill_passwords(text) }
		else {}
	}
}

fn list_line(title string, sub string, buttons []voidptr) voidptr {
	r := C.gtk_list_box_row_new()
	b := hbox(6)
	words := vbox(0)
	t := label(title)
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_END)
	pack(words, t, false, 0)
	if sub != '' {
		s := label(sub)
		add_class(s, 'sub')
		C.gtk_label_set_ellipsize(s, C.PANGO_ELLIPSIZE_MIDDLE)
		pack(words, s, false, 0)
	}
	pack(b, words, true, 0)
	for btn in buttons {
		add_class(btn, 'flat')
		C.gtk_widget_set_valign(btn, C.GTK_ALIGN_CENTER)
		pack(b, btn, false, 0)
	}
	C.gtk_container_add(r, b)
	C.gtk_container_add(app.panel_list, r)
	return r
}

// The list row a button sits in.
fn row_of(w voidptr) voidptr {
	return C.gtk_widget_get_ancestor(w, C.gtk_list_box_row_get_type())
}

// Every typed word somewhere in `hay`, ignoring case.
fn matches(words string, hay string) bool {
	low := hay.to_lower()
	return words.fields().all(low.contains(it.to_lower()))
}

fn go_to(url string) {
	close_panel()
	here := active_id()
	blank := (tab(here) or { &Tab{} }).url == ''
	load_tab(if blank { here } else { new_tab('', false, 0) }, url)
}

fn ago(at u64) string {
	t := now()
	s := if t > at { t - at } else { 0 }
	return if s < 60 {
		tr('just now')
	} else if s < 3600 {
		fill('{n} min ago', {'n': (s / 60).str()})
	} else if s < 86400 {
		fill('{n} h ago', {'n': (s / 3600).str()})
	} else {
		fill('{n} days ago', {'n': (s / 86400).str()})
	}
}

fn open_panel(which string) {
	if which == 'ai' && app.settings.ai_docked {
		C.gtk_widget_hide(app.panel)
		app.ai_dock_open = !app.ai_dock_open
		if app.ai_dock_open {
			C.gtk_widget_hide(app.field)
			sync_split_blank_prompts()
			clear(app.ai_dock)
			build_ai_ui(app.ai_dock, true)
			reveal(app.ai_dock)
		} else {
			C.gtk_widget_hide(app.ai_dock)
			if blank_in_front() {
				field_open(.address)
			}
		}
		return
	}
	if visible(app.panel) && app.panel_open == which {
		close_panel()
		return
	}
	app.panel_open = which
	C.gtk_widget_hide(app.field)
	sync_split_blank_prompts()
	clear(app.panel)
	match which {
		'history' { history_panel() }
		'bookmarks' { bookmarks_panel() }
		'downloads' { downloads_panel() }
		'passwords' { passwords_panel() }
		'hidden' { hidden_panel() }
		'ai' { ai_panel() }
		else { return }
	}
	reveal(app.panel)
}

fn history_panel() {
	panel_head('History')
	panel_list('Search history')
	clear_button := flat_button('Clear History')
	C.gtk_widget_set_halign(clear_button, C.GTK_ALIGN_START)
	connect(clear_button, 'clicked', on_clear_history, unsafe { nil })
	pack(app.panel, clear_button, false, 0)
}

fn fill_history(text string) {
	for v in app.history.filter(matches(text, '${it.title} ${it.url}'))#[..300] {
		r := list_line(if v.title == '' { v.url } else { v.title }, '${bare(v.url)} · ${ago(v.last)}',
			[])
		set_str(r, c'url', v.url)
	}
}

fn on_clear_history(_ voidptr, _ voidptr) {
	app.history.clear()
	app.closed.clear()
	save_now()
	close_panel()
	show_note('History cleared')
}

fn bookmarks_panel() {
	panel_head('Bookmarks')
	panel_list('Search bookmarks')
	imports := hbox(6)
	for name, marks in chrome_bookmarks() {
		if marks.len == 0 {
			continue
		}
		b := flat_button(fill('Bring in from {name} ({n})', {'name': name, 'n': marks.len.str()}))
		set_str(b, c'name', name)
		connect(b, 'clicked', on_import, unsafe { nil })
		pack(imports, b, false, 0)
	}
	pack(app.panel, imports, false, 0)
}

fn fill_bookmarks(text string) {
	for m in app.bookmarks.filter(matches(text, '${it.title} ${it.url} ${it.folder}')) {
		del := C.gtk_button_new_with_label(cs(tr('Delete')))
		sub := if m.folder == '' { bare(m.url) } else { '${m.folder} · ${bare(m.url)}' }
		r := list_line(if m.title == '' { m.url } else { m.title }, sub, [del])
		set_str(r, c'url', m.url)
		set_str(del, c'url', m.url)
		connect(del, 'clicked', on_bookmark_delete, unsafe { nil })
	}
}

fn on_bookmark_delete(b voidptr, _ voidptr) {
	url := get_str(b, c'url')
	app.bookmarks = app.bookmarks.filter(it.url != url)
	save_soon()
	C.gtk_widget_destroy(row_of(b))
}

fn on_import(b voidptr, _ voidptr) {
	name := get_str(b, c'name')
	marks := chrome_bookmarks()[name] or { return }
	mut added := 0
	for m in marks {
		if !app.bookmarks.any(it.url == m.url) {
			app.bookmarks << Bookmark{
				url:    m.url
				title:  m.title
				folder: if m.folder == '' { name } else { '${name}/${m.folder}' }
			}
			added++
		}
	}
	save_soon()
	close_panel()
	show_note(fill('Brought in {n} bookmarks from {name}', {'n': added.str(), 'name': name}))
}

fn toggle_bookmark(id u64) {
	t := tab(id) or { return }
	if t.url == '' {
		return
	}
	added := !app.bookmarks.any(it.url == t.url)
	if added {
		app.bookmarks << Bookmark{
			url:   t.url
			title: t.title
		}
	} else {
		app.bookmarks = app.bookmarks.filter(it.url != t.url)
	}
	save_soon()
	show_note(if added { 'Bookmarked' } else { 'Bookmark removed' })
}

fn downloads_panel() {
	panel_head('Downloads')
	acts := hbox(6)
	open_dir := icon_flat_button('Open folder', 'folder')
	connect(open_dir, 'clicked', on_dl_open_folder, unsafe { nil })
	pack(acts, open_dir, false, 0)
	if app.downloads.any(it.done) {
		clr := icon_flat_button('Clear completed', 'trash')
		connect(clr, 'clicked', on_dl_clear_done, unsafe { nil })
		pack(acts, clr, false, 0)
	}
	pack(app.panel, acts, false, 0)
	panel_list('Search downloads')
	if !app.downloads.any(it.done) {
		return
	}
	clear_button := flat_button('Clear finished')
	C.gtk_widget_set_halign(clear_button, C.GTK_ALIGN_START)
	connect(clear_button, 'clicked', on_clear_finished_downloads, unsafe { nil })
	pack(app.panel, clear_button, false, 0)
}

fn on_clear_finished_downloads(_ voidptr, _ voidptr) {
	app.downloads = unfinished_downloads(app.downloads)
	save_now()
	close_panel()
}

fn on_dl_door(_ voidptr, _ voidptr) {
	open_panel('downloads')
}

fn on_pw_door(_ voidptr, _ voidptr) {
	open_panel('passwords')
}

fn on_dl_open_folder(_ voidptr, _ voidptr) {
	dl := os.join_path(os.home_dir(), 'Downloads')
	launch(dl)
}

fn on_dl_clear_done(_ voidptr, _ voidptr) {
	app.downloads = app.downloads.filter(!it.done)
	save_soon()
	if app.panel_list != unsafe { nil } {
		fill_list('')
	}
}

fn on_dl_copy_link(b voidptr, _ voidptr) {
	url := get_str(b, c'url')
	if url == '' {
		return
	}
	C.gtk_clipboard_set_text(clipboard(), cs(url), -1)
	show_note(tr('Copied'))
}

fn on_dl_remove(b voidptr, _ voidptr) {
	p := get_str(b, c'path')
	app.downloads = app.downloads.filter(it.path != p)
	save_soon()
	C.gtk_widget_destroy(row_of(b))
}

fn icon_flat_button(text string, icon_name string) voidptr {
	b := C.gtk_button_new()
	C.gtk_button_set_relief(b, C.GTK_RELIEF_NONE)
	box := hbox(5)
	pack(box, drawn(icon_name, 13), false, 0)
	pack(box, label(tr(text)), false, 0)
	C.gtk_container_add(b, box)
	return b
}

fn fill_downloads(text string) {
	for d in app.downloads.reverse().filter(matches(text, it.path)) {
		show := icon_flat_button('Show in Folder', 'folder')
		r := C.gtk_list_box_row_new()
		b := hbox(6)
		pack(b, drawn(if d.done { 'check' } else { 'alert' }, 14), false, 0)
		col := vbox(1)
		t := label(os.file_name(d.path))
		C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_END)
		pack(col, t, false, 0)
		status := if d.path in app.download_scans {
			app.download_scans[d.path]
		} else if !d.done {
			tr('Stopped')
		} else if !direct_download(d.path) {
			'Review in folder'
		} else {
			tr('Done')
		}
		sub := label('${status} · ${host(d.url)}')
		C.gtk_label_set_ellipsize(sub, C.PANGO_ELLIPSIZE_MIDDLE)
		add_class(sub, 'sub')
		pack(col, sub, false, 0)
		pack(b, col, true, 0)
		if d.done && os.is_file('/usr/bin/clamscan') {
			scan := C.gtk_button_new_with_label(cs('Scan locally'))
			set_str(scan, c'path', d.path)
			connect(scan, 'clicked', on_local_scan, unsafe { nil })
			pack(b, scan, false, 0)
		}
		if can_report(d.path) {
			check := C.gtk_button_new_with_label(cs('Send SHA-256 to VirusTotal'))
			set_str(check, c'path', d.path)
			connect(check, 'clicked', on_report_download, unsafe { nil })
			pack(b, check, false, 0)
		}
		if d.url != '' {
			cp := icon_flat_button('Copy link', 'copy')
			set_str(cp, c'url', d.url)
			connect(cp, 'clicked', on_dl_copy_link, unsafe { nil })
			pack(b, cp, false, 0)
		}
		pack(b, show, false, 0)
		rm := icon_flat_button('Remove from list', 'trash')
		set_str(rm, c'path', d.path)
		connect(rm, 'clicked', on_dl_remove, unsafe { nil })
		pack(b, rm, false, 0)
		C.gtk_container_add(r, b)
		C.gtk_container_add(app.panel_list, r)
		set_str(r, c'path', d.path)
		set_str(show, c'path', os.dir(d.path))
		connect(show, 'clicked', on_show_folder, unsafe { nil })
	}
}

fn on_show_folder(b voidptr, _ voidptr) {
	launch(get_str(b, c'path'))
}

fn launch(path string) {
	C.g_app_info_launch_default_for_uri(cs(local_uri(path)), unsafe { nil }, unsafe { nil })
}

fn hidden_panel() {
	h := host((tab(active_id()) or { &Tab{} }).url)
	app.site_host = h
	panel_head(fill('Hidden on {site}', {'site': h.trim_string_left('www.')}))
	panel_list('Search what is hidden')
	all := flat_button('Show Everything Here')
	C.gtk_widget_set_halign(all, C.GTK_ALIGN_START)
	connect(all, 'clicked', on_show_all_hidden, unsafe { nil })
	pack(app.panel, all, false, 0)
}

fn fill_hidden(text string) {
	items := app.hidden[app.site_host] or { []Hidden{} }
	for item in items.filter(matches(text, '${it.label} ${it.selector}')) {
		show := C.gtk_button_new_with_label(cs(tr('Show')))
		list_line(item.label, item.selector, [show])
		set_str(show, c'selector', item.selector)
		connect(show, 'clicked', on_show_hidden, unsafe { nil })
	}
}

fn on_show_hidden(b voidptr, _ voidptr) {
	sel := get_str(b, c'selector')
	h := app.site_host
	if items := app.hidden[h] {
		app.hidden[h] = items.filter(it.selector != sel)
	}
	sheets_all()
	save_soon()
	C.gtk_widget_destroy(row_of(b))
	reload_active()
}

fn on_show_all_hidden(_ voidptr, _ voidptr) {
	app.hidden.delete(app.site_host)
	sheets_all()
	save_soon()
	close_panel()
	reload_active()
}

fn reload_active() {
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.webkit_web_view_reload(v)
	}
}

// ---- settings (the page is settings.v) ----

fn on_clear_data(_ voidptr, _ voidptr) {
	m := C.webkit_web_context_get_website_data_manager(app.context)
	if m != unsafe { nil } {
		C.webkit_website_data_manager_clear(m, C.WEBKIT_WEBSITE_DATA_ALL, 0, unsafe { nil },
			unsafe { nil }, unsafe { nil })
	}
	show_note('Cookies and site data cleared')
}

// The Strength choice nearest the saved amount.
fn strength_id(k f32) string {
	return if k > 0.85 {
		'1'
	} else if k > 0.55 {
		'0.7'
	} else {
		'0.4'
	}
}

// Add refuses, saying why, as Settings does in Search.
fn on_keyword_add(_ voidptr, _ voidptr) {
	word := entry_text(app.keyword_word)
	where := entry_text(app.keyword_where)
	why := keyword_problem(word, where, app.settings.keywords)
	C.gtk_label_set_text(app.keyword_why, cs(why))
	C.gtk_widget_set_visible(app.keyword_why, gb(why != ''))
	if why != '' {
		return
	}
	app.settings.keywords << Keyword{word.trim_space(), keyword_address(where)}
	C.gtk_entry_set_text(app.keyword_word, c'')
	C.gtk_entry_set_text(app.keyword_where, c'')
	fill_keywords()
	save_soon()
}

fn on_keyword_delete(b voidptr, _ voidptr) {
	word := get_str(b, c'word')
	app.settings.keywords = app.settings.keywords.filter(it.keyword != word)
	fill_keywords()
	save_soon()
}

// The Transparency choice nearest the saved amount.
fn clear_id(clear f32) string {
	return if clear < 0.25 {
		'0'
	} else if clear > 0.75 {
		'1'
	} else {
		'0.5'
	}
}

fn settings_changed() {
	if speak(app.settings.language) {
		render()
	}
	apply_theme()
	apply_layout()
	tune_all()
	paint_wall()
	paint_tiles()
	mcp_sync_server()
	save_soon()
}

// One setting, by its name in settings.json (and the space's name, and where the tabs go).
fn set_setting(key string, v string) {
	on := v == 'true'
	match key {
		'engine' { app.settings.engine = v }
		'custom_engine' { app.settings.custom_engine = v }
		'translate_to' { app.settings.translate_to = v }
		'theme' { app.settings.theme = v }
		'dusk' { app.settings.dusk = on }
		'wall' { app.settings.wall = v }
		'wall_value' { app.settings.wall_value = v }
		'layout' { app.settings.layout = v }
		'language' { app.settings.language = v }
		'shows_reading' { app.settings.shows_reading = on }
		'keep_awake' { app.settings.keep_awake = on }
		'sleep_minutes' { app.settings.sleep_minutes = if v.is_int() { v.u32() } else { 30 } }
		'shield' { app.settings.shield = on }
		'glass' { app.settings.glass = on }
		'glass_clear' { app.settings.glass_clear = v.f32() }
		'peek' { app.settings.peek = on }
		'wall_strength' { app.settings.wall_strength = v.f32() }
		'wall_behind' { app.settings.wall_behind = on }
		'side_position' { app.settings.side_position = v }
		'side_hides' { app.settings.side_hides = on }
		'side_compact' { app.settings.side_compact = on }
		'show_address_bar' { app.settings.show_address_bar = on }
		'space_containers' { app.settings.space_containers = on }
		'sync_mode' { app.settings.sync_mode = v }
		'sync_folder' { app.settings.sync_folder = v.trim_space() }
		'sync_webdav_url' { app.settings.sync_webdav_url = v.trim_space().trim_right('/') }
		'sync_webdav_user' { app.settings.sync_webdav_user = v.trim_space() }
		'sync_oauth_client_id' { app.settings.sync_oauth_client_id = v.trim_space() }
		'sync_nas_host' { app.settings.sync_nas_host = v.trim_space() }
		'sync_nas_port' { app.settings.sync_nas_port = if v.trim_space().is_int() { v.trim_space().u16() } else { 0 } }
		'sync_nas_user' { app.settings.sync_nas_user = v.trim_space() }
		'sync_nas_share' { app.settings.sync_nas_share = v.trim_space() }
		'sync_nas_path' { app.settings.sync_nas_path = v.trim_space() }
		'sync_ssh_key' { app.settings.sync_ssh_key = v.trim_space() }
		'sync_ftp_tls' { app.settings.sync_ftp_tls = on }
		'sync_interval_minutes' { app.settings.sync_interval_minutes = if v.is_int() { v.u32() } else { 15 } }
		'sync_include_vault' { app.settings.sync_include_vault = on }
		'ai_enabled' { app.settings.ai_enabled = on }
		'mcp_enabled' { app.settings.mcp_enabled = on }
		'mcp_allow_interact' { app.settings.mcp_allow_interact = on }
		'ai_provider' { app.settings.ai_provider = v }
		'ai_endpoint' { app.settings.ai_endpoint = v.trim_space().trim_right('/') }
		'ai_model' { app.settings.ai_model = v.trim_space() }
		'hide_new_tab_row' { app.settings.hide_new_tab_row = on }
		'tiles' { app.settings.tiles = on }
		'page_card' { app.settings.page_card = v == 'card' }
		'text_size' { app.settings.text_size = v }
		'easy_read' { app.settings.easy_read = on }
		'calm' { app.settings.calm = on }
		'password_saving' { app.settings.password_saving = v }
		'vault_lock_minutes' { app.settings.vault_lock_minutes = if v.is_int() { v.u32() } else { 15 } }
		'vault_clipboard_seconds' { app.settings.vault_clipboard_seconds = if v.is_int() { v.u32() } else { 30 } }
		'vault_require_https' { app.settings.vault_require_https = on }
		'passkey_password' {
			app.settings.passkey_password = on
			passkey_keep_key()
		}
		'bitwarden_server' {
			// Typed a letter at a time, so it is judged when signing in.
			app.settings.bitwarden_server = v.trim_space().trim_right('/')
			app.bw_factors, app.bw_pass, app.bw_say = []int{}, '', ''
		}
		'bitwarden_email' { app.settings.bitwarden_email = v.trim_space() }
		'bitwarden_ca_pem' { app.settings.bitwarden_ca_pem = v.trim_space() }
		'passwords' {
			app.settings.passwords = v
			passkey_decline()
			passkey_keep_key()
			ext_rewire()
			// An offer made for the keeper before would save where you no longer keep passwords.
			if app.offer_do != unsafe { nil } {
				hide_offer()
			}
		}
		// Only the ones that come with the browser: your own adapter is set by its box alone.
		'password_app' {
			if v == 'own' {
				if keeper_apps.any(it[0] == app.settings.password_app) {
					app.settings.password_app = ''
				}
			} else if keeper_apps.any(it[0] == v) {
				app.settings.password_app = v
			}
		}
		'where' {
			app.settings.layout = if v == 'top' { 'top' } else { 'side' }
			if v != 'top' {
				app.settings.side_position = v
			}
		}
		'space_name' {
			if v.trim_space() != '' {
				mut s := cur()
				s.name = v.trim_space()
			}
		}
		else {}
	}
}

fn on_setting_switch(s voidptr, state int, _ voidptr) int {
	set_setting(get_str(s, c'key'), if state != 0 { 'true' } else { 'false' })
	settings_changed()
	settings_soon()
	return 0
}

fn on_setting_text(e voidptr, _ voidptr) {
	set_setting(get_str(e, c'key'), entry_text(e))
	if get_str(e, c'key') == 'bitwarden_server' {
		// The choice above the box follows what is typed.
		for o in bw_servers {
			c := C.search_named(app.set_page, cs('choice bitwarden_server ${o[1]}'))
			if c != unsafe { nil } {
				set_class(c, 'on', o[0] == bw_server_choice(app.settings.bitwarden_server))
			}
		}
	}
	settings_changed()
	render()
}

// ---- find ----

fn wire_find(prev voidptr, next voidptr, done voidptr) {
	connect(app.find_entry, 'changed', on_find_changed, unsafe { nil })
	connect(app.find_entry, 'activate', on_find_next, unsafe { nil })
	connect(prev, 'clicked', on_find_prev, unsafe { nil })
	connect(next, 'clicked', on_find_next, unsafe { nil })
	connect(done, 'clicked', on_find_done, unsafe { nil })
}

fn on_find_changed(e voidptr, _ voidptr) {
	find_text(entry_text(e))
}

fn on_find_next(_ voidptr, _ voidptr) {
	find_step(true)
}

fn on_find_prev(_ voidptr, _ voidptr) {
	find_step(false)
}

fn on_find_done(_ voidptr, _ voidptr) {
	close_find()
}

fn open_find() {
	reveal(app.find)
	C.gtk_widget_grab_focus(app.find_entry)
	C.gtk_editable_select_region(app.find_entry, 0, -1)
	text := entry_text(app.find_entry)
	if text != '' {
		find_text(text)
	}
}

fn close_find() {
	if !visible(app.find) {
		return
	}
	find_text('')
	C.gtk_widget_hide(app.find)
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
}

// ---- splits: two to four tabs of a space shown together ----

// The shortcut: this page beside the next tab (a new one when there is none), or a split taken apart.
fn split_view() {
	mut s := cur()
	here := s.active
	at := s.split_at(here)
	if at >= 0 {
		s.splits.delete(at)
		unsplit_stage()
		show_tab(here)
		return
	}
	ids := s.tabs.filter(!it.pinned).map(it.id)
	i := ids.index(here)
	mut other := if i >= 0 && i + 1 < ids.len { ids[i + 1] } else { u64(0) }
	if other == 0 || s.split_at(other) >= 0 || is_settings(other) {
		other = new_tab('', false, here)
	}
	merge_tabs(other, here)
}

// Puts `id` on screen beside `with`, joining the split `with` is in: up to four pages.
fn merge_tabs(id u64, with u64) {
	si := space_of(with)
	if si < 0 || si != space_of(id) {
		return
	}
	// Settings has no page to stand in a split.
	if is_settings(id) || is_settings(with) {
		show_note(tr("Settings can't be split"))
		render()
		return
	}
	mut s := app.spaces[si]
	if !join_split(mut s, id, with) {
		show_note(tr('A split holds up to four pages'))
		render()
		return
	}
	show_tab(id)
	if (tab(id) or { return }).url == '' {
		field_open(.address)
	}
}

// One page out of its split; its tab stays open.
fn take_out(id u64) {
	mut s := cur()
	for j in 0 .. s.splits.len {
		s.splits[j] = s.splits[j].filter(it != id)
	}
	normalize(mut s)
	unsplit_stage()
	show_tab(s.active)
}

// The split's places, made the first time one is asked for: each a sheet for a tab's page to
// stand in, a card of its own when the page is one. A third page goes under the second, a
// fourth under the first; the two lines across move as one.
fn paned() voidptr {
	if app.split_paned == unsafe { nil } {
		app.split_paned = C.gtk_paned_new(C.GTK_ORIENTATION_HORIZONTAL)
		add_class(app.split_paned, 'split')
		C.g_object_ref_sink(app.split_paned)
		mut sides := []voidptr{}
		mut q := []voidptr{}
		for _ in 0 .. 2 {
			side := C.gtk_paned_new(C.GTK_ORIENTATION_VERTICAL)
			add_class(side, 'split')
			for first in [true, false] {
				sheet := vbox(0)
				add_class(sheet, 'sheet')
				if first {
					C.gtk_paned_pack1(side, sheet, 1, 0)
				} else {
					C.gtk_paned_pack2(side, sheet, 1, 0)
				}
				q << sheet
			}
			sides << side
		}
		C.gtk_paned_pack1(app.split_paned, sides[0], 1, 0)
		C.gtk_paned_pack2(app.split_paned, sides[1], 1, 0)
		C.g_object_bind_property(sides[0], c'position', sides[1], c'position', C.G_BINDING_BIDIRECTIONAL)
		app.quarters = [q[0], q[2], q[3], q[1]]
		for i, sheet in app.quarters {
			part_name(sheet, 'pane ${i + 1}')
		}
	}
	return app.split_paned
}

fn make_blank_pane(id u64, i int) voidptr {
	ev := C.gtk_event_box_new()
	C.gtk_event_box_set_visible_window(ev, 0)
	C.gtk_widget_add_events(ev, C.GDK_BUTTON_PRESS_MASK)
	pane_box := vbox(0)
	add_class(pane_box, 'wall', 'blank-pane')
	btn := C.gtk_button_new()
	add_class(btn, 'blank-field')
	C.gtk_widget_set_can_focus(btn, 0)
	C.gtk_widget_set_halign(btn, C.GTK_ALIGN_FILL)
	C.gtk_widget_set_valign(btn, C.GTK_ALIGN_START)
	C.gtk_widget_set_margin_start(btn, 16)
	C.gtk_widget_set_margin_end(btn, 16)
	C.gtk_widget_set_margin_top(btn, if i >= 2 { 48 } else { 96 })
	inner := hbox(8)
	l := label(tr('Search or enter address'))
	C.gtk_label_set_ellipsize(l, C.PANGO_ELLIPSIZE_END)
	pack(inner, l, true, 0)
	pack(inner, drawn('search', 15), false, 0)
	C.gtk_container_add(btn, inner)
	C.gtk_widget_set_no_show_all(btn, 1)
	C.gtk_widget_show_all(inner)
	C.g_object_set_data(btn, c'blank-tab', ptr(id))
	connect(btn, 'clicked', on_blank_pane_click, unsafe { nil })
	pack(pane_box, btn, false, 0)
	C.gtk_container_add(ev, pane_box)
	C.g_object_set_data(ev, c'blank-tab', ptr(id))
	C.g_object_set_data(ev, c'blank-btn', btn)
	connect(ev, 'button-press-event', on_blank_pane_press, unsafe { nil })
	return ev
}

fn on_blank_pane_click(btn voidptr, _ voidptr) {
	id := num(C.g_object_get_data(btn, c'blank-tab'))
	if id != 0 {
		show_tab(id)
		field_open(.address)
	}
}

fn on_blank_pane_press(ev voidptr, _ voidptr, _ voidptr) int {
	id := num(C.g_object_get_data(ev, c'blank-tab'))
	if id != 0 {
		show_tab(id)
		field_open(.address)
	}
	return 0
}

fn blank_pane_for(sheet voidptr, id u64) voidptr {
	for c in children_of(sheet) {
		if num(C.g_object_get_data(c, c'blank-tab')) == id {
			return c
		}
	}
	return unsafe { nil }
}

fn sync_split_blank_prompts() {
	if app.quarters.len == 0 {
		return
	}
	field_up := visible(app.field)
	active := active_id()
	for i, sheet in app.quarters {
		wide := C.gtk_widget_get_allocated_width(sheet)
		top := if i >= 2 || (wide > 0 && wide - 32 < 560) { 48 } else { 96 }
		for c in children_of(sheet) {
			btn := C.g_object_get_data(c, c'blank-btn')
			if btn != unsafe { nil } {
				id := num(C.g_object_get_data(c, c'blank-tab'))
				C.gtk_widget_set_margin_top(btn, top)
				C.gtk_widget_set_visible(btn, gb(!(id == active && field_up)))
			}
		}
	}
}

fn show_split(ids []u64) {
	p := paned()
	mut views := []voidptr{}
	for i, id in ids {
		is_blank := (tab(id) or { &Tab{} }).url == ''
		v := if is_blank {
			existing := if i < app.quarters.len { blank_pane_for(app.quarters[i], id) } else { unsafe { nil } }
			if existing != unsafe { nil } { existing } else { make_blank_pane(id, i) }
		} else {
			ensure_view(id)
		}
		if v == unsafe { nil } {
			return
		}
		views << v
	}
	for i, sheet in app.quarters {
		v := if i < views.len { views[i] } else { unsafe { nil } }
		// Another split gives its pages back first.
		for c in children_of(sheet) {
			if c != v {
				back_to_stack(sheet, c)
			}
		}
	}
	for i, v in views {
		sheet := app.quarters[i]
		parent := C.gtk_widget_get_parent(v)
		if parent != sheet {
			if parent != unsafe { nil } {
				C.gtk_container_remove(parent, v)
			}
			pack(sheet, v, true, 0)
		}
	}
	if C.gtk_widget_get_parent(p) == unsafe { nil } {
		C.gtk_stack_add_named(app.stack, p, c'split')
	}
	C.gtk_widget_show_all(p)
	for i, sheet in app.quarters {
		C.gtk_widget_set_visible(sheet, gb(i < views.len))
		set_class(sheet, 'front', i < ids.len && ids[i] == active_id())
	}
	C.gtk_stack_set_visible_child(app.stack, p)
	if C.gtk_paned_get_position(p) <= 0 {
		C.gtk_paned_set_position(p, C.gtk_widget_get_allocated_width(app.stack) / 2)
	}
	side := C.gtk_widget_get_parent(app.quarters[1])
	if views.len > 2 && C.gtk_paned_get_position(side) <= 0 {
		C.gtk_paned_set_position(side, C.gtk_widget_get_allocated_height(app.stack) / 2)
	}
	sync_split_blank_prompts()
	v := view_of(active_id())
	if v != unsafe { nil } && !visible(app.field) {
		C.gtk_widget_grab_focus(v)
	}
}

// The page in a split the pointer or the keyboard went into is the one in use.
fn on_view_focus(_ voidptr, _ voidptr, id voidptr) int {
	s := cur()
	if num(id) != s.active && num(id) in s.shown() {
		C.g_idle_add(on_pane_front, id)
	}
	return 0
}

fn on_pane_front(id voidptr) int {
	if num(id) in cur().shown() {
		show_tab(num(id))
	}
	return 0
}

fn back_to_stack(p voidptr, v voidptr) {
	C.gtk_container_remove(p, v)
	id := get_id(v)
	if id != 0 {
		C.gtk_stack_add_named(app.stack, v, cs('t${id}'))
		C.gtk_widget_show(v)
	}
}

fn unsplit_stage() {
	for sheet in app.quarters {
		for c in children_of(sheet) {
			back_to_stack(sheet, c)
		}
	}
}

// The next page of the split, or the one before.
fn split_focus(next bool) {
	ids := cur().shown()
	i := ids.index(active_id())
	if ids.len > 1 {
		C.gtk_widget_hide(app.field)
		show_tab(ids[(i + if next { 1 } else { ids.len - 1 }) % ids.len])
	}
}

// The engine's own developer tools: the key that opened them closes them.
fn inspect(id u64) {
	v := view_of(id)
	if v == unsafe { nil } {
		return
	}
	i := C.webkit_web_view_get_inspector(v)
	if C.webkit_web_inspector_get_web_view(i) != unsafe { nil } {
		C.webkit_web_inspector_close(i)
	} else {
		C.webkit_web_inspector_show(i)
	}
}

// ---- downloads ----

fn on_download_started(context voidptr, d voidptr, _ voidptr) {
	connect(d, 'decide-destination', on_decide_destination, unsafe { nil })
	connect(d, 'received-data', on_received_data, unsafe { nil })
	// Capture the originating context at start; the tab may close before completion.
	private := context == app.private_context
	connect(d, 'finished', on_download_finished, ptr(if private { u64(1) } else { u64(0) }))
	connect(d, 'failed', on_download_failed, unsafe { nil })
}

fn on_decide_destination(d voidptr, suggested &char, _ voidptr) int {
	mut dir := vstr(C.g_get_user_special_dir(C.G_USER_DIRECTORY_DOWNLOAD))
	if dir == '' {
		dir = os.home_dir()
	}
	given := os.file_name(vstr(suggested))
	name := if given == '' { 'download' } else { given }
	ext := os.file_ext(name)
	stem := name[..name.len - ext.len]
	mut path := os.join_path(dir, name)
	for n := 1; os.exists(path); n++ {
		path = os.join_path(dir, '${stem} (${n})${ext}')
	}
	C.webkit_download_set_destination(d, cs(local_uri(path)))
	pill_show(name)
	return 1
}

// The pill above the column's foot: the drawn arrow, and what is coming down.
fn pill_show(text string) {
	C.gtk_label_set_text(app.pill_label, cs(text))
	reveal(app.pill)
}

fn destination_name(d voidptr) string {
	return os.file_name(download_path(d))
}

fn on_received_data(d voidptr, _ u64, _ voidptr) {
	pct := C.webkit_download_get_estimated_progress(d) * 100
	pill_show('${destination_name(d)} — ${pct:.0f}%')
}

fn on_download_finished(d voidptr, data voidptr) {
	private := num(data) != 0
	path := download_path(d)
	request := C.webkit_download_get_request(d)
	url := if request == unsafe { nil } { '' } else { vstr(C.webkit_uri_request_get_uri(request)) }
	response := C.webkit_download_get_response(d)
	ok := response == unsafe { nil } || C.webkit_uri_response_get_status_code(response) < 400
	app.downloads << Download{
		url:  if private { '' } else { url }
		path: path
		done: ok
		private: private
	}
	save_soon()
	pill_show(fill(if ok { 'Done: {name}' } else { 'Stopped: {name}' }, {'name': path.all_after_last('/')}))
	C.g_timeout_add_seconds(4, on_pill_done, unsafe { nil })
}

fn on_pill_done(_ voidptr) int {
	C.gtk_widget_hide(app.pill)
	return 0
}

fn on_download_failed(_ voidptr, err &C.GError, _ voidptr) {
	show_note(fill('Download stopped: {why}', {'why': vstr(err.message)}))
	C.gtk_widget_hide(app.pill)
}

fn on_ai_door(_ voidptr, _ voidptr) {
	open_panel('ai')
}

fn on_ai_open_settings(_ voidptr, _ voidptr) {
	on_close_panel(unsafe { nil }, unsafe { nil })
	open_settings_at('ai')
}

fn ai_active_site() string {
	t := tab(active_id()) or { return tr('New tab') }
	s := host(t.url).trim_string_left('www.')
	return if s != '' { s } else { tr('New tab') }
}

fn ai_update_site_label() {
	if app.ai_site_lbl != unsafe { nil } {
		C.gtk_label_set_text(app.ai_site_lbl, cs(ai_active_site()))
	}
}

fn on_ai_scope_toggle(_ voidptr, _ voidptr) {
	app.ai_scope = if app.ai_scope == 'all' { 'tab' } else { 'all' }
	ai_rebuild()
}

fn on_ai_clear(_ voidptr, _ voidptr) {
	app.ai_chat = []ChatTurn{}
	ai_render_thread()
	if app.ai_clear_btn != unsafe { nil } {
		C.gtk_widget_set_visible(app.ai_clear_btn, 0)
	}
}

fn on_ai_copy_turn(b voidptr, _ voidptr) {
	idx := int(num(C.g_object_get_data(b, c'turn_idx')))
	if idx >= 0 && idx < app.ai_chat.len {
		C.gtk_clipboard_set_text(clipboard(), cs(app.ai_chat[idx].content), -1)
		show_note(tr('Copied'))
	}
}

fn on_ai_dock_toggle(_ voidptr, _ voidptr) {
	app.settings.ai_docked = !app.settings.ai_docked
	save_soon()
	if app.settings.ai_docked {
		close_panel()
		app.ai_dock_open = true
		clear(app.ai_dock)
		build_ai_ui(app.ai_dock, true)
		reveal(app.ai_dock)
	} else {
		app.ai_dock_open = false
		C.gtk_widget_hide(app.ai_dock)
		open_panel('ai')
	}
}

fn on_ai_dock_close(_ voidptr, _ voidptr) {
	app.ai_dock_open = false
	C.gtk_widget_hide(app.ai_dock)
	if blank_in_front() {
		field_open(.address)
	}
}

fn ai_rebuild() {
	if app.ai_dock_open {
		clear(app.ai_dock)
		build_ai_ui(app.ai_dock, true)
		reveal(app.ai_dock)
	} else if visible(app.panel) && app.panel_open == 'ai' {
		clear(app.panel)
		build_ai_ui(app.panel, false)
		C.gtk_widget_show_all(app.panel)
	}
}

fn ai_panel() {
	build_ai_ui(app.panel, false)
}

fn ai_action_button(label_text string, icon_name string, handler voidptr) voidptr {
	b := icon_flat_button(label_text, icon_name)
	add_class(b, 'ai-action')
	pointer(b)
	connect(b, 'clicked', handler, unsafe { nil })
	return b
}

fn build_ai_ui(box voidptr, docked bool) {
	app.ai_site_lbl = unsafe { nil }
	app.ai_thread = unsafe { nil }
	app.ai_scroll = unsafe { nil }
	app.ai_send_btn = unsafe { nil }
	app.ai_clear_btn = unsafe { nil }
	app.ai_entry = unsafe { nil }
	app.ai_out = unsafe { nil }

	// Header row
	line := hbox(6)
	spark := drawn('sparkles', 15)
	add_class(spark, 'glyph')
	pack(line, spark, false, 0)
	l := label(tr('AI Assistant'))
	add_class(l, 'head')
	pack(line, l, true, 0)
	clear_btn := icon_button('trash', 14, 'peekx')
	says(clear_btn, 'tooltip-text', 'Clear chat')
	connect(clear_btn, 'clicked', on_ai_clear, unsafe { nil })
	C.gtk_widget_set_no_show_all(clear_btn, 1)
	if app.ai_chat.len > 0 {
		C.gtk_widget_show(clear_btn)
	}
	app.ai_clear_btn = clear_btn
	pack(line, clear_btn, false, 0)
	dock_btn := icon_button(if docked { 'panel-right-close' } else { 'sidebar-right' }, 14, 'peekx')
	says(dock_btn, 'tooltip-text', if docked { 'Float panel' } else { 'Dock to side' })
	connect(dock_btn, 'clicked', on_ai_dock_toggle, unsafe { nil })
	pack(line, dock_btn, false, 0)
	x := icon_button('close', 14, 'peekx')
	connect(x, 'clicked', if docked { on_ai_dock_close } else { on_close_panel }, unsafe { nil })
	pack(line, x, false, 0)
	pack(box, line, false, 0)

	if !app.settings.ai_enabled {
		note := wrapped(tr('Enable AI assistant in Settings › AI & Agent to summarize pages or ask questions.'), 'setdesc', 48)
		pack(box, note, false, 4)
		open_btn := act_button('Open AI settings', on_ai_open_settings)
		C.gtk_widget_set_halign(open_btn, C.GTK_ALIGN_START)
		pack(box, open_btn, false, 0)
		C.gtk_widget_show_all(box)
		return
	}

	// Live site context & scope bar
	ctx_bar := hbox(6)
	add_class(ctx_bar, 'ai-ctx')
	pack(ctx_bar, drawn('globe', 12), false, 0)
	site_lbl := label(ai_active_site())
	add_class(site_lbl, 'sub')
	C.gtk_label_set_ellipsize(site_lbl, C.PANGO_ELLIPSIZE_END)
	app.ai_site_lbl = site_lbl
	pack(ctx_bar, site_lbl, true, 0)
	scope_btn := flat_button(if app.ai_scope == 'all' { 'All open tabs' } else { 'This tab' })
	add_class(scope_btn, 'ai-scope')
	pointer(scope_btn)
	connect(scope_btn, 'clicked', on_ai_scope_toggle, unsafe { nil })
	pack(ctx_bar, scope_btn, false, 0)
	pack(box, ctx_bar, false, 0)

	// Quick actions
	acts := hbox(6)
	pack(acts, ai_action_button('Summarize', 'sparkles', on_ai_summarize), true, 0)
	pack(acts, ai_action_button('Compare', 'compare', on_ai_compare), true, 0)
	pack(acts, ai_action_button('Tidy', 'tidy', on_ai_tidy), true, 0)
	pack(box, acts, false, 0)

	// Scrollable multi-turn thread
	msg_box := vbox(8)
	app.ai_thread = msg_box
	scroll := scrolled(msg_box)
	app.ai_scroll = scroll
	pack(box, scroll, true, 0)
	ai_render_thread()

	// Composer
	composer := hbox(6)
	add_class(composer, 'ai-composer')
	entry := C.gtk_entry_new()
	app.ai_entry = entry
	hint := if app.ai_scope == 'all' { 'Ask across open tabs…' } else { 'Ask about this page…' }
	C.gtk_entry_set_placeholder_text(entry, cs(tr(hint)))
	connect(entry, 'activate', on_ai_ask, unsafe { nil })
	pack(composer, entry, true, 0)
	send_btn := C.gtk_button_new()
	add_class(send_btn, 'ai-send')
	C.gtk_container_add(send_btn, drawn('send', 14))
	says(send_btn, 'tooltip-text', 'Send')
	pointer(send_btn)
	C.gtk_widget_set_sensitive(send_btn, gb(!app.ai_busy))
	connect(send_btn, 'clicked', on_ai_ask, unsafe { nil })
	app.ai_send_btn = send_btn
	pack(composer, send_btn, false, 0)
	pack(box, composer, false, 0)

	C.gtk_widget_show_all(box)
	if app.ai_chat.len == 0 && app.ai_clear_btn != unsafe { nil } {
		C.gtk_widget_hide(app.ai_clear_btn)
	}
	if app.ai_entry != unsafe { nil } {
		C.gtk_widget_grab_focus(app.ai_entry)
	}
}

fn ai_render_thread() {
	if app.ai_thread == unsafe { nil } {
		return
	}
	clear(app.ai_thread)
	if app.ai_chat.len == 0 && !app.ai_busy {
		empty := vbox(4)
		add_class(empty, 'ai-empty')
		pack(empty, wrapped(tr('Ask about this page, summarize it, or compare your open tabs.'), 'setdesc', 40), false, 0)
		pack(app.ai_thread, empty, false, 0)
		C.gtk_widget_show_all(app.ai_thread)
		return
	}
	for i, turn in app.ai_chat {
		card := vbox(4)
		add_class(card, 'ai-msg')
		if turn.role == 'user' {
			add_class(card, 'ai-user')
		} else if turn.is_error {
			add_class(card, 'ai-err')
		} else {
			add_class(card, 'ai-assistant')
		}
		meta := hbox(6)
		role_lbl := label(if turn.role == 'user' { tr('You') } else { tr('AI Assistant') })
		add_class(role_lbl, 'ai-role')
		pack(meta, role_lbl, false, 0)
		if turn.site != '' {
			site_lbl := label(turn.site)
			add_class(site_lbl, 'ai-site')
			C.gtk_label_set_ellipsize(site_lbl, C.PANGO_ELLIPSIZE_END)
			pack(meta, site_lbl, true, 0)
		} else {
			spacer := label('')
			pack(meta, spacer, true, 0)
		}
		if turn.role == 'assistant' {
			cp := icon_button('copy', 12, 'peekx')
			says(cp, 'tooltip-text', 'Copy')
			C.g_object_set_data(cp, c'turn_idx', ptr(u64(i)))
			connect(cp, 'clicked', on_ai_copy_turn, unsafe { nil })
			pack(meta, cp, false, 0)
		}
		pack(card, meta, false, 0)
		body := C.gtk_label_new(cs(turn.content))
		add_class(body, 'ai-text')
		C.gtk_label_set_line_wrap(body, 1)
		C.gtk_label_set_line_wrap_mode(body, C.PANGO_WRAP_WORD_CHAR)
		C.gtk_label_set_xalign(body, 0.0)
		C.gtk_label_set_selectable(body, 1)
		pack(card, body, false, 0)
		pack(app.ai_thread, card, false, 0)
		if i == app.ai_chat.len - 1 && turn.role == 'assistant' {
			app.ai_out = body
		}
	}
	if app.ai_busy {
		wait_box := hbox(6)
		add_class(wait_box, 'ai-thinking')
		pack(wait_box, label(tr('Thinking…')), false, 0)
		pack(app.ai_thread, wait_box, false, 0)
	}
	C.gtk_widget_show_all(app.ai_thread)
	if app.ai_clear_btn != unsafe { nil } {
		C.gtk_widget_set_visible(app.ai_clear_btn, gb(app.ai_chat.len > 0))
	}
	if app.ai_send_btn != unsafe { nil } {
		C.gtk_widget_set_sensitive(app.ai_send_btn, gb(!app.ai_busy))
	}
	C.g_idle_add(on_ai_scroll_bottom, unsafe { nil })
}

fn on_ai_scroll_bottom(_ voidptr) int {
	if app.ai_scroll != unsafe { nil } {
		adj := C.gtk_scrolled_window_get_vadjustment(app.ai_scroll)
		if adj != unsafe { nil } {
			upper := C.gtk_adjustment_get_upper(adj)
			C.gtk_adjustment_set_value(adj, upper)
		}
	}
	return 0
}

fn ai_push_turn(role string, content string, site string, is_error bool) {
	app.ai_chat << ChatTurn{
		role:     role
		content:  content
		site:     site
		is_error: is_error
	}
	if app.ai_chat.len > 40 {
		app.ai_chat = app.ai_chat[app.ai_chat.len - 40..]
	}
	ai_render_thread()
}

fn ai_extract_answer(raw string) (string, bool) {
	obj := json2.decode[json2.Any](raw) or { return raw, true }.as_map()
	ans := (obj['answer'] or { json2.Any('') }).str()
	if ans != '' {
		return ans, false
	}
	err := (obj['error'] or { json2.Any('') }).str()
	if err != '' {
		return err, true
	}
	return raw, false
}

fn ai_run_core_async(req string, site string, on_done fn (string)) {
	if !core_load() {
		ai_push_turn('assistant', tr('Install libantarjala_core.so for AI assistant'), site, true)
		return
	}
	core_open()
	app.ai_busy = true
	ai_render_thread()
	reply := chan string{cap: 1}
	spawn fn (req string, reply chan string) {
		ans := app.core.call(cs(req))
		mut out := '{"error":"null response"}'
		if ans != unsafe { nil } {
			out = vstr(ans).clone()
			app.core.free(ans)
		}
		reply <- out
	}(req, reply)
	C.g_timeout_add(60, fn [reply, on_done] (_ voidptr) int {
		select {
			raw := <-reply {
				app.ai_busy = false
				on_done(raw)
				return 0
			}
			else {
				return 1
			}
		}
		return 1
	}, unsafe { nil })
}

fn ai_collect_page(id u64, cb fn (string, string, string)) {
	t := tab(id) or {
		cb('', '', '')
		return
	}
	v := view_of(id)
	if v == unsafe { nil } || t.url == '' || t.url.starts_with('search://') {
		cb(t.title, t.url, '${t.title}\n${t.url}')
		return
	}
	eval_agent_js(v, 'window.__searchAgentText()', fn [t, cb] (raw string) {
		if raw != '' {
			if obj := json2.decode[json2.Any](raw) {
				m := obj.as_map()
				txt := (m['text'] or { json2.Any('') }).str()
				title := (m['title'] or { json2.Any(t.title) }).str()
				url := (m['url'] or { json2.Any(t.url) }).str()
				if txt != '' {
					cb(title, url, txt)
					return
				}
			}
		}
		cb(t.title, t.url, '${t.title}\n${t.url}')
	})
}

fn ai_collect_tabs(ids []u64, idx int, mut acc []map[string]json2.Any, cb fn ([]map[string]json2.Any)) {
	if idx >= ids.len {
		cb(acc)
		return
	}
	id := ids[idx]
	ai_collect_page(id, fn [ids, idx, mut acc, cb] (title string, url string, text string) {
		if url != '' {
			acc << {
				'title': json2.Any(title)
				'url':   json2.Any(url)
				'text':  json2.Any(text)
			}
		}
		ai_collect_tabs(ids, idx + 1, mut acc, cb)
	})
}

fn ai_history_prefix() string {
	start := if app.ai_chat.len > 6 { app.ai_chat.len - 6 } else { 0 }
	mut lines := []string{}
	for turn in app.ai_chat[start..] {
		if turn.is_error {
			continue
		}
		who := if turn.role == 'user' { 'User' } else { 'Assistant' }
		snippet := if turn.content.len > 500 { turn.content[..500] + '…' } else { turn.content }
		lines << '${who}: ${snippet}'
	}
	return if lines.len > 0 { 'Previous conversation:\n' + lines.join('\n') + '\n\n' } else { '' }
}

fn on_ai_summarize(_ voidptr, _ voidptr) {
	if app.ai_busy {
		return
	}
	id := active_id()
	t := tab(id) or { return }
	if t.url == '' || t.url.starts_with('search://') {
		ai_push_turn('assistant', tr('This page has no text to read yet. Wait for it to load, then try again.'), ai_active_site(), true)
		return
	}
	site := ai_active_site()
	ai_push_turn('user', tr('Summarize this page'), site, false)
	ai_collect_page(id, fn [site] (title string, url string, text string) {
		req := json2.encode({
			'op':    'ai_summarize'
			'title': title
			'url':   url
			'text':  text
		})
		ai_run_core_async(req, site, fn [site] (raw string) {
			ans, is_err := ai_extract_answer(raw)
			ai_push_turn('assistant', ans, site, is_err)
		})
	})
}

fn on_ai_compare(_ voidptr, _ voidptr) {
	if app.ai_busy {
		return
	}
	mut ids := []u64{}
	for t in cur().tabs {
		if !t.private && (t.url.starts_with('http://') || t.url.starts_with('https://')) {
			ids << t.id
			if ids.len >= 6 {
				break
			}
		}
	}
	if ids.len < 2 {
		ai_push_turn('assistant', tr('Open at least two web tabs to compare'), '', true)
		return
	}
	ai_push_turn('user', tr('Compare open tabs'), '', false)
	mut acc := []map[string]json2.Any{}
	ai_collect_tabs(ids, 0, mut acc, fn (pages []map[string]json2.Any) {
		req := '{"op":"ai_compare","pages":${json2.encode(pages)}}'
		ai_run_core_async(req, tr('All open tabs'), fn (raw string) {
			ans, is_err := ai_extract_answer(raw)
			ai_push_turn('assistant', ans, tr('All open tabs'), is_err)
		})
	})
}

fn on_ai_ask(_ voidptr, _ voidptr) {
	if app.ai_busy {
		return
	}
	q := if app.ai_entry == unsafe { nil } { '' } else { entry_text(app.ai_entry).trim_space() }
	if q == '' {
		return
	}
	C.gtk_entry_set_text(app.ai_entry, c'')
	site := if app.ai_scope == 'all' { tr('All open tabs') } else { ai_active_site() }
	hist := ai_history_prefix()
	ai_push_turn('user', q, site, false)
	full_q := if hist != '' { '${hist}Current question: ${q}' } else { q }
	if app.ai_scope == 'all' {
		mut ids := []u64{}
		for t in cur().tabs {
			if !t.private && (t.url.starts_with('http://') || t.url.starts_with('https://')) {
				ids << t.id
				if ids.len >= 6 {
					break
				}
			}
		}
		mut acc := []map[string]json2.Any{}
		ai_collect_tabs(ids, 0, mut acc, fn [full_q, site] (pages []map[string]json2.Any) {
			req := '{"op":"ai_ask","question":${json2.encode(full_q)},"pages":${json2.encode(pages)}}'
			ai_run_core_async(req, site, fn [site] (raw string) {
				ans, is_err := ai_extract_answer(raw)
				ai_push_turn('assistant', ans, site, is_err)
			})
		})
		return
	}
	id := active_id()
	ai_collect_page(id, fn [full_q, site] (title string, url string, text string) {
		pages := if url != '' && !url.starts_with('search://') {
			json2.encode([{'title': title, 'url': url, 'text': text}])
		} else {
			'[]'
		}
		req := '{"op":"ai_ask","question":${json2.encode(full_q)},"pages":${pages}}'
		ai_run_core_async(req, site, fn [site] (raw string) {
			ans, is_err := ai_extract_answer(raw)
			ai_push_turn('assistant', ans, site, is_err)
		})
	})
}

fn on_ai_tidy(_ voidptr, _ voidptr) {
	if app.ai_busy {
		return
	}
	mut items := []map[string]json2.Any{}
	for t in cur().tabs {
		if !t.pinned && !t.private && (t.url.starts_with('http://') || t.url.starts_with('https://')) {
			items << {
				'id':    json2.Any(i64(t.id))
				'title': json2.Any(t.title)
				'url':   json2.Any(t.url)
			}
		}
	}
	if items.len == 0 {
		ai_push_turn('assistant', tr('No open web tabs to tidy'), '', true)
		return
	}
	ai_push_turn('user', tr('Tidy tabs'), tr('All open tabs'), false)
	req := '{"op":"ai_tidy_tabs","tabs":${json2.encode(items)}}'
	ai_run_core_async(req, tr('All open tabs'), fn (res string) {
		obj := json2.decode[json2.Any](res) or {
			ai_push_turn('assistant', res, tr('All open tabs'), true)
			return
		}.as_map()
		err := (obj['error'] or { json2.Any('') }).str()
		if err != '' {
			ai_push_turn('assistant', err, tr('All open tabs'), true)
			return
		}
		sugs := (obj['suggestions'] or { json2.Any([]json2.Any{}) }).as_array()
		mut lines := []string{}
		for s in sugs {
			m := s.as_map()
			grp := (m['group'] or { json2.Any('') }).str()
			clean := (m['clean_title'] or { json2.Any('') }).str()
			if grp != '' && clean != '' {
				lines << '${grp}: ${clean}'
			} else if grp != '' {
				lines << grp
			}
		}
		if lines.len == 0 {
			ai_push_turn('assistant', tr("The AI's suggested groups couldn't be read. Try again."), tr('All open tabs'), true)
			return
		}
		ai_push_turn('assistant', lines.join('\n'), tr('All open tabs'), false)
	})
}

fn can_report(path string) bool {
	t := tab(active_id()) or { return false }
	return app.downloads.any(it.path == path && report_allowed(it.done, it.private, t.private))
		&& !app.downloads.any(it.path == path && it.private)
}

fn on_report_download(b voidptr, _ voidptr) {
	path := get_str(b, c'path')
	if !can_report(path) {
		return
	}
	j := &Job{
		then: fn [path] (hash string, fail string) {
			if fail != '' {
				show_note('Could not read download. No report requested.')
			} else if can_report(path) {
				go_to(report_address(hash))
			}
		}
	}
	app.jobs << j
	spawn hash_job(path, j)
}

fn hash_job(path string, j &Job) {
	mut m := unsafe { j }
	m.out = download_hash(path) or {
		m.fail = 'read'
		''
	}
	C.g_idle_add(on_job_done, voidptr(j))
}

fn local_uri(path string) string {
	return take(C.g_filename_to_uri(cs(path), unsafe { nil }, unsafe { nil }))
}

fn download_path(d voidptr) string {
	return take(C.g_filename_from_uri(C.webkit_download_get_destination(d), unsafe { nil }, unsafe { nil }))
}

fn on_local_scan(b voidptr, _ voidptr) {
	path := get_str(b, c'path')
	if app.download_scans[path] in ['Scanning', 'Detection reported'] || !os.is_abs_path(path)
		|| os.is_link(path) || !os.is_file(path) {
		return
	}
	app.download_scans[path] = 'Scanning'
	show_note('Scanning with ClamAV')
	j := &Job{
		then: fn [path] (out string, _ string) {
			app.download_scans[path] = out
			show_note('${os.file_name(path)} · ${out}')
		}
	}
	app.jobs << j
	spawn scan_job(path, j)
}

fn scan_job(path string, j &Job) {
	mut m := unsafe { j }
	mut p := os.new_process('/usr/bin/clamscan')
	p.set_args(['--quiet', '--no-summary', path])
	p.run()
	defer { p.close() }
	mut timed_out := false
	for i := 0; p.is_alive(); i++ {
		if i >= 1200 {
			timed_out = true
			p.signal_kill()
			break
		}
		time.sleep(50 * time.millisecond)
	}
	p.wait()
	m.out = if timed_out { 'Scan timed out' } else { scan_label(p.code) }
	C.g_idle_add(on_job_done, voidptr(j))
}
