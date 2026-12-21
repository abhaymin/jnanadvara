module main

import json2
import os

// search-rs/src/store.rs reads the same text and checks the same things.
fn test_files_read_as_search_rs_writes_them() {
	text := '{"space":1,"spaces":[{"name":"Home","active":0,"tabs":[{"url":"https://a.org/","title":"A","pinned":true}]},
            {"name":"Work","active":1,"tabs":[{"url":"","title":"","pinned":false},{"url":"https://b.org/","title":"B"}]}]}'
	s := json2.decode[Session](text)!
	assert s.space == 1
	assert s.spaces[1].tabs[1].url == 'https://b.org/'
	assert !s.spaces[1].tabs[1].pinned
	assert json2.decode[Session](json2.encode(s))! == s
	set := json2.decode[Settings]('{"theme":"dark","shield_paused":["x.org"]}')!
	assert set.theme == 'dark' && set.engine == 'google' && set.side_width == 232
	assert set.shield && set.sleep_minutes == 30
	assert set.glass && set.glass_clear == 0.5
	assert set.shield_paused == ['x.org']

	mut h := []Visit{}
	remember(mut h, 'https://a.org/', 'A', 1)
	remember(mut h, 'https://b.org/', 'B', 2)
	remember(mut h, 'https://a.org/', 'A again', 3)
	remember(mut h, 'about:blank', '', 4)
	assert h.len == 2
	assert h[0].url == 'https://a.org/' && h[0].visits == 2 && h[0].title == 'A again'

	marks := chrome_marks('{"roots":{"bookmark_bar":{"name":"Bar","type":"folder","children":[
            {"name":"Rust","type":"url","url":"https://rust-lang.org/"},
            {"name":"Docs","type":"folder","children":[{"name":"V","type":"url","url":"https://vlang.io/"}]}]}}}')
	assert marks.len == 2
	assert marks[1].title == 'V' && marks[1].folder == 'Bar/Docs'
}

// SPEC's two examples, as written there, and an older file without the new fields.
fn test_new_fields_read_and_round_trip() {
	set := json2.decode[Settings]('{"engine":"google","custom_engine":"","theme":"system","layout":"side",
  "folded":false,"side_width":232,"shield":true,"shield_paused":[],"language":"",
  "keep_awake":false,"awake_sites":[],"dusk":false,"dusk_off":[],"wall":"none",
  "wall_value":"","sleep_minutes":30,"glass":true,"glass_clear":0.5,
  "keywords":[{"keyword":"yt","template":"https://www.youtube.com/results?search_query=%s"}],
  "peek":true,"translate_to":"","side_position":"left","side_hides":false,
  "hide_new_tab_row":false,"wall_behind":false,"wall_strength":1.0,"tiles":false,
  "page_card":true}')!
	assert set.keywords.len == 1 && set.keywords[0].keyword == 'yt'
	assert set.peek && set.side_position == 'left' && set.wall_strength == 1.0
	assert json2.decode[Settings](json2.encode(set))! == set
	old := json2.decode[Settings]('{"theme":"dark"}')!
	assert old.keywords.len == 0 && old.peek && old.translate_to == ''
	assert old.side_position == 'left' && !old.side_hides && !old.hide_new_tab_row
	assert !old.wall_behind && old.wall_strength == 1.0 && !old.tiles

	s := json2.decode[Session]('{"space":0,"spaces":[{"name":"Home","active":0,
  "groups":[{"id":1,"name":"Group 1","collapsed":false,"colour":0}],
  "tabs":[{"url":"","title":"","pinned":false,"group":0}]}]}')!
	assert s.spaces[0].groups[0].name == 'Group 1' && s.spaces[0].tabs[0].group == 0
	assert json2.decode[Session](json2.encode(s))! == s
	before := json2.decode[Session]('{"spaces":[{"name":"Home","tabs":[{"url":"https://a.org/"}]}]}')!
	assert before.spaces[0].groups.len == 0 && before.spaces[0].tabs[0].group == 0
}

// The page as a card: on unless the file says otherwise, and kept across a save.
fn test_page_card_defaults_and_round_trips() {
	assert Settings{}.page_card
	assert json2.decode[Settings]('{"theme":"dark"}')!.page_card
	assert json2.encode(Settings{}).contains('"page_card":true')
	off := json2.decode[Settings]('{"page_card":false}')!
	assert !off.page_card
	assert !json2.decode[Settings](json2.encode(off))!.page_card
}

// A tile let go on another takes its place among the Home bookmarks; others stay put.
fn test_tiles_move() {
	marks := [Bookmark{'https://a/', 'A', 'Home'}, Bookmark{'https://x/', 'X', 'Work'},
		Bookmark{'https://b/', 'B', 'home'}, Bookmark{'https://c/', 'C', 'Home'}]
	assert move_tile(marks, 'https://c/', 'https://a/').map(it.title) == ['C', 'A', 'X', 'B']
	assert move_tile(marks, 'https://a/', 'https://c/').map(it.title) == ['X', 'B', 'C', 'A']
	assert move_tile(marks, 'https://x/', 'https://a/') == marks // not a tile
}

// An old search-v folder moves to jnanadvara, whole; one already there is left alone.
fn test_old_folder_moves_over() {
	data := os.join_path(os.temp_dir(), 'jnanadvara-home-${os.getpid()}')
	os.rmdir_all(data) or {}
	os.mkdir_all(os.join_path(data, 'search-v'))!
	os.write_file(os.join_path(data, 'search-v', 'settings.json'), '{"theme":"dark"}')!
	defer {
		os.rmdir_all(data) or {}
	}
	os.setenv('XDG_DATA_HOME', data, true)
	os.unsetenv('SEARCH_HOME')
	assert home() == os.join_path(data, 'jnanadvara')
	assert !os.exists(os.join_path(data, 'search-v'))
	assert os.read_file(os.join_path(data, 'jnanadvara', 'settings.json'))! == '{"theme":"dark"}'
	os.mkdir_all(os.join_path(data, 'search-v'))!
	home()
	assert os.is_dir(os.join_path(data, 'search-v'))
}

// Gradients saved under the old names read as the new ones.
fn test_old_gradient_names() {
	assert renamed_gradient('dawn') == 'wheat' && renamed_gradient('sea') == 'lagoon'
	assert renamed_gradient('moss') == 'tide' && renamed_gradient('dusk') == 'seaweed'
	assert renamed_gradient('noir') == 'noir' && renamed_gradient('#fff') == '#fff'
	dir := os.join_path(os.temp_dir(), 'jnanadvara-walls-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
		os.unsetenv('SEARCH_HOME')
	}
	os.setenv('SEARCH_HOME', dir, true)
	os.write_file(os.join_path(dir, 'settings.json'), '{"wall":"gradient","wall_value":"dusk"}')!
	assert load_settings().wall_value == 'seaweed'
	assert gradient('dusk') == gradient('seaweed') && gradient('') == gradient('wheat')
}

fn test_closed_tab_recovery_is_bounded_and_excludes_private_and_non_web_pages() {
	mut tabs := []SavedTab{}
	remember_closed(mut tabs, 'https://private.example/', 'Private', true)
	remember_closed(mut tabs, '', 'Blank', false)
	assert tabs.len == 0
	for i in 0 .. 105 {
		remember_closed(mut tabs, 'https://example.org/${i}', 'Page', false)
	}
	assert tabs.len == closed_tab_limit
	assert tabs[0].url == 'https://example.org/5'
	remember_closed(mut tabs, 'file:///home/user/document', 'Local', false)
	remember_closed(mut tabs, 'search://settings', 'Settings', false)
	saved := closed_for_disk(tabs)
	assert saved.len == closed_tab_limit - 2
	assert saved.last().url == 'https://example.org/104'
	mut restored := json2.decode[[]SavedTab](json2.encode(saved))!
	last := restored.pop()
	assert last.url == 'https://example.org/104'
	assert closed_for_disk(restored) == restored
}

fn test_private_downloads_are_not_persisted() {
	normal := Download{url: 'https://example.org/file', path: 'normal.bin'}
	private_download := Download{path: 'private.bin', private: true}
	saved := downloads_for_disk([normal, private_download])
	assert saved == [normal]
	assert !json2.encode(saved).contains('private.bin')
}
