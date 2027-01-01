// ==UserScript==
// @name         유튜브 디스코드
// @namespace    local.youtube-discord
// @version      2.3.0
// @description  유튜브에서 듣는 노래의 제목, 채널, 썸네일, 재생 위치를 이 맥의 '유튜브 디스코드' 도우미에만 알립니다.
// @match        https://www.youtube.com/*
// @match        https://music.youtube.com/*
// @run-at       document-start
// @noframes
// @grant        GM.xmlHttpRequest
// ==/UserScript==

// 유튜브 말고 다른 페이지에서는 돌지 않고, 보고 있는 주소나 기록은 보내지 않는다.
// scripts/install.sh가 @KEY@를 이 맥에서만 쓰는 비밀값으로 바꿔 Userscripts 폴더에 넣는다.
// @grant가 있으면 페이지와 나뉜 곳에서 돌기 때문에 유튜브 페이지는 이 값을 읽지 못한다.
(() => {
  "use strict";
  const APP = "http://127.0.0.1:41755/", KEY = "@KEY@";
  const tab = crypto.randomUUID(), isMusicSite = location.hostname === "music.youtube.com";
  // 재생, 정지, 건너뛰기, 곡 바뀜, 탭 닫기 때만 알린다. 사파리가 갑자기 꺼지면 그것도 못 알리므로,
  // 듣는 동안에는 1분에 한 번 아직 듣고 있다고 알린다. 도우미는 2분 넘게 소식이 없으면 표시를 지운다.
  const BEAT_MS = 60000;
  const AD = ".ad-showing, .ad-interrupting";
  const kinds = new Map();
  let video = null, isShown = false, isBusy = false, isStale = false, timer = 0, failures = 0, misses = 0, told = null;

  // 204는 받음, 202는 설정에 따라 띄우지 않는 영상, 0은 도우미가 꺼져 있음
  async function send(message) {
    const answer = GM.xmlHttpRequest({
      method: "POST", url: APP, headers: { "Content-Type": "text/plain" }, timeout: 3000,
      data: JSON.stringify({ key: KEY, tab, ...message }),
    });
    const late = new Promise((done) => setTimeout(done, 5000));
    try { return (await Promise.race([answer, late]))?.status ?? 0; } catch { return 0; }
  }

  // 노래가 확실히 아닌 영상만 뺀다. 노래는 엔터테인먼트, 게임, 애니메이션 같은 분류로도 많이 올라온다.
  // '음악' 분류는 늘 띄운다. 그 밖에는 제목에 리액션, 강의 같은 말이 있거나, 뉴스나 교육 같은 분류인데 노래라는 단서가 없으면 뺀다.
  const OTHER = ["News & Politics", "Education", "Sports", "Howto & Style", "Science & Technology", "Autos & Vehicles", "Travel & Events", "Pets & Animals", "Nonprofits & Activism"];
  const NOT_SONG = /(?<![a-z])(reaction|reacts to|reacting to|review|unboxing|vlog|tutorial|podcast|interview|trailer|gameplay|let's play|mukbang|breaking news)(?![a-z])|리액션|리뷰|언박싱|브이로그|강의|강좌|인강|튜토리얼|팟캐스트|인터뷰|예고편|비하인드|메이킹|먹방|공략|뉴스|ゲーム実況|解説|レビュー|切り抜き|ニュース/;
  // 제목이나 태그에 있으면 노래라는 단서가 되는 말과, 설명에 적힌 작곡가나 음원 사이트 주소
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

  // 유튜브를 새로 연 첫 영상은 지금 페이지 안에 정보가 들어 있어 다시 받지 않는다. 다음 곡으로 넘어간 뒤에는 첫 영상 것만 남아 있다.
  const ownPage = (id) => [...document.scripts].find((script) => script.textContent.includes(`"videoDetails":{"videoId":"${id}"`))?.textContent;

  // 공개 영상인지는 재생 화면 어디에도 안 나와서, 보고 있는 영상의 페이지를 유튜브에서 한 번 더 받아 읽는다.
  // 로그인 정보 없이 받으면 유튜브가 로봇으로 보고 막을 때가 있어, 평소에 열 때처럼 받는다. 못 읽으면 적어 두지 않고 다음에 다시 읽는다.
  // 일부 공개와 비공개 영상은 친구에게 보이지 않게 숨긴다.
  async function kind({ id, title }) {
    if (isMusicSite) return "music";
    if (kinds.has(id)) return kinds.get(id);
    try {
      // 필요한 세 값이 나오면 나머지는 받지 않는다.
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
      if (!isUnlisted || !isPrivate) return "unknown"; // 공개 영상인지 모르면 띄우지 않는다.
      kinds.set(id, isUnlisted !== "false" || isPrivate !== "false" ? "hidden" : isSong(category?.replace("\\u0026", "&"), title, page.join("")) ? "music" : "video");
      return kinds.get(id);
    } catch { return "unknown"; }
  }

  // 지금 듣는 것. 안 듣고 있으면 null, 다음 영상으로 바뀌는 중이라 아직 모르면 undefined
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

  // 소리 조절이나 건너뛰기는 한꺼번에 여러 번 알려 오므로 잠깐 모은다.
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

  // 지금 상태를 한 번 알린다. 다음 일이 없어도 다시 알려야 하면 그때까지의 시간을 돌려준다.
  async function tell() {
    let song = current();
    if (song === undefined) return Math.min(1000 * 2 ** misses++, BEAT_MS);
    misses = 0;
    // 이미 알린 그대로면(소리 크기만 바뀌었을 때) 다음 알림까지 그냥 둔다.
    const now = Date.now(), same = (song) => [song.id, song.title, song.artist, song.rate, song.duration].join("\n");
    const start = (song) => Date.now() - song.position * 1000 / song.rate;
    if (song && isShown && told.what === same(song) && Math.abs(told.start - start(song)) < 2000 && now - told.at < BEAT_MS - 1000) return told.at + BEAT_MS - now;
    if (song && kinds.get(song.id) !== "hidden") {
      // 도우미가 꺼져 있으면 영상 종류도 알아보지 않는다.
      if (!isShown && !kinds.has(song.id) && !(await send({ playing: false }))) return BEAT_MS;
      const type = await kind(song), id = song.id;
      song = current(); // 기다리는 동안 바뀌었을 수 있다.
      if (song === undefined || (song && song.id !== id)) return 500;
      if (song && type === "unknown") {
        isShown = false;
        await send({ playing: false }); // 앞 곡을 지운다.
        return Math.min(20000 * 2 ** failures++, 600000); // 유튜브가 막았을 때 자꾸 열면 더 오래 막힌다.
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

  // 광고가 끝난 것은 따로 알려 주는 일이 없어, 플레이어의 광고 표시가 사라지는 것을 본다.
  const ads = new MutationObserver(() => {
    if (!video?.closest(AD)) { ads.disconnect(); soon(); }
  });

  // 홈 화면의 미리 보기 영상은 플레이어 밖에 있어 걸러진다.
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
