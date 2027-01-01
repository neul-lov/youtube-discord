#!/bin/zsh
# dist.noindex/유튜브 디스코드.app을 만든다. 폴더 이름의 noindex는 Spotlight에 앱이 두 번 나오지 않게 한다. 이 맥에서만 쓰는 임시 서명을 한다.
set -eu
cd "${0:A:h}/.."
swift build -c release
bin=$(swift build -c release --show-bin-path) app="dist.noindex/유튜브 디스코드.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/YouTubeDiscord" "$bin/YouTubeDiscordHelper" "$app/Contents/MacOS/"
swift scripts/draw-icon.swift .build/icon.iconset
iconutil -c icns .build/icon.iconset -o "$app/Contents/Resources/icon.icns"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string YouTubeDiscord" \
  -c "Add :CFBundleIdentifier string local.youtube-discord" \
  -c "Add :CFBundleName string 유튜브 디스코드" \
  -c "Add :CFBundleAlternateNames array" -c "Add :CFBundleAlternateNames:0 string YouTube Discord" -c "Add :CFBundleAlternateNames:1 string 디스코드 유튜브" \
  -c "Add :CFBundleIconFile string icon" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 1.0" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :CFBundleDevelopmentRegion string ko" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" "$app/Contents/Info.plist" >/dev/null
codesign --force --sign - -i local.youtube-discord.helper "$app/Contents/MacOS/YouTubeDiscordHelper"
codesign --force --sign - "$app"
echo "$PWD/$app"
