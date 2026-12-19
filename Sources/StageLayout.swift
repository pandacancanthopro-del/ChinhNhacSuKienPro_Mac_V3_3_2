import AppKit

// Separate from playback state: hiding controls never disables their actions or the remote.
struct StageVisibility {
    static let storageKey = "ytms.win32.hiddenControls"
    var hidden:Set<String> = []
    func isHidden(_ key:String)->Bool { hidden.contains(key) }
    mutating func set(_ key:String,visible:Bool) {
        if visible {hidden.remove(key)} else {hidden.insert(key)}
    }
    static func selfTest()->Bool {
        var state=StageVisibility()
        state.set("group.effects",visible:false)
        state.set("button.playTV",visible:false)
        state.set("group.effects",visible:true)
        return !state.isHidden("group.effects") && state.isHidden("button.playTV") &&
            !state.isHidden("button.pauseTV")
    }
}
struct StageVisibilityEntry {
    let label:String
    let section:String
    var views:[NSView]
}
extension MainController {
    func registerLayout(_ key:String,_ label:String,_ section:String,_ views:[NSView]) {
        layoutEntries[key]=StageVisibilityEntry(label:label,section:section,views:views)
    }
    func registerLayoutRow(_ row:NSStackView) {
        row.detachesHiddenViews=true
        layoutRows.append(row)
    }
    func linkLayoutConstraint(_ constraint:NSLayoutConstraint) {
        layoutConstraints.append(constraint);constraint.isActive=true
    }
    func unregisterEffectLayout() {
        // The 16 fixed stage buttons are recreated when effect mappings change.
        let rows=effectButtons.arrangedSubviews.compactMap{$0 as? NSStackView}
        layoutRows.removeAll { row in rows.contains(where:{$0 === row}) }
        let oldViews=rows.flatMap{$0.arrangedSubviews} + rows.map{$0 as NSView}
        layoutConstraints.removeAll { c in
            guard let first=c.firstItem as? NSView,oldViews.contains(where:{$0 === first}) else{return false}
            c.isActive=false;return true
        }
        for key in layoutEntries.keys.filter({$0.hasPrefix("effect.")}) {layoutEntries.removeValue(forKey:key)}
    }
    func restoreLayoutPreferences() {
        stageVisibility.hidden=Set(UserDefaults.standard.stringArray(forKey:StageVisibility.storageKey) ?? [])
        layoutReady=true
        applyStageLayout()
    }
    func saveLayoutPreferences() {
        UserDefaults.standard.set(stageVisibility.hidden.sorted(),forKey:StageVisibility.storageKey)
    }
    func rightPanelMinimum()->CGFloat {
        let q=stageVisibility.isHidden("group.queue"),f=stageVisibility.isHidden("group.quick")
        return q && f ? 245 : (q || f ? 300 : 440)
    }
    func repairLayoutConstraints() {
        // Detached hidden stack children cannot share an active external anchor.
        // Reconnect width/height links only after the view has been put back.
        func sharesTree(_ a:NSView,_ b:NSView)->Bool {
            var ancestors=Set<ObjectIdentifier>();var view:NSView?=a
            while let v=view {ancestors.insert(ObjectIdentifier(v));view=v.superview}
            view=b
            while let v=view {if ancestors.contains(ObjectIdentifier(v)){return true};view=v.superview}
            return false
        }
        for c in layoutConstraints {
            guard let a=c.firstItem as? NSView,let b=c.secondItem as? NSView else{continue}
            let active = !a.isHidden && !b.isHidden && sharesTree(a,b)
            if c.isActive != active {c.isActive=active}
        }
    }
    func applyStageLayout() {
        guard layoutReady else{return}
        // Deactivate cross-view anchors before AppKit detaches hidden views.
        for c in layoutConstraints { c.isActive=false }
        for row in layoutRows {row.isHidden=false}
        for entry in layoutEntries.values {for view in entry.views {view.isHidden=false}}
        let children=layoutRows.map{($0,$0.arrangedSubviews)}
        // The same view can be part of a group and an individual setting. Hidden wins.
        for (key,entry) in layoutEntries where stageVisibility.isHidden(key) {
            for view in entry.views {view.isHidden=true}
        }
        for (row,views) in children.reversed() where !views.isEmpty && views.allSatisfy({$0.isHidden}) {
            row.isHidden=true
        }
        layoutRightSpacer?.isHidden = !(stageVisibility.isHidden("group.queue") && stageVisibility.isHidden("group.quick"))
        repairLayoutConstraints()
        stageRightMinimum?.constant=rightPanelMinimum()
        window?.contentView?.layoutSubtreeIfNeeded()
        if let split=splitView,split.subviews.count==2,split.subviews[1].frame.width<rightPanelMinimum(),
           split.bounds.width>300+rightPanelMinimum() {
            split.setPosition(split.bounds.width-split.dividerThickness-rightPanelMinimum(),ofDividerAt:0)
        }
        DispatchQueue.main.async { [weak self] in self?.repairLayoutConstraints() }
    }
    @objc func showStageLayoutSettings() {
        guard configurationAllowed() else{return}
        if layoutPanel == nil {
            let p=NSPanel(contentRect:NSRect(x:0,y:0,width:520,height:570),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            p.appearance=NSAppearance(named:.aqua)
            p.title="Tùy chỉnh giao diện";p.isReleasedWhenClosed=false;p.center();layoutPanel=p
        }
        rebuildStageLayoutPanel()
        layoutPanel?.makeKeyAndOrderFront(nil)
    }
    func rebuildStageLayoutPanel() {
        guard let panel=layoutPanel else{return}
        let body=NSView(frame:NSRect(x:0,y:0,width:520,height:570))
        let heading=NSTextField(labelWithString:"Chọn các nút và nhóm cần hiển thị")
        heading.font=NSFont.boldSystemFont(ofSize:16);heading.frame=NSRect(x:16,y:538,width:490,height:22);body.addSubview(heading)
        let hint=NSTextField(wrappingLabelWithString:"Bỏ tích để ẩn. Các nút còn lại tự dàn; thay đổi được lưu ngay. Nếu ẩn cả nhóm, nút bên trong nhóm cũng được ẩn.")
        hint.font=NSFont.systemFont(ofSize:12);hint.frame=NSRect(x:16,y:491,width:488,height:40);body.addSubview(hint)
        let scroll=NSScrollView(frame:NSRect(x:16,y:58,width:488,height:427));scroll.hasVerticalScroller=true;scroll.borderType = .bezelBorder
        var ordered:[(String,StageVisibilityEntry)]=[]
        for section in ["Nhóm chức năng","Nút điều khiển","Hiệu ứng riêng lẻ"] {
            let entries=layoutEntries.filter{$0.value.section==section}.sorted{$0.value.label.localizedStandardCompare($1.value.label) == .orderedAscending}
            ordered.append(contentsOf:entries.map{($0.key,$0.value)})
        }
        let docHeight=CGFloat(ordered.count*29+3*32+18);let doc=NSView(frame:NSRect(x:0,y:0,width:463,height:docHeight))
        var y=docHeight-9;var last=""
        for (key,entry) in ordered {
            if entry.section != last {
                y-=30;let label=NSTextField(labelWithString:entry.section.uppercased())
                label.font=NSFont.boldSystemFont(ofSize:12);label.frame=NSRect(x:10,y:y,width:440,height:23);doc.addSubview(label);last=entry.section
            }
            y-=29
            let box=NSButton(checkboxWithTitle:entry.label,target:self,action:#selector(changeStageLayout(_:)))
            box.identifier=NSUserInterfaceItemIdentifier(key);box.state=stageVisibility.isHidden(key) ? .off : .on
            box.frame=NSRect(x:12,y:y,width:435,height:26);doc.addSubview(box)
        }
        scroll.documentView=doc;body.addSubview(scroll)
        scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,docHeight-scroll.contentView.bounds.height)));scroll.reflectScrolledClipView(scroll.contentView)
        let reset=NSButton(title:"HIỆN TẤT CẢ",target:self,action:#selector(resetStageLayout));reset.bezelStyle = .rounded;reset.frame=NSRect(x:16,y:14,width:150,height:34);body.addSubview(reset)
        let close=NSButton(title:"ĐÓNG",target:self,action:#selector(closeStageLayout));close.bezelStyle = .rounded;close.frame=NSRect(x:375,y:14,width:129,height:34);body.addSubview(close)
        panel.contentView=body
    }
    @objc func changeStageLayout(_ sender:NSButton) {
        guard configurationAllowed(),let key=sender.identifier?.rawValue,layoutEntries[key] != nil else {rebuildStageLayoutPanel();return}
        stageVisibility.set(key,visible:sender.state == .on);saveLayoutPreferences();applyStageLayout()
    }
    @objc func resetStageLayout() {
        guard configurationAllowed() else{return}
        stageVisibility.hidden.removeAll();saveLayoutPreferences();applyStageLayout()
        if layoutPanel?.isVisible==true {rebuildStageLayoutPanel()}
        show("Đã khôi phục toàn bộ nút và nhóm")
    }
    func applyPreset(_ hidden:Set<String>,lite:Bool=false) {
        guard configurationAllowed() else{return}
        stageVisibility.hidden=hidden;saveLayoutPreferences();applyStageLayout()
        if lite {previewMode?.selectItem(at:2);changePreviewMode()}
        if layoutPanel?.isVisible==true {rebuildStageLayoutPanel()}
        show("Đã áp dụng bố cục; có thể tùy chỉnh từng nút")
    }
    @objc func presetKaraoke() {applyPreset(["group.effects","button.smoothNext","button.showMarks"])}
    @objc func presetEvent() {applyPreset(["button.toggleVoiceSearch","button.getCurrent"])}
    @objc func presetLite() {applyPreset(["group.effects","button.toggleVoiceSearch","button.showMarks","button.smoothNext","group.quick"],lite:true)}
    @objc func closeStageLayout() {layoutPanel?.orderOut(nil)}
}
