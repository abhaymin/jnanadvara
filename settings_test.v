module main

// SPEC › Settings is a tab: only the app opens it.
fn test_settings_address_is_the_apps_own() {
	// Nothing loads a tab to Settings, or a Settings tab away.
	assert may_load('', 'https://example.com')
	assert may_load('https://a.org/', 'https://b.org/')
	assert !may_load('', settings_url)
	assert !may_load('https://a.org/', settings_url)
	assert !may_load(settings_url, 'https://example.com')
	// Typed, the address is searched, never gone to.
	for typed in [settings_url, 'search:settings', 'SEARCH://settings'] {
		to := destination(typed, 'https://duckduckgo.com/?q=%s') or { '' }
		assert to.starts_with('https://duckduckgo.com/?q='), typed
	}
	// A new tab is never made at it (a page's link, an extension's tabs.create).
	app.spaces = [&Space{
		name: 'Home'
	}]
	app.space = 0
	app.next = 1
	id := new_tab(settings_url, false, 0)
	t := tab(id) or { panic('no tab') }
	assert t.url == ''
	assert !is_settings(id)
	// Made Settings by the app, nothing loads it elsewhere and its tab has no page.
	mut s := tab(id) or { panic('no tab') }
	s.url = settings_url
	assert is_settings(id)
	assert ensure_view(id) == unsafe { nil }
	other := new_tab('', false, 0)
	assert !is_settings(other)
}

// Find looks through every section's titles and lines, grouped by section.
fn test_find_a_setting() {
	all := setting_entries(Settings{}, 'Home')
	title, general := settings_shown(all, 'general', '')
	assert title == 'General'
	assert general.map(it.title) == ['Search engine', 'Site keywords', 'Language', 'Translate pages to',
		'Peek at links']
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
}
