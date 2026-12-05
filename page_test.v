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
