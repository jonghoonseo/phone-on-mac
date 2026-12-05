#!/bin/bash
# __APP_NAME__ — scrcpy launcher
APP_NAME="__APP_NAME__"
MODE="__MODE__"                 # mirror | dex
WINDOW_TITLE="__WINDOW_TITLE__"

# Finder에서 실행된 앱은 셸 PATH를 상속하지 않으므로 Homebrew 경로를 직접 추가
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

LOG="$HOME/Library/Logs/galaxy-mirror.log"
STATE_DIR="$HOME/Library/Application Support/GalaxyMirror"
SAVED_IME_FILE="$STATE_DIR/previous_ime"
LAST_ENDPOINT_FILE="$STATE_DIR/last_endpoint"
# 맥 키보드(UHID) 입력의 한글 조합을 맡길 키보드: 삼성 키보드
MIRROR_IME="com.samsung.android.honeyboard/.service.HoneyBoardService"

log()   { echo "[$MODE] $*" >> "$LOG"; }
alert() { /usr/bin/osascript -e "display alert \"$APP_NAME\" message \"$1\" as critical" >/dev/null 2>&1; }
notify(){ /usr/bin/osascript -e "display notification \"$1\" with title \"$APP_NAME\"" >/dev/null 2>&1; }

# ====================================================================
# 모드별 scrcpy 옵션
# ====================================================================
mode_args() {
  case "$MODE" in
    mirror)
      ARGS=(
        --max-fps=60
        --max-size=1920
        --video-bit-rate=12M
        --turn-screen-off
        --stay-awake
        --power-off-on-close
      ) ;;
    dex)
      # One UI 8+ : DeX가 가상 디스플레이에서 실행됨
      ARGS=(
        --new-display=1920x1080/160
        --max-fps=60
        --video-bit-rate=16M
        --stay-awake
      )
      local help; help=$(scrcpy --help 2>&1)
      # 창 크기에 맞춰 DeX 해상도 자동 조절 / 무선에서도 화면 꺼짐 방지 (지원 버전만)
      grep -q -- '--flex-display' <<<"$help" && ARGS+=(--flex-display)
      grep -q -- '--keep-active'  <<<"$help" && ARGS+=(--keep-active)
      ;;
  esac
}

for bin in scrcpy adb; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    alert "$bin 을(를) 찾을 수 없습니다.\n\n터미널에서 설치: brew install scrcpy"
    exit 1
  fi
done

# 같은 앱이 이미 실행 중이면 중복 실행하지 않음 (다른 모드와는 동시 실행 가능)
if pgrep -f -- "--window-title=$WINDOW_TITLE" >/dev/null 2>&1; then
  /usr/bin/osascript -e 'tell application "System Events" to set frontmost of (first process whose name is "scrcpy") to true' >/dev/null 2>&1
  exit 0
fi

mkdir -p "$STATE_DIR"
log "===== $(date '+%Y-%m-%d %H:%M:%S') ====="
log "$(scrcpy --version 2>&1 | head -1)"

# ====================================================================
# 기기 찾기: 연결된 기기 → 지난 주소 → mDNS(adb) → mDNS(macOS Bonjour)
# ====================================================================
online_device() {
  local list
  list=$(adb devices 2>/dev/null | tr -d '\r' | awk 'NR>1 && $2=="device"{print $1}')
  echo "$list" | grep -v ':' | grep -v '_adb-tls-connect' | head -1 | grep . && return
  echo "$list" | head -1
}

drop_stale() {
  adb devices 2>/dev/null | tr -d '\r' | awk 'NR>1 && $2!="device" && $1 ~ /:/ {print $1}' |
    while read -r s; do adb disconnect "$s" >/dev/null 2>&1 && log "disconnected stale: $s"; done
}

try_connect() {
  local ep="$1"
  [ -n "$ep" ] || return 1
  if adb connect "$ep" 2>&1 | tee -a "$LOG" | grep -q "connected to"; then
    echo "$ep" > "$LAST_ENDPOINT_FILE"; return 0
  fi
  return 1
}

discover_adb_mdns() {
  adb mdns services 2>/dev/null | tr -d '\r' | grep '_adb-tls-connect' |
    grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]+' | head -1
}

discover_bonjour() {
  local tmp name target pid
  tmp=$(mktemp)
  dns-sd -B _adb-tls-connect._tcp local. > "$tmp" 2>/dev/null & pid=$!
  sleep 2; kill $pid 2>/dev/null; wait $pid 2>/dev/null
  name=$(awk '$2=="Add" {print $NF}' "$tmp" | head -1)
  if [ -n "$name" ]; then
    dns-sd -L "$name" _adb-tls-connect._tcp local. > "$tmp" 2>/dev/null & pid=$!
    sleep 2; kill $pid 2>/dev/null; wait $pid 2>/dev/null
    target=$(grep -oE 'can be reached at [^ ]+' "$tmp" | head -1 | awk '{print $5}' | sed 's/\.:/:/')
  fi
  : > "$tmp"
  [ -n "$target" ] && echo "$target"
}

find_device() {
  local s ep i
  s=$(online_device); [ -n "$s" ] && { echo "$s"; return 0; }
  drop_stale
  if [ -s "$LAST_ENDPOINT_FILE" ]; then
    try_connect "$(cat "$LAST_ENDPOINT_FILE")" >/dev/null
    s=$(online_device); [ -n "$s" ] && { echo "$s"; return 0; }
  fi
  notify "폰을 찾는 중…"
  for i in 1 2 3 4 5; do
    s=$(online_device); [ -n "$s" ] && { echo "$s"; return 0; }
    ep=$(discover_adb_mdns)
    [ -n "$ep" ] && log "mDNS(adb) found: $ep" && try_connect "$ep" >/dev/null && break
    sleep 1
  done
  s=$(online_device)
  if [ -z "$s" ]; then
    ep=$(discover_bonjour)
    [ -n "$ep" ] && log "mDNS(bonjour) found: $ep" && try_connect "$ep" >/dev/null
    s=$(online_device)
  fi
  [ -n "$s" ] && { echo "$s"; return 0; }
  return 1
}

adb start-server >/dev/null 2>&1
SERIAL=$(find_device)
if [ -z "$SERIAL" ]; then
  log "device not found"
  alert "폰을 찾을 수 없습니다.\n\n• 폰과 맥이 같은 Wi-Fi에 있는지\n• 폰의 개발자 옵션 → 무선 디버깅이 켜져 있는지\n• 처음 쓰는 맥이라면 페어링(adb pair)이 되어 있는지\n\n확인해 주세요."
  exit 1
fi
export ANDROID_SERIAL="$SERIAL"
log "using device: $SERIAL"

# DeX 모드: One UI 8 이상인지 확인 (ro.build.version.oneui 예: 80000 = 8.0)
if [ "$MODE" = "dex" ]; then
  oneui=$(adb shell getprop ro.build.version.oneui 2>/dev/null | tr -d '\r')
  log "One UI: ${oneui:-unknown}"
  if [[ "$oneui" =~ ^[0-9]+$ ]] && [ "$oneui" -lt 80000 ]; then
    alert "DeX를 맥 창에 띄우려면 One UI 8 이상이 필요합니다.\n\n현재 폰: One UI $((oneui/10000)).$(((oneui/100)%100))\n\n일반 미러링은 Galaxy Mirror 앱을 사용해 주세요."
    exit 1
  fi
fi

# ====================================================================
# 미러링 동안 삼성 키보드로 전환, 종료 시 원래 키보드로 복원
# ====================================================================
switched=0
if adb shell ime list -s 2>/dev/null | tr -d '\r' | grep -qx "$MIRROR_IME"; then
  current=$(adb shell settings get secure default_input_method 2>/dev/null | tr -d '\r')
  if [ "$current" = "$MIRROR_IME" ] && [ -s "$SAVED_IME_FILE" ]; then
    : # 다른 세션이 실행 중이거나, 복원 전에 연결이 끊긴 경우: 저장값 유지
  elif [ -n "$current" ] && [ "$current" != "$MIRROR_IME" ]; then
    echo "$current" > "$SAVED_IME_FILE"
  fi
  if [ "$current" != "$MIRROR_IME" ]; then
    adb shell ime set "$MIRROR_IME" >> "$LOG" 2>&1 && log "IME -> $MIRROR_IME (was $current)"
  fi
  switched=1
fi

restore_ime() {
  [ $switched -eq 1 ] && [ -s "$SAVED_IME_FILE" ] || return
  # 다른 Galaxy 앱(Mirror/DeX)이 아직 떠 있으면 그쪽이 끝날 때 복원
  if pgrep -f -- "--window-title=Galaxy" >/dev/null 2>&1; then
    log "other Galaxy session still running — skip IME restore"; return
  fi
  prev=$(cat "$SAVED_IME_FILE")
  if adb shell ime set "$prev" >> "$LOG" 2>&1; then
    log "IME restored -> $prev"; : > "$SAVED_IME_FILE"
  else
    log "IME restore failed (device disconnected?) — will retry next launch"
  fi
}
trap restore_ime EXIT

# ====================================================================
mode_args
log "scrcpy args: ${ARGS[*]}"
scrcpy \
  --serial="$SERIAL" \
  --keyboard=uhid \
  "${ARGS[@]}" \
  --window-title="$WINDOW_TITLE" >> "$LOG" 2>&1
rc=$?

if [ $rc -ne 0 ]; then
  tail_msg=$(grep -E "ERROR|WARN|error" "$LOG" | tail -5 | sed 's/"/\\"/g')
  [ -z "$tail_msg" ] && tail_msg=$(tail -5 "$LOG" | sed 's/"/\\"/g')
  alert "scrcpy가 종료되었습니다 (코드 $rc).\n\n$tail_msg\n\n전체 로그: ~/Library/Logs/galaxy-mirror.log"
fi
exit $rc
