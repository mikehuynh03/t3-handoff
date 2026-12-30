#!/bin/bash
# Reads and writes the choices from the setup, in ~/.t3-handoffs/settings.json.
#   settings.sh show             exits 3 before setup or 4 outside T3 Code
#   settings.sh set key=value …  changes these, keeps the rest, prints them all; exits 2 on a bad value and changes nothing
# The keys are start, length, model and old.
valid_length() {
  case "$1" in
    early|normal|late) return 0 ;;
    ''|0*|*[!0-9]*|????????*) return 1 ;;
  esac
  [ "$1" -ge 50000 ]
}

valid_model() { case "$1" in ''|*[!A-Za-z0-9._-]*) return 1 ;; esac; }

read_settings() {
  local values
  # Bash would skip empty fields and read the next choice in their place.
  values=$(jq -ers '
    select(length == 1) | .[0] | objects |
    [.start, .length, (.model | strings // "match"), (.old | strings // "keep")] |
    map(tostring | select(. != "") // "?") | @tsv
  ' "$1" 2>/dev/null) || return 1
  IFS=$'\t' read -r start length model old <<< "$values"
  valid_length "$length" || length=normal
  valid_model "$model" || model=match
  [ "$old" = settle ] || old=keep
  case "$start" in ask|auto|manual) ;; *) start=ask; return 1 ;; esac
}

# The reminder hook uses the same reader.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0
if [ "${1-}" = show ] && [ "${CLAUDE_CODE_ENTRYPOINT-}" != t3-code ]; then
  echo "T3 Handoff only works in T3 Code."
  exit 4
fi
DIR=${T3_HANDOFF_HOME:-$HOME/.t3-handoffs}
FILE=$DIR/settings.json
command -v jq >/dev/null || { echo "T3 Handoff needs jq, which isn't installed."; exit 1; }

start=ask length=normal model=match old=keep
SETUP=no
read_settings "$FILE" && SETUP=yes

show() {
  case "$start" in
    auto) echo "Starting a new thread: by itself, when a thread gets long" ;;
    manual) echo "Starting a new thread: only when you type /t3-handoff:handoff" ;;
    *) echo "Starting a new thread: asks you first, when a thread gets long" ;;
  esac
  case "$old" in
    settle) echo "The old thread: settles once the next one is running" ;;
    *) echo "The old thread: stays on the list until you settle it" ;;
  esac
  case "$length" in
    early) echo "Long means: 150K tokens (80K on a model with a 200K context)" ;;
    late) echo "Long means: 450K tokens (150K on a model with a 200K context)" ;;
    normal) echo "Long means: 300K tokens (120K on a model with a 200K context)" ;;
    *) echo "Long means: $((length / 1000))K tokens (at most 150K on a model with a 200K context)" ;;
  esac
  case "$model" in
    match) echo "Model for the new thread: matched to the size of the task" ;;
    same) echo "Model for the new thread: the same model as the current thread" ;;
    *) echo "Model for the new thread: $model" ;;
  esac
  echo "Saved in: $FILE"
}

bad() { echo "Can't use '$1'. $2"; exit 2; }

case "${1-}" in
  show)
    [ "$SETUP" = yes ] || { echo "T3 Handoff isn't set up yet."; exit 3; }
    show ;;
  set)
    shift
    [ $# -gt 0 ] || bad "" "Give at least one key=value."
    for pair in "$@"; do
      v=${pair#*=}
      case "$pair" in
        start=ask|start=auto|start=manual) start=$v ;;
        start=*) bad "$pair" "start is ask, auto or manual." ;;
        length=*)
          valid_length "$v" || bad "$pair" "length is early, normal, late or 50000 to 9999999 tokens."
          length=$v ;;
        model=*)
          valid_model "$v" || bad "$pair" "model is match, same or a model name such as opus."
          model=$v ;;
        old=settle|old=keep) old=$v ;;
        old=*) bad "$pair" "old is settle or keep." ;;
        *) bad "$pair" "The keys are start, length, model and old." ;;
      esac
    done
    mkdir -p -m 700 "$DIR" && jq -n --arg s "$start" --arg l "$length" --arg m "$model" --arg o "$old" '{start:$s,length:$l,model:$m,old:$o}' > "$FILE.new" && mv "$FILE.new" "$FILE" || { echo "Couldn't save $FILE"; exit 1; }
    show ;;
  *) echo "Usage: settings.sh show | set start=… length=… model=… old=…"; exit 2 ;;
esac
