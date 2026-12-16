#!/usr/bin/env bash
#
# AI 코딩 CLI 설치 (Claude Code · Codex · Antigravity)
#
#   bash scripts/lib/ai-cli.sh                    # 아직 없는 CLI 를 전부 설치
#   bash scripts/lib/ai-cli.sh --only codex,agy   # 일부만 설치
#   bash scripts/lib/ai-cli.sh --update           # 이미 있어도 설치 스크립트를 다시 실행 (claude, codex)
#   bash scripts/lib/ai-cli.sh --dry-run          # 실제 변경 없이 실행 내용만 출력
#   bash scripts/lib/ai-cli.sh --list             # 항목과 현재 설치 상태만 확인
#   bash scripts/lib/ai-cli.sh --items            # key|라벨|설치됨(1/0) 으로 출력 (dotfiles.sh 용)
#
# 각 CLI 의 공식 설치 스크립트를 내려받아 실행한다. 셋 다 ~/.local/bin 에 설치된다.
# 여러 번 실행해도 안전(idempotent)합니다. 이미 설치된 CLI 는 건너뜁니다.
# macOS 기본 bash 3.2 에서 동작하도록 연관배열/mapfile 등은 쓰지 않습니다.

set -uo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

BIN_DIR="$HOME/.local/bin"
LIST_ONLY=false
UPDATE=false
ONLY_KEYS=""

# key|라벨|실행 파일|설치 스크립트 URL|실행 셸
# 셸은 공식 안내의 `curl ... | <셸>` 과 같게 둔다.
ITEMS=(
  "claude|Claude Code|claude|https://claude.ai/install.sh|bash"
  "codex|Codex|codex|https://chatgpt.com/codex/install.sh|sh"
  "agy|Antigravity|agy|https://antigravity.google/cli/install.sh|bash"
)

# item_field <항목> <번호>   (1 key, 2 라벨, 3 실행 파일, 4 URL, 5 셸)
item_field() { printf '%s\n' "$1" | cut -d'|' -f"$2"; }

# PATH 에 없어도 ~/.local/bin 에 있으면 설치된 것으로 본다. (설치 직후 새 셸을 열기 전)
installed_path() {
  local bin="$1"
  if has "$bin"; then command -v "$bin"
  elif [[ -x "$BIN_DIR/$bin" ]]; then printf '%s\n' "$BIN_DIR/$bin"
  else return 1; fi
}

version_of() {
  local path
  path="$(installed_path "$1")" || return 1
  "$path" --version 2>/dev/null | head -n 1
}

# 설치 스크립트를 임시 파일로 받아 실행한다. (curl | sh 와 같지만 다운로드 실패를 먼저 잡는다)
# dry-run 에서는 네트워크를 타지 않는다.
run_installer() {
  local url="$1" shell="$2" tmp rc
  if $DRY_RUN; then
    printf '    %s[dry-run]%s curl -fsSL %s | %s\n' "$C_DIM" "$C_RESET" "$url" "$shell"
    return 0
  fi
  tmp="$(mktemp)" || return 1
  if ! curl -fsSL "$url" -o "$tmp"; then
    rm -f "$tmp"; warn "다운로드 실패: $url"; return 1
  fi
  # Codex 설치 스크립트는 끝에 "Start Codex now?" 를 묻는다. 여러 개를 이어서 설치하므로 묻지 않게 한다.
  CODEX_NON_INTERACTIVE=1 "$shell" "$tmp"
  rc=$?
  rm -f "$tmp"
  return $rc
}

install_one() {
  local entry="$1" label bin url shell path
  label="$(item_field "$entry" 2)"
  bin="$(item_field "$entry" 3)"
  url="$(item_field "$entry" 4)"
  shell="$(item_field "$entry" 5)"

  if path="$(installed_path "$bin")"; then
    # agy 설치 스크립트는 이미 있으면 그냥 끝나고, 스스로 백그라운드 업데이트한다.
    if ! $UPDATE || [[ "$bin" == "agy" ]]; then
      skip "이미 설치됨 ${C_DIM}($path · $(version_of "$bin" || echo '버전 확인 불가'))${C_RESET}"
      return 0
    fi
    info "다시 설치합니다 (--update)"
  fi

  run_installer "$url" "$shell" || { fail "$label 설치 실패"; return 1; }
  $DRY_RUN && return 0

  if path="$(installed_path "$bin")"; then
    ok "$label 설치 완료 ${C_DIM}($path · $(version_of "$bin" || echo '버전 확인 불가'))${C_RESET}"
  else
    warn "설치 스크립트는 끝났지만 '$bin' 을 찾지 못했습니다. 위 출력을 확인하세요."
    return 1
  fi
}

# ~/.local/bin 이 PATH 에 없으면 새 셸에서 명령을 못 찾는다. 설치 스크립트가 셸 설정에 넣지만 확인해 둔다.
path_notice() {
  case ":$PATH:" in
    *":$BIN_DIR:"*) return 0 ;;
  esac
  warn "$BIN_DIR 이 현재 PATH 에 없습니다. 새 터미널을 열거나 아래 줄을 ~/.zprofile 에 추가하세요."
  info "export PATH=\"\$HOME/.local/bin:\$PATH\""
}

# -------------------------------------------------------------------- main --

selected() {
  local key="$1"
  [[ -z "$ONLY_KEYS" ]] || [[ ",$ONLY_KEYS," == *",$key,"* ]]
}

print_list() {
  local entry key bin path mark state
  printf '%sAI CLI%s\n\n' "$C_BOLD" "$C_RESET"
  for entry in "${ITEMS[@]}"; do
    key="$(item_field "$entry" 1)"
    bin="$(item_field "$entry" 3)"
    if path="$(installed_path "$bin")"; then
      mark="${C_GREEN}✓${C_RESET}"; state="$path · $(version_of "$bin" || echo '버전 확인 불가')"
    else
      mark="${C_DIM}·${C_RESET}"; state="미설치"
    fi
    printf '  %s %-8s %-12s %s%s%s\n' "$mark" "$key" "$(item_field "$entry" 2)" "$C_DIM" "$state" "$C_RESET"
  done
  printf '\n  --only 로 항목을 지정할 수 있습니다. 예) --only claude,codex\n\n'
}

print_items() {
  local entry inst
  for entry in "${ITEMS[@]}"; do
    inst=0; installed_path "$(item_field "$entry" 3)" >/dev/null && inst=1
    printf '%s|%s|%s\n' "$(item_field "$entry" 1)" "$(item_field "$entry" 2)" "$inst"
  done
}

usage() { usage_from "${BASH_SOURCE[0]}" 15; }

main() {
  while (($#)); do
    case "$1" in
      -n|--dry-run) DRY_RUN=true ;;
      -l|--list)    LIST_ONLY=true ;;
      --items)      print_items; exit 0 ;;
      -u|--update)  UPDATE=true ;;
      -o|--only)    shift; ONLY_KEYS="${1:-}"; [[ -n "$ONLY_KEYS" ]] || die "--only 에 항목이 필요합니다." ;;
      --only=*)     ONLY_KEYS="${1#*=}" ;;
      -h|--help)    usage; exit 0 ;;
      *)            die "알 수 없는 옵션: $1" ;;
    esac
    shift
  done

  [[ "$(uname -s)" == "Darwin" ]] || die "이 스크립트는 macOS 전용입니다. (현재: $(uname -s))"

  local entry key wanted found
  for wanted in $(printf '%s' "$ONLY_KEYS" | tr ',' ' '); do
    found=false
    for entry in "${ITEMS[@]}"; do
      [[ "$(item_field "$entry" 1)" == "$wanted" ]] && found=true
    done
    $found || die "알 수 없는 항목: $wanted (claude, codex, agy 중에서)"
  done

  $LIST_ONLY && { print_list; exit 0; }
  has curl || die "curl 이 필요합니다."
  $DRY_RUN && warn "dry-run 모드: 실제로 아무것도 변경하지 않습니다."

  local done_list="" fail_list=""
  for entry in "${ITEMS[@]}"; do
    key="$(item_field "$entry" 1)"
    selected "$key" || continue
    step "$(item_field "$entry" 2)  ${C_DIM}($key)${C_RESET}"
    if install_one "$entry"; then
      done_list="$done_list $key"
    else
      fail_list="$fail_list $key"
    fi
  done

  step "요약"
  if $DRY_RUN; then
    [[ -n "$done_list" ]] && ok "실행 예정:$done_list"
  else
    [[ -n "$done_list" ]] && ok "완료:$done_list"
  fi
  if [[ -n "$fail_list" ]]; then
    fail "실패:$fail_list"
    warn "실패한 항목만 다시 시도: --only $(printf '%s' "${fail_list# }" | tr ' ' ',')"
  fi
  $DRY_RUN || path_notice
  printf '\n'
  [[ -z "$fail_list" ]]
}

main "$@"
