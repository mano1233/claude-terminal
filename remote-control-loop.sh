#!/bin/sh
# Keeps `claude remote-control` running for the life of the pod, so the Claude app's
# Code tab can start sessions here with the PC off. Runs in the tmux session "rc"
# (see entrypoint.sh): `tmux attach -t rc` shows its output and any prompt it is
# waiting on, such as the first-run folder trust question.
#
# Remote Control needs a full claude.ai login (`claude auth login`). A setup-token in
# CLAUDE_CODE_OAUTH_TOKEN lacks the user:sessions:claude_code scope and would also
# override that login, so it is refused here rather than failing obscurely.
set -u

cd "$HOME/work"

if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
  echo "CLAUDE_CODE_OAUTH_TOKEN is set: Remote Control cannot use it, and it hides the"
  echo "real login. Remove it from this pod's environment. Remote Control is not started."
  exec sleep infinity
fi

logged_in() {
  claude auth status --json 2>/dev/null | jq -e '.loggedIn == true' >/dev/null
}

while :; do
  if logged_in; then
    echo "$(date -Is) starting claude remote-control in $PWD"
    claude remote-control --spawn=same-dir
    echo "$(date -Is) remote-control exited with $?; restarting in 15s"
    sleep 15
  else
    echo "$(date -Is) not logged in. In the web terminal run: claude auth login"
    sleep 60
  fi
done
