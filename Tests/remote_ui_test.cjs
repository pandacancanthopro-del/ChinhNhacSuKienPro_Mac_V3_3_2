const fs=require('fs'),vm=require('vm'),assert=require('assert'),path=require('path');
const html=fs.readFileSync(path.join(__dirname,'../Resources/Remote.html'),'utf8'),js=html.match(/<script>([\s\S]*?)<\/script>/)[1];
class Element{
 constructor(){this.children=[];this.value='';this.hidden=false;this.textContent='';this.dataset={};this.disabled=false;}
 append(...children){this.children.push(...children);}
 replaceChildren(...children){this.children=children;}
 setAttribute(){}
 get options(){return this.children;}
}
const ids={};for(const m of html.matchAll(/id="([^"]+)"/g))ids[m[1]]=new Element();
const buttons=[...html.matchAll(/data-cmd="([^"]+)"/g)].map(m=>{const e=new Element();e.dataset.cmd=m[1];return e});
const store={}, token='A'.repeat(48);let requests=[];
const state={queue:[],queueCount:0,title:'',songID:'',position:0,duration:0,volume:70,muted:false,effectVolume:70,effects:['Vỗ tay','Reo hò'],message:'',fxCount:0,fxPlaying:false,fxAutoDuck:false,fxDucking:false,queueRevision:'r0',stageState:'idle',stageLabel:'Chưa phát',quickSlots:[{slot:0,id:'q0',title:'Nhạc nhanh'},{slot:1,id:'',title:'(trống)'}]};
async function fetch(_,request){
 const x=JSON.parse(request.body);requests.push(x);
 let status=200,result=state;const oldQueue=JSON.stringify(state.queue);
 if(x.command==='pairDevice'){status=x.pin==='123456'?200:403;result=status===200?{token}:{error:'PIN không đúng'};}
 else if(x.token!==token){status=403;result={error:'Cần ghép đôi lại'};}
 else{
  switch(x.command){
   case 'shareAdd':if(!state.queue.some(o=>o.id===x.value))state.queue.push({id:x.value,title:x.expected||x.value});break;
   case 'queuePlay':if(state.queue[Number(x.value)]?.id===x.expected){state.title=state.queue.splice(Number(x.value),1)[0].title;state.duration=120;state.position=1;state.songID=x.expected;state.stageState='playing';state.stageLabel='Đang phát';}break;
   case 'queueUp':{const i=Number(x.value);if(i>0&&state.queue[i]?.id===x.expected)[state.queue[i-1],state.queue[i]]=[state.queue[i],state.queue[i-1]];break;}
   case 'queueDown':{const i=Number(x.value);if(i+1<state.queue.length&&state.queue[i]?.id===x.expected)[state.queue[i+1],state.queue[i]]=[state.queue[i],state.queue[i+1]];break;}
   case 'quickPlay':if(state.quickSlots[Number(x.value)]?.id===x.expected){state.stageState='loading';state.stageLabel='Đang tải';state.title=state.quickSlots[Number(x.value)].title;}break;
   case 'setVolume':state.volume=Number(x.value);break;
   case 'effectVolume':state.effectVolume=Number(x.value);break;
   case 'seek':if(x.expected===state.songID)state.position=state.duration*Number(x.value);else{status=400;result={error:'Bài đã đổi'};}break;
   case 'mute':state.muted=true;break;
   case 'unmute':state.muted=false;break;
   case 'effectPlay':if(state.effects[Number(x.value)]===x.expected)state.fxCount=Math.min(4,state.fxCount+1);break;
   case 'effectStop':state.fxCount=0;break;
  }
  state.fxPlaying=state.fxCount>0;state.fxDucking=state.fxPlaying&&state.fxAutoDuck;state.effectiveVolume=state.muted?0:Math.round(state.volume*(state.fxDucking?0.5:1));state.queueCount=state.queue.length;if(oldQueue!==JSON.stringify(state.queue))state.queueRevision+='+';if(status===200){result={...state};if(x.command==='status'&&x.expected===state.queueRevision)delete result.queue;}
 }
 return {status,ok:status===200,json:async()=>JSON.parse(JSON.stringify(result))};
}
const context=vm.createContext({
 document:{getElementById:id=>ids[id],querySelectorAll:()=>buttons,createElement:()=>new Element(),addEventListener(){},hidden:false},
 localStorage:{getItem:key=>store[key]??null,setItem:(k,v)=>store[k]=v,removeItem:k=>delete store[k]},
 history:{replaceState(){}},location:{search:'',hash:'',pathname:'/'},URL,URLSearchParams,AbortController,
 fetch,setTimeout,clearTimeout,setInterval(){},window:{addEventListener(){}},confirm:()=>true,console
});
vm.runInContext(js,context);
async function run(){
 assert(ids.controls.hidden);ids.pin.value='999999';await ids.pair.onclick();assert(ids.message.textContent.includes('PIN không đúng'));
 ids.pin.value='123456';await ids.pair.onclick();assert(!ids.controls.hidden);assert.equal(store.ytmsMacRemoteV1,token);
 ids.url.value='https://youtu.be/dQw4w9WgXcQ';ids.title.value='Nhạc Việt';await ids.add.onclick();assert.equal(state.queue.length,1);
 ids.url.value='https://youtu.be/dQw4w9WgXcQ';await ids.add.onclick();assert.equal(state.queue.length,1);
 await vm.runInContext("send('queuePlay','0','https://youtu.be/dQw4w9WgXcQ')",context);assert.equal(state.title,'Nhạc Việt');
 // The new installation starts safe. Simulated input/change and direct send must not leak a command.
 assert(ids.volume.disabled&&ids.progress.disabled&&ids.effectVolume.disabled);
 const count=cmd=>requests.filter(x=>x.command===cmd).length;
 const v0=count('setVolume'),p0=count('seek'),f0=count('effectVolume');
 ids.volume.value='21';ids.volume.oninput();await ids.volume.onchange();
 ids.progress.value='990';ids.progress.oninput();await ids.progress.onchange();
 ids.effectVolume.value='90';ids.effectVolume.oninput();await ids.effectVolume.onchange();
 await vm.runInContext("send('setVolume','15')",context);
 assert.equal(count('setVolume'),v0);assert.equal(count('seek'),p0);assert.equal(count('effectVolume'),f0);
 assert.equal(state.volume,70);assert.equal(state.effectVolume,70);
 // Values still update while locked.
 state.position=12;state.volume=65;state.effectVolume=55;await vm.runInContext('sync()',context);
 // If an automatic status poll is still finishing, let it settle then explicitly refresh.
 await new Promise(resolve=>setTimeout(resolve,0));await vm.runInContext('sync()',context);
 assert.equal(ids.volumeValue.textContent,'65%');assert.equal(ids.elapsed.textContent,'00:12');assert.equal(ids.fxValue.textContent,'55%');
 // Individual unlock, adjust, and lock again; the other sliders remain locked.
 ids.lockVolume.onclick();assert(!ids.volume.disabled&&ids.progress.disabled&&ids.effectVolume.disabled);
 ids.volume.value='42';ids.volume.oninput();await ids.volume.onchange();assert.equal(state.volume,42);
 assert.equal(count('setVolume'),v0+1);
 ids.volume.value='3';ids.volume.oninput();ids.lockVolume.onclick();await ids.volume.onchange();
 assert(ids.volume.disabled);assert.equal(state.volume,42);
 // Seek is sent with an expected song ID.
 ids.lockProgress.onclick();assert(!ids.progress.disabled);
 ids.progress.value='500';ids.progress.oninput();await ids.progress.onchange();
 assert.equal(state.position,60);assert.equal(count('seek'),p0+1);
 assert(requests.some(x=>x.command==='seek'&&x.expected===state.songID));
 // Switching to another song during a drag cancels the outstanding seek.
 ids.progress.value='850';ids.progress.oninput();
 state.songID='new-song';state.position=2;
 await new Promise(resolve=>setTimeout(resolve,0));await vm.runInContext('sync()',context);
 await ids.progress.onchange();assert.equal(count('seek'),p0+1);assert.equal(state.position,2);
 // Global control protects all 3; on following click deliberately unlocks all.
 ids.lockAll.onclick();assert(ids.volume.disabled&&ids.progress.disabled&&ids.effectVolume.disabled);
 assert(Object.values(JSON.parse(store.ytmsMacRemoteSliderLocksV32)).every(Boolean));
 ids.lockAll.onclick();assert(!ids.volume.disabled&&!ids.progress.disabled&&!ids.effectVolume.disabled);
 ids.effectVolume.value='37';ids.effectVolume.oninput();await ids.effectVolume.onchange();assert.equal(state.effectVolume,37);
 ids.lockAll.onclick();assert(ids.volume.disabled&&ids.progress.disabled&&ids.effectVolume.disabled);
 // Persist an independent selection and simulate opening the page again.
 ids.lockVolume.onclick();const saved=JSON.parse(store.ytmsMacRemoteSliderLocksV32);assert(!saved.volume&&saved.progress&&saved.effectVolume);
 await vm.runInContext("send('mute')",context);assert(state.muted);
 ids.effects.value='1';await ids.effectPlay.onclick();assert(requests.some(x=>x.command==='effectPlay'&&x.value==='1'&&x.expected==='Reo hò'));
 // The phone must not send a music-volume or MC command when playing/stopping FX.
 assert(ids.fxStatus.textContent.includes('Đang phát 1 FX'));assert(state.muted);
 const beforeFXVolume=count('setVolume'),beforeFXDuck=count('duck');
 await vm.runInContext("send('effectStop')",context);assert(state.muted);assert.equal(state.effectiveVolume,0);
 await vm.runInContext("send('unmute')",context);assert.equal(state.volume,42);
 ids.effects.value='0';await ids.effectPlay.onclick();
 assert.equal(state.effectiveVolume,42);assert(ids.fxStatus.textContent.includes('Âm lượng nhạc độc lập'));
 await vm.runInContext("send('effectStop')",context);assert.equal(state.effectiveVolume,42);
 assert(ids.fxStatus.textContent.includes('Đã dừng FX'));
 // Optional temporary auto-duck and overlapping FX; server status reports the actual level.
 state.fxAutoDuck=true;
 await ids.effectPlay.onclick();assert.equal(ids.volumeValue.textContent,'42% → 21%');
 await ids.effectPlay.onclick();assert(ids.fxStatus.textContent.includes('Đang phát 2 FX'));
 state.fxCount=1;await new Promise(resolve=>setTimeout(resolve,0));await vm.runInContext('sync()',context);
 assert.equal(ids.volumeValue.textContent,'42% → 21%');
 state.fxCount=0;await vm.runInContext('sync()',context);assert.equal(ids.volumeValue.textContent,'42%');
 assert(ids.fxStatus.textContent.includes('Đã dừng FX'));
 await ids.effectPlay.onclick();await vm.runInContext("send('effectStop')",context);
 assert.equal(ids.volumeValue.textContent,'42%');assert.equal(state.volume,42);
 assert.equal(count('setVolume'),beforeFXVolume);assert.equal(count('duck'),beforeFXDuck);
 assert.equal(state.queue.length,0);assert.equal(store.ytmsMacRemoteV1,token);
 // Simulate a large queue, differential polling and stable ID control.
 state.queue=Array.from({length:65},(_,i)=>({id:'id'+i,title:'Bài '+i}));state.queueCount=65;state.queueRevision='large1';
 state.stageState='loading';state.stageLabel='Đang tải';
 await new Promise(resolve=>setTimeout(resolve,0));await vm.runInContext('sync()',context);
 assert.equal(ids.stageState.textContent,'Đang tải');assert.equal(ids.queue.children.length,30);assert.equal(ids.queuePage.textContent,'Trang 1/3');
 ids.queueNext.onclick();assert.equal(ids.queuePage.textContent,'Trang 2/3');assert(ids.queue.children[0].children[0].textContent.includes('Bài 30'));
 ids.queueNext.onclick();assert.equal(ids.queue.children.length,5);assert(ids.queueNext.disabled);
 const rows=ids.queue.children;
 await vm.runInContext('sync()',context);
 assert.equal(requests.at(-1).expected,'large1');assert.strictEqual(ids.queue.children,rows);
 await ids.queue.children[1].children[1].children[1].onclick();
 assert.equal(state.queue[60].id,'id61');assert(requests.some(x=>x.command==='queueUp'&&x.value==='61'&&x.expected==='id61'));
 assert(ids.quickSlots.children[1].disabled);
 await ids.quickSlots.children[0].onclick();assert(requests.some(x=>x.command==='quickPlay'&&x.expected==='q0'));
 await new Promise(resolve=>setTimeout(resolve,0));state.stageState='failed';state.stageLabel='Lỗi phát';state.stageError='Mất mạng';
 await vm.runInContext('sync()',context);assert(!ids.retry.hidden);assert(!ids.stageError.hidden);assert(ids.stageError.textContent.includes('Mất mạng'));assert(ids.progress.disabled);
 assert.equal(state.queue.length,65);
 const second=vm.createContext({...context});vm.runInContext(js,second);await new Promise(resolve=>setTimeout(resolve,0));
 assert(!ids.volume.disabled&&ids.progress.disabled&&ids.effectVolume.disabled);
 ids.forget.onclick();assert(ids.controls.hidden);assert.equal(store.ytmsMacRemoteV1,undefined);
 console.log('PASS: PIN/token, queue, independent/all slider locks, no locked commands, live readouts, stale seek, persistence, independent/temporary FX gain UI and restoration, pagination, differential queue, stable ID commands, quick slots, error state, forget');
}
run().catch(e=>{console.error(e);process.exit(1)});
