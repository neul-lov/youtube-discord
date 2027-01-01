// Runs the user script in a mock YouTube page: node Tests/browser/mock.js browser/youtube-discord.user.js
const fs=require('fs'),vm=require('vm');const src=fs.readFileSync(process.argv[2],'utf8');
function world(pages,cookies){const sent=[],L={};class V{};const box={crypto:{randomUUID:()=>'t'},location:{hostname:'www.youtube.com',pathname:'/watch',search:''},navigator:{mediaSession:{metadata:null}},
 HTMLVideoElement:V,MutationObserver:class{observe(){}disconnect(){}},document:{scripts:[],addEventListener:(n,f)=>L[n]=f},window:{addEventListener(){}},URLSearchParams,Response,TextDecoder,AbortSignal,setTimeout:(f,ms)=>setTimeout(f,ms/100),clearTimeout,console,
 GM:{xmlHttpRequest:async o=>{const d=JSON.parse(o.data);sent.push(d);return{status:!d.playing?204:d.music?204:202}}},
 fetch:async(u,o)=>{box.fetches.push(o.credentials??'same-origin');const p=pages[u.slice(-11)];const t=typeof p=='function'?p(o):p;if(t instanceof Error)throw t;let k=0;return{body:{getReader:()=>({read:async()=>k++?{done:true}:{value:new TextEncoder().encode(t)},cancel:async()=>{}})}}},fetches:[]};
 vm.runInNewContext(src,box);const v=new V();Object.assign(v,{isConnected:true,paused:false,ended:false,muted:false,volume:1,currentTime:5,duration:200,playbackRate:1,closest:s=>s.includes('#movie_player')?{}:null});
 return{sent,box,v,fire:n=>L[n]({target:v}),play(id,title){box.location.search='?v='+id;box.navigator.mediaSession.metadata={title,artist:'a',artwork:[{src:`https://i.ytimg.com/vi/${id}/h.jpg`}]};L.playing({target:v})}}}
const pg=(c,u='false')=>`"category":"${c}" "isUnlisted":${u} "isPrivate":false`,wait=ms=>new Promise(r=>setTimeout(r,ms)),last=w=>w.sent.at(-1);
(async()=>{let bad=0;const ok=(n,c)=>{if(!c)bad++;console.log(c?'ok  ':'FAIL',n)};
 // category, title, should it show, tags, description. Korean titles test the Korean words: reaction, vlog, review, lecture, highlights and plain titles.
 const t=[['Entertainment','STELLIVE - FANFARE! [Official MV]',1],['Entertainment','テオ / 初音ミク',1],['Film \\u0026 Animation','【東方】Bad Apple!! ＰＶ【影絵】',1],['Gaming','메이플스토리 마을',1],['People \\u0026 Blogs','제목만으로는 모를 노래',1],
  ['Music','컴백 비하인드',1],['Entertainment','아이브 MV 리액션',0],['People \\u0026 Blogs','제주도 브이로그',0],['Gaming','신작 게임 리뷰',0],
  ['News \\u0026 Politics','오늘의 소식',0],['Education','수능 수학 3강',0],['Education','ABC Song',1],['Sports','결승전 하이라이트',0],['Travel \\u0026 Events','무대',0],
  ['Travel \\u0026 Events','무대',1,['kpop','노래']],['Education','무대',1,[],'인사말 "안녕"\n作曲：누구'],['Education','무대',0,['song'],'BGM 없음'],['','분류를 모름',1]];
 for(const[category,title,want,tags=[],about='']of t){const w=world({aaaaaaaaaaa:`"keywords":${JSON.stringify(tags)},"shortDescription":${JSON.stringify(about)} `+(category?pg(category):pg('').replace('"category":""',''))});w.play('aaaaaaaaaaa',title);await wait(20);ok(`${category} | ${title}`,last(w).playing&&last(w).music===!!want)}
 {const w=world({aaaaaaaaaaa:pg('Music'),bbbbbbbbbbb:pg('Music')});w.box.document.scripts=[{textContent:'var x'},{textContent:'"videoDetails":{"videoId":"aaaaaaaaaaa" '+pg('Music')}];
  w.play('aaaaaaaaaaa','x');await wait(30);ok('first video read from the page itself',last(w).playing&&w.box.fetches.length===0);
  const count=w.sent.length;for(let i=0;i<20;i++){w.fire('volumechange');await wait(1)}await wait(20);ok('volume changes send nothing',w.sent.length===count);
  w.v.currentTime=90;for(let i=0;i<5;i++)w.fire('seeked');await wait(20);ok('burst of seeks sends once',w.sent.length===count+1&&last(w).position===90);
  w.v.paused=true;w.fire('pause');await wait(20);ok('pause clears',last(w).playing===false);w.v.paused=false;w.fire('playing');await wait(20);ok('play shows again',last(w).playing);
  w.play('bbbbbbbbbbb','y');await wait(30);ok('next video is fetched',last(w).id==='bbbbbbbbbbb'&&w.box.fetches.length===1)}
 let n=0;let w=world({aaaaaaaaaaa:()=>n++?pg('Music'):new TypeError('sorry page')});w.play('aaaaaaaaaaa','x y');await wait(50);ok('blocked: not shown yet',!w.sent.some(s=>s.playing));await wait(300);ok('blocked once, then shown',last(w).playing&&last(w).music);
 w=world({aaaaaaaaaaa:pg('Music','true')});w.play('aaaaaaaaaaa','x MV');await wait(300);ok('unlisted hidden, read once',!w.sent.some(s=>s.playing)&&w.box.fetches.length==1);
 w=world({aaaaaaaaaaa:pg('Music'),bbbbbbbbbbb:'"category":"Music"'});w.play('aaaaaaaaaaa','x');await wait(20);w.play('bbbbbbbbbbb','y');await wait(20);ok('unreadable next song clears the old one',last(w).playing===false);
 console.log(bad?'BAD '+bad:'all ok');process.exit(bad)})();
