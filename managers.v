// Passwords and Downloads, each a tab of the app's own as Settings is (SPEC › Pages of the app's own):
// their addresses and the guards all three share, then the two pages, each a list with the chosen one's card
// beside it (or over it, where there is no room for both). They wear Settings' look (.setnav, .setbody).
module main

import json2
import os
import time

const passwords_url = 'search://passwords'
const downloads_url = 'search://downloads'

struct OwnPage {
	url   string
	name  string
	glyph string
}

const own_pages = [OwnPage{settings_url, 'Settings', 'settings'}, OwnPage{passwords_url, 'Passwords', 'key'},
	OwnPage{downloads_url, 'Downloads', 'download'}]

fn own_page(url string) ?OwnPage {
	return own_pages.filter(it.url == url)[0] or { return none }
}

fn own_url(url string) bool {
	return own_page(url) != none
}

fn is_own(id u64) bool {
	return own_url((tab(id) or { return false }).url)
}

// The page's tab already in this space, else a new one beside this tab.
fn open_own(url string) {
	page := own_page(url) or { return }
	close_panel()
	C.gtk_widget_hide(app.field)
	sync_split_blank_prompts()
	for t in cur().tabs {
		if t.url == url {
			show_tab(t.id)
			return
		}
	}
	id := new_tab('', false, active_id())
	mut t := tab(id) or { return }
	t.url = url
	t.title = page.name
	show_tab(id)
}

fn own_show(url string) {
	match url {
		passwords_url { passwords_show() }
		downloads_url { downloads_show() }
		else { settings_show() }
	}
}

// ---- what the pages share ----

// The name of the control the keyboard is on in `page`, for when it is drawn again; not `but`, which stays.
fn focus_held(page voidptr, but voidptr) string {
	on := C.gtk_window_get_focus(app.window)
	return if on != unsafe { nil } && on != but && C.gtk_widget_is_ancestor(on, page) != 0 {
		vstr(C.gtk_widget_get_name(on)).clone()
	} else {
		''
	}
}

fn focus_again(page voidptr, held string) {
	if held == '' {
		return
	}
	again := C.search_named(page, cs(held))
	if again != unsafe { nil } {
		C.gtk_widget_grab_focus(again)
	}
}

// The line round a glass and a box to type in.
fn find_box(entry voidptr, hint string, part string) voidptr {
	b := hbox(4)
	add_class(b, 'setfind')
	glass := drawn('search', 13)
	add_class(glass, 'setglyph')
	pack(b, glass, false, 0)
	says(entry, 'placeholder-text', hint)
	part_name(entry, part)
	pack(b, entry, true, 0)
	// GTK 3 has no :focus-within: the line around both says where the keyboard is.
	connect(entry, 'focus-in-event', on_find_focus, voidptr(1))
	connect(entry, 'focus-out-event', on_find_focus, unsafe { nil })
	return b
}

fn on_find_focus(e voidptr, _ voidptr, on voidptr) int {
	set_class(C.gtk_widget_get_parent(e), 'focus', on != unsafe { nil })
	return 0
}

// What a label or a box says, and saying it: one of many lines keeps its text in a buffer.
fn holder(w voidptr) (voidptr, &char) {
	return match vstr(C.g_type_name_from_instance(w)) {
		'GtkTextView' { C.gtk_text_view_get_buffer(w), c'text' }
		'GtkLabel' { w, c'label' }
		else { w, c'text' }
	}
}

fn text_of(w voidptr) string {
	of, prop := holder(w)
	mut said := &char(unsafe { nil })
	C.g_object_get(of, prop, &said, unsafe { nil })
	return take(said)
}

fn put_text(w voidptr, text string) {
	of, prop := holder(w)
	C.g_object_set(of, prop, cs(text), unsafe { nil })
}

fn page_button(text string, glyph string, part string, handler voidptr) voidptr {
	b := icon_flat_button(text, glyph)
	add_class(b, 'act')
	pointer(b)
	part_name(b, part)
	connect(b, 'clicked', handler, unsafe { nil })
	return b
}

// The middle of a page with nothing to list: why, and what to do about it.
fn empty_state(glyph string, title string, line string, button voidptr) voidptr {
	b := vbox(8)
	add_class(b, 'setempty')
	icon := drawn(glyph, 28)
	add_class(icon, 'setglyph')
	pack(b, icon, false, 0)
	for i, text in [title, line] {
		if text != '' {
			l := wrapped(text, if i == 0 { 'settitle' } else { 'setdesc' }, 48)
			C.gtk_label_set_justify(l, C.GTK_JUSTIFY_CENTER)
			C.gtk_label_set_xalign(l, 0.5)
			pack(b, l, false, 0)
		}
	}
	if button != unsafe { nil } {
		C.gtk_widget_set_halign(button, C.GTK_ALIGN_CENTER)
		pack(b, button, false, 4)
	}
	return b
}

// A thin line, filled as far as `part` (0..1).
fn thin_bar(name string, part f64) voidptr {
	b := C.gtk_progress_bar_new()
	part_name(b, name)
	C.gtk_progress_bar_set_fraction(b, part)
	C.gtk_widget_set_valign(b, C.GTK_ALIGN_CENTER)
	return b
}

// A page's middle, in the scrolled part: as wide as it is given, at most `most` px, in the centre.
// GTK3 has no max-width, so its margins are set as the page's width changes.
fn page_body(gap int) voidptr {
	b := vbox(gap)
	add_class(b, 'setbody')
	C.gtk_widget_set_margin_top(b, 26)
	C.gtk_widget_set_margin_bottom(b, 26)
	return b
}

// Scrolled both ways, so what is in it never keeps the window from being made narrow.
fn page_scroll(body voidptr) voidptr {
	s := scrolled(body)
	C.gtk_scrolled_window_set_policy(s, C.GTK_POLICY_AUTOMATIC, C.GTK_POLICY_AUTOMATIC)
	return s
}

fn page_margins(body voidptr, free int, most int) {
	side := int_max(if free < 520 { 16 } else { 30 }, (free - most) / 2)
	C.gtk_widget_set_margin_start(body, side)
	C.gtk_widget_set_margin_end(body, side)
}

// Under this many px there is room for the list or the card, not both.
const both_fit = 680
const pane_wide = 300

// The `fixed` pane beside the other, or the one of them that is in front.
fn panes(fixed voidptr, other voidptr, width int, fixed_front bool) {
	narrow := is_narrow(width)
	set_class(fixed, 'alone', narrow)
	C.gtk_widget_set_hexpand(fixed, gb(narrow))
	C.gtk_widget_set_size_request(fixed, if narrow { -1 } else { pane_wide }, -1)
	C.gtk_widget_set_visible(fixed, gb(!narrow || fixed_front))
	C.gtk_widget_set_visible(other, gb(!narrow || !fixed_front))
}

fn is_narrow(width int) bool {
	return width > 0 && width < both_fit
}

// A line of a login's card: what it is, its value (or the box to type it in), and what can be done with it.
// Where the card stands alone the name goes over the value.
fn row_line(name string, value voidptr, controls []voidptr) voidptr {
	narrow := is_narrow(app.pw.width)
	row := hbox(if narrow { 8 } else { 12 })
	add_class(row, 'setrow', 'divided')
	l := wrapped(tr(name), 'setdesc', if narrow { 30 } else { 13 })
	C.gtk_label_set_xalign(l, 0)
	C.gtk_label_set_mnemonic_widget(l, value)
	C.gtk_widget_set_valign(value, C.GTK_ALIGN_CENTER)
	if narrow {
		both := vbox(3)
		pack(both, l, false, 0)
		pack(both, value, false, 0)
		pack(row, both, true, 0)
	} else {
		C.gtk_widget_set_size_request(l, 88, -1)
		pack(row, l, false, 0)
		pack(row, value, true, 0)
	}
	for c in controls {
		C.gtk_widget_set_valign(c, C.GTK_ALIGN_CENTER)
		pack(row, c, false, 0)
	}
	return row
}

// Esc on one of the pages: out of the form, else from the card back to the list.
fn own_escape() bool {
	t := tab(active_id()) or { return false }
	if t.url == passwords_url && app.pw.page != unsafe { nil } {
		if app.pw.boxes.len > 0 {
			on_pw_cancel(unsafe { nil }, unsafe { nil })
			return true
		}
		if app.pw.open || focus_held(app.pw.side, unsafe { nil }) != '' {
			on_pw_back(unsafe { nil }, unsafe { nil })
			return true
		}
	}
	if t.url == downloads_url && app.dl.page != unsafe { nil } && (app.dl.open || focus_held(app.dl.side, unsafe { nil }) != '') {
		on_dl_back(unsafe { nil }, unsafe { nil })
		return true
	}
	return false
}

fn focus_row(list voidptr) {
	row := C.gtk_list_box_get_selected_row(list)
	if row != unsafe { nil } {
		C.gtk_widget_grab_focus(row)
	}
}

// Return on a list goes into the card, Down from the box above goes into the list.
fn is_enter(ev &C.GdkEventKey) bool {
	return ev.keyval in [u32(C.GDK_KEY_Return), u32(C.GDK_KEY_KP_Enter)]
}

// ---- Passwords ----

// One login as the page lists it: never its password.
struct PwItem {
	id       string
	name     string
	host     string
	url      string
	user     string
	favorite bool
	totp     bool
	passkey  bool
	weak     bool
	reused   bool
}

// What a login's row shows while it is revealed.
struct PwSecret {
	pass string
	code string
	left int // the seconds its 2FA code is still good for
}

struct Passwords {
mut:
	page     voidptr
	pane     voidptr // the list's side
	find     voidptr
	chips    voidptr
	list     voidptr
	foot     voidptr
	side     voidptr // the card's, scrolled
	card     voidptr
	width    int
	soon     bool
	quiet    bool // the list is being drawn: what GTK selects meanwhile isn't a choice
	open     bool // the card is in front, where only one of the two fits
	keeper   string
	state    string // 'open', 'locked', 'out' (nobody signed in), '' while asked, else why it can't be read
	asked    int    // the number of the last look, so an older one's answer is left
	asking   bool   // and whether it is still to come
	filter   string = 'all'
	items    []PwItem
	most     int = 300 // rows drawn; the rest wait for a search or Show more
	breached map[string]int
	checking bool
	chosen   string // the login on the card
	notes    string // and its notes, asked for as it is chosen
	notes_of string
	see      []string // which of its secrets are shown: 'pass', 'code'
	secret   PwSecret
	until    u64 // when they are hidden again
	code_end u64
	fetching bool
	tick     u64
	editing  PwItem // the login in the form; its id is '' for a new one
	saving   bool
	boxes    map[string]voidptr // the form's, by what they hold; none while nothing is edited
}

const pw_shown_for = 120

// The filters: which, its name, its icon.
const pw_filters = [['all', 'All logins', 'key'], ['favorites', 'Favorites', 'bookmark'],
	['totp', 'With 2FA', 'shield'], ['passkey', 'With a passkey', 'passkey'], ['weak', 'Weak', 'alert'],
	['reused', 'Reused', 'copy'], ['breached', 'Breached', 'shield-alert']]

fn pw_passes(it PwItem, filter string, breached map[string]int) bool {
	return match filter {
		'favorites' { it.favorite }
		'totp' { it.totp }
		'passkey' { it.passkey }
		'weak' { it.weak }
		'reused' { it.reused }
		'breached' { breached[it.id] > 0 }
		else { true }
	}
}

fn passwords_show() {
	if app.pw.page == unsafe { nil } {
		passwords_page()
	}
	if app.pw.keeper != keeper() {
		pw_forget_all()
		app.pw.keeper = keeper()
		app.pw.filter = 'all'
	}
	passwords_load()
	passwords_fill()
	C.gtk_stack_set_visible_child_name(app.stack, c'passwords')
	if focus_held(app.pw.page, unsafe { nil }) == '' {
		C.gtk_widget_grab_focus(app.pw.find)
	}
}

fn passwords_page() {
	page := hbox(0)
	add_class(page, 'setpage')
	app.pw.pane = vbox(8)
	add_class(app.pw.pane, 'setnav')
	head := hbox(6)
	name := label('')
	says(name, 'label', 'Passwords')
	add_class(name, 'setname')
	pack(head, name, true, 0)
	add := page_button('Add login', 'plus', 'pw-add', on_pw_add)
	C.gtk_widget_set_valign(add, C.GTK_ALIGN_START)
	pack(head, add, false, 0)
	if core_available() {
		gen := page_button('Generate', 'key', 'pw-gen-toggle', on_pw_gen_toggle)
		C.gtk_widget_set_valign(gen, C.GTK_ALIGN_START)
		pack(head, gen, false, 0)
	}
	pack(app.pw.pane, head, false, 0)
	app.pw.find = C.gtk_entry_new()
	pack(app.pw.pane, find_box(app.pw.find, 'Search passwords', 'pw-find'), false, 0)
	app.pw.chips = vbox(0)
	pack(app.pw.pane, app.pw.chips, false, 0)
	app.pw.list = C.gtk_list_box_new()
	add_class(app.pw.list, 'pick')
	C.gtk_list_box_set_selection_mode(app.pw.list, C.GTK_SELECTION_BROWSE)
	pack(app.pw.pane, scrolled(app.pw.list), true, 0)
	app.pw.foot = vbox(6)
	pack(app.pw.pane, app.pw.foot, false, 0)
	C.gtk_box_pack_start(page, app.pw.pane, 0, 1, 0)
	app.pw.card = page_body(14)
	app.pw.side = page_scroll(app.pw.card)
	pack(page, app.pw.side, true, 0)
	app.pw.page = page
	connect(app.pw.find, 'changed', on_pw_find, unsafe { nil })
	connect(app.pw.find, 'key-press-event', on_pw_find_key, unsafe { nil })
	connect(app.pw.list, 'key-press-event', on_pw_list_key, unsafe { nil })
	connect(app.pw.list, 'row-selected', on_pw_row, unsafe { nil })
	connect(app.pw.list, 'row-activated', on_pw_open, unsafe { nil })
	connect(page, 'size-allocate', on_pw_size, unsafe { nil })
	C.gtk_stack_add_named(app.stack, page, c'passwords')
	C.gtk_widget_show_all(page)
}

fn on_pw_size(_ voidptr, a &C.GtkAllocation, _ voidptr) {
	if a.width != app.pw.width {
		if is_narrow(a.width) != is_narrow(app.pw.width) {
			passwords_soon() // its card is laid out another way, and has Back
		}
		app.pw.width = a.width
		// Not while GTK is handing out sizes.
		C.g_idle_add(on_pages_sized, unsafe { nil })
	}
}

fn on_pages_sized(_ voidptr) int {
	if app.pw.page != unsafe { nil } {
		// Where there is nothing to list, the card says why, and what to do.
		panes(app.pw.pane, app.pw.side, app.pw.width, !(app.pw.open || app.pw.boxes.len > 0 || app.pw.state != 'open'))
		page_margins(app.pw.card, app.pw.width - if is_narrow(app.pw.width) { 0 } else { pane_wide }, 560)
	}
	if app.dl.page != unsafe { nil } {
		panes(app.dl.side, app.dl.main, app.dl.width, app.dl.open)
		page_margins(app.dl.body, app.dl.width - if is_narrow(app.dl.width) || app.downloads.len == 0 { 0 } else { pane_wide }, 640)
		if app.downloads.len == 0 {
			C.gtk_widget_hide(app.dl.side)
		}
	}
	return 0
}

fn on_pw_find(_ voidptr, _ voidptr) {
	app.pw.most = 300
	passwords_fill()
}

fn on_pw_find_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if ev.keyval != u32(C.GDK_KEY_Down) {
		return 0
	}
	focus_row(app.pw.list)
	return 1
}

fn on_pw_list_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if !is_enter(ev) {
		return 0
	}
	on_pw_open(unsafe { nil }, unsafe { nil }, unsafe { nil })
	C.gtk_widget_child_focus(app.pw.side, C.GTK_DIR_TAB_FORWARD)
	return 1
}

fn on_pw_row(_ voidptr, row voidptr, _ voidptr) {
	if !app.pw.quiet && row != unsafe { nil } {
		pw_choose(get_str(row, c'id'))
	}
}

fn on_pw_open(_ voidptr, _ voidptr, _ voidptr) {
	app.pw.open = is_narrow(app.pw.width) && app.pw.chosen != ''
	on_pages_sized(unsafe { nil })
}

fn on_pw_back(_ voidptr, _ voidptr) {
	app.pw.open = false
	pw_hide()
	on_pages_sized(unsafe { nil })
	focus_row(app.pw.list)
}

// Puts a login on the card. Its notes aren't in the list, so they are asked for.
fn pw_choose(id string) {
	if app.pw.chosen != id {
		app.pw.chosen = id
		pw_hide()
	}
	if app.pw.notes_of == id {
		return
	}
	app.pw.notes_of, app.pw.notes = id, ''
	if id == '' || keeper() != 'bitwarden' {
		return
	}
	core_do(json2.encode({'op': 'vault_entry', 'id': id}), fn [id] (out string, fail string) {
		if app.pw.notes_of == id && app.pw.state == 'open' {
			all := pw_said(out, fail) or { return }
			app.pw.notes = jstr(all['notes'] or { json2.null })
			passwords_soon()
		}
	})
}

fn on_pw_filter(b voidptr, _ voidptr) {
	app.pw.filter = get_str(b, c'filter')
	app.pw.most = 300
	passwords_soon()
}

fn on_pw_more(_ voidptr, _ voidptr) {
	app.pw.most += 300
	passwords_soon()
}

fn passwords_soon() {
	if !app.pw.soon && app.pw.page != unsafe { nil } {
		app.pw.soon = true
		C.g_idle_add(on_passwords_soon, unsafe { nil })
	}
}

fn on_passwords_soon(_ voidptr) int {
	passwords_fill()
	return 0
}

// Everything read from the keeper is let go: locked, signed out, or another keeper chosen.
fn pw_forget_all() {
	app.pw.items = []PwItem{}
	app.pw.breached = map[string]int{}
	app.pw.state, app.pw.chosen, app.pw.notes, app.pw.notes_of = '', '', '', ''
	app.pw.open = false
	pw_form_close()
	pw_hide()
}

// Reads the list again. The Bitwarden one comes from the core, which may be busy, off this thread.
fn passwords_load() {
	if app.pw.page == unsafe { nil } {
		return
	}
	app.pw.asked++
	n := app.pw.asked
	app.pw.asking = keeper() == 'bitwarden'
	if keeper() in ['app', 'extension'] {
		pw_forget_all()
		app.pw.state = 'elsewhere'
		passwords_soon()
		return
	}
	if keeper() != 'bitwarden' {
		app.pw.items = load_accounts().map(PwItem{
			id:   '${it.host} ${it.user}'
			host: it.host
			user: it.user
		})
		app.pw.state = 'open'
		passwords_soon()
		return
	}
	core_do('{"op":"vault_search","text":""}', fn [n] (out string, fail string) {
		if n != app.pw.asked {
			return
		}
		app.pw.asking = false
		_, why := bw_answer(['search'], if fail == '' { out } else { '{"error":${json2.encode(fail)}}' })
		if why != '' {
			pw_forget_all()
			app.pw.state = if why == 'locked' && !bw_status().bw_connected { 'out' } else { why }
		} else {
			items := jarr(jat(json2.decode[json2.Any](out) or { json2.null }, 'items'))
			yes := fn (it json2.Any, key string) bool {
				return jbool(jat(it, key)) or { false }
			}
			app.pw.items = items.map(PwItem{
				id:       jstr(jat(it, 'id'))
				name:     jstr(jat(it, 'name'))
				host:     jstr(jat(it, 'host'))
				url:      jstr(jat(it, 'url'))
				user:     jstr(jat(it, 'user'))
				favorite: yes(it, 'favorite')
				totp:     yes(it, 'has_totp')
				passkey:  yes(it, 'has_passkey')
				weak:     yes(it, 'is_weak')
				reused:   yes(it, 'is_reused')
			})
			app.pw.state = 'open'
			app.pw.notes_of = '' // they may have changed too
		}
		passwords_soon()
	})
}

// Once a minute: a vault that locked itself takes its list off the page. Asking its state, unlike
// listing it, doesn't put its lock off.
fn passwords_watch() {
	if app.pw.items.len > 0 && app.pw.keeper == 'bitwarden' && !bw_status().bw_unlocked {
		passwords_load()
	}
}

fn passwords_fill() {
	app.pw.soon = false
	if app.pw.page == unsafe { nil } {
		return
	}
	held := focus_held(app.pw.page, app.pw.find)
	bw := keeper() == 'bitwarden'
	open := app.pw.state == 'open'
	found := app.pw.items.filter(matches(entry_text(app.pw.find), '${it.name} ${it.host} ${it.user}'))
	shown := found.filter(pw_passes(it, app.pw.filter, app.pw.breached))
	// One just saved isn't in the list until it has come again.
	if app.pw.boxes.len == 0 && open && !app.pw.asking && !shown.any(it.id == app.pw.chosen) {
		app.pw.chosen = if shown.len > 0 { shown[0].id } else { '' }
		pw_hide()
		app.pw.soon = false
	}
	pw_choose(app.pw.chosen)

	// The filters that would leave something; the keyring knows nothing to filter by.
	clear(app.pw.chips)
	if bw && open {
		chips := flow()
		for f in pw_filters {
			n := found.filter(pw_passes(it, f[0], app.pw.breached)).len
			if n == 0 && f[0] !in ['all', app.pw.filter] {
				continue
			}
			b := C.gtk_button_new()
			line := hbox(5)
			pack(line, label(tr(f[1])), false, 0)
			count := label(n.str())
			add_class(count, 'count')
			part_name(count, 'pw-count ${f[0]}')
			pack(line, count, false, 0)
			C.gtk_container_add(b, line)
			add_class(b, 'pick')
			set_class(b, 'on', f[0] == app.pw.filter)
			pointer(b)
			set_str(b, c'filter', f[0])
			part_name(b, 'pw-filter ${f[0]}')
			connect(b, 'clicked', on_pw_filter, unsafe { nil })
			C.gtk_container_add(chips, b)
		}
		pack(app.pw.chips, chips, false, 0)
	}
	C.gtk_widget_show_all(app.pw.chips)

	app.pw.quiet = true
	clear(app.pw.list)
	for it in shown#[..app.pw.most] {
		row := pw_row(it)
		C.gtk_container_add(app.pw.list, row)
		if it.id == app.pw.chosen {
			C.gtk_list_box_select_row(app.pw.list, row)
		}
	}
	C.gtk_widget_show_all(app.pw.list)
	app.pw.quiet = false

	clear(app.pw.foot)
	if shown.len > app.pw.most {
		pack(app.pw.foot, page_button('Show more', 'down', 'pw-more', on_pw_more), false, 0)
	}
	if open && app.pw.items.len > 0 && shown.len == 0 {
		pack(app.pw.foot, wrapped(tr('No logins match this filter.'), 'setdesc', 30), false, 0)
	}
	if bw && open {
		f := flow()
		C.gtk_container_add(f, page_button('Sync', 'reload', 'pw-sync', on_bw_sync))
		C.gtk_container_add(f, page_button('Lock', 'lock', 'pw-lock', on_bw_lock))
		check := page_button(if app.pw.checking { 'Checking…' } else { 'Check breaches (HIBP)' }, 'shield-alert',
			'pw-breaches', on_pw_breaches)
		says_once(check, 'Have I Been Pwned checks only the first 5 characters of a SHA-1 hash.')
		C.gtk_container_add(f, check)
		pack(app.pw.foot, f, false, 0)
	}
	C.gtk_widget_show_all(app.pw.foot)
	// What is being typed is never drawn over; the list waits for it.
	C.gtk_widget_set_sensitive(app.pw.pane, gb(open && app.pw.boxes.len == 0))
	if app.pw.boxes.len == 0 {
		pw_card()
	}
	on_pages_sized(unsafe { nil })
	focus_again(app.pw.page, held)
}

fn pw_card() {
	clear(app.pw.card)
	if app.vault_save.pass != '' {
		pack(app.pw.card, pw_pending_card(), false, 0)
	}
	if app.pw_gen_open && core_available() {
		pack(app.pw.card, pw_generator_card(), false, 0)
	}
	ask := fn () voidptr {
		return page_button('Open password settings', 'settings', 'pw-unlock', on_pw_settings)
	}
	it := app.pw.items.filter(it.id == app.pw.chosen)[0] or { PwItem{} }
	if app.pw.state != 'open' {
		if app.pw.state != '' {
			pack(app.pw.card, match app.pw.state {
				'locked' {
					empty_state('lock', tr('Vault is locked'), tr('Unlock your vault to view, add, or audit saved logins.'), ask())
				}
				'out' {
					empty_state('lock', tr('Sign in to Bitwarden or Vaultwarden in Settings › Passwords'), '', ask())
				}
				// An app or an extension has its own window, and lists only what a page asks for.
				'elsewhere' {
					empty_state('key', tr('Who keeps your passwords'), tr(if keeper() == 'app' { 'A password manager app' } else { 'A password manager extension' }), ask())
				}
				'missing' {
					empty_state('lock', 'Install libantarjala_core.so for direct Bitwarden / Vaultwarden sign-in', '', ask())
				}
				else {
					empty_state('alert', 'Bitwarden: ${app.pw.state}', '', ask())
				}
			}, false, 0)
		}
	} else if app.pw.items.len == 0 {
		pack(app.pw.card, empty_state('key', tr('No saved logins yet'), tr('Sign in to a site or add logins in your vault'),
			unsafe { nil }), false, 0)
	} else if it.id != '' {
		pw_card_of(it)
	}
	C.gtk_widget_show_all(app.pw.card)
}

fn pw_pending_card() voidptr {
	p := app.vault_save
	box := vbox(8)
	add_class(box, 'setbox')
	head := label(tr('Pending password'))
	add_class(head, 'settitle')
	pack(box, head, false, 0)
	who := if p.user == '' { tr('this sign-in') } else { p.user }
	site := p.host.trim_string_left('www.')
	sub := wrapped('${site} · ${who}', 'setdesc', 48)
	C.gtk_label_set_xalign(sub, 0)
	pack(box, sub, false, 0)
	acts := hbox(6)
	verb := if p.is_update { 'Update' } else { 'Save' }
	save_btn := page_button(verb, 'check', 'pw-pending-save', on_pw_pending_save)
	add_class(save_btn, 'primary')
	pack(acts, save_btn, false, 0)
	pack(acts, page_button('Edit', 'pen', 'pw-pending-edit', on_pw_pending_edit), false, 0)
	pack(acts, page_button('Close', 'close', 'pw-pending-dismiss', on_pw_pending_dismiss), false, 0)
	pack(box, acts, false, 0)
	return box
}

fn on_pw_pending_save(_ voidptr, _ voidptr) {
	commit_pending_save()
}

fn on_pw_pending_edit(_ voidptr, _ voidptr) {
	p := app.vault_save
	if p.pass == '' {
		return
	}
	// An existing login is opened whole, or saving it would empty what isn't shown here.
	if p.existing_id != '' && keeper() == 'bitwarden' {
		pw_edit(PwItem{id: p.existing_id, host: p.host, user: p.user}, p.pass)
		return
	}
	pw_form(PwItem{
		id:   p.existing_id
		host: p.host
		url:  p.url
		user: p.user
	}, {
		'name': p.host.trim_string_left('www.')
		'site': p.url
		'user': p.user
		'pass': p.pass
	})
}

fn on_pw_pending_dismiss(_ voidptr, _ voidptr) {
	clear_pending_save()
}

fn on_pw_gen_toggle(_ voidptr, _ voidptr) {
	app.pw_gen_open = !app.pw_gen_open
	if app.pw_gen_open && app.pw_gen_preview == '' {
		pw_gen_refresh()
	}
	passwords_soon()
}

fn pw_gen_chip(text string, on bool, part string, val string, cb fn (voidptr, voidptr)) voidptr {
	b := C.gtk_button_new_with_label(cs(tr(text)))
	add_class(b, 'pick')
	set_class(b, 'on', on)
	pointer(b)
	set_str(b, c'val', val)
	part_name(b, part)
	connect(b, 'clicked', cb, unsafe { nil })
	return b
}

fn pw_generator_card() voidptr {
	s := app.settings
	is_phrase := s.gen_mode == 'passphrase'
	box := vbox(8)
	add_class(box, 'setbox')
	head := hbox(6)
	pack(head, pw_gen_chip('Password', !is_phrase, 'gen-mode-pass', 'password', on_gen_mode), false, 0)
	pack(head, pw_gen_chip('Passphrase', is_phrase, 'gen-mode-phrase', 'passphrase', on_gen_mode), false, 0)
	bits := label(if app.pw_gen_bits > 0 { '~${app.pw_gen_bits} bits' } else { '' })
	add_class(bits, 'setdesc')
	C.gtk_box_pack_end(head, bits, 0, 0, 0)
	pack(box, head, false, 0)
	preview := wrapped(app.pw_gen_preview, 'settitle', 44)
	C.gtk_label_set_xalign(preview, 0)
	C.gtk_label_set_selectable(preview, 1)
	part_name(preview, 'gen-preview')
	pack(box, preview, false, 0)
	opts := flow()
	if is_phrase {
		for w in ['4', '5', '6', '8'] {
			C.gtk_container_add(opts, pw_gen_chip(w, s.gen_words.str() == w, 'gen-words-${w}', w, on_gen_words))
		}
		for sep in [['-', '-'], ['.', '.'], ['_', '_'], [' ', 'Space']] {
			C.gtk_container_add(opts, pw_gen_chip(sep[1], s.gen_separator == sep[0], 'gen-sep-${sep[1]}', sep[0], on_gen_sep))
		}
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_capitalize { 'A–z ✓' } else { 'A–z' }, s.gen_capitalize, 'gen-cap', 'cap', on_gen_toggle))
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_include_number { '0–9 ✓' } else { '0–9' }, s.gen_include_number, 'gen-num', 'num', on_gen_toggle))
	} else {
		for ln in ['12', '16', '20', '24', '32'] {
			C.gtk_container_add(opts, pw_gen_chip(ln, s.gen_length.str() == ln, 'gen-len-${ln}', ln, on_gen_len))
		}
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_upper { 'A–Z ✓' } else { 'A–Z' }, s.gen_upper, 'gen-upper', 'upper', on_gen_toggle))
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_lower { 'a–z ✓' } else { 'a–z' }, s.gen_lower, 'gen-lower', 'lower', on_gen_toggle))
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_digits { '0–9 ✓' } else { '0–9' }, s.gen_digits, 'gen-digits', 'digits', on_gen_toggle))
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_symbols { '!@# ✓' } else { '!@#' }, s.gen_symbols, 'gen-sym', 'sym', on_gen_toggle))
		C.gtk_container_add(opts, pw_gen_chip(if s.gen_avoid_ambiguous { 'Clear ✓' } else { 'Clear' }, s.gen_avoid_ambiguous, 'gen-amb', 'amb', on_gen_toggle))
	}
	pack(box, opts, false, 0)
	acts := hbox(6)
	pack(acts, page_button('Regenerate', 'reload', 'gen-regen', on_gen_regen), false, 0)
	pack(acts, page_button('Copy', 'copy', 'gen-copy', on_gen_copy), false, 0)
	use_btn := page_button('Use', 'check', 'gen-use', on_gen_use)
	add_class(use_btn, 'primary')
	pack(acts, use_btn, false, 0)
	pack(box, acts, false, 0)
	return box
}

fn on_gen_mode(b voidptr, _ voidptr) {
	app.settings.gen_mode = get_str(b, c'val')
	pw_gen_refresh()
	save_soon()
	passwords_soon()
}

fn on_gen_words(b voidptr, _ voidptr) {
	n := get_str(b, c'val').int()
	if n > 0 {
		app.settings.gen_words = n
	}
	pw_gen_refresh()
	save_soon()
	passwords_soon()
}

fn on_gen_sep(b voidptr, _ voidptr) {
	app.settings.gen_separator = get_str(b, c'val')
	pw_gen_refresh()
	save_soon()
	passwords_soon()
}

fn on_gen_len(b voidptr, _ voidptr) {
	n := get_str(b, c'val').int()
	if n > 0 {
		app.settings.gen_length = n
	}
	pw_gen_refresh()
	save_soon()
	passwords_soon()
}

fn on_gen_toggle(b voidptr, _ voidptr) {
	match get_str(b, c'val') {
		'cap' { app.settings.gen_capitalize = !app.settings.gen_capitalize }
		'num' { app.settings.gen_include_number = !app.settings.gen_include_number }
		'upper' { app.settings.gen_upper = !app.settings.gen_upper }
		'lower' { app.settings.gen_lower = !app.settings.gen_lower }
		'digits' { app.settings.gen_digits = !app.settings.gen_digits }
		'sym' { app.settings.gen_symbols = !app.settings.gen_symbols }
		'amb' { app.settings.gen_avoid_ambiguous = !app.settings.gen_avoid_ambiguous }
		else {}
	}
	pw_gen_refresh()
	save_soon()
	passwords_soon()
}

fn on_gen_regen(_ voidptr, _ voidptr) {
	pw_gen_refresh()
	passwords_soon()
}

fn on_gen_copy(_ voidptr, _ voidptr) {
	if app.pw_gen_preview != '' {
		copy_secret(app.pw_gen_preview)
	}
}

fn on_gen_use(_ voidptr, _ voidptr) {
	if app.pw_gen_preview == '' {
		pw_gen_refresh()
	}
	made := app.pw_gen_preview
	if made == '' {
		return
	}
	if app.pw.boxes.len > 0 {
		e := app.pw.boxes['pass'] or { return }
		C.gtk_entry_set_text(e, cs(made))
		C.gtk_entry_set_visibility(e, 1)
	} else {
		pw_form(PwItem{}, {'pass': made})
	}
}

fn pw_name(it PwItem) string {
	return if it.name != '' {
		it.name
	} else if it.host != '' {
		it.host.trim_string_left('www.')
	} else {
		it.user
	}
}

// The chosen login: a line for each thing it holds, with what can be done to it.
fn pw_card_of(it PwItem) {
	if is_narrow(app.pw.width) {
		back := page_button('Back', 'back', 'pw-back', on_pw_back)
		C.gtk_widget_set_halign(back, C.GTK_ALIGN_START)
		pack(app.pw.card, back, false, 0)
	}
	head := wrapped(pw_name(it), 'sethead', 40)
	part_name(head, 'pw-name')
	pack(app.pw.card, head, false, 0)
	marks := flow()
	if it.totp {
		C.gtk_container_add(marks, badge('2FA', 'shield', ''))
	}
	if it.passkey {
		C.gtk_container_add(marks, badge(tr('Passkey'), 'passkey', ''))
	}
	if it.weak {
		C.gtk_container_add(marks, badge(tr('Weak'), 'alert', 'warn'))
	}
	if it.reused {
		C.gtk_container_add(marks, badge(tr('Reused'), 'alert', 'warn'))
	}
	n := app.pw.breached[it.id]
	if n > 0 {
		C.gtk_container_add(marks, badge(fill('Breached ({n})', {'n': n.str()}), 'shield-alert', 'danger'))
	}
	if children_of(marks).len > 0 {
		pack(app.pw.card, marks, false, 0)
	}

	box := vbox(0)
	add_class(box, 'setbox', 'fields')
	copier := fn (part string, tip string) voidptr {
		b := page_button('Copy', 'copy', 'pw-copy ${part}', on_pw_copy)
		says_once(b, tip)
		set_str(b, c'part', part)
		return b
	}
	see := fn (part string) voidptr {
		on := part in app.pw.see
		b := page_button(if on { 'Hide' } else { 'Reveal' }, if on { 'eye-off' } else { 'eye' }, 'pw-see ${part}', on_pw_see)
		set_str(b, c'part', part)
		return b
	}
	if it.host != '' {
		pack(box, row_line('Site', pw_value(it.host, 'pw-host'), [copier('site', 'Copy link')]), false, 0)
	}
	if it.user != '' {
		pack(box, row_line('Username', pw_value(it.user, 'pw-user'), [copier('user', 'Copy username')]), false, 0)
	}
	pack(box, row_line('Password', pw_value(if 'pass' in app.pw.see { app.pw.secret.pass } else { '••••••••' }, 'pw-pass'),
		[see('pass'), copier('pass', 'Copy Password')]), false, 0)
	if it.totp {
		pack(box, row_line('2FA', pw_code(), [see('code'), copier('code', 'Copy TOTP')]), false, 0)
	}
	if app.pw.notes != '' {
		pack(box, row_line('Notes', pw_value(app.pw.notes, 'pw-notes'), []), false, 0)
	}
	add_class(children_of(box).last(), 'last')
	pack(app.pw.card, box, false, 0)
	acts := hbox(6)
	pack(acts, page_button('Edit', 'pen', 'pw-edit', on_pw_edit), false, 0)
	pack(acts, page_button('Delete', 'trash', 'pw-delete', on_pw_delete), false, 0)
	pack(app.pw.card, acts, false, 0)
}

fn pw_value(text string, name string) voidptr {
	l := wrapped(text, 'settitle', 30)
	C.gtk_label_set_xalign(l, 0)
	part_name(l, name)
	return l
}

// The 2FA code in two halves, with the time it has left.
fn pw_code() voidptr {
	if 'code' !in app.pw.see || app.pw.secret.code == '' {
		return pw_value('••• •••', 'pw-code')
	}
	left := pw_code_left()
	line := hbox(8)
	code := label(code_halves(app.pw.secret.code))
	add_class(code, 'settitle')
	C.gtk_widget_set_direction(code, C.GTK_TEXT_DIR_LTR)
	part_name(code, 'pw-code')
	pack(line, code, false, 0)
	pack(line, thin_bar('pw-bar', f64(int_min(left, 30)) / 30), false, 0)
	secs := label(fill('{n} s', {'n': left.str()}))
	add_class(secs, 'setdesc')
	part_name(secs, 'pw-left')
	pack(line, secs, false, 0)
	set_class(line, 'danger', left <= 5)
	part_name(line, 'pw-line')
	return line
}

// A tooltip on something drawn again each time (`says` is for what is made once).
fn says_once(w voidptr, en string) {
	C.gtk_widget_set_tooltip_text(w, cs(tr(en)))
}

fn badge(text string, glyph string, kind string) voidptr {
	b := hbox(3)
	add_class(b, 'badge')
	if kind != '' {
		add_class(b, kind)
	}
	if glyph != '' {
		pack(b, drawn(glyph, 11), false, 0)
	}
	pack(b, label(text), false, 0)
	C.gtk_widget_set_valign(b, C.GTK_ALIGN_CENTER)
	part_name(b, 'pw-badge ${text}')
	return b
}

// A login in the list: two lines, and small marks for what else it has.
fn pw_row(it PwItem) voidptr {
	r := C.gtk_list_box_row_new()
	set_str(r, c'id', it.id)
	part_name(r, 'pw-row ${it.name} ${it.host} ${it.user};')
	line := hbox(6)
	words := vbox(1)
	t := label(pw_name(it))
	add_class(t, 'settitle')
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_END)
	pack(words, t, false, 0)
	sub := if it.user != '' { it.user } else { it.host }
	if sub != '' && sub != pw_name(it) {
		s := label(sub)
		add_class(s, 'setdesc')
		C.gtk_label_set_ellipsize(s, C.PANGO_ELLIPSIZE_END)
		pack(words, s, false, 0)
	}
	pack(line, words, true, 0)
	mark := fn [line] (text string, glyph string, kind string) {
		m := drawn(glyph, 13)
		add_class(m, 'setglyph', kind)
		says_once(m, text)
		C.gtk_widget_set_valign(m, C.GTK_ALIGN_CENTER)
		pack(line, m, false, 0)
	}
	if app.pw.breached[it.id] > 0 {
		mark('Breached', 'shield-alert', 'danger')
	} else if it.weak || it.reused {
		mark(if it.weak { 'Weak' } else { 'Reused' }, 'alert', 'warn')
	}
	if it.passkey {
		mark('Passkey', 'passkey', 'plain')
	}
	if it.totp {
		mark('2FA', 'shield', 'plain')
	}
	C.gtk_container_add(r, line)
	return r
}

fn code_halves(code string) string {
	half := (code.len + 1) / 2
	return '${code[..half]} ${code[half..]}'
}

fn pw_code_left() int {
	return if app.pw.code_end > now() { int(app.pw.code_end - now()) } else { 0 }
}

fn pw_chosen() ?PwItem {
	return app.pw.items.filter(it.id == app.pw.chosen)[0] or { return none }
}

// A login's secret, once: from the keyring here, from the core off this thread.
fn pw_get(it PwItem, then fn (s PwSecret)) {
	if keeper() != 'bitwarden' {
		pass := lookup_password(it.host, it.user) or {
			show_note("Your saved passwords are here, but their key can't be read. Unlock your device's keyring, then try again.")
			return
		}
		then(PwSecret{
			pass: pass
		})
		return
	}
	core_do(json2.encode({'op': 'vault_get', 'id': it.id}), fn [then] (out string, fail string) {
		all := pw_said(out, fail) or { return }
		then(PwSecret{
			pass: jstr(all['pass'] or { json2.null })
			code: jstr(all['totp'] or { json2.null })
			left: (all['totp_ttl'] or { json2.null }).int()
		})
	})
}

// The core's answer, or none once why not is said; a vault found locked takes its list off the page.
fn pw_said(out string, fail string) ?map[string]json2.Any {
	mut why := fail
	if why == '' {
		_, why = bw_answer(['entry'], out)
	}
	if why == '' {
		return jmap(json2.decode[json2.Any](out) or { json2.null })
	}
	say_fail(why)
	if why == 'locked' {
		passwords_load()
	}
	return none
}

fn on_pw_see(b voidptr, _ voidptr) {
	it := pw_chosen() or { return }
	part := get_str(b, c'part')
	if part in app.pw.see {
		app.pw.see = app.pw.see.filter(it != part)
		if app.pw.see.len == 0 {
			pw_hide()
		}
		passwords_soon()
		return
	}
	pw_get(it, fn [it, part] (s PwSecret) {
		// Another one is on the card by now.
		if app.pw.chosen != it.id || app.pw.boxes.len > 0 {
			return
		}
		if app.pw.see.len == 0 {
			app.pw.until = now() + pw_shown_for
			C.g_timeout_add_seconds(1, on_pw_tick, ptr(app.pw.tick))
		}
		if part !in app.pw.see {
			app.pw.see << part
		}
		pw_take(s)
	})
}

fn pw_take(s PwSecret) {
	app.pw.secret = s
	app.pw.code_end = now() + u64(s.left)
	passwords_soon()
}

fn pw_hide() {
	app.pw.see = []string{}
	app.pw.secret = PwSecret{}
	app.pw.fetching = false
	app.pw.tick++
	passwords_soon()
}

// Each second while something is revealed. Its code is asked for again only as it runs out: every ask puts
// the vault's own lock off, so all of it is hidden after two minutes, or as the page is left.
fn on_pw_tick(n voidptr) int {
	if num(n) != u64(uint(app.pw.tick)) {
		return 0
	}
	if now() >= app.pw.until || C.gtk_widget_get_mapped(app.pw.page) == 0 {
		pw_hide()
		return 0
	}
	if 'code' !in app.pw.see || app.pw.secret.code == '' || app.pw.fetching {
		return 1
	}
	left := pw_code_left()
	if left == 0 {
		it := pw_chosen() or { return 1 }
		tick := app.pw.tick
		app.pw.fetching = true
		pw_get(it, fn [tick] (s PwSecret) {
			if tick == app.pw.tick {
				app.pw.fetching = false
				pw_take(s)
			}
		})
		return 1
	}
	secs := C.search_named(app.pw.card, c'pw-left')
	if secs != unsafe { nil } {
		C.gtk_label_set_text(secs, cs(fill('{n} s', {'n': left.str()})))
		C.gtk_progress_bar_set_fraction(C.search_named(app.pw.card, c'pw-bar'), f64(int_min(left, 30)) / 30)
		set_class(C.search_named(app.pw.card, c'pw-line'), 'danger', left <= 5)
	}
	return 1
}

fn on_pw_copy(b voidptr, _ voidptr) {
	it := pw_chosen() or { return }
	part := get_str(b, c'part')
	if part in ['site', 'user'] {
		C.gtk_clipboard_set_text(clipboard(), cs(if part == 'user' { it.user } else if it.url != '' { it.url } else { it.host }), -1)
		show_note('Copied')
		return
	}
	pw_get(it, fn [part] (s PwSecret) {
		if part == 'pass' {
			copy_secret(s.pass)
		} else if s.code != '' {
			copy_secret(s.code)
			show_note(fill('Copied. This code works for {n} more seconds.', {'n': s.left.str()}))
		}
	})
}

fn on_pw_settings(_ voidptr, _ voidptr) {
	open_settings_at('passwords')
}

fn on_pw_breaches(_ voidptr, _ voidptr) {
	if app.pw.checking {
		return
	}
	app.pw.checking = true
	passwords_soon()
	core_do('{"op":"vault_hibp_check"}', fn (out string, fail string) {
		app.pw.checking = false
		passwords_soon()
		all := pw_said(out, fail) or { return }
		app.pw.breached = map[string]int{}
		for id, n in jmap(all['results'] or { json2.null }) {
			app.pw.breached[id] = n.int()
		}
		n := (all['breached'] or { json2.null }).int()
		show_note(if n > 0 { fill('Found {n} breached passwords', {'n': n.str()}) } else { tr('No breached passwords found') })
	})
}

fn on_pw_delete(_ voidptr, _ voidptr) {
	it := pw_chosen() or { return }
	bw := keeper() == 'bitwarden'
	site := if it.host != '' { it.host.trim_string_left('www.') } else { it.name }
	who := if it.user != '' { it.user } else { it.name }
	show_offer(fill('Delete the login for {who} on {site}?', {'who': who, 'site': site}), 'Delete')
	C.gtk_widget_grab_focus(app.offer_yes)
	app.offer_do = fn [it, bw] () {
		// The question was about this keeper's login.
		if bw != (keeper() == 'bitwarden') {
			return
		}
		if !bw {
			forget_password(it.host, it.user)
			pw_gone(it.id)
			return
		}
		core_do(json2.encode({'op': 'vault_delete', 'id': it.id}), fn [it] (out string, fail string) {
			pw_said(out, fail) or { return }
			pw_gone(it.id)
			show_note('Deleted from Bitwarden')
		})
	}
}

fn pw_gone(id string) {
	if app.pw.editing.id == id {
		pw_form_close()
	}
	app.pw.open = false
	passwords_load()
}

// ---- the form for a new login and a changed one ----

fn on_pw_add(_ voidptr, _ voidptr) {
	pw_form(PwItem{}, map[string]string{})
}

fn on_pw_edit(_ voidptr, _ voidptr) {
	it := pw_chosen() or { return }
	if keeper() != 'bitwarden' {
		// Without the password there is nothing to move, so the form stays shut.
		pw_get(it, fn [it] (s PwSecret) {
			pw_form(it, {'site': it.host, 'user': it.user, 'pass': s.pass})
		})
		return
	}
	pw_edit(it, '')
}

// A Bitwarden login as it is now, in the form; `pass` is a new password to put in it.
fn pw_edit(it PwItem, pass string) {
	core_do(json2.encode({'op': 'vault_entry', 'id': it.id}), fn [it, pass] (out string, fail string) {
		all := pw_said(out, fail) or { return }
		mut was := map[string]string{}
		for part, key in {'name': 'name', 'site': 'url', 'user': 'user', 'pass': 'pass', 'totp': 'totp', 'notes': 'notes'} {
			was[part] = jstr(all[key] or { json2.null })
		}
		if pass != '' {
			was['pass'] = pass
		}
		pw_form(PwItem{
			...it
			url:      was['site']
			favorite: jbool(all['favorite'] or { json2.null }) or { it.favorite }
		}, was)
	})
}

fn pw_form_close() {
	app.pw.editing = PwItem{}
	app.pw.saving = false
	app.pw.boxes = map[string]voidptr{}
	passwords_soon()
}

// The card's lines as boxes, drawn once as they open. Only what the keeper can keep is asked for: the
// keyring has a site, a user name and a password.
fn pw_form(it PwItem, was map[string]string) {
	// A lock, or another keeper, came before the answer did.
	if app.pw.state != 'open' {
		return
	}
	pw_hide()
	app.pw.boxes = map[string]voidptr{}
	app.pw.editing = it
	mut parts := [['name', 'Name'], ['site', 'Site'], ['user', 'Username'], ['pass', 'Password'],
		['totp', '2FA secret (optional)'], ['notes', 'Notes (optional)']]
	if keeper() != 'bitwarden' {
		parts = parts[1..4].clone()
	}
	clear(app.pw.card)
	head := label(tr(if it.id == '' { 'Add login' } else { 'Edit login' }))
	add_class(head, 'sethead')
	pack(app.pw.card, head, false, 0)
	box := vbox(0)
	add_class(box, 'setbox', 'fields')
	for p in parts {
		mut e := unsafe { nil }
		mut controls := []voidptr{}
		if p[0] == 'notes' {
			// More than one line, so not an entry.
			e = C.gtk_text_view_new()
			C.gtk_text_view_set_wrap_mode(e, C.GTK_WRAP_WORD_CHAR)
			C.gtk_text_view_set_accepts_tab(e, 0)
			C.gtk_widget_set_size_request(e, -1, 54)
		} else {
			e = C.gtk_entry_new()
			C.gtk_entry_set_width_chars(e, 8)
			connect(e, 'activate', on_pw_save, unsafe { nil })
		}
		if p[0] in ['pass', 'totp'] {
			C.gtk_entry_set_visibility(e, 0)
			eye := page_button('Show', 'eye', 'pw-show ${p[0]}', on_pw_show)
			set_str(eye, c'part', p[0])
			controls << eye
		}
		if p[0] == 'pass' && core_available() {
			controls << page_button('Generate', 'key', 'pw-generate', on_pw_generate)
		}
		put_text(e, was[p[0]])
		part_name(e, 'pw-in ${p[0]}')
		app.pw.boxes[p[0]] = e
		// GTK draws no border round a text view, so the box round it has one.
		mut field := e
		if p[0] == 'notes' {
			field = vbox(0)
			add_class(field, 'area')
			pack(field, e, true, 0)
			connect(e, 'focus-in-event', on_find_focus, voidptr(1))
			connect(e, 'focus-out-event', on_find_focus, unsafe { nil })
		}
		pack(box, row_line(p[1], field, controls), false, 0)
	}
	add_class(children_of(box).last(), 'last')
	pack(app.pw.card, box, false, 0)
	say := wrapped('', 'setdesc', 60)
	add_class(say, 'danger')
	part_name(say, 'pw-say')
	app.pw.boxes['say'] = say
	C.gtk_widget_set_no_show_all(say, 1)
	pack(app.pw.card, say, false, 0)
	acts := hbox(6)
	save := page_button('Save', 'check', 'pw-save', on_pw_save)
	add_class(save, 'primary')
	pack(acts, save, false, 0)
	pack(acts, page_button('Cancel', 'close', 'pw-cancel', on_pw_cancel), false, 0)
	if it.id != '' {
		C.gtk_box_pack_end(acts, page_button('Delete', 'trash', 'pw-delete', on_pw_delete), 0, 0, 0)
	}
	pack(app.pw.card, acts, false, 0)
	C.gtk_widget_set_sensitive(app.pw.card, 1)
	C.gtk_widget_show_all(app.pw.card)
	C.gtk_widget_set_sensitive(app.pw.pane, 0)
	on_pages_sized(unsafe { nil })
	C.gtk_widget_grab_focus(app.pw.boxes[parts[0][0]] or { return })
}

fn on_pw_show(b voidptr, _ voidptr) {
	e := app.pw.boxes[get_str(b, c'part')] or { return }
	C.gtk_entry_set_visibility(e, gb(C.gtk_entry_get_visibility(e) == 0))
}

fn on_pw_generate(_ voidptr, _ voidptr) {
	made := generated(generated_req())
	e := app.pw.boxes['pass'] or { return }
	if made != '' {
		C.gtk_entry_set_text(e, cs(made))
		C.gtk_entry_set_visibility(e, 1)
	}
}

fn on_pw_cancel(_ voidptr, _ voidptr) {
	if app.pw.saving {
		return
	}
	pw_form_close()
	passwords_fill()
	focus_row(app.pw.list)
}

// What the form says in `part`; '' where the keeper has no such field.
fn pw_typed(part string) string {
	return text_of(app.pw.boxes[part] or { return '' })
}

fn pw_say(why string) {
	l := app.pw.boxes['say'] or { return }
	C.gtk_label_set_text(l, cs(tr(why)))
	C.gtk_widget_set_no_show_all(l, 0)
	C.gtk_widget_show_all(l)
}

// What is asked of the core: `edit` gives a login all of the form, where an id alone gives it a new password.
struct PwSave {
	op       string = 'vault_save'
	id       string
	edit     bool
	name     string
	url      string
	user     string
	pass     string
	totp     string
	notes    string
	favorite bool
}

// A site as typed, as an address; one left as it was stays as it was.
fn pw_address(typed string, was string) string {
	return if typed == '' || typed == was || typed.contains('://') { typed } else { 'https://${typed}' }
}

// Whether the keyring may keep a login as `to`, and whether `old` goes once it has: never over another
// login, and never the one just stored.
fn pw_move(all []Account, old Account, to Account) (bool, bool) {
	return to == old || to !in all, old.host != '' && to != old
}

fn on_pw_save(_ voidptr, _ voidptr) {
	if app.pw.saving {
		return
	}
	it := app.pw.editing
	bw := keeper() == 'bitwarden'
	name, site, user, pass := pw_typed('name').trim_space(), pw_typed('site').trim_space(), pw_typed('user').trim_space(), pw_typed('pass')
	url := pw_address(site, it.url)
	h := host(url)
	if (bw && site == '' && name == '') || (!bw && h == '') {
		pw_say('Enter a site or name')
		return
	}
	taken := fill('There is already a login for {who} on {site}', {'who': user, 'site': h})
	if !bw {
		if pass == '' {
			pw_say('Enter a password')
			return
		}
		old, to := Account{it.host, it.user}, Account{h, user}
		free, goes := pw_move(load_accounts(), old, to)
		if !free {
			pw_say(taken)
			return
		}
		// The new one first: if the keyring won't have it, the old one is still there, and so is the form.
		if !keep_password(to.host, to.user, pass) || to !in load_accounts() {
			pw_say("The keyring didn't take it")
			return
		}
		if goes {
			forget_password(old.host, old.user)
		}
		pw_saved('${to.host} ${to.user}')
		return
	}
	// With no id the core would take a new login for a change to the one that has its site and name.
	if it.id == '' && h != '' && app.pw.items.any(it.host == h && it.user == user) {
		pw_say(taken)
		return
	}
	app.pw.saving = true
	C.gtk_widget_set_sensitive(app.pw.card, 0)
	core_do(json2.encode(PwSave{
		id:       it.id
		edit:     it.id != ''
		name:     name
		url:      url
		user:     user
		pass:     pass
		totp:     pw_typed('totp').trim_space()
		notes:    pw_typed('notes')
		favorite: it.favorite
	}), fn (out string, fail string) {
		// Shut meanwhile, by a lock or another keeper: there is no form to tell.
		if !app.pw.saving {
			return
		}
		app.pw.saving = false
		C.gtk_widget_set_sensitive(app.pw.card, 1)
		mut why := fail
		if why == '' {
			_, why = bw_answer(['save'], out)
		}
		if why == 'locked' {
			pw_say(fill('{name} is locked', {'name': 'Bitwarden'}))
		} else if why != '' {
			pw_say('Bitwarden: ${why}')
		} else {
			pw_saved(jstr(jat(json2.decode[json2.Any](out) or { json2.null }, 'id')))
		}
	})
}

fn pw_saved(id string) {
	if app.vault_save.pass != '' {
		h := host(pw_typed('site'))
		u := pw_typed('user').trim_space()
		if (h != '' && h == app.vault_save.host && u == app.vault_save.user)
			|| (app.vault_save.existing_id != '' && app.vault_save.existing_id == app.pw.editing.id) {
			clear_pending_save()
		}
	}
	pw_form_close()
	// The card shows it, once the list has it.
	app.pw.chosen, app.pw.notes_of = id, ''
	show_note('Login saved')
	passwords_load()
}

// ---- Downloads ----

struct Downloads {
mut:
	page   voidptr
	main   voidptr // the timeline's side, scrolled
	body   voidptr
	head   voidptr
	find   voidptr
	cards  voidptr // what is on its way
	list   voidptr
	side   voidptr // the chosen file's
	width  int
	soon   bool
	quiet  bool
	open   bool   // its card is in front, where only one of the two fits
	chosen string // its path
	// What is on its way: WebKit's own download, until it says it has finished.
	coming []&Coming
}

@[heap]
struct Coming {
	d    voidptr
	path string
	url  string
mut:
	part   int // of a hundred
	failed bool
}

fn coming_of(d voidptr) ?&Coming {
	return app.dl.coming.filter(it.d == d)[0] or { return none }
}

fn downloads_show() {
	if app.dl.page == unsafe { nil } {
		downloads_page()
	}
	downloads_fill()
	C.gtk_stack_set_visible_child_name(app.stack, c'downloads')
	if focus_held(app.dl.page, unsafe { nil }) == '' {
		C.gtk_widget_grab_focus(app.dl.find)
	}
}

fn downloads_page() {
	page := hbox(0)
	add_class(page, 'setpage')
	app.dl.body = page_body(14)
	app.dl.head = vbox(8)
	pack(app.dl.body, app.dl.head, false, 0)
	app.dl.find = C.gtk_entry_new()
	pack(app.dl.body, find_box(app.dl.find, 'Search downloads', 'dl-find'), false, 0)
	app.dl.cards = vbox(8)
	pack(app.dl.body, app.dl.cards, false, 0)
	app.dl.list = C.gtk_list_box_new()
	add_class(app.dl.list, 'pick')
	C.gtk_list_box_set_selection_mode(app.dl.list, C.GTK_SELECTION_BROWSE)
	C.gtk_list_box_set_header_func(app.dl.list, on_dl_header, unsafe { nil }, unsafe { nil })
	pack(app.dl.body, app.dl.list, false, 0)
	app.dl.main = page_scroll(app.dl.body)
	pack(page, app.dl.main, true, 0)
	app.dl.side = vbox(12)
	add_class(app.dl.side, 'setnav', 'end', 'setbody')
	C.gtk_box_pack_start(page, app.dl.side, 0, 1, 0)
	app.dl.page = page
	connect(app.dl.find, 'changed', on_dl_find, unsafe { nil })
	connect(app.dl.find, 'key-press-event', on_dl_find_key, unsafe { nil })
	connect(app.dl.list, 'key-press-event', on_dl_list_key, unsafe { nil })
	connect(app.dl.list, 'row-selected', on_dl_row, unsafe { nil })
	connect(app.dl.list, 'row-activated', on_dl_to_card, unsafe { nil })
	connect(page, 'size-allocate', on_dl_size, unsafe { nil })
	C.gtk_stack_add_named(app.stack, page, c'downloads')
	C.gtk_widget_show_all(page)
}

fn on_dl_find(_ voidptr, _ voidptr) {
	downloads_fill()
}

fn on_dl_find_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if ev.keyval != u32(C.GDK_KEY_Down) {
		return 0
	}
	focus_row(app.dl.list)
	return 1
}

fn on_dl_list_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if !is_enter(ev) {
		return 0
	}
	on_dl_to_card(unsafe { nil }, unsafe { nil }, unsafe { nil })
	C.gtk_widget_child_focus(app.dl.side, C.GTK_DIR_TAB_FORWARD)
	return 1
}

fn on_dl_row(_ voidptr, row voidptr, _ voidptr) {
	if !app.dl.quiet && row != unsafe { nil } {
		app.dl.chosen = get_str(row, c'path')
		dl_card()
	}
}

fn on_dl_to_card(_ voidptr, _ voidptr, _ voidptr) {
	app.dl.open = is_narrow(app.dl.width) && app.dl.chosen != ''
	on_pages_sized(unsafe { nil })
}

fn on_dl_back(_ voidptr, _ voidptr) {
	app.dl.open = false
	on_pages_sized(unsafe { nil })
	focus_row(app.dl.list)
}

// The day's name, over the first row that is of it.
fn on_dl_header(row voidptr, before voidptr, _ voidptr) {
	day := get_str(row, c'day')
	if before != unsafe { nil } && get_str(before, c'day') == day {
		C.gtk_list_box_row_set_header(row, unsafe { nil })
		return
	}
	l := label(day)
	add_class(l, 'setgroup')
	part_name(l, 'dl-day ${day}')
	C.gtk_widget_show(l)
	C.gtk_list_box_row_set_header(row, l)
}

fn on_dl_size(_ voidptr, a &C.GtkAllocation, _ voidptr) {
	if a.width != app.dl.width {
		app.dl.width = a.width
		C.g_idle_add(on_pages_sized, unsafe { nil })
		// Back is on the card only where the card stands alone.
		downloads_soon()
	}
}

fn downloads_soon() {
	if !app.dl.soon && app.dl.page != unsafe { nil } {
		app.dl.soon = true
		C.g_idle_add(on_downloads_soon, unsafe { nil })
	}
}

fn on_downloads_soon(_ voidptr) int {
	downloads_fill()
	return 0
}

// The name of the day `at` was on, seen from `now`: by the calendar here, not by hours gone.
fn day_name(at u64, now u64) string {
	if at == 0 {
		return tr('Completed')
	}
	day := fn (s u64) int {
		return time.unix(i64(s)).local().days_from_unix_epoch()
	}
	n := day(now) - day(at)
	return if n <= 0 {
		tr('Today')
	} else if n == 1 {
		tr('Yesterday')
	} else {
		fill('{n} days ago', {'n': n.str()})
	}
}

struct Came {
	d    Download
	when u64
	i    int
}

fn downloads_fill() {
	app.dl.soon = false
	if app.dl.page == unsafe { nil } {
		return
	}
	held := focus_held(app.dl.page, app.dl.find)
	words := entry_text(app.dl.find)
	coming := app.dl.coming.filter(matches(words, it.path))
	mut came := []Came{}
	for i, d in app.downloads {
		if matches(words, d.path) {
			came << Came{d, download_when(d), i}
		}
	}
	came.sort_with_compare(fn (a &Came, b &Came) int {
		return if a.when != b.when {
			if a.when > b.when { -1 } else { 1 }
		} else {
			b.i - a.i
		}
	})

	clear(app.dl.head)
	line := hbox(8)
	head := label(tr('Downloads'))
	add_class(head, 'sethead')
	pack(line, head, false, 0)
	count := label(if app.dl.coming.len > 0 {
		fill('{n} active', {'n': app.dl.coming.len.str()})
	} else {
		fill('{n} files', {'n': app.downloads.len.str()})
	})
	add_class(count, 'setdesc')
	part_name(count, 'dl-count')
	pack(line, count, false, 0)
	pack(app.dl.head, line, false, 0)
	acts := flow()
	C.gtk_container_add(acts, page_button('Open folder', 'folder', 'dl-folder', on_dl_open_folder))
	C.gtk_container_add(acts, page_button('Settings', 'settings', 'dl-settings', on_dl_settings))
	if app.downloads.any(it.done) {
		C.gtk_container_add(acts, page_button('Clear completed', 'trash', 'dl-clear', on_dl_clear_done))
	}
	pack(app.dl.head, acts, false, 0)
	C.gtk_widget_show_all(app.dl.head)

	clear(app.dl.cards)
	for c in coming {
		pack(app.dl.cards, dl_coming(c), false, 0)
	}
	// ponytail: the newest 300, as History; search finds the rest
	shown := came#[..300]
	if shown.len == 0 && coming.len == 0 {
		pack(app.dl.cards, if words.trim_space() != '' {
			empty_state('search', fill('Nothing matches “{words}”', {'words': words.trim_space()}), '', unsafe { nil })
		} else {
			empty_state('download', tr('No downloads yet'), '', unsafe { nil })
		}, false, 0)
	}
	C.gtk_widget_show_all(app.dl.cards)
	if !shown.any(it.d.path == app.dl.chosen) {
		app.dl.chosen = if shown.len > 0 { shown[0].d.path } else { '' }
		app.dl.open = false
	}
	app.dl.quiet = true
	clear(app.dl.list)
	for c in shown {
		row := dl_row(c)
		C.gtk_container_add(app.dl.list, row)
		if c.d.path == app.dl.chosen {
			C.gtk_list_box_select_row(app.dl.list, row)
		}
	}
	C.gtk_widget_show_all(app.dl.list)
	app.dl.quiet = false
	dl_card()
	on_pages_sized(unsafe { nil })
	focus_again(app.dl.page, held)
}

// One on its way: how far, across the whole card.
fn dl_coming(c &Coming) voidptr {
	name := os.file_name(c.path)
	box := vbox(8)
	add_class(box, 'setbox', 'running')
	line := hbox(10)
	icon := drawn('download', 15)
	add_class(icon, 'setglyph')
	pack(line, icon, false, 0)
	t := label(name)
	add_class(t, 'settitle')
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_MIDDLE)
	pack(line, t, true, 0)
	s := label(dl_coming_said(c))
	add_class(s, 'setdesc')
	part_name(s, 'dl-said ${name}')
	pack(line, s, false, 0)
	stop := page_button('Cancel', 'x', 'dl-cancel ${name}', on_dl_cancel)
	C.g_object_set_data(stop, c'download', c.d)
	pack(line, stop, false, 0)
	pack(box, line, false, 0)
	pack(box, thin_bar('dl-bar ${name}', f64(c.part) / 100), false, 0)
	return box
}

// Stopped by the person: it says so in the list, with no message about why.
fn on_dl_cancel(b voidptr, _ voidptr) {
	d := C.g_object_get_data(b, c'download')
	if mut c := coming_of(d) {
		c.failed = true
		C.webkit_download_cancel(d)
	}
}

fn dl_coming_said(c &Coming) string {
	return [host(c.url), '${c.part}%'].filter(it != '').join(' · ')
}

// How far it has come, on the card it has.
fn dl_paint(c &Coming) {
	if app.dl.page == unsafe { nil } {
		return
	}
	name := os.file_name(c.path)
	s, b := C.search_named(app.dl.cards, cs('dl-said ${name}')), C.search_named(app.dl.cards, cs('dl-bar ${name}'))
	if s != unsafe { nil } && b != unsafe { nil } {
		C.gtk_label_set_text(s, cs(dl_coming_said(c)))
		C.gtk_progress_bar_set_fraction(b, f64(c.part) / 100)
	}
}

fn dl_status(d Download) string {
	return if scan := app.download_scans[d.path] {
		scan
	} else if !d.done {
		tr('Stopped')
	} else if !os.is_file(d.path) {
		tr('Moved or deleted')
	} else if !direct_download(d.path) {
		'Review in folder'
	} else {
		tr('Done')
	}
}

fn dl_size(path string) string {
	n := if os.is_file(path) { os.file_size(path) } else { u64(0) }
	return if n >= 1_000_000_000 {
		fill('{n} GB', {'n': '${f64(n) / 1e9:.1f}'})
	} else if n >= 1_000_000 {
		fill('{n} MB', {'n': '${f64(n) / 1e6:.1f}'})
	} else if n >= 1000 {
		fill('{n} KB', {'n': (n / 1000).str()})
	} else if n > 0 {
		fill('{n} B', {'n': n.str()})
	} else {
		''
	}
}

// A moment on the timeline: the hour, a dot on the line down the day, and the file.
fn dl_row(c Came) voidptr {
	r := C.gtk_list_box_row_new()
	set_str(r, c'path', c.d.path)
	set_str(r, c'day', day_name(c.when, now()))
	name := os.file_name(c.d.path)
	part_name(r, 'dl-row ${name}')
	line := hbox(10)
	at := label(if c.when > 0 { time.unix(i64(c.when)).local().hhmm() } else { '' })
	add_class(at, 'setdesc')
	C.gtk_widget_set_size_request(at, 36, -1)
	pack(line, at, false, 0)
	rail := vbox(0)
	for part in ['line', 'dot', 'line'] {
		b := vbox(0)
		add_class(b, 'tl${part}')
		C.gtk_widget_set_halign(b, C.GTK_ALIGN_CENTER)
		pack(rail, b, part == 'line', 0)
	}
	set_class(children_of(rail)[1], 'off', !c.d.done)
	pack(line, rail, false, 0)
	words := vbox(1)
	add_class(words, 'tlwords')
	t := label(name)
	add_class(t, 'settitle')
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_MIDDLE)
	pack(words, t, false, 0)
	status := dl_status(c.d)
	s := label([if status == tr('Done') { '' } else { status }, host(c.d.url), dl_size(c.d.path)].filter(it != '').join(' · '))
	add_class(s, 'setdesc')
	C.gtk_label_set_ellipsize(s, C.PANGO_ELLIPSIZE_END)
	part_name(s, 'dl-sub ${name}')
	pack(words, s, false, 0)
	pack(line, words, true, 0)
	C.gtk_container_add(r, line)
	return r
}

// The chosen file: what is known of it, and what can be done.
fn dl_card() {
	held := focus_held(app.dl.side, unsafe { nil })
	clear(app.dl.side)
	d := app.downloads.filter(it.path == app.dl.chosen)#[-1..][0] or { return }
	if is_narrow(app.dl.width) {
		back := page_button('Back', 'back', 'dl-back', on_dl_back)
		C.gtk_widget_set_halign(back, C.GTK_ALIGN_START)
		pack(app.dl.side, back, false, 0)
	}
	there := os.is_file(d.path)
	head := wrapped(os.file_name(d.path), 'sethead', 24)
	part_name(head, 'dl-name')
	pack(app.dl.side, head, false, 0)
	status := wrapped([dl_status(d), dl_size(d.path)].filter(it != '').join(' · '), 'setdesc', 30)
	part_name(status, 'dl-status')
	pack(app.dl.side, status, false, 0)
	box := vbox(0)
	add_class(box, 'setbox', 'fields')
	if d.url != '' {
		pack(box, dl_fact('Site', host(d.url)), false, 0)
	}
	pack(box, dl_fact('Folder', os.dir(d.path).replace(os.home_dir(), '~')), false, 0)
	add_class(children_of(box).last(), 'last')
	pack(app.dl.side, box, false, 0)
	acts := vbox(6)
	act := fn [d, acts] (text string, glyph string, part string, handler voidptr) {
		b := page_button(text, glyph, 'dl-${part}', handler)
		set_str(b, c'path', d.path)
		set_str(b, c'url', d.url)
		pack(acts, b, false, 0)
	}
	if d.done && there {
		if can_open(d.path) {
			act('Open', 'external-link', 'open', on_dl_open)
		}
		act('Show in Folder', 'folder', 'show', on_dl_show)
		if os.is_file('/usr/bin/clamscan') {
			act('Scan locally', 'shield', 'scan', on_local_scan)
		}
		if can_report(d.path) {
			act('Send SHA-256 to VirusTotal', 'shield', 'report', on_report_download)
		}
	}
	if d.url != '' {
		act('Copy link', 'copy', 'copy', on_dl_copy_link)
	}
	act('Remove from list', 'trash', 'remove', on_dl_remove)
	pack(app.dl.side, acts, false, 0)
	C.gtk_widget_show_all(app.dl.side)
	on_pages_sized(unsafe { nil })
	focus_again(app.dl.side, held)
}

fn dl_fact(name string, value string) voidptr {
	b := vbox(2)
	add_class(b, 'setrow', 'divided')
	l := label(tr(name))
	add_class(l, 'setdesc')
	pack(b, l, false, 0)
	pack(b, wrapped(value, 'settitle', 26), false, 0)
	return b
}

// Only what is safe to open from here, whole, still there and not found bad.
fn can_open(path string) bool {
	return app.download_scans[path] !in ['Scanning', 'Detection reported'] && direct_download(path) && os.is_file(path)
		&& !os.is_link(path) && app.downloads.any(it.done && it.path == path)
}

fn on_dl_open(b voidptr, _ voidptr) {
	path := get_str(b, c'path')
	// Looked at again: the file may have changed since the row was drawn.
	if can_open(path) {
		launch(path)
	} else {
		show_note('Direct open blocked. Review this download in its folder.')
		downloads_soon()
	}
}

fn on_dl_show(b voidptr, _ voidptr) {
	launch(os.dir(get_str(b, c'path')))
}

fn on_dl_open_folder(_ voidptr, _ voidptr) {
	launch(downloads_dir())
}

fn on_dl_copy_link(b voidptr, _ voidptr) {
	C.gtk_clipboard_set_text(clipboard(), cs(get_str(b, c'url')), -1)
	show_note('Copied')
}

fn on_dl_remove(b voidptr, _ voidptr) {
	p := get_str(b, c'path')
	app.downloads = app.downloads.filter(it.path != p)
	save_soon()
	downloads_soon()
}

fn on_dl_clear_done(_ voidptr, _ voidptr) {
	app.downloads = unfinished_downloads(app.downloads)
	save_soon()
	downloads_soon()
}
