// Settings, as a tab (SPEC › Settings is a tab): its address, the guards that keep it the
// app's own, and its page: the sections down the left with "Find a setting", the chosen
// section's settings in boxes. The rows are settings_entries()'s in ../antarjala/src/view.rs.
module main

import os
import x.json2

const settings_url = 'search://settings'

struct Section {
	id    string
	name  string
	glyph string
	gap   bool // a little space comes before it
}

const sections = [
	Section{'general', 'General', 'settings', false},
	Section{'appearance', 'Appearance', 'pen', false},
	Section{'tabs', 'Tabs', 'tabs', false},
	Section{'browsing', 'Browsing', 'globe', false},
	Section{'downloads', 'Downloads', 'download', false},
	Section{'privacy', 'Privacy', 'shield', true},
	Section{'passwords', 'Passwords', 'key', false},
	Section{'sync', 'Sync', 'cloud', false},
	Section{'ai', 'AI & Agent', 'sparkles', false},
	Section{'extensions', 'Extensions', 'puzzle', false},
	Section{'about', 'About', 'info', true},
]

// One setting as the page draws it: its title and a line of what it does, with its
// control (by `key`, none when '') at the right, or under the words when `below`.
struct SettingEntry {
	section string
	group   string
	title   string
	desc    string
	key     string
	below   bool
}

// ---- the guards ----

// Only the app opens its own pages: nothing loads a tab to their address, or away from it.
fn may_load(from string, to string) bool {
	return !own_url(from) && !own_url(to)
}

// What is typed on one of them opens in a tab beside it.
fn loadable(id u64) u64 {
	return if is_own(id) { new_tab('', false, id) } else { id }
}

// Settings, at one of its sections.
fn open_settings_at(section string) {
	show_section(section)
	open_settings()
}

fn show_section(id string) {
	app.set_section = id
	if app.set_find != unsafe { nil } {
		C.gtk_entry_set_text(app.set_find, c'')
	}
	settings_soon()
}

fn open_settings() {
	app.near = nearby()
	open_own(settings_url)
}

// ---- what the page shows ----

fn section_name(id string) string {
	return (sections.filter(it.id == id)[0] or { sections[0] }).name
}

// Every setting, in order: some only while another is set as they need.
fn setting_entries(s Settings, spaces string) []SettingEntry {
	mut out := []SettingEntry{}
	out << SettingEntry{'general', 'Search', 'Search engine', 'Where words typed in the field are searched', 'engine', true}
	out << SettingEntry{'general', 'Search', 'Site keywords', 'Type a keyword and words, like “yt cats”, to search that site directly', 'keywords', true}
	out << SettingEntry{'general', 'Language', 'Language', 'The language of menus, buttons and messages', 'language', true}
	out << SettingEntry{'general', 'Language', 'Translate pages to', "Translate Page sends the page's address to Google", 'translate_to', true}
	if core_available() {
		out << SettingEntry{'general', 'Other browsers', 'Bring in bookmarks', 'From another browser on this computer, or from the HTML file any browser can export. Ones you already have stay as they are', 'marks_in', true}
		out << SettingEntry{'general', 'Other browsers', 'Save bookmarks to a file', 'An HTML file that any browser can bring in', 'marks_out', false}
	}
	out << SettingEntry{'general', 'Links', 'Peek at links', 'Shift-click a link to see it in a card over the page', 'peek', false}

	out << SettingEntry{'appearance', 'Window', 'Light or dark', 'System follows your desktop', 'theme', false}
	out << SettingEntry{'appearance', 'Window', 'Colours', "Quiet greys, the lamp's green and cream with its doorway on a new tab, or your desktop's own", 'skin', true}
	out << SettingEntry{'appearance', 'Window', 'Glass', 'What is behind the window shows through the column and the frame, blurred', 'glass', false}
	if s.glass {
		out << SettingEntry{'appearance', 'Window', 'Transparency', 'How much of the desktop shows through', 'glass_clear', false}
	}
	out << SettingEntry{'appearance', 'Pages', 'Darken pages that stay light', 'In dark mode, pages with no dark look of their own are darkened', 'dusk', false}
	out << SettingEntry{'appearance', 'Reading', 'Text size', "The app's words and the pages, larger for easier reading", 'text_size', true}
	out << SettingEntry{'appearance', 'Reading', 'Easier to read pages', 'A plain font, with more room between letters, words and lines. It can help with dyslexia', 'easy_read', false}
	out << SettingEntry{'appearance', 'Reading', 'Fewer distractions', 'Nothing on a page moves or plays until you tap it, and the app keeps still', 'calm', false}
	out << SettingEntry{'appearance', 'Background', 'Behind a blank tab', 'Pastel, noir, or a picture of your own', 'wall', true}
	if s.wall != 'none' {
		out << SettingEntry{'appearance', 'Background', 'Strength', 'How strongly the background shows', 'wall_strength', false}
		out << SettingEntry{'appearance', 'Background', 'Behind the column too', 'On a blank tab, with Glass off', 'wall_behind', false}
	}

	out << SettingEntry{'tabs', 'Window', 'Tabs', 'Across the top, or down a side as a column', 'where', true}
	out << SettingEntry{'tabs', 'Window', 'The page', 'As a card leaves a little room around the page, with rounded corners', 'page_card', true}
	out << SettingEntry{'tabs', 'Window', 'Sidebar', 'Full column with titles, or a slim icon rail', 'side_compact', false}
	out << SettingEntry{'tabs', 'Window', 'Hide the column until the pointer reaches the edge', 'The page takes the whole window', 'side_hides', false}
	out << SettingEntry{'tabs', 'Window', 'Always show the address bar', 'Shows a compact address and security bar at the top of the sidebar', 'show_address_bar', false}
	out << SettingEntry{'tabs', 'Window', "Show how far you've read", 'The tab in front fills as you scroll down its page', 'shows_reading', false}
	out << SettingEntry{'tabs', 'New tab', 'Hide the New tab row', 'Open a new tab with the keyboard or the plus instead', 'hide_new_tab_row', false}
	out << SettingEntry{'tabs', 'New tab', 'Site tiles on a new tab', 'The sites in the Home folder of your bookmarks', 'tiles', false}

	out << SettingEntry{'browsing', 'Memory', 'Put tabs to sleep after', 'A sleeping tab frees its memory and wakes when you open it', 'sleep_minutes', false}
	out << SettingEntry{'browsing', 'Memory', 'Keep selected sites awake', 'Sites you mark under their address never sleep', 'keep_awake', false}
	out << SettingEntry{'browsing', 'Spaces', "This space's name", fill('Spaces: {names}. Switch with {keys}', {'names': spaces, 'keys': 'Alt+1–9'}), 'space_name', true}
	out << SettingEntry{'browsing', 'Spaces', 'Separate cookies per space', 'Keep Work and Personal sign-ins isolated in each space', 'space_containers', false}

	usual := desktop_downloads()
	folder := downloads_in(s.download_folder, usual)
	goes := if s.download_folder in ['', folder] {
		fill('Files you download go to {folder}', {'folder': folder})
	} else {
		fill("{folder} isn't there now, so files go to {other}", {'folder': s.download_folder, 'other': folder})
	}
	out << SettingEntry{'downloads', 'Downloads', 'Save files to', goes, 'download_folder', true}
	out << SettingEntry{'downloads', 'Downloads', 'Ask where to save each file', 'You pick the place and name for every download. Files an agent downloads go to the folder above', 'download_ask', false}
	out << SettingEntry{'downloads', 'Downloads', 'Keep the list of downloads', 'Only the list is cleared. The files stay where they are', 'download_forget', true}

	paused_on := if s.shield_paused.len == 0 { tr('none') } else { s.shield_paused.join(', ') }
	out << SettingEntry{'privacy', 'Blocking', 'Block ads and trackers', fill('Paused on: {sites}. Pause it for a site under its address ({keys})', {'sites': paused_on, 'keys': 'Ctrl+L'}), 'shield', false}
	out << SettingEntry{'privacy', 'Data', 'Cookies and site data', 'Clearing signs you out of sites', 'clear_data', false}

	out << SettingEntry{'passwords', '', 'Who keeps your passwords', 'Choose a password manager to have it save and fill sign-ins instead', 'passwords', true}
	if s.passwords == 'app' {
		own := !keeper_apps.any(it[0] == s.password_app)
		what := match s.password_app {
			'keepassxc' { 'KeePassXC on this computer, with no extension' }
			'rbw' { 'Through rbw, with any Bitwarden server, Vaultwarden included. It unlocks in its own window' }
			'pass' { "The standard Unix password manager, in browserpass's layout: site/user" }
			else { "A program that answers list, get, save and unlock, as SPEC.md's Password managers describes" }
		}
		out << SettingEntry{'passwords', '', 'Which app', what, 'password_app', true}
		if own {
			out << SettingEntry{'passwords', '', 'Your adapter', 'Its full path. Only this box can set it', 'pw_path', true}
		}
		if s.password_app == 'keepassxc' {
			out << SettingEntry{'passwords', '', 'Connect', keepassxc_how, 'pw_connect', false}
		}
		out << SettingEntry{'passwords', '', 'Check the connection', 'Asks the app whether it is set up and unlocked', 'pw_check', false}
	}
	second := second_keeper()
	if s.passwords != 'extension' {
		out << SettingEntry{'passwords', '', 'Look here second', if s.passwords == 'browser' {
			"One more place to look. It's asked only when you choose it under a sign-in field"
		} else {
			"One more place to look, before this browser's own vault. Each is asked only when you choose it under a sign-in field"
		}, 'password_second', true}
	}
	if second != '' && second != 'bitwarden' && s.passwords != 'extension' {
		if second == 'keepassxc' {
			out << SettingEntry{'passwords', '', 'Connect', keepassxc_how, 'pw_connect_2', false}
		}
		out << SettingEntry{'passwords', '', 'Check the connection', 'Asks the app whether it is set up and unlocked', 'pw_check_2', false}
	}
	if s.passwords in ['browser', 'bitwarden'] {
		out << SettingEntry{'passwords', '', 'When you sign in', 'Save new and changed passwords on their own, with Undo, or ask each time', 'password_saving', true}
		if core_available() {
			out << SettingEntry{'passwords', '', 'Generate', 'Makes a new one and copies it', 'generate', false}
		}
		if s.passwords == 'browser' {
			out << SettingEntry{'passwords', '', 'Saved passwords', "Kept in your desktop's keyring, never in a file", 'pw_show', false}
		}
	}
	if s.passwords != 'extension' {
		if core_available() {
			out << SettingEntry{'passwords', '', 'Bring in passwords', bring_say(), 'bring', false}
			out << SettingEntry{'passwords', '', 'Save passwords to a file', "For another browser or password manager. The file isn't locked: anyone who opens it can read your passwords. Passkeys stay here", 'logins_out', false}
		}
		out << SettingEntry{'passwords', 'Security', 'Auto-lock vault', 'Locks your passwords automatically after you step away', 'vault_lock_minutes', true}
		if uses_bitwarden() && core_available() {
			out << SettingEntry{'passwords', 'Security', 'Stay unlocked after a restart', "If your vault was open when the browser closed, it opens again at the next start. Its key is kept in this device's keyring. Off, every start asks for the master password", 'vault_stay_open', false}
		}
		if s.passwords == 'browser' && core_available() {
			out << SettingEntry{'passwords', 'Security', 'Ask for the master password for passkeys', 'Off, your yes on the card is enough', 'passkey_password', false}
		}
		out << SettingEntry{'passwords', 'Security', 'Clipboard auto-clear', 'Clears a copied password from the clipboard after a short time', 'vault_clipboard_seconds', false}
		out << SettingEntry{'passwords', 'Security', 'HTTPS only', 'Fill passwords on secure https sites only', 'vault_require_https', false}
	}
	// The one in use, and the second.
	for kind in [s.passwords, if second == 'bitwarden' { second } else { '' }] {
	match kind {
		'bitwarden' {
			out << SettingEntry{'passwords', 'Bitwarden', 'Server URL', 'Sign in directly to Bitwarden or your own Vaultwarden server, with no extension', 'bw_server', true}
			if core_available() {
				out << SettingEntry{'passwords', 'Bitwarden', 'Ask for the master password for passkeys', "Off, your yes is enough, even while Bitwarden is locked: its key is then kept in this device's keyring", 'passkey_password', false}
			}
			bw := bw_status()
			if core_available() && !bw.bw_connected {
				out << SettingEntry{'passwords', 'Bitwarden', 'Sign in', 'Your master password stays on this device. Only a proof of it is sent to sign in.', 'bw_login', true}
			} else {
				out << SettingEntry{'passwords', 'Bitwarden', 'Account', bw_account_desc(bw), 'bw_account', false}
				if bw.bw_connected && !bw.bw_unlocked {
					out << SettingEntry{'passwords', 'Bitwarden', 'Unlock Bitwarden', 'Locked. Enter your master password to unlock', 'bw_unlock', true}
				}
			}
		}
		'extension' {
			out << SettingEntry{'passwords', '', "Add your manager's extension", fill("Bitwarden, 1Password, Proton Pass or KeePassXC-Browser, from the Chrome Web Store. {app} won't offer to save or fill on its own. Pages already open pick this up when reloaded", {}), 'pw_store', false}
		}
		else {}
	}
	}
	p := sync_here()
	st := if core_available() { sync_status() } else { SyncStatus{} }
	if st.configured {
		mut what := ['Up to three, each with a full encrypted copy, in case one is lost or away']
		for n, at in st.places {
			if at.mode != 'off' && at.error != '' {
				what = [place_away(n + 1, at.error)]
				break
			}
		}
		out << SettingEntry{'sync', 'Encrypted sync', 'Sync places', what[0], 'sync_place', true}
	}
	out << SettingEntry{'sync', 'Encrypted sync', 'Sync method', 'Encrypts bookmarks, keywords, hidden items and open tabs on this device before syncing', 'sync_mode', true}
	match p.mode {
		'folder' {
			out << SettingEntry{'sync', 'Encrypted sync', 'Folder path', 'Use any synced folder (Syncthing, Nextcloud, Drive) or a self-hosted WebDAV server.', 'sync_folder', true}
		}
		'icloud' {
			out << SettingEntry{'sync', 'Encrypted sync', 'Folder path', 'Uses your local iCloud+ Drive folder (leave path blank to auto-detect on Mac/Windows).', 'sync_folder', true}
		}
		'gdrive', 'onedrive', 'dropbox' {
			out << SettingEntry{'sync', 'Encrypted sync', 'OAuth Client ID', 'Sign in with OAuth PKCE or paste an access token. Only encrypted snapshots are uploaded.', 'sync_oauth_client_id', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Connect account', 'Opens the provider login page and keeps tokens private on this device', 'sync_oauth_connect', false}
		}
		'webdav' {
			out << SettingEntry{'sync', 'Encrypted sync', 'Server URL', 'Use any synced folder (Syncthing, Nextcloud, Drive) or a self-hosted WebDAV server.', 'sync_webdav_url', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Username', 'WebDAV username (password stays private on this device)', 'sync_webdav_user', true}
		}
		'sftp' {
			out << SettingEntry{'sync', 'Encrypted sync', 'NAS host', 'Syncs over SSH/SFTP using your SSH key or password. Credentials stay private on this device.', 'sync_nas_host', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Port', 'Leave 0 for default SSH port 22', 'sync_nas_port', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Username', 'SSH username', 'sync_nas_user', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'SSH key path', 'Optional path like ~/.ssh/id_ed25519', 'sync_ssh_key', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Remote path', 'Remote folder on the NAS', 'sync_nas_path', true}
		}
		'ftp' {
			out << SettingEntry{'sync', 'Encrypted sync', 'NAS host', 'Connects directly over explicit FTPS (TLS) or FTP on trusted LANs.', 'sync_nas_host', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Port', 'Leave 0 for default FTP port 21', 'sync_nas_port', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Username', 'FTP username', 'sync_nas_user', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Remote path', 'Remote folder on the NAS', 'sync_nas_path', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Require FTPS (TLS)', 'Encrypt FTP control and data connections with TLS', 'sync_ftp_tls', false}
		}
		'smb' {
			out << SettingEntry{'sync', 'Encrypted sync', 'NAS host', 'Auto-detects mounted SMB shares or connects with smbclient / Windows UNC.', 'sync_nas_host', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Share name', 'SMB share name on the NAS', 'sync_nas_share', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Username', 'SMB username', 'sync_nas_user', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Mount or subfolder', 'Local mount path override or remote subfolder', 'sync_nas_path', true}
		}
		'nfs' {
			out << SettingEntry{'sync', 'Encrypted sync', 'NAS host', 'Auto-detects mounted NFS exports or uses the local mount path you enter.', 'sync_nas_host', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Export path', 'NFS export path (e.g. /volume1/sync)', 'sync_nas_share', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Local mount path', 'Optional path where the export is already mounted', 'sync_nas_path', true}
		}
		else {}
	}
	if p.mode != 'off' {
		pass := match p.mode {
			'webdav' { 'WebDAV password' }
			'sftp', 'ftp', 'smb' { 'NAS password (kept private)' }
			else { '' }
		}
		if pass != '' {
			out << SettingEntry{'sync', 'Encrypted sync', 'Password', pass, 'sync_secret', true}
		}
		// These two are the same for every place, so they are asked with the first.
		if app.sync_at == 0 {
			out << SettingEntry{'sync', 'Encrypted sync', "This device's name", 'Your other devices list it under this name', 'sync_device_name', true}
			out << SettingEntry{'sync', 'Encrypted sync', 'Passphrase', 'Locks what is synced. Use the same one on every device', 'sync_passphrase', true}
		}
		out << SettingEntry{'sync', 'Encrypted sync', 'Setup', sync_line(st, p), 'sync_save', false}
		out << SettingEntry{'sync', 'Encrypted sync', 'Auto-sync interval', 'Automatically sync encrypted snapshots in the background', 'sync_interval_minutes', true}
		out << SettingEntry{'sync', 'Encrypted sync', 'Include encrypted vault', 'Sync vault.enc alongside bookmarks. It stays encrypted with your master password', 'sync_include_vault', false}
	}

	out << SettingEntry{'ai', 'AI Assistant', 'Enable AI assistant', 'Summarize pages, ask questions, or tidy tabs. Off until switched on', 'ai_enabled', false}
	if s.ai_enabled {
		out << SettingEntry{'ai', 'AI Assistant', 'Provider', 'Run locally with Ollama or bring your own API key', 'ai_provider', true}
		out << SettingEntry{'ai', 'AI Assistant', 'Endpoint', 'Local Ollama URL or OpenAI-compatible base URL', 'ai_endpoint', true}
		out << SettingEntry{'ai', 'AI Assistant', 'Model', 'Model name for the selected provider', 'ai_model', true}
		out << SettingEntry{'ai', 'AI Assistant', 'API key', "Your API key is kept on this device where only you can read it. It's never synced.", 'ai_api_key', true}
	}
	out << SettingEntry{'ai', 'Agent & MCP', 'Enable MCP browser control', 'Let local AI coding agents read and control tabs over a private socket', 'mcp_enabled', false}
	if s.mcp_enabled {
		out << SettingEntry{'ai', 'Agent & MCP', 'Allow page interactions', 'Let MCP agents click, type, select, and scroll inside non-private pages', 'mcp_allow_interact', false}
		if app.mcp_port != 0 {
			out << SettingEntry{'ai', 'Agent & MCP', 'Server address', mcp_http_address(), 'mcp_address', false}
		}
		out << SettingEntry{'ai', 'Agent & MCP', 'MCP server config', 'Copy the JSON snippet for Claude, Cursor, Codex, or Gemini CLI', 'mcp_config', false}
	}

	out << SettingEntry{'extensions', 'Get extensions', 'Chrome Web Store', fill('Choose an extension there, then Add to {app} at the top of its page', {}), 'open_store', false}
	out << SettingEntry{'extensions', 'Get extensions', 'Add by link', "Paste an extension's store link or its 32-letter id", 'ext_add', true}
	out << SettingEntry{'extensions', 'Get extensions', 'Load from a folder', 'An unpacked extension you are making or were given', 'ext_load', true}
	for e in app.exts {
		out << SettingEntry{'extensions', 'Installed', e.info.name, fill(match true {
			e.info.from_store && e.info.enabled { 'Version {v}, from the Chrome Web Store' }
			e.info.from_store { 'Version {v}, from the Chrome Web Store. Turned off' }
			e.info.enabled { 'Version {v}, loaded from a folder' }
			else { 'Version {v}, loaded from a folder. Turned off' }
		}, {
			'v': e.info.version
		}), 'ext:${e.info.id}', false}
	}
	if app.exts.len == 0 {
		out << SettingEntry{'extensions', 'Installed', 'No extensions yet', fill('Open the store, choose one, then Add to {app} at the top of its page', {}), '', false}
	}
	out << SettingEntry{'extensions', 'Good to know', 'What runs', "Content scripts, popups, background pages, storage, messages and tabs. A few of Chrome's APIs aren't here yet, so an extension that needs them may not work", '', false}

	out << SettingEntry{'about', '', 'Jñānadvāra ${mcp_server_version}${trial}', "“The door of knowledge”: a quiet web browser. GTK draws the browser; your system's web engine draws the pages.", '', false}
	out << SettingEntry{'about', '', 'The idea', fill('{app} began from Search, the Mac browser by Office Commun (driceroland/Search), and takes it further: Chrome extensions, a pastel-or-noir look, all in about 2 MB, on Linux.', {}), '', false}
	out << SettingEntry{'about', '', 'Your files', home(), '', false}
	out << SettingEntry{'about', '', 'Credits', 'Reader script and ad-block rules come from Search by Office Commun, MIT licence.', '', false}
	if core_available() {
		n := crash_logs().n
		out << SettingEntry{'about', '', 'Crash logs', if n == 0 {
			'None. If something goes wrong, a log is kept on this device and sent nowhere'
		} else {
			fill('{n} kept on this device, sent nowhere by themselves. They hold no addresses, pages or passwords', {'n': n.str()})
		}, if n > 0 { 'crash_logs' } else { '' }, false}
	}
	return out
}

// The page's title and rows: the section's settings, or with words in Find every setting
// whose title or line has them, each grouped under its section's name.
fn settings_shown(all []SettingEntry, section string, find string) (string, []SettingEntry) {
	words := find.trim_space().to_lower()
	if words == '' {
		return tr(section_name(section)), all.filter(it.section == section)
	}
	mut hits := []SettingEntry{}
	for e in all {
		// In the language in use, or in English, which help and forums name settings by.
		if [e.title, e.desc, e.group, tr(e.title), tr(e.desc), tr(e.group)].any(it.to_lower().contains(words)) {
			hits << SettingEntry{
				...e
				group: section_name(e.section)
			}
		}
	}
	return if hits.len == 0 {
		fill('Nothing matches “{words}”', {'words': words})
	} else {
		fill('Settings matching “{words}”', {'words': words})
	}, hits
}

// ---- the page ----

// Made the first time Settings is shown: the nav and Find stay, the rest is drawn by fill.
fn settings_page() {
	if app.set_page != unsafe { nil } {
		return
	}
	page := hbox(0)
	add_class(page, 'setpage')
	nav := vbox(2)
	add_class(nav, 'setnav')
	C.gtk_widget_set_size_request(nav, 216, -1)
	name := label('')
	says(name, 'label', 'Settings')
	add_class(name, 'setname')
	pack(nav, name, false, 0)
	app.set_find = C.gtk_entry_new()
	pack(nav, find_box(app.set_find, 'Find a setting', 'find-setting'), false, 0)
	app.set_nav = vbox(2)
	pack(nav, app.set_nav, false, 0)
	pack(page, nav, false, 0)
	// ponytail: a fixed 560 px column, centred; GTK3 has no max-width (libhandy's HdyClamp would).
	app.set_body = vbox(22)
	add_class(app.set_body, 'setbody')
	C.gtk_widget_set_size_request(app.set_body, 560, -1)
	C.gtk_widget_set_halign(app.set_body, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_margin_top(app.set_body, 26)
	C.gtk_widget_set_margin_bottom(app.set_body, 26)
	C.gtk_widget_set_margin_start(app.set_body, 40)
	C.gtk_widget_set_margin_end(app.set_body, 40)
	body := scrolled(app.set_body)
	C.gtk_scrolled_window_set_policy(body, C.GTK_POLICY_AUTOMATIC, C.GTK_POLICY_AUTOMATIC)
	pack(page, body, true, 0)
	if app.set_section == '' {
		app.set_section = 'general'
	}
	connect(app.set_find, 'changed', on_settings_find, unsafe { nil })
	app.set_page = page
	C.gtk_stack_add_named(app.stack, page, c'settings')
	C.gtk_widget_show_all(page)
}

fn settings_show() {
	settings_page()
	settings_fill()
	C.gtk_stack_set_visible_child_name(app.stack, c'settings')
}

// Drawn again after a click changes what is shown (a row comes or goes, a chip lights),
// never while a box on it is being typed in.
fn settings_soon() {
	if app.set_soon {
		return
	}
	app.set_soon = true
	C.g_idle_add(on_settings_soon, unsafe { nil })
}

fn on_settings_soon(_ voidptr) int {
	settings_fill()
	return 0
}

fn on_settings_find(_ voidptr, _ voidptr) {
	settings_fill()
}

fn on_section(b voidptr, _ voidptr) {
	show_section(get_str(b, c'section'))
}

fn settings_fill() {
	app.set_soon = false
	if app.set_page == unsafe { nil } {
		return
	}
	find := entry_text(app.set_find)
	// The control the keyboard is on is drawn again too: it keeps the focus.
	held := focus_held(app.set_page, app.set_find)
	clear(app.set_nav)
	for sec in sections {
		b := C.gtk_button_new()
		add_class(b, 'section')
		pointer(b)
		set_class(b, 'on', find.trim_space() == '' && sec.id == app.set_section)
		line := hbox(9)
		pack(line, drawn(sec.glyph, 15), false, 0)
		pack(line, label(tr(sec.name)), true, 0)
		C.gtk_container_add(b, line)
		if sec.gap {
			C.gtk_widget_set_margin_top(b, 8)
		}
		set_str(b, c'section', sec.id)
		part_name(b, 'section ${sec.id}')
		connect(b, 'clicked', on_section, unsafe { nil })
		pack(app.set_nav, b, false, 0)
	}
	C.gtk_widget_show_all(app.set_nav)

	clear(app.set_body)
	all := setting_entries(app.settings, app.spaces.map(it.name).join(', '))
	title, shown := settings_shown(all, app.set_section, find)
	head := label(title)
	add_class(head, 'sethead')
	pack(app.set_body, head, false, 0)
	if shown.len == 0 {
		hint := label(tr('Try another word, like “glass”, “keywords” or “sleep”.'))
		add_class(hint, 'sethint')
		pack(app.set_body, hint, false, 0)
	}
	mut group := ''
	mut box := unsafe { nil }
	mut last := unsafe { nil }
	for e in shown {
		if box == unsafe { nil } || e.group != group {
			group = e.group
			lot := vbox(6)
			if group != '' {
				g := label(tr(group))
				add_class(g, 'setgroup')
				pack(lot, g, false, 0)
			}
			box = vbox(0)
			add_class(box, 'setbox')
			pack(lot, box, false, 0)
			pack(app.set_body, lot, false, 0)
		} else {
			add_class(last, 'divided')
		}
		last = setting_row(e)
		pack(box, last, false, 0)
	}
	C.gtk_widget_show_all(app.set_body)
	focus_again(app.set_page, held)
}

fn wrapped(text string, css string, chars int) voidptr {
	l := label(text)
	add_class(l, css)
	C.gtk_label_set_line_wrap(l, 1)
	C.gtk_label_set_line_wrap_mode(l, C.PANGO_WRAP_WORD_CHAR)
	C.gtk_label_set_max_width_chars(l, chars)
	return l
}

fn setting_row(e SettingEntry) voidptr {
	words := vbox(2)
	// Beside a control the words ask for less, so the row wraps them and never widens the column.
	chars := if e.below { 64 } else { 30 }
	pack(words, wrapped(if e.key.starts_with('ext:') { e.title } else { tr(e.title) }, 'settitle', chars), false, 0)
	if e.desc != '' {
		pack(words, wrapped(tr(e.desc), 'setdesc', chars), false, 0)
	}
	row := if e.below { vbox(10) } else { hbox(12) }
	add_class(row, 'setrow')
	// An installed extension's icon leads its row.
	if e.key.starts_with('ext:') {
		if x := ext_of(e.key.all_after(':')) {
			lead := ext_mark(x)
			C.gtk_widget_set_size_request(lead, 24, 24)
			C.gtk_widget_set_valign(lead, C.GTK_ALIGN_CENTER)
			pack(row, lead, false, 0)
		}
	}
	pack(row, words, !e.below, 0)
	control := setting_control(e.key)
	if control != unsafe { nil } {
		if !e.below {
			C.gtk_widget_set_valign(control, C.GTK_ALIGN_CENTER)
		}
		pack(row, control, false, 0)
	}
	return row
}

// A setting's control as Antarjāla's self-test names it (view.rs `toggle`, `pictures`).
fn part_id(key string) string {
	return match key {
		'wall_behind' { 'set-behind' }
		'side_hides' { 'set-hides' }
		'hide_new_tab_row' { 'set-newtab' }
		'shows_reading' { 'set-reading' }
		'show_address_bar' { 'set-addrbar' }
		'space_containers' { 'set-containers' }
		'sync_include_vault' { 'set-sync-vault' }
		'ai_enabled' { 'set-ai' }
		'mcp_enabled' { 'set-mcp' }
		'mcp_allow_interact' { 'set-mcp-interact' }
		'passkey_password' { 'set-passkey-password' }
		'vault_stay_open' { 'set-stay-open' }
		'keep_awake' { 'set-awake' }
		'download_ask' { 'set-dl-ask' }
		'download_forget' { 'dl-list' }
		'peek', 'glass', 'dusk', 'tiles', 'shield', 'easy_read', 'calm', 'vault_require_https' { 'set-${key}' }
		'where' { 'layout' }
		'page_card' { 'page' }
		'password_second' { 'keeper-second' }
		'passwords' { 'keeper' }
		'password_app' { 'keeper-app' }
		'sync_place' { 'sync-place' }
		'sync_mode' { 'sync-mode' }
		else { key }
	}
}

// An on/off setting's state, by its name in settings.json.
fn setting_on(key string) bool {
	s := app.settings
	return match key {
		'peek' { s.peek }
		'glass' { s.glass }
		'dusk' { s.dusk }
		'wall_behind' { s.wall_behind }
		'side_hides' { s.side_hides }
		'hide_new_tab_row' { s.hide_new_tab_row }
		'tiles' { s.tiles }
		'shows_reading' { s.shows_reading }
		'show_address_bar' { s.show_address_bar }
		'space_containers' { s.space_containers }
		'sync_ftp_tls' { sync_here().ftp_tls }
		'sync_include_vault' { s.sync_include_vault }
		'ai_enabled' { s.ai_enabled }
		'mcp_enabled' { s.mcp_enabled }
		'mcp_allow_interact' { s.mcp_allow_interact }
		'keep_awake' { s.keep_awake }
		'download_ask' { s.download_ask }
		'shield' { s.shield }
		'easy_read' { s.easy_read }
		'calm' { s.calm }
		'vault_require_https' { s.vault_require_https }
		'passkey_password' { s.passkey_password }
		'vault_stay_open' { s.vault_stay_open }
		else { false }
	}
}

fn setting_control(key string) voidptr {
	s := app.settings
	p := sync_here()
	if key.starts_with('ext:') {
		return ext_controls(key.all_after(':'))
	}
	return match key {
		'' {
			unsafe { nil }
		}
		'engine' {
			mut kinds := engines.map([it.id, it.name])
			kinds << ['custom', 'Custom']
			b := vbox(8)
			pack(b, picks(key, kinds, s.engine), false, 0)
			if s.engine == 'custom' {
				pack(b, setting_entry('custom_engine', s.custom_engine, fill('Custom engine: {example}', {'example': 'kagi.com/search?q=%s'})),
					false, 0)
			}
			b
		}
		'translate_to', 'language' {
			mut tongues := [['', fill("This desktop's ({name})", {'name': lang_name(system_lang())})], ['en', 'English']]
			tongues << langs.map([it.code, it.name])
			picks(key, tongues, if key == 'language' { s.language } else { s.translate_to })
		}
		'keywords' {
			keywords_box()
		}
		'theme' {
			picks(key, [['system', 'System'], ['light', 'Light'], ['dark', 'Dark']], s.theme)
		}
		'skin' {
			picks(key, [['plain', 'Plain'], ['lamp', 'Lamp'], ['desktop', 'Desktop']], s.skin)
		}
		'glass_clear' {
			picks(key, [['0', 'Tinted'], ['0.5', 'Half'], ['1', 'Clear']], clear_id(s.glass_clear))
		}
		'wall' {
			wall_box()
		}
		'wall_strength' {
			picks(key, [['1', '100%'], ['0.7', '70%'], ['0.4', '40%']], strength_id(s.wall_strength))
		}
		'where' {
			shots(key, [['top', 'Top'], ['left', 'Left'], ['right', 'Right']], if s.layout == 'top' {
				'top'
			} else {
				s.side_position
			})
		}
		'page_card' {
			shots(key, [['card', 'As a card'], ['edge', 'Edge to edge']], if s.page_card {
				'card'
			} else {
				'edge'
			})
		}
		'side_compact' {
			picks(key, [['false', 'Expanded'], ['true', 'Icons only']], if s.side_compact {
				'true'
			} else {
				'false'
			})
		}
		'sleep_minutes' {
			picks(key, [['15', fill('{n} min', {'n': '15'})], ['30', fill('{n} min', {'n': '30'})], ['60', 'An hour'], ['0', 'Never']],
				s.sleep_minutes.str())
		}
		'space_name' {
			setting_entry(key, cur().name, "This space's name")
		}
		'clear_data' {
			act_button('Clear data', on_clear_data)
		}
		'passwords' {
			picks(key, [['browser', 'This browser'], ['bitwarden', 'Bitwarden / Vaultwarden'],
				['app', 'A password manager app'], ['extension', 'A password manager extension']], keeper())
		}
		'text_size' {
			picks(key, [['phone', 'Default'], ['large', 'Large'], ['larger', 'Larger'], ['largest', 'Largest']], s.text_size)
		}
		'password_saving' {
			picks(key, [['save', 'Save on its own'], ['ask', 'Ask each time']], s.password_saving)
		}
		'vault_lock_minutes' {
			picks(key, [['5', '5 min'], ['15', '15 min'], ['30', '30 min'], ['60', 'An hour'], ['0', 'Never']], s.vault_lock_minutes.str())
		}
		'vault_clipboard_seconds' {
			picks(key, [['15', '15 s'], ['30', '30 s'], ['60', '60 s']], s.vault_clipboard_seconds.str())
		}
		'bw_server' {
			b := vbox(6)
			pack(b, picks('bitwarden_server', bw_servers, bw_server_choice(s.bitwarden_server)), false, 0)
			e := setting_entry('bitwarden_server', s.bitwarden_server, 'https://vault.example.org')
			part_name(e, 'bw-server')
			pack(b, e, false, 0)
			pack(b, setting_entry('bitwarden_ca_pem', s.bitwarden_ca_pem, '/path/to/ca.pem (optional)'), false, 0)
			b
		}
		'bw_account' {
			row := hbox(6)
			bw := bw_status()
			if bw.bw_unlocked {
				pack(row, act_button('Show', on_show_passwords), false, 0)
				pack(row, act_button('Sync', on_bw_sync), false, 0)
				locks := act_button('Lock', on_bw_lock)
				part_name(locks, 'bw-lock')
				pack(row, locks, false, 0)
			}
			if bw.bw_connected {
				out := act_button('Sign out', on_bw_logout)
				part_name(out, 'bw-out')
				pack(row, out, false, 0)
			}
			row
		}
		'generate' {
			row := hbox(6)
			pack(row, act_button('Password', on_generate_password), false, 0)
			words := act_button('Passphrase', on_generate_passphrase)
			part_name(words, 'gen-words')
			pack(row, words, false, 0)
			row
		}
		'bw_login' {
			b := vbox(6)
			email := setting_entry('bitwarden_email', s.bitwarden_email, 'you@example.com')
			part_name(email, 'bw-email')
			pack(b, email, false, 0)
			// Once the server asks for a code, that is all that is left to type.
			if app.bw_factors.len == 0 {
				pack(b, secret_entry('bw-password', 'Master password', on_bw_login), false, 0)
			} else {
				code := C.gtk_entry_new()
				C.gtk_entry_set_placeholder_text(code, cs(tr('Two-factor code')))
				part_name(code, 'bw-code')
				connect(code, 'activate', on_bw_login, unsafe { nil })
				pack(b, code, false, 0)
			}
			enter := act_button('Sign in', on_bw_login)
			C.gtk_widget_set_halign(enter, C.GTK_ALIGN_START)
			part_name(enter, 'bw-login')
			bw_say_line(b)
			pack(b, enter, false, 0)
			b
		}
		'bw_unlock' {
			b := vbox(6)
			line := hbox(6)
			pack(line, secret_entry('bw-password', 'Master password', on_bw_unlock), true, 0)
			enter := act_button('Unlock', on_bw_unlock)
			part_name(enter, 'bw-unlock')
			pack(line, enter, false, 0)
			pack(b, line, false, 0)
			bw_say_line(b)
			b
		}
		'password_app' {
			own := if keeper_apps.any(it[0] == s.password_app) { s.password_app } else { 'own' }
			mut apps := keeper_apps.clone()
			apps << ['own', 'Your own adapter']
			picks(key, apps, own)
		}
		'pw_path' {
			ext_entry_line('/full/path/to/your-adapter', 'Use', on_pw_path)
		}
		'password_second' {
			mut all := [['', 'None'], ['bitwarden', 'Bitwarden / Vaultwarden']]
			all << keeper_apps
			picks(key, all.filter(it[0] == '' || (it[0] != s.passwords && (s.passwords != 'app' || it[0] != s.password_app))), second_keeper())
		}
		'pw_connect' {
			named_button('pw-connect', 'Connect', on_pw_connect)
		}
		'pw_connect_2' {
			named_button('pw-connect-2', 'Connect', on_pw_connect_2)
		}
		'pw_check_2' {
			act_button('Check', on_pw_check_2)
		}
		'pw_check' {
			act_button('Check', on_pw_check)
		}
		'pw_store' {
			act_button('Open the store', on_pw_store)
		}
		'crash_logs' {
			row := hbox(6)
			for b in [['Copy', 'crash-copy'], ['Report…', 'crash-report']] {
				w := act_button(b[0], if b[1] == 'crash-copy' { on_crash_copy } else { on_crash_report })
				part_name(w, b[1])
				pack(row, w, false, 0)
			}
			row
		}
		'pw_show' {
			act_button('Show', on_show_passwords)
		}
		'bring' {
			bring_buttons()
		}
		'marks_in' {
			marks_buttons()
		}
		'marks_out', 'logins_out' {
			w := act_button('Choose where…', on_take_out)
			part_name(w, key)
			set_str(w, c'do', key)
			w
		}
		'download_folder' {
			row := hbox(6)
			pack(row, named_button('dl-choose', 'Choose folder…', on_choose_downloads), false, 0)
			if s.download_folder != '' {
				pack(row, named_button('dl-usual', 'Use the usual folder', on_usual_downloads), false, 0)
			}
			row
		}
		'download_forget' {
			picks(key, [['keep', 'Until I clear it'], ['quit', 'Until I close the browser']], if s.download_forget { 'quit' } else { 'keep' })
		}
		'sync_place' {
			mut spots := [][]string{}
			for n in 0 .. s.sync_more.len + 1 {
				spots << [n.str(), '${n + 1}. ' + tr((sync_modes.filter(it[0] == s.sync_place(n).mode)[0] or { sync_modes[0] })[1])]
			}
			if spots.len < sync_places {
				spots << [spots.len.str(), 'Add a backup']
			}
			picks(key, spots, app.sync_at.str())
		}
		'sync_mode' {
			picks(key, sync_modes, p.mode)
		}
		'sync_device_name' {
			setting_entry(key, s.sync_device_name, 'Linux Laptop')
		}
		'sync_secret' {
			secret_entry(key, 'Password', on_sync_save)
		}
		'sync_passphrase' {
			secret_entry(key, 'Encryption passphrase (min 8 chars)', on_sync_save)
		}
		'sync_save' {
			row := hbox(6)
			pack(row, named_button('sync-save', 'Save & sync', on_sync_save), false, 0)
			if app.sync_at <= s.sync_more.len && s.sync_mode != 'off' {
				gone := act_button(if s.sync_more.len > 0 { 'Remove' } else { 'Reset' }, on_sync_remove)
				part_name(gone, 'sync-reset')
				pack(row, gone, false, 0)
			}
			row
		}
		'sync_folder' {
			setting_entry(key, p.folder, '/path/to/synced-folder')
		}
		'sync_webdav_url' {
			setting_entry(key, p.webdav_url, 'https://nas.example.com/dav')
		}
		'sync_webdav_user' {
			setting_entry(key, p.webdav_user, 'Username')
		}
		'sync_oauth_client_id' {
			b := vbox(6)
			pack(b, setting_entry(key, p.oauth_client_id, 'OAuth Client ID (optional if built-in)'), false, 0)
			pack(b, secret_entry('sync_oauth_client_secret', 'OAuth Client Secret (optional, kept private)', on_sync_save), false, 0)
			pack(b, secret_entry('sync_oauth_token', 'Access token (optional manual override)', on_sync_save), false, 0)
			b
		}
		'sync_oauth_connect' {
			act_button('Connect account', on_sync_oauth_connect)
		}
		'sync_nas_host' {
			setting_entry(key, p.nas_host, 'nas.local or 192.168.1.10')
		}
		'sync_nas_port' {
			setting_entry(key, if p.nas_port == 0 { '' } else { '${p.nas_port}' }, 'Port (default: 22 / 21 / 445 / 2049)')
		}
		'sync_nas_user' {
			setting_entry(key, p.nas_user, 'Username')
		}
		'sync_nas_share' {
			setting_entry(key, p.nas_share, 'Share name or NFS export (/volume1/sync)')
		}
		'sync_nas_path' {
			setting_entry(key, p.nas_path, 'Remote subfolder or local mount path')
		}
		'sync_ssh_key' {
			setting_entry(key, p.ssh_key, '~/.ssh/id_ed25519 (optional)')
		}
		'sync_interval_minutes' {
			picks(key, [['0', 'Manual'], ['5', '5 min'], ['15', '15 min'], ['30', '30 min'], ['60', '60 min']], '${s.sync_interval_minutes}')
		}
		'ai_provider' {
			picks(key, [['ollama', 'Ollama (Local)'], ['gemini', 'Gemini'], ['openai', 'OpenAI'], ['anthropic', 'Anthropic'], ['openrouter', 'OpenRouter']], s.ai_provider)
		}
		'ai_endpoint' {
			hint := match s.ai_provider {
				'openai' { 'https://api.openai.com/v1' }
				'gemini' { 'https://generativelanguage.googleapis.com/v1beta' }
				'anthropic' { 'https://api.anthropic.com/v1' }
				'openrouter' { 'https://openrouter.ai/api/v1' }
				else { 'http://127.0.0.1:11434' }
			}
			setting_entry(key, s.ai_endpoint, hint)
		}
		'ai_model' {
			hint := match s.ai_provider {
				'openai' { 'gpt-4o-mini' }
				'gemini' { 'gemini-2.5-flash' }
				'anthropic' { 'claude-sonnet-4-20250514' }
				'openrouter' { 'openai/gpt-4o-mini' }
				else { 'llama3.2' }
			}
			setting_entry(key, s.ai_model, hint)
		}
		'mcp_address' {
			acts := hbox(6)
			at := act_button('Copy address', on_mcp_copy_address)
			part_name(at, 'mcp-address')
			pack(acts, at, false, 0)
			whole := act_button('Copy config with key', on_mcp_copy_http_config)
			part_name(whole, 'mcp-config')
			pack(acts, whole, false, 0)
			acts
		}
		'mcp_config' {
			act_button('Copy config', on_mcp_copy_config)
		}
		'ai_api_key' {
			line := hbox(6)
			e := C.gtk_entry_new()
			C.gtk_entry_set_visibility(e, 0)
			C.gtk_entry_set_placeholder_text(e, cs(tr('API key')))
			pack(line, e, true, 0)
			b := flat_button('Save key')
			pointer(b)
			add_class(b, 'act')
			pack(line, b, false, 0)
			connect(b, 'clicked', on_ai_save_key, e)
			connect(e, 'activate', on_ai_save_key, e)
			line
		}
		'open_store' {
			act_button('Open the store', on_open_store)
		}
		'ext_add' {
			ext_entry_line('A store link or a 32-letter id', 'Add', on_ext_add)
		}
		'ext_load' {
			ext_entry_line(fill('The folder, like {example}', {'example': '~/my-extension'}), 'Load', on_ext_load)
		}
		else {
			sw := C.gtk_switch_new()
			C.gtk_switch_set_active(sw, gb(setting_on(key)))
			set_str(sw, c'key', key)
			part_name(sw, 'switch ${part_id(key)}')
			connect(sw, 'state-set', on_setting_switch, unsafe { nil })
			pointer(sw)
			sw
		}
	}
}

fn on_ai_save_key(_ voidptr, e voidptr) {
	if !core_load() {
		show_note('Install libantarjala_core.so for AI assistant')
		return
	}
	key := entry_text(e).trim_space()
	C.gtk_entry_set_text(e, c'')
	req := json2.encode({
		'op':       'ai_set_key'
		'provider': app.settings.ai_provider
		'key':      key
	})
	res := core_call(req)
	obj := json2.decode[json2.Any](res) or {
		show_note(res)
		return
	}.as_map()
	err := (obj['error'] or { json2.Any('') }).str()
	if err != '' {
		show_note(err)
		return
	}
	show_note(if key == '' { tr('API key cleared') } else { tr('API key saved privately') })
}

fn act_button(text string, handler voidptr) voidptr {
	b := flat_button(text)
	pointer(b)
	add_class(b, 'act')
	C.gtk_widget_set_valign(b, C.GTK_ALIGN_CENTER)
	connect(b, 'clicked', handler, unsafe { nil })
	return b
}

fn named_button(part string, text string, handler voidptr) voidptr {
	b := act_button(text, handler)
	part_name(b, part)
	return b
}

fn on_show_passwords(_ voidptr, _ voidptr) {
	open_panel('passwords')
}

const keepassxc_how = 'In KeePassXC, turn on Settings › Browser Integration. Then connect here and give this browser a name there, once'

// The second manager, unless it is the one in use.
fn second_keeper() string {
	s := app.settings
	v := s.password_second
	return if v == s.passwords || (s.passwords == 'app' && v == s.password_app) || s.passwords == 'extension' { '' } else { v }
}

fn on_pw_connect(_ voidptr, _ voidptr) {
	connect_keeper()
}

fn on_pw_connect_2(_ voidptr, _ voidptr) {
	keeper_as('second', connect_keeper)
}

fn on_pw_check_2(_ voidptr, _ voidptr) {
	keeper_as('second', check_keeper)
}

fn on_pw_check(_ voidptr, _ voidptr) {
	check_keeper()
}

fn on_pw_store(_ voidptr, _ voidptr) {
	show_tab(new_tab('https://chromewebstore.google.com/search/password%20manager', false,
		active_id()))
}

// Your own adapter: a program the browser runs, so only this box sets it, and only to a file.
fn on_pw_path(_ voidptr, e voidptr) {
	typed := entry_text(e).trim_space()
	if os.is_abs_path(typed) && os.is_file(typed) {
		app.settings.password_app = typed
		settings_changed()
		settings_soon()
		show_note('Your adapter is set')
	} else {
		show_note("That isn't the full path of a file")
	}
}

const sync_modes = [['off', 'Off'], ['folder', 'Folder'], ['gdrive', 'Google Drive'], ['onedrive', 'OneDrive'], ['icloud', 'iCloud+'],
	['dropbox', 'Dropbox'], ['webdav', 'WebDAV'], ['sftp', 'SSH / SFTP'], ['ftp', 'FTP / FTPS'], ['smb', 'SMB'], ['nfs', 'NFS']]

// How this place stands.
fn sync_line(st SyncStatus, p SyncPlace) string {
	at := st.places[app.sync_at] or { PlaceStatus{} }
	return if app.sync_say != '' {
		app.sync_say
	} else if p == app.settings.sync_place(app.sync_at) && at.last_sync > 0 {
		fill('Last copied here {when}', {'when': ago(at.last_sync)})
	} else if p == app.settings.sync_place(app.sync_at) && p.mode != 'off' {
		'' // saved, never reached: the row above says why
	} else {
		'Nothing is copied here until you save'
	}
}

fn setting_entry(key string, text string, hint string) voidptr {
	e := C.gtk_entry_new()
	C.gtk_entry_set_text(e, cs(text))
	C.gtk_entry_set_placeholder_text(e, cs(tr(hint)))
	set_str(e, c'key', key)
	part_name(e, key)
	connect(e, 'changed', on_setting_text, unsafe { nil })
	return e
}

fn bw_say_line(b voidptr) {
	if app.bw_say == '' {
		return
	}
	l := label(app.bw_say)
	C.gtk_label_set_line_wrap(l, 1)
	part_name(l, 'bw-say')
	pack(b, l, false, 0)
}

// A box for a secret: shown as dots, and never kept in the settings.
fn secret_entry(part string, hint string, enter voidptr) voidptr {
	e := C.gtk_entry_new()
	C.gtk_entry_set_visibility(e, 0)
	C.gtk_entry_set_placeholder_text(e, cs(tr(hint)))
	part_name(e, part)
	connect(e, 'activate', enter, unsafe { nil })
	return e
}

// Chips (and the background's samples) that wrap at the row's width.
fn flow() voidptr {
	f := C.search_flow_new()
	add_class(f, 'flow')
	return f
}

// A thing to click that sets `key` to `value`.
fn pick_of(b voidptr, key string, value string, on bool) voidptr {
	pointer(b)
	C.gtk_widget_set_halign(b, C.GTK_ALIGN_START)
	set_class(b, 'on', on)
	set_str(b, c'key', key)
	set_str(b, c'value', value)
	connect(b, 'clicked', on_pick, unsafe { nil })
	return b
}

// One choice of a few, as chips in a row.
fn picks(key string, options [][]string, now string) voidptr {
	// Those at a row's right stay on one line, flush with the switches; under the words they wrap.
	f := if key in ['theme', 'glass_clear', 'wall_strength', 'sleep_minutes', 'vault_clipboard_seconds', 'vault_lock_minutes', 'password_saving', 'text_size', 'side_compact'] { hbox(4) } else { flow() }
	for o in options {
		c := flat_button(o[1])
		add_class(c, 'pick')
		part_name(c, 'choice ${part_id(key)} ${o[1]}')
		C.gtk_container_add(f, pick_of(c, key, o[0], o[0] == now))
	}
	return f
}

fn on_pick(b voidptr, _ voidptr) {
	set_setting(get_str(b, c'key'), get_str(b, c'value'))
	settings_changed()
	settings_soon()
}

// One choice of a few, each a small picture of the window it gives.
fn shots(key string, options [][]string, now string) voidptr {
	row := hbox(10)
	for o in options {
		b := C.gtk_button_new()
		add_class(b, 'shot')
		inner := vbox(5)
		pack(inner, shot_of(o[0]), false, 0)
		name := C.gtk_label_new(cs(tr(o[1])))
		add_class(name, 'shotname')
		pack(inner, name, false, 0)
		C.gtk_container_add(b, inner)
		part_name(b, 'picture ${part_id(key)} ${o[1]}')
		pack(row, pick_of(b, key, o[0], o[0] == now), false, 0)
	}
	return row
}

fn shot_of(kind string) voidptr {
	f := if kind == 'top' { vbox(4) } else { hbox(if kind == 'edge' { 0 } else { 4 }) }
	add_class(f, 'shotframe')
	C.gtk_widget_set_direction(f, C.GTK_TEXT_DIR_LTR) // a picture of real sides
	bar := vbox(0)
	add_class(bar, 'bar')
	page := vbox(0)
	add_class(page, 'pg')
	match kind {
		'top' {
			pack(f, bar, false, 0)
			pack(f, page, true, 0)
		}
		'right' {
			pack(f, page, true, 0)
			pack(f, bar, false, 0)
		}
		else {
			pack(f, bar, false, 0)
			pack(f, page, true, 0)
		}
	}
	add_class(f, kind)
	return f
}

// The background: a kind, then its gradients or colours, then the colour or picture typed.
fn wall_box() voidptr {
	s := app.settings
	b := vbox(8)
	pack(b, picks('wall', [['none', 'Off'], ['colour', 'A colour'], ['gradient', 'A gradient'],
		['picture', 'A picture']], s.wall), false, 0)
	chosen := s.wall_value.to_lower()
	if s.wall == 'gradient' {
		f := flow()
		for i, g in gradient_stops {
			c := flat_button(g[0])
			add_class(c, 'wallpick', 'w${i}')
			C.gtk_container_add(f, pick_of(c, 'wall_value', g[0], chosen == g[0]))
		}
		pack(b, f, false, 0)
	}
	if s.wall == 'colour' {
		f := flow()
		for i, w in swatches {
			c := C.gtk_button_new()
			add_class(c, 'swatch', 's${i}')
			C.gtk_widget_set_tooltip_text(c, cs('${tr(w[1])} ${w[0]}'))
			C.gtk_container_add(f, pick_of(c, 'wall_value', w[0], chosen == w[0].to_lower()))
		}
		pack(b, f, false, 0)
	}
	if s.wall in ['colour', 'picture'] {
		pack(b, setting_entry('wall_value', s.wall_value, "#hex, or a picture's path"), false,
			0)
	}
	return b
}

// Site keywords (Keyword.swift): word, its site, Delete; then two boxes and Add.
fn keywords_box() voidptr {
	b := vbox(0)
	app.keyword_list = vbox(0)
	pack(b, app.keyword_list, false, 0)
	fill_keywords()
	line := hbox(6)
	C.gtk_widget_set_margin_top(line, 6)
	app.keyword_word = C.gtk_entry_new()
	C.gtk_widget_set_direction(app.keyword_word, C.GTK_TEXT_DIR_LTR)
	C.gtk_entry_set_placeholder_text(app.keyword_word, c'yt')
	C.gtk_entry_set_width_chars(app.keyword_word, 6)
	pack(line, app.keyword_word, false, 0)
	app.keyword_where = C.gtk_entry_new()
	C.gtk_widget_set_direction(app.keyword_where, C.GTK_TEXT_DIR_LTR)
	C.gtk_entry_set_placeholder_text(app.keyword_where, c'youtube.com/results?search_query=%s')
	pack(line, app.keyword_where, true, 0)
	pack(line, act_button('Add', on_keyword_add), false, 0)
	pack(b, line, false, 0)
	app.keyword_why = label('')
	add_class(app.keyword_why, 'setdesc')
	C.gtk_widget_set_no_show_all(app.keyword_why, 1)
	pack(b, app.keyword_why, false, 4)
	connect(app.keyword_word, 'activate', on_keyword_add, unsafe { nil })
	connect(app.keyword_where, 'activate', on_keyword_add, unsafe { nil })
	return b
}

fn fill_keywords() {
	clear(app.keyword_list)
	for k in app.settings.keywords {
		line := hbox(10)
		add_class(line, 'keyword')
		word := label(k.keyword)
		add_class(word, 'settitle')
		C.gtk_widget_set_size_request(word, 60, -1)
		pack(line, word, false, 0)
		site := label(site_name(k.template))
		add_class(site, 'setdesc')
		C.gtk_label_set_ellipsize(site, C.PANGO_ELLIPSIZE_END)
		pack(line, site, true, 0)
		del := act_button('Delete', on_keyword_delete)
		set_str(del, c'word', k.keyword)
		pack(line, del, false, 0)
		pack(app.keyword_list, line, false, 0)
	}
	C.gtk_widget_show_all(app.keyword_list)
}

// GTK3's CSS has no cursor: a hand while the pointer is over something to click.
fn pointer(w voidptr) {
	C.gtk_widget_add_events(w, C.GDK_ENTER_NOTIFY_MASK | C.GDK_LEAVE_NOTIFY_MASK)
	connect(w, 'enter-notify-event', on_pointer_in, unsafe { nil })
	connect(w, 'leave-notify-event', on_pointer_out, unsafe { nil })
}

fn on_pointer_in(w voidptr, _ voidptr, _ voidptr) int {
	gw := C.gtk_widget_get_window(w)
	if gw != unsafe { nil } {
		hand := C.gdk_cursor_new_from_name(C.gdk_window_get_display(gw), c'pointer')
		C.gdk_window_set_cursor(gw, hand)
		if hand != unsafe { nil } {
			C.g_object_unref(hand)
		}
	}
	return 0
}

fn on_pointer_out(w voidptr, _ voidptr, _ voidptr) int {
	gw := C.gtk_widget_get_window(w)
	if gw != unsafe { nil } {
		C.gdk_window_set_cursor(gw, unsafe { nil })
	}
	return 0
}
