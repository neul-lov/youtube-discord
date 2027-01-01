// 흉내 낸 유튜브 페이지에서 스크립트를 돌려 본다: node Tests/browser/mock.js browser/youtube-discord.user.js
const fs=require('fs'),vm=require('vm');const src=fs.readFileSync(process.argv[2],'utf8');
function world(pages,cookies){const sent=[],L={};class V{};const box={crypto:{randomUUID:()=>'t'},location:{hostname:'www.youtube.com',pathname:'/watch',search:''},navigator:{mediaSession:{metadata:null}},
 HTMLVideoElement:V,MutationObserver:class{observe(){}disconnect(){}},document:{addEventListener:(n,f)=>L[n]=f},window:{addEventListener(){}},URLSearchParams,TextDecoder,AbortSignal,setTimeout:(f,ms)=>setTimeout(f,ms/100),clearTimeout,console,
 GM:{xmlHttpRequest:async o=>{const d=JSON.parse(o.data);sent.push(d);return{status:!d.playing?204:d.music?204:202}}},
 fetch:async(u,o)=>{box.fetches.push(o.credentials??'same-origin');const p=pages[u.slice(-11)];const t=typeof p=='function'?p(o):p;if(t instanceof Error)throw t;let k=0;return{body:{getReader:()=>({read:async()=>k++?{done:true}:{value:new TextEncoder().encode(t)},cancel:async()=>{}})}}},fetches:[]};
 vm.runInNewContext(src,box);const v=new V();Object.assign(v,{isConnected:true,paused:false,ended:false,muted:false,volume:1,currentTime:5,duration:200,playbackRate:1,closest:s=>s.includes('#movie_player')?{}:null});
 return{sent,box,play(id,title){box.location.search='?v='+id;box.navigator.mediaSession.metadata={title,artist:'a',artwork:[{src:`https://i.ytimg.com/vi/${id}/h.jpg`}]};L.playing({target:v})}}}
const pg=(c,u='false')=>`"category":"${c}" "isUnlisted":${u} "isPrivate":false`,wait=ms=>new Promise(r=>setTimeout(r,ms)),last=w=>w.sent.at(-1);
(async()=>{let bad=0;const ok=(n,c)=>{if(!c)bad++;console.log(c?'ok  ':'FAIL',n)};
 const t=[['STELLIVE - FANFARE! [Official MV]',1],['[𝐏𝐥𝐚𝐲𝐥𝐢𝐬𝐭] 내가 좋아하는 애니 𝗢𝗦𝗧 모음',1],['Ed Sheeran - Shape of You 피아노 커버',1],['메이플스토리 마을 브금 (BGM) 모음 [1시간]',1],['아이브 MV 리액션',0],['Minecraft discover most lost update',0],['오늘의 브이로그',0],['How to recover files',0],['커버댄스 도전',0]];
 for(const[title,want]of t){const w=world({aaaaaaaaaaa:pg('Gaming')});w.play('aaaaaaaaaaa',title);await wait(20);ok(title,last(w).playing&&last(w).music===!!want)}
 let n=0;let w=world({aaaaaaaaaaa:()=>n++?pg('Music'):new TypeError('sorry page')});w.play('aaaaaaaaaaa','x y');await wait(50);ok('blocked: not shown yet',!w.sent.some(s=>s.playing));await wait(300);ok('blocked once, then shown',last(w).playing&&last(w).music);
 w=world({aaaaaaaaaaa:pg('Music','true')});w.play('aaaaaaaaaaa','x MV');await wait(300);ok('unlisted hidden, read once',!w.sent.some(s=>s.playing)&&w.box.fetches.length==1);
 w=world({aaaaaaaaaaa:pg('Music'),bbbbbbbbbbb:'nothing'});w.play('aaaaaaaaaaa','x');await wait(20);w.play('bbbbbbbbbbb','y');await wait(20);ok('unreadable next song clears the old one',last(w).playing===false);
 console.log(bad?'BAD '+bad:'all ok');process.exit(bad)})();
