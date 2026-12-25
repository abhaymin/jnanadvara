module main

import json2

fn test_private_downloads_are_not_persisted() {
	normal := Download{url: 'https://example.org/file', path: 'normal.bin'}
	private_download := Download{path: 'private.bin', private: true}
	saved := downloads_for_disk([normal, private_download])
	assert saved == [normal]
	assert !json2.encode(saved).contains('private.bin')
}

fn test_clear_finished_preserves_unfinished_and_private_history_filter() {
	active := Download{path: 'active.bin', private: true}
	stopped := Download{path: 'stopped.bin'}
	rows := unfinished_downloads([Download{done: true}, active, stopped,
		Download{done: true, private: true}])
	assert rows == [active, stopped]
	assert downloads_for_disk(rows) == [stopped]
}

// Lists from before a download's time was kept still read.
fn test_a_download_without_its_time_reads() {
	old := json2.decode[[]Download]('[{"url":"https://a.org/f","path":"/x/f","done":true}]')!
	assert old == [Download{url: 'https://a.org/f', path: '/x/f', done: true}]
	assert download_when(old[0]) == 0
	assert download_when(Download{when: 7}) == 7
}
