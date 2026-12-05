module main

import os

// search-rs/src/ext.rs checks the same cases.
fn test_ids_links_and_patterns_read_as_chrome_reads_them() {
	assert letters([u8(0x01), 0xfe]) == 'abpo'
	assert store_id('https://chromewebstore.google.com/detail/unhook-remove-youtube-rec/khncfooichmfjbepaaaebmommgaepoid?hl=en')? == 'khncfooichmfjbepaaaebmommgaepoid'
	assert store_id('gebbhagfogifgggkldgodflihgfeippi')? == 'gebbhagfogifgggkldgodflihgfeippi'
	assert store_id('https://example.com/') == none
	assert matches_pattern('*://*.youtube.com/*', 'https://www.youtube.com/watch?v=1')
	assert matches_pattern('*://*.youtube.com/*', 'https://youtube.com/')
	assert !matches_pattern('*://*.youtube.com/*', 'https://notyoutube.com/')
	assert matches_pattern('https://m.youtube.com/*', 'https://m.youtube.com/feed')
	assert !matches_pattern('https://m.youtube.com/*', 'http://m.youtube.com/feed')
	assert matches_pattern('<all_urls>', 'http://example.org/')
	assert glob('js/*.js', 'js/unhook-yt.js') && !glob('js/*.js', 'css/a.css') && glob('*', 'anything')
	assert within('/x', '../etc/passwd') == none
	assert within('/x', '/a/b.js')? == '/x/a/b.js'
	assert percent_decode('a%20b%2Fc') == 'a b/c'
	base := 'search-ext://x/'
	assert relative_to(base + '_search/background.html', base, '../icons/a.png') == 'icons/a.png'
	assert relative_to(base + 'popup.html', base, 'img/b.png') == 'img/b.png'
	assert relative_to(base + 'popup.html', base, '/img/b.png') == '/img/b.png'
	assert relative_to(base + 'popup.html', base, '../../up.png') == '../../up.png' // left for within() to refuse
}

// A zip's entries stay in the folder: nothing absolute, nothing climbing out.
fn test_zip_entries_stay_in_the_folder() {
	assert entry_path('/x', 'js/a.js')? == '/x/js/a.js'
	assert entry_path('/x', 'a/') != none
	assert entry_path('/x', '/etc/passwd') == none
	assert entry_path('/x', '../up') == none
	assert entry_path('/x', 'a/../../up') == none
	assert entry_path('/x', 'a\\..\\up') == none
	assert entry_path('/x', 'C:/up') == none
}

// A real package, when one is lying about from a manual run (scratch, not shipped).
fn test_a_tampered_package_is_refused() {
	crx := os.read_bytes(os.getenv('SEARCH_TEST_CRX')) or { return }
	id := os.getenv('SEARCH_TEST_CRX_ID')
	into := os.join_path(os.temp_dir(), 'search-crx-${os.getpid()}')
	unpack(id, crx, into) or { panic('the real package should hold up: ${err}') }
	assert os.exists(os.join_path(into, 'manifest.json'))
	mut bad := crx.clone()
	bad[bad.len - 10] ^= 0xff
	if _ := unpack(id, bad, into) {
		assert false, 'a flipped byte was taken'
	}
	if _ := unpack('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', crx, into) {
		assert false, 'another id was taken'
	}
	os.rmdir_all(into) or {}
}

// antarjala/src/ext.rs's store_pages_are_recognised_and_nothing_else: the host matched whole.
fn test_store_pages_are_recognised_and_nothing_else() {
	id := 'eimadpbcbfnmbkopoojfekhnkhdbieeh'
	assert store_page('https://chromewebstore.google.com/detail/dark-reader/${id}')? == id
	assert store_page('https://chromewebstore.google.com/detail/dark-reader/${id}?hl=en&pli=1')? == id
	assert store_page('https://chrome.google.com/webstore/detail/dark-reader/${id}')? == id
	assert store_page('https://chromewebstore.google.com/') == none
	assert store_page('https://evil.example/detail/${id}') == none
	assert store_page('https://chromewebstore.google.com.evil.example/detail/x/${id}') == none
}
