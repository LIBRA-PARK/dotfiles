#!/usr/bin/env bash
#
# dotfiles — macOS 개발 환경 설정 (TUI)
#
#   ./dotfiles.sh                     # 무엇을 설정할지 차례로 묻고 실행
#
# 명령을 직접 줄 수도 있다. 옵션은 하위 스크립트에 그대로 넘긴다.
#   ./dotfiles.sh setup [옵션]        # 초기 세팅 체크리스트 (scripts/macos/setup.sh)
#   ./dotfiles.sh ai [옵션]           # Claude Code · Codex · Antigravity (scripts/lib/ai-cli.sh)
#   ./dotfiles.sh font [옵션]         # 폰트 설치/확인 (scripts/lib/font.sh)
#   ./dotfiles.sh theme [테마] [옵션] # 테마 적용 (scripts/lib/theme.sh)
#   ./dotfiles.sh themes-index        # themes/README.md 인덱스 갱신
#   ./dotfiles.sh status              # 설치 상태 한눈에 보기
#
# macOS 기본 bash 3.2 에서 동작하도록 연관배열/mapfile 등은 쓰지 않는다.

set -uo pipefail

# 심볼릭 링크로 실행해도(예: ~/.local/bin/dotfiles) 레포 위치를 찾는다.
_self="${BASH_SOURCE[0]}"
while [[ -L "$_self" ]]; do
  _dir="$(cd "$(dirname "$_self")" && pwd)"
  _self="$(readlink "$_self")"
  [[ "$_self" == /* ]] || _self="$_dir/$_self"
done
_root="$(cd "$(dirname "$_self")" && pwd)"

# shellcheck source=scripts/lib/common.sh
source "$_root/scripts/lib/common.sh"
# shellcheck source=scripts/lib/ui.sh
source "$SCRIPTS_DIR/lib/ui.sh"

SETUP_SH="$SCRIPTS_DIR/macos/setup.sh"
AI_SH="$SCRIPTS_DIR/lib/ai-cli.sh"
FONT_SH="$SCRIPTS_DIR/lib/font.sh"
THEME_SH="$SCRIPTS_DIR/lib/theme.sh"
INDEX_SH="$SCRIPTS_DIR/lib/themes-index.sh"

# ------------------------------------------------------------- 명령 직접 실행 --

script_for() {
  case "$1" in
    setup)        printf '%s\n' "$SETUP_SH" ;;
    ai)           printf '%s\n' "$AI_SH" ;;
    font)         printf '%s\n' "$FONT_SH" ;;
    theme)        printf '%s\n' "$THEME_SH" ;;
    themes-index) printf '%s\n' "$INDEX_SH" ;;
    *)            return 1 ;;
  esac
}

dispatch() {
  local cmd="$1" script
  shift
  if [[ "$cmd" == "status" ]]; then show_status; return 0; fi
  script="$(script_for "$cmd")" || { fail "알 수 없는 명령: $cmd (--help 참고)"; return 1; }
  bash "$script" "$@"
}

show_status() {
  bash "$SETUP_SH" --list
  bash "$SETUP_SH" --links
  bash "$AI_SH" --list
  bash "$FONT_SH" --list
  bash "$THEME_SH" --list
}

# ------------------------------------------------------------------ 마법사 --
# 1 항목 고르기 → 2 세부 선택 → 3 실행 방식 → 4 확인 → 실행
# 답은 아래 W_* 에 모은다.

W_KEYS=""          # setup 항목 key (쉼표 구분)
W_LABELS=""        # 확인 화면에 보일 setup 항목 라벨 (줄 단위)
W_AI=""            # AI CLI key (쉼표 구분). 비면 없는 것 전부
W_AI_UPDATE=false  # 이미 설치된 AI CLI 를 골랐으면 다시 설치
W_P10K=""          # Powerlevel10k 스타일 key
W_P10K_NAME=""     # 확인 화면에 보일 스타일 이름
W_THEME=""         # 테마 이름. 테마를 고르면 먼저 "?" 로 표시해 둔다
W_THEME_APPS=""    # 테마를 적용할 앱 key (쉼표 구분)
W_THEME_NAMES=""   # 확인 화면에 보일 앱 이름
W_DRY=false

# 마법사 화면 위쪽: 제목 박스와 진행 표시줄. 고르기 화면이 키를 누를 때마다 이것부터 다시 그린다.
SCREEN_STEP=1
SCREEN_TEXT=""
_screen_head() {
  ui_title "Mac 설정하기" "$SCREEN_TEXT"
  ui_steps "$SCREEN_STEP" "항목" "세부 선택" "실행 방식" "확인"
}

# screen "<번호>/4  <질문>" — 화면을 지우고 위쪽을 그린다.
screen() {
  SCREEN_STEP="${1%%/*}"
  SCREEN_TEXT="${1#*  }"
  printf '\033[H\033[2J' >/dev/tty
  _screen_head
}

has_key() { [[ ",$W_KEYS," == *",$1,"* ]]; }

# 줄 목록(picked)에 정확히 같은 줄이 있는지
picked_has() { printf '%s\n' "$1" | grep -qxF -- "$2"; }

# 1/4 — 설치·설정할 항목. 아직 설치되지 않은 항목을 미리 골라 둔다.
ask_tasks() {
  local key label desc inst disp picked i
  local keys=() labels=() displays=() pre=""

  while IFS='|' read -r key label desc inst; do
    [[ -n "$key" ]] || continue
    disp="$label — ${desc//, / · }"
    [[ "$inst" == "1" ]] && disp="$disp  [설치됨]"
    keys+=("$key"); labels+=("$label"); displays+=("$disp")
    [[ "$inst" == "1" ]] || pre="$pre$disp"$'\n'
  done < <(bash "$SETUP_SH" --items)

  keys+=("@theme"); labels+=("테마 적용")
  displays+=("테마 적용 — Cursor · Ghostty · Orca 에 같은 색 테마")

  screen "1/4  무엇을 설정할까요?  (설치되지 않은 항목이 미리 골라져 있습니다)"
  local UI_SCREEN=_screen_head
  picked="$(ui_choose_multi "설정할 항목" "$pre" "${displays[@]}")" || return 1
  [[ -n "$picked" ]] || { warn "고른 항목이 없습니다."; return 1; }

  W_KEYS=""; W_LABELS=""; W_THEME=""
  for ((i = 0; i < ${#keys[@]}; i++)); do
    picked_has "$picked" "${displays[$i]}" || continue
    case "${keys[$i]}" in
      @theme) W_THEME="?" ;;
      *)      W_KEYS="$W_KEYS${W_KEYS:+,}${keys[$i]}"
              W_LABELS="$W_LABELS${labels[$i]}"$'\n' ;;
    esac
  done
  return 0
}

# 2/4 — AI CLI 를 골랐으면 어떤 것을 설치할지
ask_ai() {
  W_AI=""; W_AI_UPDATE=false
  has_key ai || return 0

  local key label inst disp picked i keys=() insts=() displays=() pre=""
  while IFS='|' read -r key label inst; do
    [[ -n "$key" ]] || continue
    disp="$label"
    [[ "$inst" == "1" ]] && disp="$disp  [설치됨 · 고르면 업데이트]"
    keys+=("$key"); insts+=("$inst"); displays+=("$disp")
    [[ "$inst" == "1" ]] || pre="$pre$disp"$'\n'
  done < <(bash "$AI_SH" --items)

  screen "2/4  어떤 AI CLI 를 설치할까요?"
  local UI_SCREEN=_screen_head
  picked="$(ui_choose_multi "AI CLI" "$pre" "${displays[@]}")" || return 1

  for ((i = 0; i < ${#keys[@]}; i++)); do
    picked_has "$picked" "${displays[$i]}" || continue
    W_AI="$W_AI${W_AI:+,}${keys[$i]}"
    [[ "${insts[$i]}" == "1" ]] && W_AI_UPDATE=true
  done

  # 하나도 고르지 않으면 AI CLI 항목을 뺀다.
  if [[ -z "$W_AI" ]]; then
    W_KEYS="$(printf '%s' ",$W_KEYS," | sed 's/,ai,/,/; s/^,//; s/,$//')"
    W_LABELS="$(printf '%s' "$W_LABELS" | grep -vxF 'AI CLI')"$'\n'
  fi
  return 0
}

# 2/4 — Powerlevel10k 를 골랐으면 프롬프트 스타일
ask_p10k() {
  W_P10K=""; W_P10K_NAME=""
  has_key p10k || return 0

  local key name desc picked i keys=() names=() displays=()
  while IFS='|' read -r key name desc; do
    [[ -n "$key" ]] || continue
    keys+=("$key"); names+=("$name"); displays+=("$name — $desc")
  done < <(bash "$SETUP_SH" --p10k-styles)

  screen "2/4  터미널 프롬프트를 어떤 스타일로 할까요?  (나중에 p10k configure 로 바꿀 수 있습니다)"
  local UI_SCREEN=_screen_head
  picked="$(ui_choose "Powerlevel10k 스타일" "${displays[@]}")" || return 1
  for ((i = 0; i < ${#keys[@]}; i++)); do
    [[ "$picked" == "${displays[$i]}" ]] || continue
    W_P10K="${keys[$i]}"; W_P10K_NAME="${names[$i]}"
  done
  return 0
}

# 2/4 — 테마를 골랐으면 어떤 테마를 어느 앱에
ask_theme() {
  W_THEME_APPS=""; W_THEME_NAMES=""
  [[ -n "$W_THEME" ]] || return 0

  screen "2/4  어떤 테마를 적용할까요?"
  # shellcheck disable=SC2046  # 테마 이름에는 공백이 없다
  local UI_SCREEN=_screen_head
  W_THEME="$(ui_choose "테마" $(bash "$THEME_SH" --names))" || return 1

  local key name method disp picked i keys=() names=() displays=() pre=""
  while IFS='|' read -r key name method; do
    [[ -n "$key" ]] || continue
    case "$method" in
      orca-plugin) disp="$name — 플러그인 설치 후 Orca 설정에서 선택" ;;
      manual)      disp="$name — 안내만 출력 (직접 적용)" ;;
      *)           disp="$name" ;;
    esac
    keys+=("$key"); names+=("$name"); displays+=("$disp")
    pre="$pre$disp"$'\n'
  done < <(bash "$THEME_SH" --apps "$W_THEME")

  ((${#keys[@]} > 0)) || { warn "$W_THEME 테마를 지원하는 앱이 없습니다."; W_THEME=""; return 0; }

  screen "2/4  $W_THEME 테마를 어느 앱에 적용할까요?"
  local UI_SCREEN=_screen_head
  picked="$(ui_choose_multi "적용할 앱" "$pre" "${displays[@]}")" || return 1
  for ((i = 0; i < ${#keys[@]}; i++)); do
    picked_has "$picked" "${displays[$i]}" || continue
    W_THEME_APPS="$W_THEME_APPS${W_THEME_APPS:+,}${keys[$i]}"
    W_THEME_NAMES="$W_THEME_NAMES${W_THEME_NAMES:+, }${names[$i]}"
  done
  [[ -n "$W_THEME_APPS" ]] || W_THEME=""
  return 0
}

# 3/4 — 바로 실행할지, 미리보기만 할지
ask_mode() {
  local m
  screen "3/4  어떻게 실행할까요?"
  local UI_SCREEN=_screen_head
  m="$(ui_choose "실행 방식" \
    "바로 실행" \
    "미리보기만 — 실행할 명령만 보여 주고 아무것도 바꾸지 않습니다")" || return 1
  if [[ "$m" == "바로 실행" ]]; then W_DRY=false; else W_DRY=true; fi
}

# 4/4 — 고른 내용을 보여 주고 확인받는다.
confirm_plan() {
  local line
  screen "4/4  이대로 진행할까요?"
  {
    if [[ -n "$W_KEYS" ]]; then
      printf '  %s설치 · 설정%s\n' "$C_BOLD" "$C_RESET"
      while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        if [[ "$line" == "AI CLI" && -n "$W_AI" ]]; then
          line="$line ($W_AI$($W_AI_UPDATE && printf ' · 설치된 것은 업데이트'))"
        fi
        [[ "$line" == "Powerlevel10k" && -n "$W_P10K_NAME" ]] && line="$line (스타일: $W_P10K_NAME)"
        printf '    • %s\n' "$line"
      done <<<"$W_LABELS"
    fi
    if [[ -n "$W_THEME" ]]; then
      printf '  %s테마%s\n    • %s → %s\n' "$C_BOLD" "$C_RESET" "$W_THEME" "$W_THEME_NAMES"
    fi

    printf '\n'
    if $W_DRY; then
      printf '  %s미리보기만 합니다. 아무것도 바뀌지 않습니다.%s\n' "$C_DIM" "$C_RESET"
    else
      has_key xcode    && printf '  %s!%s Xcode 설치 창이 뜨면 끝날 때까지 기다립니다.\n' "$C_YELLOW" "$C_RESET"
      { has_key homebrew || has_key shell; } \
        && printf '  %s!%s Homebrew 설치·기본 셸 변경 중에 Mac 비밀번호를 물을 수 있습니다.\n' "$C_YELLOW" "$C_RESET"
      has_key macos    && printf '  %s!%s macOS 기본 설정은 키 반복 속도 · Finder 숨김 파일 · Dock 자동 숨김 · 스크린샷 위치를 바꿉니다.\n' "$C_YELLOW" "$C_RESET"
      has_key p10k && ! has_key dotfiles \
        && printf '  %s!%s Powerlevel10k 는 ~/.zshrc 가 이 레포로 링크돼 있어야 켜집니다. 아직이면 dotfiles 링크도 고르세요.\n' "$C_YELLOW" "$C_RESET"
      has_key dotfiles && printf '  %s!%s 기존 설정 파일은 .bak.<시각> 으로 백업한 뒤 이 레포로 링크합니다. (%s)\n' "$C_YELLOW" "$C_RESET" "${DOTFILES_DIR/#$HOME/~}"
    fi
    printf '\n'
  } >/dev/tty
  ui_confirm "진행할까요?"
}

# 고른 순서대로 실행한다. 설치(폰트·링크 포함)가 먼저 끝나야 테마가 링크된 설정 파일에 들어간다.
run_plan() {
  local dry=() results="" rc
  $W_DRY && dry=(--dry-run)

  printf '\033[H\033[2J' >/dev/tty
  if $W_DRY; then ui_title "Mac 설정하기" "미리보기 중 · 실제로는 아무것도 바꾸지 않습니다"
  else            ui_title "Mac 설정하기" "실행 중 · 끝나면 결과를 모아서 보여 줍니다"; fi
  if [[ -n "$W_KEYS" ]]; then
    DOTFILES_AI_ONLY="$W_AI" DOTFILES_AI_UPDATE="$W_AI_UPDATE" DOTFILES_P10K_STYLE="$W_P10K" \
      bash "$SETUP_SH" --only "$W_KEYS" ${dry[@]+"${dry[@]}"}
    rc=$?
    results="$results$( ((rc == 0)) && printf 'ok' || printf 'fail')|설치 · 설정"$'\n'
  fi
  if [[ -n "$W_THEME" ]]; then
    bash "$THEME_SH" "$W_THEME" --only "$W_THEME_APPS" ${dry[@]+"${dry[@]}"}
    rc=$?
    results="$results$( ((rc == 0)) && printf 'ok' || printf 'fail')|테마 ($W_THEME)"$'\n'
  fi

  step "전체 결과"
  local state what
  while IFS='|' read -r state what; do
    [[ -n "$state" ]] || continue
    if [[ "$state" == "ok" ]]; then ok "$what"; else fail "$what ${C_DIM}(위 출력 참고)${C_RESET}"; fi
  done <<<"$results"
  $W_DRY && info "${C_DIM}미리보기였습니다. 실제로 실행하려면 다시 고르고 '바로 실행' 을 선택하세요.${C_RESET}"
  $W_DRY || info "새 터미널을 열어 확인하세요."
}

wizard() {
  ask_tasks  || return 0
  ask_ai     || return 0
  ask_p10k   || return 0
  ask_theme  || return 0
  [[ -n "$W_KEYS" || -n "$W_THEME" ]] || { warn "실행할 항목이 없습니다."; return 0; }
  ask_mode   || return 0
  confirm_plan || { info "취소했습니다."; return 0; }
  run_plan
}

# ------------------------------------------------------------------- 메뉴 --

M_SETUP="Mac 설정하기 — 설치하고 설정할 것을 고릅니다"
M_STATUS="설치 상태 보기"
M_INDEX="테마 인덱스 갱신 — themes/ 를 고친 뒤 (레포 관리용)"
M_QUIT="종료"

# 첫 화면 로고 아래에 보일 한 줄: 설치 현황과 레포 위치
menu_summary() {
  local key label desc inst done=0 total=0
  while IFS='|' read -r key label desc inst; do
    [[ -n "$key" ]] || continue
    total=$((total + 1)); [[ "$inst" == "1" ]] && done=$((done + 1))
  done < <(bash "$SETUP_SH" --items)
  printf '%s✓ %d 설치됨%s  %s○ %d 남음%s   %s%s · %s%s' \
    "$U_OK" "$done" "$C_RESET" "$U_FAINT" $((total - done)) "$C_RESET" \
    "$U_MUTED" "macOS 개발 환경 설정" "${DOTFILES_DIR/#$HOME/~}" "$C_RESET"
}

# 메뉴 화면 위쪽. 설치 현황은 메뉴에 들어올 때 한 번만 계산해 둔다. (키마다 다시 세면 느리다)
MENU_SUMMARY=""
_menu_head() { ui_banner "$MENU_SUMMARY"; }

# 작업 화면: 화면을 지우고 제목 박스를 그린다.
page() {
  printf '\033[H\033[2J' >/dev/tty
  ui_title "$1" "${2:-}"
}

run_menu() {
  local choice UI_SCREEN=_menu_head
  while :; do
    MENU_SUMMARY="$(menu_summary)"
    choice="$(ui_choose "무엇을 할까요?" "$M_SETUP" "$M_STATUS" "$M_INDEX" "$M_QUIT")" || break
    case "$choice" in
      "$M_SETUP")  wizard ;;
      "$M_STATUS") page "설치 상태" "초기 세팅 · AI CLI · 폰트 · 테마"; show_status ;;
      "$M_INDEX")  page "테마 인덱스 갱신" "themes/ 구조를 읽어 themes/README.md 의 표를 다시 만듭니다"; bash "$INDEX_SH" ;;
      *)           break ;;
    esac
    ui_pause "아무 키나 누르면 처음 화면으로 돌아갑니다..."
  done
}

main() {
  [[ "$(uname -s)" == "Darwin" ]] || die "이 저장소는 macOS 전용입니다. (현재: $(uname -s))"
  case "${1:-}" in
    -h|--help) usage_from "$_self" 13; exit 0 ;;
    "")
      if [[ -t 1 ]] && (exec 3</dev/tty) 2>/dev/null; then
        run_menu
      else
        die "대화형 터미널이 아닙니다. 명령을 직접 지정하세요. (--help 참고)"
      fi ;;
    *) dispatch "$@" || exit $? ;;
  esac
}

main "$@"
