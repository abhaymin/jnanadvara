// What Jñānadvāra keeps between launches: small JSON files, the same ones search-rs writes.
module main

import os
import time
import json2

fn home() string {
	mut dir := os.getenv('SEARCH_HOME')
	if dir == '' {
		mut data := os.getenv('XDG_DATA_HOME')
		if data == '' {
			data = os.join_path(os.home_dir(), '.local', 'share')
		}
		dir = os.join_path(data, 'jnanadvara')
		// The app was called Search (search-v) once: its folder moves over whole, once.
		old := os.join_path(data, 'search-v')
		if !os.exists(dir) && os.is_dir(old) {
			os.mv(old, dir) or {}
		}
	}
	os.mkdir_all(dir) or {}
	return dir
}

fn read_file(name string) string {
	return os.read_file(os.join_path(home(), name)) or { '' }
}

// Written whole and swapped in, so a crash mid-write never leaves half a file.
fn write_file(name string, text string) {
	path := os.join_path(home(), name)
	os.write_file(path + '.tmp', text) or { return }
	os.mv(path + '.tmp', path) or {}
}

fn save[T](name string, value T) {
	write_file(name, json2.encode(value, prettify: true))
}

fn now() u64 {
	return u64(time.now().unix())
}

// One of the places sync goes to (syncing.v).
struct SyncPlace {
mut:
	mode            string = 'off'
	folder          string
	webdav_url      string
	webdav_user     string
	oauth_client_id string
	nas_host        string
	nas_port        u16
	nas_user        string
	nas_share       string
	nas_path        string
	ssh_key         string
	ftp_tls         bool = true
}

fn (s &Settings) sync_place(n int) SyncPlace {
	if n > 0 {
		return s.sync_more[n - 1] or { SyncPlace{} }
	}
	return SyncPlace{s.sync_mode, s.sync_folder, s.sync_webdav_url, s.sync_webdav_user, s.sync_oauth_client_id, s.sync_nas_host, s.sync_nas_port, s.sync_nas_user, s.sync_nas_share, s.sync_nas_path, s.sync_ssh_key, s.sync_ftp_tls}
}

struct Settings {
mut:
	engine           string = 'google'
	custom_engine    string
	theme            string = 'system'
	skin             string = 'plain'
	layout           string = 'side'
	folded           bool
	side_width       int  = 232
	shield           bool = true
	shield_paused    []string
	language         string // a code, "en", or '' for the desktop's
	download_folder  string // where downloads go: a full path, or '' for the desktop's own. Set only from Settings
	download_ask     bool   // each asks for its place and name first
	download_forget  bool   // the list of finished ones goes when the browser closes; the files stay
	keep_awake       bool
	awake_sites      []string
	dusk             bool
	dusk_off         []string
	wall             string = 'none'
	wall_value       string
	sleep_minutes    u32  = 30
	glass            bool = true
	glass_clear      f32  = 0.5
	keywords         []Keyword
	peek             bool = true
	translate_to     string
	side_position    string = 'left'
	side_hides       bool
	side_compact     bool
	hide_new_tab_row bool
	wall_behind      bool
	wall_strength    f32 = 1.0
	tiles            bool
	page_card        bool = true
	shows_reading    bool = true // the tab in front fills as you scroll down its page
	// Who keeps passwords: 'browser', 'bitwarden' (direct native Bitwarden/Vaultwarden via antarjala-core),
	// 'app' (a password manager's app, through its adapter) or 'extension' (its extension; the browser stays out of the way).
	passwords string = 'browser'
	// The app, for 'app': one of keeper_apps by name, or the full path of your own adapter.
	// Set only from Settings: it is a command the browser runs.
	password_app            string = 'rbw'
	// Where to look when the one above has nothing: 'bitwarden', one of keeper_apps by name, or ''. The browser's own always comes after it.
	password_second         string
	password_saving         string = 'save'
	gen_mode                string = 'password'
	gen_length              int    = 20
	gen_upper               bool   = true
	gen_lower               bool   = true
	gen_digits              bool   = true
	gen_symbols             bool   = true
	gen_avoid_ambiguous     bool   = true
	gen_words               int    = 6
	gen_separator           string = '-'
	gen_capitalize          bool
	gen_include_number      bool
	vault_lock_minutes      u32    = 15
	vault_biometric         bool   = true
	vault_clipboard_seconds u32    = 30
	vault_require_https     bool   = true
	passkey_password        bool   = true
	vault_stay_open         bool
	bitwarden_server        string = 'https://vault.bitwarden.com'
	bitwarden_email         string
	bitwarden_ca_pem        string
	bitwarden_sync_minutes  u32    = 15
	space_containers        bool
	show_address_bar        bool
	sync_mode               string = 'off'
	sync_folder             string
	sync_webdav_url         string
	sync_webdav_user        string
	sync_oauth_client_id    string
	sync_nas_host           string
	sync_nas_port           u16
	sync_nas_user           string
	sync_nas_share          string
	sync_nas_path           string
	sync_ssh_key            string
	sync_ftp_tls            bool   = true
	sync_more               []SyncPlace // the second and third place (syncing.v)
	sync_interval_minutes   u32    = 15
	sync_include_vault      bool
	sync_device_name        string
	mcp_enabled             bool
	mcp_allow_interact      bool
	ai_enabled              bool
	ai_docked               bool   = true
	ai_provider             string = 'ollama'
	ai_endpoint             string = 'http://127.0.0.1:11434'
	ai_model                string = 'llama3.2'
	text_size               string = 'phone'
	easy_read               bool
	calm                    bool
}

// A word typed before the words, and the site address they go to (%s where they go).
struct Keyword {
	keyword  string
	template string
}

// A space's named run of tabs. Ids are positive and unique across session.json;
// a tab's `group` 0 is no group. `colour` indexes group_colours, 0 = none.
struct Group {
mut:
	id        int
	name      string
	collapsed bool
	colour    int
}

struct SavedTab {
	url    string
	title  string
	pinned bool
	group  int
}

struct SavedSpace {
	name   string = 'Home'
	active int
	groups []Group
	splits [][]int // each split's tabs, by their places in `tabs`
	tabs   []SavedTab
}

struct Session {
	space  int
	spaces []SavedSpace
}

struct Visit {
mut:
	url    string
	title  string
	visits u32
	last   u64
}

struct Bookmark {
mut:
	url    string
	title  string
	folder string
}

struct Hidden {
	selector string
	label    string
	date     u64
}

struct Download {
	url  string
	path string
	done bool
	private bool // retained only in memory
	when u64 // when it finished, in seconds since 1970; 0 in lists from before this was kept
}

struct Account {
	host string
	user string
}

fn load_settings() Settings {
	mut s := json2.decode[Settings](read_file('settings.json')) or { Settings{} }
	s.wall_value = renamed_gradient(s.wall_value)
	return s
}

// Gradients saved under their old names, as their nearest new ones.
fn renamed_gradient(name string) string {
	return match name {
		'dawn' { 'wheat' }
		'sea' { 'lagoon' }
		'moss' { 'tide' }
		'dusk' { 'seaweed' }
		else { name }
	}
}

fn load_session() Session {
	return json2.decode[Session](read_file('session.json')) or { Session{} }
}

// Keep the same oldest-first recovery format and limit as the Rust browser.
const closed_tab_limit = 100

fn remember_closed(mut tabs []SavedTab, url string, title string, private bool) {
	if private || url == '' {
		return
	}
	tabs << SavedTab{url: url, title: title}
	if tabs.len > closed_tab_limit {
		tabs = tabs[tabs.len - closed_tab_limit..].clone()
	}
}

// Non-web addresses can be reopened in this run, but never saved for a restart.
fn closed_for_disk(tabs []SavedTab) []SavedTab {
	kept := tabs.filter(it.url.starts_with('https://') || it.url.starts_with('http://'))
	return if kept.len > closed_tab_limit { kept[kept.len - closed_tab_limit..].clone() } else { kept }
}

fn load_closed_tabs() []SavedTab {
	tabs := json2.decode[[]SavedTab](read_file('closed-tabs.json')) or { []SavedTab{} }
	return closed_for_disk(tabs)
}

fn load_history() []Visit {
	return json2.decode[[]Visit](read_file('history.json')) or { []Visit{} }
}

fn load_bookmarks() []Bookmark {
	return json2.decode[[]Bookmark](read_file('bookmarks.json')) or { []Bookmark{} }
}

fn load_hidden() map[string][]Hidden {
	return json2.decode[map[string][]Hidden](read_file('hidden.json')) or { map[string][]Hidden{} }
}

// When a download came: as noted, else (one from before that was) as its file says; 0 when nobody knows.
fn download_when(d Download) u64 {
	if d.when > 0 {
		return d.when
	}
	return if os.is_file(d.path) { u64(os.file_last_mod_unix(d.path)) } else { 0 }
}

fn unfinished_downloads(downloads []Download) []Download {
	return downloads.filter(!it.done)
}

// With `forget`, only those that didn't finish.
fn downloads_for_disk(downloads []Download, forget bool) []Download {
	return downloads.filter(!it.private && !(forget && it.done))
}

fn load_downloads() []Download {
	downloads := json2.decode[[]Download](read_file('downloads.json')) or { []Download{} }
	return downloads_for_disk(downloads, false)
}

fn load_accounts() []Account {
	return json2.decode[[]Account](read_file('passwords.json')) or { []Account{} }
}

// A page seen: one entry per address, newest first, at most 5000.
fn remember(mut history []Visit, url string, title string, at u64) {
	if url == '' || url.starts_with('about:') || url.starts_with('data:') {
		return
	}
	mut visits := u32(1)
	for i, v in history {
		if v.url == url {
			visits = v.visits + 1
			history.delete(i)
			break
		}
	}
	history.insert(0, Visit{url, title, visits, at})
	if history.len > 5000 {
		history.trim(5000)
	}
}
