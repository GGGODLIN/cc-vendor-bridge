#!/usr/bin/env zsh

set -u

ROOT="${0:A:h:h}"
TEST_FIXTURE=$(mktemp -d)
trap '/bin/rm -rf -- "$TEST_FIXTURE"' EXIT
export CCP_GPT_MODELS_FILE="$TEST_FIXTURE/models.env"
export CC_LUNA_MODELS_FILE="$CCP_GPT_MODELS_FILE"
export CCP_FREE_CONFIG_FILE="$TEST_FIXTURE/relay.yaml"
printf '%s\n' 'GPT_ASTRA=gpt-6-astra' 'GPT_SOL=gpt-6-sol' 'GPT_TERRA=gpt-6-terra' 'GPT_LUNA=gpt-6-luna' > "$CCP_GPT_MODELS_FILE"
printf '%s\n' 'openai-compatibility: []' > "$CCP_FREE_CONFIG_FILE"
alias claude='claude --settings '\''{"ultracode": true}'\'''
source "$ROOT/shell/ccp-functions.sh"
unalias claude

failures=0

assert_eq() {
  local label="$1"
  local expected="$2"
  local actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    print -r -- "ok - $label"
  else
    print -ru2 -- "not ok - $label"
    print -ru2 -- "expected: ${(qqq)expected}"
    print -ru2 -- "actual:   ${(qqq)actual}"
    (( failures++ ))
  fi
}

assert_not_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  if [[ "$haystack" != *"$needle"* ]]; then
    print -r -- "ok - $label"
  else
    print -ru2 -- "not ok - $label"
    print -ru2 -- "unexpected: ${(qqq)needle}"
    (( failures++ ))
  fi
}

assert_contains() {
  local label="$1"
  local haystack="$2"
  local needle="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    print -r -- "ok - $label"
  else
    print -ru2 -- "not ok - $label"
    print -ru2 -- "missing: ${(qqq)needle}"
    (( failures++ ))
  fi
}

assert_not_contains \
  "ccp-gpt does not flatten subagent routing" \
  "${functions[ccp-gpt]}" \
  "CLAUDE_CODE_SUBAGENT_MODEL="

assert_not_contains \
  "ccp-gpt does not inherit the global ultracode alias" \
  "${functions[ccp-gpt]}" \
  "ultracode"

assert_eq \
  "shared effort helper maps Astra to medium" \
  "medium" \
  "$(_ccp_effort_for_model gpt-6-astra)"

assert_eq \
  "shared effort helper maps Astra Fast to medium" \
  "medium" \
  "$(_ccp_effort_for_model gpt-6-astra-fast)"

assert_eq \
  "shared effort helper maps Sol to xhigh" \
  "xhigh" \
  "$(_ccp_effort_for_model gpt-5.6-sol)"

assert_eq \
  "shared effort helper maps Sol Fast to xhigh" \
  "xhigh" \
  "$(_ccp_effort_for_model gpt-5.6-sol-fast)"

assert_eq \
  "shared effort helper maps Sol 6.1 to high" \
  "high" \
  "$(GPT_SOL=gpt-6.1-sol _ccp_effort_for_model gpt-6.1-sol)"

assert_eq \
  "shared effort helper maps Sol 6.1 Fast to high" \
  "high" \
  "$(GPT_SOL=gpt-6.1-sol _ccp_effort_for_model gpt-6.1-sol-fast)"

assert_eq \
  "shared effort helper keeps xhigh when GPT_SOL rolls back to 5.6" \
  "xhigh" \
  "$(GPT_SOL=gpt-5.6-sol _ccp_effort_for_model gpt-5.6-sol)"

assert_eq \
  "shared effort helper leaves other models unmapped" \
  "" \
  "$(_ccp_effort_for_model ds-free)"

assert_contains \
  "ccp-gpt uses the shared effort helper" \
  "${functions[ccp-gpt]}" \
  'main_effort=$(_ccp_effort_for_model "$ANTHROPIC_MODEL")'

assert_contains \
  "ccp-gpt keeps medium fallback for model overrides" \
  "${functions[ccp-gpt]}" \
  '[[ -z "$main_effort" ]] && main_effort=medium'

assert_contains \
  "ccp-gpt launches with model-selected effort" \
  "${functions[ccp-gpt]}" \
  '_cc_vendor_claude --effort "$main_effort"'

assert_eq \
  "GPT tier table points at the current versions" \
  "gpt-6-astra|gpt-6-sol|gpt-6-terra|gpt-6-luna" \
  "$GPT_ASTRA|$GPT_SOL|$GPT_TERRA|$GPT_LUNA"

assert_contains \
  "ccp-gpt maps Opus to Astra" \
  "${functions[ccp-gpt]}" \
  'ANTHROPIC_DEFAULT_OPUS_MODEL="${ANTHROPIC_DEFAULT_OPUS_MODEL:-$GPT_ASTRA}"'

assert_contains \
  "ccp-gpt keeps Sonnet on Luna at max effort" \
  "${functions[ccp-gpt]}" \
  '_ccp_with_effort "${GPT_LUNA-}" max'

assert_contains \
  "ccp-gpt keeps Haiku on Luna at max effort" \
  "${functions[ccp-gpt]}" \
  'ANTHROPIC_DEFAULT_HAIKU_MODEL="${ANTHROPIC_DEFAULT_HAIKU_MODEL:-$_ccp_luna_max}"'

assert_eq \
  "effort helper formats versionless group with colon" \
  "group/gpt-luna:max" \
  "$(_ccp_with_effort group/gpt-luna max)"

assert_eq \
  "effort helper keeps legacy parens for bare model" \
  "gpt-5.6-luna(max)" \
  "$(_ccp_with_effort gpt-5.6-luna max)"

assert_contains \
  "ccp-gpt exposes the Fast main-model option" \
  "${functions[ccp-gpt]}" \
  "ANTHROPIC_CUSTOM_MODEL_OPTION="

assert_contains \
  "ccp-gpt labels the Fast main-model option" \
  "${functions[ccp-gpt]}" \
  "ANTHROPIC_CUSTOM_MODEL_OPTION_NAME="

ccp_list_output="$(ccp-list)"

assert_contains \
  "ccp-list renders the live model table" \
  "$ccp_list_output" \
  "CC 模型映射"

assert_not_contains \
  "ccp-list does not recommend the persistent direct model command" \
  "$ccp_list_output" \
  "/model gpt-6-astra-fast"

assert_contains \
  "ccp-list includes the Fast launcher" \
  "$ccp_list_output" \
  "ccp-gpt-fast"

assert_contains \
  "ccp-list includes the Standard smart launcher" \
  "$ccp_list_output" \
  "ccp-gpt-smart"

if (( ${+functions[ccp-gpt-fast]} )); then
  ccp-gpt() {
    print -r -- "$*|${ANTHROPIC_DEFAULT_OPUS_MODEL:-}|${ANTHROPIC_CUSTOM_HEADERS:-}"
  }

  unset ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_CUSTOM_HEADERS

  assert_eq \
    "ccp-gpt-fast is ccp-gpt with the --fast flag and no slot overrides" \
    "--fast --resume fixture||" \
    "$(ccp-gpt-fast --resume fixture)"
else
  print -ru2 -- "not ok - ccp-gpt-fast exists"
  (( failures++ ))
fi

if (( ${+functions[ccp-gpt-smart]} )); then
  ccp-gpt() {
    print -r -- "${ANTHROPIC_MODEL:-}|${ANTHROPIC_DEFAULT_FABLE_MODEL:-}|${ANTHROPIC_DEFAULT_OPUS_MODEL:-}|${ANTHROPIC_DEFAULT_SONNET_MODEL:-}|${ANTHROPIC_DEFAULT_HAIKU_MODEL:-}|${CLAUDE_CODE_SUBAGENT_MODEL:-}|${ANTHROPIC_CUSTOM_HEADERS:-}"
  }

  unset ANTHROPIC_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL
  unset ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL
  unset CLAUDE_CODE_SUBAGENT_MODEL ANTHROPIC_CUSTOM_HEADERS

  assert_eq \
    "ccp-gpt-smart keeps main, Fable, and Opus on Astra and maps fleet slots to Sol" \
    "${GPT_ASTRA}|${GPT_ASTRA}|${GPT_ASTRA}|${GPT_SOL}|${GPT_SOL}|${GPT_SOL}|" \
    "$(ccp-gpt-smart)"

  assert_eq \
    "ccp-gpt-smart overrides inherited model routing" \
    "${GPT_ASTRA}|${GPT_ASTRA}|${GPT_ASTRA}|${GPT_SOL}|${GPT_SOL}|${GPT_SOL}|" \
    "$(ANTHROPIC_MODEL=gpt-5.6-sol-fast ANTHROPIC_DEFAULT_FABLE_MODEL=claude-fable-5 ANTHROPIC_DEFAULT_OPUS_MODEL='gpt-5.6-luna(max)' ANTHROPIC_DEFAULT_SONNET_MODEL='gpt-5.6-luna(max)' ANTHROPIC_DEFAULT_HAIKU_MODEL='gpt-5.6-luna(max)' CLAUDE_CODE_SUBAGENT_MODEL='gpt-5.6-luna(max)' ccp-gpt-smart)"

  assert_eq \
    "ccp-gpt-smart removes inherited Fast header and preserves other headers" \
    "${GPT_ASTRA}|${GPT_ASTRA}|${GPT_ASTRA}|${GPT_SOL}|${GPT_SOL}|${GPT_SOL}|X-Existing: yes" \
    "$(ANTHROPIC_CUSTOM_HEADERS=$'X-Existing: yes\nX-CCP-Fast: 1' ccp-gpt-smart)"
else
  print -ru2 -- "not ok - ccp-gpt-smart exists"
  (( failures++ ))
fi

if (( ${+functions[ccp-sol]} )); then
  ccp-gpt() {
    print -r -- "${ANTHROPIC_MODEL:-}|${ANTHROPIC_DEFAULT_FABLE_MODEL:-}|${ANTHROPIC_DEFAULT_OPUS_MODEL:-}|${ANTHROPIC_DEFAULT_SONNET_MODEL:-}|${ANTHROPIC_DEFAULT_HAIKU_MODEL:-}|${CLAUDE_CODE_SUBAGENT_MODEL:-}|${ANTHROPIC_CUSTOM_MODEL_OPTION:-}|${ANTHROPIC_CUSTOM_MODEL_OPTION_NAME:-}"
  }

  unset ANTHROPIC_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL
  unset ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL
  unset CLAUDE_CODE_SUBAGENT_MODEL ANTHROPIC_CUSTOM_MODEL_OPTION ANTHROPIC_CUSTOM_MODEL_OPTION_NAME

  assert_eq \
    "ccp-sol maps Opus to Sol and Sonnet/Haiku to Terra(max) by default" \
    "gpt-6-sol|gpt-6-sol|gpt-6-sol|gpt-6-terra(max)|gpt-6-terra(max)||gpt-6-sol-fast|GPT-6 Sol Fast" \
    "$(ccp-sol)"

  assert_eq \
    "ccp-sol rolls main routing back to Sol and preserves explicit caller slot overrides" \
    "gpt-6-sol|gpt-6-sol|gpt-6-luna(max)|gpt-6-luna(max)|gpt-6-luna(max)|gpt-6-luna(max)|gpt-6-sol-fast|GPT-6 Sol Fast" \
    "$(ANTHROPIC_DEFAULT_OPUS_MODEL='gpt-6-luna(max)' ANTHROPIC_DEFAULT_SONNET_MODEL='gpt-6-luna(max)' ANTHROPIC_DEFAULT_HAIKU_MODEL='gpt-6-luna(max)' CLAUDE_CODE_SUBAGENT_MODEL='gpt-6-luna(max)' ccp-sol)"
else
  print -ru2 -- "not ok - ccp-sol exists"
  (( failures++ ))
fi

(( failures == 0 ))
