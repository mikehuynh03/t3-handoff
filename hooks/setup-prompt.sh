#!/bin/bash
# SessionStart hook: until the setup is done, asks Claude to run it at the start of a new T3 Code thread.
[ "${CLAUDE_CODE_ENTRYPOINT-}" = "t3-code" ] || exit 0
# T3 gives threads started by an agent, a schedule or its command line an id that begins with "mcp:", and helpers one
# that begins with "thread:delegated-task:". Nobody may be there to answer, so a question would leave them hanging.
case "${T3CODE_THREAD_ID-}" in mcp:*|thread:delegated-task:*) exit 0 ;; esac
bash "$(dirname "$0")/../scripts/settings.sh" show >/dev/null 2>&1
case $? in
  3) echo "The user has just installed the T3 Handoff plugin and hasn't set it up. Before you start on their first message, use the t3-handoff:settings skill. It introduces the plugin and asks four short questions. Then do what their message asks." ;;
  1) echo "The T3 Handoff plugin can't work because jq isn't installed. Tell the user in one line at the end of your first reply, with the command that installs it on this machine." ;;
esac
exit 0
