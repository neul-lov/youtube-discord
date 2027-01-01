// ==UserScript==
// @name         유튜브 디스코드
// @namespace    local.youtube-discord
// @version      2.0.0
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
  let video = null, isShown = false, isBusy = false, isStale = false, timer = 0;

  // 204는 받음, 202는 설정에 따라 띄우지 않는 영상, 0은 도우미가 꺼져 있음
  async function send(message) {
    const answer = GM.xmlHttpRequest({
      method: "POST", url: APP, headers: { "Content-Type": "text/plain" }, timeout: 3000,
      data: JSON.stringify({ key: KEY, tab, ...message }),
    });
    const late = new Promise((done) => setTimeout(done, 5000));
    try { return (await Promise.race([answer, late]))?.status ?? 0; } catch { return 0; }
  }

  // 영상 종류는 재생 화면 어디에도 안 나와서, 로그인 정보 없이 받은 영상 페이지에서 읽는다. 시청 기록에는 남지 않는다.
  // 일부 공개와 비공개 영상은 친구에게 보이지 않게 숨긴다.
  async function kind(id) {
    if (isMusicSite) return "music";
    if (kinds.has(id)) return kinds.get(id);
    try {
      // 필요한 세 값이 나오면 나머지는 받지 않는다.
      const reader = (await fetch("/watch?v=" + id, { credentials: "omit" })).body.getReader(), decoder = new TextDecoder();
      const names = [/"category":"([^"]*)"/, /"isUnlisted":(true|false)/, /"isPrivate":(true|false)/], found = [];
      let text = "";
      for (let part; names.some((_, n) => !found[n]) && !(part = await reader.read()).done;) {
        text = text.slice(-100) + decoder.decode(part.value, { stream: true });
        names.forEach((name, n) => { found[n] ||= text.match(name)?.[1]; });
      }
      reader.cancel().catch(() => {});
      const [category, isUnlisted, isPrivate] = found;
      kinds.set(id, !category || isUnlisted !== "false" || isPrivate !== "false" ? "hidden" : category === "Music" ? "music" : "video");
    } catch { kinds.set(id, "hidden"); }
    if (kinds.get(id) === "hidden") setTimeout(() => kinds.delete(id), 300000); // 잠깐 못 읽었을 수 있다.
    return kinds.get(id);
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
    if (song === undefined) return 1000;
    if (song && kinds.get(song.id) !== "hidden") {
      // 도우미가 꺼져 있으면 영상 종류도 알아보지 않는다.
      if (!isShown && !kinds.has(song.id) && !(await send({ playing: false }))) return BEAT_MS;
      const type = await kind(song.id), id = song.id;
      song = current(); // 기다리는 동안 바뀌었을 수 있다.
      if (song === undefined || (song && song.id !== id)) return 500;
      if (song && type !== "hidden") {
        const status = await send({ playing: true, music: type === "music", ...song });
        isShown = status === 204;
        return status === 202 ? 0 : BEAT_MS;
      }
    }
    if (isShown) { isShown = false; await send({ playing: false }); }
    return 0;
  }

  // 광고가 끝난 것은 따로 알려 주는 일이 없어, 플레이어의 광고 표시가 사라지는 것을 본다.
  const ads = new MutationObserver(() => {
    if (!video?.closest(AD)) { ads.disconnect(); report(); }
  });

  // 홈 화면의 미리 보기 영상은 플레이어 밖에 있어 걸러진다.
  function changed(event) {
    const target = event.target;
    if (!(target instanceof HTMLVideoElement) || !target.closest("#movie_player, ytmusic-player")) return;
    video = target;
    const ad = video.closest(AD);
    if (ad) ads.observe(ad, { attributeFilter: ["class"] });
    report();
  }
  for (const name of ["playing", "pause", "ended", "emptied", "seeked", "ratechange", "volumechange", "durationchange"]) {
    document.addEventListener(name, changed, true);
  }
  window.addEventListener("pagehide", () => { if (isShown) { isShown = false; send({ playing: false }); } });
})();
