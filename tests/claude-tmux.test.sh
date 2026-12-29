#!/usr/bin/env bash
# Testy claude-tmux na odizolowanym serwerze tmux i atrapie `claude`.
script="$(cd "$(dirname "$0")/.." && pwd)/.local/bin/claude-tmux"
export TMUX_TMPDIR=$(mktemp -d) HOME=$(mktemp -d) SHELL=/bin/bash CLAUDE_CODE_ENTRYPOINT=cli
unset TMUX
stubs=$(mktemp -d)
trap 'tmux kill-server 2>/dev/null; rm -rf "$TMUX_TMPDIR" "$HOME" "$stubs"' EXIT
printf '#!/bin/sh\necho "$TMUX_PANE $*" >>"$HOME/claude.log"\nexec sleep 60\n' >"$stubs/claude"
chmod +x "$stubs/claude"
export PATH="$stubs:$PATH"

records="$HOME/.claude/tmux-sessions"
work="$HOME/work"; mkdir -p "$work"; : >"$work/t.jsonl"
passed=0; failed=0

check() { # nazwa, oczekiwane, faktyczne
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   - $1"
  else failed=$((failed + 1)); echo "FAIL - $1: oczekiwano [$2], jest [$3]"; fi
}
wait_for_shells() { # czeka az kazdy pane ma powloke
  for _ in $(seq 50); do
    tmux list-panes -a -F '#{pane_current_command}' | grep -qvx bash || return 0
    sleep 0.1
  done
}
stop_server() { tmux kill-server 2>/dev/null; while tmux ls >/dev/null 2>&1; do sleep 0.05; done; sleep 0.2; }
restart() { stop_server; layout; }
layout() { # sesja main: okno 1 z dwoma panelami, okno 2
  printf "set -g base-index 1\nset -g pane-base-index 0\n" >"$TMUX_TMPDIR/conf"
  tmux -f "$TMUX_TMPDIR/conf" new-session -d -s main -x 200 -y 50 -c "$work"
  tmux split-window -t main:1 -c "$work"
  tmux new-window -t main:2 -c "$work"
  wait_for_shells
}
reset() { stop_server; rm -rf "$records" "$HOME/claude.log"; layout; }
event() { # zdarzenie, id, [powod], [pane]
  printf '{"hook_event_name":"%s","session_id":"%s","reason":"%s","cwd":"%s","transcript_path":"%s"}' \
    "$1" "$2" "$3" "$work" "$work/t.jsonl" | TMUX_PANE=${4:-} "$script" track
}
pane_id() { tmux display-message -p -t "$1" '#{pane_id}'; }
windows() { tmux list-windows -a | wc -l; }
sent() { sleep 1; cat "$HOME/claude.log" 2>/dev/null; }

reset
event SessionStart abc "" "$(pane_id main:1.1)"
check "track: 5 linii" 5 "$(wc -l <"$records/abc")"
check "track: pozycja" main:1.1 "$(sed -n 5p "$records/abc")"

tmux swap-pane -s main:1.0 -t main:1.1
"$script" save
check "save: pozycja po swap-pane" main:1.0 "$(sed -n 5p "$records/abc")"
tmux move-window -s main:1 -t main:5
"$script" save
check "save: pozycja po move-window" main:5.0 "$(sed -n 5p "$records/abc")"

reset
event SessionStart abc "" "$(pane_id main:2.0)"
event SessionStart live "" "$(pane_id main:1.0)"
"$script" save
restart
"$script" restore >/dev/null
check "restore: wyslane do panelu" "$(pane_id main:2.0) --resume abc" "$(sent | grep abc)"
check "restore: brak nowych okien" 2 "$(windows)"

reset
event SessionStart live "" "$(pane_id main:1.0)"
"$script" save
"$script" restore >/dev/null
check "restore: zywy rekord pominiety" 0 "$(sent | grep -c live)"

reset
event SessionStart abc "" "$(pane_id main:2.0)"
printf '%s\n' "$work" "$work/t.jsonl" main "9-9%99" main:7.0 >"$records/abc"
"$script" restore >/dev/null
check "fallback: nowe okno gdy brak pozycji" 3 "$(windows)"

reset
event SessionStart one "" "$(pane_id main:2.0)"
event SessionStart two "" "$(pane_id main:2.0)"
"$script" save
restart
"$script" restore >/dev/null
check "dwa rekordy, jedna pozycja: jedno wyslanie do panelu" 1 "$(sent | grep -c "$(pane_id main:2.0) ")"
check "dwa rekordy, jedna pozycja: drugi w nowym oknie" 3 "$(windows)"

reset
mkdir -p "$records"
printf '%s\n' "$work" "$work/t.jsonl" main "9-9%99" >"$records/old"
"$script" restore >/dev/null
check "stary rekord (4 linie): nowe okno" 3 "$(windows)"

reset
mkdir -p "$records"
printf '%s\n' "$work" "$work/t.jsonl" main "9-9%99" main:2.0 >"$records/abc.tmp"
"$script" restore >/dev/null
check "plik .tmp: nie wznawiany" 0 "$(sent | grep -c abc)"
check "plik .tmp: nie listowany" 0 "$("$script" list | grep -c abc)"

reset
event SessionStart abc "" "$(pane_id main:2.0)"
event SessionEnd abc other
check "SessionEnd other: rekord zostaje" yes "$([ -f "$records/abc" ] && echo yes || echo no)"
event SessionEnd abc prompt_input_exit
check "SessionEnd prompt_input_exit: rekord usuniety" no "$([ -f "$records/abc" ] && echo yes || echo no)"

reset
grep '^set -g @resurrect-hook-post-' "$(dirname "$script")/../../.tmux.conf" | tr -d '\r' >"$TMUX_TMPDIR/hooks.conf"
tmux source-file "$TMUX_TMPDIR/hooks.conf"
for hook in post-save-all post-restore-all; do # resurrect robi eval "$hook $args" na wartosci z show-option
  eval "set -- $(tmux show-option -gqv "@resurrect-hook-$hook")"
  check "hook $hook: polecenie po eval" "$HOME/.local/bin/claude-tmux" "$1"
done

echo "zaliczone: $passed, niezaliczone: $failed"
[ "$failed" -eq 0 ]
