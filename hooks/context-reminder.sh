#!/bin/bash
# Once a T3 Code thread is long, tells Claude to ask about a handoff or to start one, as the user chose in the setup.
# PostToolUse: at a first limit, at a second, then every 100K. On a small context window both limits are a share of the
# window, so they come before Claude Code shortens the conversation by itself.
# UserPromptSubmit: on every message after the first reminder. That one lands in the middle of a task, and without this
# nothing brings the handoff up again when the user asks for something new.
# Fails open: outside T3 Code, before the setup, in a subagent or helper thread, or on input it can't read, it prints nothing and exits 0.
[ "${CLAUDE_CODE_ENTRYPOINT-}" = "t3-code" ] || exit 0
# A helper owes its report to the thread that started it, so it must not move its work to a new one.
case "${T3CODE_THREAD_ID-}" in thread:delegated-task:*) exit 0 ;; esac
# Large tool results parse several times faster as plain bytes.
export LC_ALL=C
SETTINGS=${T3_HANDOFF_HOME:-$HOME/.t3-handoffs}/settings.json
[ -r "$SETTINGS" ] || exit 0
source "$(dirname "$0")/../scripts/settings.sh"
read_settings "$SETTINGS" || exit 0
[ "$start" != manual ] || exit 0
DIR=${T3_HANDOFF_STATE_DIR:-${TMPDIR:+$TMPDIR/t3-handoff}}
[ -n "$DIR" ] || DIR=/tmp/t3-handoff-$UID

# Commands don't count as messages, and neither do reports from background jobs, which arrive as a tag.
FIELDS=$(jq -er '
  select(has("agent_id") | not) |
  (.hook_event_name == "UserPromptSubmit") as $message |
  select(($message | not) or (.prompt // "" | test("^\\s*(<(?!pasted_content)|/(?!goal\\s)[^\\s/]+(\\s|$))") | not)) |
  (.session_id // ""), (.transcript_path // ""), (.context_window.context_window_size // 0), ($message | tostring)
' 2>/dev/null) || exit 0
{ IFS= read -r SID; IFS= read -r TP; IFS= read -r WINDOW; IFS= read -r MESSAGE; } <<< "$FIELDS"
[ -n "$SID" ] && [ -r "$TP" ] || exit 0
case "$SID" in */*|.*) exit 0 ;; esac

BASE=
if [ "$MESSAGE" = true ]; then
  # The input for a message has no window size, so the reminder before it leaves that here, with the thread's first size.
  read -r WINDOW BASE 2>/dev/null < "$DIR/$SID.thread" || exit 0
fi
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

# Only the last 2 MB, and only a line that is itself an answer: subagent results and progress carry usage of their own.
# A failed request is logged as an answer with no usage, and is skipped.
# After a shortening with no answer yet, the size counts as zero, because the usage before it is out of date.
CTX=$(tail -c 2000000 "$TP" 2>/dev/null | grep -e '"usage"' -e '"compact_boundary"' | jq -nrR '
  last(inputs | fromjson? | select(.type == "assistant" or .subtype == "compact_boundary") | .subtype as $shortened |
    .message.usage | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0) |
    select(. > 0 or $shortened == "compact_boundary"))' 2>/dev/null) || exit 0
case "$CTX" in ''|*[!0-9]*) exit 0 ;; esac

# A new thread can already be over the limit. Wait for it to grow before handing off again.
if [ "$CTX" -ge "$FIRST" ]; then
  [ -n "$BASE" ] || BASE=$(context_size "$TP") || exit 0
  case "$BASE" in ''|*[!0-9]*) exit 0 ;; esac
  (( FIRST < BASE + 50000 )) && FIRST=$((BASE + 50000))
  (( SECOND < BASE + 75000 )) && SECOND=$((BASE + 75000))
fi

if [ "$MESSAGE" = true ]; then
  [ "$CTX" -ge "$FIRST" ] || exit 0
  HIT=message
else
  if [ "$CTX" -ge "$SECOND" ]; then HIT=second$(((CTX - SECOND) / 100000))
  elif [ "$CTX" -ge "$FIRST" ]; then HIT=first
  else
    # Claude Code can shorten a conversation, and the thread may then grow long a second time.
    rmdir "$DIR/$SID.first" "$DIR/$SID".second* 2>/dev/null
    rm -f "$DIR/$SID.thread" 2>/dev/null
    exit 0
  fi

  mkdir -p "$DIR" 2>/dev/null || exit 0
  [ -e "$DIR/$SID.thread" ] || echo "$WINDOW $BASE" > "$DIR/$SID.thread"
  # mkdir is atomic, so parallel tool calls show one reminder between them.
  mkdir "$DIR/$SID.$HIT" 2>/dev/null || exit 0
  [ "$HIT" = first ] || mkdir "$DIR/$SID.first" 2>/dev/null
fi

N=$(( (CTX + 500) / 1000 ))
if [ "$start" = auto ]; then
  HOW="use the t3-handoff:handoff skill, which writes the state down and starts the next thread. In the plugin's setup the user chose that a new thread may start by itself, so that is their request for this one. If the user said not to hand off, don't."
else
  HOW="ask the user with AskUserQuestion. Say that this thread is at ${N}K tokens and name the work that is left, with the options 'Hand off' (save notes and carry on in a fresh thread) and 'Stay here'. On 'Hand off', use the t3-handoff:handoff skill. On 'Stay here', carry on and don't ask again in this thread. If the user already chose 'Stay here' or said not to hand off, don't ask."
fi
SIZE="This thread's context is at ${N}K tokens. If its work has already moved to a new thread, and the user hasn't set a new \`/goal\` here since, start no more work here and don't hand off again by yourself: point the user to that thread. A thread started for work beside it doesn't count."
[ "$tracking" = on ] && SIZE="${SIZE} If it has moved, also settle this thread again at the end of this turn, as 'Settle this thread' in the t3-handoff:handoff skill says."
EVENT=PostToolUse
case "$HIT" in
  message)
    EVENT=UserPromptSubmit
    MSG="${SIZE} If the user's message is a question, or feedback on the current work, handle it here. If it asks for substantial new work, don't start that yet. Finish and check the task in progress, if there is one, with its running subagents, or stop at a safe point if a reminder told you to. Then, with the new request as the next thread's first task: ${HOW}" ;;
  first)
    MSG="${SIZE} Finish and check the task you're on. If little or nothing is left after it, finish that here and don't bring this up. If substantial work remains, don't start the next task yet: ${HOW}" ;;
  *)
    MSG="${SIZE} If substantial work remains, then at the next safe point, such as a passing check or a commit, even partway through a task: ${HOW} A handoff from here has to say exactly what is unfinished." ;;
esac
jq -n --arg e "$EVENT" --arg m "$MSG" '{hookSpecificOutput:{hookEventName:$e,additionalContext:$m}}'
exit 0
