module main

import crypto.sha256
import os

// Unknown types, launchers and ambiguous filenames stay in the file manager.
fn direct_download(path string) bool {
	name := os.file_name(path).to_lower()
	if name.contains_any('#?%\\\r\n') || name.contains('\u202e') {
		return false
	}
	return os.file_ext(name) in ['.txt', '.pdf', '.jpg', '.jpeg', '.png', '.webp', '.gif',
		'.mp3', '.mp4', '.wav', '.webm']
}

fn report_allowed(done bool, private bool, private_tab bool) bool {
	return done && !private && !private_tab
}

fn report_address(hash string) string {
	return 'https://www.virustotal.com/gui/file/' + hash
}

fn download_hash(path string) !string {
	if os.is_link(path) || !os.is_file(path) {
		return error('Choose a regular file')
	}
	mut f := os.open(path)!
	defer { f.close() }
	mut digest := sha256.new()
	mut buf := []u8{len: 65536}
	mut left := os.file_size(path)
	for left > 0 {
		n := f.read(mut buf)!
		if n == 0 || u64(n) > left {
			return error('File changed')
		}
		digest.write(buf[..n])!
		left -= u64(n)
	}
	return digest.sum([]u8{}).hex()
}

fn scan_label(code int) string {
	return match code {
		0 { 'No detections reported' }
		1 { 'Detection reported' }
		else { 'Scan unavailable' }
	}
}

fn downloads_in(chosen string, usual string) string {
	return if os.is_abs_path(chosen) && os.is_dir(chosen) { chosen } else { usual }
}

// A name in that folder that no file has.
fn free_path(dir string, name string) string {
	ext := os.file_ext(name)
	stem := name[..name.len - ext.len]
	mut path := os.join_path(dir, name)
	for n := 1; os.exists(path); n++ {
		path = os.join_path(dir, '${stem} (${n})${ext}')
	}
	return path
}
