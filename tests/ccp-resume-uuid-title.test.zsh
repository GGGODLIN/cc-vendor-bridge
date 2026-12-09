#!/usr/bin/env zsh
set -u

if ! command -v fzf >/dev/null; then
  print "SKIP - fzf is not installed"
  exit 0
fi

ROOT="${0:A:h:h}"
FIXTURE=$(mktemp -d "$ROOT/.ccp-resume-test.XXXXXX") || exit 1
trap 'rm -r -- "$FIXTURE"' EXIT
export HOME="$FIXTURE/home"
unset CC_VENDOR FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE

mkdir "$FIXTURE/project" || exit 1
cd "$FIXTURE/project" || exit 1
PROJECT_SESSIONS="$HOME/.claude/projects/${PWD//\//-}"
mkdir -p "$PROJECT_SESSIONS" || exit 1
# The picker reads its model from the session fixture.
_CCP_GPT_REFRESHED=1
source "$ROOT/shell/ccp-functions.sh" || exit 1

TEST_SID=11111111-1111-4111-a111-111111111111
TEST_CANCEL=0
FAILURES=0

fzf() {
  (( TEST_CANCEL )) && return 130
  command fzf "$@" --filter "$TEST_SID"
}

_cc_vendor_claude() {
  printf 'model=%s resume=<%s>\n' "$ANTHROPIC_MODEL" "$2"
}

run_case() {
  local label="$1" title="$2" expected="$3"
  local output actual result=0
  {
    print -r -- '{"type":"assistant","message":{"model":"claude-fixture"}}'
    printf '{"type":"ai-title","aiTitle":"%s"}\n' "$title"
  } > "$PROJECT_SESSIONS/$TEST_SID.jsonl" || exit 1

  output=$(ccp-resume) || result=$?
  # Drop the ccp-resume status line and compare the entire launcher output.
  actual=${output#*$'\n'}
  if (( result == 0 )) && [[ "$actual" == "$expected" ]]; then
    print -r -- "PASS - $label"
  else
    print -r -- "FAIL - $label (exit $result, expected ${(qqqq)expected}, got ${(qqqq)actual})"
    (( FAILURES++ ))
  fi
}

EXPECTED="model=claude-fixture resume=<$TEST_SID>"
run_case "ordinary title" "Continue the project" "$EXPECTED"
run_case "title containing a second UUID" "Continue 22222222-2222-4222-b222-222222222222" "$EXPECTED"
TEST_CANCEL=1
run_case "empty selection" "Continue the project" ""

(( FAILURES == 0 ))
