module main

// SPEC › Settings is a tab, and so are Passwords and Downloads: only the app opens them.
fn test_own_addresses_are_the_apps_own() {
	assert may_load('', 'https://example.com')
	assert may_load('https://a.org/', 'https://b.org/')
	app.spaces = [&Space{
		name: 'Home'
	}]
	app.space = 0
	app.next = 1
	for own in [settings_url, passwords_url, downloads_url] {
		// Nothing loads a tab to one of them, or away from it.
		assert !may_load('', own)
		assert !may_load('https://a.org/', own)
		assert !may_load(own, 'https://example.com')
		// Typed, the address is searched, never gone to.
		for typed in [own, own.replace('://', ':'), own.replace('search:', 'SEARCH:')] {
			to := destination(typed, 'https://duckduckgo.com/?q=%s') or { '' }
			assert to.starts_with('https://duckduckgo.com/?q='), typed
		}
		// A new tab is never made at it (a page's link, an extension's tabs.create).
		id := new_tab(own, false, 0)
		mut t := tab(id) or { panic('no tab') }
		assert t.url == ''
		assert !is_own(id)
		// Made one by the app, nothing loads it elsewhere and its tab has no page.
		t.url = own
		assert is_own(id)
		assert ensure_view(id) == unsafe { nil }
	}
	assert !is_own(new_tab('', false, 0))
}

// Find looks through every section's titles and lines, grouped by section.
fn test_find_a_setting() {
	all := setting_entries(Settings{}, 'Home')
	title, general := settings_shown(all, 'general', '')
	assert title == 'General'
	// Moving bookmarks is the core's work: without it, no rows for it.
	moving := if core_available() { ['Bring in bookmarks', 'Save bookmarks to a file'] } else { []string{} }
	mut rows := ['Search engine', 'Site keywords', 'Language', 'Translate pages to']
	rows << moving
	rows << 'Peek at links'
	assert general.map(it.title) == rows
	found, hits := settings_shown(all, 'general', '  SLEEP ')
	assert found == 'Settings matching “sleep”'
	assert hits.map(it.title) == ['Put tabs to sleep after', 'Keep selected sites awake']
	assert hits.all(it.group == 'Browsing')
	_, by_line := settings_shown(all, 'tabs', 'keyring')
	assert by_line.map(it.section) == ['passwords']
	none_title, nothing := settings_shown(all, 'tabs', 'zebra')
	assert none_title == 'Nothing matches “zebra”' && nothing.len == 0
	// Rows that only matter while another setting is on.
	assert all.any(it.key == 'glass_clear')
	assert !setting_entries(Settings{
		glass: false
	}, '').any(it.key == 'glass_clear')
	assert !all.any(it.key == 'wall_strength')
	assert setting_entries(Settings{
		wall: 'colour'
	}, '').any(it.key == 'wall_strength')
	// Every section has rows, and every row a section.
	for sec in sections {
		assert all.any(it.section == sec.id), sec.id
	}
	ids := sections.map(it.id)
	assert all.all(it.section in ids)
	assert all.filter(it.section == 'about').map(it.title).contains('The idea')
	assert all.filter(it.section == 'about')[0].title.starts_with('Jñānadvāra ${mcp_server_version}')
}
