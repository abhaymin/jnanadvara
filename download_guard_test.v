module main

import os

fn test_download_guard() {
	assert direct_download('picture.JPG')
	for path in ['x.pdf.EXE', 'app.desktop', 'x.sh', 'x.exe#x.jpg', 'noextension', 'x.svg'] {
		assert !direct_download(path)
	}
	assert report_allowed(true, false, false)
	assert !report_allowed(true, true, false)
	assert !report_allowed(true, false, true)
	assert !report_allowed(false, false, false)
	path := os.join_path(os.temp_dir(), 'jnana-hash-${os.getpid()}')
	os.write_file(path, 'abc')!
	defer { os.rm(path) or {} }
	hash := download_hash(path)!
	assert hash == 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
	assert report_address(hash) == 'https://www.virustotal.com/gui/file/' + hash
}

fn test_scan_results() {
	assert scan_label(0) == 'No detections reported'
	assert scan_label(1) == 'Detection reported'
	assert scan_label(2) == 'Scan unavailable'
}
