// Passwords in the desktop's keyring (libsecret), as Search keeps them in the
// macOS keychain. Only `passwords.json` (site and account name, never the
// password) is ours, so the lists can be drawn without unlocking anything.
module main

import json2
import os
import rand
import crypto.rand as crand
import encoding.base64
import time

fn keep_password(h string, user string, pass string) bool {
	ok := C.search_keep(cs(h), cs(user), cs('Jñānadvāra: ${user} on ${h}'), cs(pass)) != 0
	if ok {
		mut list := load_accounts()
		if !list.any(it.host == h && it.user == user) {
			list << Account{h, user}
			save('passwords.json', list)
		}
	}
	return ok
}

fn lookup_password(h string, user string) ?string {
	p := C.search_lookup(cs(h), cs(user))
	if p == unsafe { nil } {
		return none
	}
	pass := vstr(p)
	C.secret_password_free(p)
	return pass
}

fn forget_password(h string, user string) {
	C.search_forget(cs(h), cs(user))
	save('passwords.json', load_accounts().filter(!(it.host == h && it.user == user)))
}

struct FormSaid {
	kind  string
	by    string // whose list it was: '' the manager in use, 'second' or 'own'
	user  string
	id    string // which login, where the row says it
	pass  string
	mode  string
	auto  bool
	token string
	ok    bool
}

// ---- who keeps the passwords (SPEC.md › Password managers) ----

// 'browser' (the self-vault / keyring), 'bitwarden' (direct native Bitwarden/Vaultwarden via libantarjala_core.so),
// 'app' (a password manager's app, through its adapter) or 'extension' (a password manager's extension).
fn keeper() string {
	k := app.settings.passwords
	return if k in ['bitwarden', 'app', 'extension'] { k } else { 'browser' }
}

// ---- optional shared antarjala-core loader (dlopen, zero binary bloat) ----

type CoreCallFn = fn (req &char) &char
type CoreFreeFn = fn (ans &char)

struct CoreLib {
mut:
	tried  bool
	handle voidptr
	call   CoreCallFn = unsafe { nil }
	free   CoreFreeFn = unsafe { nil }
	opened bool
}

fn core_load() bool {
	if app.core.tried {
		return app.core.call != unsafe { nil }
	}
	app.core.tried = true
	exe_dir := os.dir(os.executable())
	candidates := [
		os.join_path(exe_dir, 'libantarjala_core.so'),
		os.join_path(os.home_dir(), '.local', 'lib', 'antarjala', 'libantarjala_core.so'),
		os.join_path(exe_dir, '..', 'antarjala', 'target', 'release', 'libantarjala_core.so'),
		'/usr/lib/antarjala/libantarjala_core.so',
	]
	for p in candidates {
		if !os.is_file(p) {
			continue
		}
		h := C.dlopen(cs(p), 2) // RTLD_NOW
		if h == unsafe { nil } {
			continue
		}
		c_fn := C.dlsym(h, c'antarjala_call')
		f_fn := C.dlsym(h, c'antarjala_free')
		if c_fn != unsafe { nil } && f_fn != unsafe { nil } {
			app.core.handle = h
			app.core.call = unsafe { CoreCallFn(c_fn) }
			app.core.free = unsafe { CoreFreeFn(f_fn) }
			break
		}
	}
	return app.core.call != unsafe { nil }
}

fn core_available() bool {
	return core_load()
}

// Opens the browser's own vault, where its passkeys are, with the key the system's keyring has for it.
// `create`: a first key is made, but never for a vault that is there already and only can't be read.
fn own_vault_open(create bool) {
	m := json2.decode[json2.Any](core_call('{"op":"vault_status","keeper":"browser"}')) or { return }
	if keeper() == 'bitwarden' || jbool(jat(m, 'has_master')) or { false } {
		return
	}
	mut key := lookup_password('vault', 'device key') or { '' }
	if key == '' {
		if !create || jbool(jat(m, 'has_file')) or { true } {
			return
		}
		key = base64.encode(crand.bytes(64) or { return })
		if C.search_keep(c'vault', c'device key', c'Jñānadvāra: the key of its own vault, for passkeys', cs(key)) == 0 {
			return
		}
	}
	core_call(json2.encode({'op': 'vault_unlock', 'keeper': 'self', 'device_key': key}))
}

fn core_call(req string) string {
	if !core_load() {
		return '{"error":"core unavailable"}'
	}
	core_open()
	ans := app.core.call(cs(req))
	if ans == unsafe { nil } {
		return '{"error":"null response"}'
	}
	out := vstr(ans).clone()
	app.core.free(ans)
	return out
}

fn core_open() {
	if app.core.opened {
		return
	}
	app.core.opened = true
	init_req := json2.encode({'op': 'open', 'dir': home(), 'lang': app.settings.language})
	ans := app.core.call(cs(init_req))
	if ans != unsafe { nil } {
		app.core.free(ans)
	}
}

// A core call that may take a while (the network, a password's key), off the window's thread.
fn core_do(req string, then fn (out string, fail string)) {
	if !core_load() {
		then('', 'missing')
		return
	}
	core_open()
	job_start('', &Job{
		by:    app.vault_by
		input: req
		then:  then
	})
}

// ---- Bitwarden and Vaultwarden, signed in to directly through the core ----

const bw_servers = [['https://vault.bitwarden.com', 'Bitwarden US'],
	['https://vault.bitwarden.eu', 'Bitwarden EU'], ['', 'Custom']]

// Which of them an address is: any but Bitwarden's own two is your own server.
fn bw_server_choice(server string) string {
	return if bw_servers.any(it[0] == server) { server } else { '' }
}

fn bw_server_ok(server string) bool {
	if server.starts_with('https://') {
		return host(server) != ''
	}
	return server.starts_with('http://') && host(server) in ['127.0.0.1', 'localhost']
}

struct BwStatus {
	bw_connected bool
	bw_unlocked  bool
	bw_email     string
	bw_count     int
}

fn bw_status() BwStatus {
	if !core_load() {
		return BwStatus{}
	}
	return json2.decode[BwStatus](core_call('{"op":"vault_status"}')) or { BwStatus{} }
}

fn bw_account_desc(bw BwStatus) string {
	if !core_load() {
		return 'Install libantarjala_core.so for direct Bitwarden / Vaultwarden sign-in'
	}
	if bw.bw_unlocked {
		return fill('Signed in as {email} ({n} logins)', {'email': bw.bw_email, 'n': bw.bw_count.str()})
	}
	return fill('Signed in as {email} (locked)', {'email': bw.bw_email})
}

struct BwLogin {
	op                  string = 'bw_login'
	server              string
	email               string
	password            string
	ca_pem              string
	two_factor_provider int
	two_factor_token    string
}

// What the box named `part` in Settings says; a secret one is emptied as it is read.
fn take_box(part string, empty bool) string {
	e := C.search_named(app.set_page, cs(part))
	if e == unsafe { nil } {
		return ''
	}
	typed := entry_text(e).clone()
	if empty {
		C.gtk_entry_set_text(e, c'')
	}
	return typed
}

fn on_bw_login(_ voidptr, _ voidptr) {
	if app.bw_busy {
		return
	}
	s := app.settings
	if !bw_server_ok(s.bitwarden_server) {
		show_note('Server URL must start with https://')
		return
	}
	code := take_box('bw-code', true).trim_space()
	if app.bw_factors.len > 0 && code == '' {
		return
	}
	if app.bw_factors.len == 0 {
		app.bw_pass = take_box('bw-password', true)
	}
	bw_begin('Signing in…')
	core_do(json2.encode(BwLogin{
		server:              s.bitwarden_server
		email:               s.bitwarden_email
		password:            app.bw_pass
		ca_pem:              s.bitwarden_ca_pem
		two_factor_provider: if app.bw_factors.len == 0 || 0 in app.bw_factors { 0 } else { app.bw_factors[0] }
		two_factor_token:    code
	}), fn (out string, fail string) {
		app.bw_busy = false
		m := jmap(json2.decode[json2.Any](out) or { json2.null })
		app.bw_factors = jarr(m['two_factor'] or { json2.null }).map(jat(it, 'id').int())
		if app.bw_factors.len > 0 {
			app.bw_say = tr('Enter your two-factor code to finish signing in')
		} else {
			app.bw_pass = ''
			app.bw_say = ''
			if jbool(m['ok'] or { json2.null }) or { false } {
				passkey_opened()
				show_note(fill('Signed in to Bitwarden ({n} logins)', {'n': (m['count'] or { json2.Any(0) }).int().str()}))
			} else {
				app.bw_say = 'Bitwarden: ${jstr(m['error'] or { json2.Any(fail) })}'
			}
		}
		// The core wrote the settings file too, with only what it knows of.
		save_soon()
		settings_soon()
	})
}

fn on_bw_unlock(_ voidptr, _ voidptr) {
	if app.bw_busy {
		return
	}
	typed := take_box('bw-password', true)
	bw_begin('Checking…')
	core_do(json2.encode({
		'op':       'vault_unlock'
		'keeper':   'bitwarden'
		'password': typed
	}), fn (out string, fail string) {
		app.bw_busy = false
		passkey_opened()
		bw_said(out, fail, 'Unlocked Bitwarden ({n} logins)')
	})
}

fn on_bw_sync(_ voidptr, _ voidptr) {
	core_do('{"op":"bw_sync"}', fn (out string, fail string) {
		bw_said(out, fail, 'Synced {n} logins from Bitwarden')
	})
}

fn bw_begin(what string) {
	app.bw_busy = true
	app.bw_say = tr(what)
	settings_soon()
}

fn bw_said(out string, fail string, done string) {
	m := jmap(json2.decode[json2.Any](out) or { json2.null })
	if jbool(m['ok'] or { json2.null }) or { false } {
		app.bw_say = ''
		show_note(fill(done, {'n': (m['count'] or { json2.Any(0) }).int().str()}))
	} else {
		app.bw_say = 'Bitwarden: ${jstr(m['error'] or { json2.Any(fail) })}'
		show_note(app.bw_say)
	}
	settings_soon()
	passwords_load()
}

// What an adapter is asked, as the core is asked it.
struct BwAsk {
	op   string
	keeper string = 'bitwarden'
	id   string
	url  string
	name string
	user string
	pass string
}

fn bw_ask(args []string, input string) string {
	at := fn [args] (i int) string {
		return if i < args.len { args[i] } else { '' }
	}
	return json2.encode(match at(0) {
		'list' { BwAsk{ op: 'vault_list', url: at(1) } }
		'get', 'totp' { BwAsk{ op: 'vault_get', id: at(1), url: at(2) } }
		else { BwAsk{ op: 'vault_save', url: at(1), name: host(at(1)), user: at(2), id: at(3), pass: input } }
	})
}

struct BwItem {
	id       string
	user     string
	uris     []string
	has_totp bool
	on       string // the address it is saved for, where that is another of the site's than the page's own
}

// The core's answer, as an adapter gives it: what it says, or why not.
fn bw_answer(args []string, out string) (string, string) {
	all := json2.decode[json2.Any](out) or { return '', "its list didn't read" }
	if jbool(jat(all, 'locked')) or { false } {
		return '', 'locked'
	}
	why := jstr(jat(all, 'error'))
	if why != '' {
		return '', if why.ends_with('locked') { 'locked' } else { why }
	}
	return match args[0] {
		// The core has matched them to this page already, by each sign-in's own rule.
		'list' {
			json2.encode(jarr(jat(all, 'items')).map(BwItem{
				id:       jstr(jat(it, 'id'))
				user:     jstr(jat(it, 'user'))
				uris:     [args[1]]
				has_totp: jbool(jat(it, 'has_totp')) or { false }
				on:       jstr(jat(it, 'on'))
			})), ''
		}
		'get' { jstr(jat(all, 'pass')), '' }
		'totp' { jstr(jat(all, 'totp')), '' }
		else { '', '' }
	}
}

fn on_bw_lock(_ voidptr, _ voidptr) {
	if core_load() {
		core_call('{"op":"vault_lock"}')
		show_note('Vault locked')
		settings_soon()
		passwords_load()
	}
}

fn on_bw_logout(_ voidptr, _ voidptr) {
	if core_load() {
		core_call('{"op":"bw_logout"}')
		passkey_keep_key()
		app.bw_factors, app.bw_pass, app.bw_say = []int{}, '', ''
		show_note('Signed out of Bitwarden')
		settings_soon()
		passwords_load()
	}
}

// The password apps the browser knows: name, what Settings calls it. KeePassXC's adapter is in the core.
// 1Password's waits in shared/keepers until it has been run against the real program.
const keeper_apps = [['keepassxc', 'KeePassXC'], ['rbw', 'Bitwarden (rbw)'], ['pass', 'pass']]
const keeper_rbw = $embed_file('shared/keepers/rbw.sh').to_string()
const keeper_pass = $embed_file('shared/keepers/pass.sh').to_string()

// One manager is in use; two more are looked in only when their row in the list is chosen: the second (setting
// `password_second`), and always the browser's own. Passwords and password_app of the one meant by '', 'second' or 'own'.
fn keeper_meant(by string) []string {
	used := if app.vault_used.len == 2 { app.vault_used } else { [app.settings.passwords, app.settings.password_app] }
	second := app.settings.password_second
	return match true {
		by == 'second' && second == 'bitwarden' { ['bitwarden', used[1]] }
		by == 'second' && keeper_apps.any(it[0] == second) { ['app', second] }
		by == 'second' { []string{} }
		by == 'own' { ['browser', used[1]] }
		else { used }
	}
}

// Does something as if that manager were the one in use.
fn keeper_as(by string, f fn ()) {
	to := keeper_meant(by)
	if to.len != 2 {
		return
	}
	was_by, was_used := app.vault_by, app.vault_used
	was, was_app := app.settings.passwords, app.settings.password_app
	if was_used.len != 2 {
		app.vault_used = [was, was_app]
	}
	app.settings.passwords, app.settings.password_app = to[0], to[1]
	app.vault_by = if by in ['second', 'own'] { by } else { '' }
	f()
	// Unless it was changed meanwhile, by the person.
	if app.settings.passwords == to[0] && app.settings.password_app == to[1] {
		app.settings.passwords, app.settings.password_app = was, was_app
	}
	app.vault_by, app.vault_used = was_by, was_used
}

// Bitwarden is the manager in use, or the second.
fn uses_bitwarden() bool {
	return keeper() == 'bitwarden' || (app.settings.password_second == 'bitwarden' && keeper() != 'extension')
}

struct OtherKeeper {
	by   string
	name string
}

// The others to look in from this list: which, and its name ('' for the browser's own).
fn other_keepers() []OtherKeeper {
	used := keeper_meant('')
	mut all := [['', used[0], used[1]]]
	for by in ['second', 'own'] {
		m := keeper_meant(by)
		if m.len == 2 && !(m[0] == used[0] && (m[0] != 'app' || m[1] == used[1])) {
			all << [by, m[0], m[1]]
		}
	}
	return all.filter(it[0] != app.vault_by).map(OtherKeeper{it[0], keeper_said(it[1], it[2])})
}

fn keeper_said(passwords string, name string) string {
	return match passwords {
		'bitwarden' { 'Bitwarden' }
		'app' { app_said(name) }
		else { '' }
	}
}

// What Settings and the offers call the chosen app.
fn app_name() string {
	if keeper() == 'bitwarden' {
		return 'Bitwarden'
	}
	return app_said(app.settings.password_app)
}

fn app_said(name string) string {
	for a in keeper_apps {
		if a[0] == name {
			return a[1]
		}
	}
	n := os.file_name(name).all_before_last('.')
	return if n == '' { 'your password manager' } else { n }
}

// The adapter to run: ours, written out where the browser keeps its files (and put back if
// anything changed it), or the full path of your own.
fn adapter() ?string {
	src := match app.settings.password_app {
		'rbw' { keeper_rbw }
		'pass' { keeper_pass }
		else { '' }
	}
	if src != '' {
		p := os.join_path(home(), 'keepers', '${app.settings.password_app}.sh')
		if (os.read_file(p) or { '' }) != src {
			os.mkdir_all(os.dir(p)) or { return none }
			os.write_file(p, src) or { return none }
		}
		os.chmod(p, 0o700) or { return none }
		return p
	}
	own := app.settings.password_app
	return if os.is_abs_path(own) { own } else { none }
}

// One sign-in as an app lists it: never its password.
struct Item {
	id       string
	user     string
	uris     []string
	has_totp bool
	on       string // the address it is saved for, where that is another of the site's than the page's own
}

// Runs an adapter: arguments as they are (never through a shell), a secret only on stdin.
// The answer, or why not: 'locked', 'missing', or the last line it said on stderr.
fn run_adapter(cmd string, args []string, input string, wait_s int) (string, string) {
	if !os.is_file(cmd) {
		return '', 'missing'
	}
	mut p := os.new_process(cmd)
	p.set_args(args)
	p.set_redirect_stdio()
	p.run()
	if input != '' {
		p.stdin_write(input + '\n')
	}
	C.close(p.stdio_fd[0])
	// The readers own stdout and stderr and close them, so a helper the adapter left running
	// with them open can't hold this up past its time.
	out := spawn read_all(p.stdio_fd[1])
	err := spawn read_all(p.stdio_fd[2])
	p.stdio_fd = [-1, -1, -1]!
	defer {
		p.close()
	}
	end := time.now().add_seconds(wait_s)
	for p.is_alive() {
		if time.now() > end {
			p.signal_kill()
			p.wait()
			return '', 'it took too long to answer'
		}
		time.sleep(15 * time.millisecond)
	}
	p.wait()
	o, e := out.wait(), err.wait()
	return match p.code {
		0 { o, '' }
		3 { '', 'locked' }
		4 { '', 'missing' }
		else { '', if e.trim_space() == '' { 'it failed' } else { e.trim_space().split_into_lines().last() } }
	}
}

fn read_all(fd int) string {
	mut all := []u8{}
	mut buf := []u8{len: 4096}
	for {
		n := C.read(fd, buf.data, u64(buf.len))
		if n <= 0 {
			break
		}
		all << buf[..n]
	}
	C.close(fd)
	return all.bytestr()
}

// A host without its leading `www.`: `www.example.com` and `example.com` are one site.
fn bare_host(h string) string {
	s := h.trim_string_right('.')
	rest := s.trim_string_left('www.')
	return if rest.contains('.') { rest } else { s }
}

// Whether a sign-in saved for `uri` belongs on a page at `h`: the same host, `www.` aside, or as the shared core
// has it (its crypto.rs) another of the same site: one saved on example.com is for login.example.com too.
fn same_site(h string, uri string) bool {
	a, b := bare_host(h), bare_host(host(uri))
	if a == '' || b == '' || a == b || !core_available() {
		return a != '' && a == b
	}
	ans := json2.decode[json2.Any](core_call(json2.encode({'op': 'same_site', 'url': 'https://${h}/', 'saved': uri}))) or { return false }
	return jbool(jat(ans, 'yes')) or { false }
}

// Where a sign-in for a page at `h` is saved, if not for that very address.
fn saved_on(h string, uris []string) string {
	hosts := uris.filter(same_site(h, it)).map(bare_host(host(it)))
	return if hosts.len == 0 || bare_host(h) in hosts { '' } else { hosts[0] }
}

// This address's own first.
fn own_first(items []Item) []Item {
	mut out := items.filter(it.on == '')
	out << items.filter(it.on != '')
	return out
}

// The keyring's accounts for a page at `h`, as items: `id` is the address each is kept under.
fn own_items(h string) []Item {
	return own_first(load_accounts().filter(same_site(h, 'https://${it.host}/')).map(Item{
		id:   it.host
		user: it.user
		uris: ['https://${it.host}/']
		on:   saved_on(h, ['https://${it.host}/'])
	}))
}

// The login a row stands for; by its name where the row said no more.
fn picked_item(items []Item, m FormSaid, totp bool) ?Item {
	for i in items {
		if (m.id != '' && i.id == m.id && i.user == m.user) || (m.id == '' && (i.user == m.user || (totp && m.user == ''))) {
			return i
		}
	}
	return none
}

// One row of the list under a sign-in field (shared/forms.js).
struct Shown {
	user string
	id   string
	host string
}

fn shown(items []Item) []Shown {
	return items.map(Shown{it.user, it.id, it.on})
}

// An adapter call off the window's thread; `then` hears the answer on it.
@[heap]
struct Job {
	args  []string
	input string
	wait  int
	then  fn (out string, fail string) = unsafe { nil }
	by    string // whose list asked (keeper_as)
mut:
	out  string
	fail string
}

fn app_do(args []string, input string, wait int, then fn (out string, fail string)) {
	if keeper() == 'bitwarden' {
		core_do(bw_ask(args, input), fn [args, then] (out string, fail string) {
			if fail != '' {
				then('', fail)
				return
			}
			said, why := bw_answer(args, out)
			then(said, why)
		})
		return
	}
	if app.settings.password_app == 'keepassxc' {
		core_do(json2.encode({
			'op':    json2.Any('keepassxc')
			'args':  json2.Any(args.map(json2.Any(it)))
			'input': input
			'kept':  lookup_password('keepassxc', 'connection') or { '' }
		}), fn [args, then] (out string, fail string) {
			m := json2.decode[json2.Any](out) or { json2.null }
			said := jstr(jat(m, 'out'))
			mut why := if fail != '' { fail } else { jstr(jat(m, 'fail')) }
			if why == '' && jstr(jat(m, 'error')) != '' {
				why = 'missing'
			}
			if why == '' && args == ['connect']
				&& C.search_keep(c'keepassxc', c'connection', c'Jñānadvāra: connection to KeePassXC', cs(said)) == 0 {
				why = tr("The keyring didn't take it")
			}
			then(if args == ['connect'] { '' } else { said }, why)
		})
		return
	}
	cmd := adapter() or {
		then('', 'missing')
		return
	}
	job_start(cmd, &Job{
		by:    app.vault_by
		args:  args
		input: input
		wait:  wait
		then:  then
	})
}

// `cmd` is the adapter to run; none asks the core, with `input`.
fn job_start(cmd string, j &Job) {
	// Kept in `app` while GLib alone holds it, out of the collector's sight.
	app.jobs << j
	spawn job_run(cmd, j)
}

fn job_run(cmd string, j &Job) {
	mut m := unsafe { j }
	if cmd == '' {
		m.out = core_call(j.input)
	} else {
		m.out, m.fail = run_adapter(cmd, j.args, j.input, j.wait)
	}
	C.g_idle_add(on_job_done, voidptr(j))
}

fn on_job_done(data voidptr) int {
	j := unsafe { &Job(data) }
	app.jobs = app.jobs.filter(voidptr(it) != data)
	keeper_as(j.by, fn [j] () {
		j.then(j.out, j.fail)
	})
	return 0
}

// An app's sign-ins for a page; only the ones whose addresses belong to its host are kept.
fn app_list(url string, then fn (items []Item, fail string)) {
	h := host(url)
	app_do(['list', url], '', 20, fn [h, then] (out string, fail string) {
		if fail != '' {
			then([]Item{}, fail)
			return
		}
		all := json2.decode[json2.Any](out) or {
			then([]Item{}, "its list didn't read")
			return
		}
		mut items := []Item{}
		for a in jarr(all) {
			uris := jstrings(jat(a, 'uris'))
			if uris.any(same_site(h, it)) {
				on := jstr(jat(a, 'on')) // the core has said
				items << Item{
					id:       jstr(jat(a, 'id'))
					user:     jstr(jat(a, 'user'))
					uris:     uris
					has_totp: jbool(jat(a, 'has_totp')) or { false }
					on:       if on != '' { on } else { saved_on(h, uris) }
				}
			}
		}
		then(own_first(items), '')
	})
}

fn say_fail(fail string) {
	name := app_name()
	show_note(match fail {
		'locked' { fill('{name} is locked', {'name': name}) }
		'missing' { fill("{name} isn't set up on this computer (Settings › Passwords)", {'name': name}) }
		else { '${name}: ${fail}' }
	})
}

// Settings › Passwords › KeePassXC, Connect: it asks there for a name for this browser, once.
fn connect_keeper() {
	show_note(fill('Waiting for {name}. Accept this browser there', {'name': app_name()}))
	app_do(['connect'], '', 300, fn (_ string, fail string) {
		if fail == '' {
			show_note(fill('{name} is connected and unlocked', {'name': app_name()}))
		} else {
			say_fail(fail)
		}
	})
}

// Filled in from another than the one in use: signing in with it is no reason to save it there too.
fn lent(id u64, pass string) {
	if app.vault_by == '' {
		app.vault_lent.delete(id.str())
	} else {
		app.vault_lent[id.str()] = pass
	}
}

// Settings › Passwords › Check: whether the app answers, and is unlocked.
fn check_keeper() {
	app_do(['list', 'https://example.com/'], '', 20, fn (_ string, fail string) {
		name := app_name()
		match fail {
			'' {
				show_note(fill('{name} is connected and unlocked', {'name': name}))
			}
			'locked' {
				by := app.vault_by
				show_offer(fill('{name} is connected but locked', {'name': name}), 'Unlock')
				app.offer_do = fn [by] () {
					keeper_as(by, fn () {
						app_do(['unlock'], '', 300, fn (_ string, fail string) {
							if fail == '' {
								check_keeper()
							} else {
								say_fail(fail)
							}
						})
					})
				}
			}
			else {
				say_fail(fail)
			}
		}
	})
}

// A script for the sign-in script's own world, for a page at `url` only.
fn forms_js(id u64, url string, js string) {
	t := tab(id) or { return }
	if t.view != unsafe { nil } {
		C.webkit_web_view_evaluate_javascript(t.view, cs(only_at(url, js)), -1, voidptr(cs(forms_world)),
			unsafe { nil }, unsafe { nil }, unsafe { nil }, unsafe { nil })
	}
}

// What that menu says (shared/forms.js), in the language chosen.
const menu_said = ['Vault is locked', 'Unlock vault', '{name} is locked', 'Unlock {name}…',
	'Authenticator code', 'Generate strong password…', 'Type from clipboard…', 'Type',
	'Type with the virtual keyboard', '(no name)', 'No login saved for {name}',
	'Choose a passkey for {site}', 'Look in {name}…', 'Look in this browser…', 'This browser',
	'No code saved for {name}']

fn menu_words() string {
	mut out := map[string]string{}
	for en in menu_said {
		out[en] = tr(en)
	}
	return json2.encode(out)
}

// The menu under a sign-in, new-password, or 2FA field: the accounts, or a way to unlock the app.
fn show_accounts(id u64, url string, users []Shown, locked string, mode string, prefer string) {
	l := if locked == '' { 'null' } else { json2.encode(locked) }
	m := if mode in ['totp', 'new_pass'] { mode } else { 'pass' }
	forms_js(id, url, 'window.__searchAccounts && window.__searchAccounts(${json2.encode(users)}, ${l}, ${json2.encode(m)}, ${json2.encode(prefer)}, ${menu_words()}, ${m == 'pass' && app.vault_by == '' && passkey_listed(id)}, ${json2.encode(app.vault_by)}, ${json2.encode(if app.vault_by == '' { '' } else { keeper_said(app.settings.passwords, app.settings.password_app) })}, ${json2.encode(other_keepers())})')
}

fn fill_form(id u64, url string, user string, pass string) {
	lent(id, pass)
	forms_js(id, url, 'window.__searchFill && window.__searchFill(${json2.encode(user)}, ${json2.encode(pass)})')
}

fn fill_totp(id u64, url string, code string) {
	forms_js(id, url, 'window.__searchFillTotp && window.__searchFillTotp(${json2.encode(code)})')
}

fn fill_generated(id u64, url string, pass string) {
	forms_js(id, url, 'window.__searchFillGenerated && window.__searchFillGenerated(${json2.encode(pass)})')
}

const max_vtype_len = 512

// Strips control characters (newlines, tabs, NUL, DEL) and caps length so
// virtual typing can never auto-submit forms or Tab into visible inputs.
fn sanitize_virtual_type(raw string) []rune {
	mut out := []rune{}
	for r in raw.runes() {
		if r < 0x20 || r == 0x7f || (r >= 0x80 && r <= 0x9f) {
			continue
		}
		out << r
		if out.len >= max_vtype_len {
			break
		}
	}
	return out
}

// Virtual typing only runs on HTTPS or loopback HTTP when require_https is on;
// non-web schemes (file://, search://, data:, javascript:, about:) are always refused.
fn virtual_type_url_allowed(url string, require_https bool) bool {
	u := url.trim_space().to_lower()
	if u.starts_with('https://') {
		return true
	}
	if u.starts_with('http://') {
		if !require_https {
			return true
		}
		rest := u.all_after('http://')
		h := rest.split_any('/?#')[0]
		return h == 'localhost' || h.starts_with('localhost:') || h == '127.0.0.1'
			|| h.starts_with('127.0.0.1:') || h == '[::1]' || h.starts_with('[::1]:')
	}
	return false
}

fn virtual_type_wipe() {
	for i := 0; i < app.vtype.chars.len; i++ {
		app.vtype.chars[i] = 0
	}
	app.vtype = VirtualTypeSession{}
}

fn virtual_type_cancel(notify bool) {
	had := app.vtype.serial != 0
	virtual_type_wipe()
	if notify && had {
		show_note('Virtual typing cancelled')
	}
}

fn virtual_type_start(id u64, url string, secret string, user string, mode string, clear_clip bool) {
	if mode == 'pass' {
		lent(id, secret)
	}
	t := tab(id) or { return }
	if t.agent_owned && !t.human_took_over {
		show_note('Virtual typing is disabled on agent-controlled tabs')
		return
	}
	if !virtual_type_url_allowed(url, app.settings.vault_require_https) {
		show_note('Virtual typing is blocked on insecure http pages')
		return
	}
	chars := sanitize_virtual_type(secret)
	if chars.len == 0 {
		if mode == 'clipboard' {
			show_note('Clipboard is empty')
		}
		return
	}
	origin := page_origin(url)
	if origin == '' {
		return
	}
	virtual_type_cancel(false)
	app.vtype_seq++
	serial := app.vtype_seq
	tok := rand.uuid_v4()
	app.vtype = VirtualTypeSession{
		serial:          serial
		tab:             id
		origin:          origin
		token:           tok
		ready:           false
		clear_clipboard: clear_clip
		chars:           chars
		index:           0
	}
	if keeper() != 'extension' {
		forms_js(id, url, 'window.__searchPrepareVType && window.__searchPrepareVType(${json2.encode(tok)}, ${json2.encode(user)}, ${json2.encode(mode)})')
		C.g_timeout_add(3000, on_vtype_timeout, voidptr(serial))
	} else {
		// Extension mode has no forms.js: read-only activeElement check, secret never touches JS.
		v := view_of(id)
		if v == unsafe { nil } {
			virtual_type_cancel(false)
			show_note('Click a password or text field first')
			return
		}
		check_js := "(function(){var el=document.activeElement;while(el&&el.shadowRoot&&el.shadowRoot.activeElement){el=el.shadowRoot.activeElement;}if(!el)return '0';if(el.tagName==='IFRAME'||el.isContentEditable||el.tagName==='TEXTAREA')return '1';if(el.tagName==='INPUT'&&!el.disabled&&!el.readOnly)return '1';return '0';})()"
		C.webkit_web_view_evaluate_javascript(v, cs(only_at(url, check_js)), -1, unsafe { nil },
			unsafe { nil }, unsafe { nil }, voidptr(on_vtype_ext_check), voidptr(serial))
	}
}

fn on_vtype_ext_check(v voidptr, res voidptr, data voidptr) {
	serial := u64(data)
	if app.vtype.serial != serial {
		return
	}
	mut err := &C.GError(unsafe { nil })
	val := C.webkit_web_view_evaluate_javascript_finish(v, res, &err)
	if err != unsafe { nil } {
		C.g_error_free(err)
	}
	ok := val != unsafe { nil } && vstr(C.jsc_value_to_string(val)) == '1'
	if !ok {
		virtual_type_cancel(false)
		show_note('Click a password or text field first')
		return
	}
	vtype_begin_ticking(serial)
}

fn on_vtype_timeout(data voidptr) int {
	serial := u64(data)
	if app.vtype.serial == serial && !app.vtype.ready {
		virtual_type_cancel(false)
		show_note('Click a password or text field first')
	}
	return 0
}

fn vtype_begin_ticking(serial u64) {
	if app.vtype.serial != serial {
		return
	}
	app.vtype.ready = true
	v := view_of(app.vtype.tab)
	if v != unsafe { nil } {
		C.gtk_widget_grab_focus(v)
	}
	show_note('Typing securely…')
	C.g_timeout_add(20, on_vtype_tick, voidptr(serial))
}

fn on_vtype_tick(data voidptr) int {
	serial := u64(data)
	if app.vtype.serial != serial {
		return 0
	}
	if app.vtype.index >= app.vtype.chars.len {
		virtual_type_cancel(false)
		return 0
	}
	t_id := app.vtype.tab
	t := tab(t_id) or {
		virtual_type_cancel(true)
		return 0
	}
	overlay_open := visible(app.field) || visible(app.panel) || visible(app.passkey_card)
	if C.gtk_window_is_active(app.window) == 0 || active_id() != t_id || overlay_open
		|| (t.agent_owned && !t.human_took_over) || page_origin(t.loaded) != app.vtype.origin {
		virtual_type_cancel(true)
		return 0
	}
	ch := app.vtype.chars[app.vtype.index]
	app.vtype.chars[app.vtype.index] = 0
	app.vtype.index++
	v := view_of(t_id)
	if v == unsafe { nil } || C.search_vtype_char(v, u32(ch)) == 0 {
		virtual_type_cancel(true)
		return 0
	}
	if app.vtype.index >= app.vtype.chars.len {
		clear_clip := app.vtype.clear_clipboard
		virtual_type_wipe()
		if clear_clip && app.clip_pass != '' {
			if take(C.gtk_clipboard_wait_for_text(clipboard())) == app.clip_pass {
				C.gtk_clipboard_set_text(clipboard(), c'', -1)
			}
			app.clip_pass = ''
		}
		show_note('Typed securely')
		return 0
	}
	C.g_timeout_add(14, on_vtype_tick, voidptr(serial))
	return 0
}

fn virtual_type_clipboard(id u64) {
	raw := C.gtk_clipboard_wait_for_text(clipboard())
	if raw == unsafe { nil } {
		show_note('Clipboard is empty')
		return
	}
	text := take(raw)
	if text == '' {
		show_note('Clipboard is empty')
		return
	}
	t := tab(id) or { return }
	clear_clip := app.clip_pass != '' && text == app.clip_pass
	virtual_type_start(id, t.url, text, '', 'clipboard', clear_clip)
}

// Inline password-field keyboard icon handler:
// prefers non-empty clipboard; if empty, types this address's sole/preferred saved login directly from memory.
// One saved for another address of the site is shown in the list first, never typed unseen.
fn virtual_type_icon(id u64, url string) {
	raw := C.gtk_clipboard_wait_for_text(clipboard())
	if raw != unsafe { nil } {
		text := take(raw)
		if sanitize_virtual_type(text).len > 0 {
			clear_clip := app.clip_pass != '' && text == app.clip_pass
			virtual_type_start(id, url, text, '', 'pass', clear_clip)
			return
		}
	}
	h := host(url)
	prefer := vault_prefer_user(id, h)
	k := keeper()
	if k == 'browser' {
		accs := load_accounts().filter(it.host == h)
		mut picked := Account{}
		if accs.len == 1 {
			picked = accs[0]
		} else if prefer != '' {
			picked = accs.filter(it.user == prefer)[0] or { Account{} }
		}
		if picked.host != '' {
			if pass := lookup_password(h, picked.user) {
				virtual_type_start(id, url, pass, picked.user, 'pass', false)
				return
			}
		}
		if own_items(h).len > 0 {
			vault_message(id, '{"kind":"focus","mode":"pass"}')
			return
		}
		show_note('Clipboard is empty')
		return
	}
	if k in ['bitwarden', 'app'] {
		items := if app.vault_items_by[id.str()] == '' { app.vault_items[id.str()] or { []Item{} } } else { []Item{} }
		if items.len == 0 {
			vault_message(id, '{"kind":"focus","mode":"pass"}')
			return
		}
		mut picked := Item{}
		if items.len == 1 && items[0].on == '' {
			picked = items[0]
		} else if prefer != '' {
			picked = items.filter(it.user == prefer && it.on == '')[0] or { Item{} }
		}
		if picked.id != '' && picked.uris.any(same_site(h, it)) {
			user := picked.user
			mut args := ['get', picked.id]
			if k == 'bitwarden' {
				args << url
			}
			app_do(args, '', 20, fn [id, url, user] (out string, fail string) {
				if fail != '' {
					say_fail(fail)
					return
				}
				if on_page(id, url) {
					virtual_type_start(id, url, out.all_before('\n').trim_right('\r'), user, 'pass', false)
				}
			})
			return
		}
		vault_message(id, '{"kind":"focus","mode":"pass"}')
		return
	}
	show_note('Clipboard is empty')
}

fn pw_door_update() {
	if app.pw_door == unsafe { nil } {
		return
	}
	has := app.vault_save.pass != ''
	set_class(app.pw_door, 'has-pending', has)
	says(app.pw_door, 'tooltip-text', if has { 'Pending password' } else { 'Passwords' })
}

fn set_pending_save(p PendingSave) {
	app.vault_save = p
	pw_door_update()
	if app.pw.page != unsafe { nil } {
		passwords_soon()
	}
}

fn clear_pending_save() {
	app.vault_save = PendingSave{}
	pw_door_update()
	if app.pw.page != unsafe { nil } {
		passwords_soon()
	}
}

fn generated_req() string {
	s := app.settings
	if s.gen_mode == 'passphrase' {
		return json2.encode({
			'op':             json2.Any('vault_generate')
			'mode':           'passphrase'
			'words':          s.gen_words
			'separator':      s.gen_separator
			'capitalize':     s.gen_capitalize
			'include_number': s.gen_include_number
		})
	}
	return json2.encode({
		'op':              json2.Any('vault_generate')
		'mode':            'password'
		'length':          s.gen_length
		'upper':           s.gen_upper
		'lower':           s.gen_lower
		'digits':          s.gen_digits
		'symbols':         s.gen_symbols
		'avoid_ambiguous': s.gen_avoid_ambiguous
	})
}

fn pw_gen_refresh() {
	ans := json2.decode[json2.Any](core_call(generated_req())) or { json2.null }
	app.pw_gen_preview = jstr(jat(ans, 'password'))
	app.pw_gen_bits = jat(ans, 'bits').int()
}

fn commit_pending_save() {
	p := app.vault_save
	if p.pass == '' {
		return
	}
	match keeper() {
		'browser' {
			ok := keep_password(p.host, p.user, p.pass)
			if ok {
				clear_pending_save()
				show_note('Saved to your keyring')
			} else {
				show_note("The keyring didn't take it")
			}
		}
		'app', 'bitwarden' {
			mut args := ['save', p.url, p.user]
			if p.existing_id != '' {
				args << p.existing_id
			}
			app_do(args, p.pass, 60, fn (_ string, fail string) {
				if fail == '' {
					clear_pending_save()
					show_note(fill('Saved to {name}', {'name': app_name()}))
				} else {
					say_fail(fail)
				}
			})
		}
		else {}
	}
}

fn vault_prefer_user(id u64, h string) string {
	saved := app.vault_last_user[id.str()] or { return '' }
	if !saved.contains('\t') {
		return ''
	}
	sh := saved.all_before('\t')
	su := saved.all_after('\t')
	return if same_site(h, 'https://${sh}/') { su } else { '' }
}

// What the page's sign-in script says.
fn vault_message(id u64, text string) {
	m := json2.decode[FormSaid](text) or { return }
	keeper_as(m.by, fn [id, m] () {
		vault_message_from(id, m)
	})
}

fn vault_message_from(id u64, m FormSaid) {
	t := tab(id) or { return }
	h := host(t.url)
	if h == '' || t.view == unsafe { nil } || !on_page(id, t.url)
		|| !(t.url.starts_with('https://') || t.url.starts_with('http://')) {
		return
	}
	k := keeper()
	if k == 'extension' {
		return
	}
	url := t.url
	mode := if m.mode in ['totp', 'new_pass'] { m.mode } else { 'pass' }
	auto := m.auto
	prefer := vault_prefer_user(id, h)
	match m.kind {
		'vtype_clip' {
			virtual_type_clipboard(id)
		}
		'vtype_icon' {
			virtual_type_icon(id, url)
		}
		'vtype_ready' {
			if app.vtype.serial == 0 || app.vtype.tab != id || app.vtype.token != m.token
				|| app.vtype.origin != page_origin(url) {
				return
			}
			if !m.ok {
				virtual_type_cancel(false)
				show_note('Click a password or text field first')
				return
			}
			vtype_begin_ticking(app.vtype.serial)
		}
		'vtype' {
			if m.user != '' {
				app.vault_last_user[id.str()] = '${h}\t${m.user}'
			}
			if k == 'browser' {
				item := picked_item(own_items(h), m, false) or { return }
				pass := lookup_password(item.id, m.user) or { return }
				virtual_type_start(id, url, pass, m.user, 'pass', false)
				return
			}
			items := app.vault_items[id.str()] or { return }
			user := m.user
			item := picked_item(items, m, false) or { return }
			if !item.uris.any(same_site(h, it)) {
				return
			}
			mut args := ['get', item.id]
			if k == 'bitwarden' {
				args << url
			}
			app_do(args, '', 20, fn [id, url, user] (out string, fail string) {
				if fail != '' {
					say_fail(fail)
					return
				}
				if on_page(id, url) {
					virtual_type_start(id, url, out.all_before('\n').trim_right('\r'), user, 'pass', false)
				}
			})
		}
		'vtype_totp' {
			if k == 'browser' {
				if !core_available() {
					return
				}
				items := app.vault_items[id.str()] or { return }
				item := picked_item(items.filter(it.has_totp), m, true) or { return }
				sec := json2.decode[json2.Any](core_call(json2.encode({'op': 'vault_get', 'keeper': 'browser', 'id': item.id, 'url': url}))) or { return }
				code := jstr(jat(sec, 'totp'))
				if code != '' && on_page(id, url) {
					virtual_type_start(id, url, code, m.user, 'totp', false)
				}
				return
			}
			items := app.vault_items[id.str()] or { return }
			user := m.user
			item := picked_item(items, m, true) or { return }
			if !item.uris.any(same_site(h, it)) {
				return
			}
			args := if k == 'bitwarden' { ['totp', item.id, url] } else { ['code', item.id] }
			app_do(args, '', 20, fn [id, url, user] (out string, fail string) {
				if fail != '' {
					say_fail(fail)
					return
				}
				code := out.all_before('\n').trim_right('\r').trim_space()
				if code != '' && on_page(id, url) {
					virtual_type_start(id, url, code, user, 'totp', false)
				}
			})
		}
		'generate' {
			if !core_available() {
				return
			}
			made := generated(generated_req())
			if made == '' {
				return
			}
			fill_generated(id, url, made)
			copy_secret(made)
			if !t.private {
				user := if m.user != '' { m.user } else { prefer }
				set_pending_save(PendingSave{
					tab:  id
					host: h
					url:  if keeper() == 'app' { site_of(url) } else { 'https://${h}/' }
					user: user
					pass: made
				})
			}
		}
		'passkey' {
			passkey_put(app.passkey_waits[id.str()] or { return })
		}
		// The first step of a sign-in: who, with the password on the next page.
		'named' {
			app.vault_last_user[id.str()] = '${h}\t${m.user}'
		}
		'sent', 'typed' {
			if !t.private {
				who := if m.user != '' { m.user } else { prefer }
				if who != '' {
					app.vault_last_user[id.str()] = '${h}\t${who}'
				}
				if m.pass != '' && (app.vault_lent[id.str()] or { '' }) == m.pass {
					return
				}
				// Only one that was sent is offered when the page moves on.
				if m.kind == 'sent' {
					app.vault_pending = Pending{id, h, who, m.pass, site_of(url)}
				}
				listed := if app.vault_items_by[id.str()] == '' { app.vault_items[id.str()] or { []Item{} } } else { []Item{} }
				is_upd := if k == 'browser' {
					if _ := lookup_password(h, who) { true } else { false }
				} else {
					listed.any(it.user == who && it.on == '')
				}
				existing_id := if k != 'browser' {
					(listed.filter(it.user == who && it.on == '')[0] or { Item{} }).id
				} else {
					''
				}
				set_pending_save(PendingSave{
					tab:         id
					host:        h
					url:         if k == 'app' { site_of(url) } else { 'https://${h}/' }
					user:        who
					pass:        m.pass
					is_update:   is_upd
					existing_id: existing_id
				})
			}
		}
		'focus' {
			if mode == 'new_pass' {
				if core_available() {
					show_accounts(id, url, []Shown{}, '', 'new_pass', prefer)
				}
				return
			}
			if k == 'browser' {
				if mode == 'totp' {
					if !core_available() {
						return
					}
					own_vault_open(false)
					res := json2.decode[json2.Any](core_call(json2.encode({'op': 'vault_list', 'keeper': 'browser', 'url': url}))) or { return }
					if jbool(jat(res, 'locked')) or { false } {
						if !auto || prefer != '' {
							show_accounts(id, url, []Shown{}, 'Vault', mode, prefer)
						}
						return
					}
					mut items := []Item{}
					for a in jarr(jat(res, 'items')) {
						if jbool(jat(a, 'has_totp')) or { false } {
							items << Item{id: jstr(jat(a, 'id')), user: jstr(jat(a, 'user')), uris: [url], has_totp: true, on: jstr(jat(a, 'on'))}
						}
					}
					app.vault_items[id.str()] = items
					app.vault_items_by[id.str()] = app.vault_by
					show_accounts(id, url, shown(items), '', mode, prefer)
					return
				}
				show_accounts(id, url, shown(own_items(h)), '', mode, prefer)
				return
			}
			// KeePassXC asks its owner each time: not for a field nobody has pressed.
			if k == 'app' && auto && ((mode == 'totp' && prefer == '') || app.settings.password_app == 'keepassxc') {
				return
			}
			app_list(url, fn [id, url, k, mode, auto, prefer] (items []Item, fail string) {
				match fail {
					'' {
						filtered := if mode == 'totp' && k == 'bitwarden' {
							items.filter(it.has_totp)
						} else {
							items
						}
						app.vault_items[id.str()] = filtered
						app.vault_items_by[id.str()] = app.vault_by
						show_accounts(id, url, shown(filtered), '', mode, prefer)
					}
					'locked' {
						if mode != 'totp' || !auto || prefer != '' {
							show_accounts(id, url, []Shown{}, app_name(), mode, prefer)
						}
					}
					else {
						say_fail(fail)
					}
				}
			})
		}
		'fill' {
			if m.user != '' {
				app.vault_last_user[id.str()] = '${h}\t${m.user}'
			}
			if k == 'browser' {
				item := picked_item(own_items(h), m, false) or { return }
				pass := lookup_password(item.id, m.user) or { return }
				fill_form(id, url, m.user, pass)
				return
			}
			items := app.vault_items[id.str()] or { return }
			user := m.user
			item := picked_item(items, m, false) or { return }
			// The page may have moved on since the list: only fill where the sign-in belongs.
			if !item.uris.any(same_site(h, it)) {
				return
			}
			// The core checks the page again; an adapter only takes the id.
			mut args := ['get', item.id]
			if k == 'bitwarden' {
				args << url
			}
			app_do(args, '', 20, fn [id, url, user] (out string, fail string) {
				if fail != '' {
					say_fail(fail)
					return
				}
				if on_page(id, url) {
					fill_form(id, url, user, out.all_before('\n').trim_right('\r'))
				}
			})
		}
		'fill_totp' {
			if k == 'browser' {
				if !core_available() {
					return
				}
				items := app.vault_items[id.str()] or { return }
				item := picked_item(items.filter(it.has_totp), m, true) or { return }
				sec := json2.decode[json2.Any](core_call(json2.encode({'op': 'vault_get', 'keeper': 'browser', 'id': item.id, 'url': url}))) or { return }
				code := jstr(jat(sec, 'totp'))
				if code != '' && on_page(id, url) {
					fill_totp(id, url, code)
				}
				return
			}
			items := app.vault_items[id.str()] or { return }
			user := m.user
			item := picked_item(items, m, true) or { return }
			if !item.uris.any(same_site(h, it)) {
				return
			}
			mut args := if k == 'bitwarden' { ['totp', item.id, url] } else { ['code', item.id] }
			app_do(args, '', 20, fn [id, url] (out string, fail string) {
				if fail != '' {
					say_fail(fail)
					return
				}
				code := out.all_before('\n').trim_right('\r').trim_space()
				if code != '' && on_page(id, url) {
					fill_totp(id, url, code)
				}
			})
		}
		'unlock' {
			if k == 'app' {
				app_do(['unlock'], '', 300, fn [id, mode] (_ string, fail string) {
					// Unlocked in the app's own prompt: list again for the field still open.
					if fail == '' {
						vault_message(id, '{"kind":"focus","mode":"${mode}","by":"${app.vault_by}"}')
					} else {
						say_fail(fail)
					}
				})
			} else if k == 'bitwarden' || k == 'browser' {
				open_settings()
				show_section('passwords')
			}
		}
		else {}
	}
}

// Where a page is, less the page: an app is told the site as it is, or it won't offer it there again.
fn site_of(url string) string {
	return url.split_nth('/', 4)#[..3].join('/') + '/'
}

// The page moved on after a sign-in was sent: that is when it is offered.
fn moved_on(id u64) {
	app.vault_lent.delete(id.str())
	p := app.vault_pending
	if p.tab != id {
		return
	}
	app.vault_pending = Pending{}
	who := if p.user == '' { tr('this sign-in') } else { p.user }
	site := p.host.trim_string_left('www.')
	match keeper() {
		'browser' {
			// Kept already for another address of the site: nothing to add.
			kept := own_items(p.host).filter(it.user == p.user)[0] or { Item{} }
			if kept.on != '' && (lookup_password(kept.id, kept.user) or { '' }) == p.pass {
				clear_pending_save()
				return
			}
			if saved := lookup_password(p.host, p.user) {
				if saved == p.pass {
					if app.vault_save.tab == id && app.vault_save.host == p.host && app.vault_save.user == p.user {
						clear_pending_save()
					}
					return
				}
				set_pending_save(PendingSave{
					tab:       id
					host:      p.host
					url:       'https://${p.host}/'
					user:      p.user
					pass:      p.pass
					is_update: true
				})
				show_offer_for(fill('Update the password for {who} on {site}?', {'who': who, 'site': site}), 'Update', 6000)
			} else {
				set_pending_save(PendingSave{
					tab:  id
					host: p.host
					url:  'https://${p.host}/'
					user: p.user
					pass: p.pass
				})
				show_offer_for(fill('Save the password for {who} on {site}?', {'who': who, 'site': site}), 'Save', 6000)
			}
			app.offer_do = fn [p] () {
				ok := keep_password(p.host, p.user, p.pass)
				if ok {
					clear_pending_save()
				}
				show_note(if ok { 'Saved to your keyring' } else { "The keyring didn't take it" })
			}
		}
		'app', 'bitwarden' {
			url := if keeper() == 'app' { p.at } else { 'https://${p.host}/' }
			app_list(url, fn [p, id, url, who, site] (items []Item, fail string) {
				if fail != '' {
					return
				}
				same := items.filter(it.user == p.user)
				if same.len == 0 {
					set_pending_save(PendingSave{
						tab:  id
						host: p.host
						url:  url
						user: p.user
						pass: p.pass
					})
					offer_to_app(p, url, '', fill('Save the password for {who} on {site} to {name}?', {'who': who, 'site': site, 'name': app_name()}))
					return
				}
				// Already kept: offered only if the password changed.
				item_id := same[0].id
				app_do(['get', item_id], '', 20, fn [p, id, url, item_id, who, site, same] (out string, fail string) {
					if fail == '' {
						if out.all_before('\n').trim_right('\r') == p.pass {
							if app.vault_save.tab == id && app.vault_save.host == p.host && app.vault_save.user == p.user {
								clear_pending_save()
							}
						} else if same[0].on != '' {
							// Another address's login may be another account: this one gets its own.
							offer_to_app(p, url, '', fill('Save the password for {who} on {site} to {name}?', {'who': who, 'site': site, 'name': app_name()}))
						} else {
							set_pending_save(PendingSave{
								tab:         id
								host:        p.host
								url:         url
								user:        p.user
								pass:        p.pass
								is_update:   true
								existing_id: item_id
							})
							offer_to_app(p, url, item_id, fill('Update the password for {who} on {site} in {name}?', {'who': who, 'site': site, 'name': app_name()}))
						}
					}
				})
			})
		}
		else {}
	}
}

fn offer_to_app(p Pending, url string, item_id string, text string) {
	show_offer_for(text, if item_id == '' { 'Save' } else { 'Update' }, 6000)
	app.offer_do = fn [p, url, item_id] () {
		mut args := ['save', url, p.user]
		if item_id != '' {
			args << item_id
		}
		app_do(args, p.pass, 60, fn (_ string, fail string) {
			if fail == '' {
				clear_pending_save()
				show_note(fill('Saved to {name}', {'name': app_name()}))
			} else {
				say_fail(fail)
			}
		})
	}
}

fn copy_secret(pass string) {
	C.gtk_clipboard_set_text(clipboard(), cs(pass), -1)
	app.clip_pass = pass
	secs := if app.settings.vault_clipboard_seconds > 0 { app.settings.vault_clipboard_seconds } else { 30 }
	show_note(fill('Copied. The clipboard forgets it in {n} seconds.', {'n': secs.str()}))
	C.g_timeout_add_seconds(secs, on_clipboard_forget, unsafe { nil })
}

fn on_generate_password(_ voidptr, _ voidptr) {
	generate('{"op":"vault_generate"}')
}

fn on_generate_passphrase(_ voidptr, _ voidptr) {
	generate('{"op":"vault_generate","words":6}')
}

fn generated(req string) string {
	return jstr(jat(json2.decode[json2.Any](core_call(req)) or { json2.null }, 'password'))
}

fn generate(req string) {
	made := generated(req)
	if made != '' {
		copy_secret(made)
	}
}

fn on_clipboard_forget(_ voidptr) int {
	if take(C.gtk_clipboard_wait_for_text(clipboard())) == app.clip_pass {
		C.gtk_clipboard_set_text(clipboard(), c'', -1)
	}
	return 0
}
