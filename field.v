// The one field (Ctrl+L, Ctrl+T) and the tab switcher (Ctrl+K): a card over
// the page, suggestions under it, and the site's switches when it shows a page.
module main

import math

fn field_wire() {
	connect(app.entry, 'changed', on_field_changed, unsafe { nil })
	connect(app.entry, 'activate', on_field_activate, unsafe { nil })
	connect(app.entry, 'key-press-event', on_field_key, unsafe { nil })
	connect(app.hits, 'row-activated', on_hit_activated, unsafe { nil })
	connect(app.entry, 'focus-out-event', on_field_focus_out, unsafe { nil })
}

// Clicking the page puts the field away, as a click outside a card does.
fn on_field_focus_out(_ voidptr, _ voidptr, _ voidptr) int {
	C.g_idle_add(on_field_left, unsafe { nil })
	return 0
}

fn on_field_left(_ voidptr) int {
	focus := C.gtk_window_get_focus(app.window)
	inside := focus != unsafe { nil }
		&& (focus == app.entry || C.gtk_widget_is_ancestor(focus, app.field) != 0)
	if !inside && C.gtk_window_is_active(app.window) != 0 {
		field_close()
	}
	return 0
}

fn blank_in_front() bool {
	return (tab(active_id()) or { &Tab{} }).url == ''
}

fn on_reposition_field(_ voidptr) int {
	if visible(app.field) {
		place_field()
		sync_split_blank_prompts()
	}
	return 0
}

fn field_open(mode Mode) {
	app.mode = mode
	t := tab(active_id()) or { &Tab{} }
	blank := t.url == ''
	text := if mode == .address && !blank { editable(t.url) } else { '' }
	C.gtk_entry_set_placeholder_text(app.entry, if mode == .tabs {
		cs(tr('Switch to tab'))
	} else {
		cs(tr('Search or enter address'))
	})
	app.quiet = true
	C.gtk_entry_set_text(app.entry, cs(text))
	app.quiet = false
	app.typed = text
	close_panel()
	place_field()
	reveal(app.field)
	sync_split_blank_prompts()
	if cur().shown().len > 1 {
		C.g_idle_add(on_reposition_field, unsafe { nil })
	}
	if mode == .address && !blank {
		site_switches()
	} else {
		C.gtk_widget_hide(app.site)
	}
	refresh('', mode == .address)
	C.gtk_widget_grab_focus(app.entry)
	C.gtk_editable_select_region(app.entry, 0, -1)
}

// Over the page, centred; in a split over the page in use, not across them all.
fn place_field() {
	at := cur().shown().index(active_id())
	mut before, mut above, mut after := 0, 0, 0
	room := C.gtk_widget_get_allocated_width(app.stack)
	// Before the window is first laid out nothing has a size yet.
	mut width := if room > 1 { math.max(200, math.min(560, room - 32)) } else { 560 }
	split := cur().shown().len > 1 && at < app.quarters.len
	if split {
		sheet := app.quarters[at]
		C.gtk_widget_translate_coordinates(sheet, app.stack, 0, 0, &before, &above)
		wide := C.gtk_widget_get_allocated_width(sheet)
		after = math.max(0, room - before - wide)
		width = math.max(200, math.min(560, wide - 32))
	}
	// In the lamp's doorway it stands on the threshold.
	indoors := blank_in_front() && doorway_fits()
	set_class(app.field, 'indoors', indoors)
	top := if indoors {
		width = door_wide - 72
		door_top + door_high - 84
	} else if above > 0 || width < 560 {
		48
	} else {
		96
	}
	C.gtk_widget_set_margin_top(app.field, above + top)
	start, end := if right_to_left() { after, before } else { before, after }
	C.gtk_widget_set_margin_start(app.field, start)
	C.gtk_widget_set_margin_end(app.field, end)
	C.gtk_widget_set_size_request(app.field, width, -1)
	place_doorway()
}

// The lamp's doorway on a new tab: as wide and high as the approved drawing's, where there is room for it.
const door_wide = 460
const door_high = 380
const door_top = 40

fn doorway_fits() bool {
	return app.settings.skin == 'lamp' && cur().shown().len < 2 && C.gtk_widget_get_allocated_width(app.stack) >= door_wide + 32
		&& C.gtk_widget_get_allocated_height(app.stack) >= door_top + door_high + 40
}

fn place_doorway() {
	on := doorway_fits()
	C.gtk_widget_set_visible(app.doorway, gb(on))
	C.gtk_widget_set_margin_top(app.tiles, if on { 32 } else { 184 })
}

fn on_doorway_draw(w voidptr, cr voidptr, _ voidptr) int {
	C.search_doorway(w, cr, door_wide, gb(is_dark()))
	return 1
}

// The cards over the page keep inside it when the window is a small one.
fn on_stage_size(_ voidptr, _ voidptr, _ voidptr) {
	wide, high := C.gtk_widget_get_allocated_width(app.stack), C.gtk_widget_get_allocated_height(app.stack)
	if wide != app.stage_wide || high != app.stage_high {
		app.stage_wide, app.stage_high = wide, high
		C.g_idle_add(on_stage_sized, unsafe { nil })
	}
}

fn on_stage_sized(_ voidptr) int {
	C.gtk_widget_set_size_request(app.panel, math.max(200, math.min(620, app.stage_wide - 32)), math.max(160, math.min(520, app.stage_high - 80)))
	place_field()
	return 0
}

fn field_close() {
	if blank_in_front() {
		if app.mode == .tabs {
			field_open(.address)
		}
		return
	}
	if !visible(app.field) {
		return
	}
	C.gtk_widget_hide(app.field)
	sync_split_blank_prompts()
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
}

fn on_field_changed(e voidptr, _ voidptr) {
	if app.quiet {
		return
	}
	text := entry_text(e)
	grew := text.len > app.typed.len
	app.typed = text
	C.gtk_widget_hide(app.site)
	refresh(text, false)
	if grew && app.mode == .address {
		// GTK moves the cursor only after "changed"; finish the address once it has.
		C.g_idle_add(on_field_grew, unsafe { nil })
	}
}

// Typing at the end of the field finishes the address from the top suggestion.
fn on_field_grew(_ voidptr) int {
	text := entry_text(app.entry)
	n := text.runes().len
	if text == app.typed && C.gtk_editable_get_position(app.entry) == n {
		if done := complete(text, app.hit_list) {
			app.quiet = true
			C.gtk_entry_set_text(app.entry, cs(done))
			C.gtk_editable_select_region(app.entry, n, -1)
			app.quiet = false
		}
	}
	return 0
}

// The suggestions for `text`; `fresh`: none yet, the field just opened on a page.
fn refresh(text string, fresh bool) {
	mut tabs := []&Tab{}
	for s in app.spaces {
		tabs << s.tabs.filter(it.url != '')
	}
	mut hits := []Hit{}
	if app.mode == .tabs && text.trim_space() == '' {
		tabs.sort(a.used > b.used)
		hits = tabs#[..12].map(Hit{
			kind:  .tab
			tab:   it.id
			title: it.name()
			url:   it.url
		})
	} else if !fresh {
		mut known := tabs.map(Known{
			kind:  .tab
			tab:   it.id
			title: it.title
			url:   it.url
			last:  it.used
		})
		if app.mode == .address {
			known << app.bookmarks.map(Known{
				kind:  .bookmark
				title: it.title
				url:   it.url
			})
			known << app.history.map(Known{
				kind:   .history
				title:  it.title
				url:    it.url
				visits: it.visits
				last:   it.last
			})
		}
		hits = suggest(text, known)
	}
	clear(app.hits)
	for h in hits {
		sub := match h.kind {
			.tab { fill('Open tab · {site}', {'site': bare(h.url)}) }
			.bookmark { fill('Bookmark · {site}', {'site': bare(h.url)}) }
			.history { bare(h.url) }
		}
		C.gtk_container_add(app.hits, hit_row(if h.title == '' { sub } else { h.title }, sub))
	}
	words := text.trim_space()
	if app.mode == .address && words != '' && !fresh {
		// A site keyword is read first: "yt cats" searches YouTube, whatever the engine.
		last := if k := keyword_match(text, app.settings.keywords) {
			fill('Search {site} for “{words}”', {'site': site_name(k.keyword.template), 'words': k.words})
		} else {
			fill('Search {site} for “{words}”', {'site': engine_name(app.settings.engine, app.settings.custom_engine), 'words': words})
		}
		C.gtk_container_add(app.hits, hit_row(last, ''))
	}
	C.gtk_widget_show_all(app.hits)
	C.gtk_widget_set_visible(app.hits, gb(children_of(app.hits).len > 0))
	// The suggestions open where the tiles are.
	C.gtk_widget_set_child_visible(app.tiles, gb(children_of(app.hits).len == 0))
	C.gtk_widget_queue_draw(app.wall)
	app.hit_list = hits
	if app.mode == .tabs {
		pick_hit(0)
	} else {
		C.gtk_list_box_unselect_all(app.hits)
	}
}

fn hit_row(title string, sub string) voidptr {
	r := C.gtk_list_box_row_new()
	b := vbox(0)
	t := label(title)
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_END)
	pack(b, t, false, 0)
	if sub != '' && sub != title {
		s := label(sub)
		add_class(s, 'sub')
		C.gtk_label_set_ellipsize(s, C.PANGO_ELLIPSIZE_MIDDLE)
		pack(b, s, false, 0)
	}
	C.gtk_container_add(r, b)
	return r
}

fn pick_hit(i int) {
	r := C.gtk_list_box_get_row_at_index(app.hits, i)
	if r != unsafe { nil } {
		C.gtk_list_box_select_row(app.hits, r)
	} else {
		C.gtk_list_box_unselect_all(app.hits)
	}
}

fn selected_hit() int {
	r := C.gtk_list_box_get_selected_row(app.hits)
	return if r == unsafe { nil } { -1 } else { C.gtk_list_box_row_get_index(r) }
}

fn on_field_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	kv := ev.keyval
	n := children_of(app.hits).len
	at := selected_hit()
	if kv == u32(C.GDK_KEY_Escape) {
		field_close()
	} else if kv == u32(C.GDK_KEY_Down) || (kv == u32(C.GDK_KEY_Tab) && n > 0) {
		pick_hit(if at + 1 >= n { 0 } else { at + 1 })
	} else if kv == u32(C.GDK_KEY_Up) || kv == u32(C.GDK_KEY_ISO_Left_Tab) {
		pick_hit(if at <= 0 { n - 1 } else { at - 1 })
	} else {
		return 0
	}
	return 1
}

fn on_hit_activated(_ voidptr, row voidptr, _ voidptr) {
	C.gtk_list_box_select_row(app.hits, row)
	field_go()
}

fn on_field_activate(_ voidptr, _ voidptr) {
	field_go()
}

fn field_go() {
	text := entry_text(app.entry)
	// Typed whole in the app's own field, and there only, these open (a page, a link and an extension can't).
	if text.trim_space() in [passwords_url, downloads_url] {
		open_own(text.trim_space())
		return
	}
	at := selected_hit()
	t := tmpl()
	here := active_id()
	C.gtk_widget_hide(app.field)
	if at >= 0 && at < app.hit_list.len {
		hit := app.hit_list[at]
		if hit.kind == .tab {
			// From a fresh blank tab, switching leaves no blank tab behind.
			was := tab(here) or { &Tab{} }
			blank := was.id != 0 && was.url == '' && was.view == unsafe { nil }
			show_tab(hit.tab)
			if blank && here != hit.tab {
				close_tab(here)
				show_tab(hit.tab)
			}
		} else if app.mode == .address {
			load_tab(loadable(here), hit.url)
		}
		return
	}
	if app.mode == .tabs {
		return
	}
	// The last row, "Search … for", or what was typed; a site keyword before either.
	url := if at >= 0 && keyword_match(text, app.settings.keywords) == none {
		search(text, t)
	} else {
		place_for(text, t, app.settings.keywords)
	}
	if u := url {
		load_tab(loadable(here), u)
	}
}
