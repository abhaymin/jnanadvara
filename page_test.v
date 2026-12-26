module main

// The per-site lists behind the switches under the field, and the panels' search.
fn test_site_lists_and_panel_search() {
	assert paused(['example.com'], 'example.com')
	assert paused(['example.com'], 'www.example.com')
	assert !paused(['example.com'], 'badexample.com')
	assert !paused(['localhost'], 'a.localhost') // only dotted names take subdomains
	assert listed(['a.org', 'b.org'], 'a.org', false) == ['b.org']
	assert listed(['b.org'], 'a.org', true) == ['b.org', 'a.org']
	assert listed(['a.org'], 'a.org', true) == ['a.org']
	assert matches('rust docs', 'The Rust docs https://doc.rust-lang.org/')
	assert !matches('rust go', 'The Rust docs')
	assert matches('', 'anything')
}

fn test_memory_is_low_under_an_eighth() {
	m := 'MemTotal:        4000000 kB\nMemFree: 1 kB\nMemAvailable:     400000 kB\n'
	assert field_of(m, 'MemTotal:') == 4000000 && field_of(m, 'MemAvailable:') == 400000
	assert field_of(m, 'Gone:') == 0 && field_of('inactive_file 7\nactive_file 5\n', 'active_file') == 5
	gb := u64(1) << 30
	assert too_little(4 * gb, gb / 2 - 1) && !too_little(4 * gb, gb / 2)
	assert too_little(2 * gb, gb / 4 - 1) && !too_little(2 * gb, gb / 4)
	assert !too_little(64 * gb, gb) && !too_little(0, 0)
}
