module main

// The same tables as search-rs/src/address.rs, lifted from
// Tests/SearchTests/AddressTests.swift and HTTPSFirstLocalTests.swift.
fn test_typed_text_goes_where_search_sends_it() {
	t := template('google', '')
	g := 'https://www.google.com/search?q='
	cases := [
		['example.com', 'https://example.com'],
		['localhost:3000/test', 'http://localhost:3000/test'],
		['https://example.com/a?q=b#c', 'https://example.com/a?q=b#c'],
		['Example.COM/Status', 'https://Example.COM/Status'],
		['Printer.LOCAL:8080/Status', 'http://Printer.LOCAL:8080/Status'],
		['nas.home:5000', 'http://nas.home:5000'],
		['homework.com', 'https://homework.com'],
		['192.168.1.20', 'http://192.168.1.20'],
		['8.8.8.8', 'https://8.8.8.8'],
		['10.io', 'https://10.io'],
		['[::1]:3000', 'http://[::1]:3000'],
		['about:blank', 'about:blank'],
		['two words', g + 'two%20words'],
		['what is rust?', g + 'what%20is%20rust%3F'],
		['person@example.com', g + 'person%40example.com'],
		['javascript:alert(1)', g + 'javascript%3Aalert%281%29'],
		['vnc://192.168.1.20', g + 'vnc%3A%2F%2F192.168.1.20'],
		['1.2', g + '1.2'],
		['todo', g + 'todo'],
		['./report.pdf', g + '.%2Freport.pdf'],
		['café', g + 'caf%C3%A9'],
	]
	for c in cases {
		got := destination(c[0], t) or { 'none' }
		assert got == c[1], c[0]
	}
	assert destination('   ', t) == none
	got := destination('/etc/hostname', t) or { 'none' }
	assert got == 'file:///etc/hostname'
	assert template('custom', 'kagi.com/search?q={searchTerms}') == 'https://kagi.com/search?q=%s'
	assert template('custom', 'nonsense') == template('google', '')
	assert engine_name('custom', 'https://www.ecosia.org/search?q=%s') == 'ecosia.org'
}

fn test_addresses_read_back() {
	assert editable('https://example.com/') == 'example.com'
	assert editable('https://example.com/article?q=one#part') == 'example.com/article?q=one#part'
	assert editable('http://example.com/') == 'http://example.com/'
	assert editable('http://localhost:3000/') == 'localhost:3000'
	assert bare('https://www.github.com/') == 'github.com'
	assert host('https://user@Docs.RS:443/x') == 'docs.rs'
	// An IPv6 address keeps its colons: cut at the first, different machines would be one site.
	assert host('http://[2001:DB8::1]:8080/x') == '[2001:db8::1]'
	assert host('https://user@[::1]/') == '[::1]'
	assert letter('', 'https://www.arena.na/x') == 'A'
	assert letter('hello', '') == 'H'
}

fn test_suggestions_rank_and_complete() {
	known := [
		Known{.history, 0, 'GitHub', 'https://github.com/', 9, 5},
		Known{.history, 0, 'Git docs', 'https://git-scm.com/doc', 20, 9},
		Known{.bookmark, 0, 'Gist', 'https://gist.github.com/', 0, 0},
		Known{.tab, 7, 'Digital garden', 'https://example.org/git', 0, 0},
		Known{.history, 0, 'GitHub again', 'https://www.github.com', 1, 1},
		Known{.history, 0, 'Weather', 'https://weather.com/', 50, 50},
	]
	hits := suggest('git', known)
	assert hits.map(it.url) == ['https://example.org/git', 'https://git-scm.com/doc',
		'https://github.com/', 'https://gist.github.com/']
	assert hits[0].kind == .tab && hits[0].tab == 7
	assert suggest('github again', known).len == 1
	assert suggest('  ', known).len == 0
	assert (complete('gis', hits) or { '' }) == 'gist.github.com'
	assert (complete('git-scm.com/', hits) or { '' }) == 'git-scm.com/doc'
	assert (complete('GIT', hits) or { '' }) == 'GIT-scm.com'
	assert complete('github.com', hits) == none
	assert complete('two words', hits) == none
}

// Keyword.swift's rules, and SPEC's refusals word for word.
fn test_site_keywords() {
	g := template('google', '')
	yt := Keyword{'yt', 'https://www.youtube.com/results?search_query=%s'}
	kw := [yt, Keyword{'w', 'https://en.wikipedia.org/w/index.php?search=%s'}]
	cases := [
		['yt cats', 'https://www.youtube.com/results?search_query=cats'],
		['YT  two words ', 'https://www.youtube.com/results?search_query=two%20words'],
		['w café', 'https://en.wikipedia.org/w/index.php?search=caf%C3%A9'],
		['yt', 'https://www.google.com/search?q=yt'],
		['yt ', 'https://www.google.com/search?q=yt'],
		['ytcats', 'https://www.google.com/search?q=ytcats'],
		['example.com', 'https://example.com'],
	]
	for c in cases {
		got := place_for(c[0], g, kw) or { 'none' }
		assert got == c[1], c[0]
	}
	assert site_name(yt.template) == 'youtube.com'
	// One whose address would be refused today is passed over.
	bad := [Keyword{'bad', 'https://%s.example.com/'}]
	assert (place_for('bad cats', g, bad) or { '' }) == 'https://www.google.com/search?q=bad%20cats'

	assert accepts('https://duckduckgo.com/?q=%s')
	assert accepts('http://localhost:8080/search#%s')
	assert accepts('https://a.com/%s@b.com') // an @ in the path is only path
	assert !accepts('https://%s.example.com/') // in the host
	assert !accepts('https://example.com:%s/') // in the port
	assert !accepts('https://example.com/?q=%s&r=%s') // twice
	assert !accepts('https://example.com/') // not at all
	assert !accepts('ftp://example.com/?q=%s') // not http or https
	assert !accepts('javascript:alert(%s)')
	assert !accepts('https://%s@example.com/') // before an @
	assert !accepts('https://user:%s@example.com/x')
	assert !accepts('https://example.com\\@evil.com/?q=%s')
	assert !accepts('https://example.com/ ?q=%s')

	assert keyword_address('github.com/search?q=%s') == 'https://github.com/search?q=%s'
	assert keyword_address('http://a.com/?q=%s') == 'http://a.com/?q=%s'
	assert keyword_problem('', 'x', kw) == 'A word to type first, like yt'
	assert keyword_problem('y t', 'x', kw) == 'One word, with no spaces in it'
	assert keyword_problem('YT', 'https://a.com/?q=%s', kw) == 'yt already goes to youtube.com'
	assert keyword_problem('gh', 'https://%s.github.com/', kw) == 'An http or https address with %s once, where the words go'
	assert keyword_problem('gh', 'ftp://github.com/?q=%s', kw) == 'An http or https address with %s once, where the words go'
	assert keyword_problem('gh', 'github.com/search?q=%s', kw) == ''
}

fn test_translate() {
	assert translate_url('https://example.com/a?b=c', 'de') == 'https://translate.google.com/translate?sl=auto&tl=de&u=https%3A%2F%2Fexample.com%2Fa%3Fb%3Dc'
	assert translated('https://example-com.translate.goog/a?_x_tr_sl=auto')
	assert !translated('https://example.com/')
	assert desktop_lang('en_US.UTF-8') == 'en'
	assert desktop_lang('de_DE@euro') == 'de'
	assert desktop_lang('zh_CN.UTF-8') == 'zh-CN'
	assert desktop_lang('zh_TW.UTF-8') == 'zh-TW'
	assert desktop_lang('C.UTF-8') == 'en'
	assert desktop_lang('POSIX') == 'en'
	assert desktop_lang('') == 'en'
}
