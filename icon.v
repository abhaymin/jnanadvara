// The drawn icons (SPEC › Look): a 16 px grid, 1.5 px strokes, round caps and joins, in
// the colour of the text beside them. The paths are icon()'s in ../search-rs/src/view.rs;
// its two circles and its rounded rectangle are written here as the arcs they are.
module main

import math

const icon_paths = {
	'back':      'M10 3.5 5.5 8l4.5 4.5'
	'forward':   'M6 3.5 10.5 8 6 12.5'
	'reload':    'M13 8a5 5 0 1 1-1.5-3.6M13 2.5V5h-2.5'
	'plus':      'M8 3v10M3 8h10'
	'close':     'M4 4l8 8M12 4l-8 8'
	'home':      'M2.5 7.5 8 3l5.5 4.5V13h-3.6V9.6H6.1V13H2.5z'
	'bookmark':  'M4.5 2.5h7v11L8 11l-3.5 2.5z'
	'download':  'M8 2.5v7.5M4.8 7.2 8 10.4l3.2-3.2M3 13.5h10'
	'puzzle':    'M3 5.5h2.4a1.7 1.7 0 1 1 3.4 0h2.7v2.6a1.7 1.7 0 1 1 0 3.4V14H3v-2.5a1.7 1.7 0 1 0 0-3.4z'
	'settings':  'M10.2 8a2.2 2.2 0 1 1-4.4 0a2.2 2.2 0 1 1 4.4 0zM8 1.8v1.6M8 12.6v1.6M1.8 8h1.6M12.6 8h1.6M3.6 3.6l1.1 1.1M11.3 11.3l1.1 1.1M3.6 12.4l1.1-1.1M11.3 4.7l1.1-1.1'
	'search':    'M11.5 7a4.5 4.5 0 1 1-9 0a4.5 4.5 0 1 1 9 0zM10.5 10.5 14 14'
	'lock-open': 'M5 7.5h6a1.5 1.5 0 0 1 1.5 1.5v3a1.5 1.5 0 0 1-1.5 1.5H5a1.5 1.5 0 0 1-1.5-1.5V9A1.5 1.5 0 0 1 5 7.5zM5.5 7.5V5.2a2.5 2.5 0 0 1 4.6-1.3'
	'down':      'M3.5 6 8 10.5 12.500 6'
	'up':        'M3.5 10 8 5.5l4.500 4.500'
	'right':     'M6 3.5 10.5 8 6 12.5'
	'pen':       'M10.5 2.5 13.5 5.5 6.5 12.5 3 13l.5-3.5z'
	'split':     'M4.5 3h7a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2h-7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM8 3v10'
	'tabs':      'M4 4.5h6a1.5 1.5 0 0 1 1.5 1.5v6a1.5 1.5 0 0 1-1.5 1.5H4a1.5 1.5 0 0 1-1.5-1.5V6A1.5 1.5 0 0 1 4 4.5zM5 2.5h7a1.5 1.5 0 0 1 1.5 1.5v7'
	'globe':     'M13.5 8a5.5 5.5 0 1 1-11 0a5.5 5.5 0 1 1 11 0zM2.5 8h11M8 2.5c2 2 2 9 0 11M8 2.5c-2 2-2 9 0 11'
	'key':       'M8 8a2.5 2.5 0 1 1-5 0a2.5 2.5 0 1 1 5 0zM8 8h5.5M11.5 8v2.2'
	'shield':    'M8 2 13 4v4c0 3-2.2 5-5 6-2.8-1-5-3-5-6V4z'
	'info':      'M13.5 8a5.5 5.5 0 1 1-11 0a5.5 5.5 0 1 1 11 0zM8 7.2v3.6M8 5.2v.2'
}

// One step of a path, absolute, in the grid's units.
struct Step {
	kind u8  // `M` move, `L` line, `A` arc of a circle, `C` curve, `Z` close
	x    f64 // where it goes; an arc's centre
	y    f64
	x1   f64 // a curve's two control points
	y1   f64
	x2   f64
	y2   f64
	r    f64
	from f64 // an arc's angles
	to   f64
	cw   bool // clockwise on the screen (SVG's sweep flag)
}

// Path data cut into its letters and numbers ("1-1.5-3.6" is three numbers).
fn path_tokens(d string) []string {
	mut out := []string{}
	mut i := 0
	for i < d.len {
		c := d[i]
		if c.is_letter() {
			out << c.ascii_str()
			i++
		} else if c == `-` || c == `.` || c.is_digit() {
			mut j := i + 1
			mut dot := c == `.`
			for j < d.len && (d[j].is_digit() || (d[j] == `.` && !dot)) {
				dot = dot || d[j] == `.`
				j++
			}
			out << d[i..j]
			i = j
		} else {
			i++
		}
	}
	return out
}

// SVG path data as steps.
// ponytail: M L H V A C Z and their relative forms, and arcs of circles (rx = ry) only: the
// set has no smooth curves or ellipses. Teach it S/Q here when an icon needs one.
fn path_steps(d string) []Step {
	t := path_tokens(d)
	mut out := []Step{}
	mut x, mut y := 0.0, 0.0 // the pen
	mut sx, mut sy := 0.0, 0.0 // where this stretch began
	mut cmd := u8(0)
	mut i := 0
	for i < t.len {
		if t[i][0].is_letter() {
			cmd = t[i][0]
			i++
			if cmd == `Z` || cmd == `z` {
				out << Step{
					kind: `Z`
				}
				x, y = sx, sy
			}
			continue
		}
		n := match cmd {
			`H`, `h`, `V`, `v` { 1 }
			`M`, `m`, `L`, `l` { 2 }
			`C`, `c` { 6 }
			`A`, `a` { 7 }
			else { 0 }
		}
		if n == 0 || i + n > t.len {
			break
		}
		a := t[i..i + n].map(it.f64())
		i += n
		rel := cmd >= `a`
		ox, oy := if rel { x, y } else { 0.0, 0.0 }
		mut nx, mut ny := ox + a[n - 1], y
		if cmd == `V` || cmd == `v` {
			nx, ny = x, oy + a[0]
		} else if n > 1 {
			nx, ny = ox + a[n - 2], oy + a[n - 1]
		}
		if cmd == `M` || cmd == `m` {
			out << Step{
				kind: `M`
				x:    nx
				y:    ny
			}
			sx, sy = nx, ny
			// Pairs after the first are lines.
			cmd = if rel { `l` } else { `L` }
		} else if n == 6 {
			out << Step{
				kind: `C`
				x:    nx
				y:    ny
				x1:   ox + a[0]
				y1:   oy + a[1]
				x2:   ox + a[2]
				y2:   oy + a[3]
			}
		} else if n == 7 {
			out << arc_step(x, y, nx, ny, a[0], a[3] != 0, a[4] != 0)
		} else {
			out << Step{
				kind: `L`
				x:    nx
				y:    ny
			}
		}
		x, y = nx, ny
	}
	return out
}

// SVG's arc from one point to another, as the circle's centre and the angles it runs between.
fn arc_step(x0 f64, y0 f64, x1 f64, y1 f64, radius f64, large bool, cw bool) Step {
	hx, hy := (x0 - x1) / 2, (y0 - y1) / 2
	half := hx * hx + hy * hy
	if half == 0 {
		return Step{
			kind: `L`
			x:    x1
			y:    y1
		}
	}
	r := math.max(radius, math.sqrt(half))
	k := math.sqrt(math.max(0.0, r * r - half) / half) * if large != cw { 1.0 } else { -1.0 }
	cx, cy := (x0 + x1) / 2 + k * hy, (y0 + y1) / 2 - k * hx
	return Step{
		kind: `A`
		x:    cx
		y:    cy
		r:    r
		from: math.atan2(y0 - cy, x0 - cx)
		to:   math.atan2(y1 - cy, x1 - cx)
		cw:   cw
	}
}

// An icon `size` px square. It has no window of its own, so the button it is in hears the clicks.
fn drawn(name string, size int) voidptr {
	a := C.gtk_drawing_area_new()
	C.gtk_widget_set_has_window(a, 0)
	C.gtk_widget_set_size_request(a, size, size)
	C.gtk_widget_set_halign(a, C.GTK_ALIGN_CENTER)
	C.gtk_widget_set_valign(a, C.GTK_ALIGN_CENTER)
	set_str(a, c'icon', name)
	connect(a, 'draw', on_icon_draw, unsafe { nil })
	return a
}

// Stroked in the widget's text colour, which is its button's or its row's: hover and theme follow.
fn on_icon_draw(w voidptr, cr voidptr, _ voidptr) int {
	wide := f64(C.gtk_widget_get_allocated_width(w))
	high := f64(C.gtk_widget_get_allocated_height(w))
	k := math.min(wide, high) / 16
	ctx := C.gtk_widget_get_style_context(w)
	colour := C.GdkRGBA{}
	C.gtk_style_context_get_color(ctx, C.gtk_style_context_get_state(ctx), &colour)
	C.gdk_cairo_set_source_rgba(cr, &colour)
	C.cairo_translate(cr, (wide - 16 * k) / 2, (high - 16 * k) / 2)
	C.cairo_scale(cr, k, k)
	C.cairo_set_line_width(cr, 1.5)
	C.cairo_set_line_cap(cr, C.CAIRO_LINE_CAP_ROUND)
	C.cairo_set_line_join(cr, C.CAIRO_LINE_JOIN_ROUND)
	for s in path_steps(icon_paths[get_str(w, c'icon')] or { '' }) {
		match s.kind {
			`M` { C.cairo_move_to(cr, s.x, s.y) }
			`L` { C.cairo_line_to(cr, s.x, s.y) }
			`Z` { C.cairo_close_path(cr) }
			`C` { C.cairo_curve_to(cr, s.x1, s.y1, s.x2, s.y2, s.x, s.y) }
			else {
				if s.cw {
					C.cairo_arc(cr, s.x, s.y, s.r, s.from, s.to)
				} else {
					C.cairo_arc_negative(cr, s.x, s.y, s.r, s.from, s.to)
				}
			}
		}
	}
	C.cairo_stroke(cr)
	return 1
}

// A rectangle with its top and its bottom corners rounded, as a path.
fn round_path(cr voidptr, w f64, h f64, top f64, bottom f64) {
	C.cairo_new_sub_path(cr)
	C.cairo_arc(cr, w - top, top, top, -math.pi / 2, 0)
	C.cairo_arc(cr, w - bottom, h - bottom, bottom, 0, math.pi / 2)
	C.cairo_arc(cr, bottom, h - bottom, bottom, math.pi / 2, math.pi)
	C.cairo_arc(cr, top, top, top, math.pi, 3 * math.pi / 2)
	C.cairo_close_path(cr)
}
