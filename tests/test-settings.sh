#!/bin/bash
# Tests for settings.sh and setup-prompt.sh. Prints PASS or FAIL per case and exits 1 on any failure.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
FAILS=0
check() { if [ "$2" = 0 ]; then echo "PASS $1"; else echo "FAIL $1: ${3:-}"; FAILS=$((FAILS+1)); fi; }
S() { T3_HANDOFF_HOME="$W/$H" CLAUDE_CODE_ENTRYPOINT="${ENTRY-t3-code}" bash "$ROOT/scripts/settings.sh" "$@" 2>&1; }
value() { jq -r ".$1" "$W/$H/settings.json" 2>/dev/null; }

bash -n "$ROOT/scripts/settings.sh" && bash -n "$ROOT/hooks/setup-prompt.sh"; check syntax $?

H=new; out=$(S show); rc=$?
[ $rc = 3 ] && [ ! -e "$W/new" ]; check show_before_setup_exits_3 $? "$rc $out"
out=$(S set start=auto); rc=$?
[ $rc = 0 ] && [ "$(value start) $(value length) $(value model)" = "auto normal match" ]; check set_fills_in_defaults $? "$out"
out=$(S set length=early model=same)
[ "$(value start) $(value length) $(value model)" = "auto early same" ]; check set_keeps_the_others $? "$out"
out=$(S show); rc=$?
[ $rc = 0 ] && echo "$out" | grep -q 'by itself' && echo "$out" | grep -q '150K' && echo "$out" | grep -q 'same model'; check show_in_plain_words $? "$out"
out=$(S set length=200000 model=opus)
[ "$(value length) $(value model)" = "200000 opus" ] && echo "$out" | grep -q '200K tokens (at most 150K' && echo "$out" | grep -q 'opus'; check own_number_and_model $? "$out"
before=$(cat "$W/new/settings.json")
for bad in start=never length=soon length=49999 length=0999999 length=10000000 'model=a b' colour=red start tracking=maybe tracking=; do
  out=$(S set "$bad"); rc=$?; [ $rc = 2 ] && [ "$(cat "$W/new/settings.json")" = "$before" ]; check "refuses_[$bad]" $? "$rc $out"
done
H=broken; mkdir "$W/broken"; echo '{"start":' > "$W/broken/settings.json"
S show >/dev/null; [ $? = 3 ]; check broken_file_counts_as_not_set_up $?
S set start=ask >/dev/null; [ "$(value start) $(value length)" = "ask normal" ]; check set_repairs_broken_file $?

for json in '{}' '[]' '{"start":"never"}' '{"start":null}' '{"start":"ask"} {}'; do
  echo "$json" > "$W/$H/settings.json"
  S show >/dev/null; [ $? = 3 ]; check "invalid_setup_[$json]" $?
done
echo '{"length":"early","model":"opus"}' > "$W/$H/settings.json"
S set start=manual >/dev/null
[ "$(value start) $(value length) $(value model)" = "manual early opus" ]; check repair_start_keeps_other_choices $?
for length in '"080000"' '"49999"' '"10000000"' '[]' '""'; do
  echo '{"start":"auto","length":'"$length"',"model":"bad name"}' > "$W/$H/settings.json"
  out=$(S show); rc=$?
  [ $rc = 0 ] && echo "$out" | grep -q '300K tokens' && echo "$out" | grep -q 'matched to the size'; check "defaults_[$length]" $? "$out"
done
echo '{"start":"ask","model":123}' > "$W/$H/settings.json"
S set start=manual >/dev/null
[ "$(value length) $(value model)" = "normal match" ]; check set_keeps_valid_defaults $?
for length in 50000 9999999; do
  S set length=$length >/dev/null && S show | grep -q "Long means: $((length / 1000))K"; check "valid_length_[$length]" $?
done

OFF='Session tracking: off. Old threads stay on the list until you settle them'
ON='Session tracking: on. The old thread settles as soon as the next one has started'
# The line after "Starting a new thread".
second() { printf '%s\n' "$1" | sed -n 2p; }

H=tracked; out=$(S set start=auto)
[ "$(value tracking)" = off ] && [ "$(second "$out")" = "$OFF" ]; check tracking_defaults_to_off $? "$out"
S set length=late model=same >/dev/null
out=$(S set tracking=on)
[ "$(value start) $(value length) $(value model) $(value tracking)" = "auto late same on" ]; check set_tracking_keeps_the_others $? "$out"
[ "$(second "$out")" = "$ON" ]; check show_tracking_on $? "$out"
S set length=early >/dev/null
[ "$(value tracking)" = on ]; check set_keeps_tracking $?
out=$(S set tracking=off)
[ "$(value tracking)" = off ] && [ "$(second "$out")" = "$OFF" ]; check show_tracking_off $? "$out"
# A file saved by 0.2.1.
echo '{"start":"auto","length":"early","model":"opus"}' > "$W/$H/settings.json"
cp "$W/$H/settings.json" "$W/0.2.1.json"
out=$(S show); rc=$?
[ $rc = 0 ] && [ "$(second "$out")" = "$OFF" ] && cmp -s "$W/$H/settings.json" "$W/0.2.1.json"; check show_leaves_an_older_file_alone $? "$rc $out"
for tracking in '""' '"maybe"' null '[]' 1 true; do
  echo '{"start":"auto","length":"early","model":"opus","tracking":'"$tracking"'}' > "$W/$H/settings.json"
  out=$(S show); rc=$?
  [ $rc = 0 ] && [ "$(second "$out")" = "$OFF" ] && echo "$out" | grep -q 'by itself' && echo "$out" | grep -q '150K' && echo "$out" | grep -q ': opus$'; check "tracking_counts_as_off_[$tracking]" $? "$rc $out"
done
echo '{"start":"auto","length":"early","model":"opus","old":"settle"}' > "$W/$H/settings.json"
out=$(S show); rc=$?
[ $rc = 0 ] && [ "$(second "$out")" = "$OFF" ]; check old_field_is_ignored $? "$rc $out"
H=skipped; out=$(S set start=manual tracking=on); rc=$?
[ $rc = 0 ] && [ "$(value start) $(value tracking)" = "manual on" ]; check set_manual_with_tracking $? "$rc $out"

H=outside
out=$(ENTRY=cli S show); rc=$?
[ $rc = 4 ] && [ "$out" = 'T3 Handoff only works in T3 Code.' ]; check show_outside_before_setup $? "$rc $out"
ENTRY=cli S set start=auto >/dev/null && [ "$(value start)" = auto ]; check set_outside_t3 $?
out=$(ENTRY='' S show); rc=$?
[ $rc = 4 ] && [ "$out" = 'T3 Handoff only works in T3 Code.' ]; check show_outside_after_setup $? "$rc $out"

P() { T3_HANDOFF_HOME="$W/$H" CLAUDE_CODE_ENTRYPOINT="${ENTRY-t3-code}" T3CODE_THREAD_ID="${THREAD-3f48da29-70d2-4474-9253-5e063d58e8bf}" bash "$ROOT/hooks/setup-prompt.sh" </dev/null; }
H=fresh; out=$(P); echo "$out" | grep -q 't3-handoff:settings'; check prompt_when_not_set_up $? "$out"
out=$(ENTRY=cli P); [ -z "$out" ]; check no_prompt_outside_t3 $? "$out"
out=$(THREAD=mcp:launch:4d56 P); [ -z "$out" ]; check no_prompt_in_agent_threads $? "$out"
out=$(THREAD=thread:delegated-task:4d56 P); [ -z "$out" ]; check no_prompt_in_helper_threads $? "$out"
mkdir "$W/$H"; echo '{}' > "$W/$H/settings.json"
out=$(P); echo "$out" | grep -q 't3-handoff:settings'; check prompt_without_start $? "$out"
S set start=manual >/dev/null; out=$(P); [ -z "$out" ]; check no_prompt_after_setup $? "$out"

H=private; S set start=ask >/dev/null; [ "$(ls -ld "$W/private" | cut -c1-10)" = drwx------ ]; check folder_is_private $?

exit $((FAILS>0))
