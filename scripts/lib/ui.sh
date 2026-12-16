#!/usr/bin/env bash
#
# scripts/ 공용 TUI 컴포넌트. common.sh 다음에 source 한다. 단독 실행하지 않는다.
#
#   ui_banner   [부제]                          ASCII 아트 로고 (첫 화면)
#   ui_title    <제목> [부제]                   둥근 테두리 제목 박스
#   ui_steps    <현재 번호> <단계 이름>...      진행 표시줄  ● 항목 ── ◉ 세부 ── ○ 확인
#   ui_choose   <헤더> <항목>...                하나 고르기     → 고른 항목을 stdout
#   ui_choose_multi <헤더> <기본선택> <항목>... 여러 개 고르기 → 고른 항목들을 줄 단위로 stdout
#                                               (기본선택: 항목을 줄바꿈으로 이은 문자열)
#   ui_confirm  <질문>                          예/아니오 (←/→) → 종료코드 0/1
#   ui_pause    [안내문]                        아무 키 대기
#
# 외부 도구 없이 순수 bash 로 그린다. 새 머신(Homebrew 도 없는 상태)에서 바로 동작해야 하기 때문이다.
# 한글 폭(2칸) 계산에만 macOS 기본 perl 을 쓰고, 없으면 글자 수로 대신한다.
#
# 항목은 "이름 — 설명  [태그]" 모양이면 이름은 밝게, 설명은 흐리게, 태그는 초록으로 그린다.
# 돌려주는 값은 항상 원래 문자열 그대로다.
#
# 고르기 화면은 UI_SCREEN 에 위쪽(제목 · 진행 표시줄 등)을 그리는 명령을 주면, 키를 누를 때마다
# 맨 위부터 화면 전체를 다시 그린다. 목록이 길거나 창이 스크롤돼도 화면이 어긋나지 않는다.
#   local UI_SCREEN='ui_title "제목" "부제"'
#   picked="$(ui_choose "헤더" 가 나 다)"
# UI_SCREEN 이 없으면 목록 부분만 제자리에서 다시 그린다.
#
# 취소(esc, q, ctrl+c)하면 고르기 함수는 1 을 반환한다.
# 화면은 /dev/tty 에 그리므로 $(...) 로 결과를 받아도 된다.

[[ -n "${_DOTFILES_UI_LOADED:-}" ]] && return 0
_DOTFILES_UI_LOADED=1

# 256색. 색을 끈 환경(파이프 등)에서는 common.sh 처럼 비운다.
if [[ -n "${C_RESET:-}" ]]; then
  U_ACCENT=$'\033[38;5;111m'   # 하늘색
  U_BORDER=$'\033[38;5;60m'
  U_MUTED=$'\033[38;5;245m'
  U_FAINT=$'\033[38;5;240m'
  U_OK=$'\033[38;5;114m'
else
  U_ACCENT=""; U_BORDER=""; U_MUTED=""; U_FAINT=""; U_OK=""
fi

# ------------------------------------------------------------------ 공용 --

# 화면에 보이는 폭. 한글 등 전각 문자는 2칸으로 센다.
_ui_width() {
  if has perl; then
    perl -CSA -e 'my $w = 0; $w += /\p{East_Asian_Width=Wide}|\p{East_Asian_Width=Fullwidth}/ ? 2 : 1 for split //, $ARGV[0]; print $w' -- "$1"
  else
    printf '%s' "${#1}"
  fi
}

_ui_repeat() { local i; for ((i = 0; i < $2; i++)); do printf '%s' "$1"; done; }

_ui_term_cols() {
  local c
  c="$(stty size </dev/tty 2>/dev/null | awk '{print $2}')"
  if [[ "$c" =~ ^[0-9]+$ ]] && ((c > 20)); then printf '%s' "$c"; else printf '80'; fi
}

# 줄바꿈을 막아 긴 줄이 다음 줄로 넘어가 다시 그리기가 어긋나지 않게 한다.
_ui_nowrap() { printf '\033[?7l' >/dev/tty; }
_ui_wrap()   { printf '\033[?7h' >/dev/tty; }

# 항목 한 줄을 색으로 꾸민다. _ui_fmt <항목> <커서 줄이면 1>
_ui_fmt() {
  local item="$1" cur="$2" name desc="" tag=""
  if [[ "$item" == *"  ["*"]" ]]; then
    tag="[${item##*  [}"
    item="${item%  \[*}"
  fi
  name="$item"
  if [[ "$item" == *" — "* ]]; then
    name="${item%% — *}"
    desc="${item#* — }"
  fi
  if [[ "$cur" == "1" ]]; then
    printf '%s%s%s' "$C_BOLD$U_ACCENT" "$name" "$C_RESET"
  else
    printf '%s' "$name"
  fi
  [[ -n "$desc" ]] && printf '  %s%s%s' "$U_MUTED" "$desc" "$C_RESET"
  [[ -n "$tag" ]]  && printf '  %s%s%s' "$U_OK" "$tag" "$C_RESET"
  return 0
}

# 화면을 그리기 시작한다. UI_SCREEN 이 있으면 화면을 지우고 위쪽을 그린다.
_ui_paint_begin() {
  [[ -n "${UI_SCREEN:-}" ]] || return 0
  printf '\033[H\033[2J' >/dev/tty
  eval "$UI_SCREEN"
}

# 키를 누른 뒤 다시 그릴 자리로 간다. <목록이 차지하는 줄 수>
# UI_SCREEN 이 있으면 맨 위로 가서 위쪽부터 덮어 그린다. (지우고 그리면 깜빡이므로 덮어쓴다)
_ui_paint_again() {
  if [[ -n "${UI_SCREEN:-}" ]]; then
    printf '\033[H' >/dev/tty
    eval "$UI_SCREEN"
  else
    printf '\033[%dA' "$1" >/dev/tty
  fi
}

# 다 그린 뒤 그 아래에 남은 이전 화면을 지운다.
_ui_paint_end() { printf '\033[J' >/dev/tty; }

_ui_choose_end() { _ui_wrap; printf '\033[?25h' >/dev/tty; trap - EXIT INT TERM; }

# 키 하나를 읽는다. 방향키(ESC [ A 등)는 한 덩어리로 돌려준다.
_ui_key() {
  local k rest
  IFS= read -rsn1 k </dev/tty || return 1
  if [[ "$k" == $'\033' ]]; then
    IFS= read -rsn2 -t 1 rest </dev/tty
    k="$k${rest:-}"
  fi
  printf '%s' "$k"
}

# ----------------------------------------------------------------- 로고 --

# 첫 화면 로고. 줄마다 색을 바꿔 그라데이션을 준다.
ui_banner() {
  local sub="${1:-}" i
  local colors=(117 111 147 141 183 182)
  local rows=(
    '██████╗  ██████╗ ████████╗███████╗██╗██╗     ███████╗███████╗'
    '██╔══██╗██╔═══██╗╚══██╔══╝██╔════╝██║██║     ██╔════╝██╔════╝'
    '██║  ██║██║   ██║   ██║   █████╗  ██║██║     █████╗  ███████╗'
    '██║  ██║██║   ██║   ██║   ██╔══╝  ██║██║     ██╔══╝  ╚════██║'
    '██████╔╝╚██████╔╝   ██║   ██║     ██║███████╗███████╗███████║'
    '╚═════╝  ╚═════╝    ╚═╝   ╚═╝     ╚═╝╚══════╝╚══════╝╚══════╝'
  )
  {
    printf '\n'
    if (($(_ui_term_cols) >= 66)); then
      for ((i = 0; i < ${#rows[@]}; i++)); do
        if [[ -n "${C_RESET:-}" ]]; then
          printf '   \033[38;5;%sm%s%s\n' "${colors[$i]}" "${rows[$i]}" "$C_RESET"
        else
          printf '   %s\n' "${rows[$i]}"
        fi
      done
    else
      # 좁은 창에서는 로고 대신 한 줄 제목
      printf '   %s◆ dotfiles%s\n' "$C_BOLD$U_ACCENT" "$C_RESET"
    fi
    [[ -n "$sub" ]] && printf '\n   %s\n' "$sub"
    printf '\n'
  } >/dev/tty
}

# ------------------------------------------------------------------- 제목 --

# ╭──────────────────────╮
# │  제목                 │
# │  부제                 │
# ╰──────────────────────╯
ui_title() {
  local title="$1" sub="${2:-}" w tw sw inner
  tw="$(_ui_width "$title")"
  sw=0; [[ -n "$sub" ]] && sw="$(_ui_width "$sub")"
  w=$tw; ((sw > w)) && w=$sw
  inner=$((w + 4))
  {
    printf '\n %s╭%s╮%s\n' "$U_BORDER" "$(_ui_repeat '─' "$inner")" "$C_RESET"
    printf ' %s│%s  %s%s%s%s  %s│%s\n' "$U_BORDER" "$C_RESET" "$C_BOLD$U_ACCENT" "$title" "$C_RESET" \
      "$(_ui_repeat ' ' $((w - tw)))" "$U_BORDER" "$C_RESET"
    if [[ -n "$sub" ]]; then
      printf ' %s│%s  %s%s%s%s  %s│%s\n' "$U_BORDER" "$C_RESET" "$U_MUTED" "$sub" "$C_RESET" \
        "$(_ui_repeat ' ' $((w - sw)))" "$U_BORDER" "$C_RESET"
    fi
    printf ' %s╰%s╯%s\n\n' "$U_BORDER" "$(_ui_repeat '─' "$inner")" "$C_RESET"
  } >/dev/tty
}

# 진행 표시줄. 지난 단계 ●(초록), 지금 단계 ◉(강조), 남은 단계 ○(흐림)
ui_steps() {
  local cur="$1" i=1 name out=""; shift
  for name in "$@"; do
    ((i > 1)) && out="$out ${U_FAINT}──${C_RESET} "
    if ((i < cur)); then    out="$out${U_OK}● $name${C_RESET}"
    elif ((i == cur)); then out="$out${C_BOLD}${U_ACCENT}◉ $name${C_RESET}"
    else                    out="$out${U_FAINT}○ $name${C_RESET}"; fi
    i=$((i + 1))
  done
  printf '  %s\n\n' "$out" >/dev/tty
}

# ------------------------------------------------------------- 하나 고르기 --

ui_choose() {
  local header="$1"; shift
  local items=("$@") n=$# cursor=0 i key

  printf '\033[?25l' >/dev/tty
  _ui_nowrap
  trap '_ui_wrap; printf "\033[?25h" >/dev/tty' EXIT INT TERM
  _ui_draw_choose() {
    printf '\033[2K  %s%s%s\n\033[2K\n' "$C_BOLD" "$header" "$C_RESET"
    for ((i = 0; i < n; i++)); do
      if ((i == cursor)); then
        printf '\033[2K  %s❯%s %s\n' "$U_ACCENT" "$C_RESET" "$(_ui_fmt "${items[$i]}" 1)"
      else
        printf '\033[2K    %s\n' "$(_ui_fmt "${items[$i]}" 0)"
      fi
    done
    printf '\033[2K\n\033[2K  %s↑↓ 이동 · enter 선택 · q 취소%s\n' "$U_FAINT" "$C_RESET"
  }

  _ui_paint_begin
  _ui_draw_choose >/dev/tty
  while :; do
    key="$(_ui_key)" || { _ui_choose_end; return 1; }
    case "$key" in
      # 끝에서 반대쪽 끝으로 순환. ((cursor++)) 는 증가 전 값(0)을 결과로 돌려줘
      # && / || 체인에서 거짓으로 취급되므로 쓰지 않는다.
      $'\033[A'|k) cursor=$(( (cursor - 1 + n) % n )) ;;
      $'\033[B'|j) cursor=$(( (cursor + 1) % n )) ;;
      q|Q|$'\033') _ui_choose_end; return 1 ;;
      ''|$'\n'|$'\r') break ;;
    esac
    # 헤더 2줄 + 항목 n줄 + 안내 2줄
    _ui_paint_again $((n + 4))
    _ui_draw_choose >/dev/tty
    _ui_paint_end
  done
  _ui_choose_end
  printf '%s\n' "${items[$cursor]}"
}

# ---------------------------------------------------------- 여러 개 고르기 --

ui_choose_multi() {
  local header="$1" preselected="$2"; shift 2
  local items=("$@") n=$# cursor=0 i key mark count
  local flags=()

  for ((i = 0; i < n; i++)); do
    flags[$i]=0
    printf '%s\n' "$preselected" | grep -qxF -- "${items[$i]}" && flags[$i]=1
  done

  printf '\033[?25l' >/dev/tty
  _ui_nowrap
  trap '_ui_wrap; printf "\033[?25h" >/dev/tty' EXIT INT TERM
  _ui_draw_multi() {
    count=0
    for ((i = 0; i < n; i++)); do [[ "${flags[$i]}" == "1" ]] && count=$((count + 1)); done
    printf '\033[2K  %s%s%s  %s%d / %d 선택%s\n\033[2K\n' "$C_BOLD" "$header" "$C_RESET" "$U_MUTED" "$count" "$n" "$C_RESET"
    for ((i = 0; i < n; i++)); do
      if [[ "${flags[$i]}" == "1" ]]; then mark="${U_OK}◉${C_RESET}"; else mark="${U_FAINT}◯${C_RESET}"; fi
      if ((i == cursor)); then
        printf '\033[2K  %s❯%s %s %s\n' "$U_ACCENT" "$C_RESET" "$mark" "$(_ui_fmt "${items[$i]}" 1)"
      else
        printf '\033[2K    %s %s\n' "$mark" "$(_ui_fmt "${items[$i]}" 0)"
      fi
    done
    printf '\033[2K\n\033[2K  %s↑↓ 이동 · space 선택 · a 전체 · n 해제 · enter 확인 · q 취소%s\n' "$U_FAINT" "$C_RESET"
  }

  _ui_paint_begin
  _ui_draw_multi >/dev/tty
  while :; do
    key="$(_ui_key)" || { _ui_choose_end; return 1; }
    case "$key" in
      $'\033[A'|k) cursor=$(( (cursor - 1 + n) % n )) ;;
      $'\033[B'|j) cursor=$(( (cursor + 1) % n )) ;;
      ' '|x)       if [[ "${flags[$cursor]}" == "1" ]]; then flags[$cursor]=0; else flags[$cursor]=1; fi ;;
      a|A)         for ((i = 0; i < n; i++)); do flags[$i]=1; done ;;
      n|N)         for ((i = 0; i < n; i++)); do flags[$i]=0; done ;;
      q|Q|$'\033') _ui_choose_end; return 1 ;;
      ''|$'\n'|$'\r') break ;;
    esac
    _ui_paint_again $((n + 4))
    _ui_draw_multi >/dev/tty
    _ui_paint_end
  done
  _ui_choose_end
  for ((i = 0; i < n; i++)); do
    [[ "${flags[$i]}" == "1" ]] && printf '%s\n' "${items[$i]}"
  done
  return 0
}

# ------------------------------------------------------------- 확인 / 대기 --

# ←/→ 로 예/아니오를 고른다. 기본값은 아니오. y/n 키로 바로 답할 수도 있다.
ui_confirm() {
  local q="$1" yes=0 key yl nl
  printf '\033[?25l' >/dev/tty
  trap 'printf "\033[?25h" >/dev/tty' EXIT INT TERM
  _ui_draw_confirm() {
    if ((yes)); then
      yl="${C_BOLD}${U_ACCENT}❯ 예${C_RESET}"; nl="${U_FAINT}  아니오${C_RESET}"
    else
      yl="${U_FAINT}  예${C_RESET}"; nl="${C_BOLD}${U_ACCENT}❯ 아니오${C_RESET}"
    fi
    printf '\r\033[2K  %s%s%s   %s   %s   %s←→ 선택 · enter 확인%s' \
      "$C_BOLD" "$q" "$C_RESET" "$yl" "$nl" "$U_FAINT" "$C_RESET"
  }
  _ui_draw_confirm >/dev/tty
  while :; do
    key="$(_ui_key)" || { yes=0; break; }
    case "$key" in
      $'\033[D'|$'\033[C'|h|l|$'\t') yes=$((1 - yes)) ;;
      y|Y) yes=1; break ;;
      n|N|q|Q|$'\033') yes=0; break ;;
      ''|$'\n'|$'\r') break ;;
    esac
    _ui_draw_confirm >/dev/tty
  done
  _ui_draw_confirm >/dev/tty
  printf '\n\033[?25h' >/dev/tty
  trap - EXIT INT TERM
  ((yes))
}

ui_pause() {
  local msg="${1:-아무 키나 누르면 계속합니다...}"
  printf '\n  %s↵ %s%s' "$U_FAINT" "$msg" "$C_RESET" >/dev/tty
  IFS= read -rsn1 _ </dev/tty
  printf '\n' >/dev/tty
}
