// The app testing itself (../antarjala/src/selftest.rs, the same scripts): SEARCH_TEST=<script>
// plays a script of steps through the same functions the keys, the field and Settings call,
// checks what came of each, and writes PASS / FAIL lines to <SEARCH_HOME>/test-report.txt (and
// stdout), then quits. Nothing happens unless the variable is set.
//
// A step per line; `#` starts a comment.
//   go <typed>                 type into the address field and press Return
//   key <Cmd>                  a command, as its key does it (NewTab, Close, Back, Reload, Split…)
//   wait <ms>                  let pages load or settle
//   set <setting> <json>       change a setting as Settings does (then settings_changed)
//   settings                   open Settings as a tab
//   section <id>               show a Settings section
//   find <words>               find on the page
//   resize <w> <h>             the window's size
//   put <part> => <text>       fill a box of the Passwords form
//   ago <seconds>              a revealed login as if that much of its time had gone
//   store add                  press the store bar's Add to Jñānadvāra (on an extension's store page)
//   mark <name>                print MARK <name> and hold 3 s, for an outside screenshot
//   expect url|title|tabs|field|active|split|saved|ext|storebar <want>
//   expect says <part> => <text>  what a label or a box holds (empty: nothing in it)
//   expect read <0..1>         how far the tab in front is read, within 0.1
//
// After go and key Back/Forward/Reload it waits for the page's load to finish (up to 15 s).
//   js <expression> => <text>  the page's answer to <expression> contains <text>
//   endpage                    the page's process ends, as when the system takes it (Linux)
//   lowmemory                  as when memory runs low: the tab left longest ago sleeps
//   expect awake <n>           n tabs have their page
//   quit                       end (the report is written as steps run)
//
// Real input: events made as the system makes them and put on the display's queue (search.h),
// so GTK's own hit-testing, hover, drag and drop and key handling run. <part> is any piece of
// the name a widget was given (`name`, as view.rs `probe`): newtab, door, ext-door, field,
// store-add, find-setting, "row <address> <title>", "close …", "pin …", "section <id>",
// "switch <id>", "choice <id> <label>", "picture <id> <label>". The last one shown wins.
//   click <part> / dblclick <part> / rclick <part> / hover <part>
//   drag <part> -> <part>      press on one, move in steps, release on the other
//   type <text>                each character as its key
//   press <keys>               one combo: enter, escape, mod-t (mod is Ctrl), mod-shift-t…
//   expect part <part> | setting <key> <json> | order <a> <b>
module main

import os
import json2
import math

struct SelfTest {
mut:
	steps  []string
	next   int
	report string
	passed int
	failed int
	asked  string // the js step waiting for its answer
	waited int
	tab    u64 // the tab whose load is waited for, and its loads before
	loads  u32
	tries  int
	queue  []Input // pointer and key events, one every 40 ms
	drag   string  // the part a drag is going to
	merge  bool    // onto its middle, to merge with it, not its top edge
	from_x int
	from_y int
}

// One event of real input: kind 0 moves, 1 presses, 2 releases, 3 double-presses (search.h),
// 4 is a key.
struct Input {
	kind   int
	button int
	x      int
	y      int
	state  u32
	keyval u32
}

// Starts the script named by SEARCH_TEST, if any, once the window is up.
fn selftest_start() {
	path := os.getenv('SEARCH_TEST')
	if path == '' {
		return
	}
	text := os.read_file(path) or {
		eprintln("SEARCH_TEST: can't read ${path}")
		return
	}
	report := os.join_path(home(), 'test-report.txt')
	os.write_file(report, 'Jñānadvāra self-test on linux (${os.uname().machine})\n') or {}
	app.test = &SelfTest{
		steps:  text.split_into_lines().map(it.all_before('#').trim_space()).filter(it != '')
		report: report
	}
	C.g_timeout_add(1500, on_test_step, unsafe { nil })
}

fn test_log(line string) {
	println(line)
	mut f := os.open_append(app.test.report) or { return }
	f.writeln(line) or {}
	f.close()
}

fn judge(step string, ok bool, detail string) {
	if ok {
		app.test.passed++
	} else {
		app.test.failed++
	}
	test_log('${if ok { 'PASS' } else { 'FAIL' }} ${step}${if ok || detail == '' {
		''
	} else {
		'  — ${detail}'
	}}')
}

// A command as its key does it, by its name in keys.rs's Cmd.
fn run_cmd(name string) bool {
	id := active_id()
	match name {
		'Address' { field_open(.address) }
		'Switcher' { field_open(.tabs) }
		'NewTab' { new_tab_and_field(false) }
		'NewPrivate' { new_tab_and_field(true) }
		'Close' { close_tab(id) }
		'Reopen' { reopen() }
		'Back' { go_back() }
		'Forward' { go_forward() }
		'PrevTab' { step(-1) }
		'NextTab' { step(1) }
		'Bookmark' { toggle_bookmark(id) }
		'Read' { read_mode() }
		'Find' { open_find() }
		'Duplicate' { duplicate(id) }
		'History' { open_panel('history') }
		'Bookmarks' { open_panel('bookmarks') }
		'Downloads' { open_panel('downloads') }
		'Passwords' { open_panel('passwords') }
		'Settings' { open_settings() }
		'Reload' { reload_active() }
		'ZoomIn' { zoom(0.1) }
		'ZoomOut' { zoom(-0.1) }
		'ZoomReset' {
			if view_of(id) != unsafe { nil } {
				C.webkit_web_view_set_zoom_level(view_of(id), 1.0)
			}
		}
		'Split' { split_view() }
		'Fold' { toggle_fold() }
		'Layout' { toggle_layout() }
		'Escape' { escape() }
		else { return false }
	}
	return true
}

// A setting as settings.json names it, given as JSON.
fn set_by_json(key string, value string) ! {
	mut all := json2.decode[json2.Any](json2.encode(app.settings))!.as_map()
	if key !in all {
		return error('unknown setting or bad value')
	}
	all[key] = json2.decode[json2.Any](value) or { return error('unknown setting or bad value') }
	app.settings = json2.decode[Settings](json2.Any(all).json_str())!
}

fn on_test_step(_ voidptr) int {
	test_step()
	return 0
}

fn later(ms int) {
	C.g_timeout_add(u32(ms), on_test_step, unsafe { nil })
}

// Runs the next step, then schedules the one after.
fn test_step() {
	mut t := app.test
	if t.next >= t.steps.len {
		test_finish()
		return
	}
	// Input put on the display's queue is handled when the main loop gets to it, which a page
	// starting up can hold back: the next step waits for it, as a person waits to see it land.
	if t.queue.len > 0 || C.gdk_events_pending() != 0 {
		later(100)
		return
	}
	line := t.steps[t.next]
	t.next++
	verb := line.all_before(' ')
	rest := if line.contains(' ') { line.all_after(' ').trim_space() } else { '' }
	mut pause := 400
	id := active_id()
	mut wait_load := false
	loads_before := (tab(id) or { &Tab{} }).loads
	match verb {
		'go' {
			field_open(.address)
			app.quiet = true
			C.gtk_entry_set_text(app.entry, cs(rest))
			app.quiet = false
			app.typed = rest
			field_go()
			wait_load = true
		}
		// A file of another manager's logins, as its window would give it.
		'import' {
			bring_read(rest)
		}
		'marksin' {
			marks_read(rest)
		}
		// savein <folder>: chosen in Settings, as its window would answer. saveas <path|cancel>: where the next ones go.
		'savein' {
			os.mkdir_all(rest) or {}
			downloads_to(rest)
		}
		'saveas' {
			app.save_answer = rest
		}
		'drop' {
			os.rmdir(rest) or {}
			settings_soon()
		}
		'marksout', 'loginsout' {
			file_out(verb == 'loginsout', rest)
		}
		'key' {
			wait_load = rest in ['Back', 'Forward', 'Reload']
			if !run_cmd(rest) {
				judge(line, false, 'no such command')
			}
		}
		'wait' {
			pause = if rest.is_int() { rest.int() } else { 1000 }
		}
		'set' {
			set_by_json(rest.all_before(' '), if rest.contains(' ') {
				rest.all_after(' ')
			} else {
				'null'
			}) or { judge(line, false, err.msg()) }
			settings_changed()
			settings_soon()
		}
		'settings' {
			open_settings()
		}
		// The app fails, as a bug of its own or of the web engine's would have it.
		'crash' {
			if rest == 'native' {
				unsafe {
					*(&int(1)) = 1
				}
			}
			panic('asked to')
		}
		// What the sign-in script would say from its own world (a test can't make the real click it needs).
		'vault' {
			vault_message(id, rest)
		}
		// The tab in front is an agent's, as if it had opened it.
		'agent' {
			if mut mine := tab(id) {
				mine.agent_owned = true
				mine.human_took_over = false
			}
		}
		// pageclick <x> <y>: a real click at that point of the page in front, in its own pixels.
		'pageclick' {
			at := rest.fields().map(it.f64())
			v := view_of(id)
			judge(line, at.len == 2 && v != unsafe { nil } && C.search_press_page(v, at[0], at[1]) == 1, 'no page to click')
			pause = 1200
		}
		// A key for the page itself: `pagekey Down`, `pagekey Return`.
		'pagekey' {
			v := view_of(id)
			judge(line, v != unsafe { nil } && C.search_press_key(v, cs(rest.trim_space())) == 1, 'no such key, or no page')
		}
		// As a click on an extension's button: its popup opens.
		'popup' {
			ext_click(rest.trim_space())
		}
		// Presses the offer's button (Save, Update, Unlock).
		'accept' {
			if app.offering && app.offer_do != unsafe { nil } {
				on_offer_yes(unsafe { nil }, unsafe { nil })
			} else {
				judge(line, false, 'no offer to accept')
			}
		}
		'section' {
			show_section(rest)
		}
		'find' {
			open_find()
			C.gtk_entry_set_text(app.find_entry, cs(rest))
			pause = 1200
		}
		'store' {
			if ext := store_page((tab(id) or { &Tab{} }).url) {
				ext_add_store(ext)
				pause = 1000
			} else {
				judge(line, false, "not an extension's store page")
			}
		}
		'resize' {
			C.gtk_window_resize(app.window, rest.all_before(' ').int(), rest.all_after(' ').int())
			pause = 1000
		}
		'put' {
			w := C.search_named(app.window, cs(rest.all_before('=>').trim_space()))
			if w == unsafe { nil } {
				judge(line, false, 'nothing shown as that')
			} else {
				put_text(w, rest.all_after('=>').trim_space())
			}
		}
		'ago' {
			app.pw.until -= u64(rest.int())
			pause = 1500
		}
		'mark' {
			test_log('MARK ${rest}')
			pause = 3000
		}
		'expect' {
			test_expect(line, rest.all_before(' '), if rest.contains(' ') {
				rest.all_after(' ')
			} else {
				''
			}, id)
		}
		'js' {
			v := view_of(id)
			if v == unsafe { nil } {
				judge(line, false, 'got no answer')
			} else {
				// The answer, awaited if it is a promise, waits in the page to be read back.
				expr := line.all_after(' ').all_before('=>').trim_space()
				run_js(v, '(function(){ window.__searchTest = null; var post = function(v){ window.__searchTest = String(v) }; try { Promise.resolve((function(){ return ${expr}; })()).then(post, function(e){ post("error: " + e) }) } catch (e) { post("error: " + e) } })()',
					then_nothing, 0)
				t.asked = line
				t.waited = 0
				C.g_timeout_add(200, on_test_ask, unsafe { nil })
				return
			}
		}
		'click', 'dblclick', 'rclick', 'hover' {
			mut x, mut y := 0, 0
			if C.search_part(app.window, cs(rest), &x, &y) == 0 {
				judge(line, false, 'nothing shown as "${rest}"')
			} else {
				button := if verb == 'rclick' { 3 } else { 1 }
				t.queue << Input{
					x: x
					y: y
				}
				if verb != 'hover' {
					t.queue << Input{1, button, x, y, 0, 0}
					t.queue << Input{2, button, x, y, button_mask(button), 0}
				}
				if verb == 'dblclick' {
					t.queue << Input{3, button, x, y, 0, 0}
					t.queue << Input{2, button, x, y, button_mask(button), 0}
				}
				pause = 700
			}
		}
		'drag', 'merge' {
			from, to := rest.all_before('->').trim_space(), rest.all_after('->').trim_space()
			mut x, mut y, mut x2, mut y2 := 0, 0, 0, 0
			if !part_at(from, &x, &y) || !part_at(to, &x2, &y2) {
				judge(line, false, 'nothing shown as "${from}" or "${to}"')
			} else {
				// Press and move a little to start the drag; where the target is is read once
				// the drag has begun (the pins' place shows), as a person would aim.
				mask := button_mask(1)
				t.queue << Input{
					x: x
					y: y
				}
				t.queue << Input{1, 1, x, y, 0, 0}
				// Past the desktop's drag threshold (GTK's 8 px, KDE's 10 and more when scaled).
				for i in 1 .. 5 {
					t.queue << Input{0, 0, x, y - 6 * i, mask, 0}
				}
				t.drag, t.from_x, t.from_y = to, x, y - 24
				t.merge = verb == 'merge'
				C.g_timeout_add(500, on_test_drag, unsafe { nil })
				pause = 1500
			}
		}
		'type', 'press' {
			mut bad := ''
			if verb == 'type' {
				for c in rest.runes() {
					kv := C.gdk_unicode_to_keyval(u32(c))
					t.queue << Input{
						kind:   4
						keyval: kv
						state:  if c.str() != c.str().to_lower() {
							u32(C.GDK_SHIFT_MASK)
						} else {
							0
						}
					}
				}
			} else {
				kv, state := key_of(rest)
				if kv == 0 {
					bad = rest
				}
				t.queue << Input{
					kind:   4
					keyval: kv
					state:  state
				}
			}
			if bad != '' {
				t.queue.clear()
				judge(line, false, "can't read the key ${bad}")
			} else {
				pause = 400 + 40 * t.queue.len
				// Return in the field opens a page: wait for it as `go` does.
				wait_load = verb == 'press' && rest == 'enter'
			}
		}
		// The page's process ended, as when the system takes it; and memory running low.
		'endpage' {
			v := view_of(id)
			if v != unsafe { nil } {
				C.webkit_web_view_terminate_web_process(v)
			}
			pause = 2500
		}
		'lowmemory' {
			sleep_oldest(0)
		}
		'quit' {
			test_finish()
			return
		}
		else {
			judge(line, false, 'unknown step')
		}
	}
	if t.queue.len > 0 {
		C.g_timeout_add(40, on_test_input, unsafe { nil })
	}
	// A page of the app's own loads nothing.
	if wait_load && !is_own(active_id()) {
		t.tab = active_id()
		t.loads = loads_before
		t.tries = 60
		C.g_timeout_add(250, on_test_load, unsafe { nil })
		return
	}
	later(pause)
}

// Every 250 ms until the tab has finished one more load, or 15 s are up.
fn on_test_load(_ voidptr) int {
	mut t := app.test
	done := (tab(t.tab) or { &Tab{ loads: t.loads + 1 } }).loads > t.loads
	if done || t.tries <= 0 {
		later(300)
		return 0
	}
	t.tries--
	return 1
}

fn on_test_ask(_ voidptr) int {
	v := view_of(active_id())
	if v == unsafe { nil } {
		test_answer('')
	} else {
		run_js(v, "window.__searchTest == null ? '\u0001' : window.__searchTest", then_test,
			0)
	}
	return 0
}

// The page's answer to a js step ('\x01' while it is still coming), judged within 8 s.
fn test_answer(answer string) {
	mut t := app.test
	if t == unsafe { nil } || t.asked == '' {
		return
	}
	if answer == '\x01' && t.waited < 8000 {
		t.waited += 200
		C.g_timeout_add(200, on_test_ask, unsafe { nil })
		return
	}
	line := t.asked
	t.asked = ''
	got := if answer == '\x01' || answer == '' { '' } else { answer }
	want := line.all_after('=>').trim_space()
	judge(line, got != '' && got.contains(want), 'got ${if got == '' { 'no answer' } else { got }}')
	test_step()
}

fn test_expect(line string, what string, want string, id u64) {
	t := tab(id) or { &Tab{} }
	s := cur()
	mut ok := false
	mut got := ''
	match what {
		'url' {
			ok, got = t.url.contains(want), t.url
		}
		'title' {
			ok, got = t.title.to_lower().contains(want.to_lower()), t.title
		}
		'tabs' {
			ok, got = s.tabs.len.str() == want, s.tabs.len.str()
		}
		'file' {
			ok = os.is_file(want)
		}
		'nofile' {
			ok = !os.exists(want)
		}
		'listed' {
			ok, got = app.downloads.len.str() == want, app.downloads.len.str()
		}
		// How many tabs have their page.
		'awake' {
			mut n := 0
			for sp in app.spaces {
				n += sp.tabs.filter(it.view != unsafe { nil }).len
			}
			ok, got = n.str() == want, n.str()
		}
		'field' {
			got = if visible(app.field) { 'open' } else { 'closed' }
			ok = got == want
		}
		'active' {
			ok, got = t.url == settings_url, t.url
		}
		'split' {
			n := s.shown().len
			got = if n < 2 { '0' } else { n.str() }
			ok = got == want || (want == 'on' && n > 1) || (want == 'off' && n < 2)
		}
		// Where a split's lines are, as parts of the whole.
		'lines' {
			side := C.gtk_widget_get_parent(app.quarters[1] or { unsafe { nil } })
			x := f64(C.gtk_paned_get_position(app.split_paned)) / C.gtk_widget_get_allocated_width(app.split_paned)
			y := f64(C.gtk_paned_get_position(side)) / C.gtk_widget_get_allocated_height(side)
			got = '${x:.2f} ${y:.2f}'
			wants := want.fields().map(it.f64())
			ok = wants.len == 2 && math.abs(x - wants[0]) < 0.06 && math.abs(y - wants[1]) < 0.06
		}
		'inspector' {
			v := view_of(active_id())
			open := v != unsafe { nil } && C.webkit_web_inspector_get_web_view(C.webkit_web_view_get_inspector(v)) != unsafe { nil }
			got = if open { 'open' } else { 'closed' }
			ok = got == want
		}
		'ext' {
			ok = app.exts.any(it.info.id == want && it.info.enabled)
			got = app.exts.map(it.info.name).join(', ')
		}
		'noext' {
			ok = !app.exts.any(it.info.id == want)
			got = want
		}
		'read' {
			r := t.read
			ok = want != '' && math.abs(r - want.f32()) <= 0.1
			got = '${r:.2f}'
		}
		'storebar' {
			got = if store_page(t.url) != none { 'on' } else { 'off' }
			ok = got == want
		}
		'part' {
			mut x, mut y := 0, 0
			ok = C.search_part(app.window, cs(want), &x, &y) != 0
		}
		'says' {
			w := C.search_named(app.window, cs(want.all_before('=>').trim_space()))
			said := want.all_after('=>').trim_space()
			got = if w == unsafe { nil } { 'nothing shown' } else { text_of(w) }
			ok = w != unsafe { nil } && if said == '' { got == '' } else { got.contains(said) }
		}
		'nopart' {
			mut x, mut y := 0, 0
			ok = C.search_part(app.window, cs(want), &x, &y) == 0
		}
		'setting' {
			key, value := want.all_before(' '), if want.contains(' ') {
				want.all_after(' ')
			} else {
				'null'
			}
			all := json2.decode[json2.Any](json2.encode(app.settings)) or { json2.Any('') }.as_map()
			now := (all[key] or { json2.null }).json_str()
			got = now
			ok = now == (json2.decode[json2.Any](value) or { json2.Any('\x01') }).json_str()
		}
		'order' {
			a, b := want.all_before(' '), want.all_after(' ')
			mut i, mut j := -1, -1
			for n, tb in s.tabs {
				if i < 0 && tb.url.contains(a) {
					i = n
				}
				if j < 0 && tb.url.contains(b) {
					j = n
				}
			}
			ok, got = i >= 0 && j >= 0 && i < j, '${i} ${j}'
		}
		'nooffer' {
			got = if visible(app.offer) { vstr(C.gtk_label_get_text(app.offer_label)) } else { '' }
			ok = got == ''
		}
		'offer' {
			got = if visible(app.offer) { vstr(C.gtk_label_get_text(app.offer_label)) } else { '' }
			ok = got.contains(want)
		}
		'passkey' {
			// What the passkey card says.
			got = if app.passkey == unsafe { nil } { '' } else { '${app.passkey.text} ${app.passkey.say}' }
			ok = got.contains(want)
		}
		'saved' {
			save_now()
			saved := read_file('session.json')
			ok, got = saved.contains(want), '${saved.len} bytes'
		}
		else {
			got = 'unknown expectation'
		}
	}
	ids := s.tabs.map('${if it.id == id { '*' } else { '' }}${it.id}:${if it.url == '' {
		'blank'
	} else {
		it.url
	}}')
	judge(line, ok, 'got ${got} (tabs ${ids.join(' ')})')
}

fn button_mask(button int) u32 {
	return if button == 3 { u32(C.GDK_BUTTON3_MASK) } else { u32(C.GDK_BUTTON1_MASK) }
}

// A combo as `press` writes it, like mod-shift-t: its key and the modifiers held.
fn key_of(combo string) (u32, u32) {
	parts := combo.split('-')
	mut state := u32(0)
	for m in parts[..parts.len - 1] {
		state |= match m {
			'mod', 'ctrl' { u32(C.GDK_CONTROL_MASK) }
			'shift' { u32(C.GDK_SHIFT_MASK) }
			'alt' { u32(C.GDK_MOD1_MASK) }
			else { return 0, 0 }
		}
	}
	k := parts.last()
	mut kv := match k {
		'enter' { C.gdk_keyval_from_name(c'Return') }
		'escape' { C.gdk_keyval_from_name(c'Escape') }
		'space' { C.gdk_keyval_from_name(c'space') }
		else { u32(0) }
	}
	if kv == 0 && k.runes().len == 1 {
		// Shift gives the capital, as the keymap does.
		kv = C.gdk_unicode_to_keyval(u32(if state & u32(C.GDK_SHIFT_MASK) != 0 {
			k.to_upper().runes()[0]
		} else {
			k.runes()[0]
		}))
	}
	if kv == 0 {
		kv = C.gdk_keyval_from_name(cs(k.capitalize()))
	}
	return if kv == 0xffffff { u32(0) } else { kv }, state
}

// Delivers the next event of real input, each in a turn of its own as the system would, so GTK
// draws and answers (a drag's round trips) between them.
fn on_test_input(_ voidptr) int {
	mut t := app.test
	if t == unsafe { nil } || t.queue.len == 0 {
		return 0
	}
	e := t.queue[0]
	t.queue.delete(0)
	if e.kind == 4 {
		C.search_key(app.window, e.keyval, e.state)
	} else {
		C.search_pointer(app.window, e.kind, e.button, e.x, e.y, e.state)
	}
	return if t.queue.len > 0 { 1 } else { 0 }
}

// The rest of a drag, once it has begun: on to where the target is shown now, and let go.
fn on_test_drag(_ voidptr) int {
	mut t := app.test
	if t == unsafe { nil } {
		return 0
	}
	mut x, mut y := 0, 0
	mask := button_mask(1)
	if !part_at(t.drag, &x, &y) {
		x, y = t.from_x, t.from_y
		test_log('FAIL drag: "${t.drag}" went away during the drag')
		t.failed++
	} else if t.drag.starts_with('row ') && !t.merge {
		y -= 11
	}
	for i in 1 .. 9 {
		t.queue << Input{0, 0, t.from_x + (x - t.from_x) * i / 8, t.from_y + (y - t.from_y) * i / 8, mask, 0}
	}
	t.queue << Input{2, 1, x, y, mask, 0}
	C.g_timeout_add(40, on_test_input, unsafe { nil })
	return 0
}

// Where a part is on the screen. A split's lines are not widgets: found from where they stand.
fn part_at(name string, x &int, y &int) bool {
	if name !in ['split-x', 'split-y'] {
		return C.search_part(app.window, cs(name), x, y) != 0
	}
	if cur().shown().len < 2 || C.search_part(app.window, c'pane 1', x, y) == 0 {
		return false
	}
	p := app.quarters[1]
	unsafe {
		if name == 'split-x' {
			*x += C.gtk_widget_get_allocated_width(p) / 2 + 3
		} else {
			*y += C.gtk_widget_get_allocated_height(p) / 2 + 3
		}
	}
	return true
}

fn test_finish() {
	t := app.test
	test_log('DONE ${t.passed} passed, ${t.failed} failed')
	app.test = unsafe { nil }
	C.gtk_window_close(app.window)
}
