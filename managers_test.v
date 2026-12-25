module main

import time

// An edit in the keyring: never over another login, and the old one goes only when it isn't the new one.
fn test_a_keyring_login_moves_without_loss() {
	ann, bob := Account{'a.org', 'ann'}, Account{'a.org', 'bob'}
	free, goes := pw_move([ann, bob], ann, ann) // a new password alone
	assert free && !goes
	free2, goes2 := pw_move([ann, bob], ann, Account{'b.org', 'ann'})
	assert free2 && goes2
	free3, _ := pw_move([ann, bob], ann, bob)
	assert !free3
	free4, goes4 := pw_move([ann], Account{}, bob) // a new login
	assert free4 && !goes4
	free5, _ := pw_move([ann], Account{}, ann)
	assert !free5
}

fn test_filters_addresses_and_codes() {
	it := PwItem{
		id:       'x'
		favorite: true
		totp:     true
		weak:     true
	}
	mut shown := []string{}
	for f in pw_filters {
		if pw_passes(it, f[0], {'x': 3}) {
			shown << f[0]
		}
	}
	assert shown == ['all', 'favorites', 'totp', 'weak', 'breached']
	assert pw_address('a.org', '') == 'https://a.org'
	assert pw_address('http://a.org', '') == 'http://a.org'
	assert pw_address('a.org', 'a.org') == 'a.org'
	assert pw_address('', '') == ''
	assert code_halves('123456') == '123 456'
	assert code_halves('1234567') == '1234 567'
}

// By the calendar, not by hours: late yesterday is yesterday in the morning too.
fn test_days_are_the_calendars() {
	at := fn (d int, h int) u64 {
		return u64(time.new(year: 2026, month: 3, day: d, hour: h).unix() - time.offset())
	}
	assert day_name(at(10, 9), at(10, 10)) == 'Today'
	assert day_name(at(9, 23), at(10, 1)) == 'Yesterday'
	assert day_name(at(5, 12), at(10, 1)) == '5 days ago'
	assert day_name(at(11, 1), at(10, 23)) == 'Today' // a clock put back
	assert day_name(0, at(10, 1)) == 'Completed'
}
