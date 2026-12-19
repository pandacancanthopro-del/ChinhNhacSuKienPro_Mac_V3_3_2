import AppKit
import AVFoundation
import UniformTypeIdentifiers

extension MainController {
    // Stage audio: user volume is saved separately from temporary fade and MC gain.
    func restoreStagePreferences() {
        let d=UserDefaults.standard
        stageAudio.master=StageAudio.unit(d.object(forKey:"ytms.v33.music") as? Double ?? 0.7)
        stageAudio.muted=d.bool(forKey:"ytms.v33.muted");isMusicMuted=stageAudio.muted
        musicSlider.doubleValue=stageAudio.master*100
        effectSlider.doubleValue=StageAudio.unit(d.object(forKey:"ytms.v33.effects") as? Double ?? 0.7)*100
        autoNext=d.object(forKey:"ytms.v33.autoNext") as? Bool ?? true
        autoDuckEffects=d.bool(forKey:"ytms.v331.autoDuckEffects")
        keepAwake=d.object(forKey:"ytms.v33.keepAwake") as? Bool ?? true
        waitingTitle=String((d.string(forKey:"ytms.v33.waitingTitle") ?? "ĐANG CHỜ VIDEO").prefix(120))
        localFill=d.bool(forKey:"ytms.v33.localFill")
    }
    func applyStageVolume() {tv?.setVolume(stageAudio.effective);updateVolumeLabels()}
    func persistStageAudio() {
        let d=UserDefaults.standard
        d.set(stageAudio.master,forKey:"ytms.v33.music");d.set(stageAudio.muted,forKey:"ytms.v33.muted")
        d.set(effectSlider.doubleValue/100,forKey:"ytms.v33.effects")
    }
    func cancelSmoothTransition() {
        if let target=smoothRestoreGain {fadeTimer?.invalidate();fadeTimer=nil;smoothRestoreGain=nil;stageAudio.fadeGain=target;applyStageVolume()}
    }
    // Use stable display identity; never move audience video to the operator's display on unplug.
    func stableScreenID(_ screen:NSScreen)->String {
        if let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {return number.stringValue}
        return "frame:\(screen.frame)"
    }
    func selectedStageScreen()->NSScreen? {
        let all=NSScreen.screens;let index=screens.indexOfSelectedItem
        return all.indices.contains(index) ? all[index]:nil
    }
    // Respect the selected screen. Use a control dock when the audience and
    // operator are sharing the display, never on a separate LED output.
    func configureStagePresentation(_ output:TVWindow,on screen:NSScreen) {
        let displays=NSScreen.screens
        let primary=displays.first.map{stableScreenID($0)}
        let operatorID=(window?.screen).map{stableScreenID($0)}
        let shared=StageDisplayMode.showsControls(count:displays.count,target:stableScreenID(screen),primary:primary,operatorScreen:operatorID)
        // Do not place the dock behind the macOS system Dock/menu bar.
        // A dedicated LED still receives the entire screen, with no controls.
        let frame=shared ? screen.visibleFrame:screen.frame
        if output.frame != frame {output.setFrame(frame,display:true)}
        output.configureSingleScreen(shared,controller:self)
        if !screenDetached {ledIndicator?.stringValue=shared ? "LED OUT: CHUNG MÀN HÌNH":"LED OUT: BẬT"}
    }
    @objc func showStageOperator() {
        // Bring the operator window back without closing/reloading or pausing the TV.
        guard let window=window else{return}
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
        show("Đang ở bảng điều khiển — nhấn MÀN PHÁT để trở lại")
    }
    func presentAfterOperatorPlay() {
        // Only explicit desktop play requests bring the shared screen forward.
        // A phone command/auto-next must not interrupt the operator who is searching.
        if tv?.singleScreenMode==true {showStageOutput()}
    }
    @objc func showStageOutput() {
        guard let output=ensureTV() else{return}
        output.makeKeyAndOrderFront(nil);output.refreshDockSources()
    }
    func refreshStageDisplays() {
        let all=NSScreen.screens
        let saved=stageScreenID ?? UserDefaults.standard.string(forKey:"ytms.v33.screen")
        screens.removeAllItems()
        screens.addItems(withTitles:all.enumerated().map {"Màn \($0.offset+1): \($0.element.localizedName) · \(Int($0.element.frame.width))×\(Int($0.element.frame.height))"})
        if let id=saved,let i=all.firstIndex(where:{stableScreenID($0)==id}) {screens.selectItem(at:i)}
        else if all.count>1 {screens.selectItem(at:1)}
        else if !all.isEmpty {screens.selectItem(at:0)}
        if let t=tv,let activeID=stageScreenID {
            if let screen=all.first(where:{stableScreenID($0)==activeID}) {
                let reconnected=screenDetached
                screenDetached=false;configureStagePresentation(t,on:screen)
                if reconnected {
                    t.orderFront(nil)
                    show("Màn hình LED đã trở lại — nhấn PHÁT để tiếp tục.")
                }
            } else if !screenDetached {
                screenDetached=true;cancelSmoothTransition();t.command("pause");t.orderOut(nil)
                ledIndicator?.stringValue="LED OUT: MẤT MÀN"
                window?.makeKeyAndOrderFront(nil)
                show("Mất màn hình LED — đã tạm dừng/ẩn. Cắm lại hoặc chọn màn hình khác.")
                logStageEvent("Display disconnected")
                saveStageSession()
            }
        }
    }
    @objc func stageScreensChanged(_ notification:Notification) {refreshStageDisplays()}
    @objc func selectStageDisplay() {
        guard let screen=selectedStageScreen() else{return}
        let id=stableScreenID(screen)
        UserDefaults.standard.set(id,forKey:"ytms.v33.screen")
        if let t=tv {
            if stageScreenID != id {
                cancelSmoothTransition();t.command("pause")
                stageScreenID=id;screenDetached=false;configureStagePresentation(t,on:screen);t.orderFront(nil)
                show("Đã đổi màn hình LED — nhấn PHÁT để tiếp tục.")
            } else if screenDetached {refreshStageDisplays()}
            else {configureStagePresentation(t,on:screen)}
        } else {show("Đã chọn màn hình trình chiếu")}
    }
    func enableStageMonitoring() {
        NotificationCenter.default.addObserver(self,selector:#selector(stageScreensChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        screenMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if event.keyCode==53,let self=self,let t=self.tv,event.window === t {self.closeTV();return nil}
            return event
        }
    }
    func disableStageMonitoring() {
        NotificationCenter.default.removeObserver(self,name:NSApplication.didChangeScreenParametersNotification,object:nil)
        if let monitor=screenMonitor {NSEvent.removeMonitor(monitor);screenMonitor=nil}
    }
    func updateAwakeActivity(forceEnd:Bool=false) {
        let want=tv != nil && keepAwake && !forceEnd
        if want && awakeActivity==nil {
            awakeActivity=ProcessInfo.processInfo.beginActivity(options:[.idleDisplaySleepDisabled,.idleSystemSleepDisabled],reason:"Trình chiếu nhạc sự kiện")
        } else if !want,let token=awakeActivity {
            ProcessInfo.processInfo.endActivity(token);awakeActivity=nil
        }
    }
    @objc func toggleStageAwake() {
        guard configurationAllowed() else{return}
        keepAwake.toggle();UserDefaults.standard.set(keepAwake,forKey:"ytms.v33.keepAwake");updateAwakeActivity()
        show(keepAwake ? "Chống ngủ trong lúc bật LED":"Đã tắt chống ngủ của ứng dụng")
    }
    @objc func toggleAutoNext() {
        autoNext.toggle();UserDefaults.standard.set(autoNext,forKey:"ytms.v33.autoNext")
        show(autoNext ? "Tự phát bài tiếp đã bật":"Tự phát bài tiếp đã tắt")
    }
    @objc func setWaitingTitle() {
        guard configurationAllowed(),let value=renamePrompt(waitingTitle,"Chữ trên màn hình chờ") else{return}
        waitingTitle=String(value.prefix(120));UserDefaults.standard.set(waitingTitle,forKey:"ytms.v33.waitingTitle")
        if current==nil {tv?.showWaiting(waitingTitle)}
    }
    @objc func toggleLocalFill() {
        guard configurationAllowed() else{return}
        localFill.toggle();UserDefaults.standard.set(localFill,forKey:"ytms.v33.localFill");tv?.fillLocalVideo=localFill
        show(localFill ? "Video offline: lấp đầy màn hình (có thể cắt viền)":"Video offline: giữ đúng tỷ lệ")
    }
    @objc func showStageOptions() {
        guard configurationAllowed() else{return}
        let alert=NSAlert();alert.messageText="Thiết lập sự kiện"
        alert.informativeText="Chỉ chống ngủ khi LED OUT đang mở; không thay đổi cài đặt ngủ toàn máy. Zoom chỉ áp dụng video local."
        let stack=NSStackView(frame:NSRect(x:0,y:0,width:400,height:150));stack.orientation = .vertical;stack.alignment = .leading
        let sleep=NSButton(checkboxWithTitle:"Chống ngủ khi bật LED OUT",target:nil,action:nil)
        let next=NSButton(checkboxWithTitle:"Tự phát bài tiếp",target:nil,action:nil)
        let fill=NSButton(checkboxWithTitle:"Lấp đầy màn hình video offline",target:nil,action:nil)
        let fxDuck=NSButton(checkboxWithTitle:"Tạm giảm nhạc 50% khi phát hiệu ứng",target:nil,action:nil)
        fxDuck.state=autoDuckEffects ? .on:.off
        let field=NSTextField(string:waitingTitle);field.placeholderString="Chữ chờ trên LED"
        sleep.state=keepAwake ? .on:.off;next.state=autoNext ? .on:.off;fill.state=localFill ? .on:.off
        let views:[NSView]=[sleep,next,fill,fxDuck,field]
        for v in views {stack.addArrangedSubview(v)}
        field.widthAnchor.constraint(equalToConstant:350).isActive=true
        alert.accessoryView=stack;alert.addButton(withTitle:"Lưu");alert.addButton(withTitle:"Hủy")
        guard alert.runModal() == .alertFirstButtonReturn else{return}
        keepAwake=sleep.state == .on;autoNext=next.state == .on;localFill=fill.state == .on
        autoDuckEffects=fxDuck.state == .on
        UserDefaults.standard.set(autoDuckEffects,forKey:"ytms.v331.autoDuckEffects")
        updateEffectsMix()
        waitingTitle=String(field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))
        if waitingTitle.isEmpty {waitingTitle="ĐANG CHỜ VIDEO"}
        let d=UserDefaults.standard;d.set(keepAwake,forKey:"ytms.v33.keepAwake");d.set(autoNext,forKey:"ytms.v33.autoNext");d.set(localFill,forKey:"ytms.v33.localFill");d.set(waitingTitle,forKey:"ytms.v33.waitingTitle")
        tv?.fillLocalVideo=localFill;if current==nil {tv?.showWaiting(waitingTitle)};updateAwakeActivity();show("Đã lưu thiết lập")
    }
    // Settings/queue and recovery are separate from license and QR; no private key/token in backups.
    var stageSessionFile:URL {OfflineLicense.path.deletingLastPathComponent().appendingPathComponent("stage-session-v33.json")}
    func validatedSong(_ song:Song,checkFile:Bool=false)->Song? {
        guard let u=URL(string:song.url) else{return nil}
        if u.scheme?.lowercased()=="https",let id=videoId(song.url) {
            return Song(id:song.id,title:String(song.title.prefix(180)),url:"https://www.youtube.com/watch?v="+id)
        }
        let formats=["mp3","wav","m4a","aac","aiff","mp4","mov","m4v"]
        if u.isFileURL,formats.contains(u.pathExtension.lowercased()),!checkFile || FileManager.default.fileExists(atPath:u.path) {
            return Song(id:song.id,title:String(song.title.prefix(180)),url:u.absoluteString)
        }
        return nil
    }
    func normalizedQueue(_ songs:[Song])->[Song] {
        var ids=Set<UUID>();return songs.compactMap {song in
            guard var clean=validatedSong(song) else{return nil}
            if ids.contains(clean.id) {clean.id=UUID()};ids.insert(clean.id);return clean
        }
    }
    func makeStageSession()->StageSession {
        StageSession(queue:queue,quickSlots:quickSlots,current:current ?? recoverySong,position:current != nil ? (playbackState == .ended ? 0:progressTime):recoveryPosition,music:stageAudio.master,effects:effectSlider.doubleValue/100,muted:stageAudio.muted,hidden:stageVisibility.hidden.sorted(),customEffects:customEffects)
    }
    func readStageSession(_ url:URL)throws->StageSession {
        let attributes=try FileManager.default.attributesOfItem(atPath:url.path)
        guard let size=attributes[.size] as? NSNumber,size.intValue<=5_000_000 else {
            throw NSError(domain:"StageSession",code:1,userInfo:[NSLocalizedDescriptionKey:"File sao lưu vượt giới hạn 5 MB"])
        }
        let snapshot=try JSONDecoder().decode(StageSession.self,from:Data(contentsOf:url))
        guard snapshot.schema==1 else {throw NSError(domain:"StageSession",code:2,userInfo:[NSLocalizedDescriptionKey:"Phiên bản sao lưu chưa hỗ trợ"])}
        return snapshot
    }
    func startStageSessionSupport() {
        if let previous=try? readStageSession(stageSessionFile) {
            recoverySong=previous.current.flatMap{validatedSong($0)}
            recoveryPosition=previous.position.isFinite ? max(0,min(864000,previous.position)):0
            // Atomic on-disk snapshot is fallback if the old UserDefaults queue is missing.
            if UserDefaults.standard.data(forKey:"YTMSPQueue26")==nil {queue=normalizedQueue(previous.queue);refreshQueue()}
            if let song=recoverySong {show("Có phiên trước: "+song.title+" • Cài đặt → Khôi phục phiên")}
        }
        if let data=UserDefaults.standard.data(forKey:"ytms.v33.history"),let history=try? JSONDecoder().decode([Song].self,from:data) {playbackHistory=Array(history.prefix(100))}
        sessionReady=true
        let timer=Timer(timeInterval:10,repeats:true){[weak self] _ in self?.saveStageSession()}
        sessionTimer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    func saveStageSession() {
        guard sessionReady,effectSlider != nil else{return}
        if let song=current {
            recoverySong=song;recoveryPosition=playbackState == .ended ? 0:(progressTime.isFinite ? max(0,progressTime):0)
        }
        do {
            let data=try JSONEncoder().encode(makeStageSession());try data.write(to:stageSessionFile,options:.atomic)
        } catch {logStageEvent("Session save failed: "+error.localizedDescription)}
    }
    @objc func recoverStageSession() {
        guard let song=recoverySong else {show("Chưa có phiên để khôi phục");return}
        let pos=recoveryPosition
        let a=NSAlert();a.messageText="Khôi phục bài trước?"
        a.informativeText=song.title+"\nVị trí: "+formatTime(pos)+"\nChỉ phát nếu bạn xác nhận. Danh sách chờ giữ nguyên."
        a.addButton(withTitle:"Tiếp tục bài");a.addButton(withTitle:"Phát từ đầu");a.addButton(withTitle:"Hủy")
        let response=a.runModal()
        guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else{return}
        let inQueue=queue.contains(where:{$0.id==song.id}) ? song.id:nil
        _=play(song,queueID:inQueue,startAt:response == .alertFirstButtonReturn ? pos:0)
    }
    @objc func exportStageSession() {
        let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="ChinhNhacSuKien-Session.json"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
            try encoder.encode(makeStageSession()).write(to:url,options:.atomic);show("Đã xuất cấu hình và danh sách (không chứa KEY/QR)")
        } catch {show("Không xuất được: "+error.localizedDescription)}
    }
    @objc func importStageSession() {
        guard configurationAllowed(),tv==nil else{show("Tắt LED OUT và mở khóa cấu hình trước khi nhập phiên");return}
        let p=NSOpenPanel();p.allowedContentTypes=[.json];p.allowsMultipleSelection=false
        guard p.runModal() == .OK,let url=p.url else{return}
        do {
            let snapshot=try readStageSession(url)
            let a=NSAlert();a.messageText="Nhập cấu hình và danh sách?"
            a.informativeText="Ghi đè danh sách chờ, ô nhanh, âm lượng, bố cục và đường dẫn hiệu ứng. Không ghi đè KEY hoặc ghép đôi. Nhạc/video gốc phải còn trên máy."
            a.addButton(withTitle:"Nhập");a.addButton(withTitle:"Hủy")
            guard a.runModal() == .alertFirstButtonReturn,tv==nil else{return}
            // Keep a recovery copy of the existing configuration before replacing it.
            let previous=OfflineLicense.path.deletingLastPathComponent().appendingPathComponent("stage-session-before-import.json")
            try JSONEncoder().encode(makeStageSession()).write(to:previous,options:.atomic)
            queue=normalizedQueue(snapshot.queue);failedQueueIDs.removeAll();pendingSong=nil
            quickSlots=StageDefaults.normalizedSlots(snapshot.quickSlots.prefix(10).map{$0.flatMap{validatedSong($0)}})
            saveQuickSlots()
            stopEffectPlayback(restore:false)
            duckTimer?.invalidate();duckTimer=nil;fadeTimer?.invalidate();fadeTimer=nil;stageAudio.master=StageAudio.unit(snapshot.music);stageAudio.fadeGain=1;stageAudio.duckGain=1;ducked=false
            stageAudio.muted=snapshot.muted;isMusicMuted=stageAudio.muted;musicSlider.doubleValue=stageAudio.master*100
            effectSlider.doubleValue=StageAudio.unit(snapshot.effects)*100;persistStageAudio();applyStageVolume()
            stageVisibility.hidden=Set(snapshot.hidden.filter{layoutEntries[$0] != nil});saveLayoutPreferences();applyStageLayout()
            let effectFormats=["mp3","wav","m4a","aac","aiff"]
            customEffects=Dictionary(uniqueKeysWithValues:snapshot.customEffects.filter {name,path in
                name.count<=180 && path.hasPrefix("/") && effectFormats.contains(URL(fileURLWithPath:path).pathExtension.lowercased())
            }.prefix(100).map{($0.key,$0.value)})
            UserDefaults.standard.set(customEffects,forKey:"CustomStageEffects")
            names=StageDefaults.names;effectPaths.removeAll()
            for (i,file) in StageDefaults.files.enumerated() {effectPaths[names[i]]=Bundle.main.resourcePath.map{$0+"/Effects/"+file} ?? ""}
            restoreEffects();refreshEffectButtons()
            recoverySong=snapshot.current.flatMap{validatedSong($0)}
            recoveryPosition=snapshot.position.isFinite ? max(0,min(864000,snapshot.position)):0
            refreshQueue();saveStageSession();show("Đã nhập cấu hình; không tự phát")
        } catch {show("Không nhập được: "+error.localizedDescription)}
    }
    func addPlaybackHistory(_ song:Song) {
        playbackHistory.insert(song,at:0);playbackHistory=Array(playbackHistory.prefix(100))
        if let data=try? JSONEncoder().encode(playbackHistory) {UserDefaults.standard.set(data,forKey:"ytms.v33.history")}
    }
    @objc func playOfflineFallback() { _=startOfflineFallback() }
    @discardableResult func startOfflineFallback()->Bool {
        if let i=queue.firstIndex(where:{song in URL(string:song.url)?.isFileURL==true && validatedSong(song,checkFile:true) != nil}) {return playQueued(i)}
        if let song=quickSlots.compactMap({$0}).first(where:{URL(string:$0.url)?.isFileURL==true && validatedSong($0,checkFile:true) != nil}) {return play(song)}
        show("Chưa có file offline sẵn sàng trong hàng chờ hoặc ô nhanh");return false
    }
    @objc func showPlaybackHistory() {
        guard !playbackHistory.isEmpty else {show("Chưa có lịch sử phát");return}
        let history=playbackHistory
        let drop=NSPopUpButton(frame:NSRect(x:0,y:0,width:400,height:28),pullsDown:false)
        drop.addItems(withTitles:history.enumerated().map{"\($0.offset+1). "+$0.element.title})
        let a=NSAlert();a.messageText="Lịch sử phát — 100 bài gần nhất";a.accessoryView=drop
        a.addButton(withTitle:"Thêm vào hàng chờ");a.addButton(withTitle:"Phát ngay");a.addButton(withTitle:"Đóng")
        let result=a.runModal();let i=drop.indexOfSelectedItem
        guard history.indices.contains(i) else{return}
        let previous=history[i];let fresh=Song(title:previous.title,url:previous.url)
        if result == .alertFirstButtonReturn {
            if videoId(fresh.url) != nil {show(addUniqueYouTube(fresh.url,title:fresh.title))}
            else if queue.count<1000 {queue.append(fresh);refreshQueue();show("Đã thêm vào hàng chờ")}
        } else if result == .alertSecondButtonReturn {_=play(fresh)}
    }
    func logStageEvent(_ message:String) {
        let url=OfflineLicense.path.deletingLastPathComponent().appendingPathComponent("stage-events.log")
        let fm=FileManager.default
        let safe=String(message.replacingOccurrences(of:"\n",with:" ").prefix(500))
        let data=Data((ISO8601DateFormatter().string(from:Date())+" "+safe+"\n").utf8)
        if let attr=try? fm.attributesOfItem(atPath:url.path),let size=attr[.size] as? NSNumber,size.intValue>512_000 {try? fm.removeItem(at:url)}
        if !fm.fileExists(atPath:url.path) {try? data.write(to:url,options:.atomic)}
        else if let handle=try? FileHandle(forWritingTo:url) {defer{try? handle.close()};do{try handle.seekToEnd();try handle.write(contentsOf:data)}catch{}}
    }
    @objc func openStageLog() {
        let url=OfflineLicense.path.deletingLastPathComponent().appendingPathComponent("stage-events.log")
        if FileManager.default.fileExists(atPath:url.path) {NSWorkspace.shared.open(url)} else {show("Chưa ghi nhận lỗi")}
    }
}
