import AppKit
import WebKit
import AVFoundation

final class TVWindow:NSWindow,WKNavigationDelegate,WKScriptMessageHandler {
    let web:WKWebView
    private let stageSurface=StageOutputSurface(frame:.zero)
    var singleScreenMode:Bool {stageSurface.dock != nil}
    var avPlayer:AVPlayer?
    private var avView:NSView?
    var onEvent:((UUID,StagePlaybackState,String?)->Void)?
    var onProgress:((UUID,Double,Double)->Void)?
    var onEscape:(()->Void)?
    var captionsEnabled=false
    var fillLocalVideo=false {didSet{localLayer?.videoGravity=fillLocalVideo ? .resizeAspectFill : .resizeAspect}}
    private var localLayer:AVPlayerLayer?
    private var generation:UUID?
    private var currentId:String?
    private var volume:Double=0.7
    private var localObservers:[NSObjectProtocol]=[]
    private var stateObservation:NSKeyValueObservation?
    private var itemObservation:NSKeyValueObservation?
    private var watchdog:Timer?
    private var webReady=false
    private var webNavigation:WKNavigation?
    private var intent="stop"
    private var confirmed=false
    private var state:StagePlaybackState = .idle
    private var startPosition:Double=0
    private var localSeeking=false

    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    init(screen:NSScreen) {
        let c=WKWebViewConfiguration()
        c.defaultWebpagePreferences.allowsContentJavaScript=true
        c.mediaTypesRequiringUserActionForPlayback=[]
        web=WKWebView(frame:.zero,configuration:c)
        super.init(contentRect:screen.frame,styleMask:[.borderless],backing:.buffered,defer:false)
        isReleasedWhenClosed=false
        backgroundColor = .black;level = .normal;collectionBehavior=[.fullScreenAuxiliary]
        setFrame(screen.frame,display:true)
        stageSurface.frame=NSRect(origin:.zero,size:screen.frame.size);contentView=stageSurface
        stageSurface.arrangeSurfaces()
        web.frame=stageSurface.videoHost.bounds;web.autoresizingMask=[.width,.height]
        stageSurface.videoHost.addSubview(web)
        web.navigationDelegate=self
        web.configuration.userContentController.add(WeakPlayerHandler(self),name:"player")
        showWaiting("ĐANG CHỜ VIDEO")
    }
    func configureSingleScreen(_ enabled:Bool,controller:MainController) {
        if enabled {stageSurface.installDock(for:controller);refreshDockSources();refreshDockPlayback()}
        else {stageSurface.removeDock()}
    }
    func refreshDockPlayback(){stageSurface.dock?.refreshPlayback()}
    func refreshDockSources(){stageSurface.dock?.refreshSources();refreshDockPlayback()}
    func setDockMessage(_ message:String){stageSurface.dock?.setMessage(message)}
    private func cleanLocal() {
        stateObservation?.invalidate();stateObservation=nil
        itemObservation?.invalidate();itemObservation=nil
        for observer in localObservers {NotificationCenter.default.removeObserver(observer)}
        localObservers.removeAll()
        avPlayer?.pause();avPlayer=nil
        avView?.removeFromSuperview();avView=nil;localLayer=nil
        localSeeking=false
    }
    private func cancelWatchdog() {watchdog?.invalidate();watchdog=nil}
    private func armWatchdog(_ seconds:Double) {
        guard watchdog==nil,let id=generation,intent=="play" else{return}
        let timer=Timer(timeInterval:seconds,repeats:false) { [weak self] _ in
            guard let self=self,self.generation==id,self.intent=="play",self.state == .loading || self.state == .buffering else{return}
            self.watchdog=nil
            self.fail(id,"Quá thời gian chờ phát. Hãy thử lại hoặc chọn nhạc offline.")
        }
        watchdog=timer;RunLoop.main.add(timer,forMode:.common)
    }
    private func emit(_ next:StagePlaybackState,_ detail:String?=nil) {
        guard let id=generation else{return}
        guard state != next || detail != nil else{return}
        state=next
        if next == .playing {confirmed=true;cancelWatchdog()}
        else if next == .loading || next == .buffering {armWatchdog(confirmed ? 35:25)}
        else {cancelWatchdog()}
        onEvent?(id,next,detail)
    }
    private func fail(_ id:UUID,_ detail:String) {
        guard generation==id,state != .failed else{return}
        intent="pause";avPlayer?.pause()
        if webReady {web.evaluateJavaScript("command('pause')",completionHandler:nil)}
        emit(.failed,detail)
    }
    private func end(_ id:UUID) {
        guard generation==id,intent=="play",confirmed,state != .ended,state != .failed else{return}
        intent="stop";emit(.ended)
    }
    func showWaiting(_ title:String) {
        generation=nil;intent="stop";confirmed=false;state = .idle;cancelWatchdog()
        cleanLocal();webReady=false;currentId=nil;web.isHidden=false
        let escaped=title.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
        webNavigation=web.loadHTMLString("<html><body style='background:#05080e;color:white;display:grid;place-items:center;height:96vh;font:36px sans-serif;text-align:center;white-space:pre-wrap'>\(escaped)</body></html>",baseURL:nil)
    }
    // startAt is applied only after the new player is ready; old generation callbacks are ignored.
    func play(_ url:String,generation id:UUID,initialVolume:Double,startAt:Double=0) {
        generation=id;intent="play";confirmed=false;state = .idle;cancelWatchdog()
        cleanLocal();webReady=false;webNavigation=nil;volume=StageAudio.unit(initialVolume)
        startPosition=startAt.isFinite ? max(0,startAt):0
        emit(.loading)
        if let video=videoId(url) {
            currentId=video;web.isHidden=false
            let html="""
            <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>
            <body style="margin:0;background:black;overflow:hidden"><div id="p"></div>
            <script>
            var player,ready=false,ccEnabled=\(captionsEnabled ? "true":"false");const session='\(id.uuidString)';
            function report(event,value=''){try{window.webkit.messageHandlers.player.postMessage(session+'|'+event+'|'+value)}catch(e){}}
            function onYouTubeIframeAPIReady(){player=new YT.Player('p',{width:'100%',height:'100%',videoId:'\(video)',playerVars:{autoplay:0,playsinline:1,rel:0,cc_load_policy:\(captionsEnabled ? 1:0),origin:'https://example.com'},events:{
                onReady:()=>{ready=true;report('ready')},
                onStateChange:e=>{if(e.data===1)report('playing');else if(e.data===2)report('paused');else if(e.data===3)report('buffering');else if(e.data===0)report('ended')},
                onError:e=>report('error',e.data),
                onApiChange:()=>{if(!ccEnabled)captions(false)}
            }});}
            function vol(v){if(!ready)return;try{player.setVolume(v);if(v===0)player.mute();else player.unMute()}catch(e){}}
            function command(c){if(!ready)return;try{if(c==='play')player.playVideo();else if(c==='pause')player.pauseVideo();else if(c==='stop')player.stopVideo()}catch(e){}}
            function begin(v,t,c,cc){vol(v);captions(cc);if(t>0&&c!=='stop'){try{player.seekTo(t,true)}catch(e){}}command(c)}
            function jump(t){if(ready)try{player.seekTo(t,true)}catch(e){}}
            function seek(s){if(ready)try{player.seekTo(Math.max(0,player.getCurrentTime()+s),true)}catch(e){}}
            function captions(on){ccEnabled=on;if(!ready)return;try{if(on)player.loadModule('captions');else player.unloadModule('captions')}catch(e){}}
            setInterval(()=>{if(ready)try{report('progress',player.getCurrentTime()+','+player.getDuration())}catch(e){}},750);
            </script><script src="https://www.youtube.com/iframe_api" onerror="report('error','network')"></script>
            <style>html,body,#p,iframe{width:100%;height:100%;margin:0}</style></body></html>
            """
            webNavigation=web.loadHTMLString(html,baseURL:URL(string:"https://example.com"))
        } else if let local=URL(string:url),local.isFileURL {
            currentId=nil;web.isHidden=true
            webNavigation=web.loadHTMLString("<html><body></body></html>",baseURL:nil)
            let item=AVPlayerItem(url:local)
            let player=AVPlayer(playerItem:item);player.volume=Float(volume);avPlayer=player
            let layer=AVPlayerLayer(player:player);layer.videoGravity=fillLocalVideo ? .resizeAspectFill : .resizeAspect
            let view=PlayerSurface(layer:layer);view.frame=stageSurface.videoHost.bounds;view.autoresizingMask=[.width,.height]
            stageSurface.videoHost.addSubview(view);avView=view;localLayer=layer
            stateObservation=player.observe(\.timeControlStatus,options:[.new]) { [weak self] _,_ in
                DispatchQueue.main.async {self?.inspectLocal(id)}
            }
            itemObservation=item.observe(\.status,options:[.initial,.new]) { [weak self] _,_ in
                DispatchQueue.main.async {self?.inspectLocal(id)}
            }
            localObservers.append(NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self] _ in self?.end(id)})
            localObservers.append(NotificationCenter.default.addObserver(forName:.AVPlayerItemFailedToPlayToEndTime,object:item,queue:.main) { [weak self] _ in self?.fail(id,"File nhạc/video không phát được đến cuối")})
            localSeeking=startPosition>0
            if localSeeking {
                player.seek(to:CMTime(seconds:startPosition,preferredTimescale:600)) { [weak self] _ in
                    DispatchQueue.main.async {
                        guard let self=self,self.generation==id else{return}
                        self.localSeeking=false
                        if self.intent=="play" {self.avPlayer?.play()}
                        self.inspectLocal(id)
                    }
                }
            } else {player.play()}
        } else {fail(id,"Định dạng hoặc liên kết không được hỗ trợ")}
    }
    private func inspectLocal(_ id:UUID) {
        guard generation==id,state != .failed,state != .ended,let player=avPlayer,let item=player.currentItem else{return}
        if item.status == .failed {fail(id,item.error?.localizedDescription ?? "File nhạc/video lỗi");return}
        if intent=="stop" {return}
        if intent=="pause" {emit(.paused);return}
        if localSeeking {return}
        if item.status == .readyToPlay && player.timeControlStatus == .playing {emit(.playing)}
        else if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {emit(.buffering)}
    }
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame,let id=generation,currentId != nil,let raw=message.body as? String else{return}
        let parts=raw.split(separator:"|",maxSplits:2,omittingEmptySubsequences:false)
        guard parts.count==3,UUID(uuidString:String(parts[0]))==id else{return}
        let event=String(parts[1]),value=String(parts[2])
        if event=="ready" {
            guard state != .failed else{return}
            webReady=true
            web.evaluateJavaScript("begin(\(Int(volume*100)),\(startPosition),'\(intent)',\(captionsEnabled ? "true":"false"))",completionHandler:nil)
            return
        }
        guard state != .failed else{return}
        switch event {
        case "playing": if intent=="play" {emit(.playing)} else {web.evaluateJavaScript("command('\(intent)')",completionHandler:nil)}
        case "paused": if intent=="pause" {emit(.paused)} else if intent=="play",confirmed,state == .playing {intent="pause";emit(.paused)}
        case "buffering": if intent=="play" {emit(.buffering)}
        case "ended": end(id)
        case "progress":
            let values=value.split(separator:",")
            if values.count==2,let t=Double(values[0]),let d=Double(values[1]),t.isFinite,d.isFinite {onProgress?(id,t,d)}
        case "error":
            let detail:String
            switch value {
            case "101","150":detail="Chủ video không cho phép phát nhúng. Hãy chọn video khác."
            case "153":detail="YouTube không chấp nhận nhận dạng trình phát này. Hãy chọn video khác."
            case "100":detail="Video đã xóa, riêng tư hoặc không tồn tại."
            case "network":detail="Không tải được trình phát YouTube. Kiểm tra Internet."
            default:detail="YouTube không phát được (mã \(value.prefix(20)))."
            }
            fail(id,detail)
        default:break
        }
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) {
        if let id=generation,currentId != nil,let nav=navigation,nav === webNavigation {fail(id,error.localizedDescription)}
    }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
        if let id=generation,currentId != nil,let nav=navigation,nav === webNavigation {fail(id,error.localizedDescription)}
    }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        if let id=generation,currentId != nil {fail(id,"Trình phát WebKit đã dừng. Nhấn thử lại.")}
    }
    func command(_ cmd:String) {
        guard generation != nil,["play","pause","stop"].contains(cmd),state != .failed else{return}
        intent=cmd
        if cmd=="stop" {
            startPosition=0;cancelWatchdog();emit(.stopped)
        } else if cmd=="pause" {cancelWatchdog();emit(.paused)}
        else if state != .playing {emit(.loading)}
        if let player=avPlayer {
            switch cmd {case "play":if !localSeeking {player.play()};case "pause":player.pause();case "stop":player.pause();player.seek(to:.zero);default:break}
        } else if webReady {web.evaluateJavaScript("command('\(cmd)')",completionHandler:nil)}
    }
    func seek(_ seconds:Int) {
        if let player=avPlayer {
            let now=CMTimeGetSeconds(player.currentTime())
            if now.isFinite {jump(to:max(0,now+Double(seconds)))}
        } else if webReady {web.evaluateJavaScript("seek(\(seconds))",completionHandler:nil)}
    }
    func jump(to seconds:Double) {
        guard seconds.isFinite,seconds>=0,generation != nil,state != .failed else{return}
        if let player=avPlayer {
            let duration=CMTimeGetSeconds(player.currentItem?.duration ?? .invalid)
            let target=duration.isFinite&&duration>0 ? min(seconds,duration):seconds
            player.seek(to:CMTime(seconds:target,preferredTimescale:600))
        } else if webReady {web.evaluateJavaScript("jump(\(seconds))",completionHandler:nil)}
    }
    func setVolume(_ v:Double) {
        volume=StageAudio.unit(v);avPlayer?.volume=Float(volume)
        if webReady {web.evaluateJavaScript("vol(\(Int(volume*100)))",completionHandler:nil)}
    }
    func setCaptions(_ enabled:Bool) {
        captionsEnabled=enabled
        if webReady {web.evaluateJavaScript("captions(\(enabled ? "true":"false"))",completionHandler:nil)}
    }
    override func keyDown(with event:NSEvent) {
        if event.keyCode==53 {onEscape?()} else {super.keyDown(with:event)}
    }
    override func close() {
        generation=nil;cancelWatchdog();cleanLocal();stageSurface.removeDock()
        webReady=false;web.stopLoading()
        web.configuration.userContentController.removeScriptMessageHandler(forName:"player")
        web.loadHTMLString("<html><body></body></html>",baseURL:nil)
        super.close()
    }
}
final class PlayerSurface:NSView {
    init(layer:AVPlayerLayer){super.init(frame:.zero);wantsLayer=true;self.layer=layer}
    required init?(coder:NSCoder){fatalError()}
}
final class WeakPlayerHandler:NSObject,WKScriptMessageHandler {
    weak var target:TVWindow?
    init(_ target:TVWindow){self.target=target}
    func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage){target?.userContentController(userContentController,didReceive:message)}
}
