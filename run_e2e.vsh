import os
import time

fn main() {
	work := os.join_path(os.vtmp_dir(), 'tm-e2e')
	os.rmdir_all(work) or {}
	os.mkdir_all(work) or {}
	os.setenv('TMPDIR', work, true)
	exe := os.join_path(work, 'tm')

	if os.user_os() == 'windows' {
		run_windows(work, exe)
	} else {
		run_linux(work, exe)
	}
}

fn run_windows(work string, exe string) {
	home := os.join_path(work, 'home')
	os.mkdir_all(home) or {}
	os.setenv('HOME', home, true)
	os.setenv('USERPROFILE', home, true)

	res := os.exec_opt(['v', '-memory-limit', '1G', 'build', '-o', exe, '.']) or {
		println('build failed: ${err}')
		return
	}
	if res.exit_code != 0 {
		println('build failed')
		println(res.output)
		return
	}

	os.mkdir_all(os.join_path(home, '.tm')) or {}
	os.write_file(os.join_path(home, '.tm', 'config.toml'), '[behavior]\ndaemon_port = 7451\n') or {}

	mut daemon := os.new_process(exe)
	daemon.set_args(['server'])
	daemon.create_no_window = true
	daemon.use_pgroup = true
	daemon.run()
	daemon.close()

	for _ in 0 .. 50 {
		if os.exists(os.join_path(home, '.tm', 'server.json')) {
			break
		}
		time.sleep(100 * time.millisecond)
	}
	if !os.exists(os.join_path(home, '.tm', 'server.json')) {
		println('FAIL: server did not start')
		return
	}

	mut checks := 0
	if os.exec_opt([exe, 'list-sessions']) or { os.Result{} }.exit_code == 0 {
		checks++
	}
	r1 := os.exec_opt([exe, 'send-keys', 'echo DAEMON_OK']) or { os.Result{} }
	if r1.exit_code == 0 {
		checks++
	}
	time.sleep(1 * time.second)
	r2 := os.exec_opt([exe, 'capture-pane', '-p']) or { os.Result{} }
	if r2.output.contains('DAEMON_OK') {
		checks++
	}
	r3 := os.exec_opt([exe, 'split-window', '-v']) or { os.Result{} }
	if r3.exit_code == 0 {
		checks++
	}
	r4 := os.exec_opt([exe, 'list-sessions']) or { os.Result{} }
	if r4.output.contains('2 panes') {
		checks++
	}
	r5 := os.exec_opt([exe, 'new-session']) or { os.Result{} }
	if r5.exit_code == 0 || r5.output.contains('stopped') {
		checks++
	}
	time.sleep(500 * time.millisecond)

	println('checks=${checks}')
	if checks >= 5 {
		println('PASS')
	} else {
		println('FAIL')
	}
}

fn run_linux(work string, exe string) {
	bash := '#!/bin/bash
set -u
cd /mnt/c/Users/MR/Projects/tm
w=/tmp/tm-vsh-e2e
rm -rf "$w"
mkdir -p "$w"
export TMPDIR="$w"
export VJOBS=1
/home/mr/v/v -memory-limit 1G build -o "$w/tm" . || exit 1
fifo="$w/input"
mkfifo "$fifo"
(
  sleep 2
  printf "echo \$((40000+111))\\r"
  sleep 1
  printf "\\002"
  sleep 1
  printf "echo \$((50000+222))\\r"
  sleep 1
  printf "\\021"
  sleep 2
) > "$fifo" &
timeout 15 script -q -c "stty -echo -ixon; exec /tmp/tm-vsh-e2e/tm" /dev/null < "$fifo" > "$w/run.out" 2>&1
code=$?
echo "run_code=$code"
echo "pane1=$(grep -a -F -c 40111 "$w/run.out")"
echo "pane2=$(grep -a -F -c 50222 "$w/run.out")"
if [ "$code" -eq 0 ] && grep -a -q -F 40111 "$w/run.out" && grep -a -q -F 50222 "$w/run.out"; then
  echo PASS
else
  echo FAIL
  exit 1
fi
'
	res := os.exec_opt(['/bin/bash', '-c', bash]) or {
		println('linux e2e failed: ${err}')
		return
	}
	println(res.output)
}
