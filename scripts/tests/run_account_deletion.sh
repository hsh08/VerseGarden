#!/bin/bash
# Local-only destructive fixtures. Never point these suites at a cloud project.
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
if [[ "${1:-}" == "--inside-emulator" ]]; then
  QA_LOG_DIR=$2
  export FIRESTORE_EMULATOR_HOST=127.0.0.1:38080
  export FIRESTORE_EMULATOR_PORT=38080
  export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:39099
  export GCLOUD_PROJECT=demo-versegarden-deletion-phase1
  cd "$REPO_ROOT"
  node --test --test-concurrency=1 functions/lib/accountDeletion/engine.test.js > "$QA_LOG_DIR/engine-tests.log" 2>&1
  node --test --test-concurrency=1 functions/lib/community/invites.test.js functions/lib/community/submissions.test.js > "$QA_LOG_DIR/community-tests.log" 2>&1
  node --test --test-concurrency=1 firebase-tests/firestore.rules.test.mjs firebase-tests/account-deletion.rules.test.mjs > "$QA_LOG_DIR/rules-tests.log" 2>&1
  node firebase-tests/account-deletion.e2e.mjs > "$QA_LOG_DIR/e2e-tests.log" 2>&1
  node firebase-tests/account-deletion.scheduler.mjs > "$QA_LOG_DIR/scheduler-tests.log" 2>&1
  printf 'PASS local account deletion suites. Logs: %s\n' "$QA_LOG_DIR"
  exit 0
fi
npm --prefix "$REPO_ROOT/functions" run build
QA_ARTIFACT_DIR=$(mktemp -d "${TMPDIR:-/tmp}/VGAccountDeletionQA.XXXXXX")
python3 - "$REPO_ROOT" "$QA_ARTIFACT_DIR" <<'PY'
import json,sys,shlex
from pathlib import Path
root=Path(sys.argv[1]);qa=Path(sys.argv[2])
(qa/'candidate').symlink_to(root,target_is_directory=True)
config={
 'firestore':{'rules':'candidate/firestore.rules','indexes':'candidate/firestore.indexes.json'},
 'functions':[{'source':'candidate/functions','codebase':'default'}],
 'emulators':{
  'auth':{'host':'127.0.0.1','port':39099},'firestore':{'host':'127.0.0.1','port':38080},
  'functions':{'host':'127.0.0.1','port':35001},'hub':{'port':34400},'logging':{'port':34500},
  'ui':{'enabled':False},'singleProjectMode':False}}
(qa/'firebase.json').write_text(json.dumps(config,indent=2)+'\n')
command='bash '+shlex.quote(str(root/'scripts/tests/run_account_deletion.sh'))+' --inside-emulator '+shlex.quote(str(qa))
(qa/'test-command').write_text(command)
PY
export FUNCTIONS_DISCOVERY_TIMEOUT=60
printf 'Local-only QA artifacts: %s\n' "$QA_ARTIFACT_DIR"
cd "$QA_ARTIFACT_DIR"
"$REPO_ROOT/functions/node_modules/.bin/firebase" emulators:exec --config "$QA_ARTIFACT_DIR/firebase.json" --project demo-versegarden-deletion-phase1 --only auth,firestore,functions "$(cat "$QA_ARTIFACT_DIR/test-command")" > "$QA_ARTIFACT_DIR/emulators.log" 2>&1
printf 'PASS local account deletion suites. Logs: %s\n' "$QA_ARTIFACT_DIR"
