import AppKit
import AVFoundation
import UniformTypeIdentifiers

enum StageDefaults {
    static let names = ["👏 Vỗ tay","😄 Tiếng cười","🎉 Reo hò","🎵 Mở màn","🔔 Chuyển tiết mục","🥁 Trống hội","💍 Đám cưới","🥂 Nâng ly","🎂 Sinh nhật","🎤 MC giới thiệu","🎶 Nhạc dạo","🏆 Chiến thắng","♡ Lãng mạn","🎭 Hài hước","🚨 Báo hiệu","🎧 Tùy chỉnh"]
    static let files = ["applause.wav","laughter.wav","cheer.wav","intro.wav","transition.wav"]
    static func normalizedSlots(_ saved:[Song?])->[Song?] {
        var items=Array(saved.prefix(10))
        while items.count<10 { items.append(nil) }
        return items
    }
}
enum StageColor {
    case transport, navigation, audio, effect, queue, neutral
    var border:NSColor {
        switch self {
        case .transport: return NSColor(calibratedRed:0.75,green:0.31,blue:0.39,alpha:1)
        case .navigation: return NSColor(calibratedRed:0.36,green:0.55,blue:0.73,alpha:1)
        case .audio: return NSColor(calibratedRed:0.55,green:0.44,blue:0.70,alpha:1)
        case .effect: return NSColor(calibratedRed:0.72,green:0.56,blue:0.32,alpha:1)
        case .queue: return NSColor(calibratedRed:0.27,green:0.56,blue:0.60,alpha:1)
        case .neutral: return NSColor(calibratedWhite:0.68,alpha:1)
        }
    }
}
extension MainController {
    func stageRow(_ container:NSStackView,equal:Bool=false,spacing:CGFloat=5)->NSStackView {
        let row=NSStackView(); row.orientation = .horizontal; row.alignment = .centerY
        row.distribution=equal ? .fillEqually : .fill; row.spacing=spacing
        container.addArrangedSubview(row)
        registerLayoutRow(row)
        linkLayoutConstraint(row.widthAnchor.constraint(equalTo:container.widthAnchor))
        return row
    }
    @discardableResult func stageButton(_ title:String,_ row:NSStackView,_ action:Selector,_ theme:StageColor = .neutral,layoutKey:String?=nil,customizable:Bool=true)->NSButton {
        let b=NSButton(title:title,target:self,action:action)
        b.bezelStyle = .rounded
        b.font=NSFont.systemFont(ofSize:11.5,weight:.medium)
        b.isBordered=false
        b.wantsLayer=true
        b.layer?.backgroundColor=NSColor(calibratedWhite:0.985,alpha:1).cgColor
        b.layer?.borderColor=theme.border.cgColor; b.layer?.borderWidth=1
        b.layer?.cornerRadius=1
        b.heightAnchor.constraint(equalToConstant:28).isActive=true
        b.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        b.toolTip=title
        b.cell?.lineBreakMode = .byTruncatingTail
        row.addArrangedSubview(b)
        if customizable {
            let key=layoutKey ?? ("button."+NSStringFromSelector(action))
            let section=key.hasPrefix("effect.") ? "Hiệu ứng riêng lẻ" : "Nút điều khiển"
            let names=["button.playSelected":"PHÁT (danh sách chờ)","button.playQuickSlot":"PHÁT (ô nhanh)","button.removeSelected":"XÓA (danh sách chờ)","button.clearQuickSlot":"XÓA (ô nhanh)","button.removeEffect":"XÓA (hiệu ứng)","button.addEffect":"THÊM HIỆU ỨNG","button.playSelectedEffect":"PHÁT HIỆU ỨNG ĐÃ CHỌN"]
            registerLayout(key,names[key] ?? title,section,[b])
        }
        return b
    }
    func fillWidth(_ view:NSView,in stack:NSStackView) {
        stack.addArrangedSubview(view)
        linkLayoutConstraint(view.widthAnchor.constraint(equalTo:stack.widthAnchor))
    }
    func stageSectionLabel(_ text:String)->NSTextField {
        let l=NSTextField(labelWithString:text); l.font=NSFont.boldSystemFont(ofSize:11)
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return l
    }
    func installStageMenu() {
        let bar=NSMenu()
        func group(_ title:String,_ entries:[(String,Selector,String)]) {
            let item=NSMenuItem(title:title,action:nil,keyEquivalent:"")
            let submenu=NSMenu(title:title)
            for (text,selector,key) in entries {
                let entry=NSMenuItem(title:text,action:selector,keyEquivalent:key)
                entry.target=self; submenu.addItem(entry)
            }
            item.submenu=submenu; bar.addItem(item)
        }
        group("Chỉnh Nhạc Sự Kiện",[("Giới thiệu",#selector(showAbout),""),("Thoát",#selector(quitStage),"q")])
        group("Tệp",[("Chọn MP4",#selector(pickMP4),"o"),("Thêm nhạc offline",#selector(addMediaToQueue),""),("Lưu danh sách chờ",#selector(saveQueue),"s"),("Xuất sao lưu phiên",#selector(exportStageSession),""),("Nhập sao lưu phiên",#selector(importStageSession),""),("Lịch sử phát",#selector(showPlaybackHistory),""),("Xóa danh sách chờ",#selector(clearQueueConfirmed),"")])
        group("Công cụ",[("QR kết nối điện thoại",#selector(showRemoteSettings),""),("Đánh dấu nhạc",#selector(showMarks),""),("Chuyển bài mượt",#selector(smoothNext),""),("Thử lại bài đang phát",#selector(retryCurrent),""),("Bài tiếp có sẵn",#selector(nextQueueSong),""),("Phát nhạc offline dự phòng",#selector(playOfflineFallback),""),("Thêm hiệu ứng",#selector(addEffect),""),("Đổi file hiệu ứng đã chọn",#selector(editSelectedStageEffect),"")])
        group("Cài đặt",[("Thiết lập sự kiện / màn hình chờ",#selector(showStageOptions),""),("Áp dụng màn hình đã chọn",#selector(selectStageDisplay),""),("Hiện màn phát / LED OUT",#selector(showStageOutput),""),("Khôi phục phiên",#selector(recoverStageSession),""),("Bố cục Karaoke",#selector(presetKaraoke),""),("Bố cục sự kiện",#selector(presetEvent),""),("Bố cục máy nhẹ",#selector(presetLite),""),("Tùy chỉnh giao diện…",#selector(showStageLayoutSettings),""),("Hiện toàn bộ nút",#selector(resetStageLayout),""),("Bật / tắt LED OUT",#selector(toggleLED),""),("Ẩn / hiện xem trước TV",#selector(togglePreviewPanel),""),("Hiện / ẩn phụ đề TV",#selector(toggleStageCaptions),""),("Chia giao diện mặc định",#selector(resetSplit),""),("Ghim vị trí chia",#selector(toggleSplitLock),""),("Khóa / mở khóa cấu hình",#selector(toggleStageLock),"")])
        group("Hỗ trợ",[("Kiểm tra trước sự kiện",#selector(preflight),""),("Mở nhật ký lỗi",#selector(openStageLog),""),("Giới thiệu chương trình",#selector(showAbout),"")])
        NSApp.mainMenu=bar
    }
    @objc func quitStage() { NSApp.terminate(nil) }
    @objc func toggleLED() { if tv == nil { openTV() } else { closeTV() } }
    @objc func togglePreviewPanel() {
        guard let mode=previewMode else{return}
        mode.selectItem(at:previewModeIndex==2 ? 0 : 2); changePreviewMode()
    }
    @objc func toggleStageCaptions() { captionsCheck.state=captionsCheck.state == .on ? .off : .on; toggleCaptions() }
    @objc func toggleStageLock() {
        stageLocked.toggle()
        UserDefaults.standard.set(stageLocked,forKey:"ytms.win32.configLocked")
        if stageLocked {layoutPanel?.orderOut(nil)}
        stageLockButton?.title=stageLocked ? "🔒 MỞ KHÓA CẤU HÌNH" : "KHÓA CẤU HÌNH"
        show(stageLocked ? "Đã khóa giao diện, gán ô nhanh và chỉnh hiệu ứng" : "Đã mở khóa cấu hình")
    }
    func configurationAllowed()->Bool {
        if stageLocked { show("Hãy mở khóa cấu hình trước"); return false }
        return true
    }
    func updateVolumeLabels() {
        let base=Int(musicSlider.doubleValue.rounded()),effective=Int((stageAudio.effective*100).rounded())
        musicValue?.stringValue=isMusicMuted ? "\(base)% • TẮT" : (effective==base ? "\(base)%" : "\(base)% → \(effective)%")
        musicValue?.toolTip="Mức đặt: \(base)% · âm lượng nhạc áp dụng: \(effective)%"+(stageAudio.fxGain<1 ? " · FX đang giảm nhạc tạm thời":"")
        effectValue?.stringValue="\(Int(effectSlider.doubleValue.rounded()))%"
        tv?.refreshDockPlayback()
    }
    func makeQueueLists(_ right:NSStackView) {
        let lists=stageRow(right,equal:true,spacing:7)
        lists.alignment = .top
        let q=NSStackView(); q.orientation = .vertical; q.alignment = .leading; q.spacing=4
        let quick=NSStackView(); quick.orientation = .vertical; quick.alignment = .leading; quick.spacing=4
        lists.addArrangedSubview(q); lists.addArrangedSubview(quick)
        q.detachesHiddenViews=true;quick.detachesHiddenViews=true
        registerLayout("group.queue.column","Danh sách chờ (cột)","Nhóm chức năng",[q])
        registerLayout("group.quick","10 ô phát nhanh","Nhóm chức năng",[quick])
        linkLayoutConstraint(q.heightAnchor.constraint(equalTo:lists.heightAnchor))
        linkLayoutConstraint(quick.heightAnchor.constraint(equalTo:lists.heightAnchor))
        fillWidth(stageSectionLabel("DANH SÁCH CHỜ – YOUTUBE / KÉO THẢ"),in:q)
        queueTable=NSTableView()
        let col=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("song"))
        col.title="Bài hát"; col.width=240; col.minWidth=100
        queueTable.addTableColumn(col); queueTable.headerView=nil; queueTable.dataSource=self; queueTable.delegate=self
        queueTable.rowHeight=68; queueTable.usesAlternatingRowBackgroundColors=true
        queueTable.target=self; queueTable.doubleAction = #selector(playSelected)
        queueTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        queueTable.registerForDraggedTypes([.string,.fileURL,NSPasteboard.PasteboardType("vn.vitinhtrinhnuisap.queue.row")])
        queueTable.setDraggingSourceOperationMask(.move,forLocal:true); queueTable.setDraggingSourceOperationMask(.copy,forLocal:false)
        let qs=NSScrollView(); qs.documentView=queueTable; qs.hasVerticalScroller=true; qs.borderType = .bezelBorder
        let qmin=qs.heightAnchor.constraint(greaterThanOrEqualToConstant:112);qmin.priority = .defaultHigh;qmin.isActive=true;fillWidth(qs,in:q)
        fillWidth(stageSectionLabel("10 Ô PHÁT NHANH – VIDEO / NHẠC"),in:quick)
        let t=NSTableView(); quickTable=t
        let sc=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("slot")); sc.width=195; sc.minWidth=100; t.addTableColumn(sc)
        t.headerView=nil; t.dataSource=self; t.delegate=self; t.rowHeight=25; t.usesAlternatingRowBackgroundColors=true
        t.target=self; t.doubleAction = #selector(playQuickSlot); t.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        t.registerForDraggedTypes([.fileURL])
        let ss=NSScrollView(); ss.documentView=t; ss.hasVerticalScroller=true; ss.borderType = .bezelBorder
        let smin=ss.heightAnchor.constraint(greaterThanOrEqualToConstant:112);smin.priority = .defaultHigh;smin.isActive=true
        fillWidth(ss,in:quick)
        let slotRow1=stageRow(quick,equal:true); stageButton("GÁN FILE",slotRow1,#selector(assignQuickFile),.queue); stageButton("▶ PHÁT",slotRow1,#selector(playQuickSlot),.transport)
        let slotRow2=stageRow(quick,equal:true); stageButton("GÁN LINK",slotRow2,#selector(assignQuickLink),.queue); stageButton("ĐỔI TÊN",slotRow2,#selector(renameQuickSlot),.queue); stageButton("XÓA",slotRow2,#selector(clearQuickSlot),.queue)
        restoreQuickSlots()
        if !quickSlots.isEmpty { t.selectRowIndexes(IndexSet(integer:0),byExtendingSelection:false) }
    }
    func restoreQuickSlots() {
        if let data=UserDefaults.standard.data(forKey:"ytms.win31.quick"),
           let saved=try? JSONDecoder().decode([Song?].self,from:data) { quickSlots=StageDefaults.normalizedSlots(saved) }
        else { quickSlots=StageDefaults.normalizedSlots([]) }
        quickTable?.reloadData()
    }
    func saveQuickSlots() {
        if let data=try? JSONEncoder().encode(quickSlots) { UserDefaults.standard.set(data,forKey:"ytms.win31.quick") }
        quickTable?.reloadData()
        tv?.refreshDockSources()
    }
    func slotSong(_ url:URL)->Song? {
        guard url.isFileURL,["mp3","m4a","aac","wav","aiff","mp4","mov","m4v"].contains(url.pathExtension.lowercased()),
              FileManager.default.fileExists(atPath:url.path) else{return nil}
        return Song(title:url.deletingPathExtension().lastPathComponent,url:url.absoluteString)
    }
    func selectedQuickIndex()->Int? {
        guard let table=quickTable,quickSlots.indices.contains(table.selectedRow) else { show("Chọn một ô phát nhanh trước"); return nil }
        return table.selectedRow
    }
    @objc func assignQuickFile() {
        guard configurationAllowed(),let i=selectedQuickIndex() else{return}
        let p=NSOpenPanel(); p.allowedContentTypes=["mp3","m4a","aac","wav","aiff","mp4","mov","m4v"].compactMap{UTType(filenameExtension:$0)}
        p.allowsMultipleSelection=false
        if p.runModal() == .OK,let url=p.url,let song=slotSong(url) {
            quickSlots[i]=song; saveQuickSlots(); quickTable?.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false)
            show("Đã gán ô \(i+1)")
        }
    }
    @objc func assignQuickLink() {
        guard configurationAllowed(),let i=selectedQuickIndex() else{return}
        let value=urlField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard URL(string:value)?.scheme=="https",let id=videoId(value) else {show("Dán link video YouTube vào ô URL trước");return}
        quickSlots[i]=Song(title:"YouTube " + id,url:"https://www.youtube.com/watch?v="+id)
        saveQuickSlots(); quickTable?.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false); show("Đã gán link ô \(i+1)")
    }
    @objc func playQuickSlot() {
        guard let i=selectedQuickIndex(),let song=quickSlots[i] else{show("Ô này chưa gán bài");return}
        if let u=URL(string:song.url),u.isFileURL,!FileManager.default.fileExists(atPath:u.path) {show("Không tìm thấy file ô \(i+1)");return}
        if play(song) {presentAfterOperatorPlay()}
    }
    @objc func clearQuickSlot() {
        guard configurationAllowed(),let i=selectedQuickIndex() else{return}
        quickSlots[i]=nil;saveQuickSlots();quickTable?.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false);show("Đã xóa ô \(i+1)")
    }
    func renamePrompt(_ existing:String,_ heading:String)->String? {
        let a=NSAlert(); a.messageText=heading
        let f=NSTextField(frame:NSRect(x:0,y:0,width:320,height:25));f.stringValue=existing;a.accessoryView=f
        a.addButton(withTitle:"Lưu");a.addButton(withTitle:"Hủy")
        guard a.runModal() == .alertFirstButtonReturn else{return nil}
        let name=f.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        return name.isEmpty ? nil : String(name.prefix(180))
    }
    @objc func renameQuickSlot() {
        guard configurationAllowed(),let i=selectedQuickIndex(),var song=quickSlots[i],let name=renamePrompt(song.title,"Đổi tên ô \(i+1)") else{return}
        song.title=name;quickSlots[i]=song;saveQuickSlots();quickTable?.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false)
    }
    @objc func renameQueueSong() {
        guard let i=selectedQueueIndex() else{return}
        let id=queue[i].id,title=queue[i].title
        guard let name=renamePrompt(title,"Đổi tên bài hát") else{return}
        guard let target=queue.firstIndex(where:{$0.id==id}) else{show("Bài đã thay đổi hoặc bị xóa");return}
        queue[target].title=name;refreshQueue()
    }
    @objc func clearQueueConfirmed() {
        if queue.isEmpty{return}
        let a=NSAlert();a.messageText="Xóa toàn bộ danh sách chờ?";a.informativeText="Bài đang phát trên TV không bị dừng.";a.addButton(withTitle:"Xóa");a.addButton(withTitle:"Hủy")
        if a.runModal() == .alertFirstButtonReturn {queue.removeAll();pendingSong=nil;refreshQueue();show("Đã xóa danh sách chờ")}
    }
    @objc func editSelectedStageEffect() {
        let i=effectSelector.indexOfSelectedItem
        if names.indices.contains(i) { assignEffectFile(names[i]) }
    }
    @objc func editStageEffectMenu(_ sender:NSMenuItem) {
        if let name=sender.representedObject as? String {assignEffectFile(name)}
    }
    func assignEffectFile(_ name:String) {
        guard configurationAllowed(),names.contains(name) else{return}
        let p=NSOpenPanel();p.allowedContentTypes=["mp3","wav","m4a","aiff","aac"].compactMap{UTType(filenameExtension:$0)}
        p.message="Chọn âm thanh cho "+name
        guard p.runModal() == .OK,let source=p.url else{return}
        do {
            let dir=OfflineLicense.path.deletingLastPathComponent().appendingPathComponent("StageEffects",isDirectory:true)
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let dest=dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
            try FileManager.default.copyItem(at:source,to:dest)
            customEffects[name]=dest.path;effectPaths[name]=dest.path
            UserDefaults.standard.set(customEffects,forKey:"CustomStageEffects")
            refreshEffectButtons();show("Đã gán âm thanh: "+name)
        } catch {show("Không lưu được âm thanh: "+error.localizedDescription)}
    }
    @objc func showMarks() {
        guard let song=current,tv != nil,progressDuration>0 else{show("Phát một bài và chờ thời lượng trước");return}
        var all=UserDefaults.standard.dictionary(forKey:"ytms.win31.marks") as? [String:[Double]] ?? [:]
        var marks=(all[song.url] ?? []).filter{$0.isFinite && $0>=0}.sorted()
        let dropdown=NSPopUpButton(frame:NSRect(x:0,y:0,width:280,height:26),pullsDown:false)
        dropdown.addItems(withTitles:marks.map{formatTime($0)})
        let a=NSAlert();a.messageText="Đánh dấu nhạc • "+song.title;a.informativeText="Vị trí hiện tại: "+formatTime(progressTime);a.accessoryView=dropdown
        a.addButton(withTitle:"Đánh dấu");a.addButton(withTitle:"Nhảy đến");a.addButton(withTitle:"Xóa mốc");a.addButton(withTitle:"Đóng")
        let playbackID=currentPlaybackID
        let choice=a.runModal(),i=dropdown.indexOfSelectedItem
        guard currentPlaybackID==playbackID else {show("Bài đã thay đổi");return}
        if choice == .alertFirstButtonReturn {
            if marks.count<30 && !marks.contains(where:{abs($0-progressTime)<0.5}) {marks.append(progressTime)}
        } else if choice == .alertSecondButtonReturn,marks.indices.contains(i) {tv?.jump(to:marks[i]);return}
        else if choice == .alertThirdButtonReturn,marks.indices.contains(i) {marks.remove(at:i)}
        else{return}
        all[song.url]=marks.sorted();UserDefaults.standard.set(all,forKey:"ytms.win31.marks");show("Đã lưu mốc nhạc")
    }
    @objc func smoothNext() {
        guard let next=queue.first(where:{!failedQueueIDs.contains($0.id) && validatedSong($0,checkFile:true) != nil}) else{show("Danh sách không có bài sẵn sàng");return}
        if tv==nil || current==nil || playbackState != .playing {
            if let i=queue.firstIndex(where:{$0.id==next.id}) {_=playQueued(i)};return
        }
        cancelSmoothTransition()
        let target=stageAudio.fadeGain,previous=currentPlaybackID
        smoothRestoreGain=target
        show("Đang chuyển bài: giảm âm lượng trước khi tải bài tiếp")
        fade(to:0,duration:0.7) { [weak self] in
            guard let self=self,self.currentPlaybackID==previous,self.smoothRestoreGain != nil else{return}
            guard let i=self.queue.firstIndex(where:{$0.id==next.id}),self.playQueued(i,fadeInGain:target) else {
                self.cancelSmoothTransition();return
            }
        }
    }
}
