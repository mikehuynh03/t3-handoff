#!/bin/bash
# Tests for pause-goal.sh. Prints PASS or FAIL per case and exits 1 on any failure.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
FAILS=0
check() { if [ "$2" = 0 ]; then echo "PASS $1"; else echo "FAIL $1: ${3:-}"; FAILS=$((FAILS+1)); fi; }
SID=5ab8d618-b693-4ceb-83d8-4e03cdd8224e
MARK="$W/home/moved/$SID"
T="$W/thread.jsonl"
hook() { T3_HANDOFF_HOME="$W/home" CLAUDE_CODE_ENTRYPOINT="${ENTRY-t3-code}" bash "$ROOT/hooks/pause-goal.sh" 2>&1; }
stop() { jq -nc --arg s "${1-$SID}" --arg t "$T" '{hook_event_name:"Stop",session_id:$s,transcript_path:$t}' | hook; }
say() { jq -nc --arg s "$SID" --arg t "$T" --arg p "$1" '{hook_event_name:"UserPromptSubmit",session_id:$s,transcript_path:$t,prompt:$p}' | hook; }
goal() { printf '{"type":"attachment","attachment":{"type":"goal_status","met":%s,"condition":"build it"}}\n' "$1" >> "$T"; }
moved() { mkdir -p "$W/home/moved" && touch "$MARK"; }
paused() { [ "$(printf '%s' "$1" | jq -r .continue 2>/dev/null)" = false ]; }

bash -n "$ROOT/hooks/pause-goal.sh"; check syntax $?

: > "$T"; goal false
out=$(stop); rc=$?
[ $rc = 0 ] && [ -z "$out" ] && [ ! -e "$W/home" ]; check goal_runs_before_a_handoff $? "$rc $out"
moved
out=$(stop); paused "$out"; check goal_pauses_after_a_handoff $? "$out"
out=$(stop); paused "$out"; check goal_stays_paused $? "$out"
out=$(stop another-thread); [ -z "$out" ]; check other_threads_keep_their_goal $? "$out"
out=$(ENTRY=cli stop); [ -z "$out" ]; check silent_outside_t3_code $? "$out"

goal true
out=$(stop); [ -z "$out" ]; check silent_when_the_goal_is_over $? "$out"
echo '{"type":"user","message":{"content":"quoted: {\"type\":\"goal_status\",\"met\":false}"}}' >> "$T"
out=$(stop); [ -z "$out" ]; check quoted_goal_is_not_a_goal $? "$out"
echo '{"type":"progress","data":{"message":{"type":"attachment","attachment":{"type":"goal_status","met":false}}}}' >> "$T"
out=$(stop); [ -z "$out" ]; check nested_goal_is_not_a_goal $? "$out"
printf '{"type":"attachment","attachment":{"type":"goal_status","met":false' >> "$T"
out=$(stop); [ -z "$out" ]; check cut_off_line_is_not_a_goal $? "$out"
: > "$T"; goal '"false"'
out=$(stop); [ -z "$out" ]; check only_a_real_false_pauses $? "$out"
: > "$T"; goal false
echo '{"type":"assistant","message":{"content":[{"type":"tool_use","input":{"type":"goal_status","met":true}}]}}' >> "$T"
out=$(stop); paused "$out"; check nested_goal_ends_no_goal $? "$out"
echo '{"type":"user"}' > "$T"
out=$(stop); rc=$?; [ $rc = 0 ] && [ -z "$out" ]; check silent_without_a_goal $? "$rc $out"

: > "$T"; goal false
out=$(say 'is it done? see /goal'); [ -z "$out" ] && paused "$(stop)"; check a_message_keeps_it_paused $? "$out"
out=$(say '/goal finish the docs here'); [ -z "$out" ] && [ -z "$(stop)" ]; check a_new_goal_runs_here $? "$out"

moved
for event in SessionStart ''; do
  out=$(jq -nc --arg e "$event" --arg s "$SID" --arg t "$T" '{hook_event_name:$e,session_id:$s,transcript_path:$t}' | hook); [ -z "$out" ]; check "only_on_stop_[$event]" $? "$out"
done
rm "$T"; mkfifo "$T"
stop > "$W/pipe" & P=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 $P 2>/dev/null || break; sleep 0.1; done
! kill -0 $P 2>/dev/null; rc=$?; check never_waits_on_a_pipe $rc
[ $rc = 0 ] || : > "$T"
wait $P
rm "$T"
out=$(stop); rc=$?; [ $rc = 0 ] && [ -z "$out" ]; check missing_transcript $? "$rc $out"
for bad in '' 'not json' '{}' '{"hook_event_name":"Stop","session_id":"../x"}'; do
  out=$(printf '%s' "$bad" | hook); rc=$?; [ $rc = 0 ] && [ -z "$out" ]; check "fails_open_[$bad]" $? "$rc $out"
done

jq -e '[.hooks.Stop, .hooks.UserPromptSubmit | tostring | contains("pause-goal.sh")] | all' "$ROOT/hooks/hooks.json" >/dev/null; check hook_is_registered $?
# The skill's own command must leave the mark where the hook looks for it.
cmd=$(grep -F 'CLAUDE_CODE_SESSION_ID' "$ROOT/skills/handoff/SKILL.md" | head -1)
rm -rf "$W/home"; mkdir "$W/user"
[ -n "$cmd" ] && HOME="$W/user" CLAUDE_CODE_SESSION_ID=$SID bash -c "$cmd" && [ -e "$W/user/.t3-handoffs/moved/$SID" ]; check skill_marks_the_thread $? "$cmd"

CLAUDE_CODE_SESSION_ID= HOME="$W/user" bash -c "$cmd" 2>/dev/null; [ $? != 0 ]; check skill_fails_without_a_session $?
HOME="$W/user" T3_HANDOFF_HOME="$W/home" CLAUDE_CODE_SESSION_ID=$SID bash -c "$cmd" && [ -e "$MARK" ]; check skill_and_hook_use_the_same_folder $?

[ "$FAILS" = 0 ]
