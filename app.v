// The window and the tabs: Search's Browser/Tab/Side, on GTK3.
module main

import json2
import math

const style_css = $embed_file('shared/style.css').to_string()
const light_css = $embed_file('shared/light.css').to_string()
const dark_css = $embed_file('shared/dark.css').to_string()

@[heap]
struct Tab {
mut:
	id         u64
	url        string
	title      string
	pinned     bool
	private    bool
	view       voidptr // its WebKitWebView, a ref of ours; nil until selected, and while asleep
	icon       voidptr // its GdkPixbuf, a ref of ours
	asked_icon bool
	used       u64
	group      int    // its Group's id, 0 for none
	original   string // the address before Translate Page, for Show Original
	read       f32    // how far down its page you are, nought to one
	loads           u32    // page loads finished (the self-test waits on it)
	loaded          string // the address its page was loaded from; `url` may be ahead, a page still on its way
	agent_owned     bool
	human_took_over bool
	typed           int  // how many frames of its page still hold something typed: not put to sleep under them
	died            bool // its page's process went (the system took it, or it crashed); it opens again when next shown
	deaths          u32  // times in a row that has happened, and when it last did
	fell            u64
}

struct ChatTurn {
	role     string // 'user' or 'assistant'
	content  string
	site     string
	is_error bool
}

fn (t &Tab) name() string {
	if page := own_page(t.url) {
		return tr(page.name)
	}
	if t.title != '' {
		return t.title
	}
	return if t.url != '' { bare(t.url) } else { tr('New tab') }
}

@[heap]
struct Space {
mut:
	name    string
	tabs    []&Tab
	active  u64
	groups  []Group
	splits  [][]u64 // tabs shown together, two to four of them; a tab is in one split at most
}

enum Mode {
	address
	tabs
}

struct Held {
	view voidptr
	url  string
}

// A sign-in the page sent, waiting for the page to move on.
struct Pending {
	tab  u64
	host string
	user string
	pass string
	at   string // the site as it is, http and port included
}

// Persistent non-intrusive pending password save/update indicator that survives navigation.
struct PendingSave {
	tab         u64
	host        string
	url         string
	user        string
	pass        string
	is_update   bool
	existing_id string
}

// Active in-memory virtual keyboard typing session (zeroed before clearing).
struct VirtualTypeSession {
mut:
	serial          u64
	tab             u64
	origin          string
	token           string
	ready           bool
	clear_clipboard bool
	chars           []rune
	index           int
}

@[heap]
struct App {
mut:
	window          voidptr
	css             voidptr
	frame           voidptr
	side            voidptr // an event box holding box.side, so it can be told the pointer left
	side_box        voidptr
	side_drag       voidptr
	side_band       voidptr
	side_lights     voidptr
	side_helm       voidptr
	side_toggle     voidptr
	side_expand     voidptr
	side_toggle_rtl bool
	newtab_words    voidptr
	newtab_line     voidptr
	foot            voidptr
	page_side       voidptr
	hall            voidptr // under the strip: the sheet, and over it the column when it hides
	sheet           voidptr // the page's card, or edge to edge its plain box
	stage           voidptr
	edge            voidptr // the 8 px strip that brings a hidden column back
	newtab          voidptr
	pin_drop        voidptr // "Drop here to pin", while a tab is carried and there are no pins
	pins            voidptr
	rows            voidptr
	pill            voidptr
	pill_label      voidptr
	space_label     voidptr
	strip           voidptr
	chips           voidptr
	stack           voidptr
	wall            voidptr
	wall_css        voidptr
	presses         voidptr
	field           voidptr
	entry           voidptr
	site            voidptr
	hits            voidptr
	panel           voidptr
	panel_list      voidptr
	find            voidptr
	find_entry      voidptr
	find_count      voidptr
	offer           voidptr
	offer_label     voidptr
	offer_yes       voidptr
	peek_card       voidptr
	peek_host       voidptr
	tiles           voidptr
	keyword_list    voidptr
	keyword_word    voidptr
	keyword_where   voidptr
	keyword_why     voidptr
	split_paned     voidptr
	quarters        []voidptr // the split's places: left, right, under the right one, under the left one
	float_win       voidptr
	context         voidptr
	private_context voidptr
	space_contexts  map[int]voidptr
	addrbar         voidptr
	addrbar_label   voidptr
	shield_filter   voidptr
	spaces          []&Space
	space           int
	next            u64
	closed          []SavedTab
	settings        Settings
	history         []Visit
	bookmarks       []Bookmark
	hidden          map[string][]Hidden
	downloads       []Download
	download_scans  map[string]string
	system_dark     bool
	full            bool // the window is in full screen
	saving          bool
	laid            bool
	hit_list        []Hit
	mode            Mode
	typed           string
	quiet           bool
	filter_settled  bool
	held            []Held
	reading         []u64
	dusk_paused     bool
	floating        u64
	panel_open      string
	site_host       string
	note_serial     uint
	offering        bool
	vault_pending   Pending
	vault_save      PendingSave
	vtype           VirtualTypeSession
	vtype_seq       u64
	pw_door         voidptr
	pw_gen_open     bool
	pw_gen_preview  string
	pw_gen_bits     int
	offer_do        fn () = unsafe { nil } // what the offer's button does
	passkey         &PasskeyAsk = unsafe { nil } // a page waiting for a passkey
	passkey_card    voidptr
	passkey_waits   map[string]&PasskeyAsk // by tab: a page's request that waits for a passkey picked under its field
	passkey_code    string // what only the top frame of `passkey_code_tab` was told
	passkey_code_tab u64
	passkey_code_url string
	jobs            []&Job // password-manager calls under way
	vault_items     map[string][]Item // what a password manager's app listed for each tab's site
	vault_by        string            // whose list is being answered: '' the manager in use, 'second' or 'own' (keeper_as)
	vault_used      []string          // the one in use, meanwhile: passwords, password_app
	vault_items_by  map[string]string // which of them vault_items came from
	vault_lent      map[string]string // a password filled in from one of the other two, by tab
	vault_last_user map[string]string // tab_id -> "host\tuser" used on step 1 for 2FA prioritization
	bw_factors      []int  // the two-factor ways the Bitwarden server takes, while it waits for a code
	bw_pass         string // the master password while it does, forgotten once signed in or refused
	bw_busy         bool
	sync_at         int // the sync place Settings shows, 0 the first
	sync_draft      ?SyncPlace
	sync_say        string
	sync_saving     bool
	sync_running    bool
	sync_last       u64
	sync_waits      int
	bring           ?Bring
	doorway         voidptr // the lamp's, on a blank tab
	stage_wide      int
	stage_high      int
	near            []Near // other browsers' bookmarks on this computer
	bw_say          string // how signing in or unlocking stands, said under its boxes
	clip_pass       string
	blur_region     []i64
	next_group      int
	dragging        u64 // the tab being carried, 0 when none
	drop            Drop
	editing         int // the group whose name is being typed
	addressing      u64 // the tab whose address is being edited in its own row
	draft           string
	naming          bool
	name_entry      voidptr
	peek            &Tab = unsafe { nil } // the peek's page, a tab held outside every row
	peek_from       u64
	wall_shown      string
	side_key        string
	tile_icons      map[string]voidptr
	tile_asked      []string
	tile_adding     bool
	tile_from       string
	tile_to         string
	exts            []&Ext
	ext_token       string
	ext_context     voidptr // extensions' own pages' WebKitWebContext
	ext_areas       map[string]&Area
	ext_ports       map[string]Port
	ext_natives     map[string]&Native // ports whose other end is a native messaging host
	ext_busy        []string // store ids being fetched
	ext_done        chan Fetched
	popup           &Popup = unsafe { nil }
	ext_bar         voidptr // pinned extensions' buttons beside the extensions door
	ai_door             voidptr // AI assistant sparkles door
	ai_dock             voidptr // persistent right-side docked AI chat pane
	ai_dock_open        bool
	ai_entry            voidptr
	ai_out              voidptr
	ai_chat             []ChatTurn
	ai_scope            string = 'tab'
	ai_busy             bool
	ai_site_lbl         voidptr
	ai_thread           voidptr
	ai_scroll           voidptr
	ai_send_btn         voidptr
	ai_clear_btn        voidptr
	js_seq              u64
	js_cbs              map[u64]fn (string)
	snap_seq            u64
	snap_cbs            map[u64]fn (string)
	mcp_running         bool
	mcp_port            int    // the address on this computer, once it is open
	mcp_key             string // what a program has to send with it
	mcp_session_client  string
	mcp_session_name    string
	mcp_session_summary string
	mcp_last_active     u64
	mcp_navigating      bool
	agent_bar           voidptr
	agent_bar_label     voidptr
	agent_bar_sub       voidptr
	ext_strip       voidptr // and across the top, before +
	set_page        voidptr // Settings' page, in the stack once it was first shown
	set_nav         voidptr
	set_body        voidptr
	set_find        voidptr
	asking      int // the file windows open now
	save_answer string // the self-test's answer to where a download goes: a path, or 'cancel'
	set_section     string
	core            CoreLib
	set_soon        bool
	pw              Passwords // the Passwords page (managers.v)
	dl              Downloads // and Downloads
	store_bar       voidptr // over an extension's store page, its Add to Jñānadvāra
	store_key       string  // what the store bar shows now
	test            &SelfTest = unsafe { nil } // SEARCH_TEST's script, while it runs
	read_fill       voidptr // the tab in front's fill, a style provider of its own
	reading_css     string
}

fn tab(id u64) ?&Tab {
	if app.peek != unsafe { nil } && app.peek.id == id {
		return app.peek
	}
	for s in app.spaces {
		for t in s.tabs {
			if t.id == id {
				return t
			}
		}
	}
	return none
}

fn cur() &Space {
	return app.spaces[app.space]
}

// Pins first, then the rest, as the column shows them.
fn order_of(s &Space) []u64 {
	mut ids := s.tabs.filter(it.pinned).map(it.id)
	ids << s.tabs.filter(!it.pinned).map(it.id)
	return ids
}

fn order() []u64 {
	return order_of(cur())
}

fn tmpl() string {
	return template(app.settings.engine, app.settings.custom_engine)
}

fn build() {
	// The window, with an empty title bar: the lights live in the column.
	window := C.gtk_window_new(C.GTK_WINDOW_TOPLEVEL)
	app.window = window
	C.gtk_window_set_title(window, c'Jñānadvāra')
	C.gtk_window_set_default_size(window, 1280, 820)
	// See-through where the CSS says so (Glass), which needs alpha before the window is realized.
	visual := C.gdk_screen_get_rgba_visual(C.gdk_screen_get_default())
	if visual != unsafe { nil } {
		C.gtk_widget_set_visual(window, visual)
	}
	C.gtk_widget_set_app_paintable(window, 1)
	C.gtk_window_set_titlebar(window, hbox(0))
	add_class(window, 'search')
	app.css = C.gtk_css_provider_new()
	C.gtk_style_context_add_provider_for_screen(C.gdk_screen_get_default(), app.css,
		C.GTK_STYLE_PROVIDER_PRIORITY_APPLICATION)

	// The column, in an event box: hidden by side_hides, it is told when the pointer leaves.
	side := vbox(0)
	app.side_box = side
	add_class(side, 'side')
	C.gtk_widget_set_size_request(side, 176, -1)
	app.side = C.gtk_event_box_new()
	add_class(app.side, 'hold')
	C.gtk_container_add(app.side, side)
	C.gtk_widget_add_events(app.side, C.GDK_LEAVE_NOTIFY_MASK)
	drag := C.gtk_event_box_new()
	app.side_drag = drag
	add_class(drag, 'drag')
	band := hbox(0)
	app.side_band = band
	app.side_lights = lights()
	pack(band, app.side_lights, false, 0)
	app.side_helm = helm()
	pack(band, app.side_helm, false, 0)
	side_toggle := icon_button('sidebar', 15, 'door')
	app.side_toggle = side_toggle
	add_class(side_toggle, 'helm')
	says(side_toggle, 'tooltip-text', 'Collapse sidebar')
	part_name(side_toggle, 'side-toggle')
	C.gtk_widget_set_valign(side_toggle, C.GTK_ALIGN_CENTER)
	connect(side_toggle, 'clicked', on_side_toggle, unsafe { nil })
	pack(band, side_toggle, false, 0)
	C.gtk_container_add(drag, band)
	C.gtk_widget_set_size_request(drag, -1, 52)
	pack(side, drag, false, 0)
	side_expand := icon_button('sidebar', 15, 'door')
	app.side_expand = side_expand
	add_class(side_expand, 'expand')
	says(side_expand, 'tooltip-text', 'Expand sidebar')
	C.gtk_widget_set_halign(side_expand, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_no_show_all(side_expand, 1)
	connect(side_expand, 'clicked', on_side_toggle, unsafe { nil })
	pack(side, side_expand, false, 0)
	addrbar := C.gtk_button_new()
	app.addrbar = addrbar
	add_class(addrbar, 'addrbar')
	C.gtk_widget_set_can_focus(addrbar, 0)
	addrbar_line := hbox(6)
	pack(addrbar_line, drawn('lock', 12), false, 0)
	addrbar_label := title_label('Search or enter address')
	app.addrbar_label = addrbar_label
	pack(addrbar_line, addrbar_label, true, 0)
	C.gtk_container_add(addrbar, addrbar_line)
	C.gtk_widget_set_no_show_all(addrbar, 1)
	connect(addrbar, 'clicked', on_addrbar, unsafe { nil })
	pack(side, addrbar, false, 0)
	app.pins = C.gtk_flow_box_new()
	add_class(app.pins, 'pins')
	C.gtk_flow_box_set_selection_mode(app.pins, C.GTK_SELECTION_NONE)
	C.gtk_flow_box_set_max_children_per_line(app.pins, 8)
	C.gtk_flow_box_set_homogeneous(app.pins, 0)
	C.gtk_widget_set_valign(app.pins, C.GTK_ALIGN_START)
	pack(side, app.pins, false, 0)
	app.pin_drop = C.gtk_label_new(c'')
	says(app.pin_drop, 'label', 'Drop here to pin')
	add_class(app.pin_drop, 'pindrop')
	C.gtk_widget_set_no_show_all(app.pin_drop, 1)
	pack(side, app.pin_drop, false, 0)
	app.rows = C.gtk_list_box_new()
	add_class(app.rows, 'rows')
	C.gtk_list_box_set_selection_mode(app.rows, C.GTK_SELECTION_NONE)
	column := vbox(0)
	pack(column, app.rows, false, 0)
	newtab := C.gtk_button_new()
	app.newtab = newtab
	add_class(newtab, 'newtab')
	part_name(newtab, 'newtab')
	C.gtk_widget_set_can_focus(newtab, 0)
	newtab_line := hbox(10)
	app.newtab_line = newtab_line
	pack(newtab_line, drawn('plus', 12), false, 0)
	newtab_words := label('')
	app.newtab_words = newtab_words
	says(newtab_words, 'label', 'New tab')
	pack(newtab_line, newtab_words, false, 0)
	C.gtk_widget_set_halign(newtab_line, C.GTK_ALIGN_START)
	C.gtk_container_add(newtab, newtab_line)
	pack(column, newtab, false, 0)
	pack(side, scrolled(column), true, 0)
	app.pill = hbox(6)
	add_class(app.pill, 'pill')
	pack(app.pill, drawn('download', 12), false, 0)
	app.pill_label = title_label('')
	pack(app.pill, app.pill_label, true, 0)
	C.gtk_widget_set_no_show_all(app.pill, 1)
	pack(side, app.pill, false, 0)
	foot := hbox(0)
	app.foot = foot
	add_class(foot, 'foot')
	door := icon_button('settings', 15, 'door')
	says(door, 'tooltip-text', 'Settings')
	part_name(door, 'door')
	pack(foot, door, false, 0)
	app.space_label = C.gtk_label_new(c'')
	add_class(app.space_label, 'space')
	pack(foot, app.space_label, false, 0)
	ext_door := icon_button('puzzle', 15, 'door')
	says(ext_door, 'tooltip-text', 'Extensions')
	part_name(ext_door, 'ext-door')
	C.gtk_box_pack_end(foot, ext_door, 0, 0, 0)
	ai_door := icon_button('sparkles', 15, 'door')
	app.ai_door = ai_door
	says(ai_door, 'tooltip-text', 'AI Assistant')
	part_name(ai_door, 'ai-door')
	C.gtk_widget_set_no_show_all(ai_door, 1)
	C.gtk_box_pack_end(foot, ai_door, 0, 0, 0)
	pw_door := icon_button('key', 15, 'door')
	app.pw_door = pw_door
	says(pw_door, 'tooltip-text', 'Passwords')
	part_name(pw_door, 'pw-door')
	C.gtk_box_pack_end(foot, pw_door, 0, 0, 0)
	dl_door := icon_button('download', 15, 'door')
	says(dl_door, 'tooltip-text', 'Downloads')
	part_name(dl_door, 'dl-door')
	C.gtk_box_pack_end(foot, dl_door, 0, 0, 0)
	bm_door := icon_button('bookmark', 15, 'door')
	says(bm_door, 'tooltip-text', 'Bookmarks')
	part_name(bm_door, 'bm-door')
	C.gtk_box_pack_end(foot, bm_door, 0, 0, 0)
	connect(bm_door, 'clicked', on_bm_door, unsafe { nil })
	app.ext_bar = hbox(2)
	C.gtk_box_pack_end(foot, app.ext_bar, 0, 0, 0)
	C.gtk_box_pack_end(side, foot, 0, 0, 0)

	// The page side: the strip (tabs across the top), then the stage.
	page_side := vbox(0)
	add_class(page_side, 'main')
	app.strip = hbox(0)
	add_class(app.strip, 'strip')
	strip_drag := C.gtk_event_box_new()
	C.gtk_container_add(strip_drag, lights())
	pack(app.strip, strip_drag, false, 0)
	app.chips = hbox(0)
	pack(app.strip, app.chips, false, 0)
	app.ext_strip = hbox(2)
	pack(app.strip, app.ext_strip, false, 0)
	plus := icon_button('plus', 13, 'plus')
	pack(app.strip, plus, false, 0)
	strip_rest := C.gtk_event_box_new()
	pack(app.strip, strip_rest, true, 0)
	pack(app.strip, helm(), false, 0)
	// With the tabs across the top there is no column, and these are in its foot.
	for d in [['bookmark', 'Bookmarks'], ['download', 'Downloads'], ['key', 'Passwords'], ['puzzle', 'Extensions'], ['settings', 'Settings']] {
		b := icon_button(d[0], 16, 'door')
		add_class(b, 'helm')
		says(b, 'tooltip-text', d[1])
		part_name(b, 'top-' + d[1].to_lower())
		C.gtk_widget_set_valign(b, C.GTK_ALIGN_CENTER)
		connect(b, 'clicked', match d[0] {
			'bookmark' { on_bm_door }
			'download' { on_dl_door }
			'key' { on_pw_door }
			'puzzle' { on_ext_door }
			else { on_door }
		}, unsafe { nil })
		pack(app.strip, b, false, 2)
	}
	C.gtk_widget_set_no_show_all(app.strip, 1)
	pack(page_side, app.strip, false, 0)
	// Over an extension's store page: in the layout above the page, never over it.
	app.store_bar = hbox(12)
	add_class(app.store_bar, 'storebar')
	C.gtk_widget_set_no_show_all(app.store_bar, 1)
	pack(page_side, app.store_bar, false, 0)

	// Active MCP agent banner: visible only while an agent session or background tabs exist.
	app.agent_bar = hbox(10)
	add_class(app.agent_bar, 'agentbar')
	part_name(app.agent_bar, 'agent-bar')
	agent_icon := drawn('bot', 15)
	add_class(agent_icon, 'glyph')
	pack(app.agent_bar, agent_icon, false, 0)
	agent_words := vbox(1)
	app.agent_bar_label = label('')
	add_class(app.agent_bar_label, 'head')
	app.agent_bar_sub = label('')
	add_class(app.agent_bar_sub, 'sub')
	pack(agent_words, app.agent_bar_label, false, 0)
	pack(agent_words, app.agent_bar_sub, false, 0)
	pack(app.agent_bar, agent_words, true, 0)
	agent_stop := icon_flat_button('Stop', 'stop')
	add_class(agent_stop, 'act')
	pointer(agent_stop)
	C.gtk_widget_set_valign(agent_stop, C.GTK_ALIGN_CENTER)
	connect(agent_stop, 'clicked', on_agent_stop, unsafe { nil })
	pack(app.agent_bar, agent_stop, false, 0)
	C.gtk_widget_set_no_show_all(app.agent_bar, 1)
	pack(page_side, app.agent_bar, false, 0)

	overlay := C.gtk_overlay_new()
	app.stage = overlay
	add_class(overlay, 'stage')
	app.stack = C.gtk_stack_new()
	add_class(app.stack, 'pages')
	part_name(app.stack, 'page')
	C.gtk_stack_set_transition_type(app.stack, C.GTK_STACK_TRANSITION_TYPE_NONE)
	app.wall = vbox(0)
	add_class(app.wall, 'wall')
	C.gtk_stack_add_named(app.stack, app.wall, c'blank')
	C.gtk_container_add(overlay, app.stack)
	// The stage in its sheet (the page's card), and the hall around it, which reaches the
	// window's edges: that is where a hidden column comes back.
	app.sheet = vbox(0)
	add_class(app.sheet, 'sheet')
	pack(app.sheet, overlay, true, 0)
	app.hall = C.gtk_overlay_new()
	C.gtk_container_add(app.hall, app.sheet)
	pack(page_side, app.hall, true, 0)

	app.doorway = C.gtk_drawing_area_new()
	C.gtk_widget_set_has_window(app.doorway, 0)
	// It is drawn in the middle of what width there is, so it never holds the window wide.
	C.gtk_widget_set_size_request(app.doorway, -1, door_high)
	C.gtk_widget_set_margin_top(app.doorway, door_top)
	C.gtk_widget_set_no_show_all(app.doorway, 1)
	part_name(app.doorway, 'doorway')
	connect(app.doorway, 'draw', on_doorway_draw, unsafe { nil })
	pack(app.wall, app.doorway, false, 0)
	connect(app.stack, 'size-allocate', on_stage_size, unsafe { nil })

	// The Home tiles, on a blank tab under where the field sits.
	app.tiles = C.gtk_flow_box_new()
	add_class(app.tiles, 'tiles')
	C.gtk_flow_box_set_selection_mode(app.tiles, C.GTK_SELECTION_NONE)
	// Six to a line at the least too: one to a line would make the window that much taller.
	C.gtk_flow_box_set_min_children_per_line(app.tiles, 1)
	C.gtk_flow_box_set_max_children_per_line(app.tiles, 6)
	C.gtk_flow_box_set_homogeneous(app.tiles, 1)
	C.gtk_flow_box_set_column_spacing(app.tiles, 10)
	C.gtk_flow_box_set_row_spacing(app.tiles, 10)
	C.gtk_widget_set_halign(app.tiles, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_margin_top(app.tiles, 184)
	C.gtk_widget_set_margin_bottom(app.tiles, 16)
	C.gtk_widget_set_valign(app.tiles, C.GTK_ALIGN_START)
	C.gtk_widget_set_no_show_all(app.tiles, 1)
	// In a small window they wrap, and scroll when there is more than the page holds.
	tiles := C.gtk_scrolled_window_new(unsafe { nil }, unsafe { nil })
	C.gtk_scrolled_window_set_policy(tiles, C.GTK_POLICY_EXTERNAL, C.GTK_POLICY_AUTOMATIC)
	C.gtk_container_add(tiles, app.tiles)
	pack(app.wall, tiles, true, 0)

	// The peek: a page over the page (Peek.swift). Under the field and the cards.
	app.peek_card = vbox(0)
	add_class(app.peek_card, 'peek')
	C.gtk_widget_set_margin_top(app.peek_card, 12)
	C.gtk_widget_set_margin_start(app.peek_card, 28)
	C.gtk_widget_set_margin_end(app.peek_card, 28)
	C.gtk_widget_set_margin_bottom(app.peek_card, 28)
	peek_bar := hbox(6)
	add_class(peek_bar, 'peekbar')
	C.gtk_widget_set_size_request(peek_bar, -1, 40)
	app.peek_host = label('')
	pack(peek_bar, app.peek_host, true, 0)
	peek_keep := flat_button('')
	says(peek_keep, 'label', 'Open as Tab')
	C.gtk_widget_set_valign(peek_keep, C.GTK_ALIGN_CENTER)
	pack(peek_bar, peek_keep, false, 0)
	peek_shut := icon_button('close', 14, 'peekx')
	C.gtk_widget_set_valign(peek_shut, C.GTK_ALIGN_CENTER)
	says(peek_shut, 'tooltip-text', 'Close (Esc)')
	pack(peek_bar, peek_shut, false, 0)
	pack(app.peek_card, peek_bar, false, 0)
	C.gtk_widget_set_no_show_all(app.peek_card, 1)
	C.gtk_overlay_add_overlay(overlay, app.peek_card)

	// With side_hides or folded, the strip at the window's edge that brings the column back.
	app.edge = C.gtk_event_box_new()
	C.gtk_event_box_set_visible_window(app.edge, 0)
	add_class(app.edge, 'edge')
	C.gtk_widget_set_size_request(app.edge, 8, -1)
	C.gtk_widget_set_halign(app.edge, C.GTK_ALIGN_START)
	edge_pill := C.gtk_label_new(c'')
	add_class(edge_pill, 'edge-pill')
	C.gtk_widget_set_halign(edge_pill, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(edge_pill, C.GTK_ALIGN_CENTER)
	C.gtk_container_add(app.edge, edge_pill)
	C.gtk_widget_add_events(app.edge, C.GDK_ENTER_NOTIFY_MASK | C.GDK_BUTTON_PRESS_MASK)
	C.gtk_widget_set_no_show_all(app.edge, 1)
	C.gtk_overlay_add_overlay(app.hall, app.edge)

	// The one field, over the page.
	app.field = vbox(2)
	add_class(app.field, 'card', 'field')
	part_name(app.field, 'field')
	C.gtk_widget_set_size_request(app.field, 560, -1)
	C.gtk_widget_set_halign(app.field, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(app.field, C.GTK_ALIGN_START)
	C.gtk_widget_set_margin_top(app.field, 96)
	app.entry = C.gtk_entry_new()
	says(app.entry, 'placeholder-text', 'Search or enter address')
	pack(app.field, app.entry, false, 0)
	app.site = vbox(2)
	add_class(app.site, 'site')
	C.gtk_widget_set_no_show_all(app.site, 1)
	pack(app.field, app.site, false, 0)
	app.hits = C.gtk_list_box_new()
	add_class(app.hits, 'hits')
	C.gtk_list_box_set_selection_mode(app.hits, C.GTK_SELECTION_SINGLE)
	pack(app.field, app.hits, false, 0)
	C.gtk_widget_set_no_show_all(app.field, 1)
	C.gtk_overlay_add_overlay(overlay, app.field)

	// A card for the panels (history, bookmarks, downloads, passwords, settings).
	app.panel = vbox(4)
	add_class(app.panel, 'card', 'panel')
	C.gtk_widget_set_size_request(app.panel, 620, 520)
	C.gtk_widget_set_halign(app.panel, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(app.panel, C.GTK_ALIGN_START)
	C.gtk_widget_set_margin_top(app.panel, 64)
	C.gtk_widget_set_no_show_all(app.panel, 1)
	C.gtk_overlay_add_overlay(overlay, app.panel)

	// Find on page, top right.
	app.find = hbox(2)
	add_class(app.find, 'find')
	C.gtk_widget_set_halign(app.find, C.GTK_ALIGN_END)
	C.gtk_widget_set_valign(app.find, C.GTK_ALIGN_START)
	app.find_entry = C.gtk_entry_new()
	says(app.find_entry, 'placeholder-text', 'Find on page')
	pack(app.find, app.find_entry, false, 0)
	app.find_count = C.gtk_label_new(c'')
	pack(app.find, app.find_count, false, 0)
	find_prev := icon_button('up', 14, 'findprev')
	find_next := icon_button('down', 14, 'findnext')
	find_done := icon_button('close', 14, 'finddone')
	part_name(app.find, 'find-bar')
	pack(app.find, find_prev, false, 0)
	pack(app.find, find_next, false, 0)
	pack(app.find, find_done, false, 0)
	C.gtk_widget_set_no_show_all(app.find, 1)
	C.gtk_overlay_add_overlay(overlay, app.find)

	// One-line offers, bottom centre ("Save password?", "Hidden: …").
	app.offer = hbox(6)
	add_class(app.offer, 'offer')
	C.gtk_widget_set_halign(app.offer, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(app.offer, C.GTK_ALIGN_END)
	app.offer_label = C.gtk_label_new(c'')
	pack(app.offer, app.offer_label, false, 0)
	app.offer_yes = C.gtk_button_new_with_label(c'Save')
	pack(app.offer, app.offer_yes, false, 0)
	offer_no := C.gtk_button_new_with_label(c'')
	says(offer_no, 'label', 'Not now')
	part_name(offer_no, 'button not now')
	pack(app.offer, offer_no, false, 0)
	C.gtk_widget_set_no_show_all(app.offer, 1)
	C.gtk_overlay_add_overlay(overlay, app.offer)

	// A page asks for a passkey (passkeys.v): over the offers, and out of the page's reach.
	app.passkey_card = vbox(10)
	add_class(app.passkey_card, 'offer')
	part_name(app.passkey_card, 'passkey')
	C.gtk_widget_set_halign(app.passkey_card, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(app.passkey_card, C.GTK_ALIGN_END)
	C.gtk_widget_set_no_show_all(app.passkey_card, 1)
	C.gtk_overlay_add_overlay(overlay, app.passkey_card)

	app.ai_dock = vbox(10)
	add_class(app.ai_dock, 'ai-dock')
	C.gtk_widget_set_size_request(app.ai_dock, 340, -1)
	C.gtk_widget_set_no_show_all(app.ai_dock, 1)
	root_box := hbox(0)
	app.page_side = root_box
	pack(root_box, page_side, true, 0)
	pack(root_box, app.ai_dock, false, 0)
	app.frame = C.gtk_paned_new(C.GTK_ORIENTATION_HORIZONTAL)
	add_class(app.frame, 'frame')
	C.gtk_paned_pack1(app.frame, app.side, 0, 0)
	C.gtk_paned_pack2(app.frame, root_box, 1, 0)
	C.gtk_container_add(window, app.frame)

	// Favicons are kept by WebKit; it has to be told where before any page exists.
	app.context = C.webkit_web_context_get_default()
	icons := home() + '/icons'
	C.webkit_web_context_set_favicon_database_directory(app.context, cs(icons))
	ext_init()

	app.system_dark = C.search_prefers_dark() != 0
	restore()
	// The background goes on the whole screen's styles: behind the sidebar it paints the frame.
	app.wall_css = C.gtk_css_provider_new()
	C.gtk_style_context_add_provider_for_screen(C.gdk_screen_get_default(), app.wall_css,
		C.GTK_STYLE_PROVIDER_PRIORITY_USER)

	connect(drag, 'button-press-event', on_drag, unsafe { nil })
	connect(strip_rest, 'button-press-event', on_drag, unsafe { nil })
	connect(newtab, 'clicked', on_new_tab, unsafe { nil })
	connect(plus, 'clicked', on_new_tab, unsafe { nil })
	drop_site(newtab, 'end', 0)
	drop_site(plus, 'end', 0)
	drop_site(app.pins, 'pins', 0)
	drop_site(app.pin_drop, 'pins', 0)
	connect(peek_keep, 'clicked', on_peek_keep, unsafe { nil })
	connect(peek_shut, 'clicked', on_peek_shut, unsafe { nil })
	connect(app.edge, 'enter-notify-event', on_edge, unsafe { nil })
	connect(app.edge, 'button-press-event', on_edge, unsafe { nil })
	connect(app.side, 'leave-notify-event', on_side_leave, unsafe { nil })
	connect(app.rows, 'row-activated', on_row_activated, unsafe { nil })
	connect(app.rows, 'button-press-event', on_rows_press, unsafe { nil })
	connect(door, 'clicked', on_door, unsafe { nil })
	connect(ext_door, 'clicked', on_ext_door, unsafe { nil })
	connect(ai_door, 'clicked', on_ai_door, unsafe { nil })
	connect(pw_door, 'clicked', on_pw_door, unsafe { nil })
	connect(dl_door, 'clicked', on_dl_door, unsafe { nil })
	connect(app.frame, 'notify::position', on_frame_moved, unsafe { nil })
	connect(offer_no, 'clicked', on_offer_no, unsafe { nil })
	connect(C.gtk_settings_get_default(), 'notify::gtk-theme-name', on_desktop_theme, unsafe { nil })
	connect(app.offer_yes, 'clicked', on_offer_yes, unsafe { nil })
	field_wire()
	wire_find(find_prev, find_next, find_done)
	page_prepare()

	connect(window, 'key-press-event', on_key, unsafe { nil })
	// The focus ring is for the keyboard: a press of the mouse puts it away, Tab brings it back.
	// Heard before the buttons hear it; the window keeps the gesture as long as it lives.
	app.presses = C.gtk_gesture_multi_press_new(window)
	C.gtk_gesture_single_set_button(app.presses, 0)
	C.gtk_event_controller_set_propagation_phase(app.presses, C.GTK_PHASE_CAPTURE)
	connect(app.presses, 'pressed', on_any_press, unsafe { nil })
	connect(window, 'delete-event', on_delete, unsafe { nil })
	connect(window, 'destroy', on_destroy, unsafe { nil })
	connect(window, 'window-state-event', on_window_state, unsafe { nil })
	connect(app.stack, 'notify::visible-child', on_page_shown, unsafe { nil })

	apply_theme()
	C.gtk_widget_show_all(window)
	apply_blur()
	apply_layout()
	// The divider goes where it was once the window has its size.
	connect(window, 'size-allocate', on_size_allocate, unsafe { nil })
	active := cur().active
	show_tab(active)
	if t := tab(active) {
		if t.url == '' {
			field_open(.address)
		}
	}
	C.g_timeout_add_seconds(60, on_sleep_tick, unsafe { nil })
	C.g_timeout_add_seconds(5, on_memory_tick, unsafe { nil })
	C.g_idle_add(on_ext_start, unsafe { nil })
}

// The three lights, as the Mac draws them, at the column's top.
fn lights() voidptr {
	b := hbox(0)
	add_class(b, 'lights')
	for i, name in ['close', 'min', 'max'] {
		l := C.gtk_button_new()
		add_class(l, 'light', name)
		says(l, 'tooltip-text', ['Close', 'Minimize', 'Zoom'][i])
		C.gtk_widget_set_can_focus(l, 0)
		C.gtk_widget_set_valign(l, C.GTK_ALIGN_CENTER)
		connect(l, 'clicked', on_light, ptr(u64(i)))
		pack(b, l, false, 0)
	}
	return b
}

// Back, forward and reload (Search's helm): three doors after the lights, and at the
// strip's far end. They do what the keys do.
fn helm() voidptr {
	b := hbox(4)
	add_class(b, 'helm')
	for i, name in ['back', 'forward', 'reload'] {
		d := icon_button(name, 16, 'door')
		add_class(d, 'helm')
		says(d, 'tooltip-text', ['Back', 'Forward', 'Reload'][i])
		C.gtk_widget_set_valign(d, C.GTK_ALIGN_CENTER)
		connect(d, 'clicked', on_helm, ptr(u64(i)))
		pack(b, d, false, 0)
	}
	return b
}

fn on_helm(_ voidptr, which voidptr) {
	match num(which) {
		0 { go_back() }
		1 { go_forward() }
		else { reload_active() }
	}
}

fn go_back() {
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.webkit_web_view_go_back(v)
	}
}

fn go_forward() {
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.webkit_web_view_go_forward(v)
	}
}

fn on_light(_ voidptr, which voidptr) {
	match num(which) {
		0 { C.gtk_window_close(app.window) }
		1 { C.gtk_window_iconify(app.window) }
		else { toggle_maximized() }
	}
}

fn toggle_maximized() {
	if C.gtk_window_is_maximized(app.window) != 0 {
		C.gtk_window_unmaximize(app.window)
	} else {
		C.gtk_window_maximize(app.window)
	}
}

fn on_drag(_ voidptr, ev voidptr, _ voidptr) int {
	mut button := u32(0)
	C.gdk_event_get_button(ev, &button)
	if button != 1 {
		return 0
	}
	if C.gdk_event_get_event_type(ev) == C.GDK_2BUTTON_PRESS {
		toggle_maximized()
	} else {
		mut x, mut y := 0.0, 0.0
		C.gdk_event_get_root_coords(ev, &x, &y)
		C.gtk_window_begin_move_drag(app.window, 1, int(x), int(y), C.gdk_event_get_time(ev))
	}
	return 1
}

fn on_new_tab(_ voidptr, _ voidptr) {
	new_tab_and_field(false)
}

fn on_door(_ voidptr, _ voidptr) {
	open_settings()
}

fn on_row_activated(_ voidptr, row voidptr, _ voidptr) {
	g := get_group(row)
	if g != 0 {
		toggle_group(g)
	} else {
		tab_clicked(get_id(row))
	}
}

fn on_rows_press(lb voidptr, ev voidptr, _ voidptr) int {
	mut button := u32(0)
	C.gdk_event_get_button(ev, &button)
	if button == 3 {
		mut x, mut y := 0.0, 0.0
		C.gdk_event_get_coords(ev, &x, &y)
		row := C.gtk_list_box_get_row_at_y(lb, int(y))
		if row != unsafe { nil } && get_group(row) != 0 {
			group_menu(get_group(row), ev)
			return 1
		}
		if row != unsafe { nil } {
			tab_menu(get_id(row), ev)
			return 1
		}
	}
	return 0
}

// The divider is the column's width on the left; on the right, the page's.
fn on_frame_moved(p voidptr, _ voidptr, _ voidptr) {
	if C.gtk_widget_get_parent(app.side) != p || app.settings.side_compact {
		return
	}
	right := side_at_end()
	total := C.gtk_widget_get_allocated_width(p)
	if right && total <= 440 {
		return
	}
	pos := C.gtk_paned_get_position(p)
	width := if right { total - pos - 1 } else { pos }
	w := if width < 176 {
		176
	} else if width > 440 {
		440
	} else {
		width
	}
	if width != w {
		C.gtk_paned_set_position(p, if right { total - w - 1 } else { w })
	}
	// Only a drag is remembered; the first layout's position isn't the person's.
	if app.laid && visible(app.side) {
		app.settings.side_width = w
	}
}

fn on_size_allocate(_ voidptr, _ voidptr, _ voidptr) {
	apply_blur()
	if !app.laid {
		place_divider()
		C.g_idle_add(on_laid, unsafe { nil })
	}
}

fn on_laid(_ voidptr) int {
	app.laid = true
	return 0
}

fn on_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	return gb(press(ev))
}

fn on_delete(_ voidptr, _ voidptr, _ voidptr) int {
	save_now()
	return 0
}

fn on_destroy(_ voidptr, _ voidptr) {
	// A file window still open waits in a loop of its own, and the process with it.
	// All is saved by now (on_delete), and GTK aborts when a portal's window is closed from here.
	if app.asking > 0 {
		exit(0)
	}
	C.gtk_main_quit()
}

// While memory runs low, one tab at a time gives its page back.
fn on_memory_tick(_ voidptr) int {
	if low_memory() {
		sleep_oldest(0)
	}
	return 1
}

fn on_sleep_tick(_ voidptr) int {
	sleep_idle()
	mcp_cleanup_idle_tabs()
	passwords_watch()
	maybe_auto_sync()
	return 1
}

// What came back from last time; no view is made until a tab is selected.
fn restore() {
	session := load_session()
	mut next := u64(1)
	app.next_group = 1
	for s in session.spaces {
		mut sp := &Space{
			name:   s.name
			groups: s.groups.filter(it.id > 0)
		}
		for g in sp.groups {
			if g.id >= app.next_group {
				app.next_group = g.id + 1
			}
		}
		for t in s.tabs {
			mut nt := blank_tab(next, t.url, t.title, t.pinned, false)
			nt.group = t.group
			sp.tabs << nt
			next++
		}
		first := next - u64(s.tabs.len)
		sp.splits = s.splits.map(it.filter(it >= 0 && it < s.tabs.len).map(first + u64(it)))
		normalize(mut sp)
		if sp.tabs.len > 0 {
			i := if s.active < 0 || s.active >= sp.tabs.len { sp.tabs.len - 1 } else { s.active }
			sp.active = sp.tabs[i].id
		}
		app.spaces << sp
	}
	if app.spaces.len == 0 {
		app.spaces << &Space{
			name: 'Home'
		}
	}
	for mut s in app.spaces {
		if s.tabs.len == 0 {
			s.tabs << blank_tab(next, '', '', false, false)
			s.active = next
			next++
		}
	}
	app.space = if session.space < 0 || session.space >= app.spaces.len {
		app.spaces.len - 1
	} else {
		session.space
	}
	app.next = next
	app.settings = load_settings()
	speak(app.settings.language)
	app.history = load_history()
	app.closed = load_closed_tabs()
	app.bookmarks = load_bookmarks()
	app.hidden = load_hidden()
	app.downloads = load_downloads()
}

fn blank_tab(id u64, url string, title string, pinned bool, private bool) &Tab {
	return &Tab{
		id:      id
		url:     url
		title:   title
		pinned:  pinned
		private: private
		used:    now()
	}
}

fn session_now() Session {
	mut spaces := []SavedSpace{}
	for s in app.spaces {
		kept := s.tabs.filter(!it.private)
		mut active := 0
		for i, t in kept {
			if t.id == s.active {
				active = i
			}
		}
		spaces << SavedSpace{
			name:   s.name
			active: active
			groups: s.groups
			splits: s.splits.map(it.map(kept.map(it.id).index(it)).filter(it >= 0)).filter(it.len > 1)
			tabs:   kept.map(SavedTab{it.url, it.title, it.pinned, it.group})
		}
	}
	return Session{
		space:  app.space
		spaces: spaces
	}
}

fn save_soon() {
	if app.saving {
		return
	}
	app.saving = true
	C.g_timeout_add(500, on_save, unsafe { nil })
}

fn on_save(_ voidptr) int {
	if app.sync_saving {
		return 1
	}
	save_now()
	return 0
}

fn save_now() {
	app.saving = false
	save('session.json', session_now())
	save('settings.json', app.settings)
	save('history.json', app.history)
	save('closed-tabs.json', closed_for_disk(app.closed))
	save('bookmarks.json', app.bookmarks)
	save('hidden.json', app.hidden)
	save('downloads.json', downloads_for_disk(app.downloads, app.settings.download_forget))
}

fn on_any_press(_ voidptr, _ int, _ f64, _ f64, _ voidptr) {
	C.gtk_window_set_focus_visible(app.window, 0)
}

fn is_dark() bool {
	return match app.settings.theme {
		'dark' { true }
		'light' { false }
		else { app.system_dark }
	}
}

fn apply_theme() {
	dark := is_dark()
	C.search_set_prefers_dark(gb(dark))
	// Settings' quiet text: light.css's @muted is 3.3:1 on white, Settings wants 4.5:1.
	css := (if dark { dark_css } else { light_css }) + '\n@define-color accent #16697A;\n@define-color setmuted ' +
		(if dark { '@muted' } else { '#6e6e6e' }) + ';\n' + skin_css(dark) + '@define-color danger ' +
		(if dark { '#f28b82' } else { '#c5221f' }) + ';\n@define-color warn ' + (if dark { '#e8b36a' } else { '#8a5000' }) + ';\n' + style_css.replace('Cantarell,', script_fonts()) + more_css() + ext_css +
		glass_css(dark) + card_css(dark)
	C.gtk_css_provider_load_from_data(app.css, cs(css), css.len, unsafe { nil })
	apply_blur()
	ctx := C.gtk_widget_get_style_context(app.window)
	if dark {
		C.gtk_style_context_add_class(ctx, c'dark')
	} else {
		C.gtk_style_context_remove_class(ctx, c'dark')
	}
	// Flush cached dark/light widget colors immediately (prevents white-on-white labels after dark->light).
	C.gtk_style_context_reset_widgets(C.gdk_screen_get_default())
	dusk_all()
}

// The colours over the shared ones: the lamp's, as the phones have them (Look.kt), or the desktop theme's own.
fn skin_css(dark bool) string {
	skin := app.settings.skin
	if skin == 'lamp' {
		c := if dark {
			['#122a2e', '#e8efed', '#a3b8b5', '#35585d', '#35585d', '#254a50', '#173438', '#0e1f22', '#82c0cc']
		} else {
			['#fbf8f1', '#10312a', '#4c5f58', '#d6c8a8', '#ded2b8', '#e9dfca', '#f6f0e3', '#f3ebd9', '#0f3d33']
		}
		mut css := ''
		for i, name in ['ground', 'ink', 'muted', 'faint', 'hairline', 'wash', 'hover', 'frame', 'accent'] {
			css += '@define-color ${name} ${c[i]};\n'
		}
		return css + '@define-color setmuted @muted;\n'
	}
	if skin != 'desktop' {
		return ''
	}
	ctx := C.gtk_widget_get_style_context(app.window)
	base, ink, frame, accent := C.GdkRGBA{}, C.GdkRGBA{}, C.GdkRGBA{}, C.GdkRGBA{}
	if C.gtk_style_context_lookup_color(ctx, c'theme_base_color', &base) == 0
		|| C.gtk_style_context_lookup_color(ctx, c'theme_text_color', &ink) == 0
		|| C.gtk_style_context_lookup_color(ctx, c'theme_bg_color', &frame) == 0
		|| C.gtk_style_context_lookup_color(ctx, c'theme_selected_bg_color', &accent) == 0 {
		return ''
	}
	// A theme with no dark (or light) side of its own, or words too faint to read: the greys.
	if (light_of(base) < 0.4) != dark || contrast(base, ink) < 7 {
		return ''
	}
	return '@define-color ground ${hex(base)};
@define-color ink ${hex(ink)};
@define-color frame ${hex(frame)};
@define-color accent ${hex(accent)};
@define-color muted mix(${hex(ink)}, ${hex(base)}, 0.28);
@define-color setmuted @muted;
@define-color faint mix(${hex(base)}, ${hex(ink)}, 0.26);
@define-color hairline mix(${hex(base)}, ${hex(ink)}, 0.14);
@define-color wash mix(${hex(base)}, ${hex(ink)}, 0.10);
@define-color hover mix(${hex(base)}, ${hex(ink)}, 0.05);
'
}

fn on_desktop_theme(_ voidptr, _ voidptr, _ voidptr) {
	if app.settings.skin == 'desktop' {
		apply_theme()
	}
}

fn hex(c C.GdkRGBA) string {
	return '#${int(c.red * 255 + 0.5):02x}${int(c.green * 255 + 0.5):02x}${int(c.blue * 255 + 0.5):02x}'
}

// How light a colour is to the eye, and how far two are apart (WCAG).
fn light_of(c C.GdkRGBA) f64 {
	part := fn (v f64) f64 {
		return if v <= 0.03928 { v / 12.92 } else { math.pow((v + 0.055) / 1.055, 2.4) }
	}
	return 0.2126 * part(c.red) + 0.7152 * part(c.green) + 0.0722 * part(c.blue)
}

fn contrast(a C.GdkRGBA, b C.GdkRGBA) f64 {
	x, y := light_of(a), light_of(b)
	return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
}

// What shared/style.css has no rules for yet: the 52 px band and its doors, group headings
// and colours, the places a carried tab can be let go, the peek, the tiles, a column on the right.
fn more_css() string {
	mut css := '
.lights { padding: 0 0 0 12px; }
box.helm { margin-left: 6px; }
.strip box.helm { margin-left: 4px; }
button.door.helm { min-width: 24px; min-height: 24px; }
button.door.helm:hover { color: @ink; }
button.door.pinned { background-color: @wash; color: @ink; }
button.door.has-pending { color: @accent; }
button.door.has-pending:hover { color: @accent; }
button.door.expand { min-width: 36px; min-height: 28px; margin: 2px 0 8px 0; border-radius: 8px; }
button.door.expand:hover { color: @ink; }
.edge-pill { min-width: 3px; min-height: 36px; border-radius: 99px; background-color: alpha(@muted, 0.30); }
.edge:hover .edge-pill { background-color: alpha(@ink, 0.55); }
.side.compact .drag { min-height: 30px; }
.side.compact .lights { padding: 0; }
.side.compact button.light { min-width: 10px; min-height: 10px; margin: 0 3px; }
.side.compact .pins { padding: 0 0 6px 0; }
.side.compact .pins flowboxchild { margin: 0 0 4px 0; }
.side.compact button.pin { min-width: 36px; min-height: 34px; border-radius: 9px; background-color: alpha(@ink, 0.055); }
.side.compact button.pin.live { background-color: @wash; }
.side.compact button.pin:hover { background-color: @wash; }
.carded button.pin { background-color: alpha(@ink, 0.055); }
.carded button.pin:hover, .carded button.pin.live { background-color: @wash; }
button.addrbar {
  margin: 0 10px 8px 10px; padding: 0 9px; min-height: 30px; border-radius: 8px;
  border: 1px solid @hairline; box-shadow: none; background-image: none;
  background-color: @hover; color: @ink; font-size: 12px;
}
button.addrbar:hover { border-color: @muted; }
.carded button.addrbar { background-color: @ground; }
label.gbar { min-width: 3px; min-height: 14px; border-radius: 2px; font-size: 1px; padding: 0; }
.side.compact .rows row.row { margin: 0 8px 3px 8px; padding: 0; min-height: 34px; }
.side.compact .rows row.group { margin: 2px 8px; padding: 0; min-height: 18px; }
.side.compact button.newtab { margin: 0 8px; padding: 0; min-width: 36px; min-height: 30px; }
.side.compact .foot { padding: 6px 0 8px 0; }
.side.compact button.door { min-width: 28px; min-height: 28px; margin: 2px 0; }
.rows row.group {
  min-height: 24px; margin: 6px 10px 2px 10px; padding: 0 7px 0 11px;
  border-radius: 9px; color: @muted; outline: none;
}
.rows row.group:hover { background-color: @hover; }
.rows row.row.live label, .rows row.row label.title { color: @ink; }
.rows row.row button.x { color: @muted; }
button.newtab, button.newtab label { color: @muted; }
button.newtab:hover, button.newtab:hover label { color: @ink; }
.rows row.group, .rows row.group label.title, button.chip.group label.title { font-size: 12.5px; font-weight: 500; color: @muted; }
.rows row.group image { color: @muted; }
.rows row entry.address, .chip entry.address {
  min-height: 20px; margin-left: -5px; padding: 0 5px; border: none; border-radius: 5px; box-shadow: none; outline: none;
  background: @ground; color: @ink; font-size: 13px;
}
.rows row entry.address selection, .chip entry.address selection { background-color: rgba(119, 153, 165, 0.45); color: @ink; }
/* The empty title bar takes no room (themes give it 46 px), and with nothing compositing
   the solid border GTK draws is in the colour of the window. */
window.search > .titlebar { min-height: 0; padding: 0; margin: 0; border: none; box-shadow: none; background: none; }
window.search.solid-csd decoration { background-color: @frame; background-image: none; box-shadow: none; }
/* Filling the screen it has no edge, so no line round it. */
window.search.maximized paned.frame, window.search.fullscreen paned.frame { border: none; }
.rows row.group entry, .chip.group entry {
  min-height: 22px; padding: 0 6px; border: none; box-shadow: none; border-radius: 6px;
  background-color: @wash; color: @ink; font-size: 12.5px;
}
.chip.group { min-height: 28px; padding: 0 8px 0 11px; margin-right: 2px; }
.card.field.indoors { background-color: #f3e5c8; border-color: #f3e5c8; box-shadow: 0 4px 16px rgba(0, 0, 0, 0.25); }
.card.field.indoors entry, .card.field.indoors label { color: #10312a; caret-color: #10312a; }
.card.field.indoors label.sub { color: #4c5f58; }
.card.field.indoors entry selection { background-color: #d6c8a8; color: #10312a; }
.card.field.indoors .hits { background: none; }
.card.field.indoors .hits row:selected, .card.field.indoors .hits row:hover { background-color: #e3d3b0; }
label.dot { min-width: 8px; min-height: 8px; border-radius: 50%; font-size: 1px; padding: 0; }
.rows row:drop(active) { box-shadow: inset 0 2px 0 @muted; }
.rows row.after:drop(active) { box-shadow: inset 0 -2px 0 @muted; }
.rows row.merge:drop(active) { background-color: @wash; box-shadow: inset 0 0 0 1.5px #7799a5; }
button.chip.merge:drop(active) { background-color: @wash; box-shadow: inset 0 0 0 1.5px #7799a5; }
button.chip.after:drop(active) { box-shadow: inset -2px 0 0 @muted; }
.beside { color: @muted; }
.rows row.group:drop(active), button.newtab:drop(active), button.chip.group:drop(active),
button.plus:drop(active) { background-color: @wash; box-shadow: none; }
button.pin:drop(active), button.chip:drop(active) { box-shadow: inset 2px 0 0 @muted; }
.pins:drop(active) { box-shadow: none; }
label.pindrop {
  margin: 2px 10px 10px 10px; min-height: 31px; border: 1px dashed @faint;
  border-radius: 8px; color: @muted; font-size: 12px;
}
label.pindrop:drop(active) { background-color: @wash; }
*:drop(active) { border-color: #7799a5; box-shadow: inset 0 0 0 1px #7799a5; }
.hold { background: none; }
.side.right { border-right: none; border-left: 1px solid @hairline; }
/* Over the page there is no desktop behind it to blur: the column is solid there. */
.over .side { background-color: @ground; background-image: none; }
/* The desktop theme pads the divider 8 px into its neighbour to widen the grip: paint 1 px of it. */
paned.frame > separator { background-clip: content-box; }
.peek {
  background-color: @ground; border: 1px solid @hairline; border-radius: 12px;
  box-shadow: 0 16px 48px @shadow;
}
.peekbar { padding: 0 6px 0 14px; }
.peekbar label { color: @muted; font-size: 12px; }
button.blank-field {
  background-color: @ground; color: @muted;
  border: 1px solid @hairline; border-radius: 12px; padding: 8px 16px;
  min-height: 40px; font-size: 17px;
  box-shadow: 0 16px 48px @shadow; background-image: none;
}
button.blank-field:hover { border-color: @muted; color: @ink; }
.peekbar button.flat {
  border: none; box-shadow: none; background: @wash; color: @ink;
  border-radius: 8px; padding: 2px 10px; min-height: 24px;
}
.peekbar button.flat:hover { background-color: @faint; }
button.peekx {
  min-width: 26px; min-height: 26px; padding: 0; border: none; border-radius: 7px;
  box-shadow: none; background: none; color: @muted;
}
button.peekx:hover { background-color: @hover; }
.tiles flowboxchild { padding: 0; background: none; outline: none; }
button.tile {
  min-width: 84px; min-height: 76px; padding: 8px 6px; border: none; border-radius: 12px;
  box-shadow: none; background-image: none; background-color: alpha(@ink, 0.045); color: @ink;
}
button.tile:hover { background-color: alpha(@ink, 0.085); }
button.tile.plus { font-size: 22px; color: @muted; }
button.tile:drop(active) { box-shadow: inset 0 0 0 2px @faint; }
button.tile label.mark { min-width: 32px; min-height: 32px; font-size: 15px; border-radius: 8px; }
button.tile label.title { font-size: 12px; }
button.tilex {
  min-width: 18px; min-height: 18px; padding: 0; margin: 4px; border: none; border-radius: 9px;
  box-shadow: none; background-image: none; background-color: @ground; color: @muted; opacity: 0;
}
button.tile:hover ~ button.tilex, button.tilex:hover { opacity: 1; }
entry.tileadd {
  min-width: 84px; min-height: 76px; border: 1px dashed @faint; box-shadow: none; border-radius: 12px;
  background-color: alpha(@ink, 0.045); color: @ink; padding: 0 8px; font-size: 12px;
}
/* The switches drawn here: the desktop theme left only a dark disc. */
.card switch {
  min-width: 40px; min-height: 22px; padding: 0; border: none; border-radius: 12px;
  background-image: none; background-color: @faint; box-shadow: none; color: transparent; font-size: 0;
}
.card switch:checked { background-color: @accent; }
.card switch slider {
  min-width: 18px; min-height: 18px; margin: 2px; padding: 0; border: none; border-radius: 50%;
  background-image: none; background-color: #ffffff; box-shadow: 0 1px 2px rgba(0, 0, 0, 0.3);
}
button.flat.wallpick { color: #222222; padding: 4px 12px; border: none; border-radius: 8px; }
button.flat.wallpick.w3, button.flat.wallpick.w4, button.flat.wallpick.w5 { color: #f4f4f4; }
button.wallpick.on, button.swatch.on { box-shadow: inset 0 0 0 2px @ink; }
button.swatch {
  min-width: 22px; min-height: 22px; padding: 0; border: 1px solid alpha(@ink, 0.18);
  border-radius: 50%; background-image: none;
}
/* Settings, as a tab (settings.v). Its quiet text is @setmuted: 4.5:1 on light. */
.setpage { background-color: @ground; }
.carded .setpage { border-radius: 9px; }
.setpage viewport { background: none; }
.setnav { background-color: @frame; border-right: 1px solid @hairline; padding: 18px 10px; }
.carded .setnav { border-radius: 9px 0 0 9px; }
.setnav label.setname { font-size: 13px; font-weight: 600; padding: 0 8px 10px 8px; color: @ink; }
.setnav .setfind {
  min-height: 30px; margin-bottom: 10px; padding: 0 6px; border: 1px solid @faint; border-radius: 8px;
  background-color: @ground;
}
.setnav .setfind entry {
  min-height: 0; padding: 0; border: none; border-radius: 0; box-shadow: none; outline: none;
  background: none; color: @ink; font-size: 12.5px;
}
.setglyph { color: @setmuted; }
.setnav button.section {
  min-height: 28px; padding: 0 9px; border: none; border-radius: 8px; box-shadow: none;
  background: none; color: @setmuted; font-size: 13px;
}
.setnav button.section label { color: @setmuted; }
.setnav button.section:hover { background-color: @wash; color: @ink; }
.setnav button.section:hover label { color: @ink; }
.setnav button.section.on { background-color: @hairline; color: @ink; font-weight: 500; }
.setnav button.section.on label { color: @ink; font-weight: 500; }
.setbody { color: @ink; }
.setbody label.sethead { font-size: 17px; font-weight: 600; color: @ink; }
.setbody label.sethint { font-size: 13px; color: @setmuted; }
.setbody label.setgroup { font-size: 12px; font-weight: 600; color: @setmuted; padding: 0 2px; }
.setbody .setbox { border: 1px solid @hairline; border-radius: 12px; background-color: @hover; }
.setbody .setrow { padding: 12px 14px; }
.setbody .setrow.divided { border-bottom: 1px solid @hairline; }
.setbody label.settitle { font-size: 13px; font-weight: 500; color: @ink; }
.setbody label.setdesc { font-size: 12px; color: @setmuted; }
.setbody flowboxchild { padding: 0; background: none; outline: none; }
.setbody button.pick, .setbody button.act {
  min-height: 0; padding: 4px 10px; border: none; border-radius: 8px; box-shadow: none;
  background-image: none; background-color: @wash; color: @ink; font-size: 12px;
}
.setbody button.act { padding: 3px 10px; }
.setbody button.act:hover { background-color: @faint; }
.setbody button.pick:hover { background-color: @hairline; }
.setbody button.pick.on, .setbody button.pick.on:hover { background-color: @ink; color: @ground; }
.setbody button.swatch:hover, .setbody button.wallpick:hover { box-shadow: inset 0 0 0 2px @setmuted; }
.setbody button.swatch.on, .setbody button.wallpick.on { box-shadow: inset 0 0 0 2px @ink; }
.setbody .keyword { min-height: 28px; }
/* Passwords and Downloads (managers.v): a list, and the card of what is chosen in it. */
.setnav.alone { border: none; }
.carded .setnav.alone { border-radius: 9px; }
.setnav.end { border-right: none; border-left: 1px solid @hairline; padding: 26px 16px; }
.carded .setnav.end { border-radius: 0 9px 9px 0; }
.setnav label.settitle { font-size: 13px; font-weight: 500; color: @ink; }
.setnav label.setdesc { font-size: 12px; color: @setmuted; }
.setnav button.act, .setnav button.pick {
  min-height: 0; padding: 3px 9px; border: none; border-radius: 8px; box-shadow: none;
  background-image: none; background-color: @wash; color: @ink; font-size: 12px;
}
.setnav button.act:hover { background-color: @faint; }
.setnav button.pick:hover { background-color: @hairline; }
.setnav button.pick.on, .setnav button.pick.on:hover { background-color: @ink; color: @ground; }
.setnav button.pick label.count { opacity: 0.7; }
.setpage list { background: none; }
.setpage list.pick row { padding: 7px 9px; border-radius: 8px; background: none; color: @ink; outline: 2px solid @ink; outline-offset: -2px; -gtk-outline-radius: 8px; }
.setpage list.pick row:hover { background-color: @wash; }
.setpage list.pick row:selected { background-color: @hairline; }
.setpage list.pick label.setgroup { padding: 14px 2px 6px 2px; }
.setbody list.pick row { padding: 0 9px; }
.setbody .tlwords { padding: 8px 0; }
.setbody .tlline { min-width: 1px; background-color: @faint; }
.setbody .tldot { min-width: 7px; min-height: 7px; border-radius: 50%; background-color: @ink; }
.setbody .tldot.off { background-color: @warn; }
.setbody .setfind {
  min-height: 30px; padding: 0 8px; border: 1px solid @faint; border-radius: 8px; background-color: @ground;
}
.setbody .setfind entry { min-height: 0; padding: 0; border: none; background: none; }
.setpage .setfind.focus, .setbody .fields entry:focus, .setbody .area.focus { border-color: @ink; }
.setbody .setrow.last { border-bottom: none; }
.setbody .running { padding: 12px 14px; }
.setbody .area { padding: 6px 8px; border: 1px solid @faint; border-radius: 8px; background-color: @ground; }
.setbody .area textview, .setbody .area textview text { background: none; color: @ink; font-size: 12.5px; }
.setnav:disabled { opacity: 0.55; }
.setbody button.act.primary, .setbody button.act.primary:hover { background-color: @ink; color: @ground; }
.setbody .badge { padding: 2px 7px; border-radius: 6px; background-color: @wash; color: @setmuted; }
.setbody .badge label { font-size: 11px; }
.setpage .warn, .setbody .badge.warn { color: @warn; }
.setpage .danger, .setbody .danger label, .setbody label.danger { color: @danger; }
.setbody progressbar trough, .setbody progressbar progress {
  min-height: 3px; min-width: 48px; border: none; border-radius: 2px; box-shadow: none; background-image: none; background-color: @faint;
}
.setbody progressbar progress { min-width: 0; background-color: @ink; }
.setbody .danger progressbar progress { background-color: @danger; }
.setbody .setempty { padding: 48px 12px; }
.storebar {
  margin: 8px 8px 0 8px; padding: 0 14px; min-height: 52px; border-radius: 10px;
  background-color: @ground; border: 1px solid @hairline; color: @ink;
}
/* The card below it starts at the column: so does the bar. */
.column-left .storebar { margin-left: 0; }
.column-right .storebar { margin-right: 0; }
.storebar .glyph { color: @muted; }
.storebar label.head { font-size: 13px; font-weight: 500; }
.storebar label.sub { font-size: 12px; color: @setmuted; }
.storebar button.act {
  min-height: 30px; padding: 0 14px; border: none; border-radius: 9px; box-shadow: none;
  background-image: none; background-color: @wash; color: @ink; font-size: 13px;
}
.storebar button.act:hover { background-color: @faint; }
.storebar button.act.primary, .storebar button.act.primary:hover { background-color: @ink; color: @ground; font-weight: 500; }
.storebar button.act.primary:hover { opacity: 0.9; }
.agentbar {
  margin: 8px 8px 0 8px; padding: 6px 12px; min-height: 44px; border-radius: 10px;
  background-color: @ground; border: 1px solid @hairline; color: @ink;
}
.column-left .agentbar { margin-left: 0; }
.column-right .agentbar { margin-right: 0; }
.agentbar .glyph { color: @muted; }
.agentbar label.head { font-size: 12.5px; font-weight: 600; color: @ink; }
.agentbar label.sub { font-size: 11.5px; color: @setmuted; }
.agentbar button.act {
  min-height: 26px; padding: 0 10px; border: none; border-radius: 7px; box-shadow: none;
  background-image: none; background-color: @wash; color: @ink; font-size: 12px;
}
.agentbar button.act:hover { background-color: @faint; }
.ai-dock {
  background-color: @ground; border-left: 1px solid @hairline; padding: 12px;
}
.ai-ctx {
  padding: 5px 8px; border-radius: 8px; background-color: @hover; border: 1px solid @hairline;
}
.ai-ctx .glyph { color: @setmuted; }
.ai-ctx label.sub { font-size: 12px; color: @setmuted; }
button.ai-scope {
  min-height: 22px; padding: 0 8px; border: none; border-radius: 6px; box-shadow: none;
  background-image: none; background-color: @wash; color: @ink; font-size: 11.5px; font-weight: 500;
}
button.ai-scope:hover { background-color: @faint; }
button.ai-action {
  min-height: 28px; padding: 0 9px; border: 1px solid @hairline; border-radius: 8px; box-shadow: none;
  background-image: none; background-color: @hover; color: @ink; font-size: 12px;
}
button.ai-action:hover { background-color: @wash; }
.ai-msg {
  padding: 9px 11px; border-radius: 10px; border: 1px solid @hairline;
}
.ai-msg.ai-user {
  background-color: @wash; border-color: @hairline;
}
.ai-msg.ai-assistant {
  background-color: @hover; border-color: @hairline;
}
.ai-msg.ai-err {
  background-color: @ground; border-color: @faint;
}
.ai-msg label.ai-role { font-size: 11px; font-weight: 600; color: @setmuted; }
.ai-msg label.ai-site { font-size: 11px; color: @setmuted; }
.ai-msg label.ai-text { font-size: 12.5px; color: @ink; }
.ai-empty { padding: 18px 8px; }
.ai-empty label.setdesc { font-size: 12.5px; color: @setmuted; }
.ai-thinking label.setdesc { font-size: 12px; color: @setmuted; }
.ai-composer entry {
  min-height: 32px; padding: 0 9px; border: 1px solid @faint; border-radius: 8px;
  box-shadow: none; outline: none; background-image: none; background-color: @ground; color: @ink; font-size: 12.5px;
}
.ai-composer entry:focus { border-color: @ink; }
button.ai-send {
  min-width: 32px; min-height: 32px; padding: 0; border: none; border-radius: 8px; box-shadow: none;
  background-image: none; background-color: @ink; color: @ground;
}
button.ai-send:hover { opacity: 0.9; }
button.ai-send:disabled { opacity: 0.4; }
.ai-dock button, .agentbar button { outline: 2px solid @ink; outline-offset: 1px; -gtk-outline-radius: 8px; }
/* A box in a row has one line round it: its own, no inner frame. */
.setbody entry {
  min-height: 30px; padding: 0 8px; border: 1px solid @faint; border-radius: 8px; box-shadow: none;
  outline: none; background-image: none; background-color: @ground; color: @ink; font-size: 12.5px;
}
.setbody entry:focus { border-color: @faint; box-shadow: none; }
.setbody switch {
  min-width: 34px; min-height: 20px; padding: 0; border: none; border-radius: 10px;
  background-image: none; background-color: mix(@faint, @muted, 0.7); box-shadow: none; color: transparent; font-size: 0;
}
/* Drawn by GTK only while the keyboard is in use. */
.setbody button, .setbody switch, .setnav button { outline: 2px solid @ink; outline-offset: 1px; -gtk-outline-radius: 9px; }
.setbody switch:hover { opacity: 0.85; }
.setbody switch:checked { background-color: @ink; }
.setbody switch slider {
  min-width: 16px; min-height: 16px; margin: 2px; padding: 0; border: none; border-radius: 50%;
  background-image: none; background-color: @ground; box-shadow: none;
}
.setbody button.shot { padding: 0; border: none; box-shadow: none; background: none; }
.setbody .shotframe {
  min-width: 66px; min-height: 36px; padding: 5px; border: 2px solid @hairline; border-radius: 8px;
  background-color: @wash;
}
.setbody .shotframe.edge { padding: 0; min-width: 76px; min-height: 46px; }
.setbody button.shot:hover .shotframe { border-color: @setmuted; }
.setbody button.shot.on .shotframe { border-color: @ink; }
.setbody .shotframe .bar { min-width: 16px; min-height: 5px; border-radius: 2px; background-color: @faint; }
.setbody .shotframe.edge .bar { min-width: 22px; border-radius: 6px 0 0 6px; }
.setbody .shotframe .pg { border-radius: 3px; background-color: @ground; }
.setbody .shotframe.card .pg { border-radius: 5px; }
.setbody .shotframe.edge .pg { border-radius: 0 6px 6px 0; }
.setbody label.shotname { font-size: 12px; color: @setmuted; }
.setbody button.shot.on label.shotname { color: @ink; font-weight: 600; }
.gear { color: @muted; }
'
	for i, g in gradient_stops {
		css += 'button.flat.wallpick.w${i} { background-image: linear-gradient(160deg, ${g[1]}, ${g[2]}); }\n'
	}
	for i, w in swatches {
		css += 'button.swatch.s${i} { background-color: ${w[0]}; }\n'
	}
	for i, c in group_colours {
		css += 'label.dot.c${i} { background-color: ${c}; }\n'
		css += 'label.gbar.g${i} { background-color: ${c}; }\n'
		css += 'button.chip.g${i} { box-shadow: inset 0 -3px 0 ${c}; }\n'
	}
	return css
}

// Search's Glass (Glass.swift): the column frosted with the ground colour, tinted
// with the frame grey as far as asked, and washes of ink that let it show through.
// After style.css in the same provider, so its named colours and order apply.
fn glass_css(dark bool) string {
	if !app.settings.glass {
		return ''
	}
	frost := if dark { 0.55 } else { 0.62 }
	tint := (1 - app.settings.glass_clear) * 0.31
	return '
window.search, window.search .frame { background-color: transparent; }
.side {
  background-color: alpha(@ground, ${frost:.2f});
  background-image: linear-gradient(alpha(@frame, ${tint:.3f}), alpha(@frame, ${tint:.3f}));
}
.side viewport { background: none; }
.rows row.row:hover, button.newtab:hover { background-color: alpha(@ink, 0.04); }
.rows row.row.live, .rows row.row:selected { background-color: alpha(@ink, 0.075); }
button.pin { background-color: alpha(@ink, 0.045); }
button.pin:hover, button.pin.live { background-color: alpha(@ink, 0.075); }
.side button.door:hover { background-color: alpha(@ink, 0.04); }
/* What shows through can be any shade: the quiet words are nearer the ink here than on a plain ground. */
.side button.door:not(.has-pending), .side button.newtab, .side button.newtab label, .side .rows row.group label.title { color: alpha(@ink, 0.74); }
.side button.door:not(.has-pending):hover, .side button.newtab:hover label { color: @ink; }
'
}

// The page as a card: the window and the column beside it in the frame's grey with no
// hairline between them (on Glass they stay glass, the room around the card as the column
// is), and the sheet with its edge, its round corners and its shadow. In a split each
// half wears the edge and the corners, and the sheet around both keeps only the shadow.
fn card_css(dark bool) string {
	frost := if dark { 0.55 } else { 0.62 }
	tint := (1 - app.settings.glass_clear) * 0.31
	around := if app.settings.glass {
		'
.carded .main, .carded paned.frame > separator {
  background-color: alpha(@ground, ${frost:.2f});
  background-image: linear-gradient(alpha(@frame, ${tint:.3f}), alpha(@frame, ${tint:.3f}));
}
.carded paned.frame > .hold > .side { border: none; }'
	} else {
		'
window.search.carded, window.search.carded paned.frame, window.search.carded .main,
.carded paned.frame > separator { background-color: @frame; }
.carded paned.frame > .hold > .side { background-color: @frame; border: none; }
.carded paned.frame > .hold > .side viewport { background: none; }'
	}
	return around + '
.carded .sheet {
  background-color: @ground; border: 1px solid alpha(@ink, 0.14); border-radius: 10px;
  box-shadow: 0 1px 6px rgba(0, 0, 0, ${if dark { 0.35 } else { 0.07 }});
}
.carded .sheet.apart { background: none; border: none; }
.carded .stage, .carded .pages { background: none; }
.carded .wall { border-radius: 9px; }
.carded .sheet.front { border-color: #7799a5; }
.carded paned.split > separator {
  min-width: 8px; min-height: 8px; margin: 0; padding: 0; border: none; background: none;
}
'
}

// KWin blurs what is behind the window while the property is there. The region is
// the frame alone: GTK's window also holds its shadow, which mustn't blur.
fn apply_blur() {
	gw := C.gtk_widget_get_window(app.window)
	if gw == unsafe { nil } {
		return
	}
	blur := C.gdk_atom_intern(c'_KDE_NET_WM_BLUR_BEHIND_REGION', 0)
	if !app.settings.glass {
		app.blur_region = []
		C.gdk_property_delete(gw, blur)
		return
	}
	a := C.GtkAllocation{}
	C.gtk_widget_get_allocation(app.frame, &a)
	// Format 32 is handed to GDK as C longs.
	region := [i64(a.x), a.y, a.width, a.height]
	if region != app.blur_region {
		app.blur_region = region
		C.gdk_property_change(gw, blur, C.gdk_atom_intern(c'CARDINAL', 0), 32, C.GDK_PROP_MODE_REPLACE,
			region.data, region.len)
	}
}

// Tabs down the left or across the top, and the column folded away.
fn apply_layout() {
	top := app.settings.layout == 'top'
	place_side()
	C.gtk_widget_set_visible(app.strip, gb(top))
	if top {
		reveal(app.strip)
	}
	C.gtk_widget_set_visible(app.newtab, gb(!app.settings.hide_new_tab_row))
	apply_card()
	place_divider()
	render()
}

// The page as a card (SPEC › Look), with the tabs down the side: folded away, across the
// top or in full screen the page reaches the window's edges.
fn carded() bool {
	s := app.settings
	return s.page_card && s.layout != 'top' && !s.folded && !app.full
}

// 8 px around the card, none on the side the column stands on.
fn apply_card() {
	on := carded()
	set_class(app.window, 'carded', on)
	gap := if on { 8 } else { 0 }
	beside := !side_hidden()
	right := side_at_end()
	C.gtk_widget_set_margin_top(app.sheet, gap)
	C.gtk_widget_set_margin_bottom(app.sheet, gap)
	C.gtk_widget_set_margin_start(app.sheet, if beside && !right { 0 } else { gap })
	C.gtk_widget_set_margin_end(app.sheet, if beside && right { 0 } else { gap })
	set_class(app.window, 'column-left', on && beside && !right)
	set_class(app.window, 'column-right', on && beside && right)
	C.gtk_widget_queue_draw(app.window)
}

fn on_window_state(_ voidptr, ev &C.GdkEventWindowState, _ voidptr) int {
	full := ev.new_window_state & int(C.GDK_WINDOW_STATE_FULLSCREEN) != 0
	if full != app.full {
		app.full = full
		place_side()
		apply_card()
	}
	return 0
}

// In a split each half is a card of its own, and the sheet around both steps back.
fn on_page_shown(stack voidptr, _ voidptr, _ voidptr) {
	shown := C.gtk_stack_get_visible_child(stack)
	set_class(app.sheet, 'apart', shown != unsafe { nil } && shown == app.split_paned)
}

// A page is cut to its card's round corners. GTK undoes whatever one draw handler does to
// the context before the next one runs, so the clip can't be left for WebKit's handler: the
// page is drawn from here, inside the clip, and the signal stops. Edge to edge nothing is cut.
fn on_view_draw(v voidptr, cr voidptr, _ voidptr) int {
	parent := C.gtk_widget_get_parent(v)
	mut top, mut bottom := 0.0, 0.0
	if parent == app.peek_card {
		bottom = 11
	} else if app.popup != unsafe { nil } && parent == app.popup.card {
		bottom = 9
	} else if carded() && (parent == app.stack || is_half(parent)) {
		top, bottom = 9, 9
	}
	if bottom == 0 {
		return 0
	}
	round_path(cr, C.gtk_widget_get_allocated_width(v), C.gtk_widget_get_allocated_height(v),
		top, bottom)
	C.cairo_clip(cr)
	C.search_draw(v, cr)
	return 1
}

// Whether a widget is one of the split's places (a floated page's window is not).
fn is_half(half voidptr) bool {
	return half in app.quarters
}

// Whether the column stands where a line of text ends: on the right, or, in Arabic and Urdu,
// where GTK mirrors the window, on the left. Left and Right stay the sides they say.
fn side_at_end() bool {
	return (app.settings.side_position == 'right') != right_to_left()
}

// The column hides until the pointer is at the window's edge (side layout, folded or auto-hide).
fn side_hidden() bool {
	s := app.settings
	return (s.side_hides || s.folded) && s.layout != 'top' && !app.full
}

// The column left or right of the page in the frame, or, hidden, over the page in
// the stage, where the edge strip brings it back. A ref is held across each move.
fn place_side() {
	s := app.settings
	hides := side_hidden()
	right := side_at_end()
	compact := s.side_compact && !hides
	key := '${hides} ${right}'
	if key != app.side_key {
		app.side_key = key
		C.g_object_ref(app.side)
		C.g_object_ref(app.page_side)
		for w in [app.side, app.page_side] {
			parent := C.gtk_widget_get_parent(w)
			if parent != unsafe { nil } {
				C.gtk_container_remove(parent, w)
			}
		}
		if hides {
			C.gtk_paned_pack1(app.frame, app.page_side, 1, 0)
			C.gtk_overlay_add_overlay(app.hall, app.side)
		} else if right {
			C.gtk_paned_pack1(app.frame, app.page_side, 1, 0)
			C.gtk_paned_pack2(app.frame, app.side, 0, 0)
		} else {
			C.gtk_paned_pack1(app.frame, app.side, 0, 0)
			C.gtk_paned_pack2(app.frame, app.page_side, 1, 0)
		}
		C.g_object_unref(app.side)
		C.g_object_unref(app.page_side)
		edge := if right { C.GTK_ALIGN_END } else { C.GTK_ALIGN_START }
		C.gtk_widget_set_halign(app.side, if hides { edge } else { C.GTK_ALIGN_FILL })
		C.gtk_widget_set_halign(app.edge, edge)
		set_class(app.side_box, 'right', right)
		set_class(app.side, 'over', hides)
	}
	set_class(app.side_box, 'compact', compact)
	C.gtk_widget_set_size_request(app.side_box, if compact { 56 } else { 176 }, -1)
	C.gtk_widget_set_size_request(app.side_drag, -1, if compact { 30 } else { 52 })
	C.gtk_widget_set_halign(app.side_band, if compact { C.GTK_ALIGN_CENTER } else { C.GTK_ALIGN_FILL })
	C.gtk_widget_set_visible(app.side_helm, gb(!compact))
	C.gtk_widget_set_visible(app.side_toggle, gb(!compact))
	if compact {
		reveal(app.side_expand)
	} else {
		C.gtk_widget_hide(app.side_expand)
	}
	if app.settings.show_address_bar && !compact {
		reveal(app.addrbar)
	} else {
		C.gtk_widget_hide(app.addrbar)
	}
	if app.ai_door != unsafe { nil } {
		if app.settings.ai_enabled {
			reveal(app.ai_door)
		} else {
			C.gtk_widget_hide(app.ai_door)
		}
	}
	C.gtk_widget_set_halign(app.pins, if compact { C.GTK_ALIGN_CENTER } else { C.GTK_ALIGN_FILL })
	C.gtk_flow_box_set_max_children_per_line(app.pins, if compact { u32(1) } else { u32(8) })
	C.gtk_widget_set_visible(app.newtab_words, gb(!compact))
	C.gtk_widget_set_halign(app.newtab_line, if compact { C.GTK_ALIGN_CENTER } else { C.GTK_ALIGN_START })
	C.gtk_widget_set_visible(app.space_label, gb(!compact))
	orient := if compact { C.GTK_ORIENTATION_VERTICAL } else { C.GTK_ORIENTATION_HORIZONTAL }
	C.gtk_orientable_set_orientation(app.foot, orient)
	C.gtk_orientable_set_orientation(app.ext_bar, orient)
	C.gtk_widget_set_halign(app.foot, if compact { C.GTK_ALIGN_CENTER } else { C.GTK_ALIGN_FILL })
	if right != app.side_toggle_rtl {
		app.side_toggle_rtl = right
		clear(app.side_toggle)
		C.gtk_container_add(app.side_toggle, drawn(if right { 'sidebar-right' } else { 'sidebar' }, 15))
		clear(app.side_expand)
		C.gtk_container_add(app.side_expand, drawn(if right { 'sidebar-right' } else { 'sidebar' }, 15))
		C.gtk_widget_show_all(app.side_toggle)
		if compact {
			C.gtk_widget_show_all(app.side_expand)
		}
	}
	set_class(app.side_toggle, 'pinned', hides)
	says(app.side_toggle, 'tooltip-text', if hides { 'Keep sidebar open' } else { 'Collapse sidebar' })
	C.gtk_widget_set_size_request(app.side, if hides { s.side_width } else if compact { 56 } else { -1 }, -1)
	C.gtk_widget_set_visible(app.side, gb(s.layout != 'top' && !hides))
	C.gtk_widget_set_visible(app.edge, gb(hides))
	if hides {
		reveal(app.edge)
	}
}

fn place_divider() {
	if C.gtk_widget_get_parent(app.side) != app.frame {
		return
	}
	w := if app.settings.side_compact { 56 } else { app.settings.side_width }
	if !side_at_end() {
		C.gtk_paned_set_position(app.frame, w)
		return
	}
	total := C.gtk_widget_get_allocated_width(app.frame)
	if total > 440 {
		C.gtk_paned_set_position(app.frame, total - w - 1)
	}
}

fn on_edge(_ voidptr, _ voidptr, _ voidptr) int {
	C.gtk_widget_show(app.side)
	return 0
}

// Gone again once the pointer leaves it: not into a row of its own, not for a menu's grab.
fn on_side_leave(_ voidptr, ev &C.GdkEventCrossing, _ voidptr) int {
	if side_hidden() && ev.mode == C.GDK_CROSSING_NORMAL && ev.detail != C.GDK_NOTIFY_INFERIOR {
		C.gtk_widget_hide(app.side)
	}
	return 0
}

fn toggle_layout() {
	app.settings.layout = if app.settings.layout == 'top' { 'side' } else { 'top' }
	apply_layout()
	save_soon()
}

fn toggle_fold() {
	if app.settings.layout == 'top' {
		return
	}
	app.settings.folded = !app.settings.folded
	apply_layout()
	save_soon()
}

fn toggle_compact_side() {
	if app.settings.layout == 'top' {
		return
	}
	app.settings.side_compact = !app.settings.side_compact
	app.settings.folded = false
	apply_layout()
	save_soon()
}

fn on_side_toggle(_ voidptr, _ voidptr) {
	if app.settings.folded || app.settings.side_hides {
		app.settings.folded = false
		app.settings.side_hides = false
	} else {
		app.settings.side_compact = !app.settings.side_compact
	}
	apply_layout()
	save_soon()
}

fn on_addrbar(_ voidptr, _ voidptr) {
	field_open(.address)
}

struct Line {
	id      u64
	name    string
	letter  string
	pinned  bool
	private bool
	icon    voidptr
	live    bool
	group   int
	glyph   string // the drawn icon of a page of the app's own
	split   bool
}

// The tab's part name for the self-test: its bare address and title, as Antarjāla's.
fn (l Line) part() string {
	t := tab(l.id) or { return '' }
	return '${bare(t.url)} ${t.title}'
}

// Draws the column (and the strip) from the model. Cheap enough to do whole,
// except under a carried tab or a name being typed, which mustn't be swept away.
fn render() {
	if app.dragging != 0 || app.naming {
		return
	}
	app.name_entry = unsafe { nil }
	store_bar_update()
	reading_paint()
	mut s := cur()
	mut lines := []Line{}
	for id in order() {
		t := tab(id) or { continue }
		lines << Line{
			id:      t.id
			name:    t.name()
			letter:  letter(t.title, t.url)
			pinned:  t.pinned
			private: t.private
			icon:    t.icon
			live:    t.id in s.shown()
			split:   s.split_at(t.id) >= 0
			group:   t.group
			glyph:   (own_page(t.url) or { OwnPage{} }).glyph
		}
	}
	// Restored tabs ask WebKit's icon store once, so they show their icon before they load.
	for mut t in s.tabs {
		if t.icon == unsafe { nil } && !t.asked_icon && t.view == unsafe { nil } && t.url != ''
			&& !own_url(t.url) {
			t.asked_icon = true
			stored_icon(t.id, t.url)
		}
	}

	clear(app.pins)
	for l in lines.filter(it.pinned) {
		b := C.gtk_button_new()
		add_class(b, 'pin')
		if l.live {
			add_class(b, 'live')
		}
		C.gtk_widget_set_can_focus(b, 0)
		C.gtk_widget_set_tooltip_text(b, cs(l.name))
		C.gtk_container_add(b, if l.glyph != '' {
			drawn(l.glyph, 16)
		} else if l.icon != unsafe { nil } {
			picture(l.icon, 20)
		} else {
			C.gtk_label_new(cs(l.letter))
		})
		set_id(b, l.id)
		part_name(b, 'pin ${l.part()}')
		connect(b, 'clicked', on_tab_clicked, unsafe { nil })
		connect(b, 'button-press-event', on_tab_press, unsafe { nil })
		drag_source(b, l.id)
		drop_site(b, 'pin', l.id)
		C.gtk_container_add(app.pins, b)
	}
	C.gtk_widget_set_visible(app.pins, gb(lines.any(it.pinned)))
	C.gtk_widget_show_all(app.pins)

	// Rows, each group under its heading; a folded group shows only its live tab.
	clear(app.rows)
	mut headed := []int{}
	for l in lines.filter(!it.pinned) {
		if l.group != 0 && l.group !in headed {
			headed << l.group
			i := group_index(s, l.group)
			if i >= 0 {
				C.gtk_container_add(app.rows, heading_row(s.groups[i]))
			}
		}
		if shown_in_group(s, l.group, l.live) {
			C.gtk_container_add(app.rows, tab_row(l, colour_of(s, l.group)))
		}
	}
	C.gtk_widget_show_all(app.rows)

	clear(app.chips)
	if app.settings.layout == 'top' {
		headed.clear()
		for l in lines {
			if l.group != 0 && l.group !in headed {
				headed << l.group
				i := group_index(s, l.group)
				if i >= 0 {
					pack(app.chips, heading_chip(s.groups[i]), false, 0)
				}
			}
			if shown_in_group(s, l.group, l.live) {
				pack(app.chips, tab_chip(l, colour_of(s, l.group)), false, 0)
			}
		}
		C.gtk_widget_show_all(app.chips)
	}

	C.gtk_label_set_text(app.space_label, cs(if app.spaces.len > 1 { s.name } else { '' }))
	if app.addrbar_label != unsafe { nil } {
		t := tab(active_id()) or { &Tab{} }
		addr_text := if t.url == '' {
			tr('Search or enter address')
		} else if own_url(t.url) {
			t.name()
		} else {
			bare(t.url)
		}
		C.gtk_label_set_text(app.addrbar_label, cs(addr_text))
	}
	// A group's new name is typed where its name was.
	if app.editing != 0 || app.addressing != 0 {
		if app.name_entry != unsafe { nil } {
			C.gtk_widget_grab_focus(app.name_entry)
			// An address is taken whole, ready to be replaced (grabbing the focus selects it).
			if app.addressing == 0 {
				C.gtk_editable_set_position(app.name_entry, -1)
			}
			app.naming = true
		} else {
			app.editing = 0
			app.addressing = 0
		}
	}
}

// How far down its page the tab in front is (Search's ReadingFill): a faint ink from the
// left of its row and chip, under the text, clipped to their corners. One provider of its
// own, so a scroll restyles only that.
fn reading_paint() {
	t := tab(active_id()) or { &Tab{} }
	r := if app.settings.shows_reading { math.clamp(t.read, 0, 1) } else { f32(0) }
	ink := if is_dark() { '237, 237, 237' } else { '23, 23, 23' }
	css := if r <= 0 {
		''
	} else {
		'.rows row.row.reading, button.chip.reading { background-image: linear-gradient(to right, rgba(${ink}, 0.055) ${r * 100:.0f}%, transparent ${r * 100:.0f}%); }'
	}
	if css == app.reading_css && app.read_fill != unsafe { nil } {
		return
	}
	if app.read_fill == unsafe { nil } {
		app.read_fill = C.gtk_css_provider_new()
		C.gtk_style_context_add_provider_for_screen(C.gdk_screen_get_default(), app.read_fill,
			C.GTK_STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
	}
	app.reading_css = css
	C.gtk_css_provider_load_from_data(app.read_fill, cs(css), css.len, unsafe { nil })
}

// A row: picked up through the event box in it, since a row has no window of its own.
fn tab_row(l Line, colour int) voidptr {
	row := C.gtk_list_box_row_new()
	add_class(row, 'row')
	if l.live {
		add_class(row, 'live')
	}
	if l.id == active_id() {
		add_class(row, 'reading')
	}
	if l.private {
		add_class(row, 'private')
	}
	if l.group != 0 {
		add_class(row, 'g${colour}')
	}
	set_id(row, l.id)
	part_name(row, 'row ${l.part()}')
	C.gtk_widget_set_tooltip_text(row, cs(l.name))
	C.gtk_widget_set_can_focus(row, 0)
	hold := C.gtk_event_box_new()
	C.gtk_event_box_set_visible_window(hold, 0)
	if app.settings.side_compact && !side_hidden() {
		line := hbox(4)
		C.gtk_widget_set_halign(line, C.GTK_ALIGN_CENTER)
		C.gtk_widget_set_valign(line, C.GTK_ALIGN_CENTER)
		if l.group != 0 && colour != 0 {
			bar := C.gtk_label_new(c'')
			add_class(bar, 'gbar', 'g${colour}')
			C.gtk_widget_set_valign(bar, C.GTK_ALIGN_CENTER)
			pack(line, bar, false, 0)
		}
		pack(line, mark(l), false, 0)
		C.gtk_container_add(hold, line)
	} else {
		line := hbox(8)
		if l.group != 0 && colour != 0 {
			bar := C.gtk_label_new(c'')
			add_class(bar, 'gbar', 'g${colour}')
			C.gtk_widget_set_valign(bar, C.GTK_ALIGN_CENTER)
			pack(line, bar, false, 0)
		}
		pack(line, mark(l), false, 0)
		pack(line, if app.addressing == l.id { address_entry() } else { title_label(l.name) }, true, 0)
		if l.split {
			beside := drawn('split', 12)
			add_class(beside, 'beside')
			pack(line, beside, false, 0)
		}
		x := icon_button('close', 9, 'x')
		set_id(x, l.id)
		part_name(x, 'close ${l.part()}')
		connect(x, 'clicked', on_tab_x, unsafe { nil })
		pack(line, x, false, 0)
		C.gtk_container_add(hold, line)
	}
	C.gtk_container_add(row, hold)
	drag_source(hold, l.id)
	connect(hold, 'button-press-event', on_tab_press, unsafe { nil })
	drop_site(row, 'row', l.id)
	return row
}

fn tab_chip(l Line, colour int) voidptr {
	b := C.gtk_button_new()
	add_class(b, 'chip')
	if l.live {
		add_class(b, 'live')
	}
	if l.id == active_id() {
		add_class(b, 'reading')
	}
	if l.group != 0 {
		add_class(b, 'g${colour}')
	}
	C.gtk_widget_set_can_focus(b, 0)
	line := hbox(6)
	pack(line, mark(l), false, 0)
	if !l.pinned {
		if app.addressing == l.id {
			e := address_entry()
			C.gtk_entry_set_width_chars(e, 16)
			pack(line, e, false, 0)
		} else {
			title := title_label(l.name)
			C.gtk_label_set_width_chars(title, 16)
			C.gtk_label_set_max_width_chars(title, 16)
			pack(line, title, false, 0)
		}
	}
	C.gtk_container_add(b, line)
	C.gtk_widget_set_tooltip_text(b, cs(l.name))
	set_id(b, l.id)
	connect(b, 'clicked', on_tab_clicked, unsafe { nil })
	connect(b, 'button-press-event', on_tab_press, ptr(1))
	drag_source(b, l.id)
	drop_site(b, if l.pinned { 'pin' } else { 'row' }, l.id)
	return b
}

fn title_label(text string) voidptr {
	t := label(text)
	add_class(t, 'title')
	C.gtk_label_set_ellipsize(t, C.PANGO_ELLIPSIZE_END)
	return t
}

// A favicon at `size` px; the scaled copy is the image's to keep.
fn picture(p voidptr, size int) voidptr {
	scaled := C.gdk_pixbuf_scale_simple(p, size, size, C.GDK_INTERP_BILINEAR)
	img := C.gtk_image_new_from_pixbuf(scaled)
	if scaled != unsafe { nil } {
		C.g_object_unref(scaled)
	}
	return img
}

// A row's icon, or its letter on a small tile.
fn mark(l Line) voidptr {
	if l.glyph != '' {
		g := drawn(l.glyph, 15)
		add_class(g, 'gear')
		return g
	}
	if l.icon != unsafe { nil } {
		i := picture(l.icon, 16)
		add_class(i, 'icon')
		return i
	}
	if l.letter == '' {
		// A blank tab is where you search.
		g := drawn('search', 15)
		add_class(g, 'gear')
		return g
	}
	m := C.gtk_label_new(cs(l.letter))
	add_class(m, 'mark')
	C.gtk_widget_set_valign(m, C.GTK_ALIGN_CENTER)
	return m
}

fn on_tab_clicked(b voidptr, _ voidptr) {
	tab_clicked(get_id(b))
}

// A click on a tab: brings it to the front. On the one already there, its title gives way
// to its address, selected and ready to change. (A pin shows neither.)
fn tab_clicked(id u64) {
	mut t := tab(id) or { return }
	if t.agent_owned && !t.human_took_over {
		t.human_took_over = true
		agent_bar_update()
	}
	if id != active_id() || t.url == '' || t.pinned || own_url(t.url) {
		show_tab(id)
		return
	}
	if app.addressing == id {
		return
	}
	C.gtk_widget_hide(app.field)
	app.addressing = id
	app.draft = editable(t.url)
	app.naming = false
	// After the click's own handler is done with the row this draws again.
	C.g_idle_add(on_address_start, unsafe { nil })
}

fn on_address_start(_ voidptr) int {
	render()
	return 0
}

fn address_entry() voidptr {
	e := C.gtk_entry_new()
	add_class(e, 'address')
	part_name(e, 'tab-address')
	C.gtk_entry_set_text(e, cs(app.draft))
	C.gtk_entry_set_width_chars(e, 8)
	connect(e, 'changed', on_name_changed, unsafe { nil })
	connect(e, 'activate', on_address_go, unsafe { nil })
	connect(e, 'key-press-event', on_address_key, unsafe { nil })
	connect(e, 'focus-out-event', on_address_left, unsafe { nil })
	app.name_entry = e
	return e
}

fn on_address_go(_ voidptr, _ voidptr) {
	C.g_idle_add(on_address_end, ptr(1))
}

fn on_address_key(_ voidptr, ev &C.GdkEventKey, _ voidptr) int {
	if ev.keyval == u32(C.GDK_KEY_Escape) {
		C.g_idle_add(on_address_end, unsafe { nil })
		return 1
	}
	return 0
}

fn on_address_left(e voidptr, _ voidptr, _ voidptr) int {
	// Not when it is the window that lost the keyboard: an address is often fetched from another.
	if C.gtk_window_get_focus(app.window) == e {
		return 0
	}
	C.g_idle_add(on_address_end, unsafe { nil })
	return 0
}

// The title again; with `enter` (Return), the tab opens what was typed.
fn on_address_end(enter voidptr) int {
	id := app.addressing
	if id == 0 {
		return 0
	}
	app.addressing = 0
	app.naming = false
	text := app.draft
	render()
	if enter != unsafe { nil } {
		v := view_of(id)
		if v != unsafe { nil } {
			C.gtk_widget_grab_focus(v)
		}
		if u := place_for(text, tmpl(), app.settings.keywords) {
			load_tab(id, u)
		}
	}
	return 0
}

fn on_tab_x(b voidptr, _ voidptr) {
	close_tab(get_id(b))
}

// Right click: the tab's menu. On a chip (`chip` set), a middle click closes it.
fn on_tab_press(b voidptr, ev voidptr, chip voidptr) int {
	mut button := u32(0)
	C.gdk_event_get_button(ev, &button)
	if button == 2 && chip != unsafe { nil } {
		close_tab(get_id(b))
		return 1
	}
	if button == 3 {
		tab_menu(get_id(b), ev)
		return 1
	}
	return 0
}

fn tab_menu(id u64, ev voidptr) {
	t := tab(id) or { return }
	web := t.url.starts_with('http://') || t.url.starts_with('https://')
	mut items := [[if t.pinned { 'Unpin' } else { 'Pin' }, 'pin'], ['Duplicate', 'duplicate'],
		['Copy Address', 'copy'], ['Bookmark', 'bookmark']]
	if !t.pinned && !t.private {
		items << if t.group == 0 {
			['Add to New Group', 'group']
		} else {
			['Remove from Group', 'ungroup']
		}
	}
	if web {
		items << [
			if showing_translation(t) { 'Show Original' } else { 'Translate Page (Google)' },
			'translate',
		]
		items << ['Add to Home Tiles', 'tile']
	}
	// The mouse isn't the only way into a split and out of it.
	if cur().split_at(id) >= 0 {
		items << ['Take Out of Split', 'apart']
	} else if id != active_id() && !t.pinned && !own_url(t.url) {
		items << ['Show Beside This Page', 'beside']
	}
	if web {
		items << ['Inspect Page', 'inspect']
	}
	items << [['Close Other Tabs', 'others'], ['Close', 'close']]
	menu := C.gtk_menu_new()
	for it in items {
		item := C.gtk_menu_item_new_with_label(cs(tr(it[0])))
		set_id(item, id)
		set_str(item, c'act', it[1])
		connect(item, 'activate', on_menu_item, unsafe { nil })
		C.gtk_menu_shell_append(menu, item)
	}
	C.gtk_widget_show_all(menu)
	C.gtk_menu_popup_at_pointer(menu, ev)
}

fn on_menu_item(item voidptr, _ voidptr) {
	id := get_id(item)
	match get_str(item, c'act') {
		'pin' { toggle_pin(id) }
		'duplicate' { duplicate(id) }
		'copy' { copy_address(id) }
		'bookmark' { toggle_bookmark(id) }
		'group' { group_tab(id) }
		'ungroup' { ungroup_tab(id) }
		'translate' { translate_tab(id) }
		'tile' { add_tile(id) }
		'beside' { merge_tabs(id, active_id()) }
		'apart' { take_out(id) }
		'inspect' { inspect(id) }
		'others' { close_others(id) }
		else { close_tab(id) }
	}
}

// The tab keys act on: the one in front, which in a split is the page in use.
fn active_id() u64 {
	return cur().active
}

fn view_of(id u64) voidptr {
	t := tab(id) or { return unsafe { nil } }
	return t.view
}

// The tab's page, made now if it has none (a restored or sleeping tab).
fn ensure_view(id u64) voidptr {
	mut t := tab(id) or { return unsafe { nil } }
	if t.view != unsafe { nil } {
		if t.died {
			revive(id)
		}
		return t.view
	}
	// The app's own pages have no web page: nothing can script them.
	if own_url(t.url) {
		return unsafe { nil }
	}
	if low_memory() {
		sleep_oldest(id)
	}
	v := make_view(id, t.private, unsafe { nil })
	t.view = v
	C.gtk_stack_add_named(app.stack, v, cs('t${id}'))
	C.gtk_widget_show(v)
	if t.url != '' {
		page_open(v, t.url)
	}
	return v
}

// The page goes for good: out of the float window if it was there, then destroyed.
fn drop_view(mut t Tab) {
	if t.view == unsafe { nil } {
		return
	}
	if app.floating == t.id {
		C.gtk_widget_destroy(app.float_win)
		app.floating = 0
		app.float_win = unsafe { nil }
	}
	app.held = app.held.filter(it.view != t.view)
	C.gtk_widget_destroy(t.view)
	C.g_object_unref(t.view)
	t.view = unsafe { nil }
}

fn set_icon(id u64, p voidptr) {
	mut t := tab(id) or {
		if p != unsafe { nil } {
			C.g_object_unref(p)
		}
		return
	}
	if t.icon != unsafe { nil } {
		C.g_object_unref(t.icon)
	}
	t.icon = p
}

fn space_of(id u64) int {
	for i, s in app.spaces {
		if s.tabs.any(it.id == id) {
			return i
		}
	}
	return -1
}

fn show_tab(id u64) {
	si := space_of(id)
	if si < 0 {
		return
	}
	// Choosing another tab puts the peek away.
	if app.peek != unsafe { nil } && (si != app.space || id != app.spaces[si].active) {
		close_peek()
	}
	prev_id := cur().active
	if id != prev_id && app.vtype.serial != 0 {
		virtual_type_cancel(true)
	}
	was_blank := (tab(prev_id) or { &Tab{} }).url == ''
	// What was looked for is on the page left behind.
	if id != prev_id {
		close_find()
	}
	// A tab is last used when it is left, not when it was opened (a second less, so the one now in front is first).
	if id != prev_id {
		if mut left := tab(prev_id) {
			left.used = if left.used > now() - 1 { left.used } else { now() - 1 }
		}
	}
	app.space = si
	mut s := app.spaces[si]
	s.active = id
	in_split := s.split_at(id) >= 0
	mut t := tab(id) or { return }
	// Brought to the front by the person (a click, a key), not by the agent: theirs from now on.
	if t.agent_owned && !app.mcp_navigating {
		t.human_took_over = true
	}
	t.used = now()
	// The field a blank tab was showing doesn't follow to a tab with a page.
	if t.url != '' && app.mode == .address && (entry_text(app.entry) == '' || was_blank) {
		C.gtk_widget_hide(app.field)
	}
	if in_split {
		show_split(s.shown())
	} else if own_url(t.url) {
		unsplit_stage()
		own_show(t.url)
	} else if t.url == '' {
		unsplit_stage()
		C.gtk_stack_set_visible_child_name(app.stack, c'blank')
		paint_tiles()
	} else {
		v := ensure_view(id)
		if v != unsafe { nil } {
			unsplit_stage()
			C.gtk_stack_set_visible_child(app.stack, v)
			if !visible(app.field) {
				C.gtk_widget_grab_focus(v)
			}
		}
	}
	if t.url == '' {
		field_open(.address)
	} else {
		sync_split_blank_prompts()
	}
	C.gtk_window_set_title(app.window, cs('${t.name()} — Jñānadvāra'))
	if app.passkey != unsafe { nil } {
		passkey_soon()
	}
	// Behind the sidebar follows the front tab, so the background is looked at every time.
	paint_wall()
	if app.ai_dock_open {
		ai_update_site_label()
	}
	render()
	save_soon()
	ext_broadcast('tabs.onActivated', json2.Any([json2.Any({
		'tabId':    json2.Any(i64(id))
		'windowId': 1
	})]))
}

// A new tab at the end of the list (or after `after`, for a link the page opened).
fn new_tab(url string, private bool, after u64) u64 {
	id := app.next
	app.next++
	// A new tab is never made at an own page's address: open_own() makes it one.
	mut t := blank_tab(id, if own_url(url) { '' } else { url }, '', false, private)
	t.group = joining(after, private)
	insert_after(t, after)
	return id
}

// A tab opened from a grouped tab goes in its group, as Chrome's do.
fn joining(after u64, private bool) int {
	a := tab(after) or { return 0 }
	return if private || a.private { 0 } else { a.group }
}

// After `after`, in its space; else at the end of this space.
fn insert_after(t &Tab, after u64) {
	si := space_of(after)
	mut s := if si >= 0 { app.spaces[si] } else { cur() }
	at := index_of(s, after)
	if after != 0 && at >= 0 {
		s.tabs.insert(at + 1, t)
	} else {
		s.tabs << t
	}
}

fn new_tab_and_field(private bool) {
	id := new_tab('', private, 0)
	show_tab(id)
	field_open(.address)
}

fn load_tab(id u64, url string) {
	mut t := tab(id) or { return }
	if !may_load(t.url, url) {
		return
	}
	t.url = url
	if id == active_id() {
		C.gtk_widget_hide(app.field)
	}
	if t.view != unsafe { nil } {
		page_open(t.view, url)
	} else {
		ensure_view(id)
	}
	show_tab(id)
}

fn close_tab(id u64) {
	si := space_of(id)
	if si < 0 {
		return
	}
	mut s := app.spaces[si]
	ids := order_of(s)
	at := ids.index(id)
	// Another page of its split comes to the front, if it has one.
	beside := s.split_at(id)
	if s.active == id && beside >= 0 {
		s.active = s.splits[beside].filter(it != id)[0]
	}
	i := s.tabs.map(it.id).index(id)
	if app.vtype.serial != 0 && app.vtype.tab == id {
		virtual_type_cancel(false)
	}
	passkey_gone(id)
	mut t := s.tabs[i]
	s.tabs.delete(i)
	normalize(mut s)
	mut next := s.active
	if s.active == id {
		next = if at + 1 < ids.len {
			ids[at + 1]
		} else if at > 0 {
			ids[at - 1]
		} else {
			u64(0)
		}
	}
	remember_closed(mut app.closed, t.url, t.title, t.private)
	drop_view(mut t)
	if t.icon != unsafe { nil } {
		C.g_object_unref(t.icon)
	}
	ext_broadcast('tabs.onRemoved', json2.Any([json2.Any(i64(id)), json2.Any({
		'windowId':        json2.Any(1)
		'isWindowClosing': false
	})]))
	if next != 0 {
		show_tab(next)
	} else {
		new_tab_and_field(false)
	}
}

fn close_others(keep u64) {
	for id in cur().tabs.filter(it.id != keep && !it.pinned).map(it.id) {
		close_tab(id)
	}
	show_tab(keep)
}

fn reopen() {
	if app.closed.len == 0 {
		return
	}
	last := app.closed.pop()
	if own_url(last.url) {
		open_own(last.url)
		return
	}
	id := new_tab(last.url, false, 0)
	mut t := tab(id) or { return }
	t.title = last.title
	show_tab(id)
}

fn duplicate(id u64) {
	t := tab(id) or { return }
	show_tab(new_tab(t.url, t.private, id))
}

fn toggle_pin(id u64) {
	mut t := tab(id) or { return }
	if !t.private {
		t.pinned = !t.pinned
	}
	si := space_of(id)
	if si >= 0 {
		mut s := app.spaces[si]
		normalize(mut s)
	}
	render()
	save_soon()
}

fn copy_address(id u64) {
	t := tab(id) or { return }
	if t.url != '' {
		C.gtk_clipboard_set_text(clipboard(), cs(t.url), -1)
		show_note('Address copied')
	}
}

fn paste_and_go() {
	C.gtk_clipboard_request_text(clipboard(), on_paste, unsafe { nil })
}

fn on_paste(_ voidptr, text &char, _ voidptr) {
	url := place_for(vstr(text), tmpl(), app.settings.keywords) or { return }
	load_tab(loadable(active_id()), url)
}

// Ctrl+Shift+[ / ] and Ctrl+Tab: along the row, wrapping.
fn step(by int) {
	ids := order()
	if ids.len == 0 {
		return
	}
	i := if ids.index(cur().active) < 0 { 0 } else { ids.index(cur().active) }
	n := ids.len
	show_tab(ids[((i + by) % n + n) % n])
}

fn jump(n int) {
	ids := order()
	if n == 9 && ids.len > 0 {
		show_tab(ids.last())
	} else if n - 1 < ids.len {
		show_tab(ids[n - 1])
	}
}

// One line at the bottom; with `yes`, a button that saves the pending sign-in.
fn show_offer(text string, yes string) {
	C.gtk_label_set_text(app.offer_label, cs(tr(text)))
	app.offering = yes != ''
	if app.offering {
		C.gtk_button_set_label(app.offer_yes, cs(tr(yes)))
	}
	reveal(app.offer)
	if !app.offering {
		C.gtk_widget_hide(app.offer_yes)
	}
}

// A note that goes by itself, unless something newer took its place.
fn show_note(text string) {
	show_offer(text, '')
	app.note_serial++
	C.g_timeout_add(1800, on_note_done, voidptr(app.note_serial))
}

// A non-blocking offer that fades on its own after `ms` milliseconds.
fn show_offer_for(text string, yes string, ms u32) {
	show_offer(text, yes)
	app.note_serial++
	C.g_timeout_add(ms, on_offer_fade, voidptr(app.note_serial))
}

fn on_offer_fade(serial voidptr) int {
	if uint(serial) == app.note_serial {
		hide_offer()
	}
	return 0
}

fn on_note_done(serial voidptr) int {
	if uint(serial) == app.note_serial && !app.offering {
		hide_offer()
	}
	return 0
}

fn hide_offer() {
	C.gtk_widget_hide(app.offer)
	app.offering = false
	app.offer_do = unsafe { nil }
}

fn on_offer_no(_ voidptr, _ voidptr) {
	hide_offer()
}

fn on_offer_yes(_ voidptr, _ voidptr) {
	act := app.offer_do
	hide_offer()
	if act != unsafe { nil } {
		act()
	}
}

fn switch_space(n int) {
	if n >= app.spaces.len {
		if n != app.spaces.len || n >= 9 {
			return
		}
		id := app.next
		app.next++
		app.spaces << &Space{
			name:   fill('Space {n}', {'n': (n + 1).str()})
			tabs:   [blank_tab(id, '', '', false, false)]
			active: id
		}
	}
	app.space = n
	show_tab(cur().active)
	show_note(cur().name)
}
