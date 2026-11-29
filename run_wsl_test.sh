#!/bin/bash
set -u
cd /mnt/c/Users/MR/Projects/tkpane
work=/tmp/tkpane-wsl-test
rm -rf "$work"
mkdir -p "$work"
export TMPDIR="$work"
export VJOBS=1
~/v/v -memory-limit 1G build -o "$work/tkpane" . || exit 1

# Feed input only after the app has entered raw mode. Sending it earlier makes
# the outer PTY echo the keystrokes, which looks like child output but is not.
# The FIFO keeps the writer open across the delays.
fifo="$work/input"
mkfifo "$fifo"
(
  sleep 2
  printf 'echo $((40000+111))\r'
  sleep 1
  printf '\002'
  sleep 1
  printf 'echo $((50000+222))\r'
  sleep 1
  printf '\021'
  sleep 2
) > "$fifo" &

# Disable echo on the outer PTY so only child-shell output is captured.
timeout 15 script -q -c 'stty -echo -ixon; exec /tmp/tkpane-wsl-test/tkpane' \
  /dev/null < "$fifo" > "$work/run.out" 2>&1
code=$?

echo "run_code=$code"
echo "command_output=$(grep -a -F -c 40111 "$work/run.out")"
echo "split_visible=$(grep -a -F -c 'pane 2' "$work/run.out")"

if [ "$code" -eq 0 ] && grep -a -q -F 40111 "$work/run.out" && grep -a -q -F 'pane 2' "$work/run.out"; then
  echo PASS
else
  tail -c 500 "$work/run.out" | cat -v
  echo FAIL
  exit 1
fi
