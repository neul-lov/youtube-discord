#!/bin/zsh
# 유튜브 디스코드를 넣고 뺀다. 먼저 scripts/build-app.sh로 앱을 만들어 둔다.
#   install  앱을 응용 프로그램 폴더에, 유튜브 스크립트를 사파리 Userscripts 폴더에 넣고 도우미를 launchd에 등록한다.
#            WinRunner에 들어 있던 유튜브 표시는 끈다. 두 번 뜨지 않게 하기 위해서다. 디스코드 ID와 설정은 이어받는다.
#   back     바로 전에 넣었던 앱과 스크립트로 바꾼다. 설정은 그대로 둔다. 한 번 더 하면 다시 돌아온다.
#   undo     모두 빼고, WinRunner에 들어 있던 유튜브 표시를 되살린다.
#   remove   모두 뺀다.
#   status   지금 들어 있는지 본다.
# 아래 이름들을 환경 변수로 주면 다른 자리에서 시험할 수 있다.
set -eu
root=${0:A:h:h} name="유튜브 디스코드.app"
apps=${APPS:-/Applications} folder=${SCRIPTS:-$HOME/Documents/Userscripts} agents=${AGENTS:-$HOME/Library/LaunchAgents} backup=${BACKUP:-$root/backup}
label=${LABEL:-local.youtube-discord} domain=${DOMAIN:-local.youtube-discord} old=${OLD:-local.winrunner.app} port=${PORT:-41755}
app="$apps/$name" file="$folder/youtube-discord.user.js" plist="$agents/$label.plist" user=gui/$UID
before="$backup/before" script="$backup/before.user.js" oldfile="$folder/winrunner-youtube-music.user.js" saved="$backup/winrunner-youtube-music.user.js"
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
    [ -d "$root/dist.noindex/$name" ] || { echo "앱을 먼저 만들어 주세요: scripts/build-app.sh"; exit 1; }
    [ -d "$folder" ] || { echo "Userscripts 폴더가 없어요: $folder"; exit 1; }
    codesign -v "$root/dist.noindex/$name"
    id=$(get "$domain" app); [ -n "$id" ] || id=$(get "$old" shell.discordApp)
    on=1; [ "$(get "$old" shell.music)" != 0 ] || [ -e "$plist" ] || on=0
    if [ -e "$plist" ]; then launchctl print $user/$label >/dev/null 2>&1 || on=0; fi # 꺼 둔 채 새로 넣으면 꺼진 채로 둔다.
    [ -n "$(get "$domain" videos)" ] || [ "$(get "$old" shell.musicVideos)" != 1 ] || defaults write "$domain" videos -bool true
    key=$(get "$domain" key); [ -n "$key" ] || key=$(openssl rand -hex 32) # 다시 넣을 때 바꾸면 열려 있던 유튜브가 거절된다.
    mkdir -p "$agents" "$apps"; rm -f "$plist.new"
    /usr/libexec/PlistBuddy -c "Add :Label string $label" \
      -c "Add :ProgramArguments array" -c "Add :ProgramArguments:0 string $app/Contents/MacOS/YouTubeDiscordHelper" -c "Add :ProgramArguments:1 string $domain" \
      -c "Add :AssociatedBundleIdentifiers string local.youtube-discord" \
      -c "Add :Sockets dict" -c "Add :Sockets:Listener dict" -c "Add :Sockets:Listener:SockNodeName string 127.0.0.1" \
      -c "Add :Sockets:Listener:SockServiceName string $port" -c "Add :Sockets:Listener:SockFamily string IPv4" "$plist.new" >/dev/null
    [ -z "${DISCORD:-}" ] || /usr/libexec/PlistBuddy -c "Add :ProgramArguments:2 string $DISCORD" "$plist.new"
    stop
    rm -rf "$app.new"; cp -Rc "$root/dist.noindex/$name" "$app.new"
    if [ -d "$app" ] && ! diff -rq "$app" "$app.new" >/dev/null; then mkdir -p "$backup"; rm -rf "$before"; mv "$app" "$before"; fi
    rm -rf "$app"; mv "$app.new" "$app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app" || true # 응용 프로그램 목록에 바로 나오게 한다.
    defaults write "$domain" app "$id"; defaults write "$domain" key "$key"
    if [ -e "$oldfile" ]; then (umask 077; mkdir -p "$backup"; mv "$oldfile" "$saved"); fi
    defaults delete "$old" shell.musicKey 2>/dev/null || true
    if [ -e "$file" ]; then (umask 077; mkdir -p "$backup"; cp "$file" "$script.new"); fi
    (umask 077; sed -e "s/@KEY@/$key/" -e "s/127.0.0.1:41755/127.0.0.1:$port/" "$root/browser/youtube-discord.user.js" > "$file.new")
    if [ -e "$script.new" ] && ! cmp -s "$file" "$file.new"; then mv "$script.new" "$script"; else rm -f "$script.new"; fi
    mv "$file.new" "$file"
    mv "$plist.new" "$plist"
    if [ $on = 1 ]; then launchctl enable $user/$label; launchctl bootstrap $user "$plist"; echo "넣었어요. 열려 있는 유튜브는 새로고침하면 적용돼요."
    else echo "넣었지만 전에 꺼 두셔서 꺼 두었어요. 앱에서 켤 수 있어요."; fi
    [ -n "$id" ] || echo "디스코드 애플리케이션 ID가 없어요. 앱을 열어 적어 주세요." ;;
  back)
    [ -d "$app" ] && [ -d "$before" ] || { echo "바로 전 앱이 없어요."; exit 1; }
    on=0; if launchctl print $user/$label >/dev/null 2>&1; then on=1; fi
    stop
    mv "$app" "$before.new"; mv "$before" "$app"; mv "$before.new" "$before"
    if [ -e "$script" ]; then mv "$file" "$script.new"; mv "$script" "$file"; mv "$script.new" "$script"; fi
    [ $on = 0 ] || launchctl bootstrap $user "$plist"
    echo "바로 전 것으로 바꿨어요. 유튜브를 새로고침해 주세요." ;;
  undo)
    remove
    if [ -e "$saved" ]; then
      key=$(sed -n 's/.*KEY = "\([0-9a-f]\{64\}\)".*/\1/p' "$saved")
      defaults write "$old" shell.musicKey "$key"; mv "$saved" "$oldfile"; echo "빼고, WinRunner의 유튜브 표시를 되살렸어요. 유튜브를 새로고침해 주세요."
    else echo "뺐어요. 되살릴 WinRunner의 유튜브 스크립트는 없어요."; fi ;;
  remove) remove; rm -f "$saved"; echo "뺐어요." ;;
  status)
    key=$(get "$domain" key)
    [ -d "$app" ] && echo "앱 있음" || echo "앱 없음"
    [ -n "$key" ] && grep -qF "$key" "$file" 2>/dev/null && echo "유튜브 스크립트 있음" || echo "유튜브 스크립트 없음"
    launchctl print $user/$label >/dev/null 2>&1 && echo "켜짐(노래를 들을 때만 돎)" || echo "꺼짐"
    [ -e "$oldfile" ] && echo "WinRunner의 옛 유튜브 스크립트 있음" || true ;;
  *) echo "쓰는 법: $0 install | back | undo | remove | status"; exit 1 ;;
esac
