#!/bin/bash
# suspend_test.sh OCB: Ctrl+Z gives the terminal back to the shell, and fg goes on where it was. In a
# temporary home, without a provider.
B=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1"); FAILED=0; W=$(cd "$(mktemp -d /tmp/ocb-away.XXXX)" && pwd -P); S=away$$; mkdir "$W/home" "$W/p"
T() { tmux -L $S "$@"; }; trap 'T kill-server 2>/dev/null; rm -rf "$W"' EXIT
T -f /dev/null new-session -d -s a -x 100 -y 30 -c "$W/p" "exec env -i TERM=xterm-256color COLORTERM=truecolor HOME='$W/home' PATH=/usr/bin:/bin PS1='shell> ' OCB_TEST_PROVIDER_URL=http://127.0.0.1:9/v1 /bin/bash --norc -i"
see() { for _ in $(seq 50); do T capture-pane -p -t a | grep -q "$1" && { echo "ok   $2"; return; }; sleep .1; done; echo "FAIL $2"; FAILED=$((FAILED + 1)); T capture-pane -p -t a; }
sleep .3; T send-keys -t a "$B" Enter; see 'Ask anything\|Connect an integration' "it starts"
T send-keys -t a Escape; sleep .3; T send-keys -t a -l "typed before"; see "typed before" "text"
T send-keys -t a C-z; see 'Stopped' "Ctrl+Z gives the shell back"
T send-keys -t a "echo in-between" Enter; see '^in-between' "the shell works"
T send-keys -t a fg Enter; see "typed before" "fg brings it back with what was typed"
T send-keys -t a -l " and after"; see "typed before and after" "it goes on"
T send-keys -t a C-c; sleep .2; T send-keys -t a C-c; see 'shell>' "and ends"; sleep .3; T send-keys -t a 'jobs; echo "left: $?"' Enter; see 'left: 0' "nothing is left"
echo "failed=$FAILED"; [ $FAILED = 0 ]
