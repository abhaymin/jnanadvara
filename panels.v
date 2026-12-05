// The cards over the page: history, bookmarks, downloads, passwords,
// settings, what is hidden here. Also find, split view and downloads.
module main

import os

fn close_panel() {
	C.gtk_widget_hide(app.panel)
}

fn on_close_panel(_ voidptr, _ voidptr) {
	close_panel()
}

fn panel_head(title string) {
	line := hbox(6)
	l := label(title)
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
	C.gtk_entry_set_placeholder_text(entry, cs(hint))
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
		'downloads' { launch(get_str(row, c'path')) }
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
		'just now'
	} else if s < 3600 {
		'${s / 60} min ago'
	} else if s < 86400 {
		'${s / 3600} h ago'
	} else {
		'${s / 86400} days ago'
	}
}

fn open_panel(which string) {
	if visible(app.panel) && app.panel_open == which {
		close_panel()
		return
	}
	app.panel_open = which
	field_close()
	clear(app.panel)
	match which {
		'history' { history_panel() }
		'bookmarks' { bookmarks_panel() }
		'downloads' { downloads_panel() }
		'passwords' { passwords_panel() }
		'hidden' { hidden_panel() }
		'extensions' { extensions_panel() }
		else { settings_panel() }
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
	save_soon()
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
		b := flat_button('Bring in from ${name} (${marks.len})')
		set_str(b, c'name', name)
		connect(b, 'clicked', on_import, unsafe { nil })
		pack(imports, b, false, 0)
	}
	pack(app.panel, imports, false, 0)
}

fn fill_bookmarks(text string) {
	for m in app.bookmarks.filter(matches(text, '${it.title} ${it.url} ${it.folder}')) {
		del := C.gtk_button_new_with_label(c'Delete')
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
	show_note('Brought in ${added} bookmarks from ${name}')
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
	panel_list('Search downloads')
}

fn fill_downloads(text string) {
	for d in app.downloads.reverse().filter(matches(text, it.path)) {
		show := C.gtk_button_new_with_label(c'Show in Folder')
		r := list_line(os.file_name(d.path), '${if d.done { 'Done' } else { 'Stopped' }} · ${host(d.url)}',
			[show])
		set_str(r, c'path', d.path)
		set_str(show, c'path', os.dir(d.path))
		connect(show, 'clicked', on_show_folder, unsafe { nil })
	}
}

fn on_show_folder(b voidptr, _ voidptr) {
	launch(get_str(b, c'path'))
}

fn launch(path string) {
	C.g_app_info_launch_default_for_uri(cs('file://${path}'), unsafe { nil }, unsafe { nil })
}

fn hidden_panel() {
	h := host((tab(active_id()) or { &Tab{} }).url)
	app.site_host = h
	panel_head('Hidden on ${h.trim_string_left('www.')}')
	panel_list('Search what is hidden')
	all := flat_button('Show Everything Here')
	C.gtk_widget_set_halign(all, C.GTK_ALIGN_START)
	connect(all, 'clicked', on_show_all_hidden, unsafe { nil })
	pack(app.panel, all, false, 0)
}

fn fill_hidden(text string) {
	items := app.hidden[app.site_host] or { []Hidden{} }
	for item in items.filter(matches(text, '${it.label} ${it.selector}')) {
		show := C.gtk_button_new_with_label(c'Show')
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

// ---- settings ----

fn settings_panel() {
	panel_head('Settings')
	stack := C.gtk_stack_new()
	switcher := C.gtk_stack_switcher_new()
	C.gtk_stack_switcher_set_stack(switcher, stack)
	C.gtk_widget_set_halign(switcher, C.GTK_ALIGN_START)
	pack(app.panel, switcher, false, 4)
	pack(app.panel, scrolled(stack), true, 0)
	s := app.settings

	general := section()
	mut kinds := engines.map([it.id, it.name])
	kinds << ['custom', 'Custom']
	choice_row(general, 'Search engine', kinds, s.engine, 'engine')
	text_row(general, 'Custom engine address (%s or {searchTerms})', s.custom_engine, 'custom_engine')
	keywords_rows(general)
	toggle_row(general, 'Peek at links (Shift-click)', s.peek, 'peek')
	translate_chips(general)
	C.gtk_stack_add_titled(stack, general, c'general', c'General')

	look := section()
	choice_row(look, 'Appearance', [['system', 'System'], ['light', 'Light'], ['dark', 'Dark']], s.theme, 'theme')
	toggle_row(look, 'Darken pages that stay light (when dark)', s.dusk, 'dusk')
	toggle_row(look, 'Glass: what is behind the window shows through the column', s.glass, 'glass')
	choice_row(look, 'Transparency', [['0', 'Tinted'], ['0.5', 'Half'], ['1', 'Clear']], clear_id(s.glass_clear),
		'glass_clear')
	wall := choice_row(look, 'Background', [['none', 'Off'], ['colour', 'A colour'],
		['gradient', 'A gradient'], ['picture', 'A picture']], s.wall, 'wall')
	picks := vbox(6)
	pack(look, picks, false, 0)
	value := text_row(look, 'Colour (#hex), gradient or picture path', s.wall_value, 'wall_value')
	wall_picks(picks, wall, value)
	choice_row(look, 'Strength', [['1', '100%'], ['0.7', '70%'], ['0.4', '40%']], strength_id(s.wall_strength),
		'wall_strength')
	toggle_row(look, 'Behind the sidebar (on a blank tab, with Glass off)', s.wall_behind,
		'wall_behind')
	C.gtk_stack_add_titled(stack, look, c'look', c'Appearance')

	tabs := section()
	choice_row(tabs, 'Tabs', [['side', 'Down the side'], ['top', 'Across the top']], s.layout,
		'layout')
	choice_row(tabs, 'The page', [['card', 'As a card'], ['edge', 'Edge to edge']], if s.page_card {
		'card'
	} else {
		'edge'
	}, 'page_card')
	choice_row(tabs, 'Sidebar on', [['left', 'The left'], ['right', 'The right']], s.side_position,
		'side_position')
	toggle_row(tabs, 'Hide the sidebar until the pointer is at its edge', s.side_hides, 'side_hides')
	toggle_row(tabs, 'Hide the New tab row', s.hide_new_tab_row, 'hide_new_tab_row')
	toggle_row(tabs, 'Site tiles on a new tab', s.tiles, 'tiles')
	toggle_row(tabs, 'Split View (Ctrl+Alt+N)', s.split_view, 'split_view')
	toggle_row(tabs, 'Keep selected sites awake', s.keep_awake, 'keep_awake')
	choice_row(tabs, 'Put tabs to sleep after', [['15', '15 minutes'], ['30', '30 minutes'],
		['60', 'An hour'], ['0', 'Never']], s.sleep_minutes.str(), 'sleep_minutes')
	names := app.spaces.map(it.name).join(', ')
	text_row(tabs, "This space's name (spaces: ${names}; Alt+1–9)", cur().name, 'space_name')
	C.gtk_stack_add_titled(stack, tabs, c'tabs', c'Tabs')

	privacy := section()
	toggle_row(privacy, 'Block ads and trackers', s.shield, 'shield')
	paused_on := if s.shield_paused.len == 0 { 'none' } else { s.shield_paused.join(', ') }
	note(privacy, "Paused on: ${paused_on}. Use the switch under a site's address (Ctrl+L).")
	wipe := flat_button('Clear Cookies and Site Data')
	C.gtk_widget_set_halign(wipe, C.GTK_ALIGN_START)
	connect(wipe, 'clicked', on_clear_data, unsafe { nil })
	pack(privacy, wipe, false, 4)
	C.gtk_stack_add_titled(stack, privacy, c'privacy', c'Privacy')

	about := section()
	note(about, 'Jñānadvāra, on Linux: a replica of driceroland/Search in V (GTK3 + WebKitGTK).')
	note(about, 'Your files: ${home()}')
	note(about, 'Reader script and ad-block rules: Search by Office Commun, MIT licence.')
	C.gtk_stack_add_titled(stack, about, c'about', c'About')
}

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

// Site keywords (Keyword.swift): word · name · Delete, then two fields and Add.
fn keywords_rows(b voidptr) {
	head := label('Site keywords: type the word, a space, then what to look for')
	pack(b, head, false, 4)
	app.keyword_list = vbox(2)
	pack(b, app.keyword_list, false, 0)
	fill_keywords()
	line := hbox(6)
	app.keyword_word = C.gtk_entry_new()
	C.gtk_entry_set_placeholder_text(app.keyword_word, c'yt')
	C.gtk_entry_set_width_chars(app.keyword_word, 6)
	pack(line, app.keyword_word, false, 0)
	app.keyword_where = C.gtk_entry_new()
	C.gtk_entry_set_placeholder_text(app.keyword_where, c'youtube.com/results?search_query=%s')
	pack(line, app.keyword_where, true, 0)
	add := flat_button('Add')
	pack(line, add, false, 0)
	pack(b, line, false, 0)
	app.keyword_why = label('')
	add_class(app.keyword_why, 'sub')
	C.gtk_widget_set_no_show_all(app.keyword_why, 1)
	pack(b, app.keyword_why, false, 0)
	connect(add, 'clicked', on_keyword_add, unsafe { nil })
	connect(app.keyword_word, 'activate', on_keyword_add, unsafe { nil })
	connect(app.keyword_where, 'activate', on_keyword_add, unsafe { nil })
}

fn fill_keywords() {
	clear(app.keyword_list)
	for k in app.settings.keywords {
		line := hbox(8)
		pack(line, label('${k.keyword} · ${site_name(k.template)}'), true, 0)
		del := flat_button('Delete')
		set_str(del, c'word', k.keyword)
		connect(del, 'clicked', on_keyword_delete, unsafe { nil })
		pack(line, del, false, 0)
		pack(app.keyword_list, line, false, 0)
	}
	C.gtk_widget_show_all(app.keyword_list)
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

// Translate to, as chips: the desktop's language first, then a few others.
fn translate_chips(b voidptr) {
	pack(b, label('Translate Page (Google) translates to'), false, 4)
	chips := hbox(4)
	desk := desktop_lang(os.getenv('LANG'))
	for o in [['', 'Desktop (${desk})'], ['en', 'English'], ['es', 'Spanish'], ['fr', 'French'],
		['de', 'German'], ['hi', 'Hindi'], ['ja', 'Japanese'], ['zh-CN', 'Chinese']] {
		c := flat_button(o[1])
		add_class(c, 'choice')
		set_class(c, 'on', o[0] == app.settings.translate_to)
		set_str(c, c'lang', o[0])
		connect(c, 'clicked', on_translate_chip, unsafe { nil })
		pack(chips, c, false, 0)
	}
	pack(b, chips, false, 0)
}

fn on_translate_chip(c voidptr, _ voidptr) {
	app.settings.translate_to = get_str(c, c'lang')
	for other in children_of(C.gtk_widget_get_parent(c)) {
		set_class(other, 'on', get_str(other, c'lang') == app.settings.translate_to)
	}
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

fn section() voidptr {
	b := vbox(6)
	C.gtk_widget_set_margin_start(b, 10)
	C.gtk_widget_set_margin_end(b, 10)
	C.gtk_widget_set_margin_top(b, 8)
	return b
}

fn note(b voidptr, text string) {
	l := label(text)
	add_class(l, 'sub')
	C.gtk_label_set_line_wrap(l, 1)
	pack(b, l, false, 2)
}

fn settings_changed() {
	apply_theme()
	apply_layout()
	tune_all()
	paint_wall()
	paint_tiles()
	save_soon()
}

// One setting, by its name in settings.json (and the space's name).
fn set_setting(key string, v string) {
	on := v == 'true'
	match key {
		'engine' { app.settings.engine = v }
		'custom_engine' { app.settings.custom_engine = v }
		'theme' { app.settings.theme = v }
		'dusk' { app.settings.dusk = on }
		'wall' { app.settings.wall = v }
		'wall_value' { app.settings.wall_value = v }
		'layout' { app.settings.layout = v }
		'split_view' { app.settings.split_view = on }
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
		'hide_new_tab_row' { app.settings.hide_new_tab_row = on }
		'tiles' { app.settings.tiles = on }
		'page_card' { app.settings.page_card = v == 'card' }
		'space_name' {
			if v.trim_space() != '' {
				mut s := cur()
				s.name = v.trim_space()
			}
		}
		else {}
	}
}

fn row_label(b voidptr, text string) voidptr {
	line := hbox(8)
	pack(line, label(text), true, 0)
	pack(b, line, false, 0)
	return line
}

fn toggle_row(b voidptr, text string, on bool, key string) {
	line := row_label(b, text)
	s := C.gtk_switch_new()
	C.gtk_switch_set_active(s, gb(on))
	set_str(s, c'key', key)
	connect(s, 'state-set', on_setting_switch, unsafe { nil })
	pack(line, s, false, 0)
}

fn on_setting_switch(s voidptr, state int, _ voidptr) int {
	set_setting(get_str(s, c'key'), if state != 0 { 'true' } else { 'false' })
	settings_changed()
	return 0
}

fn choice_row(b voidptr, text string, options [][]string, now_id string, key string) voidptr {
	line := row_label(b, text)
	c := C.gtk_combo_box_text_new()
	for o in options {
		C.gtk_combo_box_text_append(c, cs(o[0]), cs(o[1]))
	}
	C.gtk_combo_box_set_active_id(c, cs(now_id))
	set_str(c, c'key', key)
	connect(c, 'changed', on_setting_choice, unsafe { nil })
	pack(line, c, false, 0)
	return c
}

fn on_setting_choice(c voidptr, _ voidptr) {
	id := vstr(C.gtk_combo_box_get_active_id(c))
	if id != '' {
		set_setting(get_str(c, c'key'), id)
		settings_changed()
	}
}

fn text_row(b voidptr, text string, now_text string, key string) voidptr {
	l := label(text)
	add_class(l, 'sub')
	pack(b, l, false, 0)
	e := C.gtk_entry_new()
	C.gtk_entry_set_text(e, cs(now_text))
	set_str(e, c'key', key)
	connect(e, 'changed', on_setting_text, unsafe { nil })
	pack(b, e, false, 0)
	return e
}

// The gradients as chips, then the colours as swatches: one click sets the Background
// choice and the entry under them, which save as if chosen and typed.
fn wall_picks(b voidptr, wall voidptr, value voidptr) {
	grads := hbox(4)
	for i, g in gradient_stops {
		c := flat_button(g[0])
		add_class(c, 'wallpick', 'w${i}')
		wall_pick(c, 'gradient', g[0], wall, value)
		pack(grads, c, false, 0)
	}
	pack(b, grads, false, 0)
	colours := hbox(6)
	for i, w in swatches {
		c := C.gtk_button_new()
		add_class(c, 'swatch', 's${i}')
		C.gtk_widget_set_tooltip_text(c, cs('${w[1]} ${w[0]}'))
		wall_pick(c, 'colour', w[0], wall, value)
		pack(colours, c, false, 0)
	}
	pack(b, colours, false, 0)
	mark_wall_picks(b)
}

fn wall_pick(c voidptr, kind string, v string, wall voidptr, value voidptr) {
	set_str(c, c'kind', kind)
	set_str(c, c'value', v)
	C.g_object_set_data(c, c'wall', wall)
	C.g_object_set_data(c, c'entry', value)
	connect(c, 'clicked', on_wall_pick, unsafe { nil })
}

fn on_wall_pick(c voidptr, _ voidptr) {
	C.gtk_combo_box_set_active_id(C.g_object_get_data(c, c'wall'), cs(get_str(c, c'kind')))
	C.gtk_entry_set_text(C.g_object_get_data(c, c'entry'), cs(get_str(c, c'value')))
	mark_wall_picks(C.gtk_widget_get_parent(C.gtk_widget_get_parent(c)))
}

fn mark_wall_picks(b voidptr) {
	s := app.settings
	for row in children_of(b) {
		for c in children_of(row) {
			set_class(c, 'on', get_str(c, c'kind') == s.wall
				&& get_str(c, c'value').to_lower() == s.wall_value.to_lower())
		}
	}
}

fn on_setting_text(e voidptr, _ voidptr) {
	set_setting(get_str(e, c'key'), entry_text(e))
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

// ---- split view ----

fn split_view() {
	if !app.settings.split_view {
		show_note('Turn on Split View in Settings › Tabs')
		return
	}
	mut s := cur()
	if s.split_l != 0 {
		// Tabs › Separate Split Tabs: both stay open, apart.
		l := s.split_l
		s.split_l = 0
		s.split_r = 0
		unsplit_stage()
		show_tab(l)
		return
	}
	ids := s.tabs.filter(!it.pinned).map(it.id)
	here := s.active
	i := ids.index(here)
	mut other := if i >= 0 && i + 1 < ids.len { ids[i + 1] } else { u64(0) }
	if other == 0 {
		other = new_tab('', false, here)
	}
	s.split_l = here
	s.split_r = other
	s.right = true
	show_tab(other)
	if (tab(other) or { return }).url == '' {
		field_open(.address)
	}
}

// The two halves of a split, made the first time one is asked for: each a sheet for a
// tab's page to stand in, a card of its own when the page is one.
fn paned() voidptr {
	if app.split_paned == unsafe { nil } {
		app.split_paned = C.gtk_paned_new(C.GTK_ORIENTATION_HORIZONTAL)
		add_class(app.split_paned, 'split')
		C.g_object_ref_sink(app.split_paned)
		for first in [true, false] {
			half := vbox(0)
			add_class(half, 'sheet')
			if first {
				C.gtk_paned_pack1(app.split_paned, half, 1, 0)
			} else {
				C.gtk_paned_pack2(app.split_paned, half, 1, 0)
			}
		}
	}
	return app.split_paned
}

fn show_split(l u64, r u64) {
	// A blank tab in a split still needs a page to stand in its half.
	lv := ensure_view(l)
	rv := ensure_view(r)
	if lv == unsafe { nil } || rv == unsafe { nil } {
		return
	}
	p := paned()
	halves := children_of(p)
	for i, v in [lv, rv] {
		// Another space's split gives its pages back first.
		for c in children_of(halves[i]) {
			if c != v {
				back_to_stack(halves[i], c)
			}
		}
		parent := C.gtk_widget_get_parent(v)
		if parent != halves[i] {
			if parent != unsafe { nil } {
				C.gtk_container_remove(parent, v)
			}
			pack(halves[i], v, true, 0)
		}
	}
	if C.gtk_widget_get_parent(p) == unsafe { nil } {
		C.gtk_stack_add_named(app.stack, p, c'split')
	}
	C.gtk_widget_show_all(p)
	C.gtk_stack_set_visible_child(app.stack, p)
	if C.gtk_paned_get_position(p) <= 0 {
		C.gtk_paned_set_position(p, C.gtk_widget_get_allocated_width(app.stack) / 2)
	}
	C.gtk_widget_grab_focus(if cur().right { rv } else { lv })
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
	if app.split_paned == unsafe { nil } {
		return
	}
	for half in children_of(app.split_paned) {
		for c in children_of(half) {
			back_to_stack(half, c)
		}
	}
}

fn split_focus(right bool) {
	mut s := cur()
	if s.split_l == 0 {
		return
	}
	s.right = right
	v := view_of(if right { s.split_r } else { s.split_l })
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
	render()
}

// ---- downloads ----

fn on_download_started(_ voidptr, d voidptr, _ voidptr) {
	connect(d, 'decide-destination', on_decide_destination, unsafe { nil })
	connect(d, 'received-data', on_received_data, unsafe { nil })
	connect(d, 'finished', on_download_finished, unsafe { nil })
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
	C.webkit_download_set_destination(d, cs('file://${path}'))
	pill_show(name)
	return 1
}

// The pill above the column's foot: the drawn arrow, and what is coming down.
fn pill_show(text string) {
	C.gtk_label_set_text(app.pill_label, cs(text))
	reveal(app.pill)
}

fn destination_name(d voidptr) string {
	return vstr(C.webkit_download_get_destination(d)).all_after_last('/')
}

fn on_received_data(d voidptr, _ u64, _ voidptr) {
	pct := C.webkit_download_get_estimated_progress(d) * 100
	pill_show('${destination_name(d)} — ${pct:.0f}%')
}

fn on_download_finished(d voidptr, _ voidptr) {
	path := vstr(C.webkit_download_get_destination(d)).trim_string_left('file://')
	request := C.webkit_download_get_request(d)
	url := if request == unsafe { nil } { '' } else { vstr(C.webkit_uri_request_get_uri(request)) }
	response := C.webkit_download_get_response(d)
	ok := response == unsafe { nil } || C.webkit_uri_response_get_status_code(response) < 400
	app.downloads << Download{
		url:  url
		path: path
		done: ok
	}
	save_soon()
	pill_show('Done: ${path.all_after_last('/')}')
	C.g_timeout_add_seconds(4, on_pill_done, unsafe { nil })
}

fn on_pill_done(_ voidptr) int {
	C.gtk_widget_hide(app.pill)
	return 0
}

fn on_download_failed(_ voidptr, err &C.GError, _ voidptr) {
	show_note('Download stopped: ${vstr(err.message)}')
	C.gtk_widget_hide(app.pill)
}
