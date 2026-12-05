#!/bin/bash
# Galaxy Mirror / Galaxy DeX 앱 번들 빌드
#
# usage:
#   ./build.sh              # dist/ 에 두 앱 생성
#   ./build.sh --install    # 빌드 후 /Applications 에 설치
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
TPL="$ROOT/src/launch.tpl"
ICONS="$ROOT/icons"
OUT="$ROOT/dist"
VERSION="2.0"

build() { # name mode window-title bundle-id
  local name="$1" mode="$2" title="$3" bundle_id="$4"
  local app="$OUT/$name.app"

  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$ICONS/$mode.icns" "$app/Contents/Resources/AppIcon.icns"
  sed -e "s|__APP_NAME__|$name|g" \
      -e "s|__MODE__|$mode|g" \
      -e "s|__WINDOW_TITLE__|$title|g" \
      "$TPL" > "$app/Contents/MacOS/launch"
  chmod +x "$app/Contents/MacOS/launch"

  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleDisplayName</key><string>$name</string>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>launch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

  # 검증
  bash -n "$app/Contents/MacOS/launch"
  if grep -q "__[A-Z_]*__" "$app/Contents/MacOS/launch"; then
    echo "error: unreplaced placeholder in $name" >&2; exit 1
  fi
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint -s "$app/Contents/Info.plist"
  fi
  echo "built: $app"
}

build "Galaxy Mirror" mirror "Galaxy S22 Ultra" com.local.galaxy-mirror
build "Galaxy DeX"    dex    "Galaxy DeX"       com.local.galaxy-dex

if [ "${1:-}" = "--install" ]; then
  for name in "Galaxy Mirror" "Galaxy DeX"; do
    rm -rf "/Applications/$name.app"
    cp -R "$OUT/$name.app" "/Applications/"
    touch "/Applications/$name.app"
    echo "installed: /Applications/$name.app"
  done
  killall Dock 2>/dev/null || true   # 아이콘 캐시 갱신
fi
