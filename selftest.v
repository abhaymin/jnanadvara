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
//   store add                  press the store bar's Add to Jñānadvāra (on an extension's store page)
//   mark <name>                print MARK <name> and hold 3 s, for an outside screenshot
//   expect url|title|tabs|field|active|split|saved|ext|storebar <want>
//   expect read <0..1>         how far the tab in front is read, within 0.1
//
// After go and key Back/Forward/Reload it waits for the page's load to finish (up to 15 s).
//   js <expression> => <text>  the page's answer to <expression> contains <text>
//   quit                       end (the report is written as steps run)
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
		'Downloads' { open_panel('downloads') }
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
		'quit' {
			test_finish()
			return
		}
		else {
			judge(line, false, 'unknown step')
		}
	}
	if wait_load {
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
		'field' {
			got = if visible(app.field) { 'open' } else { 'closed' }
			ok = got == want
		}
		'active' {
			ok, got = t.url == settings_url, t.url
		}
		'split' {
			got = if s.split_l != 0 { 'on' } else { 'off' }
			ok = got == want
		}
		'ext' {
			ok = app.exts.any(it.info.id == want && it.info.enabled)
			got = app.exts.map(it.info.name).join(', ')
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

fn test_finish() {
	t := app.test
	test_log('DONE ${t.passed} passed, ${t.failed} failed')
	app.test = unsafe { nil }
	C.gtk_window_close(app.window)
}
