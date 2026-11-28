#!/bin/bash
set -u
cd /mnt/c/Users/MR/Projects/tkpane
mkdir -p /tmp/tkpane-v
export TMPDIR=/tmp/tkpane-v
export VJOBS=1
~/v/v -memory-limit 1G build -o /tmp/tkpane . || exit 1
printf 'echo TKPTY_OK\r\002echo TKPTY_PANE2\r\021' > /tmp/tkpane-input
timeout 10 script -q -c /tmp/tkpane /dev/null < /tmp/tkpane-input > /tmp/tkpane-run.out 2>&1
code=$?
echo "run_code=$code"
wc -c /tmp/tkpane-run.out
echo "matches=$(grep -a -o TKPTY_OK /tmp/tkpane-run.out | wc -l)"
echo "pane2=$(grep -a -o TKPTY_PANE2 /tmp/tkpane-run.out | wc -l)"
tail -c 500 /tmp/tkpane-run.out | xxd | tail -8
