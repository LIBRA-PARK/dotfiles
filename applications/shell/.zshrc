# ~/.zshrc — dotfiles 레포에서 링크된 파일입니다. (applications/shell/.zshrc)
#
# 공개 레포에 올라가므로 API 키 · 토큰 같은 비밀 값은 여기에 적지 마세요.
# 머신별 설정과 비밀 값은 ~/.zshrc.local 에 두면 마지막에 불러옵니다.

# Powerlevel10k instant prompt — 프롬프트를 바로 띄운다. 맨 위에 두어야 한다.
# 이 위에는 입력을 받거나 화면에 출력하는 코드를 두지 않는다.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# ------------------------------------------------------------ Oh My Zsh --

export ZSH="$HOME/.oh-my-zsh"
ZSH_CUSTOM="${ZSH_CUSTOM:-$ZSH/custom}"

# Powerlevel10k 가 설치돼 있으면 쓰고, 없으면 Oh My Zsh 기본 테마로 둔다.
# 설치: ./dotfiles.sh 의 Powerlevel10k 항목 · 스타일 다시 고르기: p10k configure
if [[ -d "$ZSH_CUSTOM/themes/powerlevel10k" ]]; then
  ZSH_THEME="powerlevel10k/powerlevel10k"
else
  ZSH_THEME="robbyrussell"
fi

plugins=(git)

[[ -r "$ZSH/oh-my-zsh.sh" ]] && source "$ZSH/oh-my-zsh.sh"

# ----------------------------------------------------------------- PATH --

# Claude Code · Codex · Antigravity 등이 설치되는 곳
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac

# Node.js 버전 매니저 (fnm env)
command -v fnm >/dev/null 2>&1 && eval "$(fnm env --use-on-cd --shell zsh)"

# ------------------------------------------------- 플러그인 (Brewfile) --

# HOMEBREW_PREFIX 는 ~/.zprofile 의 brew shellenv 가 정한다.
_brew="${HOMEBREW_PREFIX:-/opt/homebrew}"

# 입력 중인 명령을 기록에서 찾아 흐리게 제안 (→ 키로 받기)
[[ -r "$_brew/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] \
  && source "$_brew/share/zsh-autosuggestions/zsh-autosuggestions.zsh"

# ------------------------------------------------------------- 마무리 --

# 프롬프트 스타일. ./dotfiles.sh 의 Powerlevel10k 항목이나 p10k configure 가 만든다.
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# 머신별 설정 · 비밀 값 (레포에 올라가지 않음)
[[ ! -f ~/.zshrc.local ]] || source ~/.zshrc.local

# 명령어 색 표시. 다른 설정이 모두 끝난 뒤 맨 마지막에 불러와야 한다.
[[ -r "$_brew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] \
  && source "$_brew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"

unset _brew
