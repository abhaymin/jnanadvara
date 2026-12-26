// What typing does: Search's Address.swift, Engine.swift and the field's
// suggestions. Pure functions; the same tables test search-rs/src/address.rs.
module main

import os
import encoding.utf8

struct Engine {
	id       string
	name     string
	template string
}

const engines = [
	Engine{'google', 'Google', 'https://www.google.com/search?q=%s'},
	Engine{'duckduckgo', 'DuckDuckGo', 'https://duckduckgo.com/?q=%s'},
	Engine{'bing', 'Bing', 'https://www.bing.com/search?q=%s'},
	Engine{'ecosia', 'Ecosia', 'https://www.ecosia.org/search?q=%s'},
	Engine{'startpage', 'Startpage', 'https://www.startpage.com/sp/search?query=%s'},
	Engine{'kagi', 'Kagi', 'https://kagi.com/search?q=%s'},
	Engine{'brave', 'Brave Search', 'https://search.brave.com/search?q=%s'},
	Engine{'qwant', 'Qwant', 'https://www.qwant.com/?q=%s'},
]
const ours = ['http', 'https', 'file', 'about', 'data']

fn find_engine(id string) Engine {
	for e in engines {
		if e.id == id {
			return e
		}
	}
	return engines[0]
}

// The engine's template; a custom one is taken as people bring it ({searchTerms}, no https://).
fn template(engine string, custom string) string {
	if engine == 'custom' {
		mut t := custom.trim_space().replace('{searchTerms}', '%s')
		if t != '' && !t.contains('://') {
			t = 'https://' + t
		}
		if t.contains('%s') && (t.starts_with('https://') || t.starts_with('http://')) {
			return t
		}
	}
	return find_engine(engine).template
}

fn engine_name(engine string, custom string) string {
	if engine == 'custom' {
		return site_name(template(engine, custom))
	}
	return find_engine(engine).name
}

// What a person calls a site: its host without www.
fn site_name(url string) string {
	return host(url).trim_string_left('www.')
}

// ---- site keywords (Keyword.swift) ----

struct KeywordHit {
	keyword Keyword
	words   string
}

// `yt cats`: the first keyword the typed text starts with (any case), then a
// space, then words. A keyword whose address wouldn't be saved today is passed over.
fn keyword_match(typed string, keywords []Keyword) ?KeywordHit {
	space := typed.index(' ') or { return none }
	first := typed[..space].to_lower()
	words := typed[space + 1..].trim_space()
	if words == '' {
		return none
	}
	for k in keywords {
		w := k.keyword.trim_space()
		if w != '' && w.to_lower() == first && accepts(k.template) {
			return KeywordHit{k, words}
		}
	}
	return none
}

// Keyword.accepts: http or https, %s once, and that %s after the host. In the
// host, or before an @, the words would choose the site rather than what is
// looked for on it. The host ends where a browser ends it: at the first / ? #
// (a backslash counts too, so none is let in).
fn accepts(template string) bool {
	t := template.trim_space()
	if t.count('%s') != 1 || t.contains('\\') || t.fields().len != 1 {
		return false
	}
	i := t.index('://') or { return false }
	if t[..i].to_lower() !in ['http', 'https'] {
		return false
	}
	rest := t[i + 3..]
	end := rest.index_any('/?#')
	if end < 0 {
		return false
	}
	authority := rest[..end]
	return !authority.contains('%s') && authority.all_after_last('@').all_before(':') != ''
}

// A site's address as typed into Settings: without a scheme it is https.
fn keyword_address(typed string) string {
	t := typed.trim_space()
	if t == '' || t.contains('://') || !(t[0].is_letter() || t[0].is_digit()) {
		return t
	}
	return 'https://' + t
}

// Why the word and address can't be added yet, in Settings' words; '' when they can.
fn keyword_problem(word string, template string, keywords []Keyword) string {
	w := word.trim_space()
	if w == '' {
		return tr('A word to type first, like yt')
	}
	if w.fields().len != 1 {
		return tr('One word, with no spaces in it')
	}
	for k in keywords {
		if k.keyword.to_lower() == w.to_lower() {
			return fill('{word} already goes to {site}', {'word': k.keyword, 'site': site_name(k.template)})
		}
	}
	if !accepts(keyword_address(template)) {
		return tr('An http or https address with %s once, where the words go')
	}
	return ''
}

// Where typed text goes, from the field or paste and go: a site keyword is
// read before anything else, then destination().
fn place_for(typed string, tmpl string, keywords []Keyword) ?string {
	if k := keyword_match(typed, keywords) {
		return search(k.words, k.keyword.template)
	}
	return destination(typed, tmpl)
}

// ---- Translate Page (Google) ----

// Google's website translator, given the page's address.
fn translate_url(url string, lang string) string {
	return 'https://translate.google.com/translate?sl=auto&tl=${lang}&u=${percent(url)}'
}

// A page Google's translator is showing.
fn translated(url string) bool {
	h := host(url)
	return h.ends_with('.translate.goog') || h == 'translate.google.com'
}

// The desktop's language from $LANG, as Google names it: en_US.UTF-8 is en.
fn desktop_lang(lang string) string {
	code := lang.all_before('.').all_before('@').to_lower()
	if code == '' || code == 'c' || code == 'posix' {
		return 'en'
	}
	if code.starts_with('zh') {
		return if code in ['zh_tw', 'zh_hk', 'zh_mo'] { 'zh-TW' } else { 'zh-CN' }
	}
	return code.all_before('_')
}

// Browser.destination(for:): a file, else an address, else a search.
fn destination(typed string, tmpl string) ?string {
	if u := file(typed) {
		return u
	}
	if u := address(typed) {
		return u
	}
	return search(typed, tmpl)
}

// Address.file(from:): an absolute or ~/ path to a regular file (links don't count).
fn file(typed string) ?string {
	text := typed.trim_space()
	if !((text.starts_with('/') && !text.starts_with('//')) || text.starts_with('~/')) {
		return none
	}
	path := if text.starts_with('~/') { os.home_dir() + text[1..] } else { text }
	st := os.lstat(path) or { return none }
	if st.get_filetype() != .regular {
		return none
	}
	return 'file://' + path
}

// Address.url(from:): what was typed, if it is a place.
fn address(typed string) ?string {
	text := typed.trim_space()
	if text == '' || text.contains(' ') {
		return none
	}
	i := text.index('://') or { -1 }
	if i >= 0 {
		if text[..i].to_lower() in ours {
			return text
		}
		return none
	}
	lower := text.to_lower()
	if lower.starts_with('about:') || lower.starts_with('data:') {
		return text
	}
	end := text.index_any('/?#')
	head := if end < 0 { text } else { text[..end] }
	if head.contains('@') {
		return none
	}
	if head.starts_with('[::1]') {
		return 'http://' + text
	}
	parts := head.split(':').filter(it != '')
	h := (if parts.len > 0 { parts[0] } else { head }).to_lower()
	if !looks_like_host(h) {
		return none
	}
	local := h == 'localhost' || h.ends_with('.localhost') || lan_name(h) || h == '127.0.0.1'
		|| h == '0.0.0.0' || private_range(h)
	return (if local { 'http' } else { 'https' }) + '://' + text
}

fn lan_name(h string) bool {
	return ['local', 'lan', 'home', 'home.arpa', 'localdomain', 'internal'].any(h == it
		|| h.ends_with('.' + it))
}

// A u8 as Rust's str::parse::<u8> reads one: an optional +, then digits, at most 255.
fn octet(s string) ?u8 {
	d := if s.starts_with('+') { s[1..] } else { s }
	if d == '' {
		return none
	}
	mut n := 0
	for c in d {
		if !c.is_digit() {
			return none
		}
		n = n * 10 + int(c - `0`)
		if n > 255 {
			return none
		}
	}
	return u8(n)
}

// Four numbers and nothing more, or nothing.
fn octets(h string) []u8 {
	mut o := []u8{}
	for p in h.split('.') {
		o << octet(p) or { return []u8{} }
	}
	return if o.len == 4 { o } else { []u8{} }
}

fn private_range(h string) bool {
	o := octets(h)
	return o.len == 4 && (o[0] == 10 || (o[0] == 192 && o[1] == 168)
		|| (o[0] == 172 && o[1] >= 16 && o[1] <= 31))
}

fn looks_like_host(h string) bool {
	if h == 'localhost' || octets(h).len == 4 {
		return true
	}
	labels := h.split('.')
	if labels.len < 2 {
		return false
	}
	for l in labels {
		if l == '' || l.starts_with('-') || l.ends_with('-') {
			return false
		}
		for r in l.runes() {
			if !(utf8.is_letter(r) || utf8.is_number(r) || r == `-`) {
				return false
			}
		}
	}
	tld := labels.last().runes()
	return tld.len >= 2 && tld.all(utf8.is_letter(it))
}

// Engine.url(for:template:): the words, percent-encoded, where %s is.
fn search(text string, tmpl string) ?string {
	words := text.trim_space()
	if words == '' {
		return none
	}
	return tmpl.replace('%s', percent(words))
}

// Every byte but the unreserved A-Za-z0-9-._~ as %XX.
fn percent(s string) string {
	mut q := []u8{}
	for c in s.bytes() {
		if c.is_alnum() || '-._~'.bytes().contains(c) {
			q << c
		} else {
			q << '%${c:02X}'.bytes()
		}
	}
	return q.bytestr()
}

// The address without its scheme, a leading www. or a lone trailing slash.
fn bare(url string) string {
	mut s := if i := url.index('://') { url[i + 3..] } else { url }
	if s.starts_with('www.') {
		s = s[4..]
	}
	if s.ends_with('/') {
		s = s[..s.len - 1]
	}
	return s
}

fn host(url string) string {
	s := if i := url.index('://') { url[i + 3..] } else { url }
	end := s.index_any('/?#')
	mut h := if end < 0 { s } else { s[..end] }
	if at := h.last_index('@') {
		h = h[at + 1..]
	}
	// `[2001:db8::1]:443`: the port is after the bracket.
	if h.starts_with('[') && h.contains(']') {
		return h.all_before(']').to_lower() + ']'
	}
	return h.all_before(':').to_lower()
}

// Address.editable: what the field shows for a page, the scheme left off when typing it back gives the same page.
fn editable(url string) string {
	i := url.index('://') or { return url }
	rest := url[i + 3..]
	mut short := rest
	if rest.ends_with('/') && !rest[..rest.len - 1].contains('/') {
		short = rest[..rest.len - 1]
	}
	if back := address(short) {
		if back == url || back + '/' == url {
			return short
		}
	}
	return url
}

// A tab's letter when it has no icon: its host's, else its title's.
fn letter(title string, url string) string {
	h := host(url)
	from := if h != '' {
		if h.starts_with('www.') { h[4..] } else { h }
	} else {
		title
	}
	for r in from.runes() {
		if utf8.is_letter(r) || utf8.is_number(r) {
			return r.str().to_upper()
		}
	}
	return ''
}

enum Kind {
	tab
	bookmark
	history
}

struct Hit {
	kind  Kind
	tab   u64
	title string
	url   string
}

// A place the field can offer: an open tab, a bookmark or a page from history.
struct Known {
	kind   Kind
	tab    u64
	title  string
	url    string
	visits u32
	last   u64
}

struct Found {
	k      Known
	prefix bool
}

// The field's suggestions: every word somewhere in the bare address or title.
// Open tabs first, then addresses that start with what was typed, then
// bookmarks, then the most visited, then the most recent. At most 8, one per address.
fn suggest(text string, known []Known) []Hit {
	words := text.fields().map(it.to_lower())
	if words.len == 0 {
		return []Hit{}
	}
	first := words[0]
	mut found := []Found{}
	for k in known {
		if k.url == '' {
			continue
		}
		hay := (bare(k.url) + ' ' + k.title).to_lower()
		if words.all(hay.contains(it)) {
			found << Found{k, bare(k.url).to_lower().starts_with(first)}
		}
	}
	found.sort_with_compare(fn (a &Found, b &Found) int {
		at, bt := a.k.kind == .tab, b.k.kind == .tab
		if at != bt {
			return if at { -1 } else { 1 }
		}
		if a.prefix != b.prefix {
			return if a.prefix { -1 } else { 1 }
		}
		if a.k.kind != b.k.kind {
			return if int(a.k.kind) < int(b.k.kind) { -1 } else { 1 }
		}
		if a.k.visits != b.k.visits {
			return if a.k.visits > b.k.visits { -1 } else { 1 }
		}
		if a.k.last != b.k.last {
			return if a.k.last > b.k.last { -1 } else { 1 }
		}
		return 0
	})
	mut hits := []Hit{}
	for f in found {
		key := bare(f.k.url)
		if hits.any(bare(it.url) == key) {
			continue
		}
		hits << Hit{f.k.kind, f.k.tab, f.k.title, f.k.url}
		if hits.len == 8 {
			break
		}
	}
	return hits
}

// The field finishing an address from history: the first hit whose bare
// address starts with what was typed, up to the end of its host (or all of
// it once a / has been typed).
fn complete(typed string, hits []Hit) ?string {
	if typed == '' || typed.contains(' ') {
		return none
	}
	low := typed.to_lower()
	for h in hits {
		b := bare(h.url)
		if !b.to_lower().starts_with(low) {
			continue
		}
		mut end := b.len
		if !typed.contains('/') {
			e := b.index_any('/?#')
			if e >= 0 {
				end = e
			}
		}
		done := typed + b[typed.len..end]
		if done.len > typed.len {
			return done
		}
	}
	return none
}
