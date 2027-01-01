// Built-in MCP v2 server for Jñānadvāra: stdio JSON-RPC 2.0 bridge (`jnanadvara --mcp`)
// talking over a private Unix domain socket (mcp.sock, 0600) to the live GTK browser process.
// Background-first tabs keep the user's foreground tab and focus untouched.
// Secret firewall excludes private tabs, internal URLs, password/payment inputs, and file://.
module main

import crypto.hmac
import crypto.rand
import net
import net.http
import net.unix
import os
import time
import x.json2

const mcp_protocol_version = '2024-11-05'
const mcp_server_version = '0.4.6'

// What About says after the version: nothing for a release, which GitHub builds from a tag; for every other build that
// it is a trial, and the day it was made.
const trial = if $env('GITHUB_REF_TYPE') == 'tag' { '' } else { ' beta (' + @BUILD_DATE + ')' }
const mcp_max_download_bytes = i64(50 * 1024 * 1024)
const mcp_max_run_steps = 25
const mcp_idle_tab_secs = u64(15 * 60)

struct McpJob {
	req   string
	reply chan string
}

struct McpWaitState {
mut:
	tab_id        u64
	initial_loads u32
	text          string
	selector      string
	deadline_ms   i64
	checking      bool
	finished      bool
	done          fn (string) = unsafe { nil }
}

struct McpDownloadDone {
	url   string
	path  string
	ok    bool
	err   string
	reply chan string
}

struct McpRunState {
mut:
	steps       []json2.Any
	index       int
	last_tab_id u64
	deadline_ms i64
	results     []json2.Any
	done        fn (bool, string) = unsafe { nil }
}

fn mcp_sock_path() string {
	return os.join_path(home(), 'mcp.sock')
}

fn mcp_url_allowed(url string) bool {
	low := url.trim_space().to_lower()
	return low.starts_with('https://') || low.starts_with('http://')
}

fn mcp_tab_visible(private bool, url string) bool {
	if private {
		return false
	}
	low := url.trim_space().to_lower()
	return !low.starts_with('search://') && !low.starts_with('chrome-extension://')
		&& !low.starts_with('file://') && !low.starts_with('javascript:')
}

fn mcp_untrusted(content string) string {
	return '<untrusted_page_data>\n${content}\n</untrusted_page_data>'
}

fn mcp_json_rpc_error(id json2.Any, code int, msg string) string {
	return json2.encode({
		'jsonrpc': json2.Any('2.0')
		'id':      id
		'error':   json2.Any({
			'code':    json2.Any(code)
			'message': json2.Any(msg)
		})
	})
}

fn mcp_json_rpc_result(id json2.Any, result json2.Any) string {
	return json2.encode({
		'jsonrpc': json2.Any('2.0')
		'id':      id
		'result':  result
	})
}

fn mcp_tool_ok(id json2.Any, text string) string {
	return mcp_json_rpc_result(id, json2.Any({
		'content': json2.Any([
			json2.Any({
				'type': json2.Any('text')
				'text': json2.Any(text)
			}),
		])
	}))
}

fn mcp_tool_err(id json2.Any, text string) string {
	return mcp_json_rpc_result(id, json2.Any({
		'isError': json2.Any(true)
		'content': json2.Any([
			json2.Any({
				'type': json2.Any('text')
				'text': json2.Any(text)
			}),
		])
	}))
}

fn mcp_tools_list_json() string {
	return '{"tools":[' +
		'{"name":"browser_name_session","description":"Name this agent session so its background tabs group cleanly as <client>/<name> in the sidebar.","inputSchema":{"type":"object","properties":{"name":{"type":"string","description":"Short 2-3 word task label"},"client":{"type":"string","description":"Optional client label (claude, cursor, antigravity, etc.)"},"summary":{"type":"string","description":"Optional short summary"}},"required":["name"]}},' +
		'{"name":"browser_tabs_list","description":"List open non-private browser tabs with active, background, and ownership metadata (private tabs, Settings, and extensions excluded).","inputSchema":{"type":"object","properties":{}}},' +
		'{"name":"browser_tab_open","description":"Open an http(s) URL in a tab inside the agent session group. Defaults to background=true so the user focus is never disturbed.","inputSchema":{"type":"object","properties":{"url":{"type":"string"},"background":{"type":"boolean","default":true},"settle":{"type":"boolean","default":true},"timeout_ms":{"type":"integer","default":8000}},"required":["url"]}},' +
		'{"name":"browser_tab_navigate","description":"Navigate a non-private tab to an http(s) URL (defaults to background=true, settle=true). Refuses tabs the user took over unless force=true.","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"},"url":{"type":"string"},"background":{"type":"boolean","default":true},"settle":{"type":"boolean","default":true},"timeout_ms":{"type":"integer","default":8000},"force":{"type":"boolean","default":false}},"required":["tab_id","url"]}},' +
		'{"name":"browser_tab_close","description":"Close a non-private tab by id.","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"}},"required":["tab_id"]}},' +
		'{"name":"browser_snapshot","description":"Return a semantic accessibility tree with ref IDs (r1, r2, ...). Works in background tabs; password and payment fields are excluded.","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"}}}},' +
		'{"name":"browser_read","description":"Extract clean Markdown content from a tab (works in background tabs, tagged as untrusted page data).","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"},"max_chars":{"type":"integer","default":24000}}}},' +
		'{"name":"browser_grep","description":"Search visible text of a tab line-by-line (regex or substring) without returning the full page.","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"},"pattern":{"type":"string"},"ignore_case":{"type":"boolean","default":true},"max_matches":{"type":"integer","default":40}},"required":["pattern"]}},' +
		'{"name":"browser_wait","description":"Wait until expected text and/or a CSS selector appears inside a tab (bounded by timeout_ms).","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"},"text":{"type":"string"},"selector":{"type":"string"},"timeout_ms":{"type":"integer","default":8000}}}},' +
		'{"name":"browser_act","description":"Click, type, select, press, scroll, or batch-fill fields[] using ref IDs and return a settled DOM diff (requires mcp_allow_interact).","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"},"op":{"type":"string","enum":["click","type","select","press","scroll","batch"]},"ref":{"type":"string"},"value":{"type":"string"},"key":{"type":"string"},"fields":{"type":"array","items":{"type":"object","properties":{"ref":{"type":"string"},"op":{"type":"string"},"value":{"type":"string"}},"required":["ref"]}},"diff":{"type":"string","enum":["summary","full","none"],"default":"summary"},"force":{"type":"boolean","default":false}},"required":["op"]}},' +
		'{"name":"browser_page_text","description":"Read clean visible text of a non-private tab (tagged as untrusted page content).","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"}}}},' +
		'{"name":"browser_page_outline","description":"Return interactive elements with ref IDs (works in background tabs; password and payment inputs excluded).","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"}}}},' +
		'{"name":"browser_run","description":"Run a sequence of browser tool steps in one call (supports \\"$last_tab_id\\" in args.tab_id; hard-capped at 25 steps / timeout_ms).","inputSchema":{"type":"object","properties":{"steps":{"type":"array","items":{"type":"object","properties":{"tool":{"type":"string"},"args":{"type":"object"}},"required":["tool"]}},"timeout_ms":{"type":"integer","default":25000}},"required":["steps"]}},' +
		'{"name":"browser_download","description":"Download an http(s) URL into the browser Downloads folder (max 50 MB) and record it in Downloads.","inputSchema":{"type":"object","properties":{"url":{"type":"string"},"filename":{"type":"string"}},"required":["url"]}},' +
		'{"name":"browser_screenshot","description":"Capture a PNG of what a tab shows without the browser around it (works in background tabs; refuses private or protected tabs) and return its saved file path.","inputSchema":{"type":"object","properties":{"tab_id":{"type":"integer"}}}}' +
		']}'
}

// The version a program asks for, when this server speaks it.
fn mcp_protocol_for(req map[string]json2.Any) string {
	params := (req['params'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	asked := (params['protocolVersion'] or { json2.Any('') }).str()
	return if asked in ['2025-03-26', '2025-06-18'] { asked } else { mcp_protocol_version }
}

// Handles JSON-RPC methods that do not require the live browser window.
// Returns (forward_to_browser, immediate_response_json).
fn mcp_handle_local_rpc(line string) (bool, string) {
	req := json2.decode[json2.Any](line) or {
		return false, mcp_json_rpc_error(json2.null, -32700, 'Invalid JSON')
	}.as_map()
	id := req['id'] or { json2.null }
	method := (req['method'] or { json2.Any('') }).str()
	if method.starts_with('notifications/') {
		return false, ''
	}
	match method {
		'initialize' {
			return false, mcp_json_rpc_result(id, json2.Any({
				'protocolVersion': json2.Any(mcp_protocol_for(req))
				'capabilities':    json2.Any({
					'tools': json2.Any(map[string]json2.Any{})
				})
				'serverInfo':      json2.Any({
					'name':    json2.Any('jnanadvara')
					'version': json2.Any(mcp_server_version)
				})
			}))
		}
		'ping' {
			return false, mcp_json_rpc_result(id, json2.Any(map[string]json2.Any{}))
		}
		'tools/list' {
			tools := json2.decode[json2.Any](mcp_tools_list_json()) or {
				return false, mcp_json_rpc_error(id, -32603, 'Failed to build tools list')
			}
			return false, mcp_json_rpc_result(id, tools)
		}
		'tools/call' {
			return true, ''
		}
		else {
			return false, mcp_json_rpc_error(id, -32601, 'Method not found: ${method}')
		}
	}
}

fn mcp_forward_to_browser(line string) string {
	req := json2.decode[json2.Any](line) or {
		return mcp_json_rpc_error(json2.null, -32700, 'Invalid JSON')
	}.as_map()
	id := req['id'] or { json2.null }
	path := mcp_sock_path()
	if !os.exists(path) {
		return mcp_tool_err(id,
			'Jñānadvāra is not running or MCP is turned off. Open Jñānadvāra and enable MCP browser control in Settings › AI & Agent.')
	}
	mut conn := unix.connect_stream(path) or {
		return mcp_tool_err(id,
			'Could not reach Jñānadvāra MCP socket. Open Jñānadvāra and enable MCP browser control in Settings › AI & Agent.')
	}
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(35 * time.second)
	conn.write_string(line.trim_space() + '\n') or {
		return mcp_tool_err(id, 'Failed to send request to Jñānadvāra.')
	}
	mut out := []u8{}
	mut buf := []u8{len: 8192}
	for {
		n := conn.read(mut buf) or { break }
		if n <= 0 {
			break
		}
		out << buf[..n]
		if out.contains(u8(`\n`)) {
			break
		}
	}
	resp := out.bytestr().all_before('\n').trim_space()
	if resp == '' {
		return mcp_tool_err(id, 'Empty response from Jñānadvāra.')
	}
	return resp
}

// Stdio JSON-RPC 2.0 loop for `jnanadvara --mcp`.
fn mcp_run_stdio() {
	for {
		raw := os.get_raw_line()
		if raw.len == 0 {
			break
		}
		line := raw.trim_space()
		if line == '' {
			continue
		}
		forward, immediate := mcp_handle_local_rpc(line)
		resp := if forward { mcp_forward_to_browser(line) } else { immediate }
		if resp != '' {
			println(resp)
			flush_stdout()
		}
	}
}

// ---- live browser socket server ----

fn mcp_sync_server() {
	if app.settings.mcp_enabled {
		mcp_start_server()
	} else {
		mcp_stop_server()
	}
}

fn mcp_start_server() {
	if !app.settings.mcp_enabled {
		return
	}
	mcp_start_http()
	if app.mcp_running {
		return
	}
	path := mcp_sock_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
	mut listener := unix.listen_stream(path) or { return }
	os.chmod(path, 0o600) or {}
	app.mcp_running = true
	spawn fn (mut l unix.StreamListener) {
		for {
			mut conn := l.accept() or {
				if !app.mcp_running {
					break
				}
				continue
			}
			if !app.mcp_running {
				conn.close() or {}
				break
			}
			spawn mcp_handle_conn(mut conn)
		}
		l.close() or {}
	}(mut listener)
}

fn mcp_stop_server() {
	app.mcp_running = false
	path := mcp_sock_path()
	if os.exists(path) {
		os.rm(path) or {}
	}
	agent_bar_update()
}

fn mcp_handle_conn(mut conn unix.StreamConn) {
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(35 * time.second)
	mut data := []u8{}
	mut buf := []u8{len: 8192}
	for {
		n := conn.read(mut buf) or { break }
		if n <= 0 {
			break
		}
		data << buf[..n]
		if data.contains(u8(`\n`)) {
			break
		}
	}
	line := data.bytestr().all_before('\n').trim_space()
	if line == '' {
		return
	}
	conn.write_string(mcp_ask(line) + '\n') or {}
}

// One request, answered on the window's own thread.
fn mcp_ask(line string) string {
	job := &McpJob{
		req:   line
		reply: chan string{cap: 1}
	}
	C.g_idle_add(on_mcp_job, voidptr(job))
	return <-job.reply
}

// ---- the same server at an address on this computer ----

// The port and the key stay from one start to the next, so a program's settings keep working. Once open it
// stays open, and answers 503 while the switch is off.
fn mcp_start_http() {
	if app.mcp_port != 0 {
		return
	}
	file := os.join_path(home(), 'mcp.http')
	kept := (os.read_file(file) or { '' }).trim_space()
	mut key := kept.all_after(':')
	if key.len != 64 {
		key = (rand.bytes(32) or { return }).hex()
	}
	mut listener := net.listen_tcp(.ip, '127.0.0.1:${kept.all_before(':').int()}') or {
		net.listen_tcp(.ip, '127.0.0.1:0') or { return }
	}
	port := int((listener.addr() or { return }).port() or { return })
	line := '${port}:${key}'
	if line != kept {
		// Made private before the key is in it.
		mut f := os.open_file(file, 'w', 0o600) or { return }
		os.chmod(file, 0o600) or {
			f.close()
			return
		}
		f.write_string(line) or {
			f.close()
			return
		}
		f.close()
	}
	app.mcp_port = port
	app.mcp_key = key
	spawn fn (mut l net.TcpListener, port int, key string) {
		for {
			mut conn := l.accept() or { continue }
			spawn mcp_http_conn(mut conn, port, key)
		}
	}(mut listener, port, key)
}

fn mcp_http_conn(mut conn net.TcpConn, port int, key string) {
	defer {
		conn.close() or {}
	}
	conn.set_read_timeout(10 * time.second)
	mut data := []u8{}
	mut buf := []u8{len: 8192}
	mut at := -1
	for at < 0 {
		n := conn.read(mut buf) or { return }
		if n <= 0 || data.len > 16384 {
			return
		}
		data << buf[..n]
		at = data.bytestr().index('\r\n\r\n') or { -1 }
	}
	status, more, want := mcp_http_check(data[..at].bytestr(), port, key, app.settings.mcp_enabled)
	mut said, mut body := status, ''
	if status == '' {
		data = data[at + 4..].clone()
		for data.len < want {
			n := conn.read(mut buf) or { return }
			if n <= 0 {
				return
			}
			data << buf[..n]
		}
		req := json2.decode[json2.Any](data[..want].bytestr()) or { json2.null }
		if req !is map[string]json2.Any {
			said, body = '400 Bad Request', mcp_json_rpc_error(json2.null, -32700, 'Invalid JSON')
		} else if 'id' !in req.as_map() {
			said = '202 Accepted'
		} else {
			said, body = '200 OK', mcp_ask(req.json_str())
		}
	}
	conn.write_string('HTTP/1.1 ${said}\r\nContent-Type: application/json\r\nContent-Length: ${body.len}\r\nCache-Control: no-store\r\nConnection: close\r\n${more}\r\n${body}') or {}
	// What a refused request still had to say is read first: hung up on, the program would see the connection
	// break and not the answer.
	net.shutdown(conn.sock.handle, how: .write)
	conn.set_read_timeout(2 * time.second)
	for left := 8 * 1024 * 1024; left > 0; {
		n := conn.read(mut buf) or { break }
		if n <= 0 {
			break
		}
		left -= n
	}
}

// Whether a request may come in: what is refused, or '' and how long its body is.
fn mcp_http_check(head string, port int, key string, on bool) (string, string, int) {
	lines := head.split('\r\n')
	mut heads := map[string]string{}
	for l in lines[1..] {
		heads[l.all_before(':').trim_space().to_lower()] = l.all_after_first(':').trim_space()
	}
	// Only a web page sends an Origin, and only one that had its own name point here asks for another host.
	if 'origin' in heads || heads['host'] !in ['127.0.0.1:${port}', 'localhost:${port}'] {
		return '403 Forbidden', '', 0
	}
	if !hmac.equal(heads['authorization'].bytes(), 'Bearer ${key}'.bytes()) {
		return '401 Unauthorized', 'WWW-Authenticate: Bearer\r\n', 0
	}
	if !on {
		return '503 Service Unavailable', '', 0
	}
	words := lines[0].split(' ')
	if words.len < 2 || words[1] != '/mcp' {
		return '404 Not Found', '', 0
	}
	if words[0] != 'POST' {
		return '405 Method Not Allowed', 'Allow: POST\r\n', 0
	}
	long := heads['content-length']
	if long == '' || !long.contains_only('0123456789') {
		return '411 Length Required', '', 0
	}
	if long.len > 7 || long.int() > 4 * 1024 * 1024 {
		return '413 Content Too Large', '', 0
	}
	return '', '', long.int()
}

fn mcp_http_address() string {
	return 'http://127.0.0.1:${app.mcp_port}/mcp'
}

fn on_mcp_copy_address(_ voidptr, _ voidptr) {
	C.gtk_clipboard_set_text(clipboard(), cs(mcp_http_address()), -1)
	show_note(tr('Copied'))
}

fn on_mcp_copy_http_config(_ voidptr, _ voidptr) {
	snippet := '{\n  "mcpServers": {\n    "jnanadvara": {\n      "type": "http",\n      "url": "${mcp_http_address()}",\n      "headers": { "Authorization": "Bearer ${app.mcp_key}" }\n    }\n  }\n}'
	C.gtk_clipboard_set_text(clipboard(), cs(snippet), -1)
	show_note(tr('Copied'))
}

fn on_mcp_job(data voidptr) int {
	job := unsafe { &McpJob(data) }
	if !app.settings.mcp_enabled {
		req := json2.decode[json2.Any](job.req) or {
			job.reply <- mcp_json_rpc_error(json2.null, -32700, 'Invalid JSON')
			return 0
		}.as_map()
		id := req['id'] or { json2.null }
		job.reply <- mcp_tool_err(id, 'MCP browser control is turned off in Settings › AI & Agent.')
		return 0
	}
	forward, immediate := mcp_handle_local_rpc(job.req)
	if !forward {
		job.reply <- immediate
		return 0
	}
	req := json2.decode[json2.Any](job.req) or {
		job.reply <- mcp_json_rpc_error(json2.null, -32700, 'Invalid JSON')
		return 0
	}.as_map()
	id := req['id'] or { json2.null }
	params := (req['params'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	tool := (params['name'] or { json2.Any('') }).str()
	args := (params['arguments'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	reply := job.reply
	mcp_dispatch_tool(tool, args, fn [id, reply] (ok bool, text string) {
		reply <- if ok { mcp_tool_ok(id, text) } else { mcp_tool_err(id, text) }
	})
	return 0
}

// ---- session & agent banner ----

fn mcp_session_label() string {
	if app.mcp_session_name != '' && app.mcp_session_client != '' {
		return '${app.mcp_session_client}/${app.mcp_session_name}'
	}
	if app.mcp_session_name != '' {
		return app.mcp_session_name
	}
	return 'Agent'
}

fn mcp_ensure_group() int {
	label := mcp_session_label()
	mut s := cur()
	for g in s.groups {
		if g.name == label {
			return g.id
		}
	}
	gid := app.next_group
	app.next_group++
	s.groups << Group{
		id:        gid
		name:      label
		collapsed: false
		colour:    4 // calm steel-blue slot in group_colours
	}
	return gid
}

fn mcp_agent_tab_count() int {
	mut count := 0
	for s in app.spaces {
		for t in s.tabs {
			if t.agent_owned && !t.human_took_over {
				count++
			}
		}
	}
	return count
}

fn agent_bar_update() {
	if app.agent_bar == unsafe { nil } {
		return
	}
	count := mcp_agent_tab_count()
	recent := app.mcp_session_name != '' && app.mcp_last_active > 0
		&& (now() - app.mcp_last_active) < 600
	if count == 0 && !recent {
		C.gtk_widget_hide(app.agent_bar)
		return
	}
	C.gtk_label_set_text(app.agent_bar_label, cs(mcp_session_label()))
	sub := if count > 0 {
		fill('{n} background', {'n': '${count}'})
	} else {
		tr('Active')
	}
	C.gtk_label_set_text(app.agent_bar_sub, cs(sub))
	reveal(app.agent_bar)
}

fn on_agent_stop(_ voidptr, _ voidptr) {
	mut to_close := []u64{}
	for s in app.spaces {
		for t in s.tabs {
			if t.agent_owned && !t.human_took_over {
				to_close << t.id
			}
		}
	}
	for id in to_close {
		close_tab(id)
	}
	app.mcp_session_name = ''
	app.mcp_session_client = ''
	app.mcp_session_summary = ''
	app.mcp_last_active = 0
	agent_bar_update()
	show_note('Agent stopped')
}

fn mcp_cleanup_idle_tabs() {
	t_now := now()
	mut to_close := []u64{}
	for s in app.spaces {
		for t in s.tabs {
			if t.agent_owned && !t.human_took_over && t.id != active_id() && t.used > 0
				&& (t_now - t.used) > mcp_idle_tab_secs {
				to_close << t.id
			}
		}
	}
	for id in to_close {
		close_tab(id)
	}
	if to_close.len > 0 {
		agent_bar_update()
	}
}

fn on_mcp_copy_config(_ voidptr, _ voidptr) {
	exe := os.executable()
	bin := if os.is_file(exe) { exe } else { os.join_path(os.home_dir(), '.local', 'bin', 'jnanadvara') }
	snippet := '{\n  "mcpServers": {\n    "jnanadvara": {\n      "command": "${bin}",\n      "args": ["--mcp"]\n    }\n  }\n}'
	C.gtk_clipboard_set_text(clipboard(), cs(snippet), -1)
	show_note('MCP config copied')
}

// ---- arg helpers ----

fn mcp_arg_str(args map[string]json2.Any, key string, fallback string) string {
	v := args[key] or { return fallback }
	s := v.str()
	return if s == '' { fallback } else { s }
}

fn mcp_arg_bool(args map[string]json2.Any, key string, fallback bool) bool {
	v := args[key] or { return fallback }
	return v.bool()
}

fn mcp_arg_int(args map[string]json2.Any, key string, fallback int) int {
	v := args[key] or { return fallback }
	return v.int()
}

fn mcp_arg_tab_id(args map[string]json2.Any) u64 {
	if v := args['tab_id'] {
		n := v.int()
		if n > 0 {
			return u64(n)
		}
	}
	return active_id()
}

fn mcp_check_tab(id u64, write bool, force bool) (u32, string) {
	t := tab(id) or { return u32(0), 'Tab not found: ${id}' }
	if !mcp_tab_visible(t.private, t.url) {
		return u32(0), 'Refused: private or internal tab is hidden from agents'
	}
	if write && t.human_took_over && !force {
		return u32(0), 'Refused: user took over this tab (pass force=true to override)'
	}
	return t.loads, ''
}

// ---- tool dispatch (runs on GTK main thread) ----

fn mcp_dispatch_tool(tool string, args map[string]json2.Any, done fn (bool, string)) {
	app.mcp_last_active = now()
	match tool {
		'browser_name_session' {
			name := mcp_arg_str(args, 'name', '').trim_space()
			if name == '' {
				done(false, 'Missing required argument: name')
				return
			}
			old_label := mcp_session_label()
			client := mcp_arg_str(args, 'client', '').trim_space()
			if client != '' {
				app.mcp_session_client = client
			}
			app.mcp_session_name = name
			app.mcp_session_summary = mcp_arg_str(args, 'summary', '')
			new_label := mcp_session_label()
			mut sp := cur()
			for mut g in sp.groups {
				if g.name == old_label {
					g.name = new_label
				}
			}
			render()
			agent_bar_update()
			done(true, json2.encode({
				'session': json2.Any(new_label)
				'summary': json2.Any(app.mcp_session_summary)
			}))
		}
		'browser_tabs_list' {
			active := active_id()
			mut out := []json2.Any{}
			for t in cur().tabs {
				if !mcp_tab_visible(t.private, t.url) {
					continue
				}
				out << json2.Any({
					'id':              json2.Any(i64(t.id))
					'title':           json2.Any(t.title)
					'url':             json2.Any(t.url)
					'active':          json2.Any(t.id == active)
					'agent_owned':     json2.Any(t.agent_owned)
					'human_took_over': json2.Any(t.human_took_over)
					'loading':         json2.Any(t.loads == 0 && t.url != '')
				})
			}
			done(true, json2.encode({
				'session': json2.Any(mcp_session_label())
				'tabs':    json2.Any(out)
			}))
		}
		'browser_tab_open' {
			url := mcp_arg_str(args, 'url', '').trim_space()
			if !mcp_url_allowed(url) {
				done(false, 'Refused: only http:// and https:// URLs are allowed')
				return
			}
			bg := mcp_arg_bool(args, 'background', true)
			settle := mcp_arg_bool(args, 'settle', true)
			timeout_ms := mcp_arg_int(args, 'timeout_ms', 8000)
			gid := mcp_ensure_group()
			id := new_tab(url, false, 0)
			mut t := tab(id) or {
				done(false, 'Failed to create tab')
				return
			}
			t.group = gid
			t.agent_owned = true
			t.used = now()
			initial_loads := t.loads
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'Failed to initialize web view')
				return
			}
			if !bg {
				app.mcp_navigating = true
				show_tab(id)
				app.mcp_navigating = false
			}
			render()
			agent_bar_update()
			if !settle {
				done(true, json2.encode({
					'tab_id':     json2.Any(i64(id))
					'url':        json2.Any(url)
					'background': json2.Any(bg)
				}))
				return
			}
			mcp_wait_for(id, initial_loads, '', '', timeout_ms, fn [id, bg, done] (res string) {
				t2 := tab(id) or {
					done(true, json2.encode({
						'tab_id':     json2.Any(i64(id))
						'background': json2.Any(bg)
					}))
					return
				}
				done(true, json2.encode({
					'tab_id':     json2.Any(i64(id))
					'title':      json2.Any(t2.title)
					'url':        json2.Any(t2.url)
					'background': json2.Any(bg)
					'settled':    json2.Any(res == 'ok')
				}))
			})
		}
		'browser_tab_navigate' {
			id := mcp_arg_tab_id(args)
			url := mcp_arg_str(args, 'url', '').trim_space()
			if !mcp_url_allowed(url) {
				done(false, 'Refused: only http:// and https:// URLs are allowed')
				return
			}
			bg := mcp_arg_bool(args, 'background', true)
			settle := mcp_arg_bool(args, 'settle', true)
			force := mcp_arg_bool(args, 'force', false)
			timeout_ms := mcp_arg_int(args, 'timeout_ms', 8000)
			initial_loads, err := mcp_check_tab(id, true, force)
			if err != '' {
				done(false, err)
				return
			}
			mut t := tab(id) or {
				done(false, 'Tab not found')
				return
			}
			t.url = url
			t.used = now()
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'Failed to initialize web view')
				return
			}
			page_open(v, url)
			if !bg {
				app.mcp_navigating = true
				show_tab(id)
				app.mcp_navigating = false
			}
			render()
			if !settle {
				done(true, json2.encode({
					'tab_id':     json2.Any(i64(id))
					'url':        json2.Any(url)
					'background': json2.Any(bg)
				}))
				return
			}
			mcp_wait_for(id, initial_loads, '', '', timeout_ms, fn [id, bg, done] (res string) {
				t2 := tab(id) or {
					done(false, 'Tab closed while navigating')
					return
				}
				done(true, json2.encode({
					'tab_id':     json2.Any(i64(id))
					'title':      json2.Any(t2.title)
					'url':        json2.Any(t2.url)
					'background': json2.Any(bg)
					'settled':    json2.Any(res == 'ok')
				}))
			})
		}
		'browser_tab_close' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			// The tab that comes forward was brought by the agent, not by the person.
			app.mcp_navigating = true
			close_tab(id)
			app.mcp_navigating = false
			agent_bar_update()
			done(true, json2.encode({
				'closed': json2.Any(i64(id))
			}))
		}
		'browser_snapshot' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			eval_agent_js(v, 'window.__searchAgentSnapshot()', fn [done] (res string) {
				if res == '' {
					done(false, 'Snapshot returned empty result')
					return
				}
				done(true, mcp_untrusted(res))
			})
		}
		'browser_read' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			max_chars := mcp_arg_int(args, 'max_chars', 24000)
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			eval_agent_js(v, 'window.__searchAgentRead(${max_chars})', fn [done] (res string) {
				if res == '' {
					done(false, 'Read returned empty result')
					return
				}
				done(true, mcp_untrusted(res))
			})
		}
		'browser_page_text' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			eval_agent_js(v, 'window.__searchAgentText()', fn [done] (res string) {
				if res == '' {
					done(false, 'Page text returned empty result')
					return
				}
				done(true, mcp_untrusted(res))
			})
		}
		'browser_page_outline' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			eval_agent_js(v, 'window.__searchAgentOutline()', fn [done] (res string) {
				if res == '' {
					done(false, 'Outline returned empty result')
					return
				}
				done(true, mcp_untrusted(res))
			})
		}
		'browser_grep' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			pattern := mcp_arg_str(args, 'pattern', '')
			if pattern == '' {
				done(false, 'Missing required argument: pattern')
				return
			}
			ignore_case := mcp_arg_bool(args, 'ignore_case', true)
			max_matches := mcp_arg_int(args, 'max_matches', 40)
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			expr := 'window.__searchAgentGrep(${json2.encode(pattern)}, ${ignore_case}, ${max_matches})'
			eval_agent_js(v, expr, fn [done] (res string) {
				if res == '' {
					done(false, 'Grep returned empty result')
					return
				}
				done(true, mcp_untrusted(res))
			})
		}
		'browser_wait' {
			id := mcp_arg_tab_id(args)
			initial_loads, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			text := mcp_arg_str(args, 'text', '')
			selector := mcp_arg_str(args, 'selector', '')
			timeout_ms := mcp_arg_int(args, 'timeout_ms', 8000)
			mcp_wait_for(id, initial_loads, text, selector, timeout_ms, fn [id, done] (res string) {
				t2 := tab(id) or { &Tab{} }
				done(res == 'ok', json2.encode({
					'matched': json2.Any(res == 'ok')
					'url':     json2.Any(t2.url)
					'title':   json2.Any(t2.title)
					'status':  json2.Any(res)
				}))
			})
		}
		'browser_act' {
			if !app.settings.mcp_allow_interact {
				done(false,
					'Page interactions are disabled. Turn on Allow page interactions in Settings › AI & Agent.')
				return
			}
			id := mcp_arg_tab_id(args)
			force := mcp_arg_bool(args, 'force', false)
			_, err := mcp_check_tab(id, true, force)
			if err != '' {
				done(false, err)
				return
			}
			op := mcp_arg_str(args, 'op', '')
			ref := mcp_arg_str(args, 'ref', '')
			val := if op == 'press' {
				mcp_arg_str(args, 'key', mcp_arg_str(args, 'value', 'Enter'))
			} else {
				mcp_arg_str(args, 'value', '')
			}
			extra := json2.encode({
				'diff':   json2.Any(mcp_arg_str(args, 'diff', 'summary'))
				'fields': args['fields'] or { json2.Any([]json2.Any{}) }
			})
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			expr := 'window.__searchAgentAct(${json2.encode(op)}, ${json2.encode(ref)}, ${json2.encode(val)}, ${json2.encode(extra)})'
			eval_agent_js(v, expr, fn [done] (res string) {
				if res == '' {
					done(false, 'Action returned empty result')
					return
				}
				done(!res.contains('"ok":false'), mcp_untrusted(res))
			})
		}
		'browser_run' {
			steps_any := args['steps'] or {
				done(false, 'Missing required argument: steps')
				return
			}
			steps := steps_any.as_array()
			if steps.len == 0 {
				done(false, 'steps must not be empty')
				return
			}
			if steps.len > mcp_max_run_steps {
				done(false, 'Too many steps (max ${mcp_max_run_steps})')
				return
			}
			timeout_ms := mcp_arg_int(args, 'timeout_ms', 25000)
			mut rs := &McpRunState{
				steps:       steps
				index:       0
				last_tab_id: active_id()
				deadline_ms: time.now().unix_milli() + i64(timeout_ms)
				results:     []json2.Any{}
				done:        done
			}
			mcp_run_next(mut rs)
		}
		'browser_download' {
			url := mcp_arg_str(args, 'url', '').trim_space()
			if !mcp_url_allowed(url) {
				done(false, 'Refused: only http:// and https:// URLs are allowed')
				return
			}
			mut fname := mcp_arg_str(args, 'filename', '')
			if fname == '' {
				fname = os.file_name(url.all_before('?').all_before('#'))
			}
			fname = os.file_name(fname).replace('..', '').trim_space()
			if fname == '' || fname == '.' || fname == '/' {
				fname = 'download-${now()}'
			}
			dl_dir := downloads_dir()
			os.mkdir_all(dl_dir) or {}
			dest := free_path(dl_dir, fname)
			reply := chan string{cap: 1}
			spawn fn (url string, dest string, reply chan string) {
				resp := http.get(url) or {
					res := &McpDownloadDone{
						url:   url
						path:  dest
						ok:    false
						err:   'Download failed: ${err}'
						reply: reply
					}
					C.g_idle_add(on_mcp_download_done, voidptr(res))
					return
				}
				if resp.status_code >= 400 {
					res := &McpDownloadDone{
						url:   url
						path:  dest
						ok:    false
						err:   'Download failed with HTTP ${resp.status_code}'
						reply: reply
					}
					C.g_idle_add(on_mcp_download_done, voidptr(res))
					return
				}
				if i64(resp.body.len) > mcp_max_download_bytes {
					res := &McpDownloadDone{
						url:   url
						path:  dest
						ok:    false
						err:   'Refused: download exceeds 50 MB limit'
						reply: reply
					}
					C.g_idle_add(on_mcp_download_done, voidptr(res))
					return
				}
				os.write_file(dest, resp.body) or {
					res := &McpDownloadDone{
						url:   url
						path:  dest
						ok:    false
						err:   'Failed to save download: ${err}'
						reply: reply
					}
					C.g_idle_add(on_mcp_download_done, voidptr(res))
					return
				}
				res := &McpDownloadDone{
					url:   url
					path:  dest
					ok:    true
					err:   ''
					reply: reply
				}
				C.g_idle_add(on_mcp_download_done, voidptr(res))
			}(url, dest, reply)
			// Poll the download completion without blocking the GTK main loop.
			C.g_timeout_add(100, fn [reply, done] (_ voidptr) int {
				select {
					msg := <-reply {
						ok := !msg.starts_with('ERR:')
						done(ok, if ok { msg } else { msg.all_after('ERR:') })
						return 0
					}
					else {
						return 1
					}
				}
				return 1
			}, unsafe { nil })
		}
		'browser_screenshot' {
			id := mcp_arg_tab_id(args)
			_, err := mcp_check_tab(id, false, true)
			if err != '' {
				done(false, err)
				return
			}
			v := ensure_view(id)
			if v == unsafe { nil } {
				done(false, 'No web view for tab')
				return
			}
			shot_dir := os.join_path(home(), 'mcp-shots')
			os.mkdir_all(shot_dir) or {}
			out_path := os.join_path(shot_dir, 'tab-${id}-${now()}.png')
			app.snap_seq++
			seq := app.snap_seq
			app.snap_cbs[seq] = fn [done] (saved string) {
				if saved == '' {
					done(false, 'Failed to capture page screenshot')
					return
				}
				done(true, json2.encode({
					'path': json2.Any(saved)
				}))
			}
			// Store desired path in a small map/closure by writing inside on_mcp_snapshot_done.
			mut state := &McpSnapState{
				seq:  seq
				path: out_path
			}
			C.webkit_web_view_get_snapshot(v, 0, 0, unsafe { nil }, on_mcp_snapshot_done, voidptr(state))
		}
		else {
			done(false, 'Unknown tool: ${tool}')
		}
	}
}

struct McpSnapState {
	seq  u64
	path string
}

fn on_mcp_snapshot_done(v voidptr, res voidptr, data voidptr) {
	st := unsafe { &McpSnapState(data) }
	seq := st.seq
	out_path := st.path
	cb := app.snap_cbs[seq] or {
		s := C.webkit_web_view_get_snapshot_finish(v, res, unsafe { nil })
		if s != unsafe { nil } {
			C.cairo_surface_destroy(s)
		}
		return
	}
	app.snap_cbs.delete(seq)
	surface := C.webkit_web_view_get_snapshot_finish(v, res, unsafe { nil })
	if surface == unsafe { nil } {
		cb('')
		return
	}
	status := C.cairo_surface_write_to_png(surface, cs(out_path))
	C.cairo_surface_destroy(surface)
	if status != 0 || !os.is_file(out_path) {
		cb('')
		return
	}
	cb(out_path)
}

fn on_mcp_download_done(data voidptr) int {
	d := unsafe { &McpDownloadDone(data) }
	if !d.ok {
		d.reply <- 'ERR:${d.err}'
		return 0
	}
	app.downloads << Download{
		url:     d.url
		path:    d.path
		done:    true
		private: false
	}
	save_soon()
	d.reply <- json2.encode({
		'path': json2.Any(d.path)
		'url':  json2.Any(d.url)
	})
	return 0
}

fn mcp_wait_for(tab_id u64, initial_loads u32, text string, selector string, timeout_ms int, done fn (string)) {
	ms := if timeout_ms <= 0 { 8000 } else { timeout_ms }
	ws := &McpWaitState{
		tab_id:        tab_id
		initial_loads: initial_loads
		text:          text
		selector:      selector
		deadline_ms:   time.now().unix_milli() + i64(ms)
		checking:      false
		done:          done
	}
	C.g_timeout_add(150, on_mcp_wait_tick, voidptr(ws))
}

fn on_mcp_wait_tick(data voidptr) int {
	mut ws := unsafe { &McpWaitState(data) }
	if ws.finished {
		return 0
	}
	if time.now().unix_milli() > ws.deadline_ms {
		ws.finished = true
		ws.done('timeout')
		return 0
	}
	t := tab(ws.tab_id) or {
		ws.finished = true
		ws.done('closed')
		return 0
	}
	if ws.text == '' && ws.selector == '' {
		if t.loads > ws.initial_loads {
			ws.finished = true
			ws.done('ok')
			return 0
		}
		return 1
	}
	if ws.checking {
		return 1
	}
	v := view_of(ws.tab_id)
	if v == unsafe { nil } {
		return 1
	}
	ws.checking = true
	expr := 'window.__searchAgentCheck(${json2.encode(ws.text)}, ${json2.encode(ws.selector)})'
	eval_agent_js(v, expr, fn [mut ws] (res string) {
		ws.checking = false
		if !ws.finished && res.contains('"matched":true') && res.contains('"ready":true') {
			ws.finished = true
			ws.done('ok')
		}
	})
	return 1
}

fn mcp_run_next(mut rs McpRunState) {
	if rs.index >= rs.steps.len {
		rs.done(true, json2.encode({
			'completed': json2.Any(rs.results.len)
			'results':   json2.Any(rs.results)
		}))
		return
	}
	if time.now().unix_milli() > rs.deadline_ms {
		rs.done(false, 'browser_run timed out after ${rs.index} step(s)')
		return
	}
	step := rs.steps[rs.index].as_map()
	tool := (step['tool'] or { json2.Any('') }).str()
	if tool == 'browser_run' {
		rs.done(false, 'Nested browser_run is not allowed')
		return
	}
	mut args := (step['args'] or { json2.Any(map[string]json2.Any{}) }).as_map()
	if tv := args['tab_id'] {
		if tv.str() == '\$last_tab_id' {
			args['tab_id'] = json2.Any(i64(rs.last_tab_id))
		}
	}
	idx := rs.index
	rs.index++
	mcp_dispatch_tool(tool, args, fn [mut rs, idx, tool] (ok bool, text string) {
		if obj := json2.decode[json2.Any](text) {
			if tid := obj.as_map()['tab_id'] {
				if tid.int() > 0 {
					rs.last_tab_id = u64(tid.int())
				}
			}
		}
		rs.results << json2.Any({
			'step': json2.Any(idx)
			'tool': json2.Any(tool)
			'ok':   json2.Any(ok)
			'out':  json2.Any(text)
		})
		if !ok {
			rs.done(false, json2.encode({
				'failed_step': json2.Any(idx)
				'results':     json2.Any(rs.results)
			}))
			return
		}
		mcp_run_next(mut rs)
	})
}
