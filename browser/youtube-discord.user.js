// ==UserScript==
// @name         YouTube Discord
// @namespace    local.youtube-discord
// @version      2.3.1
// @description  Tells the YouTube Discord helper on this Mac, and nothing else, the title, channel, thumbnail and position of the song you are playing.
// @match        https://www.youtube.com/*
// @match        https://music.youtube.com/*
// @run-at       document-start
// @noframes
// @grant        GM.xmlHttpRequest
// ==/UserScript==

// Runs on YouTube only, and sends neither your history nor anything about other pages.
// scripts/install.sh replaces @KEY@ with a secret made on this Mac and puts the result in the Userscripts folder.
// Because of @grant this runs in a world of its own, so the YouTube page can't read the secret.
(() => {
  "use strict";
  const APP = "http://127.0.0.1:41755/", KEY = "@KEY@";
  const tab = crypto.randomUUID(), isMusicSite = location.hostname === "music.youtube.com";
  // Reports only on play, pause, seek, song change and tab close. A Safari crash can't be reported,
  // so while a song plays it also says "still listening" once a minute. The helper clears the song after two silent minutes.
  const BEAT_MS = 60000;
  const AD = ".ad-showing, .ad-interrupting";
  const kinds = new Map();
  let video = null, isShown = false, isBusy = false, isStale = false, timer = 0, failures = 0, misses = 0, told = null;

  // 204: accepted, 202: a video the settings leave out, 0: the helper is off
  async function send(message) {
    const answer = GM.xmlHttpRequest({
      method: "POST", url: APP, headers: { "Content-Type": "text/plain" }, timeout: 3000,
      data: JSON.stringify({ key: KEY, tab, ...message }),
    });
    const late = new Promise((done) => setTimeout(done, 5000));
    try { return (await Promise.race([answer, late]))?.status ?? 0; } catch { return 0; }
  }

  // Leaves out only what is clearly not a song, because many songs are uploaded as Entertainment, Gaming or Film & Animation.
  // Music is always shown. Anything else is left out if its title says reaction, tutorial and so on, or if it is in a category below and nothing hints at a song.
  const OTHER = ["News & Politics", "Education", "Sports", "Howto & Style", "Science & Technology", "Autos & Vehicles", "Travel & Events", "Pets & Animals", "Nonprofits & Activism"];
  // The Korean and Japanese words mean the same kinds of things: reaction, review, unboxing, vlog, lecture, podcast, interview, trailer, behind the scenes, eating show, game guide, news.
  const NOT_SONG = /(?<![a-z])(reaction|reacts to|reacting to|review|unboxing|vlog|tutorial|podcast|interview|trailer|gameplay|let's play|mukbang|breaking news)(?![a-z])|리액션|리뷰|언박싱|브이로그|강의|강좌|인강|튜토리얼|팟캐스트|인터뷰|예고편|비하인드|메이킹|먹방|공략|뉴스|ゲーム実況|解説|レビュー|切り抜き|ニュース/;
  // Hints at a song: words in the title or tags (Korean and Japanese for music video, music, song, cover, playlist, lyrics, performance, Vocaloid),
  // and credits (composer, lyricist, arranger) or music store links in the description
  const SONG = /(?<![a-z])(m\/?v|pv|ost|bgm|feat|music|songs?|cover|[kj]-?pop|playlist|lyrics?|karaoke|piano|instrumental|remix|vocaloid|lo-?fi)(?![a-z])|뮤비|뮤직|노래|음악|커버|플레이\s?리스트|가사|연주|브금|가요|音楽|曲|歌|演奏|ボカロ|初音ミク/;
  const CREDIT = /open\.spotify\.com\/|music\.apple\.com|linkco\.re|lnk\.to|ffm\.to|(작곡|작사|편곡|作詞|作曲|編曲|(?<![a-z])(vocals?|composer|arrangement))\s*[:：/&]/;
  const plain = (text) => text.normalize("NFKC").toLowerCase();
  function isSong(category, title, page) {
    if (category === "Music") return true;
    if (NOT_SONG.test(plain(title))) return false;
    if (!OTHER.includes(category)) return true;
    const value = (name) => { try { return JSON.parse(page.match(name)[1]); } catch { return ""; } };
    const tags = value(/"keywords":(\[[^\]]*\])/), about = value(/"shortDescription":("(?:[^"\\]|\\.)*")/);
    return SONG.test(plain(title)) || [...tags].filter((tag) => SONG.test(plain(tag))).length >= 2 || CREDIT.test(plain(about));
  }

  // The first video after a page load has its details in the page itself. After moving on to the next video, the page still holds only the first one's.
  const ownPage = (id) => [...document.scripts].find((script) => script.textContent.includes(`"videoDetails":{"videoId":"${id}"`))?.textContent;

  // Nothing on the watch page reliably says if a video is public, so its page is fetched from YouTube once more.
  // Without cookies YouTube sometimes takes this for a robot and refuses, so it is fetched like a normal visit. A failed read is not remembered and is tried again later.
  // Unlisted and private videos stay hidden from friends.
  async function kind({ id, title }) {
    if (isMusicSite) return "music";
    if (kinds.has(id)) return kinds.get(id);
    try {
      // Stops downloading once the three values are found.
      const own = ownPage(id);
      const reader = (own ? new Response(own) : await fetch("/watch?v=" + id, { signal: AbortSignal.timeout(10000) })).body.getReader(), decoder = new TextDecoder();
      const names = [/"category":"([^"]*)"/, /"isUnlisted":(true|false)/, /"isPrivate":(true|false)/], found = [], page = [];
      let text = "";
      for (let part; names.some((_, n) => !found[n]) && !(part = await reader.read()).done;) {
        page.push(decoder.decode(part.value, { stream: true }));
        text = text.slice(-100) + page.at(-1);
        names.forEach((name, n) => { found[n] ||= text.match(name)?.[1]; });
      }
      reader.cancel().catch(() => {});
      const [category, isUnlisted, isPrivate] = found;
      if (!isUnlisted || !isPrivate) return "unknown"; // Not shown unless known to be public.
      kinds.set(id, isUnlisted !== "false" || isPrivate !== "false" ? "hidden" : isSong(category?.replace("\\u0026", "&"), title, page.join("")) ? "music" : "video");
      return kinds.get(id);
    } catch { return "unknown"; }
  }

  // What is playing now: null if nothing, undefined if not known yet because the page is moving to the next video
  function current() {
    if (!video?.isConnected || video.paused || video.ended || video.muted || video.volume === 0) return null;
    if (video.closest(AD)) return null;
    const data = navigator.mediaSession?.metadata, art = data?.artwork?.at(-1)?.src ?? "";
    const opened = location.pathname === "/watch" ? new URLSearchParams(location.search).get("v") : null;
    const id = art.match(/\/vi(?:_webp)?\/([\w-]{11})\//)?.[1] ?? (isMusicSite || !data ? opened : null);
    if (!data?.title || (!id && !isMusicSite) || (!isMusicSite && opened && opened !== id)) return undefined;
    return {
      id, title: data.title, artist: data.artist,
      image: id && !art.includes("googleusercontent.com") ? `https://i.ytimg.com/vi/${id}/mqdefault.jpg` : art,
      position: video.currentTime, duration: Number.isFinite(video.duration) ? video.duration : 0, rate: video.playbackRate,
    };
  }

  // Volume changes and seeks come in bursts, so wait a moment and handle them together.
  function soon() {
    clearTimeout(timer);
    misses = 0;
    timer = setTimeout(report, 250);
  }

  async function report() {
    if (isBusy) { isStale = true; return; }
    isBusy = true;
    clearTimeout(timer);
    let wait = 0;
    try {
      do {
        isStale = false;
        wait = await tell();
      } while (isStale);
    } finally { isBusy = false; }
    if (wait) timer = setTimeout(report, wait);
  }

  // Reports the current state once. Returns how long to wait before reporting again even if nothing happens, or 0.
  async function tell() {
    let song = current();
    if (song === undefined) return Math.min(1000 * 2 ** misses++, BEAT_MS);
    misses = 0;
    // Nothing new to say, such as after a volume change: wait for the next regular report.
    const now = Date.now(), same = (song) => [song.id, song.title, song.artist, song.rate, song.duration].join("\n");
    const start = (song) => Date.now() - song.position * 1000 / song.rate;
    if (song && isShown && told.what === same(song) && Math.abs(told.start - start(song)) < 2000 && now - told.at < BEAT_MS - 1000) return told.at + BEAT_MS - now;
    if (song && kinds.get(song.id) !== "hidden") {
      // If the helper is off, don't look up the video either.
      if (!isShown && !kinds.has(song.id) && !(await send({ playing: false }))) return BEAT_MS;
      const type = await kind(song), id = song.id;
      song = current(); // It may have changed meanwhile.
      if (song === undefined || (song && song.id !== id)) return 500;
      if (song && type === "unknown") {
        isShown = false;
        await send({ playing: false }); // Clears the previous song.
        return Math.min(20000 * 2 ** failures++, 600000); // Trying too often while YouTube refuses only makes it last longer.
      }
      failures = 0;
      if (song && type !== "hidden") {
        const status = await send({ playing: true, music: type === "music", ...song });
        isShown = status === 204;
        told = { what: same(song), start: start(song), at: Date.now() };
        return status === 202 ? 0 : BEAT_MS;
      }
    }
    if (isShown) { isShown = false; await send({ playing: false }); }
    return 0;
  }

  // No event tells when an ad ends, so watch for the player's ad class to go away.
  const ads = new MutationObserver(() => {
    if (!video?.closest(AD)) { ads.disconnect(); soon(); }
  });

  // Previews on the home page are outside the player, so they are ignored.
  function changed(event) {
    const target = event.target;
    if (!(target instanceof HTMLVideoElement) || !target.closest("#movie_player, ytmusic-player")) return;
    video = target;
    const ad = video.closest(AD);
    if (ad) ads.observe(ad, { attributeFilter: ["class"] });
    soon();
  }
  for (const name of ["playing", "pause", "ended", "emptied", "seeked", "ratechange", "volumechange", "durationchange"]) {
    document.addEventListener(name, changed, true);
  }
  window.addEventListener("pagehide", () => { if (isShown) { isShown = false; send({ playing: false }); } });
})();
