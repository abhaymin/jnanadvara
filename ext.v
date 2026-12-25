// Chrome extensions (Search's Extensions.swift and Crx.swift), the browser's
// half, as search-rs/src/ext.rs keeps it. shared/ext.js is the page half
// (chrome.*); this is the Chrome Web Store install with Crx.swift's checks,
// the extension's files served from search-ext://, storage, and the routes
// messages, ports and events take between pages (their content scripts run
// in WebKit's `search-extensions` script world), the background page and the popup.
module main

import os
import json2
import crypto.sha256
import crypto.rand
import compress.szip

// Releases carry OpenSSL's part themselves (-d own_crypto): systems have version 3 or 4, and a build fits only one.
$if own_crypto ? {
	#flag -l:libcrypto.a -Wl,--exclude-libs,ALL
} $else {
	#flag -lcrypto
}
#include <openssl/evp.h>
#include <openssl/x509.h>

fn C.d2i_PUBKEY(a voidptr, pp &&u8, length i64) voidptr
fn C.EVP_PKEY_free(k voidptr)
fn C.EVP_PKEY_get_base_id(k voidptr) int
fn C.EVP_MD_CTX_new() voidptr
fn C.EVP_MD_CTX_free(c voidptr)
fn C.EVP_sha256() voidptr
fn C.EVP_DigestVerifyInit(c voidptr, pctx voidptr, md voidptr, e voidptr, k voidptr) int
fn C.EVP_DigestVerify(c voidptr, sig &u8, siglen uint, tbs &u8, tbslen uint) int

const ext_js = $embed_file('shared/ext.js').to_string()
// The Chrome the store is told it is talking to (Crx.chromeVersion).
const chrome_version = '156.0.0.0'
const ext_world = 'search-extensions'
const no_receiver = 'Could not establish connection. Receiving end does not exist.'
const bad_signature = "The extension's signature doesn't hold up"
// What only an extension's own pages may ask for.
const own_ops = ['tabs.send', 'tabs.query', 'tabs.get', 'tabs.create', 'tabs.update', 'tabs.remove',
	'tabs.reload', 'action.set', 'action.get', 'action.open', 'scripting.run', 'scripting.css',
	'notify', 'runtime.reload']

const ext_css = '
.extcard {
  background-color: @ground; border: 1px solid @hairline; border-radius: 8px;
  box-shadow: 0 8px 28px rgba(0, 0, 0, 0.22);
}
button.door.live { background-color: @wash; }
label.badge {
  background-color: #d93025; color: #ffffff; font-size: 8.5px; font-weight: bold;
  border-radius: 4px; padding: 0 3px;
}
.card.panel entry.small { min-height: 30px; font-size: 13px; background-color: @wash; border-radius: 8px; }
'

// One installed extension, as extensions.json keeps it.
struct Installed {
mut:
	id         string
	name       string
	version    string
	enabled    bool
	from_store bool
	pinned     bool
	source     string // for one loaded from a folder: that folder
}

// A content script, read once: its manifest entry, its js and its css.
struct ExtScript {
	entry json2.Any
	js    string
	css   string
}

// A running extension.
@[heap]
struct Ext {
mut:
	info       Installed
	manifest   json2.Any
	messages   json2.Any
	lang       string
	badge      string
	title      string
	popup      string
	icon       voidptr // its GdkPixbuf, a ref of ours
	background voidptr // its hidden WebKitWebView, a ref of ours
	fresh      bool    // just installed: its background hears runtime.onInstalled once loaded
	scripts    []ExtScript
	open       []string // web_accessible_resources: what a web page may load
}

// What a message came from, and so where an answer goes: a tab, or an extension's background or popup.
struct Ctx {
	kind string // tab, bg, popup
	tab  u64
	ext  string
}

struct Port {
	a Ctx
	z Ctx
}

struct Popup {
	ext  string
	view voidptr
	card voidptr
mut:
	w int // the size its page asks for, at most 800 × 600
	h int
}

@[heap]
struct Area {
mut:
	items map[string]json2.Any
}

// A store install, finished off the window's thread.
struct Fetched {
	id    string
	error string
}

fn ext_dir() string {
	return os.join_path(home(), 'extensions')
}

// ---- JSON, as ext.js sends it ----

fn jat(a json2.Any, key string) json2.Any {
	if a is map[string]json2.Any {
		return a[key] or { json2.null }
	}
	return json2.null
}

fn jstr(a json2.Any) string {
	return if a is string { a } else { '' }
}

fn jmap(a json2.Any) map[string]json2.Any {
	return if a is map[string]json2.Any { a } else { map[string]json2.Any{} }
}

fn jarr(a json2.Any) []json2.Any {
	return if a is []json2.Any { a } else { []json2.Any{} }
}

fn jstrings(a json2.Any) []string {
	return jarr(a).filter(it is string).map(jstr(it))
}

fn jbool(a json2.Any) ?bool {
	return if a is bool { a } else { none }
}

fn jnum(a json2.Any) ?f64 {
	if a is string || a is bool || a is json2.Null || a is []json2.Any || a is map[string]json2.Any {
		return none
	}
	return a.f64()
}

fn jid(a json2.Any) ?u64 {
	n := jnum(a) or { return none }
	return if n >= 0 { u64(n) } else { none }
}

fn lookup(m map[string]json2.Any, key string) ?json2.Any {
	return m[key] or { return none }
}

fn (c Ctx) any() json2.Any {
	mut m := map[string]json2.Any{}
	if c.kind == 'tab' {
		m['tab'] = i64(c.tab)
	} else {
		m[c.kind] = c.ext
	}
	return json2.Any(m)
}

fn ctx_of(a json2.Any) ?Ctx {
	if t := jid(jat(a, 'tab')) {
		return Ctx{'tab', t, ''}
	}
	for kind in ['bg', 'popup'] {
		e := jstr(jat(a, kind))
		if e != '' {
			return Ctx{kind, 0, e}
		}
	}
	return none
}

fn bg_ctx(id string) Ctx {
	return Ctx{'bg', 0, id}
}

fn popup_ctx(id string) Ctx {
	return Ctx{'popup', 0, id}
}

// ---- ids ----

// An extension's id from 16 bytes, Chrome's way: each nibble a letter, a to p.
fn letters(bytes []u8) string {
	mut out := []u8{cap: bytes.len * 2}
	for b in bytes {
		out << `a` + (b >> 4)
		out << `a` + (b & 15)
	}
	return out.bytestr()
}

// The id in a Chrome Web Store link, or an id typed bare.
fn store_id(typed string) ?string {
	mut word := []u8{}
	for c in typed.bytes().map(it) {
		if c.is_letter() || c.is_digit() {
			word << c
			continue
		}
		if is_id(word) {
			return word.bytestr()
		}
		word.clear()
	}
	return if is_id(word) { word.bytestr() } else { none }
}

// An extension's own page on the Chrome Web Store: its id. The host is matched whole.
fn store_page(url string) ?string {
	h := host(url)
	on := (h == 'chromewebstore.google.com' && url.contains('/detail/'))
		|| (h == 'chrome.google.com' && url.contains('/webstore/detail/'))
	return if on { store_id(url.all_before('?').all_before('#')) } else { none }
}

fn is_id(word []u8) bool {
	return word.len == 32 && word.all(it >= `a` && it <= `p`)
}

fn ext_token() string {
	return (rand.bytes(32) or { sha256.sum('${now()}${os.getpid()}'.bytes()) }).hex()
}

// ---- reading an extension ----

fn ext_of(id string) ?&Ext {
	for e in app.exts {
		if e.info.id == id {
			return e
		}
	}
	return none
}

fn strip_bom(s string) string {
	return s.trim_string_left('\xEF\xBB\xBF')
}

fn read_json(path string) ?json2.Any {
	text := os.read_file(path) or { return none }
	return json2.decode[json2.Any](strip_bom(text)) or { return none }
}

fn read_ext(info Installed) ?&Ext {
	root := os.join_path(ext_dir(), info.id)
	manifest := read_json(os.join_path(root, 'manifest.json')) or { return none }
	lang := desktop_lang(os.getenv('LANG'))
	mut e := &Ext{
		info:     info
		manifest: manifest
		messages: locale(root, manifest, lang)
		lang:     lang
	}
	name := ext_text(e, jstr(jat(manifest, 'name')))
	e.info.name = if name == '' { info.id } else { name }
	e.info.version = jstr(jat(manifest, 'version'))
	action := if jat(manifest, 'action') is map[string]json2.Any {
		jat(manifest, 'action')
	} else {
		jat(manifest, 'browser_action')
	}
	e.popup = jstr(jat(action, 'default_popup')).trim_left('/')
	title := jstr(jat(action, 'default_title'))
	e.title = ext_text(e, if title == '' { e.info.name } else { title })
	mut icon := icon_path(jat(action, 'default_icon'))
	if icon == '' {
		icon = icon_path(jat(manifest, 'icons'))
	}
	if icon != '' {
		e.icon = ext_image(root, icon)
	}
	base := ext_base(info.id)
	for entry in jarr(jat(manifest, 'content_scripts')) {
		js := jstrings(jat(entry, 'js')).map(file_text(root, it) or { '' })
		css := jstrings(jat(entry, 'css')).map(file_text(root, it) or { '' })
		e.scripts << ExtScript{
			entry: entry
			js:    js.join('\n;\n')
			css:   css.join('\n').replace('chrome-extension://__MSG_@@extension_id__/', base)
		}
	}
	for r in jarr(jat(manifest, 'web_accessible_resources')) {
		list := if r is string { [r] } else { jstrings(jat(r, 'resources')) }
		e.open << list.map(it.trim_left('/'))
	}
	return e
}

fn file_text(root string, rel string) ?string {
	path := within(root, rel) or { return none }
	return strip_bom(os.read_file(path) or { return none })
}

// `rel` under `root`, refused if it would climb out.
fn within(root string, rel string) ?string {
	r := rel.trim_left('/')
	if r.contains('\0') || r.split('/').any(it == '..') {
		return none
	}
	return os.join_path(root, r)
}

// The icon nearest 32 px, from a path or a {size: path} map.
fn icon_path(v json2.Any) string {
	if v is string {
		return v
	}
	mut best, mut gap := '', 1 << 30
	for k, p in jmap(v) {
		if !k.is_int() || p !is string {
			continue
		}
		d := if k.int() > 32 { k.int() - 32 } else { 32 - k.int() }
		if d < gap {
			best, gap = jstr(p), d
		}
	}
	return best
}

fn ext_image(root string, rel string) voidptr {
	path := within(root, rel) or { return unsafe { nil } }
	return C.gdk_pixbuf_new_from_file(cs(path), unsafe { nil })
}

// _locales/<lang>/messages.json, else the default locale's; keys as chrome.i18n looks them up.
fn locale(root string, manifest json2.Any, lang string) json2.Any {
	mut fallback := jstr(jat(manifest, 'default_locale'))
	if fallback == '' {
		fallback = 'en'
	}
	short := lang.all_before('-').all_before('_')
	for l in [lang.replace('-', '_'), short, fallback] {
		m := read_json(os.join_path(root, '_locales', l, 'messages.json')) or { continue }
		if m is map[string]json2.Any {
			mut out := map[string]json2.Any{}
			for k, v in m {
				out[k.to_lower()] = v
			}
			return json2.Any(out)
		}
	}
	return json2.Any(map[string]json2.Any{})
}

// "__MSG_name__" as the extension's messages say it.
fn ext_text(e &Ext, s string) string {
	if s.starts_with('__MSG_') && s.ends_with('__') && s.len > 8 {
		said_as := jstr(jat(jat(e.messages, s[6..s.len - 2].to_lower()), 'message'))
		return if said_as == '' { s } else { said_as }
	}
	return s
}

// Where the extension's files are, as a page asks for them.
fn ext_base(id string) string {
	return 'search-ext://${id}/'
}

// The page a background runs in: MV2's own page, or one made for its scripts or service worker.
fn background_page(m json2.Any) ?string {
	bg := jat(m, 'background')
	if jat(bg, 'page') is string {
		return none
	}
	head := '<!doctype html><meta charset=utf-8>'
	sw := jstr(jat(bg, 'service_worker'))
	if sw != '' {
		return head + script_tag(sw, jstr(jat(bg, 'type')) == 'module')
	}
	scripts := jat(bg, 'scripts')
	if scripts !is []json2.Any {
		return none
	}
	return head + jstrings(scripts).map(script_tag(it, false)).join('')
}

fn script_tag(src string, module bool) string {
	kind := if module { ' type="module"' } else { '' }
	return '<script src="/${src.trim_left('/')}"${kind}></script>'
}

fn background_url(e &Ext) ?string {
	page := jstr(jat(jat(e.manifest, 'background'), 'page'))
	if page != '' {
		return ext_base(e.info.id) + page.trim_left('/')
	}
	background_page(e.manifest) or { return none }
	// At the extension's root: a bundler that finds its chunks from the page's address
	// (webpack's automatic publicPath) then looks in the right folder.
	return ext_base(e.info.id) + '_search_background.html'
}

// ---- the scheme ----

fn mime(path string) string {
	return match os.file_ext(path).to_lower() {
		'.html', '.htm' { 'text/html; charset=utf-8' }
		'.js', '.mjs' { 'text/javascript; charset=utf-8' }
		'.css' { 'text/css; charset=utf-8' }
		'.json' { 'application/json' }
		'.png' { 'image/png' }
		'.jpg', '.jpeg' { 'image/jpeg' }
		'.gif' { 'image/gif' }
		'.svg' { 'image/svg+xml' }
		'.webp' { 'image/webp' }
		'.ico' { 'image/x-icon' }
		'.woff' { 'font/woff' }
		'.woff2' { 'font/woff2' }
		'.ttf' { 'font/ttf' }
		'.wasm' { 'application/wasm' }
		else { 'text/plain; charset=utf-8' }
	}
}

// search-ext://id/path: the extension's file. To a web page (`pages` set), only
// what the extension lets pages load, and its own pages when opened as a tab.
fn on_ext_scheme(req voidptr, pages voidptr) {
	rest := vstr(C.webkit_uri_scheme_request_get_uri(req)).all_after('://')
	id := rest.all_before('/')
	path := if rest.contains('/') {
		percent_decode(rest.all_after('/').all_before('?').all_before('#'))
	} else {
		''
	}
	e := ext_of(id) or {
		scheme_answer(req, 404, '', [])
		return
	}
	// WebKit gives a custom scheme no Referer, so what asks is told by the page it is for:
	// a tab showing this extension's own page may have all of it, any other page only
	// what the extension lets pages load.
	if pages != unsafe { nil } {
		v := C.webkit_uri_scheme_request_get_web_view(req)
		own := v != unsafe { nil } && vstr(C.webkit_web_view_get_uri(v)).starts_with(ext_base(id))
		if !own && !e.open.any(glob(it, path)) {
			scheme_answer(req, 403, '', [])
			return
		}
	}
	if path == '_search_background.html' {
		if page := background_page(e.manifest) {
			scheme_answer(req, 200, mime(path), page.bytes())
			return
		}
	} else if p := within(os.join_path(ext_dir(), id), path) {
		if os.is_file(p) {
			body := os.read_bytes(p) or { []u8{} }
			scheme_answer(req, 200, mime(path), body)
			return
		}
	}
	scheme_answer(req, 404, '', [])
}

fn scheme_answer(req voidptr, status int, kind string, body []u8) {
	bytes := C.g_bytes_new(body.data, uint(body.len))
	stream := C.g_memory_input_stream_new_from_bytes(bytes)
	C.g_bytes_unref(bytes)
	r := C.webkit_uri_scheme_response_new(stream, i64(body.len))
	C.webkit_uri_scheme_response_set_status(r, u32(status), unsafe { nil })
	if kind != '' {
		C.webkit_uri_scheme_response_set_content_type(r, cs(kind))
	}
	headers := C.soup_message_headers_new(C.SOUP_MESSAGE_HEADERS_RESPONSE)
	C.soup_message_headers_append(headers, c'Access-Control-Allow-Origin', c'*')
	C.webkit_uri_scheme_response_set_http_headers(r, headers)
	C.webkit_uri_scheme_request_finish_with_response(req, r)
	C.g_object_unref(r)
	C.g_object_unref(stream)
}

fn percent_decode(s string) string {
	b := s.bytes()
	mut out := []u8{cap: b.len}
	mut i := 0
	for i < b.len {
		if b[i] == `%` && i + 2 < b.len && b[i + 1].is_hex_digit() && b[i + 2].is_hex_digit() {
			out << hex_value(b[i + 1]) << 4 | hex_value(b[i + 2])
			i += 3
			continue
		}
		out << b[i]
		i++
	}
	return out.bytestr()
}

fn hex_value(c u8) u8 {
	return if c <= `9` { c - `0` } else { (c | 0x20) - `a` + 10 }
}

// web_accessible_resources' globs: * is anything.
fn glob(pattern string, path string) bool {
	parts := pattern.split('*')
	if parts.len == 1 {
		return pattern == path
	}
	mut rest := path
	for i, part in parts {
		if i == 0 {
			if !rest.starts_with(part) {
				return false
			}
			rest = rest[part.len..]
		} else if i == parts.len - 1 {
			return rest.ends_with(part)
		} else {
			at := rest.index(part) or { return false }
			rest = rest[at + part.len..]
		}
	}
	return true
}

// A tab's address against Chrome's match patterns (tabs.query's url).
fn matches_pattern(p string, url string) bool {
	if p == '<all_urls>' {
		return url.starts_with('http') || url.starts_with('file:')
	}
	if !p.contains('://') || !url.contains('://') {
		return false
	}
	scheme, rest := p.all_before('://'), p.all_after('://')
	slash := rest.index('/') or { rest.len }
	phost, ppath := rest[..slash], rest[slash..]
	us, urest := url.all_before('://'), url.all_after('://')
	uhost := host(url)
	uslash := urest.index('/') or { urest.len }
	upath := urest[uslash..]
	scheme_ok := if scheme == '*' { us == 'http' || us == 'https' } else { scheme == us }
	host_ok := phost == '*' || phost == uhost
		|| (phost.starts_with('*.') && (uhost == phost[2..] || uhost.ends_with('.' + phost[2..])))
	return scheme_ok && host_ok && glob(if ppath == '' { '/*' } else { ppath }, if upath == '' {
		'/'
	} else {
		upath
	})
}

// The scheme for web pages (pages = true) and extension pages, once per context.
fn register_scheme(context voidptr, pages bool) {
	C.webkit_web_context_register_uri_scheme(context, c'search-ext', on_ext_scheme, if pages {
		ptr(1)
	} else {
		unsafe { nil }
	}, unsafe { nil })
	sm := C.webkit_web_context_get_security_manager(context)
	C.webkit_security_manager_register_uri_scheme_as_secure(sm, c'search-ext')
	// A page (or a content script, which fetches as the page) may fetch an extension's
	// web_accessible_resources, as Chrome allows; the handler refuses everything else.
	C.webkit_security_manager_register_uri_scheme_as_cors_enabled(sm, c'search-ext')
}

// Chrome's user agent: some extensions take WebKit's for Safari and go down Safari's paths.
fn chrome_user_agent() string {
	return 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/${chrome_version} Safari/537.36'
}

// The hosts an extension was granted (MV3 host_permissions, MV2 URL patterns among permissions),
// as WebKit's CORS allowlist patterns: Chrome lets an extension's own pages reach them without CORS.
fn cors_allowlist(m json2.Any) []string {
	mut out := []string{}
	for key in ['host_permissions', 'permissions', 'optional_host_permissions'] {
		for p in jstrings(jat(m, key)) {
			mut scheme := '*'
			mut rest := '*/*'
			if p != '<all_urls>' {
				if !p.contains('://') {
					continue
				}
				scheme = p.all_before('://')
				rest = p.all_after('://')
				if scheme !in ['*', 'http', 'https'] || !rest.contains('/') {
					continue
				}
			}
			for s in if scheme == '*' { ['http', 'https'] } else { [scheme] } {
				pat := '${s}://${rest}'
				if pat !in out {
					out << pat
				}
			}
		}
	}
	return out
}

// The context extensions' own pages run in, with storage of their own.
fn ext_context() voidptr {
	if app.ext_context == unsafe { nil } {
		app.ext_context = C.search_ext_context(cs(os.join_path(home(), 'extension-data')),
			cs(os.join_path(home(), 'extension-cache')))
		register_scheme(app.ext_context, false)
	}
	return app.ext_context
}

// Once, before any page: what is installed, and the scheme for web pages.
fn ext_init() {
	app.ext_token = ext_token()
	app.ext_done = chan Fetched{cap: 16}
	list := json2.decode[[]Installed](read_file('extensions.json')) or { []Installed{} }
	for info in list {
		if e := read_ext(info) {
			app.exts << e
		}
	}
	register_scheme(app.context, true)
	connect(app.stage, 'get-child-position', on_stage_child_position, unsafe { nil })
}

fn ext_save() {
	save('extensions.json', app.exts.map(it.info))
}

// ---- in every page ----

// A content script for WebKit to inject itself, only where its patterns match.
struct Injected {
	source     string
	main       bool // "world": "MAIN": in the page's own world, without chrome.*, as Chrome runs it
	all_frames bool
	start      bool
	allow      []string
	block      []string
}

fn setup_of(e &Ext) json2.Any {
	return json2.Any({
		'id':       json2.Any(e.info.id)
		'base':     ext_base(e.info.id)
		'manifest': e.manifest
		'messages': e.messages
		'lang':     e.lang
	})
}

// Every enabled extension's content scripts, as WebKit's user scripts with allow lists.
fn injected(private bool) []Injected {
	mut out := []Injected{}
	if private {
		return out
	}
	for e in app.exts.filter(it.info.enabled) {
		for s in e.scripts {
			run_at := jstr(jat(s.entry, 'run_at'))
			when := if run_at == '' { 'document_idle' } else { run_at }
			info := json2.Any({
				'token':  json2.Any(app.ext_token)
				'ext':    e.info.id
				'run_at': when
				'css':    s.css
			})
			run := if s.js.trim_space() == '' {
				'null'
			} else {
				'function (chrome, browser) {\n' + s.js + '\n}'
			}
			in_main := jstr(jat(s.entry, 'world')) == 'MAIN'
			allow := jstrings(jat(s.entry, 'matches'))
			out << Injected{
				source:     if in_main {
					s.js
				} else {
					'window.__searchExt && window.__searchExt.runScript(' + info.json_str() + ', ' +
						run + ');'
				}
				main:       in_main
				all_frames: (jbool(jat(s.entry, 'all_frames')) or { false })
				start:      when == 'document_start'
				allow:      if '<all_urls>' in allow { []string{} } else { allow }
				block:      jstrings(jat(s.entry, 'exclude_matches'))
			}
		}
	}
	return out
}

// The shim for a tab's script world: the extensions' setup, then ext.js. WebKit
// injects the scripts themselves by pattern, so __searchExtScripts is empty.
fn page_script(private bool) string {
	live := app.exts.filter(it.info.enabled && it.scripts.len > 0)
	if private || live.len == 0 {
		return ''
	}
	setup := json2.Any({
		'token': json2.Any(app.ext_token)
		'os':    'linux'
		'exts':  json2.Any(live.map(setup_of(it)))
	})
	return 'window.__searchExtSetup = ${setup.json_str()};\nwindow.__searchExtScripts = [];\n' +
		ext_js
}

fn user_script(ucm voidptr, source string, all_frames bool, start bool, allow []string, block []string, own_world bool) {
	mut a := allow.map(cs(it))
	a << &char(unsafe { nil })
	mut b := block.map(cs(it))
	b << &char(unsafe { nil })
	frames := if all_frames {
		int(C.WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES)
	} else {
		int(C.WEBKIT_USER_CONTENT_INJECT_TOP_FRAME)
	}
	when := if start {
		int(C.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START)
	} else {
		int(C.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END)
	}
	al := if allow.len == 0 { unsafe { nil } } else { voidptr(a.data) }
	bl := if block.len == 0 { unsafe { nil } } else { voidptr(b.data) }
	s := if own_world {
		C.webkit_user_script_new_for_world(cs(source), frames, when, cs(ext_world),
			al, bl)
	} else {
		C.webkit_user_script_new(cs(source), frames, when, al, bl)
	}
	C.webkit_user_content_manager_add_script(ucm, s)
	C.webkit_user_script_unref(s)
}

// A tab's page: the extensions' content scripts in their own world, whose messages come back here.
fn ext_wire_tab(ucm voidptr, id u64, private bool) {
	shim := page_script(private)
	if shim == '' {
		return
	}
	// Once per page: wired again when an extension comes or goes, it keeps its one handler.
	if C.g_object_get_data(ucm, c'ext-wired') == unsafe { nil } {
		C.webkit_user_content_manager_register_script_message_handler_in_world(ucm,
			c'searchExt', cs(ext_world))
		connect(ucm, 'script-message-received::searchExt', on_ext_tab_message, ptr(id))
		C.g_object_set_data(ucm, c'ext-wired', ptr(1))
	}
	user_script(ucm, shim, true, true, [], [], true)
	for s in injected(private) {
		user_script(ucm, s.source, s.all_frames, s.start, s.allow, s.block, !s.main)
	}
}

// The open pages' scripts again, so an extension added, turned on or off, or removed counts
// from each page's next load, not only in pages opened after.
fn ext_rewire() {
	for v in views() {
		t := tab(get_id(v)) or { continue }
		ucm := C.webkit_web_view_get_user_content_manager(v)
		add_scripts(ucm)
		ext_wire_tab(ucm, t.id, t.private)
	}
}

fn on_ext_tab_message(_ voidptr, result voidptr, data voidptr) {
	ext_message(Ctx{'tab', num(data), ''}, said(result))
}

// ---- an extension's own pages ----

fn ext_page(id string, kind string, url string) voidptr {
	e := ext_of(id) or { return unsafe { nil } }
	setup := json2.Any({
		'token': json2.Any(app.ext_token)
		'os':    'linux'
		'kind':  if kind == 'bg' { 'background' } else { 'popup' }
		'id':    id
		'exts':  json2.Any([setup_of(e)])
	})
	// Only the extension's own frames get the setup, not a web page framed in one.
	script := "if (location.href.indexOf('${ext_base(id)}') === 0) window.__searchExtSetup = " +
		setup.json_str() + ';\n' + ext_js
	ucm := C.webkit_user_content_manager_new()
	user_script(ucm, script, true, true, [], [], false)
	set_str(ucm, c'ctx', '${kind} ${id}')
	C.webkit_user_content_manager_register_script_message_handler(ucm, c'searchExt')
	connect(ucm, 'script-message-received::searchExt', on_ext_page_message, unsafe { nil })
	v := C.search_web_view(ucm, ext_context(), unsafe { nil })
	C.g_object_ref_sink(v)
	C.g_object_unref(ucm)
	s := C.webkit_web_view_get_settings(v)
	C.webkit_settings_set_enable_developer_extras(s, 1)
	// SEARCH_CONSOLE: an extension page's console, written out, for whoever is working on Search.
	C.webkit_settings_set_enable_write_console_messages_to_stdout(s, gb(os.getenv('SEARCH_CONSOLE') != ''))
	// Chrome to the extension: its user agent, and the hosts it was granted reachable across origins.
	C.webkit_settings_set_user_agent(s, cs(chrome_user_agent()))
	allow := cors_allowlist(e.manifest)
	mut list := unsafe { []voidptr{len: allow.len + 1} } // null-terminated
	for i, a in allow {
		list[i] = voidptr(cs(a))
	}
	C.webkit_web_view_set_cors_allowlist(v, unsafe { &&char(list.data) })
	set_str(v, c'ctx', '${kind} ${id}')
	connect(v, 'load-changed', on_ext_page_load, unsafe { nil })
	connect(v, 'create', on_ext_page_create, unsafe { nil })
	connect(v, 'draw', on_view_draw, unsafe { nil })
	C.webkit_web_view_load_uri(v, cs(url))
	return v
}

fn ctx_named(text string) Ctx {
	return Ctx{text.all_before(' '), 0, text.all_after(' ')}
}

fn on_ext_page_message(ucm voidptr, result voidptr, _ voidptr) {
	ext_message(ctx_named(get_str(ucm, c'ctx')), said(result))
}

// A background page has loaded: tell it whether it was just installed.
fn on_ext_page_load(v voidptr, event int, _ voidptr) {
	ctx := ctx_named(get_str(v, c'ctx'))
	if event != C.WEBKIT_LOAD_FINISHED || ctx.kind != 'bg' {
		return
	}
	mut e := ext_of(ctx.ext) or { return }
	if e.background != v {
		return
	}
	if e.fresh {
		e.fresh = false
		ext_event(ctx.ext, 'runtime.onInstalled', json2.Any([json2.Any({
			'reason': json2.Any('install')
		})]))
	} else {
		ext_event(ctx.ext, 'runtime.onStartup', json2.Any([]json2.Any{}))
	}
}

// A new window from an extension's page is a tab.
fn on_ext_page_create(_ voidptr, action voidptr, _ voidptr) voidptr {
	url := vstr(C.webkit_uri_request_get_uri(C.webkit_navigation_action_get_request(action)))
	if url != '' {
		show_tab(new_tab(url, false, 0))
	}
	return unsafe { nil }
}

fn drop_ext_view(v voidptr) {
	if v != unsafe { nil } {
		C.gtk_widget_destroy(v)
		C.g_object_unref(v)
	}
}

// Every enabled extension's background, once the window is up.
fn on_ext_start(_ voidptr) int {
	for e in app.exts.filter(it.info.enabled) {
		run_background(e.info.id)
	}
	ext_buttons()
	return 0
}

fn run_background(id string) {
	mut e := ext_of(id) or { return }
	drop_ext_view(e.background)
	e.background = unsafe { nil }
	url := background_url(e) or { return }
	// Set before it loads, so its load is known to be this one's.
	e.background = ext_page(id, 'bg', url)
}

fn popup_for(id string) bool {
	return app.popup != unsafe { nil } && app.popup.ext == id
}

// The extension's button: its popup, or action.onClicked in its background.
fn ext_click(id string) {
	if popup_for(id) {
		close_popup()
		return
	}
	close_popup()
	e := ext_of(id) or { return }
	if e.popup == '' {
		ext_event(id, 'action.onClicked', json2.Any([tab_info(active_id())]))
		return
	}
	open_card(id, ext_base(id) + e.popup, 360, 480)
}

// The popup (or options) over the page, as Chrome draws one: the page alone, beside the
// column's foot (top right when tabs are across the top), on a hairline and a soft shadow.
// Esc, the button again or a press anywhere on the page puts it away.
fn open_card(id string, url string, w int, h int) {
	ext_of(id) or { return }
	v := ext_page(id, 'popup', url)
	if v == unsafe { nil } {
		return
	}
	card := vbox(0)
	add_class(card, 'extcard')
	pack(card, v, true, 0)
	C.gtk_overlay_add_overlay(app.stage, card)
	// Over the page and the peek, under the field and the other cards.
	C.gtk_overlay_reorder_overlay(app.stage, card, 1)
	C.gtk_widget_show_all(card)
	C.gtk_widget_grab_focus(v)
	app.popup = &Popup{id, v, card, w, h}
	ext_buttons()
}

// The card's place in the stage: a web view would take all the room it is offered,
// so the card is given exactly its page's size (and its hairline), never its natural size.
fn on_stage_child_position(stage voidptr, w voidptr, mut a C.GtkAllocation, _ voidptr) int {
	if app.popup == unsafe { nil } || w != app.popup.card {
		return 0
	}
	sw := C.gtk_widget_get_allocated_width(stage)
	sh := C.gtk_widget_get_allocated_height(stage)
	top := app.settings.layout == 'top'
	right := top || app.settings.side_position == 'right'
	a.width = app.popup.w + 2
	a.height = app.popup.h + 2
	a.x = if right { sw - 10 - a.width } else { 10 }
	a.y = if top { 10 } else { sh - 10 - a.height }
	if a.x < 0 {
		a.x = 0
	}
	if a.y < 0 {
		a.y = 0
	}
	return 1
}

fn close_popup() {
	if app.popup == unsafe { nil } {
		return
	}
	p := app.popup
	app.popup = unsafe { nil }
	C.gtk_widget_destroy(p.card)
	C.g_object_unref(p.view)
	ext_buttons()
	v := view_of(active_id())
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
}

// ---- messages from the shim ----

fn deliver(ctx Ctx, packet map[string]json2.Any) {
	mut pk := packet.clone()
	pk['token'] = app.ext_token
	run_in(ctx, 'window.__searchExt && window.__searchExt.deliver(' + json2.Any(pk).json_str() + ')')
}

fn run_in(ctx Ctx, js string) {
	match ctx.kind {
		'tab' {
			v := view_of(ctx.tab)
			if v != unsafe { nil } {
				C.webkit_web_view_evaluate_javascript(v, cs(js), -1, voidptr(cs(ext_world)),
					unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
			}
		}
		'bg' {
			e := ext_of(ctx.ext) or { return }
			if e.background != unsafe { nil } {
				C.webkit_web_view_evaluate_javascript(e.background, cs(js), -1, unsafe { nil },
					unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
			}
		}
		else {
			if popup_for(ctx.ext) {
				C.webkit_web_view_evaluate_javascript(app.popup.view, cs(js), -1, unsafe { nil },
					unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
			}
		}
	}
}

// An event for an extension's background (and its popup), as Chrome fires it.
fn ext_event(id string, name string, args json2.Any) {
	packet := {
		'kind': json2.Any('event')
		'ext':  id
		'name': name
		'args': args
	}
	deliver(bg_ctx(id), packet)
	deliver(popup_ctx(id), packet)
}

// Every running background hears it (tabs.onUpdated and the like).
fn ext_broadcast(name string, args json2.Any) {
	for e in app.exts.filter(it.background != unsafe { nil }) {
		ext_event(e.info.id, name, args)
	}
}

// A tab's page has loaded.
fn ext_tab_loaded(id u64) {
	t := tab(id) or { return }
	if t.private {
		return
	}
	ext_broadcast('tabs.onUpdated', json2.Any([json2.Any(i64(id)), json2.Any({
		'status': json2.Any('complete')
		'url':    t.url
	}), tab_info(id)]))
}

fn reply(to Ctx, n json2.Any, value json2.Any, error string) {
	mut packet := {
		'kind':  json2.Any('answer')
		'n':     n
		'value': value
	}
	if value is json2.Null {
		packet['none'] = true
	}
	if error != '' {
		packet['error'] = error
	}
	deliver(to, packet)
}

// The tabs on screen: the selected one, or a split's two.
fn shown_ids() []u64 {
	return cur().shown()
}

fn tab_info(id u64) json2.Any {
	t := tab(id) or { return json2.null }
	on := id in shown_ids()
	at := order().index(id)
	return json2.Any({
		'id':              json2.Any(i64(id))
		'index':           if at < 0 { 0 } else { at }
		'windowId':        1
		'active':          on
		'highlighted':     on
		'pinned':          t.pinned
		'incognito':       t.private
		'url':             t.url
		'pendingUrl':      t.url
		'title':           t.title
		'status':          'complete'
		'favIconUrl':      ''
		'discarded':       t.view == unsafe { nil }
		'autoDiscardable': true
		'groupId':         if t.group == 0 { -1 } else { t.group }
		'audible':         false
		'mutedInfo':       json2.Any({
			'muted': json2.Any(false)
		})
		'width':           1280
		'height':          800
		'selected':        on
	})
}

// A storage area (local, sync, session), kept in a file of its own for local and sync.
fn ext_area(id string, area string) &Area {
	key := '${id}/${area}'
	if a := app.ext_areas[key] {
		return a
	}
	kept := if area == 'session' || area == 'managed' {
		json2.Any(json2.null)
	} else {
		json2.decode[json2.Any](read_file('extensions/${id}.${area}.json')) or { json2.null }
	}
	a := &Area{
		items: jmap(kept)
	}
	app.ext_areas[key] = a
	return a
}

fn ext_keep(id string, area string) {
	if area == 'local' || area == 'sync' {
		write_file('extensions/${id}.${area}.json', json2.Any(ext_area(id, area).items).json_str())
	}
}

fn note_change(mut changes map[string]json2.Any, key string, old ?json2.Any, new ?json2.Any) {
	mut c := map[string]json2.Any{}
	mut before, mut after := '', ''
	if o := old {
		c['oldValue'] = o
		before = '=' + o.json_str()
	}
	if v := new {
		c['newValue'] = v
		after = '=' + v.json_str()
	}
	if before != after {
		changes[key] = json2.Any(c)
	}
}

// Where a change to an extension's storage is heard: its background, its popup, every page.
fn contexts(id string) []Ctx {
	mut out := [bg_ctx(id), popup_ctx(id)]
	mut all := []&Tab{}
	for s in app.spaces {
		all << s.tabs
	}
	if app.peek != unsafe { nil } {
		all << app.peek
	}
	for t in all {
		if t.view != unsafe { nil } && !t.private {
			out << Ctx{'tab', t.id, ''}
		}
	}
	return out
}

// chrome.runtime.MessageSender for a packet `p` from `from`: a tab's page, or which of
// the extension's own pages (its address, kept only when it is the extension's).
fn sender(id string, from Ctx, p json2.Any) json2.Any {
	if from.kind == 'tab' {
		url := (tab(from.tab) or { &Tab{} }).url
		return json2.Any({
			'id':      json2.Any(id)
			'tab':     tab_info(from.tab)
			'frameId': 0
			'url':     url
			'origin':  origin_of(url)
		})
	}
	own := ext_base(id)
	given := jstr(jat(p, 'url'))
	return json2.Any({
		'id':     json2.Any(id)
		'url':    if given.starts_with(own) { given } else { own }
		'origin': own.trim_right('/')
	})
}

fn origin_of(url string) string {
	if !url.contains('://') {
		return ''
	}
	rest := url.all_after('://')
	return url.all_before('://') + '://' + rest.all_before('/')
}

// An address an extension gives relative to itself, made whole.
fn absolute(id string, url string) string {
	if url.contains('://') || url.starts_with('about:') || url.starts_with('data:') || url == '' {
		return url
	}
	return ext_base(id) + url.trim_left('/')
}

// A path an extension's page gives (setIcon's), as a path from its root: relative
// to the page, as Chrome reads it, so `../icons/a.png` from `_search/` is `icons/a.png`.
fn relative_to(page string, base string, path string) string {
	if path.starts_with('/') || !page.starts_with(base) {
		return path
	}
	mut parts := page[base.len..].all_before('?').split('/')
	parts.delete_last()
	for part in path.split('/') {
		if part == '..' {
			if parts.len == 0 {
				return path
			}
			parts.delete_last()
		} else if part != '.' {
			parts << part
		}
	}
	return parts.join('/')
}

fn area_of(p json2.Any) string {
	a := jstr(jat(p, 'area'))
	return if a == '' { 'local' } else { a }
}

fn message_packet(id string, from Ctx, p json2.Any, n json2.Any) map[string]json2.Any {
	return {
		'kind':   json2.Any('message')
		'ext':    id
		'msg':    jat(p, 'msg')
		'sender': sender(id, from, p)
		'reply':  json2.Any({
			'to': from.any()
			'n':  n
		})
	}
}

// One packet from ext.js, from a tab (content scripts) or an extension's own page.
fn ext_message(from Ctx, body string) {
	p := json2.decode[json2.Any](body) or { return }
	if jstr(jat(p, 'token')) != app.ext_token {
		return
	}
	id := jstr(jat(p, 'ext'))
	// An extension's page speaks only for itself; a tab only for what is running in it.
	if from.kind == 'tab' {
		t := tab(from.tab) or { return }
		if t.private {
			return
		}
	} else if from.ext != id {
		return
	}
	mut e := ext_of(id) or { return }
	if !e.info.enabled {
		return
	}
	own := from.kind != 'tab'
	n := jat(p, 'n')
	op := jstr(jat(p, 'op'))
	if !own && op in own_ops {
		reply(from, n, json2.null, "${op} isn't supported in Jñānadvāra")
		return
	}
	match op {
		'storage.get' {
			all := ext_area(id, area_of(p)).items
			keys := jat(p, 'keys')
			mut out := map[string]json2.Any{}
			if keys is json2.Null {
				out = all.clone()
			} else if keys is string {
				if v := lookup(all, keys) {
					out[keys] = v
				}
			} else if keys is []json2.Any {
				for k in jstrings(keys) {
					if v := lookup(all, k) {
						out[k] = v
					}
				}
			} else if keys is map[string]json2.Any {
				for k, d in keys {
					out[k] = all[k] or { d }
				}
			}
			reply(from, n, json2.Any(out), '')
		}
		'storage.set', 'storage.remove', 'storage.clear' {
			area := area_of(p)
			if area == 'managed' {
				reply(from, n, json2.null, 'This storage area is read-only')
				return
			}
			mut a := ext_area(id, area)
			mut changes := map[string]json2.Any{}
			if op == 'storage.set' {
				for k, v in jmap(jat(p, 'items')) {
					note_change(mut changes, k, lookup(a.items, k), v)
					a.items[k] = v
				}
			} else if op == 'storage.remove' {
				for k in jstrings(jat(p, 'keys')) {
					note_change(mut changes, k, lookup(a.items, k), none)
					a.items.delete(k)
				}
			} else {
				for k, old in a.items {
					note_change(mut changes, k, old, none)
				}
				a.items = map[string]json2.Any{}
			}
			ext_keep(id, area)
			reply(from, n, json2.null, '')
			if changes.len > 0 {
				packet := {
					'kind':    json2.Any('changed')
					'ext':     id
					'area':    area
					'changes': json2.Any(changes)
				}
				for ctx in contexts(id) {
					deliver(ctx, packet)
				}
			}
		}
		'storage.bytes' {
			reply(from, n, json2.Any(json2.Any(ext_area(id, area_of(p)).items).json_str().len),
				'')
		}
		'storage.keys' {
			keys := ext_area(id, area_of(p)).items.keys().map(json2.Any(it))
			reply(from, n, json2.Any(keys), '')
		}
		// runtime.sendMessage: from a tab or the popup to the background; from the background to the popup.
		'send' {
			to := if from.kind == 'bg' {
				popup_ctx(id)
			} else if e.background != unsafe { nil } {
				bg_ctx(id)
			} else {
				popup_ctx(id)
			}
			if to.kind == 'popup' && (!popup_for(id) || to == from) {
				reply(from, n, json2.null, no_receiver)
				return
			}
			deliver(to, message_packet(id, from, p, n))
		}
		'tabs.send' {
			t := jid(jat(p, 'tab')) or { 0 }
			if view_of(t) == unsafe { nil } {
				reply(from, n, json2.null, no_receiver)
				return
			}
			deliver(Ctx{'tab', t, ''}, message_packet(id, from, p, n))
		}
		'reply' {
			back := jat(p, 'reply')
			to := ctx_of(jat(back, 'to')) or { return }
			none_ := jbool(jat(p, 'none')) or { false }
			value := if none_ { json2.Any(json2.null) } else { jat(p, 'value') }
			reply(to, jat(back, 'n'), value, jstr(jat(p, 'error')))
		}
		'connect' {
			port := jstr(jat(p, 'port'))
			given := jid(jat(p, 'tab')) or { 0 }
			to := if own && jat(p, 'tab') !is json2.Null {
				Ctx{'tab', given, ''}
			} else if from.kind == 'bg' {
				popup_ctx(id)
			} else {
				bg_ctx(id)
			}
			app.ext_ports[port] = Port{from, to}
			deliver(to, {
				'kind':   json2.Any('connect')
				'ext':    id
				'port':   port
				'name':   jat(p, 'name')
				'sender': sender(id, from, p)
			})
		}
		// A manager's desktop app: only from an extension's own pages, as in Chrome.
		'native.connect', 'native.send' {
			if own {
				native_open(id, from, op, p)
			}
		}
		'port.post', 'port.close' {
			port := jstr(jat(p, 'port'))
			if port in app.ext_natives {
				if op == 'port.close' {
					native_close(port)
				} else if !native_write(port, jat(p, 'msg')) {
					native_close(port)
					native_failed(from, false, n, id, port, 'Error when communicating with the native messaging host.')
				}
				return
			}
			ends := app.ext_ports[port] or { return }
			to := if ends.a == from { ends.z } else { ends.a }
			if op == 'port.close' {
				app.ext_ports.delete(port)
				deliver(to, {
					'kind': json2.Any('portClosed')
					'ext':  id
					'port': port
				})
			} else {
				deliver(to, {
					'kind': json2.Any('port')
					'ext':  id
					'port': port
					'msg':  jat(p, 'msg')
				})
			}
		}
		'tabs.query' {
			info := jat(p, 'info')
			shown := shown_ids()
			u := jat(info, 'url')
			urls := if u is string { [u] } else { jstrings(u) }
			mut found := []json2.Any{}
			for t in order() {
				x := tab(t) or { continue }
				if a := jbool(jat(info, 'active')) {
					if a != (t in shown) {
						continue
					}
				}
				if pin := jbool(jat(info, 'pinned')) {
					if pin != x.pinned {
						continue
					}
				}
				if urls.len > 0 && !urls.any(matches_pattern(it, x.url)) {
					continue
				}
				if want := jid(jat(info, 'id')) {
					if want != t {
						continue
					}
				}
				found << tab_info(t)
			}
			reply(from, n, json2.Any(found), '')
		}
		'tabs.get' {
			t := tab_info(jid(jat(p, 'tab')) or { 0 })
			if t is json2.Null {
				reply(from, n, json2.null, 'No tab with that id')
			} else {
				reply(from, n, t, '')
			}
		}
		'tabs.create' {
			props := jat(p, 'props')
			t := new_tab(absolute(id, jstr(jat(props, 'url'))), false, 0)
			active := jbool(jat(props, 'active')) or { true }
			if active {
				show_tab(t)
			} else {
				render()
			}
			reply(from, n, tab_info(t), '')
		}
		'tabs.update' {
			props := jat(p, 'props')
			t := jid(jat(p, 'tab')) or { active_id() }
			url := jat(props, 'url')
			active := jbool(jat(props, 'active')) or { false }
			if url is string {
				mut x := tab(t) or {
					reply(from, n, json2.null, 'No tab with that id')
					return
				}
				to := absolute(id, url)
				if may_load(x.url, to) {
					x.url = to
					if x.view != unsafe { nil } {
						page_open(x.view, x.url)
					} else if t in shown_ids() {
						show_tab(t)
					}
				}
			} else if active {
				show_tab(t)
			}
			if pin := jbool(jat(props, 'pinned')) {
				if x := tab(t) {
					if x.pinned != pin {
						toggle_pin(t)
					}
				}
			}
			reply(from, n, tab_info(t), '')
		}
		'tabs.remove' {
			for t in jarr(jat(p, 'tabs')) {
				if i := jid(t) {
					if _ := tab(i) {
						close_tab(i)
					}
				}
			}
			reply(from, n, json2.null, '')
		}
		'tabs.reload' {
			v := view_of(jid(jat(p, 'tab')) or { active_id() })
			if v != unsafe { nil } {
				C.webkit_web_view_reload(v)
			}
			reply(from, n, json2.null, '')
		}
		'action.set' {
			value := jstr(jat(p, 'value'))
			match jstr(jat(p, 'what')) {
				'badge' {
					e.badge = value
				}
				'title' {
					e.title = value
				}
				'popup' {
					e.popup = value.trim_left('/')
				}
				'icon' {
					img := ext_image(os.join_path(ext_dir(), id), relative_to(jstr(jat(p, 'url')),
						ext_base(id), value))
					if img != unsafe { nil } {
						if e.icon != unsafe { nil } {
							C.g_object_unref(e.icon)
						}
						e.icon = img
					}
				}
				else {}
			}
			reply(from, n, json2.null, '')
			ext_buttons()
		}
		'action.get' {
			v := match jstr(jat(p, 'what')) {
				'badge' { json2.Any(e.badge) }
				'title' { json2.Any(e.title) }
				'popup' { json2.Any(if e.popup == '' { '' } else { ext_base(id) + e.popup }) }
				else { json2.Any(json2.null) }
			}
			reply(from, n, v, '')
		}
		'action.open' {
			reply(from, n, json2.null, '')
			if app.popup == unsafe { nil } {
				ext_click(id)
			}
		}
		'scripting.run' {
			t := jid(jat(p, 'tab')) or {
				reply(from, n, json2.null, 'No tab')
				return
			}
			root := os.join_path(ext_dir(), id)
			f := jstr(jat(p, 'func'))
			code := if f != '' {
				'return (' + f + ').apply(null, ' + jat(p, 'args').json_str() + ');'
			} else {
				jstrings(jat(p, 'files')).map(file_text(root, it) or { '' }).join('\n;\n') +
					'\n;return undefined;'
			}
			// Answered as a list of frames, Chrome's shape, by the reply route.
			packet := json2.Any({
				'kind':  json2.Any('run')
				'ext':   id
				'token': app.ext_token
				'reply': json2.Any({
					'to': from.any()
					'n':  n
				})
			})
			run_in(Ctx{'tab', t, ''}, 'window.__searchExt && window.__searchExt.deliver(Object.assign(' +
				packet.json_str() + ', { run: function (chrome, browser) {\n' + code + '\n} }))')
		}
		'scripting.css' {
			t := jid(jat(p, 'tab')) or {
				reply(from, n, json2.null, '')
				return
			}
			root := os.join_path(ext_dir(), id)
			mut css := jstr(jat(p, 'css'))
			for f in jstrings(jat(p, 'files')) {
				css += file_text(root, f) or { '' }
			}
			deliver(Ctx{'tab', t, ''}, {
				'kind': json2.Any('css')
				'ext':  id
				'css':  css
			})
			reply(from, n, json2.null, '')
		}
		'notify' {
			t, m := jstr(jat(p, 'title')), jstr(jat(p, 'text'))
			gap := if t == '' || m == '' { '' } else { ' — ' }
			show_note('${e.info.name}: ${t}${gap}${m}')
			reply(from, n, jat(p, 'id'), '')
		}
		'runtime.options' {
			reply(from, n, json2.null, '')
			ext_later('options', id)
		}
		'runtime.reload' {
			ext_later('reload', id)
		}
		'popup.size' {
			if popup_for(id) {
				app.popup.w = clamp_int(jnum(jat(p, 'w')) or { 360.0 }, 25, 800)
				app.popup.h = clamp_int(jnum(jat(p, 'h')) or { 480.0 }, 25, 600)
				C.gtk_widget_queue_resize(app.popup.card)
				// Where the card was is drawn again too, or its old size stays on the page.
				C.gtk_widget_queue_draw(app.stage)
			}
		}
		'popup.close' {
			ext_later('close', id)
		}
		else {
			if os.getenv('SEARCH_CONSOLE') != '' {
				eprintln('[extension ${id}] unsupported call: ${op}')
			}
			reply(from, n, json2.null, "${op} isn't supported in Jñānadvāra")
		}
	}
}

// ---- native messaging: a password manager's desktop app, reached as Chrome reaches it ----

// A port to a host: its process, and who asked.
@[heap]
struct Native {
	ext  string
	from Ctx
	one  bool // sendNativeMessage: the first answer, then closed
	n    json2.Any
mut:
	proc &os.Process
}

// Where Chrome and Chromium look for host manifests, after this browser's own folder: a
// manager already set up for either needs nothing more.
fn native_dirs() []string {
	config := if os.getenv('XDG_CONFIG_HOME').starts_with('/') {
		os.getenv('XDG_CONFIG_HOME')
	} else {
		os.join_path(os.home_dir(), '.config')
	}
	return [os.join_path(home(), 'NativeMessagingHosts'),
		os.join_path(config, 'google-chrome', 'NativeMessagingHosts'),
		os.join_path(config, 'chromium', 'NativeMessagingHosts'), '/etc/opt/chrome/native-messaging-hosts',
		'/etc/chromium/native-messaging-hosts']
}

// The host's program, if `name` is a host this extension may reach: Chrome's rules for the
// name, the manifest's own name and type, an absolute path, and the extension's origin
// among allowed_origins.
fn native_host(name string, ext string, dirs []string) !string {
	ok_name := name != '' && name.split('.').all(it != ''
		&& it.bytes().all((it >= `a` && it <= `z`) || (it >= `0` && it <= `9`) || it == `_`))
	if !ok_name {
		return error('Invalid native messaging host name specified.')
	}
	origin := 'chrome-extension://${ext}/'
	for dir in dirs {
		m := read_json(os.join_path(dir, '${name}.json')) or { continue }
		if jstr(jat(m, 'name')) != name || jstr(jat(m, 'type')) != 'stdio' {
			continue
		}
		path := jstr(jat(m, 'path'))
		if !path.starts_with('/') {
			continue
		}
		if origin in jstrings(jat(m, 'allowed_origins')) {
			return path
		}
		return error('Access to the specified native messaging host is forbidden.')
	}
	return error('Specified native messaging host not found.')
}

// Chrome's framing: a 4-byte length in the machine's byte order (little-endian here), then JSON.
fn native_frame(body string) string {
	n := u32(body.len)
	head := [u8(n), u8(n >> 8), u8(n >> 16), u8(n >> 24)]
	return head.bytestr() + body
}

fn native_write(port string, msg json2.Any) bool {
	mut h := app.ext_natives[port] or { return false }
	if !h.proc.is_alive() {
		return false
	}
	h.proc.stdin_write(native_frame(msg.json_str()))
	return true
}

fn native_close(port string) {
	mut h := app.ext_natives[port] or { return }
	app.ext_natives.delete(port)
	h.proc.signal_kill()
	spawn native_reap(h.proc)
}

fn native_reap(p &os.Process) {
	mut q := unsafe { p }
	q.wait()
	q.close()
}

fn native_failed(to Ctx, one bool, n json2.Any, ext string, port string, e string) {
	if one {
		reply(to, n, json2.null, e)
	} else {
		deliver(to, {
			'kind':  json2.Any('portClosed')
			'ext':   ext
			'port':  port
			'error': e
		})
	}
}

// connectNative (a port) or sendNativeMessage (one message, the first answer back).
fn native_open(id string, from Ctx, op string, p json2.Any) {
	one := op == 'native.send'
	n := jat(p, 'n')
	port := if one { 'native-once-${ext_token()}' } else { jstr(jat(p, 'port')) }
	e := ext_of(id) or { return }
	if 'nativeMessaging' !in jstrings(jat(e.manifest, 'permissions')) {
		native_failed(from, one, n, id, port, 'Access to the specified native messaging host is forbidden.')
		return
	}
	path := native_host(jstr(jat(p, 'name')), id, native_dirs()) or {
		native_failed(from, one, n, id, port, err.msg())
		return
	}
	mut proc := os.new_process(path)
	proc.set_args(['chrome-extension://${id}/'])
	proc.set_work_folder(os.dir(path))
	proc.set_redirect_stdio()
	proc.run()
	if proc.status != .running {
		native_failed(from, one, n, id, port, 'Failed to start native messaging host.')
		return
	}
	app.ext_natives[port] = &Native{id, from, one, n, proc}
	// The readers own the host's stdout and stderr and close them when it goes; closing them
	// here, under a read, could hand a reused number to the wrong reader.
	spawn native_read(port, proc.stdio_fd[1])
	spawn native_drain(proc.stdio_fd[2])
	proc.stdio_fd[1] = -1
	proc.stdio_fd[2] = -1
	if one && !native_write(port, jat(p, 'msg')) {
		native_close(port)
		native_failed(from, one, n, id, port, 'Error when communicating with the native messaging host.')
	}
}

fn read_exact(fd int, mut buf []u8) bool {
	mut got := 0
	for got < buf.len {
		r := C.read(fd, unsafe { &u8(buf.data) + got }, u64(buf.len - got))
		if r <= 0 {
			return false
		}
		got += int(r)
	}
	return true
}

// The host's messages, read off the window's thread (at most 1 MB each, as in Chrome) and
// handed to it as `port\njson`; `port\n` alone when the host has gone.
fn native_read(port string, fd int) {
	for {
		mut len := []u8{len: 4}
		if !read_exact(fd, mut len) {
			break
		}
		n := int(u32(len[0]) | u32(len[1]) << 8 | u32(len[2]) << 16 | u32(len[3]) << 24)
		if n > 1024 * 1024 {
			break
		}
		mut body := []u8{len: n}
		if !read_exact(fd, mut body) {
			break
		}
		C.g_idle_add(on_native_message, C.g_strdup(cs(port + '\n' + body.bytestr())))
	}
	C.close(fd)
	C.g_idle_add(on_native_message, C.g_strdup(cs(port + '\n')))
}

// The host's stderr, read and dropped, so a talkative host never blocks on a full pipe.
fn native_drain(fd int) {
	mut buf := []u8{len: 4096}
	for C.read(fd, buf.data, u64(buf.len)) > 0 {
	}
	C.close(fd)
}

fn on_native_message(data voidptr) int {
	said_to := take(unsafe { &char(data) })
	port := said_to.all_before('\n')
	body := said_to.all_after('\n')
	h := app.ext_natives[port] or { return 0 }
	msg := json2.decode[json2.Any](body) or {
		// The host went away (or broke the framing): the port closes with Chrome's words.
		native_close(port)
		native_failed(h.from, h.one, h.n, h.ext, port, 'Native host has exited.')
		return 0
	}
	if h.one {
		native_close(port)
		reply(h.from, h.n, msg, '')
		return 0
	}
	deliver(h.from, {
		'kind': json2.Any('port')
		'ext':  h.ext
		'port': port
		'msg':  msg
	})
	return 0
}

// What would take away the page whose message is being heard waits for that to end.
fn ext_later(what string, id string) {
	C.g_idle_add(on_ext_later, C.g_strdup(cs('${what} ${id}')))
}

fn on_ext_later(data voidptr) int {
	said_to := take(unsafe { &char(data) })
	id := said_to.all_after(' ')
	match said_to.all_before(' ') {
		'options' { ext_options(id) }
		'reload' { run_background(id) }
		else { close_popup() }
	}
	return 0
}

fn clamp_int(v f64, lo int, hi int) int {
	return if v < lo {
		lo
	} else if v > hi {
		hi
	} else {
		int(v)
	}
}

// Its options page, in the popup's card at 720 × 560.
fn ext_options(id string) {
	e := ext_of(id) or { return }
	mut page := jstr(jat(jat(e.manifest, 'options_ui'), 'page'))
	if page == '' {
		page = jstr(jat(e.manifest, 'options_page'))
	}
	if page != '' {
		close_popup()
		open_card(id, ext_base(id) + page.trim_left('/'), 720, 560)
	}
}

// ---- installing ----

// The Chrome Web Store's package for `id`, fetched as every Chromium browser fetches it, into `to`.
fn fetch(id string, to string) ! {
	url := 'https://clients2.google.com/service/update2/crx?response=redirect&prodversion=${chrome_version}&acceptformat=crx2,crx3&x=id%3D${id}%26uc'
	curl := os.find_abs_path_of_executable('curl') or {
		return error(fill("Couldn't reach the Chrome Web Store: {why}", {'why': 'curl'}))
	}
	mut p := os.new_process(curl)
	p.set_args(['-fsSL', '--max-time', '120', '-o', to, url])
	p.set_redirect_stdio()
	p.run()
	said_back := p.stderr_slurp().trim_space()
	p.wait()
	code := p.code
	p.close()
	if code != 0 {
		return error(fill('The Chrome Web Store answered: {why}', {'why': said_back}))
	}
	if os.file_size(to) == 0 {
		return error('The Chrome Web Store has nothing for that id. It may have been taken down')
	}
}

struct Field {
	num  u64
	data []u8
}

struct Reader {
	b []u8
mut:
	at int
}

fn (mut r Reader) varint() ?u64 {
	mut v := u64(0)
	for shift := u64(0); shift < 64; shift += 7 {
		if r.at >= r.b.len {
			return none
		}
		c := r.b[r.at]
		r.at++
		v |= u64(c & 0x7f) << shift
		if c & 0x80 == 0 {
			return v
		}
	}
	return none
}

// Protobuf's length-delimited fields, which is all a CRX3 header holds that matters.
fn fields(b []u8) []Field {
	mut out := []Field{}
	mut r := Reader{
		b: b
	}
	for r.at < b.len {
		key := r.varint() or { break }
		left := b.len - r.at
		match key & 7 {
			0 {
				r.varint() or { break }
			}
			2 {
				len := r.varint() or { break }
				if len > u64(b.len - r.at) {
					break
				}
				out << Field{key >> 3, b[r.at..r.at + int(len)]}
				r.at += int(len)
			}
			5 {
				if left < 4 {
					break
				}
				r.at += 4
			}
			1 {
				if left < 8 {
					break
				}
				r.at += 8
			}
			else {
				break
			}
		}
	}
	return out
}

fn field(list []Field, num u64) ?[]u8 {
	for f in list {
		if f.num == num {
			return f.data
		}
	}
	return none
}

fn le32(b []u8, at int) u32 {
	return u32(b[at]) | u32(b[at + 1]) << 8 | u32(b[at + 2]) << 16 | u32(b[at + 3]) << 24
}

// PKCS#1 v1.5 with SHA-256, by OpenSSL, under an RSA key given as SubjectPublicKeyInfo DER.
fn rsa_holds(key []u8, sig []u8, message []u8) bool {
	mut p := &u8(key.data)
	pk := C.d2i_PUBKEY(unsafe { nil }, &p, i64(key.len))
	if pk == unsafe { nil } {
		return false
	}
	defer {
		C.EVP_PKEY_free(pk)
	}
	if C.EVP_PKEY_get_base_id(pk) != C.EVP_PKEY_RSA {
		return false
	}
	ctx := C.EVP_MD_CTX_new()
	defer {
		C.EVP_MD_CTX_free(ctx)
	}
	if C.EVP_DigestVerifyInit(ctx, unsafe { nil }, C.EVP_sha256(), unsafe { nil }, pk) != 1 {
		return false
	}
	return C.EVP_DigestVerify(ctx, &u8(sig.data), uint(sig.len), &u8(message.data), uint(message.len)) == 1
}

// Crx.swift's check, the one that matters: the header carries a key that hashes to
// the id asked for, and that key's signature over the zip that came with it.
// Then the zip, whose entries may not climb out of the folder.
fn unpack(id string, crx []u8, into string) ! {
	bad := "What came back isn't a Chrome extension"
	if crx.len < 12 || crx[..4].bytestr() != 'Cr24' {
		return error(bad)
	}
	if le32(crx, 4) != 3 {
		return error('Only CRX3 packages are taken')
	}
	len := u64(le32(crx, 8))
	if 12 + len > u64(crx.len) {
		return error(bad)
	}
	header := crx[12..12 + int(len)]
	zip := crx[12 + int(len)..]
	head := fields(header)
	signed := field(head, 10000) or { return error(bad_signature) }
	crx_id := field(fields(signed), 1) or { return error(bad_signature) }
	if letters(crx_id) != id {
		return error(bad_signature)
	}
	mut message := 'CRX3 SignedData'.bytes()
	message << 0
	n := u32(signed.len)
	message << [u8(n), u8(n >> 8), u8(n >> 16), u8(n >> 24)]
	message << signed
	message << zip
	mut holds := false
	for proof in head.filter(it.num == 2) {
		parts := fields(proof.data)
		key := field(parts, 1) or { continue }
		sig := field(parts, 2) or { continue }
		if letters(sha256.sum(key)[..16]) == id && rsa_holds(key, sig, message) {
			holds = true
			break
		}
	}
	if !holds {
		return error(bad_signature)
	}
	unzip(zip, into)!
}

// A zip entry's place under `root`: refused when absolute or climbing out.
fn entry_path(root string, name string) ?string {
	if name.starts_with('/') || name.contains('\\') || name.len > 1 && name[1] == `:` {
		return none
	}
	return within(root, name)
}

fn unzip(zip []u8, into string) ! {
	refuse := "The extension couldn't be unpacked"
	tmp := into + '.zip'
	os.write_file_array(tmp, zip) or { return error(refuse) }
	defer {
		os.rm(tmp) or {}
	}
	mut z := szip.open_lazy(tmp) or { return error(refuse) }
	total := z.total() or { return error(refuse) }
	// Every name is looked at before anything is written.
	for i in 0 .. total {
		z.open_entry_by_index(i) or { return error(refuse) }
		entry_path(into, z.name()) or { return error(refuse) }
	}
	os.rmdir_all(into) or {}
	os.mkdir_all(into) or { return error(refuse) }
	for i in 0 .. total {
		z.open_entry_by_index(i) or { return error(refuse) }
		path := entry_path(into, z.name()) or { return error(refuse) }
		if z.is_dir() or { false } {
			os.mkdir_all(path) or { return error(refuse) }
			continue
		}
		os.mkdir_all(os.dir(path)) or { return error(refuse) }
		data := z.read_entry_bytes() or {
			os.rmdir_all(into) or {}
			return error(refuse)
		}
		os.write_file_array(path, data) or { return error(refuse) }
	}
}

// The id Chrome gives a folder loaded unpacked: from its real path.
fn unpacked_id(folder string) string {
	return letters(sha256.sum(os.real_path(folder).bytes())[..16])
}

fn copy_dir(from string, to string) ! {
	os.mkdir_all(to)!
	for name in os.ls(from)! {
		src := os.join_path(from, name)
		dest := os.join_path(to, name)
		if os.is_link(src) {
			continue
		}
		if os.is_dir(src) {
			copy_dir(src, dest)!
		} else {
			os.cp(src, dest)!
		}
	}
}

// A folder unpacked into place, checked to be an extension and not a theme.
fn check(folder string) ! {
	manifest := read_json(os.join_path(folder, 'manifest.json')) or {
		return error("There's no manifest.json in it")
	}
	if jat(manifest, 'theme') is map[string]json2.Any {
		return error("Chrome themes aren't supported: choose a background in Settings › Appearance")
	}
	version := jnum(jat(manifest, 'manifest_version')) or { 0.0 }
	if version != 2 && version != 3 {
		return error("Its manifest isn't one Chrome reads (manifest_version 2 or 3)")
	}
}

// Off the window's thread: fetched, checked, unpacked and checked again.
fn store_install(id string, done chan Fetched) {
	dir := ext_dir()
	os.mkdir_all(dir) or {}
	crx := os.join_path(dir, '.${id}.crx')
	mut why := ''
	fetch(id, crx) or { why = err.msg() }
	if why == '' {
		bytes := os.read_bytes(crx) or { []u8{} }
		into := os.join_path(dir, id)
		unpack(id, bytes, into) or { why = err.msg() }
		if why == '' {
			check(into) or {
				why = err.msg()
				os.rmdir_all(into) or {}
			}
		}
	}
	os.rm(crx) or {}
	done <- Fetched{id, why}
	C.g_idle_add(on_store_done, unsafe { nil })
}

// Settings › Extensions › Add: a store link or id, fetched off the window's thread.
fn ext_add_store(typed string) {
	id := store_id(typed) or {
		show_note("That isn't a Chrome Web Store link or extension id")
		return
	}
	if id in app.ext_busy {
		return
	}
	app.ext_busy << id
	show_note('Fetching from the Chrome Web Store…')
	ext_panel_refresh()
	spawn store_install(id, app.ext_done)
}

fn on_store_done(_ voidptr) int {
	for {
		mut f := Fetched{}
		if app.ext_done.try_pop(mut f) != .success {
			break
		}
		app.ext_busy = app.ext_busy.filter(it != f.id)
		if f.error == '' {
			ext_installed(Installed{
				id:         f.id
				enabled:    true
				from_store: true
				pinned:     true
			})
		} else {
			show_note(f.error)
			ext_panel_refresh()
		}
	}
	return 0
}

// Settings › Extensions › Load: a folder of an unpacked extension, copied in.
fn ext_add_folder(typed string) {
	t := typed.trim_space()
	folder := if t.starts_with('~/') { os.join_path(os.home_dir(), t[2..]) } else { t }
	check(folder) or {
		show_note(err.msg())
		return
	}
	real := os.real_path(folder)
	id := unpacked_id(folder)
	into := os.join_path(ext_dir(), id)
	if real.starts_with(os.real_path(ext_dir()) + '/') {
		show_note(fill("That folder is already one of {app}'s", {}))
		return
	}
	os.rmdir_all(into) or {}
	copy_dir(real, into) or {
		show_note("The folder couldn't be copied in")
		return
	}
	ext_installed(Installed{
		id:      id
		enabled: true
		pinned:  true
		source:  real
	})
}

fn ext_installed(info Installed) {
	ext_remove(info.id, false)
	mut e := read_ext(info) or {
		show_note("The extension couldn't be read")
		return
	}
	e.fresh = true
	app.exts << e
	ext_save()
	ext_rewire()
	run_background(info.id)
	ext_buttons()
	ext_panel_refresh()
	show_note(fill('Added {name}. Pages opened from now on have it; reload one to use it there.', {'name': e.info.name}))
}

fn ext_set_enabled(id string, on bool) {
	mut e := ext_of(id) or { return }
	e.info.enabled = on
	if on {
		run_background(id)
	} else {
		drop_ext_view(e.background)
		e.background = unsafe { nil }
		if popup_for(id) {
			close_popup()
		}
	}
	ext_save()
	ext_rewire()
	ext_buttons()
	ext_panel_refresh()
}

fn ext_set_pinned(id string) {
	mut e := ext_of(id) or { return }
	e.info.pinned = !e.info.pinned
	ext_save()
	ext_buttons()
	ext_panel_refresh()
}

// Remove: its pages go, and (with `files`) its files and its storage.
fn ext_remove(id string, files bool) {
	if popup_for(id) {
		close_popup()
	}
	for e in app.exts.filter(it.info.id == id) {
		drop_ext_view(e.background)
		if e.icon != unsafe { nil } {
			C.g_object_unref(e.icon)
		}
	}
	app.exts = app.exts.filter(it.info.id != id)
	if files {
		os.rmdir_all(os.join_path(ext_dir(), id)) or {}
		for area in ['local', 'sync'] {
			os.rm(os.join_path(ext_dir(), '${id}.${area}.json')) or {}
		}
		for key in app.ext_areas.keys().filter(it.starts_with('${id}/')) {
			app.ext_areas.delete(key)
		}
		ext_save()
		ext_rewire()
		ext_buttons()
		ext_panel_refresh()
	}
}

// ---- the buttons and the panel ----

fn ext_mark(e &Ext) voidptr {
	if e.icon != unsafe { nil } {
		return picture(e.icon, 16)
	}
	m := C.gtk_label_new(cs(letter(e.info.name, '')))
	add_class(m, 'mark')
	C.gtk_widget_set_valign(m, C.GTK_ALIGN_CENTER)
	return m
}

// Pinned extensions' buttons beside the extensions door (and before the plus across the top), with their badge.
fn ext_buttons() {
	for row in [app.ext_bar, app.ext_strip] {
		if row == unsafe { nil } {
			continue
		}
		clear(row)
		for e in app.exts.filter(it.info.enabled && it.info.pinned) {
			pack(row, ext_button(e), false, 0)
		}
		C.gtk_widget_show_all(row)
	}
}

fn ext_button(e &Ext) voidptr {
	b := C.gtk_button_new()
	add_class(b, 'door')
	set_class(b, 'live', popup_for(e.info.id))
	C.gtk_button_set_relief(b, C.GTK_RELIEF_NONE)
	C.gtk_widget_set_can_focus(b, 0)
	C.gtk_widget_set_tooltip_text(b, cs(e.title))
	C.gtk_container_add(b, ext_mark(e))
	set_str(b, c'ext', e.info.id)
	connect(b, 'clicked', on_ext_button, unsafe { nil })
	if e.badge == '' {
		return b
	}
	o := C.gtk_overlay_new()
	C.gtk_container_add(o, b)
	badge := C.gtk_label_new(cs(e.badge.runes()#[..4].string()))
	add_class(badge, 'badge')
	C.gtk_widget_set_halign(badge, C.GTK_ALIGN_END)
	C.gtk_widget_set_valign(badge, C.GTK_ALIGN_END)
	C.gtk_overlay_add_overlay(o, badge)
	C.gtk_overlay_set_overlay_pass_through(o, badge, 1)
	return o
}

fn on_ext_button(b voidptr, _ voidptr) {
	ext_click(get_str(b, c'ext'))
}

fn on_ext_door(_ voidptr, _ voidptr) {
	open_settings_at('extensions')
}

// What shows the extensions (Settings, the store bar) drawn again after one changed.
fn ext_panel_refresh() {
	settings_soon()
	store_bar_update()
}

// ---- the store bar ----

// Over an extension's Chrome Web Store page: what it is, and the browser's own Add button.
fn store_bar_update() {
	if app.store_bar == unsafe { nil } {
		return
	}
	t := tab(active_id()) or { &Tab{} }
	id := store_page(t.url) or {
		C.gtk_widget_hide(app.store_bar)
		app.store_key = ''
		return
	}
	// Until the store page names it, it is "this extension" (its title is still its address then).
	name := t.title.trim_string_right(' - Chrome Web Store').trim_space()
	named := name != '' && !name.contains('chromewebstore.') && !name.starts_with('http')
	who := {
		'name': name
	}
	e := ext_of(id) or { &Ext{} }
	busy := id in app.ext_busy
	state := if e.info.id == '' {
		if busy { 'busy' } else { 'add' }
	} else if e.info.enabled {
		'on'
	} else {
		'off'
	}
	key := '${id} ${state} ${name} ${spoken.code}'
	if key == app.store_key {
		return
	}
	app.store_key = key
	line, sub := match state {
		'on' {
			fill(if named { '{name} is in {app}' } else { 'This extension is in {app}' }, who), 'Find it under Extensions in Settings, or pinned beside the tabs'
		}
		'off' { fill(if named { '{name} is in {app}, turned off' } else { 'This extension is in {app}, turned off' }, who), 'Turn it on in Settings › Extensions' }
		'busy' {
			fill(if named { 'Adding {name}…' } else { 'Adding this extension…' }, who), 'Downloading from the Chrome Web Store and checking its signature'
		}
		else {
			fill(if named { 'Add {name} to {app}?' } else { 'Add this extension to {app}?' }, who), 'It can read and change the sites it asks for. Check its permissions on this page first'
		}
	}
	bar := app.store_bar
	clear(bar)
	glyph := drawn('puzzle', 18)
	add_class(glyph, 'glyph')
	C.gtk_widget_set_valign(glyph, C.GTK_ALIGN_CENTER)
	pack(bar, glyph, false, 0)
	words := vbox(1)
	C.gtk_widget_set_valign(words, C.GTK_ALIGN_CENTER)
	head := label(line)
	add_class(head, 'head')
	C.gtk_label_set_ellipsize(head, C.PANGO_ELLIPSIZE_END)
	pack(words, head, false, 0)
	low := label(tr(sub))
	add_class(low, 'sub')
	C.gtk_label_set_ellipsize(low, C.PANGO_ELLIPSIZE_END)
	pack(words, low, false, 0)
	pack(bar, words, true, 0)
	if state == 'add' {
		b := act_button(fill('Add to {app}', {}), on_store_add)
		add_class(b, 'primary')
		part_name(b, 'store-add')
		set_str(b, c'ext', id)
		pack(bar, b, false, 0)
	} else if state != 'busy' {
		pack(bar, act_button('Open Extensions', on_ext_door), false, 0)
	}
	// The bar is no_show_all (hidden by show_all on the window), so its insides are shown here.
	for c in children_of(bar) {
		C.gtk_widget_show_all(c)
	}
	C.gtk_widget_show(bar)
}

fn on_store_add(b voidptr, _ voidptr) {
	ext_add_store(get_str(b, c'ext'))
}

// ---- Settings › Extensions ----

// An installed extension's buttons at its row's right, and its switch.
fn ext_controls(id string) voidptr {
	line := hbox(6)
	e := ext_of(id) or { return line }
	on := e.info.enabled
	options := jat(jat(e.manifest, 'options_ui'), 'page') is string
		|| jat(e.manifest, 'options_page') is string
	if on && e.popup != '' {
		pack(line, ext_action('Open', 'open', id), false, 0)
	}
	if on && options {
		pack(line, ext_action('Options', 'options', id), false, 0)
	}
	pack(line, ext_action(if e.info.pinned { 'Unpin' } else { 'Pin' }, 'pin', id), false, 0)
	pack(line, ext_action('Remove', 'remove', id), false, 0)
	sw := C.gtk_switch_new()
	C.gtk_switch_set_active(sw, gb(on))
	C.gtk_widget_set_valign(sw, C.GTK_ALIGN_CENTER)
	set_str(sw, c'ext', id)
	connect(sw, 'state-set', on_ext_switch, unsafe { nil })
	pointer(sw)
	pack(line, sw, false, 0)
	return line
}

fn ext_action(text string, act string, id string) voidptr {
	b := act_button(text, on_ext_action)
	part_name(b, 'button ${text.to_lower()}')
	set_str(b, c'ext', id)
	set_str(b, c'act', act)
	return b
}

fn on_ext_action(b voidptr, _ voidptr) {
	id := get_str(b, c'ext')
	match get_str(b, c'act') {
		'open' { ext_click(id) }
		'pin' { ext_set_pinned(id) }
		'options' { ext_options(id) }
		else {
			// Removing takes what it stored with it, so it is asked first.
			name := app.exts.filter(it.info.id == id)[0] or { return }.info.name
			show_offer('Remove ${name} and everything it has stored?', 'Remove')
			app.offer_do = fn [id] () {
				ext_remove(id, true)
			}
		}
	}
}

fn on_ext_switch(s voidptr, state int, _ voidptr) int {
	ext_set_enabled(get_str(s, c'ext'), state != 0)
	return 0
}

// A box to type in and its button, as Add by link and Load from a folder have.
fn ext_entry_line(hint string, button string, handler voidptr) voidptr {
	line := hbox(6)
	e := C.gtk_entry_new()
	C.gtk_entry_set_placeholder_text(e, cs(tr(hint)))
	pack(line, e, true, 0)
	b := flat_button(button)
	pointer(b)
	add_class(b, 'act')
	pack(line, b, false, 0)
	connect(b, 'clicked', handler, e)
	connect(e, 'activate', handler, e)
	return line
}

fn on_ext_add(_ voidptr, e voidptr) {
	ext_add_store(entry_text(e))
}

fn on_ext_load(_ voidptr, e voidptr) {
	ext_add_folder(entry_text(e))
}

fn on_open_store(_ voidptr, _ voidptr) {
	show_tab(new_tab('https://chromewebstore.google.com/', false, active_id()))
}
