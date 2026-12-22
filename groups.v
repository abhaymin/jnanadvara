// Search's tab order (TabGroups.swift, PinDrop.swift, TabDrag.swift). The rules
// work on a Space alone, so groups_test.v checks what a drop or a menu does.
module main

// Spaces.colours: none, blue, green, orange, red, violet; light and dark alike.
const group_colours = ['#737885', '#4285F5', '#33A873', '#F59E33', '#E65466', '#9E66E6']
const colour_names = ['None', 'Blue', 'Green', 'Orange', 'Red', 'Violet']

// Kept after every change: pinned and private tabs in no group, each group's
// tabs gathered at its first tab's place in their order, no group left empty.
fn normalize(mut s Space) {
	ids := s.groups.map(it.id)
	for mut t in s.tabs {
		if t.pinned || t.private || t.group !in ids {
			t.group = 0
		}
	}
	mut out := []&Tab{}
	mut seen := []int{}
	for t in s.tabs {
		if t.group == 0 {
			out << t
		} else if t.group !in seen {
			seen << t.group
			out << s.tabs.filter(it.group == t.group)
		}
	}
	s.tabs = out
	s.groups = s.groups.filter(it.id in seen)
	// A closed or pinned tab leaves its split, and one page alone is no split.
	open := s.tabs.filter(!it.pinned).map(it.id)
	s.splits = s.splits.map(it.filter(it in open)).filter(it.len > 1)
}

// Which split a tab is in, -1 when none.
fn (s &Space) split_at(id u64) int {
	for i, tabs in s.splits {
		if id in tabs {
			return i
		}
	}
	return -1
}

// The tabs on screen: the one in front, or all of its split.
fn (s &Space) shown() []u64 {
	i := s.split_at(s.active)
	return if i >= 0 { s.splits[i] } else { [s.active] }
}

// `id` joins the split `with` is in, or starts one with it; false when that split is full.
fn join_split(mut s Space, id u64, with u64) bool {
	at := s.split_at(with)
	if id == with || (at >= 0 && id in s.splits[at]) {
		return true
	}
	if at >= 0 && s.splits[at].len >= 4 {
		return false
	}
	// In the column it stands right after the tab it joined.
	i := index_of(s, with)
	s.tabs[i].pinned = false
	mut after := u64(0)
	for t in s.tabs[i + 1..] {
		if t.id != id {
			after = t.id
			break
		}
	}
	for j in 0 .. s.splits.len {
		s.splits[j] = s.splits[j].filter(it != id)
	}
	if at >= 0 {
		s.splits[at] << id
	} else {
		s.splits << [with, id]
	}
	place(mut s, id, after, false, s.tabs[i].group)
	return true
}

fn index_of(s &Space, id u64) int {
	for i, t in s.tabs {
		if t.id == id {
			return i
		}
	}
	return -1
}

fn group_index(s &Space, g int) int {
	for i, x in s.groups {
		if x.id == g {
			return i
		}
	}
	return -1
}

// The tab `id` let go before `before` (0: at the end), pinned or in `group`.
// A private tab can't be pinned and goes in no group: it only changes place.
fn place(mut s Space, id u64, before u64, pinned bool, group int) {
	i := index_of(s, id)
	if i < 0 {
		return
	}
	mut t := s.tabs[i]
	// Let go on itself, it keeps its place.
	mut b := before
	if b == id {
		b = if i + 1 < s.tabs.len { s.tabs[i + 1].id } else { u64(0) }
	}
	s.tabs.delete(i)
	t.pinned = pinned && !t.private
	t.group = if t.pinned || t.private { 0 } else { group }
	at := index_of(s, b)
	if b == 0 || at < 0 {
		s.tabs << t
	} else {
		s.tabs.insert(at, t)
	}
	normalize(mut s)
}

// Whatever follows a group's last tab (0 when nothing does): where its end is.
fn after_group(s &Space, g int, leaving u64) u64 {
	mut last := -1
	for i, t in s.tabs {
		if t.group == g && t.id != leaving {
			last = i
		}
	}
	return if last >= 0 && last + 1 < s.tabs.len { s.tabs[last + 1].id } else { u64(0) }
}

// On a row: before it, unpinned, in that row's group or in none.
fn drop_on_row(mut s Space, id u64, row u64) {
	at := index_of(s, row)
	if at >= 0 {
		place(mut s, id, row, false, s.tabs[at].group)
	}
}

// Under a row: after it, in that row's group or in none.
fn drop_after_row(mut s Space, id u64, row u64) {
	at := index_of(s, row)
	if at >= 0 && id != row {
		rest := s.tabs[at + 1..].filter(it.id != id)
		place(mut s, id, if rest.len > 0 { rest[0].id } else { u64(0) }, false, s.tabs[at].group)
	}
}

// On a group's heading: into the group, at its end.
fn drop_on_heading(mut s Space, id u64, g int) {
	if s.tabs.any(it.group == g) {
		place(mut s, id, after_group(s, g, 0), false, g)
	}
}

// On a pin: pinned, before it. On the pins' area (pin 0): pinned, at the end.
fn drop_on_pin(mut s Space, id u64, pin u64) {
	place(mut s, id, pin, true, 0)
}

// On + New tab: at the end, unpinned, in no group.
fn drop_at_end(mut s Space, id u64) {
	place(mut s, id, 0, false, 0)
}

// Tab menu › Add to New Group: "Group N", N one more than the space's groups.
fn new_group(mut s Space, id u64, g int) bool {
	at := index_of(s, id)
	if at < 0 || s.tabs[at].pinned || s.tabs[at].private {
		return false
	}
	s.groups << Group{
		id:   g
		name: fill('Group {n}', {'n': (s.groups.len + 1).str()})
	}
	place(mut s, id, id, false, g)
	return true
}

// Tab menu › Remove from Group: out, just after the rest of its group.
fn leave_group(mut s Space, id u64) {
	at := index_of(s, id)
	if at < 0 || s.tabs[at].group == 0 {
		return
	}
	g := s.tabs[at].group
	before := after_group(s, g, id)
	place(mut s, id, if before == 0 && s.tabs.filter(it.group == g).len == 1 { id } else { before },
		false, 0)
}

// Ungroup Tabs: the tabs stay where they are, the group goes.
fn ungroup(mut s Space, g int) {
	for mut t in s.tabs {
		if t.group == g {
			t.group = 0
		}
	}
	normalize(mut s)
}

// What the column shows of a group: all of it, or folded, only its live tab.
fn shown_in_group(s &Space, group int, live bool) bool {
	if group == 0 || live {
		return true
	}
	i := group_index(s, group)
	return i < 0 || !s.groups[i].collapsed
}

// ---- in the column: headings, their menu, renaming, carrying tabs ----

// Where a carried tab was let go: a row, a heading, a pin, the pins' area, + New tab.
struct Drop {
	kind string
	at   u64 // the tab, or the group, it was let go on
}

fn set_group(w voidptr, g int) {
	C.g_object_set_data(w, c'group', ptr(u64(g)))
}

fn get_group(w voidptr) int {
	return int(num(C.g_object_get_data(w, c'group')))
}

fn colour_of(s &Space, g int) int {
	i := group_index(s, g)
	return if i < 0 { 0 } else { s.groups[i].colour }
}

// A heading's dot and name, or the field its new name is typed in; in the column, a chevron.
fn heading_line(g Group, chevron bool) voidptr {
	line := hbox(8)
	dot := C.gtk_label_new(c'')
	add_class(dot, 'dot', 'c${g.colour}')
	C.gtk_widget_set_valign(dot, C.GTK_ALIGN_CENTER)
	pack(line, dot, false, 0)
	if app.editing == g.id {
		e := C.gtk_entry_new()
		C.gtk_entry_set_text(e, cs(app.draft))
		C.gtk_entry_set_width_chars(e, 8)
		connect(e, 'changed', on_name_changed, unsafe { nil })
		connect(e, 'activate', on_name_done, unsafe { nil })
		connect(e, 'key-press-event', on_name_key, unsafe { nil })
		connect(e, 'focus-out-event', on_name_left, unsafe { nil })
		pack(line, e, true, 0)
		app.name_entry = e
	} else if chevron {
		pack(line, title_label(g.name), true, 0)
	} else {
		// A chip is as wide as its name, up to 12 letters.
		name := title_label(g.name)
		C.gtk_label_set_width_chars(name, if g.name.len < 12 { g.name.len + 1 } else { 12 })
		C.gtk_label_set_max_width_chars(name, 12)
		pack(line, name, false, 0)
	}
	if chevron {
		pack(line, drawn(if g.collapsed { 'right' } else { 'down' }, 10), false, 0)
	}
	return line
}

fn heading_row(g Group) voidptr {
	row := C.gtk_list_box_row_new()
	add_class(row, 'group')
	set_group(row, g.id)
	C.gtk_widget_set_can_focus(row, 0)
	if app.settings.side_compact && !side_hidden() {
		dot := C.gtk_label_new(c'')
		add_class(dot, 'dot', 'c${g.colour}')
		C.gtk_widget_set_halign(dot, C.GTK_ALIGN_CENTER)
		C.gtk_widget_set_valign(dot, C.GTK_ALIGN_CENTER)
		C.gtk_widget_set_tooltip_text(row, cs(g.name))
		C.gtk_container_add(row, dot)
	} else {
		C.gtk_container_add(row, heading_line(g, true))
	}
	drop_site(row, 'head', u64(g.id))
	return row
}

// Across the top: a chip that folds the group, or holds its name being typed.
fn heading_chip(g Group) voidptr {
	if app.editing == g.id {
		b := heading_line(g, false)
		add_class(b, 'chip', 'group')
		return b
	}
	b := C.gtk_button_new()
	add_class(b, 'chip', 'group')
	C.gtk_widget_set_can_focus(b, 0)
	C.gtk_container_add(b, heading_line(g, false))
	set_group(b, g.id)
	connect(b, 'clicked', on_group_clicked, unsafe { nil })
	connect(b, 'button-press-event', on_group_press, unsafe { nil })
	drop_site(b, 'head', u64(g.id))
	return b
}

fn on_group_clicked(b voidptr, _ voidptr) {
	toggle_group(get_group(b))
}

fn on_group_press(b voidptr, ev voidptr, _ voidptr) int {
	mut button := u32(0)
	C.gdk_event_get_button(ev, &button)
	if button == 3 {
		group_menu(get_group(b), ev)
		return 1
	}
	return 0
}

fn toggle_group(g int) {
	mut s := cur()
	i := group_index(s, g)
	if i >= 0 {
		s.groups[i].collapsed = !s.groups[i].collapsed
		render()
		save_soon()
	}
}

fn menu_item(menu voidptr, text string, act string, g int) {
	item := C.gtk_menu_item_new_with_label(cs(tr(text)))
	set_group(item, g)
	set_str(item, c'act', act)
	connect(item, 'activate', on_group_item, unsafe { nil })
	C.gtk_menu_shell_append(menu, item)
}

fn separator(menu voidptr) {
	C.gtk_menu_shell_append(menu, C.gtk_separator_menu_item_new())
}

// The heading's menu, Search's own.
fn group_menu(g int, ev voidptr) {
	s := cur()
	i := group_index(s, g)
	if i < 0 {
		return
	}
	grp := s.groups[i]
	menu := C.gtk_menu_new()
	menu_item(menu, 'New Tab in Group', 'new', g)
	separator(menu)
	menu_item(menu, 'Rename Group', 'rename', g)
	menu_item(menu, if grp.collapsed { 'Expand Group' } else { 'Collapse Group' }, 'fold', g)
	colours := C.gtk_menu_new()
	for n, name in colour_names {
		item := C.gtk_check_menu_item_new_with_label(cs(tr(name)))
		C.gtk_check_menu_item_set_draw_as_radio(item, 1)
		// Set before it is wired: setting it emits activate.
		C.gtk_check_menu_item_set_active(item, gb(n == grp.colour))
		set_group(item, g)
		set_str(item, c'act', 'colour ${n}')
		connect(item, 'activate', on_group_item, unsafe { nil })
		C.gtk_menu_shell_append(colours, item)
	}
	colour := C.gtk_menu_item_new_with_label(cs(tr('Colour')))
	C.gtk_menu_item_set_submenu(colour, colours)
	C.gtk_menu_shell_append(menu, colour)
	separator(menu)
	menu_item(menu, 'Ungroup Tabs', 'ungroup', g)
	menu_item(menu, 'Close Group', 'close', g)
	C.gtk_widget_show_all(menu)
	C.gtk_menu_popup_at_pointer(menu, ev)
}

fn on_group_item(item voidptr, _ voidptr) {
	g := get_group(item)
	act := get_str(item, c'act')
	mut s := cur()
	match act {
		'new' {
			id := new_tab('', false, 0)
			drop_on_heading(mut s, id, g)
			show_tab(id)
			field_open(.address)
		}
		'rename' {
			start_naming(g)
		}
		'fold' {
			toggle_group(g)
		}
		'ungroup' {
			ungroup(mut s, g)
			render()
		}
		'close' {
			for id in s.tabs.filter(it.group == g).map(it.id) {
				close_tab(id)
			}
		}
		else {
			i := group_index(s, g)
			if i >= 0 && act.starts_with('colour ') {
				s.groups[i].colour = act.all_after(' ').int()
				render()
			}
		}
	}
	save_soon()
}

// Tab menu › Add to New Group: the group made, its name ready to type.
fn group_tab(id u64) {
	mut s := cur()
	g := app.next_group
	if new_group(mut s, id, g) {
		app.next_group++
		save_soon()
		start_naming(g)
	}
}

fn ungroup_tab(id u64) {
	mut s := cur()
	leave_group(mut s, id)
	render()
	save_soon()
}

// ---- renaming, in the heading itself ----

fn start_naming(g int) {
	s := cur()
	i := group_index(s, g)
	if i < 0 {
		return
	}
	app.editing = g
	app.draft = s.groups[i].name
	app.naming = false
	render()
}

fn on_name_changed(e voidptr, _ voidptr) {
	app.draft = entry_text(e)
}

// Enter keeps the name, Esc leaves the old one; either way after the entry's own handler is done.
fn on_name_done(_ voidptr, _ voidptr) {
	C.g_idle_add(on_name_end, unsafe { nil })
}

fn on_name_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if ev.keyval == u32(C.GDK_KEY_Escape) {
		app.draft = ''
		C.g_idle_add(on_name_end, unsafe { nil })
		return 1
	}
	return 0
}

// Clicking elsewhere keeps what was typed.
fn on_name_left(_ voidptr, _ voidptr, _ voidptr) int {
	C.g_idle_add(on_name_end, unsafe { nil })
	return 0
}

fn on_name_end(_ voidptr) int {
	g := app.editing
	if g == 0 {
		return 0
	}
	app.editing = 0
	app.naming = false
	mut s := cur()
	i := group_index(s, g)
	name := app.draft.trim_space()
	if i >= 0 && name != '' {
		s.groups[i].name = name
		save_soon()
	}
	render()
	return 0
}

// ---- carrying a tab (GTK3 drag and drop, inside this window only) ----

fn tab_targets() []C.GtkTargetEntry {
	return [C.GtkTargetEntry{
		target: &char(c'search/tab')
		flags:  u32(C.GTK_TARGET_SAME_APP)
		info:   0
	}]
}

// A row (through the event box in it: a row has no window), a pin or a chip.
fn drag_source(w voidptr, id u64) {
	t := tab_targets()
	C.gtk_drag_source_set(w, C.GDK_BUTTON1_MASK, t.data, t.len, C.GDK_ACTION_MOVE)
	set_id(w, id)
	connect(w, 'drag-begin', on_drag_begin, unsafe { nil })
	connect(w, 'drag-end', on_drag_end, unsafe { nil })
}

// Somewhere a carried tab can be let go; `kind` says what that does (see drag_settled).
fn drop_site(w voidptr, kind string, at u64) {
	t := tab_targets()
	C.gtk_drag_dest_set(w, C.GTK_DEST_DEFAULT_MOTION | C.GTK_DEST_DEFAULT_HIGHLIGHT, t.data,
		t.len, C.GDK_ACTION_MOVE)
	set_str(w, c'drop', kind)
	C.g_object_set_data(w, c'at', ptr(at))
	connect(w, 'drag-drop', on_drop, unsafe { nil })
	if kind == 'row' {
		connect(w, 'drag-motion', on_row_motion, unsafe { nil })
		connect(w, 'drag-leave', on_row_leave, unsafe { nil })
	}
}

// On a tab, the middle half merges with it and the edges move: 'merge', 'row' (before) or 'after'.
fn row_drop(w voidptr, x int, y int) string {
	chip := app.settings.layout == 'top'
	at, all := if chip { x, C.gtk_widget_get_allocated_width(w) } else { y, C.gtk_widget_get_allocated_height(w) }
	if at < all / 4 {
		return 'row'
	}
	if at >= all - all / 4 {
		return 'after'
	}
	return if may_merge(app.dragging, num(C.g_object_get_data(w, c'at'))) { 'merge' } else { 'row' }
}

fn may_merge(id u64, with u64) bool {
	s := cur()
	a, b := tab(id) or { return false }, tab(with) or { return false }
	at := s.split_at(with)
	return id != with && a.url != settings_url && b.url != settings_url
		&& (at < 0 || (s.splits[at].len < 4 && id !in s.splits[at]))
}

fn on_row_motion(w voidptr, _ voidptr, x int, y int, _ u32, _ voidptr) int {
	kind := row_drop(w, x, y)
	set_class(w, 'merge', kind == 'merge')
	set_class(w, 'after', kind == 'after')
	return 0
}

fn on_row_leave(w voidptr, _ voidptr, _ u32, _ voidptr) {
	set_class(w, 'merge', false)
	set_class(w, 'after', false)
}

fn on_drag_begin(w voidptr, _ voidptr, _ voidptr) {
	drag_started(get_id(w))
}

// While a tab is carried the column holds still, and with no pins the pins' place shows.
fn drag_started(id u64) {
	app.dragging = id
	if !cur().tabs.any(it.pinned) {
		reveal(app.pin_drop)
	}
}

fn on_drop(w voidptr, ctx voidptr, x int, y int, time u32, _ voidptr) int {
	mut kind := get_str(w, c'drop')
	if kind == 'row' {
		kind = row_drop(w, x, y)
	}
	app.drop = Drop{kind, num(C.g_object_get_data(w, c'at'))}
	C.gtk_drag_finish(ctx, 1, 0, time)
	return 1
}

// The carried widget may go only once GTK is done with it.
fn on_drag_end(w voidptr, _ voidptr, _ voidptr) {
	C.search_let_go(w)
	C.gtk_widget_hide(app.pin_drop)
	C.g_idle_add(on_drag_settled, unsafe { nil })
}

fn on_drag_settled(_ voidptr) int {
	drag_settled()
	return 0
}

fn drag_settled() {
	id := app.dragging
	d := app.drop
	app.dragging = 0
	app.drop = Drop{}
	if id != 0 && d.kind == 'merge' {
		merge_tabs(id, d.at)
		return
	}
	if id != 0 && d.kind != '' {
		mut s := cur()
		match d.kind {
			'row' { drop_on_row(mut s, id, d.at) }
			'after' { drop_after_row(mut s, id, d.at) }
			'head' { drop_on_heading(mut s, id, int(d.at)) }
			'pin' { drop_on_pin(mut s, id, d.at) }
			'pins' { drop_on_pin(mut s, id, 0) }
			else { drop_at_end(mut s, id) }
		}
		save_soon()
	}
	render()
}
