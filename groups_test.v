module main

// SPEC's "Tabs: order, groups, dragging", on a Space alone.
fn space_of_tabs(spec string) &Space {
	// One word a tab: its id, then p (pinned), x (private), or g<N> (in group N).
	mut s := &Space{}
	for word in spec.fields() {
		mut t := &Tab{
			id: word.all_before_last('/').u64()
		}
		flags := word.all_after('/')
		t.pinned = flags == 'p'
		t.private = flags == 'x'
		if flags.starts_with('g') {
			t.group = flags[1..].int()
		}
		s.tabs << t
		if t.group != 0 && group_index(s, t.group) < 0 {
			s.groups << Group{
				id:   t.group
				name: 'Group ${t.group}'
			}
		}
	}
	return s
}

// The space as the same words, for comparing.
fn spelled(s &Space) string {
	return s.tabs.map(if it.pinned {
		'${it.id}/p'
	} else if it.private {
		'${it.id}/x'
	} else if it.group != 0 {
		'${it.id}/g${it.group}'
	} else {
		'${it.id}/'
	}).join(' ')
}

fn test_groups_stay_together() {
	mut s := space_of_tabs('1/g1 2/ 3/g1 4/p 5/g2')
	normalize(mut s)
	assert spelled(s) == '1/g1 3/g1 2/ 4/p 5/g2'
	// A pinned or private tab is in no group, and a group with no tabs goes away.
	s.tabs[0].pinned = true
	s.tabs[1].private = true
	normalize(mut s)
	assert spelled(s) == '1/p 3/x 2/ 4/p 5/g2'
	assert s.groups.map(it.id) == [2]
}

fn test_drops_follow_the_rules() {
	// On a row: before it, unpinned, into its group.
	mut s := space_of_tabs('1/ 2/g1 3/g1 4/p')
	drop_on_row(mut s, 1, 3)
	assert spelled(s) == '2/g1 1/g1 3/g1 4/p'
	// A pin let go on a row is unpinned there.
	drop_on_row(mut s, 4, 2)
	assert spelled(s) == '4/g1 2/g1 1/g1 3/g1'
	// Out of a group onto a loose row; let go on itself, it stays.
	s = space_of_tabs('1/g1 2/g1 3/')
	drop_on_row(mut s, 1, 3)
	assert spelled(s) == '2/g1 1/ 3/'
	drop_on_row(mut s, 3, 3)
	assert spelled(s) == '2/g1 1/ 3/'
	// The last tab leaving a group takes the group away.
	drop_on_row(mut s, 2, 3)
	assert spelled(s) == '1/ 2/ 3/'
	assert s.groups.len == 0
	// On a heading: into the group, at its end.
	s = space_of_tabs('1/ 2/g1 3/g1 4/')
	drop_on_heading(mut s, 4, 1)
	assert spelled(s) == '1/ 2/g1 3/g1 4/g1'
	drop_on_heading(mut s, 1, 1)
	assert spelled(s) == '2/g1 3/g1 4/g1 1/g1'
	// On a pin: pinned before it; on the pins' area: pinned at the end.
	s = space_of_tabs('1/p 2/p 3/g1 4/')
	drop_on_pin(mut s, 3, 2)
	assert spelled(s) == '1/p 3/p 2/p 4/'
	drop_on_pin(mut s, 4, 0)
	assert spelled(s) == '1/p 3/p 2/p 4/p'
	// On + New tab: at the end, unpinned, in no group.
	drop_at_end(mut s, 1)
	assert spelled(s) == '3/p 2/p 4/p 1/'
}

fn test_a_private_tab_only_moves() {
	mut s := space_of_tabs('1/p 2/g1 3/g1 4/x')
	drop_on_pin(mut s, 4, 1)
	assert spelled(s) == '4/x 1/p 2/g1 3/g1'
	// Let go among a group's rows it stays out, after the group.
	drop_on_row(mut s, 4, 3)
	assert spelled(s) == '1/p 2/g1 3/g1 4/x'
	drop_on_heading(mut s, 4, 1)
	assert spelled(s) == '1/p 2/g1 3/g1 4/x'
}

fn test_group_menu_steps() {
	mut s := space_of_tabs('1/ 2/ 3/p 4/x')
	assert new_group(mut s, 2, 7)
	assert spelled(s) == '1/ 2/g7 3/p 4/x'
	assert s.groups[0].name == 'Group 1'
	assert !new_group(mut s, 3, 8) // pinned
	assert !new_group(mut s, 4, 8) // private
	// Pinning a grouped tab takes it out, and its group with it when it was the last.
	s.tabs[1].pinned = true
	normalize(mut s)
	assert s.groups.len == 0
	// Remove from Group: out, just after the rest of it.
	s = space_of_tabs('1/g1 2/g1 3/g1 4/')
	leave_group(mut s, 1)
	assert spelled(s) == '2/g1 3/g1 1/ 4/'
	leave_group(mut s, 3)
	assert spelled(s) == '2/g1 3/ 1/ 4/'
	ungroup(mut s, 1)
	assert spelled(s) == '2/ 3/ 1/ 4/'
	assert s.groups.len == 0
	// Folded, a group shows only its live tab.
	s = space_of_tabs('1/g1 2/g1')
	s.groups[0].collapsed = true
	assert shown_in_group(s, 1, true)
	assert !shown_in_group(s, 1, false)
	assert shown_in_group(s, 0, false)
}

fn test_up_to_four_tabs_share_a_split() {
	mut s := space_of_tabs('1 2 3 4 5 6/p')
	s.active = 1
	assert join_split(mut s, 3, 1) && s.splits == [[u64(1), 3]]
	assert s.tabs.filter(!it.pinned).map(it.id) == [u64(1), 3, 2, 4, 5] // beside the tab it joined
	assert join_split(mut s, 4, 3) && join_split(mut s, 2, 1)
	assert s.shown() == [u64(1), 3, 4, 2]
	assert !join_split(mut s, 5, 1) // four at most
	assert join_split(mut s, 5, 6) && s.splits.len == 2 // a pin comes down to join
	assert join_split(mut s, 2, 5) // out of one split, into another
	assert s.splits == [[u64(1), 3, 4], [u64(6), 5, 2]]
	s.tabs = s.tabs.filter(it.id !in [u64(3), 4])
	normalize(mut s)
	assert s.splits == [[u64(6), 5, 2]] // one page alone is no split
	assert s.shown() == [u64(1)]
}
