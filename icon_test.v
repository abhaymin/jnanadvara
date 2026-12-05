module main

import math

// Every icon's path is read to its end, and stays on the 16 px grid.
fn test_icon_paths_read_whole() {
	for name, d in icon_paths {
		steps := path_steps(d)
		low := d.to_lower()
		assert steps.filter(it.kind == `M`).len == low.count('m'), name
		assert steps.filter(it.kind == `A`).len == low.count('a'), name
		assert steps.filter(it.kind == `Z`).len == low.count('z'), name
		assert steps.filter(it.kind == `C`).len >= low.count('c'), name
		for s in steps.filter(it.kind in [`M`, `L`]) {
			assert s.x >= 1 && s.x <= 15 && s.y >= 1 && s.y <= 15, name
		}
	}
	plus := path_steps(icon_paths['plus'])
	assert plus.map([it.x, it.y]) == [[8.0, 3.0], [8.0, 13.0], [3.0, 8.0], [13.0, 8.0]]
	assert plus.map(it.kind) == [u8(`M`), `L`, `M`, `L`]
	assert path_tokens('a5 5 0 1 1-1.5-3.6') == ['a', '5', '5', '0', '1', '1', '-1.5', '-3.6']
	// Reload's arc is most of the circle of radius 5 about the grid's middle, clockwise.
	arc := path_steps(icon_paths['reload'])[1]
	assert arc.kind == `A` && arc.cw && arc.r == 5
	assert math.abs(arc.x - 8) < 0.05 && math.abs(arc.y - 8) < 0.05
	// A half circle, where the chord is the diameter, has its centre on the chord.
	knob := path_steps(icon_paths['puzzle'])[2]
	assert knob.kind == `A` && math.abs(knob.x - 7.1) < 1e-9 && math.abs(knob.y - 5.5) < 1e-9
	// A curve's numbers come six to a step, relative to where the pen is, and repeat.
	shield := path_steps(icon_paths['shield'])
	curves := shield.filter(it.kind == `C`)
	assert curves.len == 2
	assert curves[0].x1 == 13 && curves[0].y1 == 11 && curves[0].x == 8 && curves[0].y == 14
	assert curves[1].x2 == 3 && curves[1].y2 == 11 && curves[1].x == 3 && curves[1].y == 8
}
