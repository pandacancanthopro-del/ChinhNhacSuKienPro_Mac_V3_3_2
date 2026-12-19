import AppKit
import UniformTypeIdentifiers

// The output stays one player. A local control strip only consumes space on the
// operator's own screen; no second video, overlay WebKit page, or audio engine.
final class StageOutputSurface:NSView {
    let videoHost=NSView(frame:.zero)
    private(set) var dock:SingleScreenDock?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true;layer?.backgroundColor=NSColor.black.cgColor;layer?.masksToBounds=true
        addSubview(videoHost)
    }
    required init?(coder:NSCoder){fatalError()}
    func installDock(for controller:MainController) {
        guard dock==nil else{return}
        let panel=SingleScreenDock(controller:controller)
        panel.onHeightChange={ [weak self] in self?.arrangeSurfaces() }
        dock=panel;addSubview(panel);arrangeSurfaces()
    }
    func removeDock() {
        dock?.stopAutoCollapse();dock?.removeFromSuperview();dock=nil;arrangeSurfaces()
    }
    override func resizeSubviews(withOldSize oldSize:NSSize) {
        super.resizeSubviews(withOldSize:oldSize);arrangeSurfaces()
    }
    override func layout(){super.layout();arrangeSurfaces()}
    func arrangeSurfaces() {
        let h=CGFloat(StageDisplayMode.reservedHeight(total:Double(bounds.height),requested:Double(dock?.preferredHeight ?? 0)))
        videoHost.frame=NSRect(x:0,y:h,width:bounds.width,height:max(0,bounds.height-h))
        dock?.frame=NSRect(x:0,y:0,width:bounds.width,height:h)
    }
}

final class DockSlider:NSSlider {
    private(set) var trackingMouse=false
    var onTrackingStart:(()->Void)?
    var onTrackingEnd:(()->Void)?
    override func mouseDown(with event:NSEvent) {
        trackingMouse=true;onTrackingStart?()
        defer {trackingMouse=false;onTrackingEnd?()}
        super.mouseDown(with:event)
    }
}

final class SingleScreenDock:NSView {
    private weak var controller:MainController?
    var onHeightChange:(()->Void)?
    private let header=NSStackView()
    private let bodyStack=NSStackView()
    private let titleLabel=NSTextField(labelWithString:"MÀN HÌNH CHÍNH • Đang chờ video")
    private let input=NSTextField()
    private let queuePopup=NSPopUpButton()
    private let quickPopup=NSPopUpButton()
    private let fxPopup=NSPopUpButton()
    private let progress=DockSlider(frame:.zero)
    private let volume=DockSlider(frame:.zero)
    private let effectVolume=DockSlider(frame:.zero)
    private let timeLabel=NSTextField(labelWithString:"00:00 / 00:00")
    private let volumeLabel=NSTextField(labelWithString:"70%")
    private let fxLabel=NSTextField(labelWithString:"70%")
    private var collapseButton:NSButton!
    private var autoCollapseButton:NSButton!
    private var playButton:NSButton!
    private var pauseButton:NSButton!
    private var stopButton:NSButton!
    private var nextButton:NSButton!
    private var muteButton:NSButton!
    private var mcButton:NSButton!
    private var queuePlayButton:NSButton!
    private var quickPlayButton:NSButton!
    private var fxPlayButton:NSButton!
    private var fxStopButton:NSButton!
    private var collapsed=false
    private var autoCollapse=false
    private var collapseTimer:Timer?
    private var lastInteraction=Date()
    private var seekGeneration:UUID?
    private var queueRevision=""
    private var quickSignature:[Song?]=[]
    private var effectSignature:[String]=[]
    private var lastMessage=""
    private var trackingMenu=false
    private var menuObservers:[NSObjectProtocol]=[]
    // Header (28), 5 rows (28), vertical gaps (4), outer padding (6).
    var preferredHeight:CGFloat {CGFloat(StageDisplayMode.dockHeight(collapsed:collapsed))}

    init(controller:MainController) {
        self.controller=controller
        super.init(frame:.zero)
        appearance=NSAppearance(named:.darkAqua)
        wantsLayer=true;layer?.backgroundColor=NSColor(calibratedRed:0.07,green:0.12,blue:0.19,alpha:1).cgColor;layer?.masksToBounds=true
        buildUI()
        autoCollapse=UserDefaults.standard.bool(forKey:"ytms.v332.dockAutoCollapse")
        autoCollapseButton.state=autoCollapse ? .on:.off
        refreshSources();refreshPlayback();startAutoCollapse()
    }
    required init?(coder:NSCoder){fatalError()}
    deinit{collapseTimer?.invalidate();for observer in menuObservers {NotificationCenter.default.removeObserver(observer)}}
    override func resizeSubviews(withOldSize oldSize:NSSize) {super.resizeSubviews(withOldSize:oldSize);arrangeRows()}
    override func layout(){super.layout();arrangeRows()}
    private func arrangeRows() {
        let w=max(0,bounds.width-12)
        header.frame=NSRect(x:6,y:max(0,bounds.height-34),width:w,height:28)
        bodyStack.frame=NSRect(x:6,y:6,width:w,height:156)
    }
    private func configureRow(_ row:NSStackView,equal:Bool=false) {
        row.orientation = .horizontal;row.alignment = .centerY
        row.distribution=equal ? .fillEqually:.fill;row.spacing=5
    }
    @discardableResult private func makeButton(_ label:String,_ action:Selector,_ row:NSStackView)->NSButton {
        let b=NSButton(title:label,target:self,action:action)
        b.bezelStyle = .rounded;b.font=NSFont.systemFont(ofSize:11,weight:.medium);b.toolTip=label
        b.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        b.cell?.lineBreakMode = .byTruncatingTail
        row.addArrangedSubview(b);return b
    }
    private func flexible(_ view:NSView,min:CGFloat=56) {
        view.setContentHuggingPriority(.defaultLow,for:.horizontal)
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let constraint=view.widthAnchor.constraint(greaterThanOrEqualToConstant:min)
        constraint.priority = .defaultHigh;constraint.isActive=true
    }
    private func text(_ text:String)->NSTextField {
        let t=NSTextField(labelWithString:text);t.font=NSFont.systemFont(ofSize:11,weight:.medium)
        t.lineBreakMode = .byTruncatingTail;return t
    }
    private func row(equal:Bool=false)->NSStackView {
        let r=NSStackView();configureRow(r,equal:equal)
        bodyStack.addArrangedSubview(r)
        r.widthAnchor.constraint(equalTo:bodyStack.widthAnchor).isActive=true
        r.heightAnchor.constraint(equalToConstant:28).isActive=true
        return r
    }
    private func configurePopup(_ popup:NSPopUpButton,in row:NSStackView,min:CGFloat=96) {
        popup.font=NSFont.systemFont(ofSize:11)
        popup.pullsDown=false;popup.autoenablesItems=false
        if let menu=popup.menu {
            // Avoid replacing AppKit's internal popup menu delegate.
            menuObservers.append(NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,object:menu,queue:.main) { [weak self] _ in
                self?.trackingMenu=true;self?.interacted()
            })
            menuObservers.append(NotificationCenter.default.addObserver(forName:NSMenu.didEndTrackingNotification,object:menu,queue:.main) { [weak self] _ in
                self?.trackingMenu=false;self?.interacted()
                DispatchQueue.main.async { [weak self] in self?.refreshSources();self?.refreshPlayback() }
            })
        }
        row.addArrangedSubview(popup);flexible(popup,min:min)
    }
    private func configureSlider(_ slider:DockSlider,min:Double,max:Double,continuous:Bool,action:Selector,row:NSStackView) {
        slider.minValue=min;slider.maxValue=max;slider.isContinuous=continuous
        slider.target=self;slider.action=action
        slider.controlSize = .small
        slider.onTrackingStart={ [weak self] in self?.interacted() }
        slider.onTrackingEnd={ [weak self] in self?.refreshPlayback() }
        row.addArrangedSubview(slider);flexible(slider,min:70)
    }
    private func buildUI() {
        configureRow(header)
        addSubview(header)
        titleLabel.font=NSFont.systemFont(ofSize:12,weight:.semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        header.addArrangedSubview(titleLabel);flexible(titleLabel,min:60)
        autoCollapseButton=NSButton(checkboxWithTitle:"Tự thu gọn",target:self,action:#selector(toggleAutoCollapse))
        autoCollapseButton.font=NSFont.systemFont(ofSize:11)
        header.addArrangedSubview(autoCollapseButton)
        collapseButton=makeButton("Thu gọn",#selector(toggleCollapsed),header)
        _=makeButton("Bảng điều khiển",#selector(openOperator),header)
        _=makeButton("Tắt LED · ESC",#selector(closeOutput),header)
        bodyStack.orientation = .vertical;bodyStack.alignment = .leading;bodyStack.spacing=4
        addSubview(bodyStack)
        let source=row()
        input.placeholderString="Dán link YouTube hoặc nhập tên bài hát"
        input.font=NSFont.systemFont(ofSize:12);input.target=self;input.action=#selector(inputReturn)
        source.addArrangedSubview(input);flexible(input,min:120)
        _=makeButton("Tìm YouTube",#selector(search),source)
        _=makeButton("Phát link",#selector(playLink),source)
        _=makeButton("+ Hàng chờ",#selector(addLink),source)
        _=makeButton("Chọn file",#selector(pickFile),source)
        let lists=row()
        lists.addArrangedSubview(text("Hàng chờ"))
        configurePopup(queuePopup,in:lists,min:130)
        queuePlayButton=makeButton("Phát bài",#selector(playQueue),lists)
        lists.addArrangedSubview(text("Ô nhanh"))
        configurePopup(quickPopup,in:lists,min:100)
        quickPlayButton=makeButton("Phát ô",#selector(playQuick),lists)
        let transport=row(equal:true)
        playButton=makeButton("▶ Phát",#selector(play),transport)
        pauseButton=makeButton("⏸ Tạm dừng",#selector(pause),transport)
        stopButton=makeButton("■ Dừng",#selector(stop),transport)
        nextButton=makeButton("Bài tiếp",#selector(next),transport)
        _=makeButton("−10 giây",#selector(back),transport)
        _=makeButton("+10 giây",#selector(forward),transport)
        mcButton=makeButton("MC: Giảm",#selector(mc),transport)
        muteButton=makeButton("Tắt tiếng",#selector(mute),transport)
        let audio=row()
        audio.addArrangedSubview(text("Thời gian"))
        configureSlider(progress,min:0,max:1,continuous:false,action:#selector(seek),row:audio)
        progress.onTrackingStart={ [weak self] in guard let self=self else{return};self.interacted();self.seekGeneration=self.controller?.currentPlaybackID }
        progress.onTrackingEnd={ [weak self] in self?.seekGeneration=nil;self?.refreshPlayback() }
        timeLabel.font=NSFont.monospacedDigitSystemFont(ofSize:11,weight:.regular)
        audio.addArrangedSubview(timeLabel)
        audio.addArrangedSubview(text("Âm lượng"))
        configureSlider(volume,min:0,max:100,continuous:true,action:#selector(changeVolume),row:audio)
        audio.addArrangedSubview(volumeLabel);volumeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant:74).isActive=true
        let effects=row()
        effects.addArrangedSubview(text("FX"))
        configurePopup(fxPopup,in:effects,min:100)
        fxPlayButton=makeButton("Phát FX",#selector(playFX),effects)
        fxStopButton=makeButton("Dừng FX",#selector(stopFX),effects)
        configureSlider(effectVolume,min:0,max:100,continuous:true,action:#selector(changeFXVolume),row:effects)
        effects.addArrangedSubview(fxLabel)
        _=makeButton("Fade In",#selector(fadeIn),effects)
        _=makeButton("Fade Out",#selector(fadeOut),effects)
        arrangeRows()
    }

    private func selectedID(_ popup:NSPopUpButton)->String? {popup.selectedItem?.representedObject as? String}
    private func setItems(_ popup:NSPopUpButton,items:[(String,String?)],empty:String) {
        let old=selectedID(popup)
        popup.removeAllItems()
        if items.isEmpty {popup.addItem(withTitle:empty);popup.itemArray.last?.isEnabled=false}
        else {
            for (name,id) in items {
                popup.addItem(withTitle:name)
                popup.itemArray.last?.representedObject=id
                popup.itemArray.last?.isEnabled=id != nil
            }
        }
        if let old=old,let item=popup.itemArray.first(where:{$0.representedObject as? String == old}) {popup.select(item)}
        else if let first=popup.itemArray.first(where:{$0.isEnabled}) {popup.select(first)}
        else if popup.numberOfItems>0 {popup.selectItem(at:0)}
    }
    func refreshSources() {
        guard !trackingMenu,let c=controller else{return}
        if queueRevision != c.queueRevision {
            queueRevision=c.queueRevision
            setItems(queuePopup,items:c.queue.enumerated().map{("\($0.offset+1). "+$0.element.title,$0.element.id.uuidString)},empty:"Chưa có bài")
        }
        if quickSignature != c.quickSlots {
            quickSignature=c.quickSlots
            setItems(quickPopup,items:c.quickSlots.enumerated().map{("\($0.offset+1). "+($0.element?.title ?? "(trống)"),$0.element?.id.uuidString)},empty:"Chưa có ô nhanh")
        }
        if effectSignature != c.names {
            effectSignature=c.names
            setItems(fxPopup,items:c.names.map{($0,$0)},empty:"Chưa có hiệu ứng")
        }
        queuePlayButton.isEnabled = !c.queue.isEmpty
        quickPlayButton.isEnabled = c.quickSlots.contains(where:{$0 != nil})
        fxPlayButton.isEnabled = !c.names.isEmpty
    }
    func setMessage(_ message:String){lastMessage=message;refreshPlayback()}
    func refreshPlayback() {
        guard let c=controller else{return}
        let current=c.current
        let state=c.playbackState
        let status=state.label+(current.map{": "+$0.title} ?? "")
        let note=lastMessage.isEmpty ? "":(" · "+lastMessage)
        titleLabel.stringValue="MÀN HÌNH CHÍNH • "+status+note
        titleLabel.toolTip=titleLabel.stringValue
        playButton.isEnabled = current != nil || !c.queue.isEmpty
        pauseButton.isEnabled=current != nil;stopButton.isEnabled=current != nil
        nextButton.isEnabled = !c.queue.isEmpty
        mcButton.title=c.ducked ? "MC: Khôi phục":"MC: Giảm"
        muteButton.title=c.stageAudio.muted ? "Bật tiếng":"Tắt tiếng"
        if !progress.trackingMouse {
            progress.maxValue=max(1,c.progressDuration)
            progress.doubleValue=min(progress.maxValue,c.progressTime)
        }
        progress.isEnabled=current != nil && c.progressDuration>0 && state != .failed && !c.screenDetached
        timeLabel.stringValue=c.formatTime(c.progressTime)+" / "+c.formatTime(c.progressDuration)
        if !volume.trackingMouse {volume.doubleValue=c.stageAudio.master*100}
        let base=Int((c.stageAudio.master*100).rounded()),actual=Int((c.stageAudio.effective*100).rounded())
        volumeLabel.stringValue=c.stageAudio.muted ? "\(base)% · TẮT":(base==actual ? "\(base)%":"\(base)% → \(actual)%")
        if let fx=c.effectSlider {
            if !effectVolume.trackingMouse {effectVolume.doubleValue=fx.doubleValue}
            fxLabel.stringValue="\(Int(fx.doubleValue.rounded()))%"
        }
        fxStopButton.isEnabled = !c.activeEffects.isEmpty
    }
    private func interacted(){lastInteraction=Date()}
    private func collapse(_ value:Bool) {
        guard value != collapsed else{return}
        if value,input.currentEditor() != nil {_=window?.makeFirstResponder(nil)}
        collapsed=value;bodyStack.isHidden=value
        collapseButton.title=value ? "Hiện điều khiển":"Thu gọn"
        autoCollapseButton.isHidden=value
        interacted();onHeightChange?();refreshPlayback()
    }
    func startAutoCollapse() {
        stopAutoCollapse()
        guard autoCollapse else{return}
        // Default run loop mode: do not collapse a popup menu or mouse tracking loop.
        let timer=Timer(timeInterval:1,repeats:true) { [weak self] t in
            guard let self=self else{t.invalidate();return}
            self.checkAutoCollapse()
        }
        collapseTimer=timer;RunLoop.main.add(timer,forMode:.default)
    }
    func stopAutoCollapse(){collapseTimer?.invalidate();collapseTimer=nil}
    private func checkAutoCollapse() {
        guard autoCollapse,!collapsed,!trackingMenu,let w=window,w.isVisible,w.isKeyWindow,controller?.playbackState == .playing else {interacted();return}
        let mouse=w.convertPoint(fromScreen:NSEvent.mouseLocation)
        let editing=input.currentEditor() != nil
        if bounds.contains(convert(mouse,from:nil)) || editing || progress.trackingMouse || volume.trackingMouse || effectVolume.trackingMouse {interacted();return}
        if Date().timeIntervalSince(lastInteraction)>=6 {collapse(true)}
    }
    @objc private func toggleCollapsed(){collapse(!collapsed)}
    @objc private func toggleAutoCollapse(){
        autoCollapse=autoCollapseButton.state == .on
        UserDefaults.standard.set(autoCollapse,forKey:"ytms.v332.dockAutoCollapse");interacted();startAutoCollapse()
    }
    @objc private func openOperator(){interacted();controller?.showStageOperator()}
    @objc private func closeOutput(){controller?.closeTV()}
    private var enteredText:String {(input.currentEditor()?.string ?? input.stringValue).trimmingCharacters(in:.whitespacesAndNewlines)}
    @objc private func inputReturn(){if videoId(enteredText) != nil {playLink()}else{search()}}
    @objc private func search(){
        interacted();guard let c=controller else{return}
        guard !enteredText.isEmpty else{c.show("Nhập tên bài hát trước khi tìm");return}
        c.urlField.stringValue=enteredText;c.showStageOperator()
        if videoId(enteredText) != nil {c.openLink()}else{c.searchYouTube()}
    }
    @objc private func playLink(){
        interacted();guard let c=controller,let url=URL(string:enteredText),url.scheme?.lowercased()=="https",let id=videoId(enteredText) else{controller?.show("Dán link video YouTube HTTPS hợp lệ");return}
        _=c.play(Song(title:"YouTube "+id,url:"https://www.youtube.com/watch?v="+id))
    }
    @objc private func addLink(){interacted();guard let c=controller else{return};c.show(c.addUniqueYouTube(enteredText))}
    @objc private func pickFile(){
        interacted();guard let c=controller else{return}
        let panel=NSOpenPanel()
        panel.allowedContentTypes=["mp3","m4a","aac","wav","aiff","mp4","mov","m4v"].compactMap{UTType(filenameExtension:$0)}
        panel.allowsMultipleSelection=false;panel.canChooseDirectories=false
        if panel.runModal() == .OK,let url=panel.url,let song=c.slotSong(url) {_=c.play(song)}
        interacted()
    }
    @objc private func playQueue(){
        interacted();guard let c=controller,let id=selectedID(queuePopup),let index=c.queue.firstIndex(where:{$0.id.uuidString==id}) else{controller?.show("Bài đã thay đổi; chọn lại trong hàng chờ");refreshSources();return}
        _=c.playQueued(index)
    }
    @objc private func playQuick(){
        interacted();guard let c=controller,let id=selectedID(quickPopup),let song=c.quickSlots.compactMap({$0}).first(where:{$0.id.uuidString==id}) else{controller?.show("Ô nhanh đã đổi hoặc còn trống");refreshSources();return}
        _=c.play(song)
    }
    @objc private func play(){interacted();guard let c=controller else{return};if c.current != nil {c.playTV()}else{_=c.nextSong()}}
    @objc private func pause(){interacted();controller?.pauseTV()}
    @objc private func stop(){interacted();controller?.stopTV()}
    @objc private func next(){interacted();controller?.nextQueueSong()}
    @objc private func back(){interacted();controller?.back10()}
    @objc private func forward(){interacted();controller?.forward10()}
    @objc private func mc(){interacted();controller?.toggleDuck();refreshPlayback()}
    @objc private func mute(){interacted();controller?.toggleMusicMute()}
    @objc private func seek(){
        interacted();guard let c=controller,c.progressDuration>0,c.playbackState != .failed,!c.screenDetached else{return}
        // Mouse drag cannot seek a different song if Remote changed the track mid-drag.
        if progress.trackingMouse && seekGeneration != c.currentPlaybackID {refreshPlayback();return}
        c.tv?.jump(to:min(c.progressDuration,progress.doubleValue))
    }
    @objc private func changeVolume(){interacted();guard let c=controller else{return};c.musicSlider.doubleValue=volume.doubleValue;c.changeVolume()}
    @objc private func changeFXVolume(){interacted();guard let c=controller else{return};c.effectSlider.doubleValue=effectVolume.doubleValue;c.effectVolume()}
    @objc private func playFX(){interacted();guard let c=controller,let name=selectedID(fxPopup),c.names.contains(name) else{return};_=c.playEffectNamed(name);refreshPlayback()}
    @objc private func stopFX(){interacted();controller?.stopEffect();refreshPlayback()}
    @objc private func fadeIn(){interacted();controller?.fadeIn()}
    @objc private func fadeOut(){interacted();controller?.fadeOut()}
}
