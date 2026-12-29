module main

import json2
import os

fn test_private_downloads_are_not_persisted() {
	normal := Download{url: 'https://example.org/file', path: 'normal.bin'}
	private_download := Download{path: 'private.bin', private: true}
	saved := downloads_for_disk([normal, private_download], false)
	assert saved == [normal]
	assert !json2.encode(saved).contains('private.bin')
}

fn test_clear_finished_preserves_unfinished_and_private_history_filter() {
	active := Download{path: 'active.bin', private: true}
	stopped := Download{path: 'stopped.bin'}
	rows := unfinished_downloads([Download{done: true}, active, stopped,
		Download{done: true, private: true}])
	assert rows == [active, stopped]
	assert downloads_for_disk(rows, false) == [stopped]
}

// Lists from before a download's time was kept still read.
fn test_a_download_without_its_time_reads() {
	old := json2.decode[[]Download]('[{"url":"https://a.org/f","path":"/x/f","done":true}]')!
	assert old == [Download{url: 'https://a.org/f', path: '/x/f', done: true}]
	assert download_when(old[0]) == 0
	assert download_when(Download{when: 7}) == 7
}

fn test_the_list_goes_but_what_did_not_finish_stays() {
	stopped := Download{path: 'stopped.bin'}
	assert downloads_for_disk([Download{path: 'done.bin', done: true}, stopped], true) == [stopped]
}

fn test_downloads_go_to_the_chosen_folder_while_it_is_there() {
	dir := os.join_path(os.temp_dir(), 'jn-dl-${os.getpid()}')
	os.mkdir_all(dir)!
	assert downloads_in(dir, '/usual') == dir
	os.rmdir(dir)!
	assert downloads_in(dir, '/usual') == '/usual'
	assert downloads_in('not/a/full/path', '/usual') == '/usual'
	assert downloads_in('', '/usual') == '/usual'
}

fn test_a_file_never_takes_anothers_place() {
	dir := os.join_path(os.temp_dir(), 'jn-free-${os.getpid()}')
	os.mkdir_all(dir)!
	assert free_path(dir, 'a.txt') == os.join_path(dir, 'a.txt')
	os.write_file(os.join_path(dir, 'a.txt'), '')!
	assert free_path(dir, 'a.txt') == os.join_path(dir, 'a (1).txt')
	os.rmdir_all(dir)!
}
