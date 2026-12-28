module main

import json2
import os
import time

fn test_sign_ins_show_only_on_their_own_site() {
	// The rest of a site is the shared core's to say: without it, or with one from before, only the same host is.
	wide := core_call('{"op":"same_site","url":"https://a.example.com/","saved":"https://example.com/"}').contains('"yes":true')
	assert same_site('example.com', 'https://example.com/login')
	assert same_site('www.example.com', 'https://example.com/')
	assert same_site('one.example.com', 'https://ONE.example.com/a')
	assert same_site('login.example.com', 'https://example.com/') == wide
	assert same_site('example.com', 'https://login.example.com/') == wide
	assert same_site('two.example.com', 'https://one.example.com/') == wide
	assert saved_on('www.example.com', ['https://example.com/']) == ''
	assert !same_site('www.com', 'https://com/')
	assert same_site('[2001:db8::1]', 'http://[2001:DB8::1]:8080/')
	assert !same_site('[2001:db8::1]', 'http://[2001:db8::2]/')
	assert same_site('127.0.0.1', 'http://127.0.0.1:8765/')
	assert !same_site('example.com.evil.net', 'https://example.com/')
	assert !same_site('evilexample.com', 'https://example.com/')
	assert !same_site('example.org', 'https://example.com/')
	assert !same_site('com', 'https://example.com/')
	assert !same_site('example.com', '')
	assert !same_site('', '')
}

fn test_an_adapter_answers_through_its_exit_code_and_gets_secrets_on_stdin() {
	dir := os.join_path(os.temp_dir(), 'jnanadvara-adapter-${os.getpid()}')
	os.mkdir_all(dir)!
	defer {
		os.rmdir_all(dir) or {}
	}
	a := os.join_path(dir, 'a.sh')
	os.write_file(a, '#!/bin/sh\ncase \$1 in ok) echo fine;; locked) exit 3;; missing) exit 4;; echo) read -r x; echo "got \$x";; slow) sleep 5;; *) echo broke >&2; exit 1;; esac\n')!
	os.chmod(a, 0o700)!
	o1, f1 := run_adapter(a, ['ok'], '', 2)
	assert o1 == 'fine\n' && f1 == ''
	_, f2 := run_adapter(a, ['locked'], '', 2)
	assert f2 == 'locked'
	_, f3 := run_adapter(a, ['missing'], '', 2)
	assert f3 == 'missing'
	o4, _ := run_adapter(a, ['echo'], 's3cret', 2)
	assert o4 == 'got s3cret\n'
	_, f5 := run_adapter(a, ['x'], '', 2)
	assert f5 == 'broke'
	_, f6 := run_adapter(a, ['slow'], '', 1)
	assert f6 == 'it took too long to answer'
	_, f7 := run_adapter(os.join_path(dir, 'none'), [], '', 2)
	assert f7 == 'missing'
	// No pipe is left open: twenty calls, a timeout among them, leave as many descriptors as before.
	time.sleep(5 * time.second) // the timed-out call's sleep lets go of its pipes
	before := os.ls('/proc/self/fd')!.len
	for i in 0 .. 20 {
		run_adapter(a, [if i == 7 { 'locked' } else { 'echo' }], 'x', 2)
	}
	run_adapter(a, ['slow'], '', 1)
	time.sleep(5 * time.second)
	assert os.ls('/proc/self/fd')!.len == before
}

fn test_the_signed_in_vault_answers_as_an_adapter_does() {
	url := 'https://example.com/login'
	out, fail := bw_answer(['list', url], '{"locked":false,"items":[{"id":"1","user":"al","url":"https://other.example/","has_totp":true,"on":"example.org"}]}')
	assert fail == '' && out == '[{"id":"1","user":"al","uris":["https://example.com/login"],"has_totp":true,"on":"example.org"}]'
	pass, _ := bw_answer(['get', '1', url], '{"user":"al","pass":"p\\"1","totp":"482910"}')
	assert pass == 'p"1'
	code, _ := bw_answer(['totp', '1', url], '{"user":"al","pass":"p\\"1","totp":"482910"}')
	assert code == '482910'
	asked_totp := json2.decode[BwAsk](bw_ask(['totp', '1', url], ''))!
	assert asked_totp.op == 'vault_get' && asked_totp.id == '1' && asked_totp.url == url
	_, locked := bw_answer(['get', '1', url], '{"locked":true}')
	assert locked == 'locked'
	_, shut := bw_answer(['save', url, 'al'], '{"error":"Bitwarden vault is locked"}')
	assert shut == 'locked'
	_, broke := bw_answer(['save', url, 'al'], '{"error":"update failed: x"}')
	assert broke == 'update failed: x'
	asked := json2.decode[BwAsk](bw_ask(['save', url, 'al', '7'], 'n"ew'))!
	assert asked.op == 'vault_save' && asked.id == '7' && asked.name == 'example.com' && asked.pass == 'n"ew'
}

fn test_your_own_server_is_a_choice_of_its_own_and_must_be_secure() {
	assert bw_server_choice('https://vault.bitwarden.eu') == 'https://vault.bitwarden.eu'
	assert bw_server_choice('https://vault.example.org') == ''
	assert bw_server_ok('https://vault.example.org') && bw_server_ok('http://localhost:8222')
	for no in ['', 'https://', 'vault.example.org', 'http://vault.example.org', 'http://localhost.evil.example'] {
		assert !bw_server_ok(no), no
	}
}

fn test_virtual_type_sanitizer_and_url_policy() {
	clean := sanitize_virtual_type('ab\ncd\r\tef\x00gh\x7f!').string()
	assert clean == 'abcdefgh!'
	long := 'a'.repeat(max_vtype_len + 100)
	assert sanitize_virtual_type(long).len == max_vtype_len

	assert virtual_type_url_allowed('https://bank.example/login', true)
	assert virtual_type_url_allowed('http://localhost:8080/login', true)
	assert virtual_type_url_allowed('http://127.0.0.1:3000/', true)
	assert virtual_type_url_allowed('http://[::1]:5173/auth', true)
	assert !virtual_type_url_allowed('http://example.com/login', true)
	assert virtual_type_url_allowed('http://example.com/login', false)
	assert !virtual_type_url_allowed('file:///etc/passwd', false)
	assert !virtual_type_url_allowed('search://passwords', false)
	assert !virtual_type_url_allowed('data:text/html,hi', false)
	assert !virtual_type_url_allowed('javascript:alert(1)', false)
	assert !virtual_type_url_allowed('about:blank', false)
	assert !virtual_type_url_allowed('', false)
}
