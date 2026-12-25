module main

import x.json2

fn test_mcp_secret_firewall() {
	assert mcp_url_allowed('https://example.com')
	assert mcp_url_allowed('http://127.0.0.1:8080/page')
	assert !mcp_url_allowed('file:///etc/passwd')
	assert !mcp_url_allowed('javascript:alert(1)')
	assert !mcp_url_allowed('search://settings')
	assert !mcp_url_allowed('chrome-extension://abc/index.html')

	assert mcp_tab_visible(false, 'https://example.com')
	assert mcp_tab_visible(false, 'http://localhost:3000')
	assert !mcp_tab_visible(true, 'https://example.com')
	assert !mcp_tab_visible(false, 'search://settings')
	assert !mcp_tab_visible(false, 'search://passwords')
	assert !mcp_tab_visible(false, 'search://downloads')
	assert !mcp_tab_visible(false, 'chrome-extension://abc/popup.html')
	assert !mcp_tab_visible(false, 'file:///home/user/secret.txt')
	assert !mcp_tab_visible(false, 'javascript:void(0)')
}

fn test_mcp_tools_list_has_all_15_tools() {
	raw := mcp_tools_list_json()
	obj := json2.decode[json2.Any](raw)!.as_map()
	tools := obj['tools']!.as_array()
	assert tools.len == 15
	expected := [
		'browser_name_session',
		'browser_tabs_list',
		'browser_tab_open',
		'browser_tab_navigate',
		'browser_tab_close',
		'browser_snapshot',
		'browser_read',
		'browser_grep',
		'browser_wait',
		'browser_act',
		'browser_page_text',
		'browser_page_outline',
		'browser_run',
		'browser_download',
		'browser_screenshot',
	]
	names := tools.map(it.as_map()['name']!.str())
	for name in expected {
		assert name in names, 'missing tool: ${name}'
	}
}

fn test_mcp_handle_local_rpc() {
	fwd1, init_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}')
	assert !fwd1
	assert init_resp.contains('"name":"jnanadvara"')
	assert init_resp.contains('"protocolVersion":"2024-11-05"')

	fwd2, notif_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","method":"notifications/initialized"}')
	assert !fwd2
	assert notif_resp == ''

	fwd3, ping_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","id":2,"method":"ping"}')
	assert !fwd3
	assert ping_resp.contains('"result":{}')

	fwd4, list_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","id":3,"method":"tools/list"}')
	assert !fwd4
	assert list_resp.contains('"browser_snapshot"')

	fwd5, call_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"browser_tabs_list"}}')
	assert fwd5
	assert call_resp == ''

	fwd6, bad_resp := mcp_handle_local_rpc('{"jsonrpc":"2.0","id":5,"method":"nope"}')
	assert !fwd6
	assert bad_resp.contains('-32601')
}

fn test_mcp_address_lets_in_only_its_own_programs() {
	good := 'POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:99\r\nAuthorization: Bearer abc\r\nContent-Length: 12'
	said := fn (head string, on bool) string {
		status, _, _ := mcp_http_check(head, 99, 'abc', on)
		return status.all_before(' ')
	}
	_, _, long := mcp_http_check(good, 99, 'abc', true)
	assert said(good, true) == '' && long == 12
	assert said(good, false) == '503'
	assert said(good.replace('abc', 'abd'), true) == '401'
	assert said(good.replace('Authorization: Bearer abc\r\n', ''), true) == '401'
	assert said(good + '\r\nOrigin: https://evil.example', true) == '403'
	assert said(good.replace('127.0.0.1:99', 'evil.example:99'), true) == '403'
	assert said(good.replace('POST', 'GET'), true) == '405'
	assert said(good.replace('/mcp', '/other'), true) == '404'
	assert said(good.replace('Content-Length: 12', 'X: 1'), true) == '411'
	assert said(good.replace('Length: 12', 'Length: 99999999999'), true) == '413'
}
