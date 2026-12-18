#!/usr/bin/env bash
#
# macOS 초기 세팅 인스톨러 (TUI)
#
#   bash scripts/macos/setup.sh                 # 체크리스트에서 골라 설치
#   bash scripts/macos/setup.sh --all           # 전체 항목을 질문 없이 설치
#   bash scripts/macos/setup.sh --only brew,node
#   bash scripts/macos/setup.sh --dry-run       # 실제 변경 없이 실행 내용만 출력
#   bash scripts/macos/setup.sh --list          # 설치 항목과 현재 상태만 확인
#   bash scripts/macos/setup.sh --links         # 설정 파일 링크 상태 (깨진 링크 · 일반 파일로 바뀐 것 표시)
#   bash scripts/macos/setup.sh --items         # 항목을 key|라벨|설명|설치됨(1/0) 으로 출력 (dotfiles.sh 용)
#   bash scripts/macos/setup.sh --p10k-styles   # Powerlevel10k 스타일을 key|이름|설명 으로 출력 (dotfiles.sh 용)
#
# Powerlevel10k 스타일은 DOTFILES_P10K_STYLE=lean|classic|rainbow|... 로 정한다. (없으면 lean, 이미 있으면 유지)
#
# 모든 항목은 여러 번 실행해도 안전(idempotent)합니다.
# macOS 기본 bash 3.2 에서 동작하도록 연관배열/mapfile 등은 쓰지 않습니다.

set -uo pipefail

# shellcheck source=../lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
# shellcheck source=../lib/ui.sh
source "$SCRIPTS_DIR/lib/ui.sh"

BACKUP_SUFFIX="bak.$(date +%Y%m%d%H%M%S)"
BREW_PREFIX=""

ASSUME_YES=false
LIST_ONLY=false
ITEMS_ONLY=false
LINKS_ONLY=false
STYLES_ONLY=false
ONLY_KEYS=""

# 원격 설치 스크립트를 내려받아 실행한다.
# run() 에 넘기면 명령 치환이 먼저 평가돼 dry-run 에서도 네트워크를 타므로 따로 둔다.
run_remote_script() {
  local url="$1" desc="$2" shell="${3:-bash}"
  if $DRY_RUN; then
    # 4번째 인자는 sh -c 의 $0 자리이므로 넘길 인자는 5번째부터다.
    printf '    %s[dry-run]%s %s ← %s%s\n' "$C_DIM" "$C_RESET" "$desc" "$url" "${5:+ ${*:5}}"
    return 0
  fi
  local script
  script="$(curl -fsSL "$url")" || return 1
  shift 3 2>/dev/null || shift $#
  "$shell" -c "$script" "$@"
}

# ------------------------------------------------------------- 설치 항목 정의 --

# key|라벨|설명   (위에서부터 순서대로 설치되므로 의존 관계 순으로 나열한다)
ITEMS=(
  "xcode|Xcode Command Line Tools|git, 컴파일러 등 기본 개발 도구"
  "homebrew|Homebrew|패키지 매니저 (아래 대부분의 항목이 의존)"
  "brewfile|Brewfile 패키지|ripgrep, fzf, bat 등 CLI 도구 모음"
  "ghostty|Ghostty|GPU 가속 터미널 에뮬레이터"
  "ohmyzsh|Oh My Zsh|zsh 프레임워크 (플러그인, 테마)"
  "p10k|Powerlevel10k|zsh 프롬프트 테마, 스타일 선택 (Nerd Font 사용)"
  "node|Node.js (fnm)|fnm 버전 매니저 + 최신 LTS"
  "ai|AI CLI|Claude Code · Codex · Antigravity (공식 설치 스크립트)"
  "font|Fonts|JetBrainsMono + D2Coding (Nerd Font 아이콘 포함)"
  "dotfiles|dotfiles 링크|applications/ 의 설정 파일을 홈에 심볼릭 링크"
  "statusline|Claude 상태바|레포의 statusline.sh 를 Claude Code 상태바로 연결 (settings.json)"
  "shell|기본 셸을 zsh 로|chsh 로 로그인 셸 변경"
  "macos|macOS 기본 설정|키 반복 속도, Finder, Dock, 스크린샷 위치"
)

ITEM_KEYS=()
ITEM_LABELS=()
ITEM_DESCS=()
SELECTED=()

parse_items() {
  local entry key label desc
  for entry in "${ITEMS[@]}"; do
    key="${entry%%|*}"
    entry="${entry#*|}"
    label="${entry%%|*}"
    desc="${entry#*|}"
    ITEM_KEYS+=("$key")
    ITEM_LABELS+=("$label")
    ITEM_DESCS+=("$desc")
  done
}

# claude, codex, agy 가 모두 있으면 0. 설치 직후에는 ~/.local/bin 이 아직 PATH 에 없을 수 있다.
ai_installed() {
  local bin
  for bin in claude codex agy; do
    has "$bin" || [[ -x "$HOME/.local/bin/$bin" ]] || return 1
  done
}

# 이미 설치돼 있으면 0. 매번 확인하는 항목(설정 적용 등)은 1을 반환한다.
item_installed() {
  case "$1" in
    xcode)       xcode-select -p >/dev/null 2>&1 ;;
    homebrew)    has brew ;;
    ghostty)     [[ -d "/Applications/Ghostty.app" ]] ;;
    ohmyzsh)     [[ -d "$HOME/.oh-my-zsh" ]] ;;
    p10k)        [[ -d "$P10K_DIR" && -f "$HOME/.p10k.zsh" ]] ;;
    node)        has fnm ;;
    ai)          ai_installed ;;
    font)        [[ -e "$HOME/Library/Fonts/JetBrainsMonoNerdFont-Regular.ttf" ]] ;;
    statusline)  statusline_installed ;;
    *)           return 1 ;;
  esac
}

# 기본 선택값: 아직 설치되지 않은 항목만 켠다.
init_selection() {
  local i
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    if item_installed "${ITEM_KEYS[$i]}"; then
      SELECTED[$i]=0
    else
      SELECTED[$i]=1
    fi
  done
}

select_only_keys() {
  local i key wanted found=false
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do SELECTED[$i]=0; done
  for wanted in $(printf '%s' "$1" | tr ',' ' '); do
    found=false
    for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
      key="${ITEM_KEYS[$i]}"
      if [[ "$key" == "$wanted" ]]; then
        SELECTED[$i]=1
        found=true
      fi
    done
    $found || die "알 수 없는 항목: $wanted (--list 로 확인하세요)"
  done
}

# -------------------------------------------------------------------- TUI --

# 체크리스트에 보일 한 줄. 설명의 쉼표는 · 로 바꿔 목록을 읽기 쉽게 한다.
item_display() {
  local i="$1" desc state=""
  desc="${ITEM_DESCS[$i]//, / · }"
  item_installed "${ITEM_KEYS[$i]}" && state="  [설치됨]"
  printf '%s — %s%s\n' "${ITEM_LABELS[$i]}" "$desc" "$state"
}

# 체크리스트에서 고른 결과를 SELECTED 에 반영한다. 취소하면 1 을 반환한다.
select_interactive() {
  local i displays=() preselected="" picked

  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    displays[$i]="$(item_display "$i")"
    [[ "${SELECTED[$i]}" == "1" ]] && preselected="$preselected${displays[$i]}"$'\n'
  done

  # 키를 누를 때마다 화면 전체를 다시 그린다. (ui.sh 의 UI_SCREEN)
  local UI_SCREEN='ui_title "macOS 초기 세팅" "설치할 항목을 고르세요 · 설치된 항목은 기본 해제"'
  picked="$(ui_choose_multi "설치 항목" "$preselected" "${displays[@]}")" || return 1

  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    SELECTED[$i]=0
    printf '%s\n' "$picked" | grep -qxF "${displays[$i]}" && SELECTED[$i]=1
  done
  return 0
}

# ------------------------------------------------------------- 심볼릭 링크 --

# 링크 목록. 한 줄에 "<applications/ 안 경로>|<설치될 경로>"
# install_dotfiles 와 --links(상태 확인)가 같이 쓴다.
link_targets() {
  local app_support="$HOME/Library/Application Support"
  printf '%s|%s\n' \
    "git/.gitconfig"                "$HOME/.gitconfig" \
    "git/.gitignore_global"         "$HOME/.gitignore_global" \
    "shell/.zshrc"                  "$HOME/.zshrc" \
    "shell/.zprofile"               "$HOME/.zprofile" \
    "shell/aliases.zsh"             "$HOME/.config/zsh/aliases.zsh" \
    "ghostty/config"                "$HOME/.config/ghostty/config" \
    "cursor/settings.json"          "$app_support/Cursor/User/settings.json" \
    "cursor/keybindings.macos.json" "$app_support/Cursor/User/keybindings.json"
}

# 링크 하나의 상태. link_state <applications/ 안 경로> <설치될 경로>
#   linked   이 레포 파일로 연결됨
#   broken   링크가 있지만 가리키는 파일이 없음 (레포를 옮기거나 지움)
#   elsewhere 다른 곳을 가리키는 링크 (다른 위치의 레포 등)
#   replaced 링크가 아니라 일반 파일 (앱이 저장하면서 링크를 파일로 바꾼 경우 등)
#   missing  아직 연결 안 됨
#   norepo   레포에 원본 파일이 없음
link_state() {
  local src="$APPS_DIR/$1" dst="$2" cur
  if [[ -L "$dst" ]]; then
    cur="$(readlink "$dst")"
    if [[ ! -e "$dst" ]]; then printf 'broken'
    elif [[ "$cur" == "$src" ]]; then printf 'linked'
    else printf 'elsewhere'; fi
  elif [[ ! -e "$src" ]]; then printf 'norepo'
  elif [[ -e "$dst" ]]; then printf 'replaced'
  else printf 'missing'; fi
}

# 링크 상태를 한눈에 보여 준다. 문제가 있으면 1 을 반환한다.
print_links() {
  local src dst state mark note bad=0
  printf '%s설정 파일 링크%s\n\n' "$C_BOLD" "$C_RESET"
  while IFS='|' read -r src dst; do
    state="$(link_state "$src" "$dst")"
    case "$state" in
      linked)    mark="${C_GREEN}✓${C_RESET}";  note="연결됨" ;;
      broken)    mark="${C_RED}✗${C_RESET}";    note="깨진 링크 → $(readlink "$dst")"; bad=1 ;;
      elsewhere) mark="${C_YELLOW}!${C_RESET}"; note="다른 곳을 가리킴 → $(readlink "$dst")"; bad=1 ;;
      replaced)  mark="${C_YELLOW}!${C_RESET}"; note="링크가 아닌 일반 파일 (레포에 반영되지 않음)"; bad=1 ;;
      missing)   mark="${C_DIM}·${C_RESET}";    note="아직 연결 안 됨" ;;
      norepo)    mark="${C_DIM}·${C_RESET}";    note="레포에 파일 없음 (건너뜀)" ;;
    esac
    printf '  %s %-30s %s%s%s\n' "$mark" "$src" "$C_DIM" "$note" "$C_RESET"
  done < <(link_targets)
  printf '\n'
  if ((bad)); then
    printf '  %s!%s 문제가 있는 링크는 초기 세팅의 dotfiles 링크 항목을 다시 실행하면 바로잡습니다.\n' "$C_YELLOW" "$C_RESET"
    printf '    (일반 파일·다른 링크는 .bak.<시각> 으로 백업한 뒤 이 레포로 연결합니다)\n\n'
  fi
  return $bad
}

# link <applications/ 안 경로> <설치될 경로>
# 원본이 없으면 건너뛰고, 기존 파일이 있으면 백업한 뒤 링크한다.
# 이 레포를 가리키던 옛 링크(경로 이동 등으로 깨진 것 포함)는 백업 없이 교체한다.
link() {
  local src="$APPS_DIR/$1" dst="$2" cur

  if [[ ! -e "$src" ]]; then
    skip "$1 ${C_DIM}(레포에 아직 파일 없음)${C_RESET}"
    return 0
  fi

  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    skip "$dst ${C_DIM}(이미 연결됨)${C_RESET}"
    return 0
  fi

  cur=""
  [[ -L "$dst" ]] && cur="$(readlink "$dst")"

  if [[ "$cur" == "$DOTFILES_DIR/"* || ( -L "$dst" && ! -e "$dst" ) ]]; then
    # 이 레포를 가리키던 옛 링크이거나 깨진 링크라 백업할 내용이 없다.
    info "옛 링크 교체: $dst ${C_DIM}(was ${cur#"$DOTFILES_DIR"/})${C_RESET}"
    run rm -f "$dst"
  elif [[ -e "$dst" || -L "$dst" ]]; then
    warn "기존 파일 백업: $dst -> $dst.$BACKUP_SUFFIX"
    run mv "$dst" "$dst.$BACKUP_SUFFIX"
  fi

  run mkdir -p "$(dirname "$dst")"
  run ln -s "$src" "$dst"
  ok "$dst -> $src"
}

# 이 레포의 커밋 전 검사(.githooks/pre-commit)를 켠다. 비밀 정보가 공개 레포에 올라가는 것을 막는다.
install_git_hooks() {
  local cur
  cur="$(git -C "$DOTFILES_DIR" config --get core.hooksPath 2>/dev/null || true)"
  if [[ "$cur" == ".githooks" ]]; then
    skip "커밋 전 비밀 정보 검사 ${C_DIM}(이미 켜짐)${C_RESET}"
    return 0
  fi
  run git -C "$DOTFILES_DIR" config core.hooksPath .githooks || return 1
  ok "커밋 전 비밀 정보 검사를 켰습니다 ${C_DIM}(.githooks/pre-commit)${C_RESET}"
}

# zsh 설정 파일에 한 줄을 중복 없이 추가한다.
append_once() {
  local file="$1" line="$2" marker="$3"

  if [[ -f "$file" ]] && grep -qF "$marker" "$file"; then
    skip "$(basename "$file") 에 이미 등록됨: $marker"
    return 0
  fi

  if $DRY_RUN; then
    printf '    %s[dry-run]%s %s 에 추가: %s\n' "$C_DIM" "$C_RESET" "$(basename "$file")" "$line"
  else
    printf '\n%s\n' "$line" >>"$file"
  fi
  ok "$(basename "$file") 에 추가: $line"
}

# ------------------------------------------------------------------ 설치 함수 --

install_xcode() {
  if xcode-select -p >/dev/null 2>&1; then
    skip "이미 설치됨"
    return 0
  fi

  info "설치 창이 뜨면 완료될 때까지 기다려 주세요."
  run xcode-select --install || true
  $DRY_RUN && return 0

  until xcode-select -p >/dev/null 2>&1; do
    sleep 10
  done
  ok "설치 완료"
}

# brew 를 현재 셸 PATH 에 올린다. 성공하면 BREW_PREFIX 를 채운다.
load_brew_env() {
  local candidate
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$candidate" ]]; then
      eval "$("$candidate" shellenv)"
      BREW_PREFIX="$candidate"
      return 0
    fi
  done
  has brew && { BREW_PREFIX="$(command -v brew)"; return 0; }
  return 1
}

install_homebrew() {
  if has brew; then
    skip "이미 설치됨 ($(brew --prefix))"
  else
    run_remote_script \
      "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh" \
      "Homebrew 설치 스크립트 실행" || return 1
    ok "설치 완료"
  fi

  # Apple Silicon 은 /opt/homebrew, Intel 은 /usr/local 에 설치된다.
  if load_brew_env; then
    append_once "$HOME/.zprofile" "eval \"\$($BREW_PREFIX shellenv)\"" "$BREW_PREFIX shellenv"
  elif ! $DRY_RUN; then
    warn "brew 실행 파일을 찾지 못했습니다."
    return 1
  fi
}

require_brew() {
  has brew && return 0
  load_brew_env && return 0
  $DRY_RUN && return 0
  warn "brew 가 없어 건너뜁니다. Homebrew 항목을 먼저 설치하세요."
  return 1
}

install_brewfile() {
  require_brew || return 1

  local brewfile="$APPS_DIR/homebrew/Brewfile"
  [[ -f "$brewfile" ]] || { warn "Brewfile 없음: $brewfile"; return 1; }

  info "Brewfile: $brewfile"
  run brew update
  run brew bundle --file "$brewfile" || return 1
  ok "Brewfile 패키지 설치 완료"
}

install_ghostty() {
  if [[ -d "/Applications/Ghostty.app" ]]; then
    skip "이미 설치됨"
    return 0
  fi
  require_brew || return 1
  run brew install --cask ghostty || return 1
  ok "설치 완료"
}

install_ohmyzsh() {
  if [[ -d "$HOME/.oh-my-zsh" ]]; then
    skip "이미 설치됨"
    return 0
  fi

  # --unattended: 설치 후 zsh 로 전환하거나 chsh 를 실행하지 않는다.
  # (셸 변경은 'shell' 항목에서 따로 처리한다.)
  # ~/.zshrc 가 이미 이 레포로 링크돼 있으면 설치 스크립트가 바꿔치지 않게 한다.
  local args=(--unattended)
  [[ "$(link_state shell/.zshrc "$HOME/.zshrc")" == "linked" ]] && args+=(--keep-zshrc)
  run_remote_script \
    "https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh" \
    "Oh My Zsh 설치 스크립트 실행" \
    sh "" "${args[@]}" || return 1
  ok "설치 완료"

  if [[ -f "$APPS_DIR/shell/.zshrc" ]]; then
    warn "Oh My Zsh 가 만든 ~/.zshrc 는 dotfiles 링크 단계에서 백업 후 교체됩니다."
  fi
}

# ------------------------------------------------------- Powerlevel10k --

P10K_DIR="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k"
P10K_REPO="https://github.com/romkatv/powerlevel10k.git"

# key|이름|설명. key 는 Powerlevel10k 의 config/p10k-<key>.zsh 템플릿 이름이다.
# keep · configure 는 템플릿이 아니라 동작이다.
P10K_STYLES=(
  "lean|Lean|한 줄 · 배경 없이 깔끔한 기본 스타일 (추천)"
  "classic|Classic|구분선과 회색 배경이 있는 스타일"
  "rainbow|Rainbow|색 블록이 이어지는 화려한 스타일"
  "pure|Pure|Pure 테마처럼 최소한만 표시"
  "robbyrussell|robbyrussell|Oh My Zsh 기본 테마와 같은 모양"
  "lean-8colors|Lean 8색|색을 적게 쓰는 터미널용 Lean"
  "configure|직접 고르기|새 터미널을 열면 p10k 설정 마법사가 질문하며 만든다"
)

print_p10k_styles() {
  local entry
  [[ -f "$HOME/.p10k.zsh" ]] && printf 'keep|지금 설정 유지|~/.p10k.zsh 를 그대로 둔다\n'
  for entry in "${P10K_STYLES[@]}"; do printf '%s\n' "$entry"; done
}

# 테마를 설치하고 ~/.p10k.zsh 에 스타일을 적용한다.
install_p10k() {
  if [[ -d "$P10K_DIR" ]]; then
    skip "테마 이미 설치됨 ${C_DIM}(업데이트: git -C ${P10K_DIR/#$HOME/~} pull)${C_RESET}"
  else
    if [[ ! -d "$HOME/.oh-my-zsh" ]] && ! $DRY_RUN; then
      warn "Oh My Zsh 가 없어 건너뜁니다. Oh My Zsh 항목을 먼저 설치하세요."
      return 1
    fi
    has git || $DRY_RUN || { warn "git 이 없습니다. Xcode Command Line Tools 를 먼저 설치하세요."; return 1; }
    run git clone --depth=1 "$P10K_REPO" "$P10K_DIR" || return 1
    ok "테마 설치 완료"
  fi

  local cfg="$HOME/.p10k.zsh" style="${DOTFILES_P10K_STYLE:-}"
  if [[ -z "$style" ]]; then
    # 따로 고르지 않았으면 있는 설정은 두고, 없을 때만 기본 스타일을 넣는다.
    if [[ -f "$cfg" ]]; then style=keep; else style=lean; fi
  fi

  case "$style" in
    keep)
      skip "프롬프트 스타일 ${C_DIM}(~/.p10k.zsh 유지)${C_RESET}"
      ;;
    configure)
      if [[ -f "$cfg" ]]; then
        warn "기존 스타일 백업: ~/.p10k.zsh -> ~/.p10k.zsh.$BACKUP_SUFFIX"
        run mv "$cfg" "$cfg.$BACKUP_SUFFIX"
      fi
      ok "새 터미널을 열면 p10k 설정 마법사가 시작됩니다. ${C_DIM}(언제든 p10k configure)${C_RESET}"
      ;;
    *)
      local tpl="$P10K_DIR/config/p10k-$style.zsh"
      if [[ ! -f "$tpl" ]] && ! $DRY_RUN; then
        fail "알 수 없는 스타일: $style ${C_DIM}(--p10k-styles 로 확인)${C_RESET}"
        return 1
      fi
      if [[ -f "$cfg" ]] && cmp -s "$tpl" "$cfg"; then
        skip "프롬프트 스타일 $style ${C_DIM}(이미 적용됨)${C_RESET}"
        return 0
      fi
      if [[ -f "$cfg" ]]; then
        warn "기존 스타일 백업: ~/.p10k.zsh -> ~/.p10k.zsh.$BACKUP_SUFFIX"
        run mv "$cfg" "$cfg.$BACKUP_SUFFIX"
      fi
      run cp "$tpl" "$cfg" || return 1
      ok "프롬프트 스타일: $style ${C_DIM}(세부 조정: p10k configure)${C_RESET}"
      ;;
  esac

  # 이 레포의 .zshrc 가 아니면 테마를 켜는 줄이 없을 수 있다.
  if [[ "$(link_state shell/.zshrc "$HOME/.zshrc")" != "linked" ]]; then
    warn "~/.zshrc 가 이 레포로 연결돼 있지 않습니다. dotfiles 링크 항목을 실행해야 테마가 켜집니다."
  fi
}

install_node() {
  if has fnm; then
    skip "fnm 이미 설치됨"
  else
    require_brew || return 1
    run brew install fnm || return 1
    ok "fnm 설치 완료"
  fi

  append_once "$HOME/.zshrc" 'eval "$(fnm env --use-on-cd --shell zsh)"' "fnm env"

  if $DRY_RUN; then
    printf '    %s[dry-run]%s fnm install --lts && fnm default lts-latest\n' "$C_DIM" "$C_RESET"
    return 0
  fi

  eval "$(fnm env --shell bash)" 2>/dev/null || true
  fnm install --lts || return 1
  fnm default lts-latest || true
  ok "Node.js $(node --version 2>/dev/null || echo LTS) 설치 완료"
}

# AI CLI 는 scripts/lib/ai-cli.sh 에 로직을 두고 여기서는 위임만 한다.
# dotfiles.sh 에서 고른 세부 항목은 환경변수로 받는다.
#   DOTFILES_AI_ONLY=claude,codex   DOTFILES_AI_UPDATE=true
install_ai() {
  local args=()
  $DRY_RUN && args+=(--dry-run)
  [[ -n "${DOTFILES_AI_ONLY:-}" ]] && args+=(--only "$DOTFILES_AI_ONLY")
  [[ "${DOTFILES_AI_UPDATE:-}" == "true" ]] && args+=(--update)
  # bash 3.2 는 빈 배열 전개를 오류로 보므로 비어 있으면 아무것도 넘기지 않는다.
  bash "$SCRIPTS_DIR/lib/ai-cli.sh" ${args[@]+"${args[@]}"}
}

# 폰트 로직은 scripts/lib/font.sh 에 두고 여기서는 위임만 한다.
install_font() {
  local script="$SCRIPTS_DIR/lib/font.sh"

  if [[ ! -f "$script" ]]; then
    warn "scripts/lib/font.sh 가 없습니다: $script"
    return 1
  fi

  # 하위 스크립트가 자체적으로 진행 상황을 출력한다.
  if $DRY_RUN; then
    bash "$script" --dry-run || return 1
  else
    bash "$script" || return 1
  fi
}

install_dotfiles() {
  local src dst
  while IFS='|' read -r src dst; do
    link "$src" "$dst"
  done < <(link_targets)

  install_git_hooks

  local list="$APPS_DIR/cursor/extensions.txt" ext
  [[ -f "$list" ]] || { skip "cursor ${C_DIM}(extensions.txt 없음)${C_RESET}"; return 0; }
  if ! has cursor; then
    warn "cursor CLI 없음. Cursor 에서 'Shell Command: Install 'cursor' command' 를 먼저 실행하세요."
    return 0
  fi

  while read -r ext; do
    [[ -n "$ext" && "$ext" != \#* ]] || continue
    run cursor --install-extension "$ext" --force
  done <"$list"
  ok "cursor 확장 설치 완료"
}

# ------------------------------------------------------- Claude 상태바 --

STATUSLINE_SRC="claude/statusline.sh"
STATUSLINE_DST="$HOME/.claude/statusline-command.sh"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"

# settings.json 의 statusLine 명령 (없으면 빈 값)
statusline_command() {
  [[ -f "$CLAUDE_SETTINGS" ]] && has jq || return 0
  jq -r '.statusLine.command // ""' "$CLAUDE_SETTINGS" 2>/dev/null
}

# 링크가 이 레포를 가리키고 settings.json 이 그 링크를 실행하면 0
statusline_installed() {
  [[ "$(link_state "$STATUSLINE_SRC" "$STATUSLINE_DST")" == "linked" ]] \
    && [[ "$(statusline_command)" == "$STATUSLINE_DST" ]]
}

# statusline.sh 를 ~/.claude 에 링크하고 settings.json 의 statusLine 을 그 링크로 바꾼다.
# Orca 같은 앱이 statusLine 을 자기 훅으로 바꿔 두는 경우가 있어, 다른 명령이면 백업 후 교체한다.
# (Orca 훅으로 넘기는 일은 statusline.sh 가 직접 한다)
install_statusline() {
  link "$STATUSLINE_SRC" "$STATUSLINE_DST" || return 1

  has jq || $DRY_RUN || { warn "jq 가 없습니다. $(jq_install_hint) 후 다시 실행하세요."; return 1; }

  local cur
  cur="$(statusline_command)"
  if [[ "$cur" == "$STATUSLINE_DST" ]]; then
    skip "settings.json statusLine ${C_DIM}(이미 연결됨)${C_RESET}"
    return 0
  fi
  if [[ -n "$cur" ]]; then
    ((${#cur} > 60)) && cur="${cur:0:60}…"
    info "기존 statusLine 명령을 교체합니다: ${C_DIM}${cur}${C_RESET}"
  fi

  if $DRY_RUN; then
    printf '    %s[dry-run]%s %s 의 statusLine.command = %s\n' "$C_DIM" "$C_RESET" "$CLAUDE_SETTINGS" "$STATUSLINE_DST"
    return 0
  fi

  mkdir -p "$(dirname "$CLAUDE_SETTINGS")"
  if [[ -f "$CLAUDE_SETTINGS" ]]; then
    cp "$CLAUDE_SETTINGS" "$CLAUDE_SETTINGS.$BACKUP_SUFFIX" || return 1
    warn "기존 설정 백업: $CLAUDE_SETTINGS -> $CLAUDE_SETTINGS.$BACKUP_SUFFIX"
  else
    printf '{}\n' >"$CLAUDE_SETTINGS"
  fi

  local tmp
  tmp="$(mktemp)" || return 1
  if jq --arg c "$STATUSLINE_DST" '.statusLine = {type: "command", command: $c, padding: 0}' \
       "$CLAUDE_SETTINGS" >"$tmp"; then
    cat "$tmp" >"$CLAUDE_SETTINGS"   # mv 대신 덮어써서 파일 권한을 유지한다
    rm -f "$tmp"
  else
    rm -f "$tmp"; fail "settings.json 을 읽지 못했습니다 (JSON 형식 확인)"; return 1
  fi
  ok "Claude Code 상태바 연결 ${C_DIM}(다음 메시지부터 적용)${C_RESET}"
}

install_shell() {
  local zsh_path
  zsh_path="$(command -v zsh || true)"
  [[ -n "$zsh_path" ]] || { warn "zsh 를 찾을 수 없습니다."; return 1; }

  if [[ "${SHELL:-}" == "$zsh_path" ]]; then
    skip "기본 셸이 이미 $zsh_path"
    return 0
  fi

  if ! grep -qxF "$zsh_path" /etc/shells 2>/dev/null; then
    info "/etc/shells 에 등록이 필요합니다 (sudo 비밀번호를 물어봅니다)."
    if $DRY_RUN; then
      printf '    %s[dry-run]%s echo %s | sudo tee -a /etc/shells\n' "$C_DIM" "$C_RESET" "$zsh_path"
    else
      printf '%s\n' "$zsh_path" | sudo tee -a /etc/shells >/dev/null || return 1
    fi
  fi

  run chsh -s "$zsh_path" || return 1
  ok "기본 셸을 $zsh_path 로 변경 (새 터미널부터 적용)"
}

install_macos() {
  info "키 반복 속도, Finder, Dock 설정을 변경합니다."

  # 키 반복을 빠르게 (Vim 등에서 체감이 큼)
  run defaults write NSGlobalDomain KeyRepeat -int 2
  run defaults write NSGlobalDomain InitialKeyRepeat -int 15
  # 키를 길게 누를 때 악센트 팝업 대신 키 반복
  run defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false

  # Finder: 확장자/경로 표시, 숨김 파일 표시
  run defaults write NSGlobalDomain AppleShowAllExtensions -bool true
  run defaults write com.apple.finder AppleShowAllFiles -bool true
  run defaults write com.apple.finder ShowPathbar -bool true
  run defaults write com.apple.finder ShowStatusBar -bool true
  run defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false

  # Dock 자동 숨김 + 표시 지연 제거, 최근 사용한 앱 영역 끄기
  run defaults write com.apple.dock autohide -bool true
  run defaults write com.apple.dock autohide-delay -float 0
  run defaults write com.apple.dock show-recents -bool false

  # 스크린샷을 ~/Screenshots 에 저장
  run mkdir -p "$HOME/Screenshots"
  run defaults write com.apple.screencapture location "$HOME/Screenshots"

  run killall Finder || true
  run killall Dock || true
  run killall SystemUIServer || true

  ok "적용 완료 (일부는 재로그인 후 반영)"
  warn "되돌리려면 'defaults delete <domain> <key>' 를 사용하세요."
}

install_item() {
  case "$1" in
    xcode)       install_xcode ;;
    homebrew)    install_homebrew ;;
    brewfile)    install_brewfile ;;
    ghostty)     install_ghostty ;;
    ohmyzsh)     install_ohmyzsh ;;
    p10k)        install_p10k ;;
    node)        install_node ;;
    ai)          install_ai ;;
    font)        install_font ;;
    dotfiles)    install_dotfiles ;;
    statusline)  install_statusline ;;
    shell)       install_shell ;;
    macos)       install_macos ;;
    *)           fail "알 수 없는 항목: $1"; return 1 ;;
  esac
}

# -------------------------------------------------------------------- main --

print_list() {
  local i mark
  printf '%s설치 항목%s\n\n' "$C_BOLD" "$C_RESET"
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    if item_installed "${ITEM_KEYS[$i]}"; then
      mark="${C_GREEN}✓${C_RESET}"
    else
      mark="${C_DIM}·${C_RESET}"
    fi
    # 한글은 printf 고정폭이 바이트 기준이라 정렬이 깨진다. ASCII 인 key 만 고정폭으로 둔다.
    printf '  %s %-12s %s\n' "$mark" "${ITEM_KEYS[$i]}" "${ITEM_LABELS[$i]}"
  done
  printf '\n  %s✓%s = 이미 설치됨\n' "$C_GREEN" "$C_RESET"
  printf '  --only 로 항목을 직접 지정할 수 있습니다. 예) --only homebrew,node,ai\n\n'
}

print_items() {
  local i inst
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    inst=0; item_installed "${ITEM_KEYS[$i]}" && inst=1
    printf '%s|%s|%s|%s\n' "${ITEM_KEYS[$i]}" "${ITEM_LABELS[$i]}" "${ITEM_DESCS[$i]}" "$inst"
  done
}

usage() { usage_from "${BASH_SOURCE[0]}" 18; }

main() {
  while (($#)); do
    case "$1" in
      -a|--all)     ASSUME_YES=true ;;
      -n|--dry-run) DRY_RUN=true ;;
      -l|--list)    LIST_ONLY=true ;;
      --items)      ITEMS_ONLY=true ;;
      --links)      LINKS_ONLY=true ;;
      --p10k-styles) STYLES_ONLY=true ;;
      -o|--only)    shift; ONLY_KEYS="${1:-}"; [[ -n "$ONLY_KEYS" ]] || die "--only 에 항목이 필요합니다." ;;
      --only=*)     ONLY_KEYS="${1#*=}" ;;
      -h|--help)    usage; exit 0 ;;
      *)            die "알 수 없는 옵션: $1" ;;
    esac
    shift
  done

  [[ "$(uname -s)" == "Darwin" ]] || die "이 스크립트는 macOS 전용입니다. (현재: $(uname -s))"

  parse_items

  $LIST_ONLY && { print_list; exit 0; }
  $ITEMS_ONLY && { print_items; exit 0; }
  $LINKS_ONLY && { print_links; exit $?; }
  $STYLES_ONLY && { print_p10k_styles; exit 0; }

  if [[ -n "$ONLY_KEYS" ]]; then
    select_only_keys "$ONLY_KEYS"
  elif $ASSUME_YES; then
    local i
    for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do SELECTED[$i]=1; done
  else
    init_selection
    # TUI 는 /dev/tty 를 직접 읽는다. 파일이 있어도 열리지 않는 환경이 있어 열기까지 확인한다.
    if [[ -t 1 ]] && (exec 3</dev/tty) 2>/dev/null; then
      select_interactive || { printf '\n취소했습니다.\n'; exit 0; }
    else
      die "대화형 터미널이 아닙니다. --all 또는 --only 를 사용하세요."
    fi
  fi

  local i count=0
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    [[ "${SELECTED[$i]}" == "1" ]] && ((count++))
  done
  ((count > 0)) || { printf '\n선택한 항목이 없습니다.\n'; exit 0; }

  # 체크리스트로 골랐을 때만 한 번 더 확인한다. (--all / --only 는 바로 진행)
  if [[ -z "$ONLY_KEYS" ]] && ! $ASSUME_YES && ! $DRY_RUN; then
    ui_confirm "$count 개 항목을 설치할까요?" || { printf '\n취소했습니다.\n'; exit 0; }
  fi

  printf '\n%s%d개 항목을 설치합니다.%s\n' "$C_BOLD" "$count" "$C_RESET"
  info "dotfiles: $DOTFILES_DIR"
  $DRY_RUN && warn "dry-run 모드: 실제로 아무것도 변경하지 않습니다."

  local done_list="" fail_list="" n=0
  for ((i = 0; i < ${#ITEM_KEYS[@]}; i++)); do
    [[ "${SELECTED[$i]}" == "1" ]] || continue
    ((n++))
    step "[$n/$count] ${ITEM_LABELS[$i]}"
    if install_item "${ITEM_KEYS[$i]}"; then
      done_list="$done_list ${ITEM_KEYS[$i]}"
    else
      fail "실패: ${ITEM_LABELS[$i]}"
      fail_list="$fail_list ${ITEM_KEYS[$i]}"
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

  if $DRY_RUN; then
    printf '\n%s미리보기 끝.%s 실제로는 아무것도 바뀌지 않았습니다.\n\n' "$C_BOLD" "$C_RESET"
  else
    printf '\n%s세팅 완료!%s 새 터미널을 열어 확인하세요.\n\n' "$C_BOLD$C_GREEN" "$C_RESET"
  fi
  [[ -z "$fail_list" ]]
}

main "$@"
