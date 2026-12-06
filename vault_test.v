module main

import os
import time

fn test_sign_ins_show_only_on_their_own_site() {
	assert same_site('example.com', 'https://example.com/login')
	assert same_site('www.example.com', 'https://example.com/')
	assert same_site('login.example.com', 'https://example.com/')
	assert same_site('example.com', 'https://login.example.com/')
	assert same_site('127.0.0.1', 'http://127.0.0.1:8765/')
	assert !same_site('example.com.evil.net', 'https://example.com/')
	assert !same_site('evilexample.com', 'https://example.com/')
	assert !same_site('example.org', 'https://example.com/')
	assert !same_site('com', 'https://example.com/')
	assert !same_site('example.com', '')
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
