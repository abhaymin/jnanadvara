// Single-instance Unix domain socket handoff for Jñānadvāra.
// Skipped when SEARCH_TEST is set so automated selftests remain isolated.
module main

import net.unix
import os
import time

struct IpcOpen {
	url string
}

fn ipc_sock_path() string {
	return os.join_path(home(), 'instance.sock')
}

fn ipc_try_handoff(urls []string) bool {
	if os.getenv('SEARCH_TEST') != '' {
		return false
	}
	path := ipc_sock_path()
	if !os.exists(path) {
		return false
	}
	mut conn := unix.connect_stream(path) or { return false }
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(2 * time.second)
	line := if urls.len == 0 { 'FOCUS\n' } else { urls.join('\n') + '\n' }
	conn.write_string(line) or { return false }
	mut buf := []u8{len: 16}
	n := conn.read(mut buf) or { return false }
	return n > 0 && buf[..n].bytestr().contains('OK')
}

fn ipc_start_server() {
	if os.getenv('SEARCH_TEST') != '' {
		return
	}
	path := ipc_sock_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
	mut listener := unix.listen_stream(path) or { return }
	os.chmod(path, 0o600) or {}
	spawn fn (mut l unix.StreamListener) {
		for {
			mut conn := l.accept() or { continue }
			mut buf := []u8{len: 4096}
			n := conn.read(mut buf) or {
				conn.close() or {}
				continue
			}
			text := buf[..n].bytestr().trim_space()
			for line in text.split_into_lines() {
				u := line.trim_space()
				if u != '' && u != 'FOCUS' {
					dup := C.g_strdup(cs(u))
					C.g_idle_add(on_ipc_open, voidptr(dup))
				}
			}
			C.g_idle_add(on_ipc_focus, unsafe { nil })
			conn.write_string('OK\n') or {}
			conn.close() or {}
		}
	}(mut listener)
}

fn on_ipc_focus(_ voidptr) int {
	if app.window != unsafe { nil } {
		C.gtk_window_present(app.window)
	}
	return 0
}

fn on_ipc_open(data voidptr) int {
	raw := unsafe { take(&char(data)) }
	if raw != '' {
		if url := place_for(raw, tmpl(), app.settings.keywords) {
			field_close()
			here := active_id()
			blank := (tab(here) or { &Tab{} }).url == ''
			load_tab(if blank { here } else { new_tab('', false, 0) }, url)
		}
	}
	return 0
}
