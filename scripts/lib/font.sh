#!/usr/bin/env bash
#
# 폰트 설치 (macOS)
#
#   bash scripts/lib/font.sh              # ~/Library/Fonts 로 복사
#   bash scripts/lib/font.sh --link       # 복사 대신 심볼릭 링크 (폰트를 인식하지 못할 수 있음)
#   bash scripts/lib/font.sh --dry-run    # 실제 변경 없이 실행 내용만 출력
#   bash scripts/lib/font.sh --list       # 레포의 폰트와 현재 설치 상태만 확인
#   bash scripts/lib/font.sh --uninstall  # 이 스크립트가 설치한 것만 제거
#
# 기본   : JetBrainsMono Nerd Font      (영문 + Nerd 아이콘)
# fallback: D2KodingLigature Nerd Font  (한글 + Nerd 아이콘)
#
# 폰트 파일은 assets/fonts/ 에 있다. 여러 번 실행해도 안전(idempotent)합니다.
# macOS 기본 bash 3.2 에서 동작하도록 연관배열/mapfile 등은 쓰지 않습니다.

set -uo pipefail

# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

FONT_DIR="$ASSETS_DIR/fonts"

LIST_ONLY=false
UNINSTALL=false
# macOS 는 ~/Library/Fonts 의 심볼릭 링크 폰트를 등록하지 않으므로 기본을 복사로 둔다.
# (특히 링크 대상이 ~/Documents 처럼 보호된 폴더면 fontd 가 읽지 못해 앱에서 폰트가 안 보인다)
USE_COPY=true

# 사용자 폰트가 놓이는 디렉토리
target_font_dir() { printf '%s\n' "$HOME/Library/Fonts"; }

# ------------------------------------------------------------------ 폰트 목록 --

# 레포 안의 .ttf 를 한 줄씩 출력한다. (bash 3.2 라 배열 대신 스트림으로 다룬다)
list_font_files() {
  find "$FONT_DIR/jetbrains-mono" "$FONT_DIR/d2coding" \
    -maxdepth 1 -type f -name '*.ttf' 2>/dev/null | sort
}

# ------------------------------------------------------------------- 설치 --

# link_font <레포 안 ttf 경로> <설치 디렉토리>
link_font() {
  local src="$1" dir="$2"
  local dst="$dir/$(basename "$src")"

  if $USE_COPY; then
    # 이미 같은 내용이면 건너뛴다.
    if [[ -f "$dst" && ! -L "$dst" ]] && cmp -s "$src" "$dst"; then
      skip "$(basename "$src") ${C_DIM}(이미 동일)${C_RESET}"
      return 0
    fi
    # 기존 심볼릭 링크는 cp 가 링크를 따라가 원본과 동일 파일로 판단하므로 먼저 지운다.
    if [[ -L "$dst" ]]; then
      run rm -f "$dst" || return 1
    fi
    run cp -f "$src" "$dst" || return 1
    ok "$(basename "$src") ${C_DIM}(복사)${C_RESET}"
    return 0
  fi

  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    skip "$(basename "$src") ${C_DIM}(이미 연결됨)${C_RESET}"
    return 0
  fi

  # 같은 이름의 파일/깨진 링크가 있으면 치운다. 원본은 레포에 있으므로 백업하지 않는다.
  if [[ -e "$dst" || -L "$dst" ]]; then
    warn "기존 파일 교체: $dst"
    run rm -f "$dst" || return 1
  fi

  run ln -s "$src" "$dst" || return 1
  ok "$(basename "$src")"
}

install_fonts() {
  local dir file count=0
  dir="$(target_font_dir)"

  step "폰트 설치 → $dir"
  run mkdir -p "$dir"

  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    link_font "$file" "$dir"
    count=$((count + 1))
  done <<EOF
$(list_font_files)
EOF

  ((count > 0)) || die "레포에 폰트 파일이 없습니다: $FONT_DIR"
  info "$count 개 처리"
}

refresh_cache() {
  step "폰트 캐시 갱신"
  # macOS CoreText 는 ~/Library/Fonts 변경을 자동으로 반영한다.
  skip "자동 반영 (이미 열려 있던 앱은 재시작 필요)"
}

# ----------------------------------------------------------------- 제거 --

uninstall_fonts() {
  local dir file dst removed=0
  dir="$(target_font_dir)"

  step "폰트 제거 ← $dir"

  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    dst="$dir/$(basename "$file")"

    # 우리가 만든 링크이거나 레포 파일과 같은 내용일 때만 지운다.
    if [[ -L "$dst" && "$(readlink "$dst")" == "$file" ]]; then
      run rm -f "$dst" && { ok "$(basename "$file") ${C_DIM}(링크)${C_RESET}"; removed=$((removed + 1)); }
    elif [[ -f "$dst" ]] && cmp -s "$file" "$dst"; then
      run rm -f "$dst" && { ok "$(basename "$file") ${C_DIM}(복사본)${C_RESET}"; removed=$((removed + 1)); }
    else
      skip "$(basename "$file") ${C_DIM}(이 스크립트가 설치한 것이 아님)${C_RESET}"
    fi
  done <<EOF
$(list_font_files)
EOF

  info "$removed 개 제거"
  refresh_cache
}

# ------------------------------------------------------------------ 목록 --

print_list() {
  local dir file dst mark state
  dir="$(target_font_dir)"

  printf '%s레포 폰트%s  (%s)\n\n' "$C_BOLD" "$C_RESET" "$FONT_DIR"

  while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    dst="$dir/$(basename "$file")"

    if [[ -L "$dst" && "$(readlink "$dst")" == "$file" ]]; then
      mark="${C_GREEN}✓${C_RESET}"; state="링크됨"
    elif [[ -f "$dst" ]] && cmp -s "$file" "$dst"; then
      mark="${C_GREEN}✓${C_RESET}"; state="복사됨"
    elif [[ -e "$dst" ]]; then
      mark="${C_YELLOW}!${C_RESET}"; state="다른 파일이 있음"
    else
      mark="${C_DIM}·${C_RESET}"; state="미설치"
    fi

    printf '  %s %-42s %s\n' "$mark" "$(basename "$file")" "${C_DIM}$state${C_RESET}"
  done <<EOF
$(list_font_files)
EOF

  printf '\n  설치 위치: %s\n' "$dir"
  printf '\n'
}

# -------------------------------------------------------------------- main --

usage() { usage_from "${BASH_SOURCE[0]}" 17; }

main() {
  while (($#)); do
    case "$1" in
      -n|--dry-run)   DRY_RUN=true ;;
      -l|--list)      LIST_ONLY=true ;;
      -u|--uninstall) UNINSTALL=true ;;
      -c|--copy)      USE_COPY=true ;;
      --link)         USE_COPY=false ;;
      -h|--help)      usage; exit 0 ;;
      *)              die "알 수 없는 옵션: $1" ;;
    esac
    shift
  done

  [[ "$(uname -s)" == "Darwin" ]] || die "이 스크립트는 macOS 전용입니다. (현재: $(uname -s))"

  $LIST_ONLY && { print_list; exit 0; }

  $DRY_RUN && warn "dry-run 모드: 실제로 아무것도 변경하지 않습니다."

  if $UNINSTALL; then
    uninstall_fonts
    printf '\n%s제거 완료%s\n\n' "$C_BOLD$C_GREEN" "$C_RESET"
    exit 0
  fi

  install_fonts || exit 1
  refresh_cache

  printf '\n%s폰트 설치 완료!%s\n' "$C_BOLD$C_GREEN" "$C_RESET"
  printf '  기본   : %sJetBrainsMono Nerd Font%s\n' "$C_BOLD" "$C_RESET"
  printf '  fallback: %sD2KodingLigature Nerd Font%s\n' "$C_BOLD" "$C_RESET"
  printf '  앱별 폰트 설정은 assets/fonts/VERSIONS.md 의 "앱별 설정" 을 참고하세요.\n\n'
}

main "$@"
