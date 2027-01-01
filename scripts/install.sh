#!/bin/zsh
# Installs and removes YouTube Discord. Build the app first with scripts/build-app.sh.
#   install  Puts the app in Applications and the user script in the Userscripts folder, and registers the helper with launchd.
#            If an old WinRunner with its own YouTube display is there, turns that off so nothing shows twice, and takes over its settings.
#   back     Swaps in the app and script from before the last install and keeps the settings. Run it again to swap back.
#   undo     Removes everything and brings back WinRunner's own YouTube display, if there was one.
#   remove   Removes everything.
#   status   Shows what is installed.
# Set the names below as environment variables to use other places, for example for a test install.
set -eu
root=${0:A:h:h} name="YouTube Discord.app"
apps=${APPS:-/Applications} folder=${SCRIPTS:-$HOME/Documents/Userscripts} agents=${AGENTS:-$HOME/Library/LaunchAgents} backup=${BACKUP:-$root/backup}
label=${LABEL:-local.youtube-discord} domain=${DOMAIN:-local.youtube-discord} old=${OLD:-local.winrunner.app} port=${PORT:-41755}
app="$apps/$name" file="$folder/youtube-discord.user.js" plist="$agents/$label.plist" user=gui/$UID
before="$backup/before" script="$backup/before.user.js" oldfile="$folder/winrunner-youtube-music.user.js" saved="$backup/winrunner-youtube-music.user.js"
was="$apps/유튜브 디스코드.app" # The app's file name before it was translated. install renames it; the other commands work with either.
[ "${1:-}" = install ] || [ -d "$app" ] || [ ! -d "$was" ] || app=$was
get() { defaults read "$1" "$2" 2>/dev/null || true; }
stop() {
  launchctl bootout $user/$label 2>/dev/null || return 0
  for i in {1..50}; do launchctl print $user/$label >/dev/null 2>&1 || return 0; sleep 0.1; done
}
remove() {
  stop
  rm -rf "$app"; rm -f "$file" "$plist"
  defaults delete "$domain" 2>/dev/null || true
}
case "${1:-}" in
  install)
    [ -d "$root/dist.noindex/$name" ] || { echo "Build the app first: scripts/build-app.sh"; exit 1; }
    [ -d "$folder" ] || { echo "No Userscripts folder at $folder. Set SCRIPTS to the folder that the extension uses."; exit 1; }
    codesign -v "$root/dist.noindex/$name"
    id=$(get "$domain" app); [ -n "$id" ] || id=$(get "$old" shell.discordApp)
    on=1; [ "$(get "$old" shell.music)" != 0 ] || [ -e "$plist" ] || on=0
    if [ -e "$plist" ]; then launchctl print $user/$label >/dev/null 2>&1 || on=0; fi # Reinstalling while it is off keeps it off.
    [ -n "$(get "$domain" videos)" ] || [ "$(get "$old" shell.musicVideos)" != 1 ] || defaults write "$domain" videos -bool true
    key=$(get "$domain" key); [ -n "$key" ] || key=$(openssl rand -hex 32) # A new key on reinstall would lock out YouTube pages that are already open.
    mkdir -p "$agents" "$apps"; rm -f "$plist.new"
    /usr/libexec/PlistBuddy -c "Add :Label string $label" \
      -c "Add :ProgramArguments array" -c "Add :ProgramArguments:0 string $app/Contents/MacOS/YouTubeDiscordHelper" -c "Add :ProgramArguments:1 string $domain" \
      -c "Add :AssociatedBundleIdentifiers string local.youtube-discord" \
      -c "Add :Sockets dict" -c "Add :Sockets:Listener dict" -c "Add :Sockets:Listener:SockNodeName string 127.0.0.1" \
      -c "Add :Sockets:Listener:SockServiceName string $port" -c "Add :Sockets:Listener:SockFamily string IPv4" "$plist.new" >/dev/null
    [ -z "${DISCORD:-}" ] || /usr/libexec/PlistBuddy -c "Add :ProgramArguments:2 string $DISCORD" "$plist.new"
    stop
    if [ -d "$was" ]; then rm -rf "$app"; mv "$was" "$app"; fi
    rm -rf "$app.new"; cp -Rc "$root/dist.noindex/$name" "$app.new"
    if [ -d "$app" ] && ! diff -rq "$app" "$app.new" >/dev/null; then mkdir -p "$backup"; rm -rf "$before"; mv "$app" "$before"; fi
    rm -rf "$app"; mv "$app.new" "$app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app" || true # Makes the app show up in the app list right away.
    defaults write "$domain" app "$id"; defaults write "$domain" key "$key"
    if [ -e "$oldfile" ]; then (umask 077; mkdir -p "$backup"; mv "$oldfile" "$saved"); fi
    defaults delete "$old" shell.musicKey 2>/dev/null || true
    if [ -e "$file" ]; then (umask 077; mkdir -p "$backup"; cp "$file" "$script.new"); fi
    (umask 077; sed -e "s/@KEY@/$key/" -e "s/127.0.0.1:41755/127.0.0.1:$port/" "$root/browser/youtube-discord.user.js" > "$file.new")
    if [ -e "$script.new" ] && ! cmp -s "$file" "$file.new"; then mv "$script.new" "$script"; else rm -f "$script.new"; fi
    mv "$file.new" "$file"
    mv "$plist.new" "$plist"
    if [ $on = 1 ]; then launchctl enable $user/$label; launchctl bootstrap $user "$plist"; echo "Installed. Reload any open YouTube page."
    else echo "Installed, but left off because you had turned it off. You can turn it on in the app."; fi
    [ -n "$id" ] || echo "No Discord application ID yet. Open the app and enter it." ;;
  back)
    [ -d "$app" ] && [ -d "$before" ] || { echo "There is no earlier app."; exit 1; }
    on=0; if launchctl print $user/$label >/dev/null 2>&1; then on=1; fi
    stop
    mv "$app" "$before.new"; mv "$before" "$app"; mv "$before.new" "$before"
    if [ -e "$script" ]; then mv "$file" "$script.new"; mv "$script" "$file"; mv "$script.new" "$script"; fi
    [ $on = 0 ] || launchctl bootstrap $user "$plist"
    echo "Swapped in the earlier version. Reload YouTube." ;;
  undo)
    remove
    if [ -e "$saved" ]; then
      key=$(sed -n 's/.*KEY = "\([0-9a-f]\{64\}\)".*/\1/p' "$saved")
      defaults write "$old" shell.musicKey "$key"; mv "$saved" "$oldfile"; echo "Removed, and WinRunner's YouTube display is back. Reload YouTube."
    else echo "Removed. There was no WinRunner script to bring back."; fi ;;
  remove) remove; rm -f "$saved"; echo "Removed." ;;
  status)
    key=$(get "$domain" key)
    [ -d "$app" ] && echo "App: installed" || echo "App: not installed"
    [ -n "$key" ] && grep -qF "$key" "$file" 2>/dev/null && echo "User script: installed" || echo "User script: not installed"
    launchctl print $user/$label >/dev/null 2>&1 && echo "On (runs only while you listen)" || echo "Off"
    [ -e "$oldfile" ] && echo "WinRunner's old YouTube script is still there" || true ;;
  *) echo "Usage: $0 install | back | undo | remove | status"; exit 1 ;;
esac
