const fs=require('fs'),vm=require('vm'),assert=require('assert'),path=require('path');
const src=fs.readFileSync(path.join(__dirname,'../Sources/TVPlayback.swift'),'utf8');
const session='DEMO-GENERATION';
const js=src.match(/<script>([\s\S]*?)<\/script>/)[1]
 .replaceAll('\\(captionsEnabled ? "true":"false")','false')
 .replaceAll('\\(captionsEnabled ? 1:0)','0')
 .replaceAll('\\(id.uuidString)',session)
 .replaceAll('\\(video)','exampleID01');
const actions=[],messages=[];let opts,tick;
class Player{
 constructor(_,o){opts=o;}
 setVolume(v){actions.push(['volume',v]);}
 mute(){actions.push(['mute']);}
 unMute(){actions.push(['unmute']);}
 playVideo(){actions.push(['play']);}
 pauseVideo(){actions.push(['pause']);}
 stopVideo(){actions.push(['stop']);}
 seekTo(t){actions.push(['seek',t]);}
 getCurrentTime(){return 30;}
 getDuration(){return 120;}
 loadModule(){actions.push(['captionsOn']);}
 unloadModule(){actions.push(['captionsOff']);}
}
const ctx=vm.createContext({window:{webkit:{messageHandlers:{player:{postMessage:m=>messages.push(m)}}}},YT:{Player},setInterval:fn=>{tick=fn}});
vm.runInContext(js,ctx);vm.runInContext('onYouTubeIframeAPIReady()',ctx);
assert.equal(opts.playerVars.autoplay,0);
opts.events.onReady();assert.deepEqual(messages,[session+'|ready|']);assert.equal(actions.length,0);
vm.runInContext("begin(0,30,'play',false)",ctx);
assert.deepEqual(actions,[['volume',0],['mute'],['captionsOff'],['seek',30],['play']]);
opts.events.onStateChange({data:3});opts.events.onStateChange({data:1});tick();opts.events.onStateChange({data:2});
assert(messages.includes(session+'|buffering|'));assert(messages.includes(session+'|playing|'));assert(messages.includes(session+'|paused|'));
assert(messages.includes(session+'|progress|30,120'));
actions.length=0;vm.runInContext("begin(25,0,'pause',true)",ctx);
assert.deepEqual(actions,[['volume',25],['unmute'],['captionsOn'],['pause']]);
opts.events.onError({data:150});assert(messages.includes(session+'|error|150'));
opts.events.onStateChange({data:0});assert(messages.includes(session+'|ended|'));
console.log('PASS: player awaits native readiness, applies mute/volume before play, resumes position, and tags state/progress/error events.');
