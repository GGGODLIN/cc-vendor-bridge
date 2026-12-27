_cc_flag_takes_value() {
  case "${1:-}" in
    -r|--resume|--model|--effort|--settings|--fallback-model|--output-format|--input-format|--permission-mode|--plugin-dir|--add-dir|--mcp-config|--max-turns|--session-id|--system-prompt|--append-system-prompt|--append-subagent-system-prompt|--disallowed-tools|--allowed-tools|--disallowedTools|--allowedTools|--agents|--json-schema|--tools|-n|--name|--agent|--debug-file|--max-budget-usd|--autocompact|--plugin-url|--permission-prompts|--environment|--betas|--file|--system-prompt-file|--append-system-prompt-file|--remote-control-session-name-prefix)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

# 只記啟動器實際填入的值；首次手動指定同一數字沒有標記。換成其他值時舊標記即失效。
cc_window_limit() {
  local name="$1" marker="CCP_DEFAULT_${1#CLAUDE_CODE_}" mode="${3:-default}" current previous
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    current="${(P)name-}"
    previous="${(P)marker-}"
  else
    current="${!name-}"
    previous="${!marker-}"
  fi
  if [[ -z "$current" || ( "$mode" == fixed && "$current" != "$2" ) ||
        ( "$mode" == gemini && "$current" == "$previous" ) ]]; then
    export "$name=$2" "$marker=$2"
  else
    export "$name=$current"
    [[ "$current" == "$previous" ]] || unset "$marker"
  fi
}

# 父模型不設定某欄時也要清掉過期來源，否則日後手動填回舊數字會被誤認為自動值。
cc_prune_window_markers() {
  [[ "${CLAUDE_CODE_MAX_OUTPUT_TOKENS-}" == "${CCP_DEFAULT_MAX_OUTPUT_TOKENS-}" ]] || unset CCP_DEFAULT_MAX_OUTPUT_TOKENS
  [[ "${CLAUDE_CODE_MAX_CONTEXT_TOKENS-}" == "${CCP_DEFAULT_MAX_CONTEXT_TOKENS-}" ]] || unset CCP_DEFAULT_MAX_CONTEXT_TOKENS
  [[ "${CLAUDE_CODE_AUTO_COMPACT_WINDOW-}" == "${CCP_DEFAULT_AUTO_COMPACT_WINDOW-}" ]] || unset CCP_DEFAULT_AUTO_COMPACT_WINDOW
}

# Only lower group/gemini-opus compaction while pplx-eng leads the group; once
# 1/3 expiry (or manual edit) removes pplx-eng, it returns to GEMINI_PRO_COMPACT.
_cc_gemini_opus_uses_pplx() {
  local providers="${MAGPIE_PROVIDERS_FILE:-$HOME/.magpie-machine/home/.config/magpie/providers.json}"
  [[ -f "$providers" ]] || return 1
  python3 - "$providers" <<'PY' 2>/dev/null
import json, sys
try:
    doc = json.load(open(sys.argv[1]))
    groups = doc.get("groups", [])
    if isinstance(groups, dict):
        groups = groups.values()
    g = next((x for x in groups if isinstance(x, dict) and x.get("id") == "gemini-opus"), None)
    members = g.get("members", []) if g else []
    sys.exit(0 if members and isinstance(members[0], str) and members[0].startswith("pplx-eng/") else 1)
except Exception:
    sys.exit(1)
PY
}

cc_gemini_window() {
  local table="$1" compact_tier="$2" output_tier="$3" model="$ANTHROPIC_MODEL"
  shift 3
  # 與模型表一樣採最後的 --model，但分隔符後的文字及其他旗標的值不是選模參數。
  while (( $# )); do
    case "$1" in
      --) break ;;
      --model) shift; model="${1:-$model}" ;;
      --model=*) model="${1#*=}" ;;
      *) if _cc_flag_takes_value "$1"; then shift; fi ;;
    esac
    if (( $# )); then shift; fi
  done
  case "$model" in
    fable) model="${ANTHROPIC_DEFAULT_FABLE_MODEL:-$model}" ;;
    opus) model="${ANTHROPIC_DEFAULT_OPUS_MODEL:-$model}" ;;
    sonnet) model="${ANTHROPIC_DEFAULT_SONNET_MODEL:-$model}" ;;
    haiku) model="${ANTHROPIC_DEFAULT_HAIKU_MODEL:-$model}" ;;
  esac
  model="${model%\[1m\]}"
  model="${model%%\(*}"
  case "${model%%:*}" in
    group/gemini-opus)
      if _cc_gemini_opus_uses_pplx; then
        _cc_apply_gemini_limits "$table" OPUS_PPLX PRO gemini
      else
        _cc_apply_gemini_limits "$table" PRO PRO gemini
      fi ;;
    group/gemini-fable|devin-plugin/gemini-4-neon|devin-plugin/gemini-4-carbon|group/gemini-pro|google/gemini-4-argon|agy-cli/gemini-4-neon|agy-cli/gemini-4-carbon|group/agy-tui-gemini-opus|group/agy-tui-gemini-fable|agy-tui/gemini-4-neon|agy-tui/gemini-4-carbon)
      _cc_apply_gemini_limits "$table" PRO PRO gemini ;;
    group/gemini-flash|agy-cli/gemini-4-hydrogen|group/agy-tui-gemini-flash|agy-tui/gemini-helium)
      _cc_apply_gemini_limits "$table" FLASH FLASH gemini ;;
    # 改選其他主模型時，沿用入口原本的缺值預設，也保留父層已填的值。
    *) _cc_apply_gemini_limits "$table" "$compact_tier" "$output_tier" default ;;
  esac
}

# 在每次呼叫時讀取資料，讓已載入函式的 shell 和派工預覽用同一版預設。
_cc_apply_gemini_limits() {
  local table="$1" compact_tier="$2" output_tier="$3" mode="$4" key value context='' compact='' output='' fallback_compact='' seen_compact=0
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    read -r value <<< "${value%%#*}"
    [[ "$value" =~ ^[0-9]+$ ]] || value=''
    case "$key" in
      GEMINI_CONTEXT) context="$value" ;;
      "GEMINI_${compact_tier}_COMPACT") compact="$value"; seen_compact=1 ;;
      "GEMINI_${output_tier}_COMPACT") fallback_compact="$value" ;;
      "GEMINI_${output_tier}_OUTPUT") output="$value" ;;
    esac
  done < "$table" || return 1
  if (( ! seen_compact )) && [[ "$compact_tier" != "$output_tier" ]]; then
    compact="$fallback_compact"
  fi
  if [[ -z "$context" || -z "$compact" || -z "$output" ]]; then
    printf 'Incomplete Gemini defaults: %s\n' "$table" >&2
    return 1
  fi
  cc_window_limit CLAUDE_CODE_MAX_OUTPUT_TOKENS "$output" "$mode"
  cc_window_limit CLAUDE_CODE_MAX_CONTEXT_TOKENS "$context" "$mode"
  cc_window_limit CLAUDE_CODE_AUTO_COMPACT_WINDOW "$compact" "$mode"
}

# 在子 shell 設 header，避免下一次啟動繼承本次的 fast 選擇。
cc_fast_run() (
  local -a prefix=()
  while (( $# > 0 )) && [[ "$1" != -- ]]; do
    prefix+=("$1")
    shift
  done
  if (( $# == 0 || ${#prefix[@]} == 0 )); then
    printf '%s\n' 'cc_fast_run: missing launcher or argument separator' >&2
    return 2
  fi
  shift

  # 清除從上層常駐服務或舊版 herdr 繼承的殘留 child-session 與舊 pane 變數，避免觸發 nested_marker 關閉 .jsonl 轉錄檔寫入。
  unset CLAUDECODE CLAUDE_PID CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID \
    CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN CODEX_COMPANION_SESSION_ID
  [[ -n "${HC_TERMINAL_ID:-}" ]] && unset HERDR_ENV HERDR_PANE_ID HERDR_TAB_ID HERDR_WORKSPACE_ID HERDR_SOCKET_PATH
  export CLAUDE_CODE_FORCE_SESSION_PERSISTENCE=1

  # 分隔啟動器預設參數與使用者參數，不誤吞 prompt 裡的 -fast / -bot。
  local bot_selected=0
  while [[ "${1:-}" == -fast || "${1:-}" == --fast || "${1:-}" == -bot || "${1:-}" == --bot ]]; do
    if [[ "$1" == -bot || "$1" == --bot ]]; then
      shift
      bot_selected=1
      continue
    fi
    shift
    case $'\n'"${ANTHROPIC_CUSTOM_HEADERS:-}"$'\n' in
      *$'\nX-CCP-Fast: 1\n'*) ;;
      *)
        local headers="${ANTHROPIC_CUSTOM_HEADERS:-}"
        [[ -z "$headers" ]] || headers+=$'\n'
        export ANTHROPIC_CUSTOM_HEADERS="${headers}X-CCP-Fast: 1"
        ;;
    esac
  done
  if [[ "${1:-}" == -* && "${1:-}" != -- && "${1:-}" != -p && "${1:-}" != --print ]] && ! _cc_flag_takes_value "${1:-}"; then
    if [[ "${2:-}" == -bot || "${2:-}" == --bot ]]; then
      bot_selected=1
      set -- "$1" "${@:3}"
    fi
  fi
  if (( bot_selected )); then
    export PERSONAL_BOT_SESSION=1
    local bot_bin="${PERSONAL_BOT_BIN:-$HOME/Desktop/projects/personal-bot/bin/personal-bot}"
    if [[ ( -n "${HERDR_PANE_ID:-}" || -n "${HC_TERMINAL_ID:-}" ) && -x "$bot_bin" ]]; then
      "$bot_bin" register-session >/dev/null 2>&1 || true
    fi
  fi
  "${prefix[@]}" "$@"
)
