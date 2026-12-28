// Search's keyboard, with ⌘ as Ctrl, ⌥ as Alt and the space keys on Alt+1–9.
module main

import math

// One key press on the window; true when it was Search's to handle.
fn press(ev &C.GdkEventKey) bool {
	m := ev.state
	ctrl := m & u32(C.GDK_CONTROL_MASK) != 0
	shift := m & u32(C.GDK_SHIFT_MASK) != 0
	alt := m & u32(C.GDK_MOD1_MASK) != 0
	kv := ev.keyval
	ch := rune(C.gdk_keyval_to_unicode(C.gdk_keyval_to_lower(kv)))
	id := active_id()
	v := view_of(id)
	has_view := v != unsafe { nil }

	if kv == u32(C.GDK_KEY_Escape) && !ctrl && !alt {
		return escape()
	}
	if kv == u32(C.GDK_KEY_F5) {
		reload_active()
	} else if kv == u32(C.GDK_KEY_F12) {
		inspect(active_id())
	} else if kv == u32(C.GDK_KEY_F11) {
		gw := C.gtk_widget_get_window(app.window)
		if gw != unsafe { nil }
			&& C.gdk_window_get_state(gw) & u32(C.GDK_WINDOW_STATE_FULLSCREEN) != 0 {
			C.gtk_window_unfullscreen(app.window)
		} else {
			C.gtk_window_fullscreen(app.window)
		}
	} else if ctrl && alt && !shift && kv == u32(C.GDK_KEY_Left) {
		split_focus(false)
	} else if ctrl && alt && !shift && kv == u32(C.GDK_KEY_Right) {
		split_focus(true)
	} else if ctrl && alt && shift && ch == `d` {
		app.dusk_paused = !app.dusk_paused
		dusk_all()
		show_note(if app.dusk_paused { 'Darkening paused everywhere' } else { 'Darkening back on' })
	} else if ctrl && alt && ch == `n` {
		split_view()
	} else if ctrl && alt && ch == `l` {
		open_panel('passwords')
	} else if ctrl && alt && ch == `v` {
		virtual_type_clipboard(id)
	} else if ctrl && alt && ch == `r` {
		if has_view {
			C.webkit_web_view_reload_bypass_cache(v)
		}
	} else if alt && !ctrl && kv == u32(C.GDK_KEY_Left) {
		go_back()
	} else if alt && !ctrl && kv == u32(C.GDK_KEY_Right) {
		go_forward()
	} else if alt && !ctrl && ch >= `1` && ch <= `9` {
		switch_space(int(ch - `1`))
	} else if ctrl && (kv == u32(C.GDK_KEY_Tab) || kv == u32(C.GDK_KEY_ISO_Left_Tab)) {
		step(if shift || kv == u32(C.GDK_KEY_ISO_Left_Tab) { -1 } else { 1 })
	} else if ctrl && kv == u32(C.GDK_KEY_Page_Up) {
		step(-1)
	} else if ctrl && kv == u32(C.GDK_KEY_Page_Down) {
		step(1)
	} else if ctrl && alt && ch == `s` {
		toggle_compact_side()
	} else if ctrl && shift {
		match ch {
			`{`, `[` { step(-1) }
			`}`, `]` { step(1) }
			`n` { new_tab_and_field(true) }
			`t` { reopen() }
			`s` { toggle_layout() }
			`b` { toggle_bookmark(id) }
			`r` { read_mode() }
			`p` { float_video() }
			`h` { pick() }
			`u` { open_panel('hidden') }
			`a` { open_panel('ai') }
			`c` { copy_address(id) }
			`v` { paste_and_go() }
			`j` { open_panel('downloads') }
			`o` { open_panel('bookmarks') }
			`g` { find_step(false) }
			`i` {
				inspect(id)
			}
			`d` { dusk_here(id) }
			`+`, `=` { zoom(0.1) }
			else { return false }
		}
	} else if ctrl && !alt {
		match ch {
			`l` { field_open(.address) }
			`k` { field_open(.tabs) }
			`t` { new_tab_and_field(false) }
			`w` { close_tab(id) }
			`q` { C.gtk_window_close(app.window) }
			`[` { go_back() }
			`]` { go_forward() }
			`s` { toggle_fold() }
			`f` { open_find() }
			`g` { find_step(true) }
			`d` { duplicate(id) }
			`y` { open_panel('history') }
			`,` { open_settings() }
			`r` { reload_active() }
			`=`, `+` { zoom(0.1) }
			`-` { zoom(-0.1) }
			`0` {
				if has_view {
					C.webkit_web_view_set_zoom_level(v, 1.0)
				}
			}
			`1`...`9` { jump(int(ch - `0`)) }
			else { return false }
		}
	} else {
		return false
	}
	return true
}

// Escape: the topmost thing over the page goes away; false when there was none.
fn escape() bool {
	if app.vtype.serial != 0 {
		virtual_type_cancel(true)
		return true
	}
	if visible(app.field) {
		field_close()
	} else if visible(app.panel) {
		close_panel()
	} else if visible(app.find) {
		close_find()
	} else if app.popup != unsafe { nil } {
		close_popup()
	} else if visible(app.passkey_card) {
		passkey_decline()
	} else if app.peek != unsafe { nil } {
		close_peek()
	} else if visible(app.offer) {
		hide_offer()
		v := view_of(active_id())
		if v != unsafe { nil } {
			run_js(v, 'window.__searchVeil && window.__searchVeil.off()', then_nothing, 0)
		}
	} else {
		return own_escape()
	}
	return true
}

// Ctrl+Shift+D: this site darkened or left as it is.
fn dusk_here(id u64) {
	if !app.settings.dusk {
		show_note('Turn on Darken pages in Settings › Appearance')
		return
	}
	t := tab(id) or { return }
	h := host(t.url)
	if h == '' {
		return
	}
	now_off := h !in app.settings.dusk_off
	app.settings.dusk_off = listed(app.settings.dusk_off, h, now_off)
	dusk_all()
	save_soon()
	show_note(if now_off { 'Not darkened here' } else { 'Darkened here' })
}

fn zoom(by f64) {
	v := view_of(active_id())
	if v == unsafe { nil } {
		return
	}
	z := math.round((C.webkit_web_view_get_zoom_level(v) + by) * 10) / 10
	C.webkit_web_view_set_zoom_level(v, math.clamp(z, 0.3, 3.0))
	show_note('${C.webkit_web_view_get_zoom_level(v) * 100:.0f}%')
}
