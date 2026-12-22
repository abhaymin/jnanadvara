// Opt-in in-process Rust sync ABI. The main browser build does not import this module.
module syncnative

#flag -lantarjala_core

fn C.antarjala_sync_create_vault_v1() &char
fn C.antarjala_sync_mounted_v1(input &u8, len usize) &char
fn C.antarjala_sync_free_v1(result &char)

fn take_result(raw &char) !string {
	if isnil(raw) {
		return error('sync native response unavailable')
	}
	// cstring_to_vstring copies the string before Rust frees its allocation.
	defer {
		C.antarjala_sync_free_v1(raw)
	}
	return unsafe { cstring_to_vstring(raw) }
}

// Explicit first-time vault provisioning only. Does not return a secret key.
// Invoke off the UI thread, and never on an existing vault as recovery.
pub fn create_vault() !string {
	return take_result(C.antarjala_sync_create_vault_v1())
}

// Input is an explicitly selected absolute folder and the local bookmark manifest,
// as UTF-8 JSON. The result is JSON; a false 'ok' never replaces local data.
// This is blocking and must only be called from a trusted background worker.
pub fn sync_mounted(request_json string) !string {
	if request_json.len == 0 || request_json.len > 8 * 1024 * 1024 + 8192 {
		return error('invalid sync request size')
	}
	return take_result(C.antarjala_sync_mounted_v1(request_json.str, usize(request_json.len)))
}
