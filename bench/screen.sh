# What screen_test.sh and original_test.sh share: a screen in a tmux of its own, and checks on it. To be
# read in by a script that has set W, its own directory, and FAILED and PASSED.
T() { tmux -S "$W/tmux" "$@"; }
screen() { T capture-pane -p -t o; }
keys() { T send-keys -t o "$@"; }
sees() { for _ in $(seq 100); do screen | grep -qF -- "$1" && return 0; sleep .05; done; return 1; }
check() { local name=$1; shift; if "$@"; then PASSED=$((PASSED+1)); echo "ok   $name"; else FAILED=$((FAILED+1)); echo "FAIL $name"; screen | sed 's/^/     /' | grep -v '^ *$'; cat "$W/err"; [ $FAILED -lt 3 ] || { echo "too many failures, stopping"; exit 1; }; fi; }
# A text in one of the boxes at the top right, which can go on in the next row and wait for the one before it.
told() { for _ in $(seq 300); do screen | sed -n 's/.*┃  \(.*[^ ]\) *┃ *$/\1/p' | sed 's/   *x$//' | tr '\n' ' ' | tr -s ' ' | grep -qF -- "$1" && return 0; sleep .05; done; return 1; }
not() { ! "$@"; }
ended() { for _ in $(seq 60); do kill -0 "$1" 2>/dev/null || return 0; sleep .05; done; return 1; }
# The long commands of a run sleep for 71.$$ seconds or so. That is how it tells its own from those of
# another run, and from any other sleep on this computer. These two take the last digits of the
# seconds, so 12 stands for "sleep 71" and "sleep 72".
begun() { for _ in $(seq 100); do [ "$(pgrep -f "^sleep 7[$1]\.$$\$" | wc -l)" -eq ${#1} ] && return 0; sleep .05; done; return 1; }
# Neither the sleeps nor the shell that was given them.
gone() { for _ in $(seq 60); do pgrep -f "sleep 7[$1]\.$$([^0-9]|\$)" >/dev/null || return 0; sleep .05; done; return 1; }
appears() { for _ in $(seq 100); do [ -e "$1" ] && return 0; sleep .05; done; return 1; }
