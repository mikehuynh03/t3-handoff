#!/bin/bash
# Tests for context-reminder.sh. Prints PASS or FAIL per case and exits 1 on any failure.
HOOK="$(cd "$(dirname "$0")/.." && pwd)/hooks/context-reminder.sh"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
FAILS=0
check() { if [ "$2" = 0 ]; then echo "PASS $1"; else echo "FAIL $1: ${3:-}"; FAILS=$((FAILS+1)); fi; }

usage() { printf '{"type":"assistant","message":{"usage":{"input_tokens":1,"cache_creation_input_tokens":9999,"cache_read_input_tokens":%d,"output_tokens":5}}}\n' "$(($1-10000))"; }
line() { usage 20000; usage "$1"; }
run() { # name [extra json]; reads $W/name.jsonl; START, LENGTH, ENTRY, THREAD and WINDOW override the defaults
  mkdir -p "$W/home"; printf '{"start":"%s","length":"%s","model":"match"}' "${START-auto}" "${LENGTH-normal}" > "$W/home/settings.json"
  [ -z "${JSON-}" ] || printf '%s' "$JSON" > "$W/home/settings.json"
  [ -z "${NOSETUP-}" ] || rm "$W/home/settings.json"
  printf '{"session_id":"%s","transcript_path":"%s","context_window":{"context_window_size":%s}%s}' "$1" "$W/$1.jsonl" "${WINDOW-1000000}" "${2:-}" |
    CLAUDE_CODE_ENTRYPOINT="${ENTRY-t3-code}" T3CODE_THREAD_ID="${THREAD-3f48da29-70d2-4474-9253-5e063d58e8bf}" T3_HANDOFF_HOME="$W/home" T3_HANDOFF_STATE_DIR="${STATE-$W/state}" bash "$HOOK"
}
says() { echo "$1" | jq -er .hookSpecificOutput.additionalContext 2>/dev/null | grep -q "$2"; }

# A hook that fails to parse exits 2, which would block tool calls.
bash -n "$HOOK"; check syntax $?

line 250000 > "$W/below.jsonl"; out=$(run below); rc=$?
[ -z "$out" ] && [ $rc = 0 ]; check below_limit_is_silent $? "$out"

# Below the limit, only settings, hook input and the latest usage need parsing.
(
  jq() { echo call >> "$T3_HANDOFF_HOME/calls"; command jq "$@"; }
  export -f jq
  run below >/dev/null
)
n=$(grep -c call "$W/home/calls"); [ "$n" = 3 ]; check below_limit_three_jq_calls $? "$n"

out=$(
  unset TMPDIR
  rmdir() { echo "$1"; }
  export -f rmdir
  STATE= run below
)
[ "$out" = "/tmp/t3-handoff-$UID/below.first" ]; check per_user_tmp_fallback $? "$out"

usage 460000 > "$W/fresh.jsonl"; out=$(run fresh)
[ -z "$out" ] && [ ! -e "$W/state/fresh.second" ]; check no_reminder_at_start $? "$out"
{
  echo '{"type":"user","message":{"usage":{"input_tokens":10000}}}'
  echo '{"type":"assistant","message":{}}'
  usage 420000
  usage 469999
} > "$W/growth.jsonl"
out=$(run growth); [ -z "$out" ]; check waits_for_50K_growth $? "$out"
usage 470000 >> "$W/growth.jsonl"; out=$(run growth)
says "$out" 'Finish and check'; check first_at_50K_growth $? "$out"
usage 494999 >> "$W/growth.jsonl"; out=$(run growth)
[ -z "$out" ]; check waits_for_75K_growth $? "$out"
usage 495000 >> "$W/growth.jsonl"; out=$(run growth)
says "$out" 'next safe point'; check second_at_75K_growth $? "$out"
usage 460000 >> "$W/growth.jsonl"; run growth >/dev/null
[ ! -e "$W/state/growth.first" ] && [ ! -e "$W/state/growth.second" ]; check clears_below_raised_limit $?

line 310000 > "$W/once.jsonl"; out=$(run once)
says "$out" 'at 310K' && says "$out" 't3-handoff:handoff' && says "$out" 'said not to hand off'; check first_reminder $? "$out"
line 320000 > "$W/once.jsonl"; out=$(run once); [ -z "$out" ]; check first_shows_once $? "$out"
line 460000 > "$W/once.jsonl"; out=$(run once); says "$out" 'next safe point'; check second_reminder $? "$out"
out=$(run once); [ -z "$out" ]; check second_shows_once $? "$out"

line 470000 > "$W/jump.jsonl"; out=$(run jump); says "$out" 'next safe point'; check jump_shows_second $? "$out"
line 310000 > "$W/jump.jsonl"; out=$(run jump); [ -z "$out" ]; check jump_skips_first $? "$out"

line 310000 > "$W/race.jsonl"
for i in 1 2 3 4; do run race > "$W/race.$i" & done; wait
n=$(cat "$W"/race.[1-4] | grep -c 'at 310K'); [ "$n" = 1 ]; check parallel_calls_show_one $? "$n"

line 400000 > "$W/outside.jsonl"
for e in cli claude-vscode ''; do out=$(ENTRY=$e run outside); [ -z "$out" ]; check "silent_outside_t3_[$e]" $? "$out"; done
[ ! -e "$W/state/outside.first" ]; check no_state_outside_t3 $?

line 90000 > "$W/custom.jsonl"; out=$(LENGTH=80000 run custom); says "$out" 'at 90K'; check custom_limit $? "$out"
line 121000 > "$W/custom.jsonl"; out=$(LENGTH=80000 run custom); says "$out" 'next safe point'; check custom_second_limit $? "$out"
line 250000 > "$W/badopt.jsonl"; out=$(LENGTH=lots run badopt); [ -z "$out" ]; check bad_limit_uses_default $? "$out"
for length in 080000 49999 10000000; do
  line 250000 > "$W/limit$length.jsonl"; out=$(LENGTH=$length run "limit$length" 2>&1)
  [ -z "$out" ]; check "bad_length_silent_[$length]" $? "$out"
  line 310000 > "$W/limit$length.jsonl"; out=$(LENGTH=$length run "limit$length" 2>&1)
  says "$out" 'Finish and check'; check "bad_length_uses_normal_[$length]" $? "$out"
done

line 119000 > "$W/small.jsonl"; out=$(WINDOW=200000 run small); [ -z "$out" ]; check small_window_below $? "$out"
line 121000 > "$W/small.jsonl"; out=$(WINDOW=200000 run small); says "$out" 'at 121K'; check small_window_first $? "$out"
line 151000 > "$W/small.jsonl"; out=$(WINDOW=200000 run small); says "$out" 'next safe point'; check small_window_second $? "$out"
line 310000 > "$W/nowin.jsonl"; out=$(WINDOW=null run nowin); says "$out" 'at 310K'; check unknown_window_uses_300K $? "$out"

line 151000 > "$W/early.jsonl"; out=$(LENGTH=early run early); says "$out" 'at 151K'; check early_first $? "$out"
line 226000 > "$W/early.jsonl"; out=$(LENGTH=early run early); says "$out" 'next safe point'; check early_second $? "$out"
line 81000 > "$W/earlysmall.jsonl"; out=$(WINDOW=200000 LENGTH=early run earlysmall); says "$out" 'at 81K'; check early_small_window $? "$out"
line 440000 > "$W/late.jsonl"; out=$(LENGTH=late run late); [ -z "$out" ]; check late_below $? "$out"
line 451000 > "$W/late.jsonl"; out=$(LENGTH=late run late); says "$out" 'at 451K'; check late_first $? "$out"
line 151000 > "$W/latesmall.jsonl"; out=$(WINDOW=200000 LENGTH=late run latesmall); says "$out" 'at 151K'; check late_small_window $? "$out"

line 151000 > "$W/ownsmall.jsonl"; out=$(WINDOW=200000 LENGTH=300000 run ownsmall); says "$out" 'at 151K'; check own_number_above_small_window $? "$out"

for c in 310000 460000 40000; do line $c > "$W/compact.jsonl"; run compact >/dev/null; done
line 310000 > "$W/compact.jsonl"; out=$(run compact); says "$out" 'at 310K'; check speaks_again_after_compaction $? "$out"

line 310000 > "$W/ask.jsonl"; out=$(START=ask run ask)
says "$out" 'AskUserQuestion' && says "$out" 'Stay here'; check ask_mode_asks $? "$out"
line 460000 > "$W/ask.jsonl"; out=$(START=ask run ask); says "$out" 'AskUserQuestion' && says "$out" 'next safe point'; check ask_mode_second $? "$out"
line 310000 > "$W/auto.jsonl"; out=$(run auto); ! says "$out" 'AskUserQuestion' && says "$out" 'start by itself'; check auto_mode_does_not_ask $? "$out"
line 460000 > "$W/manual.jsonl"; out=$(START=manual run manual); [ -z "$out" ]; check manual_mode_is_silent $? "$out"
line 460000 > "$W/nosetup.jsonl"; out=$(NOSETUP=1 run nosetup); [ -z "$out" ]; check silent_before_setup $? "$out"
[ ! -e "$W/state/nosetup.second" ]; check no_state_before_setup $?
line 310000 > "$W/invalid.jsonl"
for json in '{}' '{"start":"never"}' '{"start":"ask"} {}'; do
  out=$(JSON=$json run invalid 2>&1); rc=$?
  [ $rc = 0 ] && [ -z "$out" ] && [ ! -e "$W/state/invalid.first" ]; check "invalid_setup_[$json]" $? "$out"
done
line 310000 > "$W/default.jsonl"; out=$(JSON='{"start":"auto"}' run default)
says "$out" 'Finish and check'; check missing_length_uses_normal $? "$out"

line 350000 > "$W/sub.jsonl"; out=$(run sub ',"agent_id":"a1"'); [ -z "$out" ]; check subagent_is_silent $? "$out"
line 350000 > "$W/nested.jsonl"; out=$(run nested ',"tool_response":{"agent_id":"a1"}')
says "$out" 'at 350K'; check nested_agent_id_allows_reminder $? "$out"
line 460000 > "$W/helper.jsonl"; out=$(THREAD='thread:delegated-task:command%3Amcp%3Aa1' run helper)
[ -z "$out" ] && [ ! -e "$W/state/helper.first" ]; check helper_thread_is_silent $? "$out"
out=$(THREAD='mcp:launch:a1' run helper); says "$out" 'at 460K'; check handed_off_thread_is_reminded $? "$out"
{ line 250000; echo '{"type":"user","message":{"content":[{"type":"tool_result","usage":{"input_tokens":900000}}]}}'; } > "$W/task.jsonl"
out=$(run task); [ -z "$out" ]; check ignores_subagent_usage $? "$out"

out=$(run missing); rc=$?; [ -z "$out" ] && [ $rc = 0 ]; check missing_transcript $? "$out"
printf '{"type":"assistant","message":{"usage":{"input_tokens":1,"cac' > "$W/bad.jsonl"
out=$(run bad); rc=$?; [ -z "$out" ] && [ $rc = 0 ]; check broken_transcript $? "$out"

for c in 551000 640000 874000; do line $c > "$W/once.jsonl"; says "$(run once)" 'next safe point' && printf 1 || printf 0; done > "$W/repeats"
[ "$(cat "$W/repeats")" = 101 ]; check repeats_every_100K $? "551/640/874 -> $(cat "$W/repeats")"

ask() { run "$1" ",$(jq -nc --arg p "$2" '{hook_event_name:"UserPromptSubmit",prompt:$p}' | sed 's/^{//; s/}$//')"; }
line 310000 > "$W/msg.jsonl"
out=$(ask msg 'now fix the login page'); [ -z "$out" ]; check message_waits_for_first_reminder $? "$out"
run msg >/dev/null; out=$(ask msg 'now fix the login page')
says "$out" 'at 310K' && says "$out" 'substantial new work' && says "$out" 'Finish and check' && says "$out" 'start by itself'; check message_reminder $? "$out"
[ "$(echo "$out" | jq -r .hookSpecificOutput.hookEventName)" = UserPromptSubmit ]; check message_event_name $? "$out"
out=$(ask msg 'and the sidebar'); says "$out" 'at 310K'; check message_every_time $? "$out"
out=$(START=ask ask msg 'and the sidebar'); says "$out" 'AskUserQuestion' && says "$out" "chose 'Stay here'"; check message_ask_mode $? "$out"
out=$(START=manual ask msg 'and the sidebar'); [ -z "$out" ]; check message_manual_is_silent $? "$out"
out=$(ENTRY=cli ask msg 'and the sidebar'); [ -z "$out" ]; check message_silent_outside_t3 $? "$out"
for p in '/goal polish the site' '/private/tmp/a.csv import this' '<pasted_content id="1">fix</pasted_content id="1">'; do
  out=$(ask msg "$p"); says "$out" 'at 310K'; check "message_counts_[$p]" $? "$out"
done
for p in '/compact' '/t3-handoff:handoff build a/b' '<task-notification> <task-id>b1</task-id>' $'\n <task-notification> x'; do
  out=$(ask msg "$p"); [ -z "$out" ]; check "message_ignored_[$p]" $? "$out"
done
out=$(run msg ',"hook_event_name":"UserPromptSubmit","prompt":"x","agent_id":"a1"'); [ -z "$out" ]; check message_subagent_is_silent $? "$out"
line 460000 > "$W/msg.jsonl"; out=$(run msg); says "$out" 'next safe point'; check message_keeps_second_reminder $? "$out"
# Right after Claude Code shortened the thread, the last usage is still the old one.
echo '{"type":"system","subtype":"compact_boundary"}' >> "$W/msg.jsonl"
out=$(ask msg 'do it'); [ -z "$out" ]; check message_silent_after_compaction $? "$out"
usage 60000 >> "$W/msg.jsonl"; out=$(ask msg 'do it'); [ -z "$out" ]; check message_silent_when_short_again $? "$out"

# The hook input for a message has no window size, so the limit has to come from the reminder before it.
line 125000 > "$W/msgsmall.jsonl"; WINDOW=200000 run msgsmall >/dev/null
out=$(WINDOW=null ask msgsmall 'do it'); says "$out" 'at 125K'; check message_small_window $? "$out"

n=0; line 310000 > "$W/done1.jsonl"; line 460000 > "$W/done2.jsonl"
for out in "$(run done1)" "$(ask done1 x)" "$(run done2)"; do says "$out" 'already moved to a new thread'; [ $? = 0 ] && n=$((n+1)); done
[ $n = 3 ]; check never_hands_off_twice $? "$n of 3"

{ line 310000; echo '{"type":"progress","data":{"message":{"type":"assistant","message":{"usage":{"input_tokens":5}}}}}'; } > "$W/progress.jsonl"
out=$(run progress); says "$out" 'at 310K'; check ignores_nested_answers $? "$out"
jq -e '.hooks | (.UserPromptSubmit[0].hooks[0].command == .PostToolUse[0].hooks[0].command)' "$(dirname "$HOOK")/hooks.json" >/dev/null; check hook_is_registered $?

n=$(for f in done1 done2; do rm -rf "$W/state"; run $f; ask $f x; done | jq -r .hookSpecificOutput.additionalContext | grep -c 'already moved to a new thread.*started for work beside it')
[ "$n" = 4 ]; check parallel_thread_does_not_stop_this_one $? "$n of 4"

# A goal set after the handoff asks for work here, so the rule about a moved thread must not stop it.
rm -rf "$W/state"; run done1 >/dev/null; out=$(ask done1 '/goal finish the docs')
says "$out" "already moved to a new thread, and the user hasn't set a new ./goal. here since, start no more work"; check new_goal_in_a_moved_thread $? "$out"

# A message or a background report brings a thread that handed off back to the list.
rm -rf "$W/state"; on='{"start":"auto","tracking":"on"}'
n=0; for out in "$(JSON=$on run done1)" "$(JSON=$on ask done1 x)" "$(JSON=$on run done2)"; do says "$out" 'moved to a new thread.*settle this thread again'; [ $? = 0 ] && n=$((n+1)); done
[ $n = 3 ]; check moved_thread_settles_again $? "$n of 3"
rm -rf "$W/state"; out=$(run done1); says "$out" 'moved to a new thread' && ! says "$out" 'settle'; check no_settling_without_tracking $? "$out"

# Before 0.2.2 the first reminder left only its marker.
mkdir -p "$W/state/older.first"; line 320000 > "$W/older.jsonl"
out=$(run older); [ -z "$out" ]; check older_marker_still_counts $? "$out"
out=$(ask older 'do it'); says "$out" 'at 320K'; check message_after_an_update $? "$out"

line 310000 > "$W/changed.jsonl"; run changed >/dev/null
out=$(LENGTH=late ask changed 'do it'); [ -z "$out" ]; check message_follows_a_changed_limit $? "$out"
{ usage 420000; usage 471000; } > "$W/grown.jsonl"; run grown >/dev/null
out=$(ask grown 'do it'); says "$out" 'at 471K'; check message_keeps_the_growth_rule $? "$out"

# A failed request is logged as an answer with no usage.
line 310000 > "$W/error.jsonl"; run error >/dev/null
echo '{"type":"assistant","message":{"model":"<synthetic>","usage":{"input_tokens":0,"output_tokens":0}}}' >> "$W/error.jsonl"
out=$(ask error 'do it'); says "$out" 'at 310K'; check message_after_a_failed_request $? "$out"
run error >/dev/null; [ -e "$W/state/error.first" ]; check failed_request_clears_nothing $?

exit $((FAILS>0))
