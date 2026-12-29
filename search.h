/* What V can't say to C directly: varargs calls and a static libsecret schema. */
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <libsecret/secret.h>

/* gdk-pixbuf's image loader (glycin) forks from threads the V collector doesn't
   know, and the collector's fork handler then crashes the child before its exec.
   Nothing here forks to go on using the collector, so it needn't hear of forks. */
void GC_set_handle_fork(int);
__attribute__((constructor)) static void search_quiet_forks(void) {
	GC_set_handle_fork(0);
}

static const SecretSchema search_schema = {
	"app.search.port.Password", SECRET_SCHEMA_NONE,
	{ { "host", SECRET_SCHEMA_ATTRIBUTE_STRING }, { "user", SECRET_SCHEMA_ATTRIBUTE_STRING }, { NULL, 0 } }
};

static inline int search_keep(const char *host, const char *user, const char *label, const char *pass) {
	return secret_password_store_sync(&search_schema, NULL, label, pass, NULL, NULL, "host", host, "user", user, NULL);
}

static inline char *search_lookup(const char *host, const char *user) {
	return secret_password_lookup_sync(&search_schema, NULL, NULL, "host", host, "user", user, NULL);
}

static inline void search_forget(const char *host, const char *user) {
	secret_password_clear_sync(&search_schema, NULL, NULL, "host", host, "user", user, NULL);
}

/* A page with its own content manager; `related` (or NULL) is the page that opened it. */
static inline GtkWidget *search_web_view(void *ucm, void *context, void *related) {
	return g_object_new(WEBKIT_TYPE_WEB_VIEW, "user-content-manager", ucm, "web-context", context,
		"related-view", related, NULL);
}

/* Extensions' own pages: a context of their own, keeping their storage under `data`. */
static inline void *search_ext_context(const char *data, const char *cache) {
	WebKitWebsiteDataManager *m = webkit_website_data_manager_new("base-data-directory", data,
		"base-cache-directory", cache, NULL);
	WebKitWebContext *c = webkit_web_context_new_with_website_data_manager(m);
	g_object_unref(m);
	return c;
}

/* A widget's own drawing, as its class does it: for a draw handler that has set a clip first. */
static inline void search_draw(GtkWidget *w, cairo_t *cr) {
	GTK_WIDGET_GET_CLASS(w)->draw(w, cr);
}

/* GTK takes a box's hint away once it has the focus, and the address field always has it: the hint
   is drawn here while the box is empty. Set on the class before the first box is made. */
static gboolean (*search_entry_draw)(GtkWidget *, cairo_t *);

static void search_composing(GtkEntry *e, const char *preedit, gpointer data) {
	g_object_set_data(G_OBJECT(e), "composing", GINT_TO_POINTER(preedit && *preedit));
	gtk_widget_queue_draw(GTK_WIDGET(e));
}

static gboolean search_hint_draw(GtkWidget *w, cairo_t *cr) {
	GtkEntry *e = GTK_ENTRY(w);
	gboolean done = search_entry_draw(w, cr);
	const char *hint = gtk_entry_get_placeholder_text(e);
	if (!hint || !*hint)
		return done;
	if (!g_object_get_data(G_OBJECT(w), "hinted")) {
		g_object_set_data(G_OBJECT(w), "hinted", w);
		g_signal_connect(w, "preedit-changed", G_CALLBACK(search_composing), NULL);
	}
	if (!gtk_widget_has_focus(w) || gtk_entry_get_text_length(e) || g_object_get_data(G_OBJECT(w), "composing"))
		return done;
	PangoLayout *l = gtk_widget_create_pango_layout(w, hint);
	int x = 0, y = 0, wide = 0;
	gtk_entry_get_layout_offsets(e, &x, &y);
	pango_layout_get_pixel_size(l, &wide, NULL);
	if (gtk_widget_get_direction(w) == GTK_TEXT_DIR_RTL) {
		x -= wide;
	} else {
		pango_layout_set_width(l, MAX(0, gtk_widget_get_allocated_width(w) - x) * PANGO_SCALE);
		pango_layout_set_ellipsize(l, PANGO_ELLIPSIZE_END);
	}
	GdkRGBA ink;
	GtkStyleContext *c = gtk_widget_get_style_context(w);
	gtk_style_context_get_color(c, gtk_style_context_get_state(c), &ink);
	ink.alpha *= 0.72;
	gdk_cairo_set_source_rgba(cr, &ink);
	cairo_move_to(cr, x, y);
	pango_cairo_show_layout(cr, l);
	g_object_unref(l);
	return done;
}

static inline void search_hints(void) {
	GtkWidgetClass *k = g_type_class_ref(GTK_TYPE_ENTRY);
	search_entry_draw = k->draw;
	k->draw = search_hint_draw;
}

/* The doorway of the icon (icons/jnanadvara-full.svg) with its lamp lit, `wide` across and as high as the widget. */
static inline void search_doorway(GtkWidget *w, cairo_t *cr, double wide, int dark) {
	cairo_translate(cr, floor((gtk_widget_get_allocated_width(w) - wide) / 2), 0);
	double high = gtk_widget_get_allocated_height(w);
	double b = 3, r = wide / 2 - b, cx = wide / 2, foot = 14;
	cairo_new_path(cr);
	cairo_arc(cr, cx, b + r, r, G_PI, 0);
	cairo_arc(cr, wide - b - foot, high - b - foot, foot, 0, G_PI / 2);
	cairo_arc(cr, b + foot, high - b - foot, foot, G_PI / 2, G_PI);
	cairo_close_path(cr);
	cairo_pattern_t *p = cairo_pattern_create_linear(0, 0, 0, high);
	cairo_pattern_add_color_stop_rgb(p, 0, 0x0b / 255., 0x2f / 255., 0x28 / 255.);
	cairo_pattern_add_color_stop_rgb(p, 1, 0x1c / 255., 0x5a / 255., 0x48 / 255.);
	cairo_set_source(cr, p);
	cairo_fill_preserve(cr);
	cairo_pattern_destroy(p);
	double y = b + r * 0.52;
	p = cairo_pattern_create_radial(cx, y, 0, cx, y, r * 0.8);
	cairo_pattern_add_color_stop_rgba(p, 0, 1, 0xa6 / 255., 0x2b / 255., 0.42);
	cairo_pattern_add_color_stop_rgba(p, 1, 1, 0xa6 / 255., 0x2b / 255., 0);
	cairo_set_source(cr, p);
	cairo_fill_preserve(cr);
	cairo_pattern_destroy(p);
	if (dark)
		cairo_set_source_rgb(cr, 0xf3 / 255., 0xe5 / 255., 0xc8 / 255.);
	else
		cairo_set_source_rgb(cr, 0xde / 255., 0xd2 / 255., 0xb8 / 255.);
	cairo_set_line_width(cr, 3);
	cairo_stroke(cr);
	/* The flame, 44 by 64, and the bright one in it. */
	cairo_save(cr);
	cairo_translate(cr, cx - 22, y - 36);
	cairo_move_to(cr, 22, 0);
	cairo_curve_to(cr, 36, 18, 44, 30, 44, 42);
	cairo_arc(cr, 22, 42, 22, 0, G_PI);
	cairo_curve_to(cr, 0, 30, 8, 18, 22, 0);
	cairo_set_source_rgb(cr, 1, 0xa6 / 255., 0x2b / 255.);
	cairo_fill(cr);
	cairo_move_to(cr, 22, 20);
	cairo_curve_to(cr, 29.5, 30, 33.5, 36.5, 33.5, 43.5);
	cairo_arc(cr, 22, 43.5, 11.5, 0, G_PI);
	cairo_curve_to(cr, 10.5, 36.5, 14.5, 30, 22, 20);
	cairo_set_source_rgb(cr, 1, 0xf3 / 255., 0xc6 / 255.);
	cairo_fill(cr);
	cairo_restore(cr);
}

static inline int search_prefers_dark(void) {
	gboolean dark = FALSE;
	GtkSettings *s = gtk_settings_get_default();
	if (s)
		g_object_get(s, "gtk-application-prefer-dark-theme", &dark, NULL);
	return dark;
}

static inline void search_set_prefers_dark(int dark) {
	GtkSettings *s = gtk_settings_get_default();
	if (s)
		g_object_set(s, "gtk-application-prefer-dark-theme", dark, NULL);
}

/* ---- the self-test's real input (selftest.v) ----
   Events made as the X server and GDK would make them and put on the display's queue, so GTK's
   own handling runs: the window under the point (GDK's client-side windows, input-only ones
   included), the implicit grab of a held button, an active grab (a drag, a menu), crossing for
   hover, and the keymap. Nothing is moved on the screen: the real pointer stays where it is. */
#include <gdk/gdkx.h>

static GdkWindow *search_held;  /* the window a held button went to: its implicit grab */
static GdkWindow *search_over;  /* the window the pointer is over, for enter and leave */

/* The last mapped widget at or under `w` whose name (gtk_widget_set_name) holds `name`, case
   ignored: the one drawn last, over the others. */
static void search_find(GtkWidget *w, gpointer data) {
	void **d = data;
	if (!gtk_widget_get_mapped(w))
		return;
	const char *n = gtk_widget_get_name(w);
	if (strcmp(n, G_OBJECT_TYPE_NAME(w)) != 0) {
		char *have = g_utf8_casefold(n, -1);
		if (strstr(have, d[0]))
			d[1] = w;
		g_free(have);
	}
	if (GTK_IS_CONTAINER(w))
		gtk_container_forall(GTK_CONTAINER(w), search_find, data);
}

static inline GtkWidget *search_named(GtkWidget *top, const char *name) {
	char *want = g_utf8_casefold(name, -1);
	void *d[2] = { want, NULL };
	search_find(top, d);
	g_free(want);
	return d[1];
}

/* Where the middle of the part named `name` is on the screen; 0 when none is shown. */
static inline int search_part(GtkWidget *top, const char *name, int *x, int *y) {
	GtkWidget *w = search_named(top, name);
	if (!w)
		return 0;
	GtkAllocation a;
	gtk_widget_get_allocation(w, &a);
	/* A widget's allocation is in the window it draws on; a windowed one's, in its parent's. */
	GdkWindow *in = gtk_widget_get_has_window(w) ? gtk_widget_get_parent_window(w) : gtk_widget_get_window(w);
	int ox = 0, oy = 0;
	gdk_window_get_origin(in, &ox, &oy);
	*x = ox + a.x + a.width / 2;
	*y = oy + a.y + a.height / 2;
	return 1;
}

/* The deepest shown window at x, y (relative to `w`, made relative to the one found). */
static GdkWindow *search_deepest(GdkWindow *w, int *x, int *y) {
	for (GList *l = gdk_window_peek_children(w); l; l = l->next) {
		GdkWindow *c = l->data;
		int cx, cy, cw, ch;
		if (!gdk_window_is_visible(c))
			continue;
		gdk_window_get_geometry(c, &cx, &cy, &cw, &ch);
		if (*x >= cx && *y >= cy && *x < cx + cw && *y < cy + ch) {
			*x -= cx;
			*y -= cy;
			return search_deepest(c, x, y); /* the first child listed is the topmost */
		}
	}
	return w;
}

/* The window an event at root x, y goes to, as GDK chooses it: an active grab's, else the held
   button's, else the deepest under the point that asked for `mask` (walking out to its parents). */
static GdkWindow *search_target(GdkWindow *top, GdkDevice *dev, int xr, int yr, GdkEventMask mask) {
	GdkWindow *g = NULL;
	gboolean owner = FALSE;
	if (gdk_device_grab_info_libgtk_only(gdk_window_get_display(top), dev, &g, &owner) && !owner)
		return g;
	if (search_held)
		return search_held;
	int ox, oy, x, y;
	gdk_window_get_origin(top, &ox, &oy);
	x = xr - ox;
	y = yr - oy;
	GdkWindow *w = search_deepest(top, &x, &y);
	while (w != top && !(gdk_window_get_events(w) & mask))
		w = gdk_window_get_parent(w);
	return w;
}

static GdkEvent *search_event(GdkEventType type, GdkWindow *w, GdkDevice *dev) {
	GdkEvent *e = gdk_event_new(type);
	e->any.window = g_object_ref(w);
	e->any.send_event = FALSE;
	gdk_event_set_device(e, dev);
	gdk_event_set_source_device(e, dev);
	return e;
}

static void search_at(GdkWindow *w, int xr, int yr, gdouble *x, gdouble *y) {
	int ox, oy;
	gdk_window_get_origin(w, &ox, &oy);
	*x = xr - ox;
	*y = yr - oy;
}

static void search_put(GdkEvent *e) {
	gdk_display_put_event(gdk_window_get_display(e->any.window), e);
	gdk_event_free(e);
}

/* Leaving `from` for `to`, as GDK tells it: a leave to each window `from` is in that `to` isn't,
   innermost first, then an enter to each `to` is in, outermost first; virtual for the ones
   the pointer passes through on its way to the innermost. */
static void search_cross(GdkWindow *from, GdkWindow *to, GdkDevice *dev, guint32 time, int xr, int yr, guint state) {
	for (int enter = 0; enter < 2; enter++) {
		GdkWindow *w = enter ? to : from, *other = enter ? from : to;
		GList *chain = NULL;
		for (; w && gdk_window_get_window_type(w) != GDK_WINDOW_ROOT; w = gdk_window_get_parent(w)) {
			GdkWindow *o = other;
			while (o && o != w)
				o = gdk_window_get_parent(o);
			if (o == w) /* a window both are in: nothing crossed from here out */
				break;
			chain = enter ? g_list_prepend(chain, w) : g_list_append(chain, w);
		}
		for (GList *l = chain; l; l = l->next) {
			GdkWindow *c = l->data;
			if (gdk_window_is_destroyed(c) || !(gdk_window_get_events(c) & (enter ? GDK_ENTER_NOTIFY_MASK : GDK_LEAVE_NOTIFY_MASK)))
				continue;
			GdkEvent *e = search_event(enter ? GDK_ENTER_NOTIFY : GDK_LEAVE_NOTIFY, c, dev);
			e->crossing.time = time;
			search_at(c, xr, yr, &e->crossing.x, &e->crossing.y);
			e->crossing.x_root = xr;
			e->crossing.y_root = yr;
			e->crossing.mode = GDK_CROSSING_NORMAL;
			e->crossing.detail = c == (enter ? to : from) ? GDK_NOTIFY_NONLINEAR : GDK_NOTIFY_NONLINEAR_VIRTUAL;
			e->crossing.state = state;
			search_put(e);
		}
		g_list_free(chain);
	}
}

/* One pointer event at root x, y: kind 0 moves, 1 presses `button`, 2 releases it, 3 is the
   second press of a double click (a GDK_2BUTTON_PRESS after it, as GDK adds). `state` holds the
   buttons already down. Entering and leaving are sent as the window under the pointer changes. */
static inline void search_pointer(GtkWidget *window, int kind, int button, int xr, int yr, guint state) {
	GdkWindow *top = gtk_widget_get_window(window);
	GdkDevice *dev = gdk_seat_get_pointer(gdk_display_get_default_seat(gdk_window_get_display(top)));
	guint32 time = gdk_x11_get_server_time(top);
	int ox, oy, x = 0, y = 0;
	gdk_window_get_origin(top, &ox, &oy);
	x = xr - ox;
	y = yr - oy;
	GdkWindow *over = search_deepest(top, &x, &y);
	if (over != search_over && !search_held) {
		search_cross(search_over, over, dev, time, xr, yr, state);
		if (search_over)
			g_object_unref(search_over);
		search_over = g_object_ref(over);
	}
	GdkEventMask mask = kind == 0 ? (state ? GDK_BUTTON_MOTION_MASK | GDK_BUTTON1_MOTION_MASK | GDK_POINTER_MOTION_MASK : GDK_POINTER_MOTION_MASK)
		: kind == 2 ? GDK_BUTTON_RELEASE_MASK : GDK_BUTTON_PRESS_MASK;
	GdkWindow *w = search_target(top, dev, xr, yr, mask);
	GdkEvent *e;
	if (kind == 0) {
		e = search_event(GDK_MOTION_NOTIFY, w, dev);
		e->motion.time = time;
		search_at(w, xr, yr, &e->motion.x, &e->motion.y);
		e->motion.x_root = xr;
		e->motion.y_root = yr;
		e->motion.state = state;
		search_put(e);
		return;
	}
	for (int twice = 0; twice < (kind == 3 ? 2 : 1); twice++) {
		e = search_event(kind == 2 ? GDK_BUTTON_RELEASE : twice ? GDK_2BUTTON_PRESS : GDK_BUTTON_PRESS, w, dev);
		e->button.time = time;
		search_at(w, xr, yr, &e->button.x, &e->button.y);
		e->button.x_root = xr;
		e->button.y_root = yr;
		e->button.button = button;
		e->button.state = state;
		search_put(e);
	}
	if (kind == 2) {
		if (search_held)
			g_object_unref(search_held);
		search_held = NULL;
	} else if (!search_held) {
		search_held = g_object_ref(w);
	}
}

/* A drag takes the button's release for itself, so what was under the press (a list and its rows)
   still thinks the button is down and swallows the next click. Tells each, from `w` out, it isn't. */
static inline void search_let_go(GtkWidget *w) {
	for (; w; w = gtk_widget_get_parent(w)) {
		if (!gtk_widget_get_realized(w))
			continue;
		GdkEvent *e = gdk_event_new(GDK_GRAB_BROKEN);
		e->grab_broken.window = g_object_ref(gtk_widget_get_window(w));
		e->grab_broken.send_event = TRUE;
		e->grab_broken.implicit = TRUE;
		gdk_event_set_device(e, gdk_seat_get_pointer(gdk_display_get_default_seat(gtk_widget_get_display(w))));
		gtk_widget_event(w, e);
		gdk_event_free(e);
	}
}

/* One key, pressed and let go, as the keymap gives it: to the keyboard's grab (a menu), else the
   window, which hands it to its focus as it does every key. */
static inline void search_key(GtkWidget *window, guint keyval, guint state) {
	GdkWindow *top = gtk_widget_get_window(window);
	GdkDisplay *d = gdk_window_get_display(top);
	GdkDevice *dev = gdk_seat_get_keyboard(gdk_display_get_default_seat(d));
	GdkWindow *g = NULL;
	gboolean owner = FALSE;
	GdkWindow *w = gdk_device_grab_info_libgtk_only(d, dev, &g, &owner) ? g : top;
	GdkKeymapKey *keys = NULL;
	gint n = 0;
	gdk_keymap_get_entries_for_keyval(gdk_keymap_get_for_display(d), keyval, &keys, &n);
	guint32 time = gdk_x11_get_server_time(top);
	for (int up = 0; up < 2; up++) {
		GdkEvent *e = search_event(up ? GDK_KEY_RELEASE : GDK_KEY_PRESS, w, dev);
		e->key.time = time;
		e->key.state = state;
		e->key.keyval = keyval;
		e->key.hardware_keycode = n ? keys[0].keycode : 0;
		e->key.group = n ? keys[0].group : 0;
		search_put(e);
	}
	g_free(keys);
}

/* Chips one after another, on to the next line where they no longer fit. GtkFlowBox sets them in
   columns, each as wide as its widest, which leaves holes between short ones. */
typedef struct { GtkBox box; } SearchFlow;
typedef struct { GtkBoxClass parent; } SearchFlowClass;
G_DEFINE_TYPE(SearchFlow, search_flow, GTK_TYPE_BOX)
#define SEARCH_FLOW_GAP 4

static int search_flow_lay(GtkWidget *w, int width, GtkAllocation *at) {
	gboolean rtl = gtk_widget_get_direction(w) == GTK_TEXT_DIR_RTL;
	int x = 0, y = 0, line = 0;
	GList *all = gtk_container_get_children(GTK_CONTAINER(w)), *from = all;
	/* Every chip as tall as the tallest: scripts differ in height, and the lines keep one step. */
	for (GList *l = all; l; l = l->next) {
		GtkRequisition n;
		gtk_widget_get_preferred_size(l->data, NULL, &n);
		line = MAX(line, n.height);
	}
	for (GList *l = all;; l = l->next) {
		GtkRequisition n = { 0, 0 };
		if (l) gtk_widget_get_preferred_size(l->data, NULL, &n);
		if (!l || (x > 0 && x + n.width > width)) {
			for (int cx = 0; at && from != l; from = from->next) {
				GtkRequisition c;
				gtk_widget_get_preferred_size(from->data, NULL, &c);
				int cw = MIN(c.width, width);
				GtkAllocation a = { at->x + (rtl ? width - cx - cw : cx), at->y + y, cw, line };
				gtk_widget_size_allocate(from->data, &a);
				cx += cw + SEARCH_FLOW_GAP;
			}
			from = l;
			y += line + (l ? SEARCH_FLOW_GAP : 0);
			x = 0;
		}
		if (!l) break;
		x += n.width + SEARCH_FLOW_GAP;
	}
	g_list_free(all);
	return y;
}
static GtkSizeRequestMode search_flow_mode(GtkWidget *w) { return GTK_SIZE_REQUEST_HEIGHT_FOR_WIDTH; }
static void search_flow_width(GtkWidget *w, int *min, int *nat) {
	*min = *nat = 0;
	GList *all = gtk_container_get_children(GTK_CONTAINER(w));
	for (GList *l = all; l; l = l->next) {
		int n;
		gtk_widget_get_preferred_width(l->data, NULL, &n);
		*min = MAX(*min, n);
	}
	*nat = *min;
	g_list_free(all);
}
static void search_flow_width_for(GtkWidget *w, int height, int *min, int *nat) { search_flow_width(w, min, nat); }
static void search_flow_height_for(GtkWidget *w, int width, int *min, int *nat) { *min = *nat = search_flow_lay(w, width, NULL); }
static void search_flow_height(GtkWidget *w, int *min, int *nat) {
	int m, n;
	search_flow_width(w, &m, &n);
	search_flow_height_for(w, m, min, nat);
}
static void search_flow_allocate(GtkWidget *w, GtkAllocation *a) {
	gtk_widget_set_allocation(w, a);
	search_flow_lay(w, a->width, a);
}
static void search_flow_class_init(SearchFlowClass *k) {
	GtkWidgetClass *w = GTK_WIDGET_CLASS(k);
	w->get_request_mode = search_flow_mode;
	w->get_preferred_width = search_flow_width;
	w->get_preferred_height = search_flow_height;
	w->get_preferred_height_for_width = search_flow_height_for;
	w->get_preferred_width_for_height = search_flow_width_for; /* GtkBox's would add the chips up. */
	w->size_allocate = search_flow_allocate;
	/* GtkBox would draw its own box first, which only its own allocate gives a size. */
	w->draw = GTK_WIDGET_CLASS(g_type_class_peek(GTK_TYPE_CONTAINER))->draw;
}
static void search_flow_init(SearchFlow *f) {}
static GtkWidget *search_flow_new(void) { return g_object_new(search_flow_get_type(), NULL); }

/* The self-test's click in a page: a real button press at a point of it, to this view alone. */
static int search_press_page(GtkWidget *webview, double x, double y) {
	GdkWindow *w = gtk_widget_get_window(webview);
	if (!w)
		return 0;
	GdkDevice *dev = gdk_seat_get_pointer(gdk_display_get_default_seat(gdk_window_get_display(w)));
	for (int up = 0; up < 2; up++) {
		GdkEvent *e = search_event(up ? GDK_BUTTON_RELEASE : GDK_BUTTON_PRESS, w, dev);
		e->button.x = x;
		e->button.y = y;
		e->button.button = 1;
		e->button.state = up ? GDK_BUTTON1_MASK : 0;
		gtk_widget_event(webview, e);
		gdk_event_free(e);
	}
	return 1;
}

/* Secure in-memory virtual keyboard: delivers one Unicode character straight to `webview`
   as a GDK key press/release pair (no OS-global injection, GDK_CURRENT_TIME, zeroed before free). */
static int search_page_key(GtkWidget *webview, guint keyval, guint32 unicode) {
	if (!webview)
		return 0;
	if (!gtk_widget_get_realized(webview) || !gtk_widget_get_mapped(webview))
		return 0;
	GdkWindow *w = gtk_widget_get_window(webview);
	if (!w)
		return 0;
	GdkDisplay *d = gdk_window_get_display(w);
	if (!d)
		return 0;
	GdkSeat *seat = gdk_display_get_default_seat(d);
	GdkDevice *dev = seat ? gdk_seat_get_keyboard(seat) : NULL;
	if (!dev)
		return 0;
	GdkKeymap *km = gdk_keymap_get_for_display(d);
	GdkKeymapKey *keys = NULL;
	gint n = 0;
	guint16 keycode = 0;
	guint8 group = 0;
	guint state = 0;
	if (km && gdk_keymap_get_entries_for_keyval(km, keyval, &keys, &n) && n > 0) {
		int best = 0;
		for (int i = 1; i < n; i++) {
			int bg = keys[best].group == 0 ? 0 : 1;
			int ig = keys[i].group == 0 ? 0 : 1;
			if (ig < bg || (ig == bg && keys[i].level < keys[best].level))
				best = i;
		}
		keycode = (guint16)keys[best].keycode;
		group = (guint8)keys[best].group;
		if (keys[best].level == 1)
			state = GDK_SHIFT_MASK;
	}
	if (keys)
		g_free(keys);
	char utf8[8] = { 0 };
	int len = unicode ? g_unichar_to_utf8((gunichar)unicode, utf8) : 0;
	for (int up = 0; up < 2; up++) {
		GdkEvent *e = search_event(up ? GDK_KEY_RELEASE : GDK_KEY_PRESS, w, dev);
		e->key.time = GDK_CURRENT_TIME;
		e->key.state = state;
		e->key.keyval = keyval;
		e->key.hardware_keycode = keycode;
		e->key.group = group;
		e->key.is_modifier = 0;
		e->key.length = len;
		e->key.string = g_strndup(utf8, (gsize)len);
		gtk_widget_event(webview, e);
		if (e->key.string) {
			volatile unsigned char *p = (volatile unsigned char *)e->key.string;
			for (int i = 0; i < len; i++)
				p[i] = 0;
		}
		gdk_event_free(e);
	}
	volatile unsigned char *u = (volatile unsigned char *)utf8;
	for (int i = 0; i < (int)sizeof(utf8); i++)
		u[i] = 0;
	return 1;
}

static inline int search_vtype_char(GtkWidget *webview, guint32 unicode) {
	if (unicode < 0x20 || unicode == 0x7f)
		return 0;
	return search_page_key(webview, gdk_unicode_to_keyval(unicode), unicode);
}

/* The self-test's key into the page by its name: Down, Return, a. */
static int search_press_key(GtkWidget *webview, const char *name) {
	guint key = gdk_keyval_from_name(name);
	return key == GDK_KEY_VoidSymbol ? 0 : search_page_key(webview, key, name[1] ? 0 : (guint32)name[0]);
}

/* Appends a separator + "Type from clipboard (virtual keyboard)" item to a WebKit context menu. */
static inline void search_context_add_vtype(WebKitContextMenu *menu, const char *label, GCallback cb, gpointer data) {
	if (!menu || !label)
		return;
	GSimpleAction *act = g_simple_action_new("virtual-type", NULL);
	g_signal_connect(act, "activate", cb, data);
	webkit_context_menu_append(menu, webkit_context_menu_item_new_separator());
	webkit_context_menu_append(menu, webkit_context_menu_item_new_from_gaction(G_ACTION(act), label, NULL));
	g_object_unref(act);
}
