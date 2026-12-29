// A tab's page: a WebView with a content manager of its own, so the ad
// blocker can be paused for one site, each site wears its own hidden things,
// and the page's scripts speak to this tab alone.
module main

import json2
import os

const shield_json = $embed_file('shared/shield.json').to_string()
const reader_js = $embed_file('shared/reader.js').to_string()
const veil_js = $embed_file('shared/veil.js').to_string()
const forms_js = $embed_file('shared/forms.js').to_string()
const forms_world = 'search-forms'
const page_js = $embed_file('shared/page.js').to_string()
const ease_js = $embed_file('shared/ease.js').to_string()
const agent_js = $embed_file('shared/agent.js').to_string()
// How far down the page you are, nought to one, in hundredths, at most ten times a second and
// only when it changes (shared/bridge.js's reporter; Jñānadvāra doesn't load bridge.js). The
// first scroll after a quiet spell is told at once: a page's timers run late in a covered window.
const reading_js = "(function(){ if (window.__searchRead) return; window.__searchRead = true; var read = -1, due = false, last = 0; function reading(){ due = false; last = Date.now(); var el = document.scrollingElement || document.documentElement; var max = el.scrollHeight - window.innerHeight; var r = max > 0 ? Math.round(Math.min(1, Math.max(0, window.scrollY / max)) * 100) / 100 : 0; if (r !== read) { read = r; var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.searchRead; if (h) h.postMessage(String(r)); } } window.addEventListener('scroll', function(){ var wait = 100 - (Date.now() - last); if (wait <= 0) reading(); else if (!due) { due = true; setTimeout(reading, wait); } }, { passive: true }); if (document.readyState === 'complete') reading(); else window.addEventListener('load', reading); })();"

// Whether something typed is still there, so the page isn't put to sleep under it.
const typed_js = "(function(){ var typed = false, boxes = new Set(); addEventListener('input', function(e){ if (!e.isTrusted) return; boxes.add(e.composedPath()[0] || e.target); var now = false; boxes.forEach(function(el){ if (!el.isConnected) boxes.delete(el); else if ((el.value || el.textContent || '').trim()) now = true; }); var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.searchTyped; if (h && now !== typed) { typed = now; h.postMessage(now ? '1' : ''); } }, true); })();"

// What a script's answer is wanted for (packed beside the tab id in the callback's data).
const then_nothing = u64(0)
const then_reader = u64(1)
const then_float = u64(2)
const then_test = u64(3)

// Once per launch: compile the block list (WebKit keeps it compiled), and take over downloads.
fn page_prepare() {
	store := C.webkit_user_content_filter_store_new(cs(home() + '/filters'))
	rules := C.g_bytes_new(shield_json.str, uint(shield_json.len))
	C.webkit_user_content_filter_store_save(store, c'search-shield', rules, unsafe { nil },
		on_compiled, unsafe { nil })
	C.g_bytes_unref(rules)
	// A page that starts loading before the list is ready waits for it, at most a second.
	C.g_timeout_add(1000, on_filter_late, unsafe { nil })
	connect(app.context, 'download-started', on_download_started, unsafe { nil })
}

fn on_compiled(store voidptr, res voidptr, _ voidptr) {
	mut err := &C.GError(unsafe { nil })
	filter := C.webkit_user_content_filter_store_save_finish(store, res, &err)
	if filter == unsafe { nil } {
		why := if err == unsafe { nil } { 'unknown' } else { vstr(err.message) }
		show_note(fill("The ad blocker couldn't start: {why}", {'why': why}))
		if err != unsafe { nil } {
			C.g_error_free(err)
		}
	} else {
		app.shield_filter = filter
	}
	C.g_object_unref(store)
	settle()
	tune_all()
}

fn on_filter_late(_ voidptr) int {
	settle()
	return 0
}

fn settle() {
	app.filter_settled = true
	held := app.held
	app.held = []
	for h in held {
		C.webkit_web_view_load_uri(h.view, cs(h.url))
	}
}

// Loads `url`, after the block list if it is still being prepared.
fn page_open(v voidptr, url string) {
	if app.settings.shield && !app.filter_settled {
		app.held << Held{v, url}
	} else {
		C.webkit_web_view_load_uri(v, cs(url))
	}
}

fn private_context() voidptr {
	if app.private_context == unsafe { nil } {
		app.private_context = C.webkit_web_context_new_ephemeral()
		connect(app.private_context, 'download-started', on_download_started, unsafe { nil })
	}
	return app.private_context
}

fn make_view(id u64, private bool, related voidptr) voidptr {
	ucm := C.webkit_user_content_manager_new()
	mut context := if private { private_context() } else { app.context }
	if !private && app.settings.space_containers && app.space > 0 {
		sp := app.space
		if existing := app.space_contexts[sp] {
			context = existing
		} else {
			dir := home() + '/site-data-space-${sp}'
			mgr := C.webkit_website_data_manager_new(c'base-data-directory', cs(dir), c'base-cache-directory', cs(dir + '/cache'), unsafe { nil })
			ctx := C.webkit_web_context_new_with_website_data_manager(mgr)
			connect(ctx, 'download-started', on_download_started, unsafe { nil })
			app.space_contexts[sp] = ctx
			context = ctx
		}
	}
	v := C.search_web_view(ucm, context, related)
	// Ours to keep, so it can move between the stack, a split and the float window.
	C.g_object_ref_sink(v)
	C.g_object_unref(ucm)
	s := C.webkit_web_view_get_settings(v)
	C.webkit_settings_set_enable_developer_extras(s, 1)
	C.webkit_settings_set_enable_smooth_scrolling(s, 1)
	C.webkit_settings_set_enable_back_forward_navigation_gestures(s, 1)
	C.webkit_settings_set_javascript_can_open_windows_automatically(s, 0)
	set_id(v, id)
	add_scripts(ucm)
	add_sheets(ucm)

	connect(ucm, 'script-message-received::searchVeil', on_veil, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchVeil')
	// The sign-in script's handler is only in its own world: the page can't post for it.
	connect(ucm, 'script-message-received::searchForms', on_forms, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler_in_world(ucm, c'searchForms',
		cs(forms_world))
	connect(ucm, 'script-message-received::searchPasskey', on_passkey, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchPasskey')
	connect(ucm, 'script-message-received::searchPeek', on_peek, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchPeek')
	connect(ucm, 'script-message-received::searchRead', on_read, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchRead')
	connect(ucm, 'script-message-received::searchTyped', on_typed, ptr(id))
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchTyped')
	ext_wire_tab(ucm, id, private)

	connect(v, 'notify::title', on_title, ptr(id))
	connect(v, 'notify::uri', on_uri, ptr(id))
	connect(v, 'notify::favicon', on_favicon, ptr(id))
	connect(v, 'load-changed', on_load_changed, ptr(id))
	connect(v, 'create', on_create, ptr(id))
	connect(v, 'close', on_view_close, ptr(id))
	connect(v, 'web-process-terminated', on_page_died, ptr(id))
	connect(v, 'decide-policy', on_decide_policy, ptr(id))
	watch_find(v)
	connect(v, 'draw', on_view_draw, unsafe { nil })
	connect(v, 'focus-in-event', on_view_focus, ptr(id))
	// A press on the page puts away what floats over it (an extension's popup), as in Chrome.
	connect(v, 'button-press-event', on_view_press, unsafe { nil })
	connect(v, 'context-menu', on_view_context_menu, ptr(id))
	connect(v, 'enter-fullscreen', on_enter_fullscreen, unsafe { nil })
	connect(v, 'leave-fullscreen', on_leave_fullscreen, unsafe { nil })
	return v
}

fn on_title(v voidptr, _ voidptr, data voidptr) {
	id := num(data)
	title := vstr(C.webkit_web_view_get_title(v))
	mut t := tab(id) or { return }
	t.title = title
	if active_id() == id {
		C.gtk_window_set_title(app.window, cs('${if title == '' { tr('New tab') } else { title }} — Jñānadvāra'))
	}
	render()
	save_soon()
}

fn on_uri(v voidptr, _ voidptr, data voidptr) {
	url := vstr(C.webkit_web_view_get_uri(v))
	mut t := tab(num(data)) or { return }
	if url != '' && !own_url(url) {
		t.url = url
		save_soon()
	}
	if t == app.peek {
		C.gtk_label_set_text(app.peek_host, cs(peek_name(url)))
	}
	if active_id() == num(data) && app.ai_dock_open {
		ai_update_site_label()
	}
	store_bar_update()
}

fn on_favicon(v voidptr, _ voidptr, data voidptr) {
	set_icon(num(data), pixbuf_of(C.webkit_web_view_get_favicon(v)))
	render()
}

fn on_read(_ voidptr, result voidptr, data voidptr) {
	mut t := tab(num(data)) or { return }
	t.read = said(result).f32()
	reading_paint()
}

fn on_typed(_ voidptr, result voidptr, data voidptr) {
	mut t := tab(num(data)) or { return }
	// Each frame says it once when it has something, and once when it has nothing left.
	if said(result) == '1' {
		t.typed++
	} else if t.typed > 0 {
		t.typed--
	}
}

fn on_view_close(_ voidptr, data voidptr) {
	if app.peek != unsafe { nil } && app.peek.id == num(data) {
		close_peek()
	} else {
		close_tab(num(data))
	}
}

fn on_view_context_menu(_ voidptr, menu voidptr, _ voidptr, hit voidptr, data voidptr) int {
	if hit != unsafe { nil } && C.webkit_hit_test_result_context_is_editable(hit) != 0 {
		C.search_context_add_vtype(menu, cs(tr('Type from clipboard (virtual keyboard)')), voidptr(on_vtype_menu), data)
	}
	return 0
}

fn on_vtype_menu(_ voidptr, _ voidptr, data voidptr) {
	virtual_type_clipboard(num(data))
}

fn on_enter_fullscreen(_ voidptr, _ voidptr) int {
	C.gtk_widget_hide(app.side)
	C.gtk_widget_hide(app.edge)
	C.gtk_widget_hide(app.strip)
	return 0
}

fn on_leave_fullscreen(_ voidptr, _ voidptr) int {
	apply_layout()
	return 0
}

// target=_blank and window.open: a tab after this one, shown when the page is ready.
fn on_create(v voidptr, _ voidptr, data voidptr) voidptr {
	id := num(data)
	t := tab(id) or { return unsafe { nil } }
	n := new_tab('', t.private, id)
	nv := make_view(n, t.private, v)
	mut nt := tab(n) or { return unsafe { nil } }
	nt.view = nv
	C.gtk_stack_add_named(app.stack, nv, cs('t${n}'))
	C.gtk_widget_show(nv)
	connect(nv, 'ready-to-show', on_ready_to_show, ptr(n))
	return nv
}

fn on_ready_to_show(_ voidptr, data voidptr) {
	show_tab(num(data))
}

fn on_decide_policy(_ voidptr, d voidptr, kind int, data voidptr) int {
	if kind == C.WEBKIT_POLICY_DECISION_TYPE_RESPONSE {
		if C.webkit_response_policy_decision_is_mime_type_supported(d) == 0 {
			C.webkit_policy_decision_download(d)
			return 1
		}
	}
	if kind == C.WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION {
		action := C.webkit_navigation_policy_decision_get_navigation_action(d)
		if action == unsafe { nil } {
			return 0
		}
		// No page goes to one of the app's own.
		if own_url(vstr(C.webkit_uri_request_get_uri(C.webkit_navigation_action_get_request(action)))) {
			C.webkit_policy_decision_ignore(d)
			return 1
		}
		// A middle click (or Ctrl+click) on a link opens it in a tab of its own.
		ctrl := C.webkit_navigation_action_get_modifiers(action) & u32(C.GDK_CONTROL_MASK) != 0
		button := C.webkit_navigation_action_get_mouse_button(action)
		if button == 2 || (button == 1 && ctrl) {
			url := vstr(C.webkit_uri_request_get_uri(C.webkit_navigation_action_get_request(action)))
			t := tab(num(data)) or { return 0 }
			if url != '' {
				new_tab(url, t.private, t.id)
				render()
				C.webkit_policy_decision_ignore(d)
				return 1
			}
		}
	}
	return 0
}

fn on_load_changed(v voidptr, event int, data voidptr) {
	id := num(data)
	h := host(vstr(C.webkit_web_view_get_uri(v)))
	if event == C.WEBKIT_LOAD_STARTED {
		if app.vtype.serial != 0 && app.vtype.tab == id {
			virtual_type_cancel(true)
		}
		mut t := tab(id) or { return }
		t.read = 0
		t.typed = 0
		reading_paint()
	}
	if event == C.WEBKIT_LOAD_STARTED || event == C.WEBKIT_LOAD_COMMITTED {
		tune(v, h)
		if event == C.WEBKIT_LOAD_COMMITTED {
			mut t := tab(id) or { return }
			loaded := vstr(C.webkit_web_view_get_uri(v)).clone()
			if app.vtype.serial != 0 && app.vtype.tab == id && page_origin(loaded) != app.vtype.origin {
				virtual_type_cancel(true)
			}
			t.loaded = loaded
			passkey_gone(id)
			moved_on(id)
		}
	} else if event == C.WEBKIT_LOAD_FINISHED {
		mut t := tab(id) or { return }
		t.loads++
		if !t.private {
			remember(mut app.history, t.url, t.title, now())
			save_soon()
		}
		ext_tab_loaded(id)
		dusk(v)
	}
}

// The ad blocker on or off for this page's site.
fn tune(v voidptr, h string) {
	on := app.settings.shield && !paused(app.settings.shield_paused, h)
	ucm := C.webkit_web_view_get_user_content_manager(v)
	C.webkit_user_content_manager_remove_all_filters(ucm)
	if on && app.shield_filter != unsafe { nil } {
		C.webkit_user_content_manager_add_filter(ucm, app.shield_filter)
	}
}

// A site in the list, or a subdomain of a dotted one.
fn paused(sites []string, h string) bool {
	return sites.any(h == it || (it.contains('.') && h.ends_with('.' + it)))
}

fn tune_all() {
	for v in views() {
		tune(v, host(vstr(C.webkit_web_view_get_uri(v))))
	}
}

fn views() []voidptr {
	mut out := []voidptr{}
	if app.peek != unsafe { nil } && app.peek.view != unsafe { nil } {
		out << app.peek.view
	}
	for s in app.spaces {
		for t in s.tabs {
			if t.view != unsafe { nil } {
				out << t.view
			}
		}
	}
	return out
}

fn add_scripts(ucm voidptr) {
	C.webkit_user_content_manager_remove_all_scripts(ucm)
	add_script(ucm, page_js, C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	add_script(ucm, ease_js, C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	add_script(ucm, veil_js, C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	add_script(ucm, reading_js, C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	add_script(ucm, typed_js, C.WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES)
	add_script(ucm, agent_js, C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	// WebKitGTK has no passkeys: the page gets ours, before its own scripts.
	if keeper() != 'extension' {
		user_script(ucm, passkeys_js.replace_once('var underField = false;', 'var underField = true;'), false, true, [], [], false)
	}
	// The sign-in script, top frame only, in a world of its own; none when an extension keeps passwords.
	if keeper() != 'extension' {
		s := C.webkit_user_script_new_for_world(cs(forms_js), C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME,
			C.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END, cs(forms_world), unsafe { nil }, unsafe { nil })
		C.webkit_user_content_manager_add_script(ucm, s)
		C.webkit_user_script_unref(s)
	}
}

fn add_script(ucm voidptr, source string, frames int) {
	s := C.webkit_user_script_new(cs(source), frames, C.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END,
		unsafe { nil }, unsafe { nil })
	C.webkit_user_content_manager_add_script(ucm, s)
	C.webkit_user_script_unref(s)
}

// Search's Curtain rule: one rule per thing, weighty enough to beat the page's own !important.
fn rule(selector string) string {
	return ':is(${selector}):not(#office-veiled):not(#office-veiled):not(#office-veiled) { display: none !important; }'
}

// Each site's hidden things, worn from before the first paint.
fn add_sheets(ucm voidptr) {
	C.webkit_user_content_manager_remove_all_style_sheets(ucm)
	for h, items in app.hidden {
		if items.len == 0 {
			continue
		}
		css := items.map(rule(it.selector)).join('\n')
		here := '*://${h}/*'
		under := '*://*.${h}/*'
		allow := [cs(here), cs(under), &char(unsafe { nil })]
		sheet := C.webkit_user_style_sheet_new(cs(css), C.WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES,
			C.WEBKIT_USER_STYLE_LEVEL_USER, allow.data, unsafe { nil })
		C.webkit_user_content_manager_add_style_sheet(ucm, sheet)
		C.webkit_user_style_sheet_unref(sheet)
	}
}

fn sheets_all() {
	for v in views() {
		add_sheets(C.webkit_web_view_get_user_content_manager(v))
	}
}

// The page's own icon as a picture for the column (a new ref, or nil).
fn pixbuf_of(s voidptr) voidptr {
	if s == unsafe { nil } || C.cairo_surface_get_type(s) != C.CAIRO_SURFACE_TYPE_IMAGE {
		return unsafe { nil }
	}
	return C.gdk_pixbuf_get_from_surface(s, 0, 0, C.cairo_image_surface_get_width(s),
		C.cairo_image_surface_get_height(s))
}

// A restored tab's icon, from WebKit's store, before the tab has a page.
fn stored_icon(id u64, url string) {
	db := C.webkit_web_context_get_favicon_database(app.context)
	if db != unsafe { nil } {
		C.webkit_favicon_database_get_favicon(db, cs(url), unsafe { nil }, on_stored_icon,
			ptr(id))
	}
}

fn on_stored_icon(db voidptr, res voidptr, data voidptr) {
	s := C.webkit_favicon_database_get_favicon_finish(db, res, unsafe { nil })
	if s == unsafe { nil } {
		return
	}
	p := pixbuf_of(s)
	C.cairo_surface_destroy(s)
	if p != unsafe { nil } {
		set_icon(num(data), p)
		render()
	}
}

// ---- hiding ----

fn pick() {
	v := view_of(active_id())
	if v != unsafe { nil } {
		run_js(v, 'window.__searchVeil && window.__searchVeil.on()', then_nothing, 0)
		show_note('Click what to hide. Alt: everything like it. ↑ wider. Esc when done.')
		C.gtk_widget_grab_focus(v)
	}
}

// What a page's message handler was sent, as text.
fn said(result voidptr) string {
	return take(C.jsc_value_to_string(C.webkit_javascript_result_get_js_value(result)))
}

struct VeilSaid {
	trouble  string
	off      bool
	selector string
	label    string
}

fn on_veil(_ voidptr, result voidptr, data voidptr) {
	m := json2.decode[VeilSaid](said(result)) or { return }
	if m.trouble != '' {
		show_note(fill("Couldn't hide that: {why}", {'why': m.trouble}))
		return
	}
	if m.off {
		hide_offer()
		return
	}
	if m.selector == '' {
		return
	}
	t := tab(num(data)) or { return }
	h := host(t.url)
	if h == '' {
		return
	}
	mut list := (app.hidden[h] or { []Hidden{} }).filter(it.selector != m.selector)
	list << Hidden{m.selector, m.label, now()}
	app.hidden[h] = list
	sheets_all()
	save_soon()
	show_note(fill('Hidden “{what}”. {keys} shows what is hidden here.', {'what': m.label, 'keys': 'Ctrl+Shift+U'}))
}

fn on_forms(_ voidptr, result voidptr, data voidptr) {
	vault_message(num(data), said(result))
}

// ---- link peek (Peek.swift) ----

struct PeekSaid {
	url string
}

// Shift-click on a link, as page.js tells it.
fn on_view_press(_ voidptr, _ voidptr, _ voidptr) int {
	close_popup()
	return 0
}

fn on_peek(_ voidptr, result voidptr, data voidptr) {
	m := json2.decode[PeekSaid](said(result)) or { return }
	scheme := m.url.all_before('://').to_lower()
	if scheme in ['http', 'https'] {
		peek(num(data), m.url)
	}
}

// The link in a panel over the page, a tab of its own held outside the row and
// private if this one is; with Peek off, a new tab next to this one.
fn peek(from u64, url string) {
	src := tab(from) or { return }
	private := src.private
	// A peek from the peek belongs to the tab the first one came from.
	origin := if src == app.peek { app.peek_from } else { from }
	if !app.settings.peek {
		new_tab(url, private, origin)
		render()
		save_soon()
		return
	}
	close_peek()
	id := app.next
	app.next++
	mut t := blank_tab(id, url, '', false, private)
	t.view = make_view(id, private, unsafe { nil })
	app.peek = t
	app.peek_from = origin
	pack(app.peek_card, t.view, true, 0)
	C.gtk_label_set_text(app.peek_host, cs(peek_name(url)))
	reveal(app.peek_card)
	page_open(t.view, url)
	C.gtk_widget_grab_focus(t.view)
}

// The peek bar's host; an address with none (a file) is shown whole.
fn peek_name(url string) string {
	h := site_name(url)
	return if h == '' { bare(url) } else { h }
}

fn close_peek() {
	if app.peek == unsafe { nil } {
		return
	}
	mut t := app.peek
	passkey_gone(t.id)
	app.peek = unsafe { nil }
	C.gtk_widget_hide(app.peek_card)
	drop_view(mut t)
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
}

// Open as Tab: the same page, moved into the row after the tab it came from. Nothing reloads.
fn keep_peek() {
	if app.peek == unsafe { nil } {
		return
	}
	mut t := app.peek
	// Let go of it first, or showing the new tab would put it away.
	app.peek = unsafe { nil }
	C.gtk_widget_hide(app.peek_card)
	shown := vstr(C.webkit_web_view_get_uri(t.view))
	if shown != '' {
		t.url = shown
	}
	C.gtk_container_remove(app.peek_card, t.view)
	C.gtk_stack_add_named(app.stack, t.view, cs('t${t.id}'))
	C.gtk_widget_show(t.view)
	t.group = joining(app.peek_from, t.private)
	insert_after(t, app.peek_from)
	show_tab(t.id)
}

fn on_peek_keep(_ voidptr, _ voidptr) {
	keep_peek()
}

fn on_peek_shut(_ voidptr, _ voidptr) {
	close_peek()
}

// ---- Translate Page (Google) ----

fn translate_lang() string {
	return if app.settings.translate_to != '' {
		app.settings.translate_to
	} else {
		system_lang()
	}
}

// A tab Translate Page sent to Google, still showing Google's translation.
fn showing_translation(t &Tab) bool {
	return t.original != '' && translated(t.url)
}

// Translate Page (Google), or Show Original once it is translated. Only when chosen.
fn translate_tab(id u64) {
	mut t := tab(id) or { return }
	if showing_translation(t) {
		back := t.original
		t.original = ''
		load_tab(id, back)
		return
	}
	// Not a page of its own, nor one already translated whose original was lost with a restart.
	if !(t.url.starts_with('http://') || t.url.starts_with('https://')) || translated(t.url) {
		return
	}
	t.original = t.url
	load_tab(id, translate_url(t.url, translate_lang()))
}

// ---- reading, darkening, floating ----

fn run_js(v voidptr, js string, then u64, id u64) {
	C.webkit_web_view_evaluate_javascript(v, cs(js), -1, unsafe { nil }, unsafe { nil },
		unsafe { nil }, on_js_done, ptr(id << 2 | then))
}

fn on_js_done(v voidptr, res voidptr, data voidptr) {
	value := C.webkit_web_view_evaluate_javascript_finish(v, res, unsafe { nil })
	mut answer := ''
	if value != unsafe { nil } {
		answer = take(C.jsc_value_to_string(value))
		C.g_object_unref(value)
	}
	id := num(data) >> 2
	match num(data) & 3 {
		then_reader { read_done(id, answer) }
		then_float { float_done(id, v, answer) }
		then_test { test_answer(answer) }
		else {}
	}
}

fn eval_js_cb(v voidptr, js string, cb fn (string)) {
	if v == unsafe { nil } {
		cb('')
		return
	}
	app.js_seq++
	seq := app.js_seq
	app.js_cbs[seq] = cb
	C.webkit_web_view_evaluate_javascript(v, cs(js), -1, unsafe { nil }, unsafe { nil },
		unsafe { nil }, on_js_cb_done, ptr(seq))
}

fn on_js_cb_done(v voidptr, res voidptr, data voidptr) {
	seq := num(data)
	cb := app.js_cbs[seq] or {
		value := C.webkit_web_view_evaluate_javascript_finish(v, res, unsafe { nil })
		if value != unsafe { nil } {
			C.g_object_unref(value)
		}
		return
	}
	app.js_cbs.delete(seq)
	value := C.webkit_web_view_evaluate_javascript_finish(v, res, unsafe { nil })
	mut answer := ''
	if value != unsafe { nil } {
		answer = take(C.jsc_value_to_string(value))
		C.g_object_unref(value)
	}
	cb(answer)
}

fn eval_agent_js(v voidptr, call_expr string, cb fn (string)) {
	if v == unsafe { nil } {
		cb('')
		return
	}
	wrapped_js := '(function(){ if (typeof window.__searchAgentSnapshot !== "function") { ${agent_js} } return (${call_expr}); })()'
	eval_js_cb(v, wrapped_js, cb)
}

fn read_mode() {
	id := active_id()
	v := view_of(id)
	if v == unsafe { nil } {
		return
	}
	if id in app.reading {
		app.reading = app.reading.filter(it != id)
		C.webkit_web_view_reload(v)
		return
	}
	run_js(v, reader_js, then_reader, id)
}

fn read_done(id u64, answer string) {
	if answer == 'read' {
		app.reading << id
	} else {
		show_note('This page has no article to read.')
	}
}

fn dusk_on(url string) bool {
	return is_dark() && app.settings.dusk && !app.dusk_paused
		&& !paused(app.settings.dusk_off, host(url))
}

fn ease_percent(sz string) int {
	return match sz {
		'large' { 115 }
		'larger' { 130 }
		'largest' { 150 }
		else { 100 }
	}
}

fn ease(v voidptr) {
	pct := ease_percent(app.settings.text_size)
	run_js(v, 'window.__antarjalaEase && window.__antarjalaEase(${app.settings.easy_read}, ${app.settings.calm}, ${pct})',
		then_nothing, 0)
}

fn dusk(v voidptr) {
	on := dusk_on(vstr(C.webkit_web_view_get_uri(v)))
	run_js(v, 'window.__searchDusk && window.__searchDusk(${on})', then_nothing, 0)
	ease(v)
}

fn dusk_all() {
	for v in views() {
		dusk(v)
	}
}

fn float_video() {
	if app.floating != 0 {
		unfloat()
		return
	}
	id := active_id()
	v := view_of(id)
	if v != unsafe { nil } {
		run_js(v, "window.__searchFloat ? window.__searchFloat(true) : 'none'", then_float, id)
	}
}

fn float_done(id u64, v voidptr, answer string) {
	if answer != 'ok' {
		show_note("There's no video on this page to float.")
		return
	}
	if view_of(id) != v || app.floating != 0 {
		return
	}
	win := C.gtk_window_new(C.GTK_WINDOW_TOPLEVEL)
	C.gtk_window_set_title(win, c'Jñānadvāra — video')
	C.gtk_window_set_default_size(win, 480, 270)
	C.gtk_window_set_keep_above(win, 1)
	add_class(win, 'search')
	C.gtk_container_remove(C.gtk_widget_get_parent(v), v)
	C.gtk_container_add(win, v)
	C.gtk_widget_show_all(win)
	connect(win, 'delete-event', on_float_delete, unsafe { nil })
	app.floating = id
	app.float_win = win
	C.gtk_stack_set_visible_child_name(app.stack, c'blank')
	render()
}

fn on_float_delete(_ voidptr, _ voidptr, _ voidptr) int {
	if app.floating != 0 {
		unfloat()
	}
	return 1
}

fn unfloat() {
	id := app.floating
	win := app.float_win
	app.floating = 0
	app.float_win = unsafe { nil }
	v := view_of(id)
	if v != unsafe { nil } {
		run_js(v, 'window.__searchFloat && window.__searchFloat(false)', then_nothing, 0)
		C.gtk_container_remove(win, v)
		C.gtk_stack_add_named(app.stack, v, cs('t${id}'))
		C.gtk_widget_show(v)
	}
	C.gtk_widget_destroy(win)
	show_tab(id)
}

// Whether a tab may give its page back: not one in front in its space, playing sound, floating,
// private, of a site kept awake, with something typed in it, or one an agent is working in.
fn can_sleep(t &Tab) bool {
	return t.view != unsafe { nil } && !t.private && t.typed == 0
		&& (!t.agent_owned || t.human_took_over) && t.id != app.floating
		&& !app.spaces.any(t.id in it.shown())
		&& !(app.settings.keep_awake && paused(app.settings.awake_sites, host(t.url)))
		&& C.webkit_web_view_is_playing_audio(t.view) == 0
}

// Tabs not looked at for a while give their page back, as Search's do.
fn sleep_idle() {
	limit := u64(app.settings.sleep_minutes) * 60
	if limit == 0 {
		return
	}
	at := now()
	for mut s in app.spaces {
		for mut t in s.tabs {
			if at > t.used + limit && can_sleep(t) {
				drop_view(mut t)
			}
		}
	}
}

// Memory is low: the tab left longest ago gives its page back, before the system takes one. Never one
// left in the last ten seconds, or `keep`; and none at all when tabs are set never to sleep.
fn sleep_oldest(keep u64) {
	if app.settings.sleep_minutes == 0 {
		return
	}
	mut oldest := &Tab(unsafe { nil })
	for s in app.spaces {
		for t in s.tabs {
			if t.id == keep || now() < t.used + 10 {
				continue
			}
			if (oldest == unsafe { nil } || t.used < oldest.used) && can_sleep(t) {
				oldest = t
			}
		}
	}
	if oldest != unsafe { nil } {
		drop_view(mut oldest)
	}
}

// Whether so little memory is left that a tab should give its page back.
fn low_memory() bool {
	m := os.read_file('/proc/meminfo') or { return false }
	mut total := field_of(m, 'MemTotal:') * 1024
	mut free := field_of(m, 'MemAvailable:') * 1024
	// A limit set on this program (a container, a service) can be tighter than the machine's own.
	own := os.read_file('/proc/self/cgroup') or { '' }
	mut dir := ''
	for l in own.split_into_lines() {
		if l.starts_with('0::') {
			dir = l[3..]
		}
	}
	// Up to the top itself: inside a container that is where its limit is.
	mut top := false
	for !top {
		dir = dir.trim_right('/')
		top = dir == ''
		at := '/sys/fs/cgroup' + dir
		dir = if top { '' } else { dir.all_before_last('/') }
		max := (os.read_file(at + '/memory.max') or { '' }).trim_space()
		if !max.is_int() {
			continue
		}
		used := (os.read_file(at + '/memory.current') or { '0' }).trim_space().u64()
		stat := os.read_file(at + '/memory.stat') or { '' }
		// Files kept in memory are given up when it is needed.
		files := field_of(stat, 'inactive_file') + field_of(stat, 'active_file')
		held := if used > files { used - files } else { u64(0) }
		room := if max.u64() > held { max.u64() - held } else { u64(0) }
		total = if max.u64() < total { max.u64() } else { total }
		free = if room < free { room } else { free }
	}
	return too_little(total, free)
}

// The number after `name` in the kernel's "name value" lines; 0 when it isn't there.
fn field_of(text string, name string) u64 {
	for l in text.split_into_lines() {
		if l.starts_with(name) {
			return l[name.len..].trim_space().all_before(' ').u64()
		}
	}
	return 0
}

// Under an eighth of the memory, but at least 256 MB and at most 1 GB. Nothing known is not low.
fn too_little(total u64, free u64) bool {
	least, most := u64(256) << 20, u64(1) << 30
	part := total / 8
	return total > 0 && free < if part < least {
		least
	} else if part > most {
		most
	} else {
		part
	}
}

// ---- a page whose process went ----

// One on screen, or an agent's, is opened again at once, twice; the third time in a row it is said, as on
// the phones. Any other opens again when it is next shown.
fn on_page_died(_ voidptr, _ int, data voidptr) {
	// Not inside the page's own signal.
	C.g_idle_add(on_page_died_soon, data)
}

fn on_page_died_soon(data voidptr) int {
	id := num(data)
	mut t := tab(id) or { return 0 }
	if t.view == unsafe { nil } {
		return 0
	}
	seen := id in cur().shown() || id == app.floating || t == app.peek
	t.deaths = if now() > t.fell + 60 { u32(1) } else { t.deaths + 1 }
	t.fell = now()
	t.died = true
	if t.deaths < 3 {
		if seen || t.agent_owned {
			revive(id)
		}
	} else if seen {
		show_offer("${tr('This page stopped')}. ${tr("It stopped three times in a row, so it wasn't opened again. Your other tabs are fine.")}",
			'Reload')
		app.offer_do = fn [id] () {
			revive(id)
		}
	}
	return 0
}

// The page opened again in the web view it had, which keeps its way back.
fn revive(id u64) {
	mut t := tab(id) or { return }
	t.died = false
	if t.view != unsafe { nil } {
		page_open(t.view, t.url)
	}
}

// The background (Off, a colour, a gradient, a picture) as CSS, blended with the
// ground at 1 − strength; '' when it is off.
fn wall_paint() string {
	value := app.settings.wall_value
	k := 1 - app.settings.wall_strength
	veil := if k > 0.01 {
		'linear-gradient(alpha(@ground, ${k:.2f}), alpha(@ground, ${k:.2f}))'
	} else {
		''
	}
	layer := match app.settings.wall {
		'colour' { '' }
		'gradient' { gradient(value) }
		'picture' {
			if value == '' { return '' } else { 'url("file://${value}")' }
		}
		else { return '' }
	}
	layers := [veil, layer].filter(it != '').join(', ')
	mut css := if app.settings.wall == 'colour' { 'background-color: ${value}; ' } else { '' }
	if layers != '' {
		css += 'background-image: ${layers}; '
	}
	if app.settings.wall == 'picture' {
		css += 'background-size: cover; background-position: center; '
	}
	return css
}

// The background behind the blank tab; behind the sidebar too (on a blank tab,
// Glass off, no split): it fills the window, the column and strip at 0.6 over it.
fn paint_wall() {
	paint := wall_paint()
	t := tab(cur().active) or { &Tab{} }
	behind := paint != '' && app.settings.wall_behind && !app.settings.glass
		&& cur().shown().len == 1 && t.url == ''
	css := if paint == '' {
		''
	} else if behind {
		// paned.frame, not .frame: the column's viewport carries a frame class too.
		'paned.frame { ${paint}}
window.search .main, window.search .sheet, window.search .stage, window.search .pages,
window.search .wall { background: none; }
.side, .strip { background-color: alpha(@ground, 0.6); }
.side viewport { background: none; }'
	} else {
		'.wall { ${paint}}'
	}
	if css != app.wall_shown {
		app.wall_shown = css
		C.gtk_css_provider_load_from_data(app.wall_css, cs(css), css.len, unsafe { nil })
	}
}

// ---- Home tiles (HomeTiles.swift): the Home folder's bookmarks on a blank tab ----

fn is_home(b Bookmark) bool {
	return b.folder.to_lower() == 'home'
}

fn paint_tiles() {
	clear(app.tiles)
	if !app.settings.tiles {
		C.gtk_widget_hide(app.tiles)
		return
	}
	homes := app.bookmarks.filter(is_home(it))#[..12]
	// Fewer than a line of them stand in the middle, under the field.
	line := u32(if homes.len < 6 { homes.len + 1 } else { 6 })
	C.gtk_flow_box_set_max_children_per_line(app.tiles, line)
	for m in homes {
		C.gtk_container_add(app.tiles, tile(m))
	}
	if app.tile_adding {
		e := C.gtk_entry_new()
		add_class(e, 'tileadd')
		C.gtk_entry_set_placeholder_text(e, cs(tr('Address')))
		// A tile's width: the grid makes every tile as wide as its widest.
		C.gtk_entry_set_width_chars(e, 4)
		connect(e, 'activate', on_tile_add, unsafe { nil })
		connect(e, 'key-press-event', on_tile_add_key, unsafe { nil })
		connect(e, 'focus-out-event', on_tile_add_left, unsafe { nil })
		C.gtk_container_add(app.tiles, e)
		reveal(app.tiles)
		C.gtk_widget_grab_focus(e)
		return
	}
	plus := icon_button('plus', 18, 'tile')
	add_class(plus, 'plus')
	part_name(plus, 'tile-add')
	C.gtk_widget_set_tooltip_text(plus, cs(tr('Add a site')))
	connect(plus, 'clicked', on_tile_plus, unsafe { nil })
	C.gtk_container_add(app.tiles, plus)
	reveal(app.tiles)
}

// The site's icon (asked of WebKit's store once) or its letter, its name, and a close on hover.
fn tile(m Bookmark) voidptr {
	b := C.gtk_button_new()
	add_class(b, 'tile')
	C.gtk_widget_set_can_focus(b, 0)
	C.gtk_widget_set_tooltip_text(b, cs(m.url))
	inside := vbox(6)
	icon := app.tile_icons[m.url] or { unsafe { nil } }
	shown := if m.title != '' { m.title } else { site_name(m.url) }
	if icon != unsafe { nil } {
		pack(inside, picture(icon, 32), false, 0)
	} else {
		big := C.gtk_label_new(cs(letter(shown, '')))
		add_class(big, 'mark')
		C.gtk_widget_set_halign(big, C.GTK_ALIGN_CENTER)
		pack(inside, big, false, 0)
		if m.url !in app.tile_asked {
			app.tile_asked << m.url
			db := C.webkit_web_context_get_favicon_database(app.context)
			if db != unsafe { nil } {
				C.webkit_favicon_database_get_favicon(db, cs(m.url), unsafe { nil }, on_tile_icon,
					C.g_strdup(cs(m.url)))
			}
		}
	}
	name := title_label(shown)
	C.gtk_label_set_max_width_chars(name, 10)
	C.gtk_label_set_xalign(name, 0.5)
	pack(inside, name, false, 0)
	C.gtk_container_add(b, inside)
	set_str(b, c'url', m.url)
	connect(b, 'clicked', on_tile, unsafe { nil })
	tile_drag(b)
	x := icon_button('close', 8, 'tilex')
	C.gtk_widget_set_halign(x, C.GTK_ALIGN_END)
	C.gtk_widget_set_valign(x, C.GTK_ALIGN_START)
	C.gtk_widget_set_tooltip_text(x, cs(tr('Remove from Home')))
	set_str(x, c'url', m.url)
	connect(x, 'clicked', on_tile_x, unsafe { nil })
	o := C.gtk_overlay_new()
	C.gtk_container_add(o, b)
	C.gtk_overlay_add_overlay(o, x)
	return o
}

// The icon arrives later, keyed by its address: no widget is held while waiting.
fn on_tile_icon(db voidptr, res voidptr, data voidptr) {
	url := take(unsafe { &char(data) })
	s := C.webkit_favicon_database_get_favicon_finish(db, res, unsafe { nil })
	if s == unsafe { nil } {
		return
	}
	p := pixbuf_of(s)
	C.cairo_surface_destroy(s)
	if p != unsafe { nil } {
		app.tile_icons[url] = p
		// Not under an address being typed or a tile being carried; they show it next time.
		if !app.tile_adding && app.tile_from == '' {
			paint_tiles()
		}
	}
}

fn on_tile(b voidptr, _ voidptr) {
	field_close()
	load_tab(active_id(), get_str(b, c'url'))
}

// Its close takes the site out of Home.
fn on_tile_x(b voidptr, _ voidptr) {
	url := get_str(b, c'url')
	app.bookmarks = app.bookmarks.filter(!(it.url == url && is_home(it)))
	if !app.bookmarks.any(it.url == url) {
		sync_gone('url', url)
	}
	save_soon()
	paint_tiles()
}

fn on_tile_plus(_ voidptr, _ voidptr) {
	app.tile_adding = true
	paint_tiles()
}

fn on_tile_add(e voidptr, _ voidptr) {
	if url := address(entry_text(e)) {
		home_tile(url, site_name(url))
	} else {
		show_note("That isn't a website's address.")
	}
	C.g_idle_add(on_tile_add_end, unsafe { nil })
}

fn on_tile_add_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if ev.keyval == u32(C.GDK_KEY_Escape) {
		C.g_idle_add(on_tile_add_end, unsafe { nil })
		return 1
	}
	return 0
}

fn on_tile_add_left(_ voidptr, _ voidptr, _ voidptr) int {
	C.g_idle_add(on_tile_add_end, unsafe { nil })
	return 0
}

fn on_tile_add_end(_ voidptr) int {
	if app.tile_adding {
		app.tile_adding = false
		paint_tiles()
	}
	return 0
}

// A site at the end of the Home tiles, unless it is one already.
fn home_tile(url string, title string) bool {
	if app.bookmarks.any(it.url == url && is_home(it)) {
		return false
	}
	app.bookmarks << Bookmark{
		url:    url
		title:  title
		folder: 'Home'
	}
	save_soon()
	paint_tiles()
	return true
}

// Tab menu › Add to Home Tiles.
fn add_tile(id u64) {
	t := tab(id) or { return }
	show_note(if home_tile(t.url, t.title) { 'Bookmarked' } else { 'That site is a tile already.' })
}

// A tile dropped on another takes its place, in bookmarks.json's order too.
fn move_tile(marks []Bookmark, from string, to string) []Bookmark {
	mut i, mut j := -1, -1
	for n, b in marks {
		if is_home(b) && b.url == from && i < 0 {
			i = n
		}
		if is_home(b) && b.url == to && j < 0 {
			j = n
		}
	}
	if i < 0 || j < 0 || i == j {
		return marks
	}
	mut out := marks.clone()
	m := out[i]
	out.delete(i)
	out.insert(j, m)
	return out
}

fn tile_targets() []C.GtkTargetEntry {
	return [C.GtkTargetEntry{
		target: &char(c'search/tile')
		flags:  u32(C.GTK_TARGET_SAME_APP)
		info:   0
	}]
}

fn tile_drag(b voidptr) {
	t := tile_targets()
	C.gtk_drag_source_set(b, C.GDK_BUTTON1_MASK, t.data, t.len, C.GDK_ACTION_MOVE)
	C.gtk_drag_dest_set(b, C.GTK_DEST_DEFAULT_MOTION | C.GTK_DEST_DEFAULT_HIGHLIGHT, t.data,
		t.len, C.GDK_ACTION_MOVE)
	connect(b, 'drag-begin', on_tile_drag_begin, unsafe { nil })
	connect(b, 'drag-drop', on_tile_drop, unsafe { nil })
	connect(b, 'drag-end', on_tile_drag_end, unsafe { nil })
}

fn on_tile_drag_begin(b voidptr, _ voidptr, _ voidptr) {
	app.tile_from = get_str(b, c'url')
}

fn on_tile_drop(b voidptr, ctx voidptr, _ int, _ int, time u32, _ voidptr) int {
	app.tile_to = get_str(b, c'url')
	C.gtk_drag_finish(ctx, 1, 0, time)
	return 1
}

fn on_tile_drag_end(_ voidptr, _ voidptr, _ voidptr) {
	C.g_idle_add(on_tile_settled, unsafe { nil })
}

fn on_tile_settled(_ voidptr) int {
	tiles_moved(app.tile_from, app.tile_to)
	return 0
}

fn tiles_moved(from string, to string) {
	app.tile_from = ''
	app.tile_to = ''
	if from != '' && to != '' && from != to {
		app.bookmarks = move_tile(app.bookmarks, from, to)
		save_soon()
		paint_tiles()
	}
}

// Pastel or noir, never purple: the same names and stops as gradient() in antarjala/src/view.rs.
const gradient_stops = [
	['wheat', '#FFF8EE', '#FEDAB8'],
	['melon', '#FEF2DC', '#FFC98F'],
	['lagoon', '#D5E3E3', '#7799A5'],
	['tide', '#82C0CC', '#16697A'],
	['seaweed', '#254A50', '#0E1F22'],
	['noir', '#1E1E1E', '#0B0B0B'],
]

// One click for a colour, before the #hex.
const swatches = [
	['#D5E3E3', 'silver lake'],
	['#7799A5', 'lagoon'],
	['#254A50', 'seaweed'],
	['#FEF2DC', 'wheat'],
	['#FEDAB8', 'melon'],
	['#FFF8EE', 'cream'],
	['#EDE7E3', 'stone'],
	['#FFA62B', 'amber'],
	['#131313', 'noir'],
]

fn gradient(name string) string {
	want := renamed_gradient(name.trim_space().to_lower())
	g := gradient_stops.filter(it[0] == want)[0] or { gradient_stops[0] }
	return 'linear-gradient(160deg, ${g[1]}, ${g[2]})'
}

// ---- find ----

fn find_text(text string) {
	v := view_of(active_id())
	if v == unsafe { nil } {
		return
	}
	fc := C.webkit_web_view_get_find_controller(v)
	if text == '' {
		C.webkit_find_controller_search_finish(fc)
		C.gtk_label_set_text(app.find_count, c'')
		return
	}
	opts := u32(C.WEBKIT_FIND_OPTIONS_CASE_INSENSITIVE | C.WEBKIT_FIND_OPTIONS_WRAP_AROUND)
	C.webkit_find_controller_count_matches(fc, cs(text), opts, 1000)
	C.webkit_find_controller_search(fc, cs(text), opts, 1000)
}

fn find_step(forward bool) {
	v := view_of(active_id())
	if v == unsafe { nil } {
		return
	}
	fc := C.webkit_web_view_get_find_controller(v)
	if forward {
		C.webkit_find_controller_search_next(fc)
	} else {
		C.webkit_find_controller_search_previous(fc)
	}
}

fn watch_find(v voidptr) {
	fc := C.webkit_web_view_get_find_controller(v)
	connect(fc, 'counted-matches', on_counted, unsafe { nil })
	connect(fc, 'failed-to-find-text', on_not_found, unsafe { nil })
}

fn on_counted(_ voidptr, n u32, _ voidptr) {
	C.gtk_label_set_text(app.find_count, cs(n.str()))
}

fn on_not_found(_ voidptr, _ voidptr) {
	C.gtk_label_set_text(app.find_count, cs(tr('Not found')))
}

// ---- the site's switches, under the field ----

fn site_switches() {
	clear(app.site)
	t := tab(active_id()) or { return }
	h := host(t.url)
	if h == '' {
		C.gtk_widget_hide(app.site)
		return
	}
	app.site_host = h
	s := app.settings
	hidden := (app.hidden[h] or { []Hidden{} }).len
	marked := app.bookmarks.any(it.url == t.url)
	head := label('${h.trim_string_left('www.')}${if t.private { ' · ' + tr('private tab') } else { '' }}')
	pack(app.site, head, false, 2)
	switch_row('Block ads and trackers', s.shield && !paused(s.shield_paused, h), 'shield')
	if s.dusk {
		switch_row('Darken this site', !paused(s.dusk_off, h), 'dusk')
	}
	if s.keep_awake {
		switch_row('Keep this site awake', paused(s.awake_sites, h), 'awake')
	}
	line := hbox(6)
	mark_button := flat_button(if marked { 'Bookmarked' } else { 'Bookmark' })
	connect(mark_button, 'clicked', on_site_bookmark, unsafe { nil })
	pack(line, mark_button, false, 0)
	reader := flat_button('Reading mode')
	connect(reader, 'clicked', on_site_read, unsafe { nil })
	pack(line, reader, false, 0)
	hide := flat_button(if hidden > 0 { fill('Hidden here: {n}', {'n': hidden.str()}) } else { 'Hide something' })
	connect(hide, 'clicked', on_site_hide, ptr(u64(hidden)))
	pack(line, hide, false, 0)
	if t.url.starts_with('http://') || t.url.starts_with('https://') {
		translate := flat_button(if showing_translation(t) {
			'Show Original'
		} else {
			'Translate Page (Google)'
		})
		connect(translate, 'clicked', on_site_translate, unsafe { nil })
		pack(line, translate, false, 0)
	}
	pack(app.site, line, false, 4)
	reveal(app.site)
}

fn switch_row(text string, on bool, key string) {
	line := hbox(8)
	pack(line, label(tr(text)), true, 0)
	s := C.gtk_switch_new()
	C.gtk_switch_set_active(s, gb(on))
	C.gtk_widget_set_can_focus(s, 0)
	set_str(s, c'key', key)
	connect(s, 'state-set', on_site_switch, unsafe { nil })
	pack(line, s, false, 0)
	pack(app.site, line, false, 0)
}

// The site's own list, with `h` in it or out of it.
fn listed(sites []string, h string, on bool) []string {
	mut out := sites.filter(it != h)
	if on {
		out << h
	}
	return out
}

fn on_site_switch(s voidptr, state int, _ voidptr) int {
	on := state != 0
	h := app.site_host
	match get_str(s, c'key') {
		'shield' {
			app.settings.shield_paused = listed(app.settings.shield_paused, h, !on)
			tune_all()
			v := view_of(active_id())
			if v != unsafe { nil } {
				C.webkit_web_view_reload(v)
			}
		}
		'dusk' {
			app.settings.dusk_off = listed(app.settings.dusk_off, h, !on)
			dusk_all()
		}
		else {
			app.settings.awake_sites = listed(app.settings.awake_sites, h, on)
		}
	}
	save_soon()
	return 0
}

fn on_site_bookmark(b voidptr, _ voidptr) {
	toggle_bookmark(active_id())
	t := tab(active_id()) or { return }
	C.gtk_button_set_label(b, if app.bookmarks.any(it.url == t.url) {
		cs(tr('Bookmarked'))
	} else {
		cs(tr('Bookmark'))
	})
}

fn on_site_translate(_ voidptr, _ voidptr) {
	field_close()
	translate_tab(active_id())
}

fn on_site_read(_ voidptr, _ voidptr) {
	field_close()
	read_mode()
}

fn on_site_hide(_ voidptr, hidden voidptr) {
	field_close()
	if hidden != unsafe { nil } {
		open_panel('hidden')
	} else {
		pick()
	}
}
