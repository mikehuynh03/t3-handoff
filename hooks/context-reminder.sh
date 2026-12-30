#!/bin/bash
# PostToolUse hook: once a T3 Code thread is long, tells Claude to ask about a handoff or to start one, as the user chose
# in the setup. It speaks at a first limit and once more at a second. On a small context window both limits are a share
# of the window, so they come before Claude Code shortens the conversation by itself.
# Fails open: outside T3 Code, before the setup, in a subagent, or on input it can't read, it prints nothing and exits 0.
[ "${CLAUDE_CODE_ENTRYPOINT-}" = "t3-code" ] || exit 0
# Large tool results parse several times faster as plain bytes.
export LC_ALL=C
SETTINGS=${T3_HANDOFF_HOME:-$HOME/.t3-handoffs}/settings.json
[ -r "$SETTINGS" ] || exit 0
source "$(dirname "$0")/../scripts/settings.sh"
read_settings "$SETTINGS" || exit 0
[ "$start" != manual ] || exit 0
DIR=${T3_HANDOFF_STATE_DIR:-${TMPDIR:+$TMPDIR/t3-handoff}}
[ -n "$DIR" ] || DIR=/tmp/t3-handoff-$UID

FIELDS=$(jq -er '
  select(has("agent_id") | not) |
  (.session_id // ""), (.transcript_path // ""), (.context_window.context_window_size // 0)
' 2>/dev/null) || exit 0
{ IFS= read -r SID; IFS= read -r TP; IFS= read -r WINDOW; } <<< "$FIELDS"
[ -n "$SID" ] && [ -r "$TP" ] || exit 0
case "$SID" in */*|.*) exit 0 ;; esac

case "$WINDOW" in ''|0|*[!0-9]*) WINDOW=1000000 ;; esac
limits() { # first, its share of the window in %, second, its share
  FIRST=$((WINDOW * $2 / 100)); [ "$FIRST" -gt "$1" ] && FIRST=$1
  SECOND=$((WINDOW * $4 / 100)); [ "$SECOND" -gt "$3" ] && SECOND=$3
}
case "$length" in
  early) limits 150000 40 225000 60 ;;
  late) limits 450000 75 675000 80 ;;
  normal) limits 300000 60 450000 75 ;;
  *) limits "$length" 75 $((length + length / 2)) 80 ;;
esac

context_size() {
  jq -ner 'first(inputs | select(.type == "assistant" and .message.usage)) |
    .message.usage | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' "$@" 2>/dev/null
}

# Only the last 2 MB. A subagent result carries its own usage on a non-assistant line, which the first grep drops.
LAST=$(tail -c 2000000 "$TP" 2>/dev/null | grep '"type":"assistant"' | grep '"usage"' | tail -n 1)
[ -n "$LAST" ] || exit 0
CTX=$(printf '%s' "$LAST" | context_size) || exit 0
case "$CTX" in ''|*[!0-9]*) exit 0 ;; esac

# A new thread can already be over the limit. Wait for it to grow before handing off again.
if [ "$CTX" -ge "$FIRST" ]; then
  BASE=$(context_size "$TP") || exit 0
  case "$BASE" in ''|*[!0-9]*) exit 0 ;; esac
  (( FIRST < BASE + 50000 )) && FIRST=$((BASE + 50000))
  (( SECOND < BASE + 75000 )) && SECOND=$((BASE + 75000))
fi

if [ "$CTX" -ge "$SECOND" ]; then HIT=second
elif [ "$CTX" -ge "$FIRST" ]; then HIT=first
else
  # Claude Code can shorten a conversation, and the thread may then grow long a second time.
  rmdir "$DIR/$SID.first" "$DIR/$SID.second" 2>/dev/null
  exit 0
fi

# mkdir is atomic, so parallel tool calls show one reminder between them.
mkdir -p "$DIR" 2>/dev/null || exit 0
mkdir "$DIR/$SID.$HIT" 2>/dev/null || exit 0
[ "$HIT" = second ] && mkdir "$DIR/$SID.first" 2>/dev/null

N=$(( (CTX + 500) / 1000 ))
if [ "$start" = auto ]; then
  HOW="use the t3-handoff:handoff skill, which writes the state down and starts the next thread. In the plugin's setup the user chose that a new thread may start by itself, so that is their request for this one. If the user said not to hand off, don't."
else
  HOW="ask the user with AskUserQuestion. Say that this thread is at ${N}K tokens and name the work that is left, with the options 'Hand off' (save notes and carry on in a fresh thread) and 'Stay here'. On 'Hand off', use the t3-handoff:handoff skill. On 'Stay here', carry on and don't ask again in this thread. If the user already said not to hand off, don't ask."
fi
if [ "$HIT" = first ]; then
  MSG="This thread's context is at ${N}K tokens. Finish and check the task you're on. If little or nothing is left after it, finish that here and don't bring this up. If substantial work remains, don't start the next task yet: ${HOW}"
else
  MSG="This thread's context is at ${N}K tokens. If substantial work remains, then at the next safe point, such as a passing check or a commit, even partway through a task: ${HOW} A handoff from here has to say exactly what is unfinished."
fi
jq -n --arg m "$MSG" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$m}}'
exit 0
