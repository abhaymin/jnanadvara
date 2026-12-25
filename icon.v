// The drawn icons (SPEC › Look): a 16 px grid, 1.5 px strokes, round caps and joins, in
// the colour of the text beside them. The paths are icon()'s in ../search-rs/src/view.rs;
// its two circles and its rounded rectangle are written here as the arcs they are.
module main

import math

const icon_paths = {
	'back':      'M10.04 12.08L5.96 8L10.04 3.92'
	'forward':   'M5.96 12.08L10.04 8L5.96 3.92'
	'reload':    'M13.4 8A5.4 5.4 0 1 1 8 2.6C9.512 2.6 10.958 3.2 12.044 4.244L13.4 5.6M13.4 2.6L13.4 5.6L10.4 5.6'
	'plus':      'M3.24 8L12.76 8M8 3.24L8 12.76'
	'close':     'M11.96 4.04L4.04 11.96M4.04 4.04L11.96 11.96'
	'home':      'M9.8 13.4L9.8 8.6A0.6 0.6 0 0 0 9.2 8L6.8 8A0.6 0.6 0 0 0 6.2 8.6L6.2 13.4M2.6 6.8A1.2 1.2 0 0 1 3.025 5.883L7.225 2.283A1.2 1.2 0 0 1 8.775 2.283L12.975 5.883A1.2 1.2 0 0 1 13.4 6.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2Z'
	'bookmark':  'M11 2.6A1.2 1.2 0 0 1 12.2 3.8L12.2 12.8A0.6 0.6 0 0 1 11.302 13.321L8.595 11.774A1.2 1.2 0 0 0 7.405 11.774L4.698 13.321A0.6 0.6 0 0 1 3.8 12.8L3.8 3.8A1.2 1.2 0 0 1 5 2.6Z'
	'download':  'M8 9.8L8 2.6M13.4 9.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 9.8M5 6.8L8 9.8L11 6.8'
	'puzzle':    'M10 3.51A0.59 0.59 0 0 0 10.991 3.23A1.475 1.475 0 1 1 12.77 5.009A0.59 0.59 0 0 0 12.49 6L13.483 6.993A1.424 1.424 0 0 1 13.483 9.007L12.49 10A0.59 0.59 0 0 1 11.499 9.72A1.475 1.475 0 1 0 9.72 11.499A0.59 0.59 0 0 1 10 12.49L9.007 13.483A1.424 1.424 0 0 1 6.993 13.483L6 12.49A0.59 0.59 0 0 0 5.009 12.77A1.475 1.475 0 1 1 3.23 10.991A0.59 0.59 0 0 0 3.51 10L2.517 9.007A1.424 1.424 0 0 1 2.517 6.993L3.51 6A0.59 0.59 0 0 1 4.501 6.28A1.475 1.475 0 1 0 6.28 4.501A0.59 0.59 0 0 1 6 3.51L6.993 2.517A1.424 1.424 0 0 1 9.007 2.517Z'
	'settings':  'M6.579 3.203A1.427 1.427 0 0 1 9.421 3.203A1.427 1.427 0 0 0 11.446 4.371A1.427 1.427 0 0 1 12.867 6.831A1.427 1.427 0 0 0 12.867 9.168A1.427 1.427 0 0 1 11.446 11.628A1.427 1.427 0 0 0 9.421 12.796A1.427 1.427 0 0 1 6.579 12.796A1.427 1.427 0 0 0 4.554 11.628A1.427 1.427 0 0 1 3.133 9.168A1.427 1.427 0 0 0 3.133 6.831A1.427 1.427 0 0 1 4.553 4.371A1.427 1.427 0 0 0 6.578 3.203ZM9.83 8A1.83 1.83 0 1 1 6.17 8A1.83 1.83 0 1 1 9.83 8Z'
	'search':    'M13.4 13.4L10.796 10.796M12.2 7.4A4.8 4.8 0 1 1 2.6 7.4A4.8 4.8 0 1 1 12.2 7.4Z'
	'lock-open': 'M3.8 7.4L12.2 7.4A1.2 1.2 0 0 1 13.4 8.6L13.4 12.8A1.2 1.2 0 0 1 12.2 14L3.8 14A1.2 1.2 0 0 1 2.6 12.8L2.6 8.6A1.2 1.2 0 0 1 3.8 7.4ZM5 7.4L5 5A3 3 0 0 1 10.94 4.4'
	'down':      'M3.92 5.96L8 10.04L12.08 5.96'
	'up':        'M12.08 10.04L8 5.96L3.92 10.04'
	'right':     'M5.96 12.08L10.04 8L5.96 3.92'
	'pen':       'M13.413 4.939A0.59 0.59 0 0 0 11.061 2.587L3.187 10.463A1.18 1.18 0 0 0 2.892 10.952L2.112 13.52A0.295 0.295 0 0 0 2.48 13.887L5.048 13.108A1.18 1.18 0 0 0 5.538 12.815ZM9.77 3.87L12.13 6.23'
	'split':     'M3.8 2.6L12.2 2.6A1.2 1.2 0 0 1 13.4 3.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 3.8A1.2 1.2 0 0 1 3.8 2.6ZM8 2.6L8 13.4'
	'sidebar':       'M3.8 2.6L12.2 2.6A1.2 1.2 0 0 1 13.4 3.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 3.8A1.2 1.2 0 0 1 3.8 2.6ZM6.2 2.6L6.2 13.4'
	'sidebar-right': 'M3.8 2.6L12.2 2.6A1.2 1.2 0 0 1 13.4 3.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 3.8A1.2 1.2 0 0 1 3.8 2.6ZM9.8 2.6L9.8 13.4'
	'panel-right-close': 'M3.8 2.6L12.2 2.6A1.2 1.2 0 0 1 13.4 3.8L13.4 12.2A1.2 1.2 0 0 1 12.2 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 3.8A1.2 1.2 0 0 1 3.8 2.6ZM9.8 2.6L9.8 13.4M5.6 6.2L7.4 8L5.6 9.8'
	'shield-alert':  'M12.8 8.6C12.8 11.6 10.7 13.1 8.204 13.97A0.6 0.6 0 0 1 7.802 13.964C5.3 13.1 3.2 11.6 3.2 8.6L3.2 4.4A0.6 0.6 0 0 1 3.8 3.8C5 3.8 6.5 3.08 7.544 2.168A0.702 0.702 0 0 1 8.456 2.168C9.506 3.086 11 3.8 12.2 3.8A0.6 0.6 0 0 1 12.8 4.4ZM8 5.6L8 8M8 10.4L8.006 10.4'
	'shield-check':  'M12.8 8.6C12.8 11.6 10.7 13.1 8.204 13.97A0.6 0.6 0 0 1 7.802 13.964C5.3 13.1 3.2 11.6 3.2 8.6L3.2 4.4A0.6 0.6 0 0 1 3.8 3.8C5 3.8 6.5 3.08 7.544 2.168A0.702 0.702 0 0 1 8.456 2.168C9.506 3.086 11 3.8 12.2 3.8A0.6 0.6 0 0 1 12.8 4.4ZM6.2 8L7.4 9.2L9.8 6.8'
	'external-link': 'M9.8 2.6L13.4 2.6L13.4 6.2M6.8 9.2L13.4 2.6M11.6 8.6L11.6 12.2A1.2 1.2 0 0 1 10.4 13.4L3.8 13.4A1.2 1.2 0 0 1 2.6 12.2L2.6 5.6A1.2 1.2 0 0 1 3.8 4.4L7.4 4.4'
	'sparkles':      'M7.41 2.488A0.6 0.6 0 0 1 8.59 2.488L9.22 5.823A1.2 1.2 0 0 0 10.177 6.78L13.512 7.41A0.6 0.6 0 0 1 13.512 8.59L10.177 9.22A1.2 1.2 0 0 0 9.22 10.177L8.59 13.512A0.6 0.6 0 0 1 7.41 13.512L6.78 10.177A1.2 1.2 0 0 0 5.823 9.22L2.488 8.59A0.6 0.6 0 0 1 2.488 7.41L5.823 6.78A1.2 1.2 0 0 0 6.78 5.823ZM12.8 2L12.8 4.4M14 3.2L11.6 3.2M4.4 12.8A1.2 1.2 0 1 1 2 12.8A1.2 1.2 0 1 1 4.4 12.8Z'
	'bot':           'M8 5.6L8 3.2L5.6 3.2M4.4 5.6L11.6 5.6A1.2 1.2 0 0 1 12.8 6.8L12.8 11.6A1.2 1.2 0 0 1 11.6 12.8L4.4 12.8A1.2 1.2 0 0 1 3.2 11.6L3.2 6.8A1.2 1.2 0 0 1 4.4 5.6ZM2 9.2L3.2 9.2M12.8 9.2L14 9.2M9.8 8.6L9.8 9.8M6.2 8.6L6.2 9.8'
	'cloud':         'M11.3 12.2L6.2 12.2A4.2 4.2 0 1 1 10.226 6.8L11.3 6.8A2.7 2.7 0 1 1 11.3 12.2Z'
	'compare':       'M5.6 4.4A1.8 1.8 0 1 1 2 4.4A1.8 1.8 0 1 1 5.6 4.4ZM8 4.4L11 4.4A1.2 1.2 0 0 1 12.2 5.6L12.2 9.8M9.8 6.2L8 4.4L9.8 2.6M14 11.6A1.8 1.8 0 1 1 10.4 11.6A1.8 1.8 0 1 1 14 11.6ZM8 11.6L5 11.6A1.2 1.2 0 0 1 3.8 10.4L3.8 6.2M6.2 9.8L8 11.6L6.2 13.4'
	'tidy':          'M3.2 2.6L6.2 2.6A0.6 0.6 0 0 1 6.8 3.2L6.8 6.2A0.6 0.6 0 0 1 6.2 6.8L3.2 6.8A0.6 0.6 0 0 1 2.6 6.2L2.6 3.2A0.6 0.6 0 0 1 3.2 2.6ZM9.8 2.6L12.8 2.6A0.6 0.6 0 0 1 13.4 3.2L13.4 6.2A0.6 0.6 0 0 1 12.8 6.8L9.8 6.8A0.6 0.6 0 0 1 9.2 6.2L9.2 3.2A0.6 0.6 0 0 1 9.8 2.6ZM9.8 9.2L12.8 9.2A0.6 0.6 0 0 1 13.4 9.8L13.4 12.8A0.6 0.6 0 0 1 12.8 13.4L9.8 13.4A0.6 0.6 0 0 1 9.2 12.8L9.2 9.8A0.6 0.6 0 0 1 9.8 9.2ZM3.2 9.2L6.2 9.2A0.6 0.6 0 0 1 6.8 9.8L6.8 12.8A0.6 0.6 0 0 1 6.2 13.4L3.2 13.4A0.6 0.6 0 0 1 2.6 12.8L2.6 9.8A0.6 0.6 0 0 1 3.2 9.2Z'
	'tabs':      'M6.82 5.64L12.72 5.64A1.18 1.18 0 0 1 13.9 6.82L13.9 12.72A1.18 1.18 0 0 1 12.72 13.9L6.82 13.9A1.18 1.18 0 0 1 5.64 12.72L5.64 6.82A1.18 1.18 0 0 1 6.82 5.64ZM3.28 10.36C2.631 10.36 2.1 9.829 2.1 9.18L2.1 3.28C2.1 2.631 2.631 2.1 3.28 2.1L9.18 2.1C9.829 2.1 10.36 2.631 10.36 3.28'
	'globe':     'M13.8 8A5.8 5.8 0 1 1 2.2 8A5.8 5.8 0 1 1 13.8 8ZM8 2.2A8.41 8.41 0 0 0 8 13.8A8.41 8.41 0 0 0 8 2.2M2.2 8L13.8 8'
	'key':       'M2.446 11.194A1.18 1.18 0 0 0 2.1 12.029L2.1 13.31A0.59 0.59 0 0 0 2.69 13.9L4.46 13.9A0.59 0.59 0 0 0 5.05 13.31L5.05 12.72A0.59 0.59 0 0 1 5.64 12.13L6.23 12.13A0.59 0.59 0 0 0 6.82 11.54L6.82 10.95A0.59 0.59 0 0 1 7.41 10.36L7.511 10.36A1.18 1.18 0 0 0 8.346 10.014L8.826 9.534A3.835 3.835 0 1 0 6.466 7.174ZM10.655 5.345L10.667 5.345'
	'shield':    'M12.8 8.6C12.8 11.6 10.7 13.1 8.204 13.97A0.6 0.6 0 0 1 7.802 13.964C5.3 13.1 3.2 11.6 3.2 8.6L3.2 4.4A0.6 0.6 0 0 1 3.8 3.8C5 3.8 6.5 3.08 7.544 2.168A0.702 0.702 0 0 1 8.456 2.168C9.506 3.086 11 3.8 12.2 3.8A0.6 0.6 0 0 1 12.8 4.4Z'
	'info':      'M13.8 8A5.8 5.8 0 1 1 2.2 8A5.8 5.8 0 1 1 13.8 8ZM8 10.32L8 8M8 5.68L8.006 5.68'
	'pause':     'M9.86 2.42L11.72 2.42A0.62 0.62 0 0 1 12.34 3.04L12.34 12.96A0.62 0.62 0 0 1 11.72 13.58L9.86 13.58A0.62 0.62 0 0 1 9.24 12.96L9.24 3.04A0.62 0.62 0 0 1 9.86 2.42ZM4.28 2.42L6.14 2.42A0.62 0.62 0 0 1 6.76 3.04L6.76 12.96A0.62 0.62 0 0 1 6.14 13.58L4.28 13.58A0.62 0.62 0 0 1 3.66 12.96L3.66 3.04A0.62 0.62 0 0 1 4.28 2.42Z'
	'play':      'M3.66 3.66A1.24 1.24 0 0 1 5.525 2.589L12.963 6.927A1.24 1.24 0 0 1 12.965 9.071L5.525 13.411A1.24 1.24 0 0 1 3.66 12.34Z'
	'folder':    'M4.52 9.16L5.39 7.478A1.16 1.16 0 0 1 6.399 6.84L12.64 6.84A1.16 1.16 0 0 1 13.765 8.29L12.872 11.77A1.16 1.16 0 0 1 11.741 12.64L3.36 12.64A1.16 1.16 0 0 1 2.2 11.48L2.2 3.94A1.16 1.16 0 0 1 3.36 2.78L5.622 2.78A1.16 1.16 0 0 1 6.602 3.302L7.072 3.998A1.16 1.16 0 0 0 8.041 4.52L11.48 4.52A1.16 1.16 0 0 1 12.64 5.68L12.64 6.84'
	'trash':     'M6.82 7.41L6.82 10.95M9.18 7.41L9.18 10.95M12.13 4.46L12.13 12.72A1.18 1.18 0 0 1 10.95 13.9L5.05 13.9A1.18 1.18 0 0 1 3.87 12.72L3.87 4.46M2.69 4.46L13.31 4.46M5.64 4.46L5.64 3.28A1.18 1.18 0 0 1 6.82 2.1L9.18 2.1A1.18 1.18 0 0 1 10.36 3.28L10.36 4.46'
	'copy':      'M6.82 5.64L12.72 5.64A1.18 1.18 0 0 1 13.9 6.82L13.9 12.72A1.18 1.18 0 0 1 12.72 13.9L6.82 13.9A1.18 1.18 0 0 1 5.64 12.72L5.64 6.82A1.18 1.18 0 0 1 6.82 5.64ZM3.28 10.36C2.631 10.36 2.1 9.829 2.1 9.18L2.1 3.28C2.1 2.631 2.631 2.1 3.28 2.1L9.18 2.1C9.829 2.1 10.36 2.631 10.36 3.28'
	'lock':      'M3.8 7.4L12.2 7.4A1.2 1.2 0 0 1 13.4 8.6L13.4 12.8A1.2 1.2 0 0 1 12.2 14L3.8 14A1.2 1.2 0 0 1 2.6 12.8L2.6 8.6A1.2 1.2 0 0 1 3.8 7.4ZM5 7.4L5 5A3 3 0 0 1 11 5L11 7.4'
	'eye':       'M2.236 8.202A0.58 0.58 0 0 1 2.236 7.798A6.235 6.235 0 0 1 13.764 7.798A0.58 0.58 0 0 1 13.764 8.202A6.235 6.235 0 0 1 2.236 8.202ZM9.74 8A1.74 1.74 0 1 1 6.26 8A1.74 1.74 0 1 1 9.74 8Z'
	'passkey':   'M8.4 5A2.4 2.4 0 1 1 3.6 5A2.4 2.4 0 1 1 8.4 5ZM2 13.4A4.1 4.1 0 0 1 8.2 10M13.6 8.6A1.8 1.8 0 1 1 10 8.6A1.8 1.8 0 1 1 13.6 8.6ZM11.8 10.4L11.8 13.8M11.8 12.4L13.2 12.4'
	'eye-off':   'M7.265 3.984A6.232 6.232 0 0 1 13.764 7.798A0.58 0.58 0 0 1 13.764 8.201A6.264 6.264 0 0 1 12.927 9.645M9.209 9.252A1.74 1.74 0 0 1 6.748 6.791M11.178 11.189A6.235 6.235 0 0 1 2.236 8.202A0.58 0.58 0 0 1 2.236 7.798A6.235 6.235 0 0 1 4.815 4.815M2.2 2.2L13.8 13.8'
	'check':     'M13.12 4.16L6.08 11.2L2.88 8'
	'alert':     'M13.643 11.48L9.003 3.36A1.16 1.16 0 0 0 6.985 3.36L2.345 11.48A1.16 1.16 0 0 0 3.36 13.22L12.64 13.22A1.16 1.16 0 0 0 13.643 11.48ZM8 6.26L8 8.58M8 10.9L8.006 10.9'
	'send':      'M2.6 2.6L13.4 8L2.6 13.4L4.4 8ZM4.4 8L13.4 8'
	'stop':      'M4.4 3.2L11.6 3.2A1.2 1.2 0 0 1 12.8 4.4L12.8 11.6A1.2 1.2 0 0 1 11.6 12.8L4.4 12.8A1.2 1.2 0 0 1 3.2 11.6L3.2 4.4A1.2 1.2 0 0 1 4.4 3.2Z'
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
