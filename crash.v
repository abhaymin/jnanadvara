// Crash logs, which antarjala-core keeps for both browsers (../antarjala/core/src/crash.rs), and what a start does
// about the last one: tells of a crash, and opens a vault that was left open.
module main

import x.json2

const report_url = 'https://github.com/abhaymin/jnanadvara/issues/new?title=Crash+report'

fn C.webkit_get_major_version() u32
fn C.webkit_get_minor_version() u32
fn C.webkit_get_micro_version() u32

struct CrashLogs {
	n      int
	latest string
}

fn crash_logs() CrashLogs {
	m := json2.decode[json2.Any](core_call('{"op":"crash_logs"}')) or { return CrashLogs{} }
	return CrashLogs{
		n:      jat(m, 'n').int()
		latest: jstr(jat(m, 'latest'))
	}
}

fn started() {
	if !core_load() {
		return
	}
	engine := 'WebKitGTK ${C.webkit_get_major_version()}.${C.webkit_get_minor_version()}.${C.webkit_get_micro_version()}'
	said := json2.decode[json2.Any](core_call(json2.encode({
		'op':     'crash_watch'
		'app':    'Jñānadvāra ${mcp_server_version}${trial}'
		'engine': engine
	}))) or { json2.Any(json2.null) }
	if jbool(jat(said, 'news')) or { false } {
		show_offer('Something went wrong last time. A crash log is kept on this device', 'Report…')
		app.offer_do = crash_report
	}
	if app.settings.vault_stay_open && uses_bitwarden() {
		spawn vault_resume()
	}
}

// The keyring may take its time.
fn vault_resume() {
	key := lookup_password('bitwarden', 'vault key') or { return }
	core_call(json2.encode({'op': 'vault_resume', 'keeper': 'bitwarden', 'key': key}))
	C.g_idle_add(on_vault_resumed, unsafe { nil })
}

fn on_vault_resumed(_ voidptr) int {
	settings_soon()
	passwords_load()
	return 0
}

fn on_crash_copy(_ voidptr, _ voidptr) {
	C.gtk_clipboard_set_text(clipboard(), cs(crash_logs().latest), -1)
	show_note('Crash log copied')
}

fn on_crash_report(_ voidptr, _ voidptr) {
	crash_report()
}

// The newest log on the clipboard, and the page to report it on. Nothing goes until the person puts it there.
fn crash_report() {
	C.gtk_clipboard_set_text(clipboard(), cs(crash_logs().latest), -1)
	show_tab(new_tab(report_url, false, 0))
	show_note('Crash log copied. Read it, then paste it in the report: anyone can see it there')
}
