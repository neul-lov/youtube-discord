#!/bin/zsh
# Builds dist.noindex/YouTube Discord.app with an ad-hoc signature, for use on this Mac only. "noindex" keeps Spotlight from listing the app twice.
set -eu
cd "${0:A:h}/.."
swift build -c release
bin=$(swift build -c release --show-bin-path) app="dist.noindex/YouTube Discord.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/YouTubeDiscord" "$bin/YouTubeDiscordHelper" "$app/Contents/MacOS/"
swift scripts/draw-icon.swift .build/icon.iconset
cp -R Resources/*.lproj "$app/Contents/Resources/"
iconutil -c icns .build/icon.iconset -o "$app/Contents/Resources/icon.icns"
/usr/libexec/PlistBuddy \
  -c "Add :CFBundleExecutable string YouTubeDiscord" \
  -c "Add :CFBundleIdentifier string local.youtube-discord" \
  -c "Add :CFBundleName string YouTube Discord" \
  -c "Add :CFBundleDisplayName string YouTube Discord" -c "Add :LSHasLocalizedDisplayName bool true" \
  -c "Add :CFBundleIconFile string icon" \
  -c "Add :CFBundlePackageType string APPL" \
  -c "Add :CFBundleShortVersionString string 1.0" \
  -c "Add :CFBundleVersion string 1" \
  -c "Add :CFBundleDevelopmentRegion string en" \
  -c "Add :LSMinimumSystemVersion string 15.0" \
  -c "Add :NSHighResolutionCapable bool true" "$app/Contents/Info.plist" >/dev/null
codesign --force --sign - -i local.youtube-discord.helper "$app/Contents/MacOS/YouTubeDiscordHelper"
codesign --force --sign - "$app"
echo "$PWD/$app"
