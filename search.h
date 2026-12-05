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
