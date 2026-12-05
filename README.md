# phone-on-mac

Galaxy 폰을 맥에서 쓰기 위한 [scrcpy](https://github.com/Genymobile/scrcpy) 실행기 앱 두 개를 만든다.

| 앱 | 용도 |
|---|---|
| **Galaxy Mirror.app** | 폰 화면 미러링 (폰 화면은 끈 상태로 사용) |
| **Galaxy DeX.app** | 가상 디스플레이에 Samsung DeX 데스크톱 실행 (One UI 8 이상) |

두 앱은 동시에 실행할 수 있다.

## 요구 사항

- macOS 11 이상, Homebrew
- `brew install scrcpy` (adb 포함). DeX 창 크기 자동 조절(`--flex-display`)과 화면 꺼짐 방지(`--keep-active`)는 이를 지원하는 scrcpy 버전에서만 켜진다.
- 폰: 개발자 옵션 → USB 디버깅 또는 무선 디버깅(페어링 완료)

## 빌드와 설치

```bash
./build.sh              # dist/ 에 앱 생성
./build.sh --install    # /Applications 에 설치
```

로컬에서 빌드한 앱에는 Gatekeeper 격리 속성이 붙지 않는다. 다른 곳에서 받은 앱을 쓸 때는 아래 명령으로 격리 속성을 지운다.

```bash
xattr -dr com.apple.quarantine "/Applications/Galaxy Mirror.app" "/Applications/Galaxy DeX.app"
```

## 동작

- **기기 탐색**: 연결된 기기(USB 우선) → 지난번 주소 → `adb mdns services` → macOS Bonjour(`dns-sd`) 순서로 찾는다. 무선 디버깅의 IP·포트가 바뀌어도 자동으로 연결한다. IP 변경으로 남은 offline 항목은 정리한다.
- **키보드 전환**: `--keyboard=uhid`로 맥 키보드를 물리 키보드처럼 전달한다. 실행 시 폰 기본 키보드를 삼성 키보드로 바꾸고, 모든 창을 닫으면 원래 키보드로 되돌린다. 복원 전에 연결이 끊기면 다음 실행 종료 시 복원한다.
- **중복 실행 방지**: 같은 앱이 이미 떠 있으면 기존 창을 앞으로 가져온다.
- **오류 표시**: scrcpy가 오류로 끝나면 핵심 오류 줄을 대화상자로 보여준다.

## 폰 설정

- **물리 키보드 레이아웃**: 설정 → 일반 → 물리 키보드에서 연결된 키보드를 **영어(미국)** 로 지정한다. 한국어 레이아웃이면 자모가 조합되지 않는다. 미러링 창에서 `Cmd+K`로 이 화면을 바로 열 수 있다.
- **한/영 전환**: 폰은 `Shift+Space`. 맥의 입력 소스 단축키가 `Shift+Space`이면 맥이 먼저 가로채므로, 맥은 Caps Lock으로 한/영을 전환하도록 설정한다.
- **화면 키보드 깜빡임**: 물리 키보드 설정의 "화면 키보드 표시"를 조정한다.
- **삼성 키보드 언어**: 삼성 키보드 설정 → 언어 및 유형에 한국어가 있어야 한다.

## 무선 디버깅 자동 켜기 (Tasker)

1. 권한 부여 (USB 연결 상태에서 한 번):
   ```bash
   adb -d shell pm grant net.dinglisch.android.taskerm android.permission.WRITE_SECURE_SETTINGS
   ```
2. Profile: State → Net → Wifi Connected (SSID 지정)
3. Enter Task: Settings → Custom Setting — `Global` / `adb_wifi_enabled` / `1`
4. Exit Task: 같은 설정을 값 `0`으로
5. 처음 켜질 때 "이 네트워크에서 항상 허용"을 선택한다.

## 설정 변경

- scrcpy 옵션: `src/launch.tpl`의 `mode_args()`
- 앱 이름·창 제목·번들 ID: `build.sh` 하단의 `build` 호출
- DeX 해상도·DPI: `--new-display=1920x1080/160` (DPI를 낮추면 화면이 넓어진다)

## 파일

```
src/launch.tpl     실행기 스크립트 템플릿 (mirror / dex 공용)
build.sh           앱 번들 생성·설치
icons/*.svg        아이콘 원본
icons/*.icns       앱 아이콘
```

## 로그·상태

- 로그: `~/Library/Logs/galaxy-mirror.log`
- 상태: `~/Library/Application Support/GalaxyMirror/` (원래 키보드, 마지막 연결 주소)
