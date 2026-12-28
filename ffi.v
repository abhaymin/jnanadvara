// GTK3, WebKitGTK 4.1 and libsecret, called straight through C, and the
// few helpers every file uses to build widgets.
module main

#pkgconfig gtk+-3.0 webkit2gtk-4.1 libsecret-1
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <libsecret/secret.h>
#include "@DIR/search.h"

@[typedef]
struct C.GdkEventKey {
	state  u32
	keyval u32
}

@[typedef]
struct C.GList {
	data voidptr
	next &C.GList
}

@[typedef]
struct C.GtkAllocation {
	x      int
	y      int
	width  int
	height int
}

@[typedef]
struct C.GError {
	message &char
}

@[typedef]
struct C.GdkEventCrossing {
	mode   int
	detail int
}

@[typedef]
struct C.GdkEventWindowState {
	new_window_state int
}

@[typedef]
struct C.GdkRGBA {
	red   f64
	green f64
	blue  f64
	alpha f64
}

@[typedef]
struct C.GtkTargetEntry {
	target &char
	flags  u32
	info   u32
}

// GLib
fn C.g_signal_connect_data(obj voidptr, signal &char, handler voidptr, data voidptr, destroy voidptr, flags int) u64
fn C.g_object_set_data(obj voidptr, key &char, data voidptr)
fn C.g_object_set_data_full(obj voidptr, key &char, data voidptr, destroy voidptr)
fn C.g_object_get_data(obj voidptr, key &char) voidptr
fn C.g_object_ref_sink(obj voidptr) voidptr
fn C.g_object_ref(obj voidptr) voidptr
fn C.g_object_unref(obj voidptr)
fn C.g_strdup(s &char) &char
fn C.g_free(p voidptr)
fn C.gtk_file_chooser_native_new(title &char, parent voidptr, action int, accept &char, cancel &char) voidptr
fn C.gtk_native_dialog_run(d voidptr) int
fn C.gtk_file_chooser_set_current_name(d voidptr, name &char)
fn C.gtk_file_chooser_set_current_folder(d voidptr, path &char) int
fn C.gtk_file_chooser_set_do_overwrite_confirmation(d voidptr, on int)
fn C.gtk_file_chooser_get_filename(d voidptr) voidptr
fn C.g_strdup(s &char) &char
fn C.g_list_free(l &C.GList)
fn C.g_timeout_add(ms u32, f voidptr, data voidptr) u32
fn C.g_timeout_add_seconds(s u32, f voidptr, data voidptr) u32
fn C.g_idle_add(f voidptr, data voidptr) u32
fn C.read(fd int, buf voidptr, n u64) i64
fn C.close(fd int) int
fn C.gtk_label_get_text(l voidptr) &char
fn C.gtk_entry_set_visibility(entry voidptr, visible int)
fn C.gtk_entry_get_visibility(entry voidptr) int
fn C.g_bytes_new(data voidptr, len uint) voidptr
fn C.g_bytes_unref(b voidptr)
fn C.g_error_free(e voidptr)
fn C.g_get_user_special_dir(dir int) &char
fn C.g_memory_input_stream_new_from_bytes(b voidptr) voidptr
fn C.g_app_info_launch_default_for_uri(uri &char, ctx voidptr, err voidptr) int

// GDK, cairo
fn C.gdk_screen_get_default() voidptr
fn C.gdk_screen_get_rgba_visual(s voidptr) voidptr
fn C.gtk_style_context_reset_widgets(screen voidptr)
fn C.dlopen(filename &char, flags int) voidptr
fn C.dlsym(handle voidptr, symbol &char) voidptr
fn C.gdk_set_allowed_backends(backends &char)
fn C.gdk_atom_intern(name &char, only_if_exists int) voidptr
fn C.gdk_property_change(w voidptr, property voidptr, kind voidptr, format int, mode int, data voidptr, n int)
fn C.gdk_property_delete(w voidptr, property voidptr)
fn C.gdk_window_get_state(w voidptr) u32
fn C.gdk_keyval_to_lower(k u32) u32
fn C.gdk_keyval_to_unicode(k u32) u32
fn C.gdk_event_get_button(ev voidptr, button &u32) int
fn C.gdk_event_get_coords(ev voidptr, x &f64, y &f64) int
fn C.gdk_event_get_root_coords(ev voidptr, x &f64, y &f64) int
fn C.gdk_event_get_time(ev voidptr) u32
fn C.gdk_event_get_event_type(ev voidptr) int
fn C.gdk_pixbuf_scale_simple(p voidptr, w int, h int, interp int) voidptr
fn C.gdk_pixbuf_get_from_surface(s voidptr, x int, y int, w int, h int) voidptr
fn C.gdk_pixbuf_new_from_file(path &char, err voidptr) voidptr
fn C.gdk_pixbuf_loader_new() voidptr
fn C.gdk_pixbuf_loader_write(l voidptr, buf &u8, n uint, err voidptr) int
fn C.gdk_pixbuf_loader_close(l voidptr, err voidptr) int
fn C.gdk_pixbuf_loader_get_pixbuf(l voidptr) voidptr
fn C.g_set_prgname(name &char)
fn C.gdk_set_program_class(name &char)
fn C.g_list_append(l &C.GList, data voidptr) &C.GList
fn C.g_list_free_full(l &C.GList, free voidptr)
fn C.gtk_window_set_default_icon_list(l &C.GList)
fn C.cairo_surface_get_type(s voidptr) int
fn C.cairo_image_surface_get_width(s voidptr) int
fn C.cairo_image_surface_get_height(s voidptr) int
fn C.cairo_surface_destroy(s voidptr)
fn C.gdk_cairo_set_source_rgba(cr voidptr, colour &C.GdkRGBA)
fn C.cairo_translate(cr voidptr, x f64, y f64)
fn C.cairo_scale(cr voidptr, x f64, y f64)
fn C.cairo_set_line_width(cr voidptr, w f64)
fn C.cairo_set_line_cap(cr voidptr, cap int)
fn C.cairo_set_line_join(cr voidptr, join int)
fn C.cairo_new_sub_path(cr voidptr)
fn C.cairo_move_to(cr voidptr, x f64, y f64)
fn C.cairo_line_to(cr voidptr, x f64, y f64)
fn C.cairo_arc(cr voidptr, x f64, y f64, r f64, from f64, to f64)
fn C.cairo_arc_negative(cr voidptr, x f64, y f64, r f64, from f64, to f64)
fn C.cairo_curve_to(cr voidptr, x1 f64, y1 f64, x2 f64, y2 f64, x3 f64, y3 f64)
fn C.cairo_close_path(cr voidptr)
fn C.cairo_stroke(cr voidptr)
fn C.cairo_clip(cr voidptr)

// GTK
fn C.gtk_init(argc voidptr, argv voidptr)
fn C.gtk_main()
fn C.gtk_main_quit()
fn C.gtk_window_new(kind int) voidptr
fn C.gtk_window_set_title(w voidptr, t &char)
fn C.gtk_window_set_default_size(w voidptr, x int, y int)
fn C.gtk_window_set_titlebar(w voidptr, bar voidptr)
fn C.gtk_window_close(w voidptr)
fn C.gtk_window_iconify(w voidptr)
fn C.gtk_window_maximize(w voidptr)
fn C.gtk_window_unmaximize(w voidptr)
fn C.gtk_window_is_maximized(w voidptr) int
fn C.gtk_window_fullscreen(w voidptr)
fn C.gtk_window_unfullscreen(w voidptr)
fn C.gtk_window_begin_move_drag(w voidptr, button int, x int, y int, time u32)
fn C.gtk_window_set_keep_above(w voidptr, on int)
fn C.gtk_window_get_focus(w voidptr) voidptr
fn C.gtk_window_is_active(w voidptr) int
fn C.gtk_widget_get_window(w voidptr) voidptr
fn C.gdk_window_get_display(w voidptr) voidptr
fn C.gdk_cursor_new_from_name(display voidptr, name &char) voidptr
fn C.gdk_window_set_cursor(w voidptr, cursor voidptr)
fn C.gtk_widget_show(w voidptr)
fn C.gtk_widget_set_visual(w voidptr, visual voidptr)
fn C.gtk_widget_set_app_paintable(w voidptr, on int)
fn C.gtk_widget_hide(w voidptr)
fn C.gtk_widget_show_all(w voidptr)
fn C.gtk_widget_destroy(w voidptr)
fn C.gtk_widget_get_visible(w voidptr) int
fn C.gtk_widget_get_mapped(w voidptr) int
fn C.gtk_widget_set_sensitive(w voidptr, on int)
fn C.gtk_widget_set_visible(w voidptr, on int)
fn C.gtk_widget_set_no_show_all(w voidptr, on int)
fn C.gtk_widget_grab_focus(w voidptr)
fn C.gtk_widget_set_can_focus(w voidptr, on int)
fn C.gtk_widget_set_focus_on_click(w voidptr, on int)
fn C.gtk_widget_set_tooltip_text(w voidptr, t &char)
fn C.gtk_widget_set_size_request(w voidptr, x int, y int)
fn C.gtk_widget_set_halign(w voidptr, a int)
fn C.gtk_widget_set_valign(w voidptr, a int)
fn C.gtk_widget_set_margin_top(w voidptr, m int)
fn C.gtk_widget_set_margin_start(w voidptr, m int)
fn C.gtk_widget_set_margin_end(w voidptr, m int)
fn C.gtk_widget_set_margin_bottom(w voidptr, m int)
fn C.gtk_widget_add_events(w voidptr, events int)
fn C.gtk_widget_get_parent(w voidptr) voidptr
fn C.gtk_widget_is_ancestor(w voidptr, of voidptr) int
fn C.gtk_widget_get_ancestor(w voidptr, kind uint) voidptr
fn C.gtk_widget_get_allocated_width(w voidptr) int
fn C.gtk_widget_get_allocated_height(w voidptr) int
fn C.gtk_widget_queue_resize(w voidptr)
fn C.gtk_widget_queue_draw(w voidptr)
fn C.gtk_widget_set_has_window(w voidptr, on int)
fn C.gtk_drawing_area_new() voidptr
fn C.gtk_widget_get_allocation(w voidptr, a &C.GtkAllocation)
fn C.gtk_widget_get_style_context(w voidptr) voidptr
fn C.gtk_style_context_add_class(c voidptr, name &char)
fn C.gtk_style_context_remove_class(c voidptr, name &char)
fn C.gtk_style_context_get_state(c voidptr) int
fn C.gtk_style_context_get_color(c voidptr, state int, colour &C.GdkRGBA)
fn C.gtk_style_context_add_provider(c voidptr, p voidptr, priority u32)
fn C.gtk_style_context_add_provider_for_screen(s voidptr, p voidptr, priority u32)
fn C.gtk_css_provider_new() voidptr
fn C.gtk_css_provider_load_from_data(p voidptr, data &char, len int, err voidptr) int
fn C.gtk_container_add(c voidptr, w voidptr)
fn C.gtk_container_remove(c voidptr, w voidptr)
fn C.gtk_container_get_children(c voidptr) &C.GList
fn C.gtk_box_new(orientation int, spacing int) voidptr
fn C.gtk_box_pack_start(b voidptr, w voidptr, expand int, fill int, padding u32)
fn C.gtk_box_pack_end(b voidptr, w voidptr, expand int, fill int, padding u32)
fn C.gtk_orientable_set_orientation(o voidptr, orientation int)
fn C.gtk_event_box_new() voidptr
fn C.gtk_event_box_set_visible_window(b voidptr, on int)
fn C.gtk_button_new() voidptr
fn C.gtk_button_new_with_label(t &char) voidptr
fn C.gtk_button_set_relief(b voidptr, relief int)
fn C.gtk_button_set_label(b voidptr, t &char)
fn C.gtk_label_new(t &char) voidptr
fn C.gtk_label_set_text(l voidptr, t &char)
fn C.gtk_label_set_xalign(l voidptr, x f32)
fn C.gtk_label_set_ellipsize(l voidptr, mode int)
fn C.gtk_label_set_width_chars(l voidptr, n int)
fn C.gtk_label_set_max_width_chars(l voidptr, n int)
fn C.gtk_label_set_line_wrap_mode(l voidptr, mode int)
fn C.gtk_label_set_line_wrap(l voidptr, on int)
fn C.gtk_label_set_justify(l voidptr, how int)
fn C.gtk_label_set_mnemonic_widget(l voidptr, w voidptr)
fn C.gtk_text_view_new() voidptr
fn C.gtk_progress_bar_new() voidptr
fn C.gtk_widget_set_hexpand(w voidptr, on int)
fn C.gtk_progress_bar_set_fraction(b voidptr, part f64)
fn C.gtk_list_box_set_header_func(l voidptr, func voidptr, data voidptr, gone voidptr)
fn C.gtk_list_box_row_set_header(r voidptr, w voidptr)
fn C.gtk_widget_child_focus(w voidptr, dir int) int
fn C.g_type_name_from_instance(w voidptr) &char
fn C.gtk_text_view_set_wrap_mode(t voidptr, mode int)
fn C.gtk_text_view_set_accepts_tab(t voidptr, on int)
fn C.gtk_text_view_get_buffer(t voidptr) voidptr
fn C.g_object_get(w voidptr, prop &char, v voidptr, end voidptr)
fn C.gtk_window_resize(w voidptr, width int, height int)
fn C.gtk_image_new_from_pixbuf(p voidptr) voidptr
fn C.gtk_entry_new() voidptr
fn C.gtk_entry_get_text(e voidptr) &char
fn C.gtk_entry_set_text(e voidptr, t &char)
fn C.gtk_entry_set_placeholder_text(e voidptr, t &char)
fn C.gtk_entry_set_width_chars(e voidptr, n int)
fn C.gtk_editable_set_position(e voidptr, at int)
fn C.gtk_editable_select_region(e voidptr, start int, end int)
fn C.gtk_editable_get_position(e voidptr) int
fn C.gtk_flow_box_new() voidptr
fn C.search_flow_new() voidptr
fn C.gtk_flow_box_set_selection_mode(f voidptr, mode int)
fn C.gtk_flow_box_set_max_children_per_line(f voidptr, n u32)
fn C.gtk_flow_box_set_homogeneous(f voidptr, on int)
fn C.gtk_flow_box_set_column_spacing(f voidptr, n u32)
fn C.gtk_flow_box_set_min_children_per_line(f voidptr, n u32)
fn C.gtk_flow_box_set_row_spacing(f voidptr, n u32)
fn C.gtk_list_box_new() voidptr
fn C.gtk_list_box_set_selection_mode(l voidptr, mode int)
fn C.gtk_list_box_row_new() voidptr
fn C.gtk_list_box_row_get_index(r voidptr) int
fn C.gtk_list_box_row_get_type() uint
fn C.gtk_list_box_get_row_at_y(l voidptr, y int) voidptr
fn C.gtk_list_box_get_row_at_index(l voidptr, i int) voidptr
fn C.gtk_list_box_get_selected_row(l voidptr) voidptr
fn C.gtk_list_box_select_row(l voidptr, r voidptr)
fn C.gtk_list_box_unselect_all(l voidptr)
fn C.gtk_scrolled_window_new(h voidptr, v voidptr) voidptr
fn C.gtk_scrolled_window_set_policy(s voidptr, h int, v int)
fn C.g_object_set(w voidptr, prop &char, v &char, end voidptr)
fn C.g_get_language_names() &&char
fn C.gtk_widget_set_default_direction(d int)
fn C.gtk_gesture_multi_press_new(w voidptr) voidptr
fn C.gtk_event_controller_set_propagation_phase(c voidptr, phase int)
fn C.gtk_gesture_single_set_button(g voidptr, button u32)
fn C.gtk_window_set_focus_visible(w voidptr, on int)
fn C.gtk_widget_set_direction(w voidptr, d int)
fn C.gtk_paned_new(orientation int) voidptr
fn C.gtk_paned_pack1(p voidptr, w voidptr, resize int, shrink int)
fn C.gtk_paned_pack2(p voidptr, w voidptr, resize int, shrink int)
fn C.gtk_paned_get_position(p voidptr) int
fn C.gtk_paned_set_position(p voidptr, x int)
fn C.gtk_stack_new() voidptr
fn C.gtk_stack_set_transition_type(s voidptr, kind int)
fn C.gtk_stack_add_named(s voidptr, w voidptr, name &char)
fn C.gtk_stack_add_titled(s voidptr, w voidptr, name &char, title &char)
fn C.gtk_stack_set_visible_child(s voidptr, w voidptr)
fn C.gtk_stack_set_visible_child_name(s voidptr, name &char)
fn C.gtk_stack_get_visible_child(s voidptr) voidptr
fn C.gtk_stack_switcher_new() voidptr
fn C.gtk_stack_switcher_set_stack(s voidptr, stack voidptr)
fn C.gtk_overlay_new() voidptr
fn C.gtk_overlay_add_overlay(o voidptr, w voidptr)
fn C.gtk_overlay_reorder_overlay(o voidptr, w voidptr, at int)
fn C.gtk_overlay_set_overlay_pass_through(o voidptr, w voidptr, on int)
fn C.gtk_switch_new() voidptr
fn C.gtk_switch_set_active(s voidptr, on int)
fn C.gtk_combo_box_text_new() voidptr
fn C.gtk_combo_box_text_append(c voidptr, id &char, t &char)
fn C.gtk_combo_box_set_active_id(c voidptr, id &char) int
fn C.gtk_combo_box_get_active_id(c voidptr) &char
fn C.gtk_menu_new() voidptr
fn C.gtk_menu_item_new_with_label(t &char) voidptr
fn C.gtk_menu_shell_append(m voidptr, item voidptr)
fn C.gtk_menu_popup_at_pointer(m voidptr, ev voidptr)
fn C.gtk_menu_item_set_submenu(item voidptr, menu voidptr)
fn C.gtk_separator_menu_item_new() voidptr
fn C.gtk_check_menu_item_new_with_label(t &char) voidptr
fn C.gtk_check_menu_item_set_active(item voidptr, on int)
fn C.gtk_check_menu_item_set_draw_as_radio(item voidptr, on int)
fn C.gtk_drag_source_set(w voidptr, buttons int, targets &C.GtkTargetEntry, n int, actions int)
fn C.gtk_drag_dest_set(w voidptr, flags int, targets &C.GtkTargetEntry, n int, actions int)
fn C.gtk_drag_finish(ctx voidptr, success int, del int, time u32)
fn C.gtk_clipboard_get(selection voidptr) voidptr
fn C.gtk_clipboard_set_text(c voidptr, t &char, len int)
fn C.gtk_clipboard_request_text(c voidptr, callback voidptr, data voidptr)
fn C.gtk_clipboard_wait_for_text(c voidptr) &char

// WebKit
fn C.webkit_web_context_get_default() voidptr
fn C.webkit_web_context_new_ephemeral() voidptr
fn C.webkit_web_context_new_with_website_data_manager(m voidptr) voidptr
fn C.webkit_website_data_manager_new(first_prop &char, args ...voidptr) voidptr
fn C.gtk_window_present(w voidptr)
fn C.webkit_web_context_set_favicon_database_directory(c voidptr, path &char)
fn C.webkit_web_context_get_favicon_database(c voidptr) voidptr
fn C.webkit_web_context_get_website_data_manager(c voidptr) voidptr
fn C.webkit_website_data_manager_clear(m voidptr, types int, span i64, cancel voidptr, callback voidptr, data voidptr)
fn C.webkit_favicon_database_get_favicon(db voidptr, uri &char, cancel voidptr, callback voidptr, data voidptr)
fn C.webkit_favicon_database_get_favicon_finish(db voidptr, res voidptr, err voidptr) voidptr
fn C.webkit_user_content_filter_store_new(path &char) voidptr
fn C.webkit_user_content_filter_store_save(s voidptr, id &char, source voidptr, cancel voidptr, callback voidptr, data voidptr)
fn C.webkit_user_content_filter_store_save_finish(s voidptr, res voidptr, err voidptr) voidptr
fn C.webkit_user_content_manager_new() voidptr
fn C.webkit_user_content_manager_add_filter(m voidptr, f voidptr)
fn C.webkit_user_content_manager_remove_all_filters(m voidptr)
fn C.webkit_user_content_manager_register_script_message_handler(m voidptr, name &char) int
fn C.webkit_user_content_manager_add_script(m voidptr, s voidptr)
fn C.webkit_user_content_manager_remove_all_scripts(m voidptr)
fn C.webkit_user_content_manager_add_style_sheet(m voidptr, s voidptr)
fn C.webkit_user_content_manager_remove_all_style_sheets(m voidptr)
fn C.webkit_user_script_new(source &char, frames int, time int, allow voidptr, block voidptr) voidptr
fn C.webkit_user_script_new_for_world(source &char, frames int, time int, world &char, allow voidptr, block voidptr) voidptr
fn C.webkit_user_content_manager_register_script_message_handler_in_world(m voidptr, name &char, world &char) int
fn C.webkit_web_context_register_uri_scheme(c voidptr, scheme &char, callback voidptr, data voidptr, destroy voidptr)
fn C.webkit_web_context_get_security_manager(c voidptr) voidptr
fn C.webkit_security_manager_register_uri_scheme_as_secure(m voidptr, scheme &char)
fn C.webkit_security_manager_register_uri_scheme_as_cors_enabled(m voidptr, scheme &char)
fn C.webkit_settings_set_user_agent(s voidptr, ua &char)
fn C.webkit_web_view_set_cors_allowlist(v voidptr, list &&char)
fn C.webkit_uri_scheme_request_get_uri(r voidptr) &char
fn C.webkit_uri_scheme_request_get_web_view(r voidptr) voidptr
fn C.webkit_uri_scheme_request_finish_with_response(r voidptr, response voidptr)
fn C.webkit_uri_scheme_response_new(stream voidptr, len i64) voidptr
fn C.webkit_uri_scheme_response_set_status(r voidptr, code u32, reason &char)
fn C.webkit_uri_scheme_response_set_content_type(r voidptr, kind &char)
fn C.webkit_uri_scheme_response_set_http_headers(r voidptr, headers voidptr)
fn C.soup_message_headers_new(kind int) voidptr
fn C.soup_message_headers_append(h voidptr, name &char, value &char)
fn C.webkit_user_script_unref(s voidptr)
fn C.webkit_user_style_sheet_new(source &char, frames int, level int, allow voidptr, block voidptr) voidptr
fn C.webkit_user_style_sheet_unref(s voidptr)
fn C.webkit_javascript_result_get_js_value(r voidptr) voidptr
fn C.jsc_value_to_string(v voidptr) &char
fn C.webkit_web_view_get_settings(v voidptr) voidptr
fn C.webkit_settings_set_enable_developer_extras(s voidptr, on int)
fn C.webkit_settings_set_enable_smooth_scrolling(s voidptr, on int)
fn C.webkit_settings_set_enable_back_forward_navigation_gestures(s voidptr, on int)
fn C.webkit_settings_set_javascript_can_open_windows_automatically(s voidptr, on int)
fn C.webkit_settings_set_enable_write_console_messages_to_stdout(s voidptr, on int)
fn C.webkit_web_view_get_user_content_manager(v voidptr) voidptr
fn C.webkit_web_view_load_uri(v voidptr, uri &char)
fn C.webkit_web_view_get_uri(v voidptr) &char
fn C.webkit_web_view_get_title(v voidptr) &char
fn C.webkit_web_view_get_favicon(v voidptr) voidptr
fn C.webkit_web_view_reload(v voidptr)
fn C.webkit_web_view_reload_bypass_cache(v voidptr)
fn C.webkit_web_view_go_back(v voidptr)
fn C.webkit_web_view_go_forward(v voidptr)
fn C.webkit_web_view_get_zoom_level(v voidptr) f64
fn C.webkit_web_view_set_zoom_level(v voidptr, z f64)
fn C.webkit_web_view_is_playing_audio(v voidptr) int
fn C.webkit_web_view_terminate_web_process(v voidptr)
fn C.webkit_web_view_get_find_controller(v voidptr) voidptr
fn C.webkit_web_view_get_inspector(v voidptr) voidptr
fn C.webkit_web_inspector_show(i voidptr)
fn C.webkit_web_inspector_close(i voidptr)
fn C.webkit_web_inspector_get_web_view(i voidptr) voidptr
fn C.gtk_widget_translate_coordinates(a voidptr, b voidptr, x int, y int, to_x &int, to_y &int) int
fn C.g_object_bind_property(a voidptr, p &char, b voidptr, q &char, flags int) voidptr
fn C.gtk_widget_set_sensitive(w voidptr, s int)
fn C.gtk_label_set_selectable(l voidptr, s int)
fn C.gtk_scrolled_window_get_vadjustment(sw voidptr) voidptr
fn C.gtk_adjustment_get_upper(adj voidptr) f64
fn C.gtk_adjustment_set_value(adj voidptr, val f64)
fn C.webkit_web_view_evaluate_javascript(v voidptr, script &char, len int, world voidptr, source voidptr, cancel voidptr, callback voidptr, data voidptr)
fn C.webkit_web_view_evaluate_javascript_finish(v voidptr, res voidptr, err voidptr) voidptr
fn C.webkit_web_view_get_snapshot(v voidptr, region int, options int, cancel voidptr, callback voidptr, data voidptr)
fn C.webkit_web_view_get_snapshot_finish(v voidptr, res voidptr, err voidptr) voidptr
fn C.cairo_surface_write_to_png(s voidptr, filename &char) int
fn C.webkit_response_policy_decision_is_mime_type_supported(d voidptr) int
fn C.webkit_policy_decision_download(d voidptr)
fn C.webkit_policy_decision_ignore(d voidptr)
fn C.webkit_navigation_policy_decision_get_navigation_action(d voidptr) voidptr
fn C.webkit_navigation_action_get_modifiers(a voidptr) u32
fn C.webkit_navigation_action_get_mouse_button(a voidptr) u32
fn C.webkit_navigation_action_get_request(a voidptr) voidptr
fn C.webkit_uri_request_get_uri(r voidptr) &char
fn C.webkit_find_controller_search(f voidptr, text &char, options u32, max u32)
fn C.webkit_find_controller_count_matches(f voidptr, text &char, options u32, max u32)
fn C.webkit_find_controller_search_next(f voidptr)
fn C.webkit_find_controller_search_previous(f voidptr)
fn C.webkit_find_controller_search_finish(f voidptr)
fn C.webkit_download_set_destination(d voidptr, uri &char)
fn C.webkit_download_get_destination(d voidptr) &char
fn C.webkit_download_cancel(d voidptr)
fn C.webkit_download_set_allow_overwrite(d voidptr, on int)
fn C.webkit_download_get_estimated_progress(d voidptr) f64
fn C.webkit_download_get_request(d voidptr) voidptr
fn C.webkit_download_get_response(d voidptr) voidptr
fn C.webkit_uri_response_get_status_code(r voidptr) u32
fn C.webkit_hit_test_result_context_is_editable(hit voidptr) int
fn C.search_press_page(webview voidptr, x f64, y f64) int
fn C.search_vtype_char(webview voidptr, ch u32) int
fn C.search_press_key(webview voidptr, name &char) int
fn C.search_context_add_vtype(menu voidptr, label &char, cb voidptr, data voidptr)
fn C.gtk_clipboard_wait_for_text(c voidptr) &char

// libsecret and search.h
fn C.secret_password_free(p &char)
fn C.search_keep(host &char, user &char, label &char, pass &char) int
fn C.search_lookup(host &char, user &char) &char
fn C.search_forget(host &char, user &char)
fn C.search_web_view(ucm voidptr, context voidptr, related voidptr) voidptr
fn C.search_ext_context(data &char, cache &char) voidptr
fn C.search_draw(w voidptr, cr voidptr)
fn C.search_hints()
fn C.gtk_widget_set_child_visible(w voidptr, on int)
fn C.search_doorway(w voidptr, cr voidptr, wide f64, dark int)
fn C.gtk_style_context_lookup_color(c voidptr, name &char, colour &C.GdkRGBA) int
fn C.gtk_settings_get_default() voidptr
fn C.search_prefers_dark() int
fn C.search_set_prefers_dark(dark int)
fn C.search_named(top voidptr, name &char) voidptr
fn C.gtk_widget_get_name(w voidptr) &char
fn C.search_part(top voidptr, name &char, x &int, y &int) int
fn C.search_pointer(window voidptr, kind int, button int, x int, y int, state u32)
fn C.search_let_go(w voidptr)
fn C.search_key(window voidptr, keyval u32, state u32)
fn C.gtk_widget_set_name(w voidptr, name &char)
fn C.gdk_keyval_from_name(name &char) u32
fn C.gdk_unicode_to_keyval(c u32) u32
fn C.gdk_events_pending() int

// ---- helpers ----

fn connect(obj voidptr, signal string, handler voidptr, data voidptr) {
	C.g_signal_connect_data(obj, &char(signal.str), handler, data, unsafe { nil }, 0)
}

// A tab id as a callback's user data, and back.
fn ptr(id u64) voidptr {
	return voidptr(uint(id))
}

fn num(p voidptr) u64 {
	return u64(uint(p))
}

fn cs(s string) &char {
	return &char(s.str)
}

fn vstr(p &char) string {
	return if p == unsafe { nil } { '' } else { unsafe { cstring_to_vstring(p) } }
}

// A string GLib allocated for us: copied into V, then given back.
fn take(p &char) string {
	s := vstr(p)
	if p != unsafe { nil } {
		C.g_free(p)
	}
	return s
}

fn gb(b bool) int {
	return if b { 1 } else { 0 }
}

// What the self-test calls a part (../antarjala/src/view.rs `probe`): `click <name>` finds it.
fn part_name(w voidptr, n string) {
	C.gtk_widget_set_name(w, cs(n))
}

fn add_class(w voidptr, names ...string) {
	ctx := C.gtk_widget_get_style_context(w)
	for n in names {
		C.gtk_style_context_add_class(ctx, cs(n))
	}
}

fn set_class(w voidptr, name string, on bool) {
	ctx := C.gtk_widget_get_style_context(w)
	if on {
		C.gtk_style_context_add_class(ctx, cs(name))
	} else {
		C.gtk_style_context_remove_class(ctx, cs(name))
	}
}

fn children_of(w voidptr) []voidptr {
	mut list := C.gtk_container_get_children(w)
	mut out := []voidptr{}
	mut l := list
	for l != unsafe { nil } {
		out << l.data
		l = l.next
	}
	C.g_list_free(list)
	return out
}

fn clear(w voidptr) {
	for c in children_of(w) {
		C.gtk_widget_destroy(c)
	}
}

// Which tab a widget stands for: GTK is told numbers, never V pointers.
fn set_id(w voidptr, id u64) {
	C.g_object_set_data(w, c'tab', ptr(id))
}

fn get_id(w voidptr) u64 {
	return num(C.g_object_get_data(w, c'tab'))
}

fn set_str(w voidptr, key &char, s string) {
	C.g_object_set_data_full(w, key, C.g_strdup(cs(s)), voidptr(C.g_free))
}

fn get_str(w voidptr, key &char) string {
	return vstr(&char(C.g_object_get_data(w, key)))
}

// show_all stops at a widget marked no_show_all, so the mark is lifted while it shows.
fn reveal(w voidptr) {
	C.gtk_widget_set_no_show_all(w, 0)
	C.gtk_widget_show_all(w)
	C.gtk_widget_set_no_show_all(w, 1)
}

fn visible(w voidptr) bool {
	return C.gtk_widget_get_visible(w) != 0
}

fn hbox(spacing int) voidptr {
	return C.gtk_box_new(C.GTK_ORIENTATION_HORIZONTAL, spacing)
}

fn vbox(spacing int) voidptr {
	return C.gtk_box_new(C.GTK_ORIENTATION_VERTICAL, spacing)
}

fn pack(b voidptr, w voidptr, expand bool, padding u32) {
	C.gtk_box_pack_start(b, w, gb(expand), gb(expand), padding)
}

// A label read from its left edge.
fn label(text string) voidptr {
	l := C.gtk_label_new(cs(text))
	C.gtk_label_set_xalign(l, 0)
	return l
}

// A button that is one drawn icon, `size` px; its class's rules give it its whole look.
fn icon_button(name string, size int, css string) voidptr {
	b := C.gtk_button_new()
	C.gtk_container_add(b, drawn(name, size))
	add_class(b, css)
	C.gtk_widget_set_can_focus(b, 0)
	return b
}

fn flat_button(text string) voidptr {
	b := C.gtk_button_new_with_label(cs(tr(text)))
	add_class(b, 'flat')
	return b
}

fn scrolled(child voidptr) voidptr {
	s := C.gtk_scrolled_window_new(unsafe { nil }, unsafe { nil })
	C.gtk_scrolled_window_set_policy(s, C.GTK_POLICY_NEVER, C.GTK_POLICY_AUTOMATIC)
	C.gtk_container_add(s, child)
	return s
}

fn clipboard() voidptr {
	return C.gtk_clipboard_get(voidptr(C.GDK_SELECTION_CLIPBOARD))
}

fn entry_text(e voidptr) string {
	return vstr(C.gtk_entry_get_text(e))
}

fn C.g_filename_to_uri(path &char, hostname &char, err voidptr) &char
fn C.g_filename_from_uri(uri &char, hostname voidptr, err voidptr) &char
