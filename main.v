// Jñānadvāra, on Linux: a replica of driceroland/Search (Swift/AppKit/WebKit) in
// V on GTK3 + WebKitGTK, called straight through C. ../SPEC.md is what this
// and ../search-rs both build.
//
//   PATH=/usr/bin:$PATH ~/v/v -cc gcc -o jnanadvara . && ./jnanadvara example.com
//   PATH=/usr/bin:$PATH ~/v/v -cc gcc test .
// (needs libwebkit2gtk-4.1-dev and libsecret-1-dev; /usr/bin first so V finds the system pkg-config)
@[has_globals]
module main

import os

// The one App. GTK only ever holds numbers (tab ids), never pointers into it.
__global app = &App{}

fn main() {
	if '--mcp' in os.args[1..] {
		mcp_run_stdio()
		return
	}
	// Glass needs X11: KWin's blur is asked for with a window property.
	C.gdk_set_allowed_backends(c'x11')
	urls := os.args[1..].filter(!it.starts_with('-'))
	if ipc_try_handoff(urls) {
		return
	}
	// WM_CLASS jnanadvara.jnanadvara, as jnanadvara.desktop's StartupWMClass says.
	C.g_set_prgname(c'jnanadvara')
	C.gtk_init(unsafe { nil }, unsafe { nil })
	C.search_hints()
	C.gdk_set_program_class(c'jnanadvara')
	set_icons()
	build()
	started()
	ipc_start_server()
	mcp_start_server()
	selftest_start()
	// An address or words given on the command line open in a tab of their own.
	given := os.args[1..].join(' ')
	if given != '' {
		if url := place_for(given, tmpl(), app.settings.keywords) {
			field_close()
			here := active_id()
			blank := (tab(here) or { &Tab{} }).url == ''
			load_tab(if blank { here } else { new_tab('', false, 0) }, url)
		}
	}
	C.gtk_main()
}

const icon_pngs = [$embed_file('icons/jnanadvara-16.png'), $embed_file('icons/jnanadvara-32.png'),
	$embed_file('icons/jnanadvara-48.png'), $embed_file('icons/jnanadvara-64.png'),
	$embed_file('icons/jnanadvara-128.png'), $embed_file('icons/jnanadvara-256.png')]

// The window icon, every size, from the PNGs built in.
fn set_icons() {
	mut list := &C.GList(unsafe { nil })
	for f in icon_pngs {
		l := C.gdk_pixbuf_loader_new()
		C.gdk_pixbuf_loader_write(l, f.data(), uint(f.len), unsafe { nil })
		C.gdk_pixbuf_loader_close(l, unsafe { nil })
		p := C.gdk_pixbuf_loader_get_pixbuf(l)
		if p != unsafe { nil } {
			C.g_object_ref(p)
			list = C.g_list_append(list, p)
		}
		C.g_object_unref(l)
	}
	C.gtk_window_set_default_icon_list(list)
	C.g_list_free_full(list, voidptr(C.g_object_unref))
}
