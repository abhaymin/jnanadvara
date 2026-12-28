// Where sync goes (up to three places, each given the same encrypted copy), and logins brought in from
// another manager's file. The core does both; here is what Settings shows and asks.
module main

import json2
import os

// How many places sync can go to at once.
const sync_places = 3

struct SyncPlace {
mut:
	mode            string = 'off'
	folder          string
	webdav_url      string
	webdav_user     string
	oauth_client_id string
	nas_host        string
	nas_port        u16
	nas_user        string
	nas_share       string
	nas_path        string
	ssh_key         string
	ftp_tls         bool = true
}

fn (s &Settings) sync_place(n int) SyncPlace {
	if n > 0 {
		return s.sync_more[n - 1] or { SyncPlace{} }
	}
	return SyncPlace{s.sync_mode, s.sync_folder, s.sync_webdav_url, s.sync_webdav_user, s.sync_oauth_client_id, s.sync_nas_host, s.sync_nas_port, s.sync_nas_user, s.sync_nas_share, s.sync_nas_path, s.sync_ssh_key, s.sync_ftp_tls}
}

// The place Settings shows, with what is typed for it and not saved yet.
fn sync_here() SyncPlace {
	return app.sync_draft or { app.settings.sync_place(app.sync_at) }
}

// One of its boxes or choices, by its name in settings.json.
fn sync_change(key string, v string) {
	mut p := sync_here()
	was := p
	t := v.trim_space()
	match key {
		'sync_mode' { p.mode = t }
		'sync_folder' { p.folder = t }
		'sync_webdav_url' { p.webdav_url = t.trim_right('/') }
		'sync_webdav_user' { p.webdav_user = t }
		'sync_oauth_client_id' { p.oauth_client_id = t }
		'sync_nas_host' { p.nas_host = t }
		'sync_nas_port' { p.nas_port = if t.is_int() { t.u16() } else { 0 } }
		'sync_nas_user' { p.nas_user = t }
		'sync_nas_share' { p.nas_share = t }
		'sync_nas_path' { p.nas_path = t }
		'sync_ssh_key' { p.ssh_key = t }
		'sync_ftp_tls' { p.ftp_tls = t == 'true' }
		else {}
	}
	if p != was {
		app.sync_draft = p
	}
}

fn sync_show(at int) {
	app.sync_at = at
	app.sync_draft = none
	app.sync_say = ''
}

// Off lets a place go once there are others; the only one keeps what was typed for it.
fn sync_mode_pick(v string) {
	if v != 'off' {
		app.sync_say = ''
		sync_change('sync_mode', v)
	} else if app.settings.sync_more.len == 0 && app.sync_at == 0 {
		app.settings.sync_mode = v
		sync_show(0)
	} else {
		sync_let_go()
	}
}

struct PlaceStatus {
	mode      string
	last_sync u64
	error     string
}

struct SyncStatus {
	configured    bool
	device_name   string
	other_devices int
	places        []PlaceStatus
}

fn sync_status() SyncStatus {
	return json2.decode[SyncStatus](core_call('{"op":"sync_status"}')) or { SyncStatus{} }
}

// This place no longer gets a copy; the ones after it move up.
fn sync_let_go() {
	if app.sync_at <= app.settings.sync_more.len {
		save_now()
		core_call('{"op":"sync_reset","place":${app.sync_at}}')
		sync_take()
	}
	sync_show(0)
	save_soon()
}

// The core's word on where sync goes; every other setting here may be newer than the file.
fn sync_take() {
	f := load_settings()
	mut s := &app.settings
	s.sync_more = f.sync_more
	s.sync_mode, s.sync_folder = f.sync_mode, f.sync_folder
	s.sync_webdav_url, s.sync_webdav_user, s.sync_oauth_client_id = f.sync_webdav_url, f.sync_webdav_user, f.sync_oauth_client_id
	s.sync_nas_host, s.sync_nas_port, s.sync_nas_user = f.sync_nas_host, f.sync_nas_port, f.sync_nas_user
	s.sync_nas_share, s.sync_nas_path, s.sync_ssh_key = f.sync_nas_share, f.sync_nas_path, f.sync_ssh_key
	s.sync_ftp_tls, s.sync_include_vault, s.sync_device_name = f.sync_ftp_tls, f.sync_include_vault, f.sync_device_name
}

struct SyncSetup {
	op                  string = 'sync_configure'
	place               int
	mode                string
	passphrase          string
	folder              string
	webdav_url          string
	webdav_user         string
	webdav_pass         string
	oauth_client_id     string
	oauth_client_secret string
	oauth_token         string
	nas_host            string
	nas_port            u16
	nas_user            string
	nas_pass            string
	nas_share           string
	nas_path            string
	ssh_key             string
	ftp_tls             bool
	device_name         string
	include_vault       bool
}

fn on_sync_save(_ voidptr, _ voidptr) {
	if app.sync_saving {
		return
	}
	p, at := sync_here(), app.sync_at
	pass := take_box('sync_secret', true)
	setup := SyncSetup{
		place:               at
		mode:                p.mode
		passphrase:          take_box('sync_passphrase', true)
		folder:              p.folder
		webdav_url:          p.webdav_url
		webdav_user:         p.webdav_user
		webdav_pass:         if p.mode == 'webdav' { pass } else { '' }
		oauth_client_id:     p.oauth_client_id
		oauth_client_secret: take_box('sync_oauth_client_secret', true)
		oauth_token:         take_box('sync_oauth_token', true)
		nas_host:            p.nas_host
		nas_port:            p.nas_port
		nas_user:            p.nas_user
		nas_pass:            if p.mode == 'webdav' { '' } else { pass }
		nas_share:           p.nas_share
		nas_path:            p.nas_path
		ssh_key:             p.ssh_key
		ftp_tls:             p.ftp_tls
		device_name:         app.settings.sync_device_name
		include_vault:       app.settings.sync_include_vault
	}
	// Until the core has written the settings, nothing here writes over them.
	save_now()
	app.sync_saving = true
	core_do(json2.encode(setup), fn (out string, fail string) {
		app.sync_saving = false
		why := core_why(out, fail)
		if why != '' {
			app.sync_say = tr(why)
			show_note(why)
			settings_soon()
			return
		}
		sync_take()
		sync_show(app.sync_at)
		save_soon()
		sync_run(true)
	})
}

// Why a core call failed, or nothing.
fn core_why(out string, fail string) string {
	if fail != '' {
		return if fail == 'missing' { 'Install libantarjala_core.so for encrypted sync' } else { fail }
	}
	m := jmap(json2.decode[json2.Any](out) or { return 'core unavailable' })
	return jstr(m['error'] or { return '' })
}

struct SyncTab {
	url    string
	title  string
	pinned bool
}

struct SyncAsk {
	op   string = 'sync_now'
	tabs []SyncTab
}

fn on_sync_now(_ voidptr, _ voidptr) {
	sync_run(true)
}

fn sync_run(told bool) {
	if app.sync_running {
		return
	}
	mut tabs := []SyncTab{}
	for s in app.spaces {
		for t in s.tabs {
			if !t.private && t.url.starts_with('http') {
				tabs << SyncTab{t.url, t.title, t.pinned}
			}
		}
	}
	save_now()
	app.sync_running = true
	if told {
		app.sync_say = tr('Syncing…')
		settings_soon()
	}
	had := app.bookmarks.clone()
	core_do(json2.encode(SyncAsk{ tabs: tabs }), fn [told, had] (out string, fail string) {
		app.sync_running = false
		why := core_why(out, fail)
		if why != '' {
			app.sync_say = tr(why)
			if told {
				show_note(why)
			}
			settings_soon()
			return
		}
		m := jmap(json2.decode[json2.Any](out) or { json2.null })
		n := fn [m] (k string) int {
			return (m[k] or { json2.Any(0) }).int()
		}
		// One changed here meanwhile stays; what came is there again at the next sync.
		if n('bookmarks_merged') > 0 && app.bookmarks == had {
			app.bookmarks = load_bookmarks()
			paint_tiles()
		}
		if n('hidden_merged') > 0 {
			app.hidden = load_hidden()
		}
		if n('keywords_merged') > 0 {
			app.settings.keywords = load_settings().keywords
		}
		app.sync_say = fill('Synced ({p} devices, {b} bookmarks)', {'p': n('peers_seen').str(), 'b': n('bookmarks_merged').str()})
		away := jarr(m['failed'] or { json2.null })
		if away.len > 0 {
			pair := jarr(away[0])
			show_note(place_away(pair[0].int(), jstr(pair[1])))
		} else if told {
			show_note('Sync complete')
		}
		settings_soon()
	})
}

fn place_away(n int, why string) string {
	return fill("Sync place {n} couldn't be reached: {why}", {'n': n.str(), 'why': tr(why)})
}

fn maybe_auto_sync() {
	mins := app.settings.sync_interval_minutes
	if os.getenv('SEARCH_TEST') != '' || mins == 0 || app.settings.sync_mode == 'off' || !core_available() {
		return
	}
	if now() - app.sync_last < u64(mins) * 60 || !sync_status().configured {
		return
	}
	app.sync_last = now()
	sync_run(false)
}

// A bookmark or a site keyword taken away here isn't brought back from another device.
fn sync_gone(key string, what string) {
	if core_available() {
		core_call(json2.encode({'op': 'sync_gone', key: what}))
	}
}

fn on_sync_oauth_connect(_ voidptr, _ voidptr) {
	p := sync_here()
	req := json2.encode({
		'op':            json2.Any('sync_oauth_start')
		'place':         json2.Any(app.sync_at)
		'provider':      json2.Any(p.mode)
		'client_id':     json2.Any(p.oauth_client_id)
		'client_secret': json2.Any(take_box('sync_oauth_client_secret', true))
	})
	m := jmap(json2.decode[json2.Any](core_call(req)) or { json2.null })
	auth := jstr(m['auth_url'] or { json2.Any('') })
	if auth == '' {
		show_note(jstr(m['error'] or { json2.Any('core unavailable') }))
		return
	}
	show_tab(new_tab(auth, false, active_id()))
	show_note('Waiting for browser authorization…')
	app.sync_waits = 180
	C.g_timeout_add_seconds(1, on_sync_oauth_tick, unsafe { nil })
}

fn on_sync_oauth_tick(_ voidptr) int {
	m := jmap(json2.decode[json2.Any](core_call('{"op":"sync_oauth_poll"}')) or { json2.null })
	app.sync_waits--
	if jstr(m['status'] or { json2.Any('') }) !in ['ok', 'error'] {
		return if app.sync_waits > 0 { 1 } else { 0 }
	}
	app.sync_say = tr(jstr(m['message'] or { json2.Any('') }))
	show_note(app.sync_say)
	settings_soon()
	return 0
}

fn on_sync_remove(_ voidptr, _ voidptr) {
	sync_let_go()
	settings_soon()
}

// ---- Bring in passwords ----

struct BroughtLogin {
	hosts []string
	user  string
	pass  string
	more  bool
}

// Logins read from another manager's file, until they are added or not.
struct Bring {
	path   string
	left   int // rows with no site or no password
	new    int
	same   int
	other  int // another password is here, which stays
	more   int // new ones that also have a code or notes, which the keyring has no place for
	logins []BroughtLogin
	added  bool
}

struct BringRead {
	error  string
	left   int
	logins []BroughtLogin
}

fn bring_read(path string) {
	app.bring = none
	r := json2.decode[BringRead](core_call(json2.encode({'op': 'import_read', 'path': path}))) or { BringRead{ error: 'core unavailable' } }
	if r.error != '' {
		show_note(r.error)
		settings_soon()
		return
	}
	mut new, mut same, mut other, mut more := 0, 0, 0, 0
	mut fresh := []BroughtLogin{}
	mut here := map[string]string{}
	for a in load_accounts() {
		if p := lookup_password(a.host, a.user) {
			here['${a.host}\n${a.user}'] = p
		}
	}
	for l in r.logins {
		missing := l.hosts.filter('${it}\n${l.user}' !in here)
		if missing.len > 0 {
			new++
			more += if l.more { 1 } else { 0 }
			fresh << BroughtLogin{missing, l.user, l.pass, l.more}
			for h in missing {
				here['${h}\n${l.user}'] = l.pass
			}
		} else if l.hosts.all(here['${it}\n${l.user}'] == l.pass) {
			same++
		} else {
			other++
		}
	}
	app.bring = Bring{path, r.left, new, same, other, more, fresh, false}
	settings_soon()
}

fn bring_say() string {
	b := app.bring or {
		return 'From a file exported by Google, Apple, 1Password, Dashlane, KeePass, Bitwarden and others. It is read on this device only, and this browser keeps what you add'
	}
	if b.added {
		return "That file isn't locked: anyone who opens it can read your passwords"
	}
	mut say := [fill('{n} new, {same} already here', {'n': b.new.str(), 'same': b.same.str()})]
	for it in [[b.other.str(), 'With another password here, which stays: {n}'], [b.left.str(), 'Left out, with no site or no password: {n}'],
		[b.more.str(), 'With a code or notes, which are not brought in: {n}']] {
		if it[0] != '0' {
			say << fill(it[1], {'n': it[0]})
		}
	}
	return say.join('. ')
}

fn bring_buttons() voidptr {
	row := hbox(6)
	mut all := [][]string{}
	b := app.bring or { Bring{} }
	if app.bring == none {
		all << ['Choose a file…', 'bring']
	} else if b.added {
		all << ['Delete the file', 'bring-delete']
		all << ['Keep it', 'bring-keep']
	} else {
		// With nothing new, the file is still one anyone can read.
		all << if b.new > 0 { ['Add', 'bring-add'] } else { ['Delete the file', 'bring-delete'] }
		all << ['Cancel', 'bring-cancel']
	}
	for it in all {
		w := act_button(it[0], on_bring)
		part_name(w, it[1])
		set_str(w, c'do', it[1])
		pack(row, w, false, 0)
	}
	return row
}

fn on_bring(w voidptr, _ voidptr) {
	what := get_str(w, c'do')
	if what == 'bring' {
		if path := ask_file('Bring in passwords', '') {
			bring_read(path)
		}
		return
	}
	b := app.bring or { return }
	app.bring = none
	if what == 'bring-delete' {
		os.rm(b.path) or {
			show_note(err.msg())
			settings_soon()
			return
		}
		show_note('Deleted the file')
	} else if what == 'bring-add' {
		mut n := 0
		for l in b.logins {
			mut ok := true
			for h in l.hosts {
				ok = keep_password(h, l.user, l.pass) && ok
			}
			n += if ok { 1 } else { 0 }
		}
		show_note(if n < b.logins.len { "The keyring didn't take it" } else { fill('Added {n} logins', {'n': n.str()}) })
		app.bring = Bring{ path: b.path, added: true }
	}
	settings_soon()
}

// ---- Bookmarks and logins, from and to other browsers (the core's marks.rs and import.rs) ----

struct Near {
	name  string
	marks []Bookmark
}

struct NearBy {
	found []Near
	marks []Bookmark
	error string
}

struct MarksAsk {
	op    string
	path  string
	marks []Bookmark
}

struct LoginOut {
	host string
	user string
	pass string
}

struct LoginsAsk {
	op     string = 'logins_write'
	path   string
	logins []LoginOut
}

fn nearby() []Near {
	if !core_available() {
		return []
	}
	r := json2.decode[NearBy](core_call(json2.encode({'op': 'marks_nearby', 'me': home()}))) or { return [] }
	return r.found
}

// A button for each other browser found on this computer, and one for a file.
fn marks_buttons() voidptr {
	row := flow()
	for n in app.near {
		b := act_button(fill('Bring in from {name} ({n})', {'name': n.name, 'n': n.marks.len.str()}), on_marks_near)
		part_name(b, 'marks ${n.name}')
		set_str(b, c'name', n.name)
		C.gtk_container_add(row, b)
	}
	if core_available() {
		b := act_button('Choose a file…', on_marks_file)
		part_name(b, 'marks-file')
		C.gtk_container_add(row, b)
	}
	return row
}

fn on_marks_near(b voidptr, _ voidptr) {
	name := get_str(b, c'name')
	for n in app.near.filter(it.name == name) {
		close_panel()
		marks_add(name, n.marks)
		return
	}
}

fn on_marks_file(_ voidptr, _ voidptr) {
	if path := ask_file('Bring in bookmarks', '') {
		marks_read(path)
	}
}

fn marks_read(path string) {
	r := json2.decode[NearBy](core_call(json2.encode({'op': 'marks_read', 'path': path}))) or { NearBy{ error: 'core unavailable' } }
	if r.error != '' {
		show_note(r.error)
	} else {
		marks_add('', r.marks)
	}
}

// Another browser's stand under its name; from one of ours, or a file, in the folders they have. One saved here stays as it is.
fn marks_add(from string, marks []Bookmark) {
	under := if from.starts_with('Antarjāla') || from.starts_with('Jñānadvāra') { '' } else { from }
	mut seen := map[string]bool{}
	for m in app.bookmarks {
		seen[m.url] = true
	}
	mut added := 0
	for m in marks {
		if m.url in seen {
			continue
		}
		seen[m.url] = true
		app.bookmarks << Bookmark{
			url:    m.url
			title:  m.title
			folder: [under, m.folder].filter(it != '').join('/')
		}
		added++
	}
	save_soon()
	paint_tiles()
	show_note(if from == '' { fill('Brought in {n} bookmarks', {'n': added.str()}) } else { fill('Brought in {n} bookmarks from {name}', {'n': added.str(), 'name': from}) })
}

// The desktop's own file window: one to open, or, with a name to start from, where to save.
fn ask_file(title string, name string) ?string {
	pick := C.gtk_file_chooser_native_new(cs(tr(title)), app.window, if name == '' { 0 } else { 1 }, unsafe { nil }, unsafe { nil })
	if name != '' {
		C.gtk_file_chooser_set_current_name(pick, cs(name))
		C.gtk_file_chooser_set_do_overwrite_confirmation(pick, 1)
	}
	got := if C.gtk_native_dialog_run(pick) == -3 { C.gtk_file_chooser_get_filename(pick) } else { unsafe { nil } }
	C.g_object_unref(pick)
	if got == unsafe { nil } {
		return none
	}
	path := vstr(got).clone()
	C.g_free(got)
	return path
}

fn on_take_out(w voidptr, _ voidptr) {
	logins := get_str(w, c'do') == 'logins_out'
	if path := ask_file(if logins { 'Save passwords to a file' } else { 'Save bookmarks to a file' }, if logins { 'Jnanadvara passwords.csv' } else { 'Jnanadvara bookmarks.html' }) {
		file_out(logins, path)
	}
}

fn file_out(logins bool, path string) {
	mut n := app.bookmarks.len
	mut ask := ''
	if logins {
		mut all := []LoginOut{}
		for a in load_accounts() {
			if p := lookup_password(a.host, a.user) {
				all << LoginOut{a.host, a.user, p}
			}
		}
		n = all.len
		ask = json2.encode(LoginsAsk{ path: path, logins: all })
	} else {
		ask = json2.encode(MarksAsk{'marks_write', path, app.bookmarks})
	}
	if n == 0 {
		show_note(tr(if logins { 'No saved passwords yet' } else { 'No bookmarks yet' }))
		return
	}
	r := json2.decode[NearBy](core_call(ask)) or { NearBy{ error: 'core unavailable' } }
	show_note(if r.error != '' { r.error } else { fill(if logins { 'Saved {n} logins. Delete the file once it has been brought in' } else { 'Saved {n} bookmarks' }, {'n': n.str()}) })
}
