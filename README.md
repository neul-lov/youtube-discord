# YouTube Discord

Shows the song you are playing on YouTube in Safari on your Discord profile as "Listening to", with its title, channel, thumbnail and progress bar. Friends get a "Listen along" button that opens the same video. macOS only.

This is a personal project. It is not affiliated with Discord or YouTube.

## Install

You need:

- macOS 15 or later, and Xcode or its command line tools (Swift 6) to build the app
- The Discord desktop app, with activity sharing turned on in its settings
- The [Userscripts](https://github.com/quoid/userscripts) extension for Safari, turned on and allowed on all websites. It has to reach youtube.com and the helper at 127.0.0.1.
- The ID of a Discord application of your own. Create one in the [Discord developer portal](https://discord.com/developers/applications) and copy its Application ID. No bot or token is needed.

Then:

1. In the Userscripts app, set the script folder to `~/Documents/Userscripts`. To use another folder, put `SCRIPTS=/path/to/folder` in front of every `scripts/install.sh` command.
2. Build: `scripts/build-app.sh`
3. Install: `scripts/install.sh install`
4. Open YouTube Discord from Applications and enter your application ID.
5. Reload any open YouTube page.

macOS may say once that a background item was added. That is the helper described below.

Discord shows the "Listen along" button to other people only, not on your own profile.

## Use

- Open YouTube Discord to turn it on or off, to show videos that are not songs too, or to change the ID. You can close the window afterwards.
- `scripts/install.sh back` returns to the version before the last install. Run it again to undo that.
- `scripts/install.sh remove` removes everything. `scripts/install.sh status` shows what is installed.

The app and the button are in English, or in Korean on a Mac set to Korean.

## How it works

1. `browser/youtube-discord.user.js` runs on YouTube only. It reports to `http://127.0.0.1:41755` when you play, pause, seek, change songs, mute or close the tab.
2. launchd listens on that port and starts the helper (`Sources/Helper`) when a report arrives. Otherwise no process runs.
3. The helper passes the song to Discord through its local Rich Presence socket. Discord clears the song when that connection closes, so the helper sleeps and holds it while a song plays. It exits 20 seconds after the music stops.
4. `Sources/App` is only the settings window. Turning it off there stops the helper and closes the port.

Details:

- While a song plays, the script also reports once a minute, because a Safari crash can't be reported. The helper clears the song after 130 seconds without a report, or 5 seconds after the song should have ended. If you start Discord later, the song appears with the next report.
- `install` makes a secret that only the script and the helper know. Reports from other web pages are refused, though they can wake the helper for a moment.
- Everything is shown except videos that are clearly not songs: those with words like reaction, review, lecture, vlog or news in the title, and those in categories like News, Education or Sports with no hint of a song in the title, tags or description. Videos in the Music category are always shown. The word lists cover English, Korean and Japanese.
- Unlisted videos, private videos and Shorts are never shown.
- To learn the category, and whether a video is public, the script reads the page that is already open. For the next videos it fetches their YouTube page once, only as far as needed (about 240 KB compressed).
- Brackets like "[Official MV]" and the channel endings "- Topic" and "VEVO" are left out.
- Nothing you play is stored. Discord gets the title, channel, thumbnail address, video link (the video ID only, no playlist) and the start and end times.

## Test

```
swift test
node Tests/browser/mock.js browser/youtube-discord.user.js
```

The environment variables at the top of `scripts/install.sh` let you test an install in other folders and on another port.

## License

[MIT](LICENSE)
