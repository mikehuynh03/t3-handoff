#!/bin/bash
# Stop: once a thread's work has moved to a new one, pauses its /goal. The goal can't be met here any more, so it would
# start one turn after another. Only the user can clear a goal, but ending the turn from a hook pauses it.
# UserPromptSubmit: a new /goal means the user wants work in this thread again, so its goal counts again.
# Fails open: outside T3 Code, in a thread that hasn't moved, or on input it can't read, it prints nothing and exits 0.
[ "${CLAUDE_CODE_ENTRYPOINT-}" = "t3-code" ] || exit 0
MOVED=${T3_HANDOFF_HOME:-$HOME/.t3-handoffs}/moved
[ -d "$MOVED" ] || exit 0
FIELDS=$(jq -er '(.hook_event_name // ""), (.session_id // ""), (.transcript_path // ""), (.prompt // "" | test("^\\s*/goal\\s+\\S") | tostring)' 2>/dev/null) || exit 0
{ IFS= read -r EVENT; IFS= read -r SID; IFS= read -r TP; IFS= read -r NEW; } <<< "$FIELDS"
case "$SID" in ''|*/*|.*) exit 0 ;; esac
[ -e "$MOVED/$SID" ] || exit 0
if [ "$EVENT" = UserPromptSubmit ]; then
  [ "$NEW" = true ] && rm -f "$MOVED/$SID"
  exit 0
fi
[ "$EVENT" = Stop ] && [ -f "$TP" ] || exit 0
# The last entry says whether a goal is still active. Without one, other hooks may still keep the turn going.
# The transcript also holds quoted and nested copies, so only whole entries of the thread itself count.
ACTIVE=$(LC_ALL=C grep '"goal_status"' "$TP" 2>/dev/null | jq -Rr 'fromjson? | select(.type == "attachment" and .attachment.type == "goal_status" and .isSidechain != true) | .attachment.met == false' 2>/dev/null | tail -1)
[ "$ACTIVE" = true ] || exit 0
echo '{"continue":false,"stopReason":"This goal is paused here, because the work moved to a new thread."}'
