# dotfiles

💻 macOS 개발 환경을 한 번에 세팅하는 dotfiles 입니다.

터미널에서 실행하면 무엇을 설치·설정할지 차례로 묻고, 고른 대로 진행합니다.
외부 도구 없이 macOS 기본 bash 로 동작하므로 새 Mac 에서 바로 쓸 수 있습니다.

## 실행

```bash
git clone https://github.com/LIBRA-PARK/dotfiles.git ~/dotfiles
~/dotfiles/dotfiles.sh
```

> 내 설정으로 관리하려면 먼저 GitHub 에서 **Fork** 한 뒤, 내 저장소 주소로 clone 하세요.
> 설정 파일이 이 폴더로 링크되므로 `~/dotfiles` 처럼 계속 둘 위치에 받으세요.
> (`~/Documents`, `~/Desktop` 은 macOS 보호 폴더라 앱이 읽지 못할 수 있습니다)

실행하면 아래 순서로 묻습니다. `↑` `↓` 이동 · `space` 선택 · `enter` 확인 · `q` 취소

1. **항목** — 설치할 것을 고릅니다. 아직 설치되지 않은 항목이 미리 골라져 있습니다.
2. **세부 선택** — AI CLI 는 무엇을, 테마는 어떤 테마를 어느 앱에 적용할지 고릅니다.
3. **실행 방식** — 바로 실행하거나, 아무것도 바꾸지 않는 **미리보기**를 고릅니다.
4. **확인** — 고른 내용과 주의할 점을 보여 주고 한 번 더 묻습니다.

처음 쓴다면 미리보기로 한 번 돌려 본 뒤 실행하는 것을 권합니다.

## 설정할 수 있는 것

| 항목 | 내용 |
| --- | --- |
| Xcode Command Line Tools | git, 컴파일러 등 기본 개발 도구 |
| Homebrew · Brewfile | 패키지 매니저와 CLI 도구 모음 ([`Brewfile`](./applications/homebrew/Brewfile) 에서 수정) |
| Ghostty · Oh My Zsh · Node.js | 터미널, zsh 프레임워크, fnm + 최신 LTS |
| Powerlevel10k | zsh 프롬프트 테마. 마법사에서 스타일(Lean · Classic · Rainbow · Pure 등)을 고르거나 p10k 설정 마법사로 직접 만듦 |
| AI CLI | Claude Code · Codex · Antigravity (각 공식 설치 스크립트) |
| Fonts | JetBrains Mono + D2Coding Nerd Font (한글 · 아이콘) |
| dotfiles 링크 | [`applications/`](./applications) 의 설정 파일을 원래 위치에 심볼릭 링크 (`.zshrc` · Ghostty · Cursor) |
| Claude 상태바 | [`statusline.sh`](./applications/claude/statusline.sh) 를 Claude Code 상태바로 연결. 원하지 않으면 체크리스트에서 빼면 됩니다. Orca 안에서는 Orca 사용 한도 표시도 그대로 동작 |
| 기본 셸 · macOS 설정 | zsh 로 전환, 키 반복 · Finder · Dock · 스크린샷 위치 |
| 테마 | Cursor · Ghostty · Orca 에 같은 테마 ([themes/](./themes/README.md)) |

## 명령으로 바로 실행

```bash
~/dotfiles/dotfiles.sh status          # 설치 상태와 설정 파일 링크 상태
~/dotfiles/dotfiles.sh setup --dry-run # 초기 세팅 미리보기
~/dotfiles/dotfiles.sh ai              # AI CLI 만 설치
~/dotfiles/dotfiles.sh theme nord      # 테마만 적용
~/dotfiles/dotfiles.sh --help          # 전체 명령
```

## 안전장치

- **백업** — 같은 자리에 있던 설정 파일은 `.bak.<시각>` 으로 백업한 뒤 링크합니다.
- **링크 점검** — `status` 가 깨진 링크, 다른 곳을 가리키는 링크, 앱이 일반 파일로 바꿔 버린 링크를 보여 줍니다.
  dotfiles 링크 항목을 다시 실행하면 바로잡습니다.
- **셸 설정** — `~/.zshrc` 는 레포의 [`applications/shell/.zshrc`](./applications/shell/.zshrc) 로 링크됩니다.
  머신별 설정과 API 키는 `~/.zshrc.local` 에, 프롬프트 스타일은 `~/.p10k.zsh` 에 두며 둘 다 레포에 올라가지 않습니다.
  스타일을 바꾸려면 마법사에서 Powerlevel10k 를 다시 고르거나 `p10k configure` 를 실행하세요.
- **비밀 정보 검사** — 커밋할 때 토큰 · API 키 · 개인 키 · `.local` / `.env` 파일이 들어 있으면 커밋을 막습니다.
  (dotfiles 링크 항목이 `git config core.hooksPath .githooks` 로 켭니다)
  비밀 값은 레포가 아니라 머신별 파일(`~/.zshrc.local` 등)에 두세요.

## License

[MIT](./LICENSE)
