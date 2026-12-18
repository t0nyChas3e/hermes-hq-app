#!/bin/zsh
# End-to-end Tasks <-> Projects run: the REAL hermes-hq-push tasks routes as a local server (demo data in a throwaway dir),
# the sessions fixture forwarding its /tasks routes to them, and the UI tests of SessionsTests+ProjectTasks*.swift.
# Usage: scripts/e2e-tasks-projects.sh "testA,testB" [linked=1|0] [sim-udid]   (HQN_SESSIONS_DARK=1 for dark, HQN_SHOTS_DIR for shots)
set -e
cd "$(dirname "$0")/.."
ROOT=$PWD/..
ONLY=${1:-test40h_ProjectTasksFilterHideAndSwipes}; LINKED=${2:-1}; SIM=${3:-$(cat $ROOT/.hq-sim)}
PLUGIN_PORT=${HQN_TASKS_PORT:-9870}; DATA=${TMPDIR:-/tmp}/tp-data
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export HQN_FIXTURE_DIR=$PWD/windows/ci/fixtures
rm -rf $DATA
PLUGIN_PID=
if [[ -n $HQN_TASKS_DEAD ]]; then
  export TEST_RUNNER_HQN_TASKS_DEAD=1   # the failed-state run: nothing answers on the plugin's port
else
  $ROOT/.venv/bin/python $ROOT/proposals/tasks-projects-link/e2e/real_plugin_server.py $PLUGIN_PORT $DATA > $DATA.log 2>&1 &
  PLUGIN_PID=$!
  for i in {1..50}; do curl -sf -m2 http://127.0.0.1:$PLUGIN_PORT/api/plugins/hermes-hq-push/tasks >/dev/null && break; sleep 0.3; done
fi
trap '[[ -n $PLUGIN_PID ]] && kill $PLUGIN_PID 2>/dev/null || true' EXIT INT TERM
export HQN_SESSIONS_TASKS=1 TEST_RUNNER_HQN_SESSIONS_TASKS=1 HQN_TASKS_UPSTREAM=http://127.0.0.1:$PLUGIN_PORT
export HQN_TASKS_LINKED=$LINKED TEST_RUNNER_HQN_TASKS_LINKED=$LINKED HQN_SESSIONS_SEED=everyday HQN_SESSIONS_ONLY=$ONLY
scripts/e2e-sessions.sh $SIM ${HQN_SESSIONS_PORT:-9822}
[[ -n $HQN_TASKS_DEAD ]] && exit 0
echo "--- real plugin store after the run:"
curl -s http://127.0.0.1:$PLUGIN_PORT/api/plugins/hermes-hq-push/tasks | python3 -c "import json,sys;d=json.load(sys.stdin);print('sections',[(s['name'],s.get('project')) for s in d['sections']]);print('tasks',[(t['title'],t['status'],t.get('section')) for t in d['tasks']])"
