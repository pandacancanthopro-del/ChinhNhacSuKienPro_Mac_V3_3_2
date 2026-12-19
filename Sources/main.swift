import AppKit
import WebKit
import AVFoundation
import Speech
import UniformTypeIdentifiers
import CoreImage
import Darwin

// Offline licensing: Ed25519 signature checked locally; private signing key is NOT shipped in the app.
import CryptoKit
import IOKit

struct OfflineLicense {
    static let publicKeyBase64 = "6WEwHCajzhXH1epBKREzkLLHJChKZzfAqrh3hUIaCzU="
    static let bundleID = "vn.vitinhtrinhnuisap.youtubemultiscreen"
    static var machineCode: String {
        // IOKit defines the default port as 0 on both macOS 11 and macOS 12+.
        // Avoid the macOS 12-only kIOMainPortDefault symbol, without changing the UUID or hash.
        let service = IOServiceGetMatchingService(0, IOServiceMatching("IOPlatformExpertDevice"))
        defer { if service != 0 { IOObjectRelease(service) } }
        guard service != 0,
              let value = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String else { return "UNKNOWN" }
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.prefix(12).map { String(format:"%02X", $0) }.joined()
    }
    static var path: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("YouTubeMultiScreenPro", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("license.key")
    }
    static func valid(_ key: String) -> Bool {
        let parts = key.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 2,
              let payload = Data(base64Encoded: String(parts[0])),
              let signature = Data(base64Encoded: String(parts[1])),
              let publicBytes = Data(base64Encoded: publicKeyBase64),
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: publicBytes),
              pub.isValidSignature(signature, for: payload),
              let obj = try? JSONSerialization.jsonObject(with: payload) as? [String: String],
              obj["product"] == bundleID,
              obj["machine"] == machineCode else { return false }
        return true
    }
    static func ensureActivated() -> Bool {
        if let existing = try? String(contentsOf: path, encoding: .utf8), valid(existing) { return true }
        while true {
            let alert = NSAlert()
            alert.messageText = "Kích hoạt YouTube MultiScreen Pro"
            alert.informativeText = "Mã máy: \(machineCode)\nGửi mã máy này cho tác giả để nhận KEY offline. KEY chỉ dùng trên máy này."
            alert.alertStyle = .informational
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 400, height: 26))
            field.placeholderString = "Dán KEY kích hoạt"
            alert.accessoryView = field
            alert.addButton(withTitle: "KÍCH HOẠT")
            alert.addButton(withTitle: "SAO CHÉP MÃ MÁY")
            alert.addButton(withTitle: "THOÁT")
            let choice = alert.runModal()
            if choice == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(machineCode, forType: .string)
                continue
            }
            if choice != .alertFirstButtonReturn { return false }
            let input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if valid(input) {
                do { try input.write(to: path, atomically: true, encoding: .utf8); return true }
                catch { NSAlert(error: error).runModal() }
            } else {
                let error = NSAlert()
                error.messageText = "KEY không hợp lệ hoặc không đúng mã máy"
                error.informativeText = "Vui lòng kiểm tra KEY và mã máy đã gửi cho tác giả."
                error.runModal()
            }
        }
    }
}


func videoId(_ raw: String) -> String? {
    guard let url = URL(string: raw), let host = url.host?.lowercased() else { return nil }
    var id: String?
    if host == "youtu.be" { id = url.pathComponents.dropFirst().first }
    else if host == "youtube.com" || host == "www.youtube.com" || host == "m.youtube.com" || host == "music.youtube.com" {
        if url.path == "/watch" { id = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name == "v"})?.value }
        else if url.path.hasPrefix("/shorts/") || url.path.hasPrefix("/embed/") { id = url.pathComponents.dropFirst(2).first }
    }
    guard let v = id, v.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil else { return nil }
    return v
}

final class MainController: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSplitViewDelegate, NSWindowDelegate, AVAudioPlayerDelegate {
    var remoteServer: RemoteServer?
    var remoteCredentials: RemoteCredentials?
    var remoteSessionID = UUID()
    var remoteReady = false
    var remoteButton: NSButton?
    var remotePanel: NSPanel?
    var remoteIPSelector: NSPopUpButton?
    var remoteAddresses: [RemoteAddress] = []
    var remoteStatusText = "Remote đang tắt"
    var previewHeight: NSLayoutConstraint?
    var previewMode: NSPopUpButton?
    var previewSizeSlider: NSSlider?
    var previewModeIndex = 0 // 0: video; 1: light thumbnail; 2: hidden
    var isMusicMuted = false
    var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    var speechEngine = AVAudioEngine()
    var speechTapInstalled = false
    var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    var speechTask: SFSpeechRecognitionTask?
    var speechButton: NSButton?
    var splitView: NSSplitView?
    var splitLocked = false
    var splitRestored = false
    var lockButton: NSButton?
    var window: NSWindow!
    var browser: WKWebView!
    var tv: TVWindow?
    var queue: [Song] = []
    var queueRevision=UUID().uuidString
    var queueRevisionContents:[Song]=[]
    var queueTable: NSTableView!
    var browserSoundEnabled = false
    var browserMuteTimer: Timer?
    var thumbnails: [String: NSImage] = [:]
    var thumbnailFailedUntil:[String:Date]=[:]
    var requestedThumbnails = Set<String>()
    var screens: NSPopUpButton!
    var urlField: NSTextField!
    var status: NSTextField!
    var preview: NSTextField!
    var previewWeb: WKWebView!
    var previewHolder: NSView!
    var previewLayer: AVPlayerLayer?
    var progressSlider: NSSlider!
    var timeLabel: NSTextField!
    var captionsCheck: NSButton!
    var progressTimer: Timer?
    var progressTime: Double = 0
    var progressDuration: Double = 0
    var effectButtons: NSStackView!
    var effectSelector: NSPopUpButton!
    var customEffects: [String: String] = [:]
    var activeEffects: [AVAudioPlayer] = []
    var autoDuckEffects=false
    var effectWatchdog:Timer?
    var effectRestoreID=UUID()
    var fadeTimer: Timer?
    var ducked = false
    var queueSearch: NSSearchField!
    var filteredRows: [Int] = []
    var pendingSong: Song?
    var connectionTimer: Timer?
    var networkWasOffline = false
    var effectSlider: NSSlider!
    var musicSlider: NSSlider!
    var current: Song?
    var currentPlaybackID=UUID()
    var playbackState:StagePlaybackState = .idle
    var playbackAttempt:PlaybackAttempt?
    var failedQueueIDs=Set<UUID>()
    var lastPlaybackError=""
    var stageAudio=StageAudio()
    var duckTimer:Timer?
    var smoothRestoreGain:Double?
    var stageScreenID:String?
    var screenDetached=false
    var awakeActivity:NSObjectProtocol?
    var screenMonitor:Any?
    var sessionReady=false
    var sessionTimer:Timer?
    var recoverySong:Song?
    var recoveryPosition:Double=0
    var autoNext=true
    var waitingTitle="ĐANG CHỜ VIDEO"
    var localFill=false
    var playbackHistory:[Song]=[]
    var keepAwake=true
    var effectPaths: [String: String] = [:]
    var names = StageDefaults.names
    var quickSlots:[Song?] = Array(repeating:nil,count:10)
    var quickTable:NSTableView?
    var stageLocked=false
    var stageVisibility=StageVisibility()
    var layoutEntries:[String:StageVisibilityEntry]=[:]
    var layoutRows:[NSStackView]=[]
    var layoutConstraints:[NSLayoutConstraint]=[]
    var layoutPanel:NSPanel?
    var layoutReady=false
    var stageRightMinimum:NSLayoutConstraint?
    var layoutRightSpacer:NSView?
    var stageLockButton:NSButton?
    var ledButton:NSButton?
    var returnOutputButton:NSButton?
    var ledIndicator:NSTextField?
    var browserMuteCheck:NSButton?
    var musicValue:NSTextField?
    var effectValue:NSTextField?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        guard OfflineLicense.ensureActivated() else { NSApp.terminate(nil); return }
        window = NSWindow(contentRect:NSRect(x:80,y:70,width:1440,height:860),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.delegate = self; window.title = "Chỉnh Nhạc Sự Kiện Pro macOS 3.3.2 — Single Screen"; window.minSize = NSSize(width:1040,height:660)
        window.appearance=NSAppearance(named:.aqua)
        let root = NSView(); window.contentView = root
        root.wantsLayer=true; root.layer?.backgroundColor=NSColor(calibratedWhite:0.94,alpha:1).cgColor
        let top = NSStackView(); top.orientation = .vertical; top.detachesHiddenViews=true; top.spacing = 4; top.alignment = .leading; top.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(top)
        NSLayoutConstraint.activate([top.topAnchor.constraint(equalTo:root.topAnchor,constant:10),top.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:10),top.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-10)])
        let r1=stageRow(top)
        screens=NSPopUpButton();screens.target=self;screens.action=#selector(selectStageDisplay)
        screens.widthAnchor.constraint(equalToConstant:165).isActive=true; r1.addArrangedSubview(screens)
        let output=NSStackView(); output.orientation = .horizontal; output.distribution = .fillEqually; output.spacing=5; r1.addArrangedSubview(output); registerLayoutRow(output)
        ledButton=stageButton("BẬT LED OUT",output,#selector(toggleLED),.transport)
        stageButton("PHÁT ĐANG XEM",output,#selector(sendCurrent),.transport)
        stageButton("CHỌN MP4",output,#selector(pickMP4),.transport)
        stageButton("GỬI VIDEO",output,#selector(sendLink),.transport)
        stageButton("NHẠC OFFLINE",output,#selector(addMediaToQueue),.transport)
        remoteButton=stageButton("📱 QR ĐIỆN THOẠI",output,#selector(showRemoteSettings),.queue)
        registerLayout("group.source","Nguồn nhạc / màn hình / QR","Nhóm chức năng",[r1])
        let r2=stageRow(top)
        urlField=NSTextField(); urlField.placeholderString="Dán URL YouTube hoặc nhập tên bài hát"
        urlField.widthAnchor.constraint(greaterThanOrEqualToConstant:170).isActive=true
        urlField.setContentHuggingPriority(.defaultLow,for:.horizontal); r2.addArrangedSubview(urlField)
        stageButton("TÌM",r2,#selector(searchYouTube),.navigation)
        speechButton=stageButton("🎙 GIỌNG NÓI",r2,#selector(toggleVoiceSearch),.navigation)
        stageButton("MỞ LINK",r2,#selector(openLink),.transport)
        stageButton("LẤY LINK",r2,#selector(getCurrent),.navigation)
        stageButton("+ DANH SÁCH",r2,#selector(addLink),.queue)
        let bm=NSButton(checkboxWithTitle:"Tắt tiếng YouTube điều khiển",target:self,action:#selector(toggleBrowserSound)); bm.state = .on; bm.font=NSFont.systemFont(ofSize:11); browserMuteCheck=bm; r2.addArrangedSubview(bm)
        registerLayout("button.browserSound","Ô tắt tiếng YouTube điều khiển","Nút điều khiển",[bm])
        ledIndicator=stageSectionLabel("LED OUT: TẮT"); if let l=ledIndicator {r2.addArrangedSubview(l)}
        registerLayout("group.search","Hàng tìm kiếm / nhập link","Nhóm chức năng",[r2])
        let r3=stageRow(top,equal:true)
        stageButton("▶ PHÁT TV",r3,#selector(playTV),.transport); stageButton("⏸ TẠM DỪNG",r3,#selector(pauseTV),.transport)
        stageButton("■ DỪNG",r3,#selector(stopTV),.transport); stageButton("-10 GIÂY",r3,#selector(back10),.navigation)
        stageButton("+10 GIÂY",r3,#selector(forward10),.navigation); stageButton("TẮT / BẬT TIẾNG",r3,#selector(toggleMusicMute),.navigation); stageButton("FADE IN",r3,#selector(fadeIn),.audio)
        registerLayout("group.transport","Điều khiển phát TV","Nhóm chức năng",[r3])
        let r4=stageRow(top)
        let audio=NSStackView(); audio.orientation = .horizontal; audio.distribution = .fillEqually; audio.spacing=5; r4.addArrangedSubview(audio);registerLayoutRow(audio)
        stageButton("FADE OUT",audio,#selector(fadeOut),.audio); stageButton("MC: GIẢM",audio,#selector(toggleDuck),.transport)
        stageButton("ĐÁNH DẤU NHẠC",audio,#selector(showMarks),.navigation); stageButton("MIX MƯỢT – DJ",audio,#selector(smoothNext),.audio)
        let musicLabel=label("Âm lượng:");r4.addArrangedSubview(musicLabel)
        musicSlider=NSSlider(value:70,minValue:0,maxValue:100,target:self,action:#selector(changeVolume)); musicSlider.widthAnchor.constraint(greaterThanOrEqualToConstant:125).isActive=true; r4.addArrangedSubview(musicSlider)
        musicValue=label("70%"); if let l=musicValue {l.widthAnchor.constraint(equalToConstant:94).isActive=true;r4.addArrangedSubview(l)}
        if let value=musicValue {registerLayout("group.musicVolume","Thanh âm lượng nhạc Mac","Nhóm chức năng",[musicLabel,musicSlider,value])}
        registerLayout("group.audio","Fade / MC / âm lượng nhạc","Nhóm chức năng",[r4])
        let r5=stageRow(top)
        r5.addArrangedSubview(stageSectionLabel("HIỆU ỨNG SÂN KHẤU – NHẤP PHẢI ĐỂ ĐỔI MP3"))
        stageButton("DỪNG HIỆU ỨNG",r5,#selector(stopEffect),.transport)
        let fxLabel=label("Âm lượng hiệu ứng:");r5.addArrangedSubview(fxLabel)
        effectSlider=NSSlider(value:70,minValue:0,maxValue:100,target:self,action:#selector(effectVolume)); effectSlider.widthAnchor.constraint(greaterThanOrEqualToConstant:65).isActive=true; r5.addArrangedSubview(effectSlider)
        effectValue=label("70%"); if let l=effectValue {l.widthAnchor.constraint(equalToConstant:36).isActive=true;r5.addArrangedSubview(l)}
        if let value=effectValue {registerLayout("group.fxVolume","Thanh âm lượng hiệu ứng Mac","Nhóm chức năng",[fxLabel,effectSlider,value])}
        effectSelector=NSPopUpButton(); effectSelector.widthAnchor.constraint(equalToConstant:130).isActive=true; r5.addArrangedSubview(effectSelector)
        stageButton("▶",r5,#selector(playSelectedEffect),.effect); stageButton("ĐỔI MP3",r5,#selector(editSelectedStageEffect),.effect); stageButton("+",r5,#selector(addEffect),.effect); stageButton("XÓA",r5,#selector(removeEffect),.effect)
        effectButtons=NSStackView(); effectButtons.orientation = .vertical;effectButtons.detachesHiddenViews=true; effectButtons.alignment = .leading; effectButtons.spacing=4
        fillWidth(effectButtons,in:top)
        registerLayout("group.effects","Toàn bộ hiệu ứng sân khấu","Nhóm chức năng",[r5,effectButtons])
        captionsCheck=NSButton(checkboxWithTitle:"Hiện phụ đề TV",target:self,action:#selector(toggleCaptions)); captionsCheck.state = .off
        let r6=stageRow(top)
        progressSlider=NSSlider(value:0,minValue:0,maxValue:1,target:self,action:#selector(scrubVideo)); progressSlider.isContinuous=false
        r6.addArrangedSubview(progressSlider); timeLabel=label("00:00 / 00:00");r6.addArrangedSubview(timeLabel)
        registerLayout("group.progress","Thanh thời gian phát TV","Nhóm chức năng",[r6])
        for (i,file) in StageDefaults.files.enumerated() { effectPaths[names[i]]=Bundle.main.resourcePath.map { $0+"/Effects/"+file } ?? "" }
        restoreEffects();refreshEffectButtons()
        let split = NSSplitView(); split.isVertical = true; split.dividerStyle = .paneSplitter; split.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(split)
        splitView = split; split.delegate = self
        let splitControls = NSStackView(); splitControls.spacing = 8;splitControls.detachesHiddenViews=true; splitControls.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(splitControls)
        let lock = NSButton(title:"🔓 GHIM VỊ TRÍ CHIA",target:self,action:#selector(toggleSplitLock)); lock.bezelStyle = .rounded; lockButton = lock; splitControls.addArrangedSubview(lock)
        registerLayout("button.splitLock","Ghim vị trí chia","Nút điều khiển",[lock])
        let reset = NSButton(title:"CHIA MẶC ĐỊNH",target:self,action:#selector(resetSplit)); reset.bezelStyle = .rounded; splitControls.addArrangedSubview(reset)
        registerLayout("button.splitReset","Chia mặc định","Nút điều khiển",[reset])
        stageLockButton=stageButton("KHÓA CẤU HÌNH",splitControls,#selector(toggleStageLock),.neutral,customizable:false)
        stageButton("⚙ GIAO DIỆN",splitControls,#selector(showStageLayoutSettings),.navigation,customizable:false)
        returnOutputButton=stageButton("MÀN PHÁT",splitControls,#selector(showStageOutput),.transport,customizable:false)
        NSLayoutConstraint.activate([splitControls.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-12),splitControls.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-5)])
        NSLayoutConstraint.activate([split.topAnchor.constraint(equalTo:top.bottomAnchor,constant:12),split.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:10),split.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-10),split.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-34)])
        let config = WKWebViewConfiguration(); config.defaultWebpagePreferences.allowsContentJavaScript = true
        let muteScript = WKUserScript(source: """
            (function(){
              function enforce(){if(!window.__ytmsControllerAudio){document.querySelectorAll('video,audio').forEach(function(v){v.muted=true;});}}
              window.__ytmsControllerAudio=false;
              setInterval(enforce,800); enforce();
            })();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(muteScript)
        browser = WKWebView(frame:.zero,configuration:config); browser.load(URLRequest(url:URL(string:"https://www.youtube.com")!)); split.addArrangedSubview(browser)
        let right = NSStackView(); right.orientation = .vertical;right.detachesHiddenViews=true; right.spacing = 4; right.alignment = .leading
        split.addArrangedSubview(right)
        let previewBar = stageRow(right)
        previewBar.addArrangedSubview(label("XEM TRƯỚC"))
        let modes = NSPopUpButton(); modes.addItems(withTitles:["Video","Ảnh nhẹ","Ẩn"])
        modes.target = self; modes.action = #selector(changePreviewMode); previewMode = modes
        previewModeIndex = min(2,max(0,UserDefaults.standard.object(forKey:"ytms.win31.preview.mode") as? Int ?? 2))
        modes.selectItem(at:previewModeIndex); previewBar.addArrangedSubview(modes)
        let sizeSlider = NSSlider(value:170,minValue:90,maxValue:300,target:self,action:#selector(changePreviewHeight))
        sizeSlider.isContinuous = false; sizeSlider.toolTip = "Chiều cao xem trước"
        sizeSlider.widthAnchor.constraint(equalToConstant:90).isActive = true; previewSizeSlider = sizeSlider
        previewBar.addArrangedSubview(sizeSlider)
        previewHolder = NSView(); previewHolder.wantsLayer = true
        previewHolder.layer?.backgroundColor = NSColor.black.cgColor
        let savedHeight = UserDefaults.standard.object(forKey:"ytms.win31.preview.height") as? Double ?? 170
        let h = previewHolder.heightAnchor.constraint(equalToConstant:CGFloat(max(90,min(300,savedHeight))))
        h.priority = .defaultHigh; h.isActive = true; previewHeight = h; previewSizeSlider?.doubleValue = Double(h.constant)
        fillWidth(previewHolder,in:right)
        previewWeb = WKWebView(frame:.zero, configuration:WKWebViewConfiguration())
        previewWeb.translatesAutoresizingMaskIntoConstraints = false
        previewHolder.addSubview(previewWeb)
        NSLayoutConstraint.activate([
            previewWeb.leadingAnchor.constraint(equalTo:previewHolder.leadingAnchor),
            previewWeb.trailingAnchor.constraint(equalTo:previewHolder.trailingAnchor),
            previewWeb.topAnchor.constraint(equalTo:previewHolder.topAnchor),
            previewWeb.bottomAnchor.constraint(equalTo:previewHolder.bottomAnchor)
        ])
        previewWeb.loadHTMLString("<html><body style='background:#000;color:#ddd;display:grid;place-items:center;height:90vh;font:16px sans-serif'>CHƯA PHÁT VIDEO</body></html>",baseURL:nil)
        preview = label("CHƯA PHÁT VIDEO"); preview.lineBreakMode = .byTruncatingTail; fillWidth(preview,in:right)
        queueSearch=NSSearchField();queueSearch.placeholderString="Tìm nhanh bài trong danh sách";queueSearch.target=self;queueSearch.action=#selector(searchQueue);fillWidth(queueSearch,in:right)
        let qr=stageRow(right,equal:true)
        stageButton("+ BÀI ĐANG XEM",qr,#selector(addCurrent),.queue);stageButton("▶ PHÁT",qr,#selector(playSelected),.transport);stageButton("▲ LÊN",qr,#selector(moveUp),.queue);stageButton("▼ XUỐNG",qr,#selector(moveDown),.queue)
        let qr2=stageRow(right,equal:true)
        stageButton("XÓA",qr2,#selector(removeSelected),.queue);stageButton("XÓA HẾT",qr2,#selector(clearQueueConfirmed),.queue);stageButton("TÊN BÀI",qr2,#selector(renameQueueSong),.queue);stageButton("XEM TRƯỚC",qr2,#selector(stageSelected),.navigation);stageButton("LÊN TV",qr2,#selector(commitStaged),.transport)
        makeQueueLists(right)
        // One setting hides the queue controls AND its column.
        if let column=layoutEntries.removeValue(forKey:"group.queue.column") {
            registerLayout("group.queue","Danh sách chờ và nút hàng chờ","Nhóm chức năng",[queueSearch,qr,qr2]+column.views)
        }
        let spacer=NSView();spacer.setContentHuggingPriority(.defaultLow,for:.vertical);fillWidth(spacer,in:right);spacer.isHidden=true;layoutRightSpacer=spacer
        let minRight=right.widthAnchor.constraint(greaterThanOrEqualToConstant:440);minRight.priority = .defaultHigh;minRight.isActive=true;stageRightMinimum=minRight
        // The split position is restored after the first layout pass.
        splitLocked = UserDefaults.standard.bool(forKey:"ytms.win31.split.locked")
        lockButton?.title = splitLocked ? "🔒 BỎ GHIM VỊ TRÍ" : "🔓 GHIM VỊ TRÍ CHIA"
        DispatchQueue.main.async { [weak self] in self?.restoreSplitPosition() }
        status = label("Sẵn sàng • macOS Native • YouTube + MP4"); status.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(status)
        NSLayoutConstraint.activate([status.bottomAnchor.constraint(equalTo:root.bottomAnchor,constant:-8),status.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:12),status.trailingAnchor.constraint(lessThanOrEqualTo:splitControls.leadingAnchor,constant:-8)])
        status.lineBreakMode = .byTruncatingTail;status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        restoreStagePreferences();refreshStageDisplays()
        restoreQueue(); refreshQueue()
        connectionTimer = Timer.scheduledTimer(timeInterval:15,target:self,selector:#selector(checkConnection),userInfo:nil,repeats:true)
        progressTimer = Timer.scheduledTimer(timeInterval:0.5,target:self,selector:#selector(updateLocalProgress),userInfo:nil,repeats:true)
        applyPreviewVisibility();installStageMenu();updateVolumeLabels();restoreLayoutPreferences();startStageSessionSupport()
        stageLocked=UserDefaults.standard.bool(forKey:"ytms.win32.configLocked");stageLockButton?.title=stageLocked ? "🔒 MỞ KHÓA CẤU HÌNH" : "KHÓA CẤU HÌNH"
        if let visible=NSScreen.main?.visibleFrame {window.setContentSize(NSSize(width:min(1440,visible.width-24),height:min(860,visible.height-54)))}
        window.center();window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
        enableStageMonitoring()
        if UserDefaults.standard.bool(forKey:"ytms.remote.auto") {
            let addresses = RemoteAddress.interfaces()
            if let choice = addresses.first(where: { $0.ip == UserDefaults.standard.string(forKey:"ytms.remote.ip") }) ?? addresses.first {
                startRemote(address: choice.ip, showPanel: false)
            } else { show("Chưa tìm thấy IP Wi-Fi nội bộ để bật Remote") }
        }
    }
    // 2.7: Adjustable split divider, saved as a fraction of available width.
    func restoreSplitPosition() {
        guard let split = splitView, split.subviews.count == 2, split.bounds.width > 0 else { return }
        let saved = UserDefaults.standard.object(forKey:"ytms.win31.split.ratio") as? Double ?? 0.60
        let width = split.bounds.width - split.dividerThickness
        split.setPosition(max(300, min(width - rightPanelMinimum(), width * CGFloat(max(0.25,min(0.75,saved))))), ofDividerAt:0)
        splitRestored = true
    }
    func splitView(_ splitView: NSSplitView, constrainSplitPosition proposedPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        if splitLocked, let first = splitView.subviews.first { return first.frame.width }
        return proposedPosition
    }
    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool { false }
    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { 300 }
    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { max(300,splitView.bounds.width - rightPanelMinimum() - splitView.dividerThickness) }
    func splitView(_ splitView: NSSplitView, shouldAdjustSizeOfSubview view: NSView) -> Bool { !splitLocked }
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard splitRestored, let split = splitView, split.bounds.width > 0, let first = split.subviews.first else { return }
        UserDefaults.standard.set(Double(first.frame.width / split.bounds.width),forKey:"ytms.win31.split.ratio")
    }
    @objc func toggleSplitLock() {
        splitLocked.toggle()
        UserDefaults.standard.set(splitLocked,forKey:"ytms.win31.split.locked")
        lockButton?.title = splitLocked ? "🔒 BỎ GHIM VỊ TRÍ" : "🔓 GHIM VỊ TRÍ CHIA"
        show(splitLocked ? "Đã ghim tỷ lệ chia màn hình" : "Đã mở khóa thanh phân chia")
    }
    @objc func resetSplit() {
        UserDefaults.standard.set(0.60,forKey:"ytms.win31.split.ratio")
        restoreSplitPosition()
    }
    // Speech permission and microphone permission are both required on macOS.
    @objc func toggleVoiceSearch() {
        if speechEngine.isRunning { stopVoiceSearch(); return }
        SFSpeechRecognizer.requestAuthorization { [weak self] authorization in
            guard authorization == .authorized else {
                DispatchQueue.main.async { self?.show("Cần cho phép Nhận dạng giọng nói trong Cài đặt hệ thống") }; return
            }
            AVCaptureDevice.requestAccess(for:.audio) { allowed in
                DispatchQueue.main.async {
                    guard allowed else { self?.show("Cần cấp quyền Micro cho ứng dụng"); return }
                    self?.startVoiceSearch()
                }
            }
        }
    }
    func startVoiceSearch() {
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            show("Nhận dạng tiếng Việt chưa khả dụng; kiểm tra mạng và cài đặt macOS"); return
        }
        stopVoiceSearch()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        speechRequest = request
        let input = speechEngine.inputNode
        let format = input.outputFormat(forBus:0)
        guard format.sampleRate > 0, format.channelCount > 0 else { speechRequest=nil; show("Không tìm thấy micro phù hợp"); return }
        input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in request.append(buffer) }
        speechTapInstalled = true
        speechEngine.prepare()
        do { try speechEngine.start() } catch {
            input.removeTap(onBus:0); speechTapInstalled = false; speechRequest = nil
            show("Không thể mở micro: \(error.localizedDescription)"); return
        }
        speechButton?.title = "⏹ DỪNG MICRO"
        show("Đang nghe tên bài hát tiếng Việt…")
        speechTask = recognizer.recognitionTask(with:request) { [weak self] result,error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let result = result {
                    self.urlField.stringValue = result.bestTranscription.formattedString
                    if result.isFinal { self.stopVoiceSearch(); self.show("Đã nhận dạng. Kiểm tra tên bài rồi tìm trên YouTube.") }
                }
                if let error = error { self.stopVoiceSearch(); self.show("Nhận dạng giọng nói: \(error.localizedDescription)") }
            }
        }
    }
    func stopVoiceSearch() {
        if speechEngine.isRunning { speechEngine.stop() }
        if speechTapInstalled { speechEngine.inputNode.removeTap(onBus:0); speechTapInstalled = false }
        speechRequest?.endAudio(); speechTask?.cancel()
        speechTask = nil; speechRequest = nil
        speechButton?.title = "🎙 GIỌNG NÓI"
    }
    func label(_ text:String)->NSTextField { let x=NSTextField(labelWithString:text); x.font=NSFont.systemFont(ofSize:12); return x }
    func button(_ title:String,_ row:NSStackView,_ action:Selector) { let b=NSButton(title:title,target:self,action:action); b.bezelStyle = .rounded; row.addArrangedSubview(b) }
    func show(_ text:String) { status.stringValue=text;tv?.setDockMessage(text) }
    @objc func toggleBrowserSound() {
        browserSoundEnabled.toggle();browserMuteCheck?.state=browserSoundEnabled ? .off : .on
        browser.evaluateJavaScript("window.__ytmsControllerAudio=\(browserSoundEnabled ? "true" : "false");document.querySelectorAll('video,audio').forEach(function(v){v.muted=\(browserSoundEnabled ? "false" : "true")})",completionHandler:nil)
        show(browserSoundEnabled ? "Đã bật âm thanh video duyệt trên Mac" : "Đã tắt âm thanh video duyệt trên Mac; TV không bị ảnh hưởng")
    }
    @objc func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Chỉnh Nhạc Sự Kiện Pro macOS 3.3.2 Single Screen"
        alert.informativeText = "Phát triển: Vi Tính Trinh Núi Sập\nYouTube: Vi Tính Trinh Núi Sập\nFacebook: Vi Tính Trinh Núi Sập (chưa thiết lập liên kết)\nZalo: 0939 953988\nMục tiêu macOS 11 trở lên • Intel và Apple Silicon\nWeb Remote Android/iPhone • KEY offline theo mã máy"
        alert.addButton(withTitle: "Đóng")
        alert.runModal()
    }
    func loadThumbnail(for url: String) {
        guard let id=videoId(url), thumbnails[id] == nil, !requestedThumbnails.contains(id),requestedThumbnails.count<8,
              (thumbnailFailedUntil[id] ?? .distantPast)<=Date(),
              let imageURL=URL(string:"https://i.ytimg.com/vi/\(id)/mqdefault.jpg") else { return }
        requestedThumbnails.insert(id)
        URLSession.shared.dataTask(with:imageURL) { [weak self] data,_,_ in
            guard let data=data, let img=NSImage(data:data) else {
                DispatchQueue.main.async {
                    guard let self=self else{return}
                    self.requestedThumbnails.remove(id)
                    self.thumbnailFailedUntil=self.thumbnailFailedUntil.filter{$0.value>Date()}
                    self.thumbnailFailedUntil[id]=Date().addingTimeInterval(30)
                }
                return
            }
            DispatchQueue.main.async {
                guard let self=self else{return}
                self.requestedThumbnails.remove(id);self.thumbnailFailedUntil.removeValue(forKey:id)
                if self.thumbnails.count>=250,let key=self.thumbnails.keys.first {self.thumbnails.removeValue(forKey:key)}
                self.thumbnails[id]=img; self.queueTable?.reloadData()
            }
        }.resume()
    }
    func ensureTV() -> TVWindow? {
        if let t=tv {
            guard !screenDetached else {show("Màn hình LED đã ngắt. Chọn lại màn hình rồi phát.");return nil}
            return t
        }
        guard let screen=selectedStageScreen() else {show("Chưa chọn màn hình trình chiếu");return nil}
        let t=TVWindow(screen:screen);stageScreenID=stableScreenID(screen);screenDetached=false
        t.onEvent={ [weak self] id,state,message in self?.handleStagePlayback(id,state,message) }
        t.onProgress={ [weak self] id,t,d in
            guard let self=self,self.currentPlaybackID==id else{return}
            self.updateProgress(t,d)
        }
        t.onEscape={ [weak self] in self?.closeTV() }
        t.setCaptions(captionsCheck.state == .on);t.fillLocalVideo=localFill;t.setVolume(stageAudio.effective)
        t.showWaiting(waitingTitle)
        tv=t;ledButton?.title="TẮT LED OUT"
        configureStagePresentation(t,on:screen)
        t.makeKeyAndOrderFront(nil)
        updateAwakeActivity();show(t.singleScreenMode ? "Màn hình chính — dùng thanh điều khiển bên dưới":"LED OUT: ĐANG MỞ — ESC để thoát")
        return t
    }
    func handleStagePlayback(_ id:UUID,_ state:StagePlaybackState,_ detail:String?) {
        guard id==currentPlaybackID,let song=current else{return}
        playbackState=state
        let text=state.label.uppercased()+": "+song.title
        preview.stringValue=text
        if state == .playing {
            if var attempt=playbackAttempt,attempt.generation==id,!attempt.confirmed {
                let queueID=attempt.confirm(id);playbackAttempt=attempt
                if let queueID=queueID,let i=queue.firstIndex(where:{$0.id==queueID}) {
                    queue.remove(at:i);failedQueueIDs.remove(queueID);refreshQueue()
                }
                addPlaybackHistory(song)
                if let target=smoothRestoreGain {smoothRestoreGain=nil;fade(to:target,duration:1.1)}
            }
        } else if state == .failed {
            lastPlaybackError=detail ?? "Không phát được bài"
            if let queueID=playbackAttempt?.queueID {failedQueueIDs.insert(queueID)}
            cancelSmoothTransition()
            show(lastPlaybackError+" — bài chưa phát thành công vẫn trong hàng chờ. Thử lại hoặc chọn bài khác.")
            logStageEvent("Playback failed: "+lastPlaybackError+" / "+song.title)
            saveStageSession();return
        } else if state == .ended {
            cancelSmoothTransition()
            saveStageSession()
            if autoNext {_ = nextSong()}
            else {show("Đã hết bài — đang chờ chọn bài tiếp")}
            return
        }
        show(text);saveStageSession()
    }
    @objc func openTV() { _=ensureTV() }
    @objc func closeTV() {
        saveStageSession();cancelSmoothTransition()
        fadeTimer?.invalidate();fadeTimer=nil
        currentPlaybackID=UUID();playbackAttempt=nil;playbackState = .idle
        ledButton?.title="BẬT LED OUT";ledIndicator?.stringValue="LED OUT: TẮT"
        tv?.close();tv=nil;stageScreenID=nil;screenDetached=false;current=nil;pendingSong=nil
        preview.stringValue="CHƯA PHÁT VIDEO"
        previewWeb.loadHTMLString("<html><body style='background:black'></body></html>",baseURL:nil)
        previewLayer?.removeFromSuperlayer();previewLayer=nil
        updateProgress(0,0);updateAwakeActivity();window?.makeKeyAndOrderFront(nil);show("LED OUT: TẮT")
    }
    @discardableResult func play(_ song:Song,queueID:UUID?=nil,startAt:Double=0,fadeInGain:Double?=nil)->Bool {
        guard let validated=validatedSong(song,checkFile:true) else {show("Không tìm thấy hoặc không hỗ trợ: "+song.title);return false}
        guard let t=ensureTV() else{return false}
        if fadeInGain==nil {cancelSmoothTransition()}
        fadeTimer?.invalidate();fadeTimer=nil
        smoothRestoreGain=fadeInGain
        current=validated;currentPlaybackID=UUID();playbackAttempt=PlaybackAttempt(generation:currentPlaybackID,queueID:queueID)
        pendingSong=nil;playbackState = .loading;lastPlaybackError=""
        updateProgress(0,0);updateVolumeLabels()
        t.setCaptions(captionsCheck.state == .on)
        t.play(validated.url,generation:currentPlaybackID,initialVolume:stageAudio.effective,startAt:startAt)
        updatePreview(validated)
        if playbackState != .failed {
            preview.stringValue="ĐANG TẢI: "+validated.title;show("Đang tải: "+validated.title)
        }
        saveStageSession();return true
    }
    @objc func sendLink() { let u=urlField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines); guard videoId(u) != nil || u.hasPrefix("file://") else { show("Liên kết không hợp lệ. Chỉ hỗ trợ YouTube hoặc MP4."); return }; if play(Song(title:u,url:u)) {presentAfterOperatorPlay()} }
    @objc func sendCurrent() { browser.evaluateJavaScript("[location.href,document.title]") { [weak self] value,_ in if let pair=value as? [String],pair.count==2,videoId(pair[0]) != nil {if let self=self,self.play(Song(title:pair[1],url:pair[0])) {self.presentAfterOperatorPlay()}} else {self?.show("Hãy mở trang video YouTube cụ thể trước.")} } }
    @objc func searchYouTube() {
        let term = urlField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !term.isEmpty else { show("Hãy nhập hoặc nói tên bài hát trước khi tìm"); return }
        var components = URLComponents(string:"https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name:"search_query",value:term)]
        if let url = components.url { browser.load(URLRequest(url:url)); show("Đang tìm trên YouTube: \(term)") }
    }
    @objc func openLink() { guard let u=URL(string:urlField.stringValue),u.scheme=="https",["youtube.com","www.youtube.com","youtu.be","m.youtube.com"].contains(u.host ?? "") else { show("Chỉ mở link YouTube HTTPS"); return }; browser.load(URLRequest(url:u)) }
    @objc func getCurrent() { browser.evaluateJavaScript("location.href") { [weak self] value,_ in if let v=value as? String { self?.urlField.stringValue=v } } }
    @objc func pickMP4() { let p=NSOpenPanel(); p.allowedContentTypes=[.mpeg4Movie, .quickTimeMovie, UTType(filenameExtension: "m4v")!]; if p.runModal() == .OK,let u=p.url { if play(Song(title:u.lastPathComponent,url:u.absoluteString)) {presentAfterOperatorPlay()} } }
    @objc func playTV() {
        guard !screenDetached else {show("Chọn lại màn hình LED trước");return}
        if playbackState == .failed || playbackState == .ended {retryCurrent();return}
        tv?.command("play")
    }
    @objc func pauseTV() { tv?.command("pause") }
    @objc func stopTV() {cancelSmoothTransition();fadeTimer?.invalidate();fadeTimer=nil;tv?.command("stop");saveStageSession()}
    @objc func back10() { tv?.seek(-10) }
    @objc func forward10() { tv?.seek(10) }
    @objc func changeVolume() {
        stageAudio.master=StageAudio.unit(musicSlider.doubleValue/100);if ducked {duckTimer?.invalidate();duckTimer=nil;stageAudio.duckGain=stageAudio.duckTarget}
        applyStageVolume();persistStageAudio()
    }
    @objc func mute() {isMusicMuted=true;stageAudio.muted=true;applyStageVolume();persistStageAudio()}
    @objc func unmute() {isMusicMuted=false;stageAudio.muted=false;applyStageVolume();persistStageAudio()}
    @objc func toggleMusicMute() {if isMusicMuted {unmute()} else {mute()}}
    @objc func retryCurrent() { _=retryPlayback() }
    @discardableResult func retryPlayback()->Bool {
        guard let song=current else {show("Chưa có bài để thử lại");return false}
        let queueID=queue.contains(where:{$0.id==song.id}) ? song.id:nil
        if let id=queueID {failedQueueIDs.remove(id)}
        return play(song,queueID:queueID,startAt:playbackState == .ended ? 0:progressTime)
    }
    func addUniqueYouTube(_ url: String, title: String = "") -> String {
        guard let u = URL(string:url), u.scheme?.lowercased() == "https", let id = videoId(url) else { return "Cần link video YouTube HTTPS hợp lệ" }
        guard queue.count<1000 else{return "Danh sách đã đạt giới hạn 1000 bài"}
        if queue.contains(where: { videoId($0.url) == id }) { return "Bài này đã có trong danh sách chờ" }
        let canonical = "https://www.youtube.com/watch?v=\(id)"
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        queue.append(Song(title:name.isEmpty ? canonical : String(name.prefix(180)),url:canonical))
        refreshQueue(); loadThumbnail(for:canonical)
        return "Đã thêm vào danh sách chờ"
    }
    @objc func addLink() { show(addUniqueYouTube(urlField.stringValue.trimmingCharacters(in:.whitespacesAndNewlines))) }
    @objc func addCurrent() {
        browser.evaluateJavaScript("[location.href,document.title]") { [weak self] value,_ in
            guard let self=self,let parts=value as? [String],parts.count==2,videoId(parts[0]) != nil else { self?.show("Hãy mở video cụ thể"); return }
            self.show(self.addUniqueYouTube(parts[0],title:parts[1]))
        }
    }
    @objc func playSelected() { if let i=selectedQueueIndex(),playQueued(i) {presentAfterOperatorPlay()} }
    @objc func removeSelected() { if let i=selectedQueueIndex() { if pendingSong?.id==queue[i].id {pendingSong=nil};failedQueueIDs.remove(queue[i].id);queue.remove(at:i); refreshQueue() } }
    @objc func moveUp() { guard let i=selectedQueueIndex(),i>0 else { return }; queue.swapAt(i,i-1); refreshQueue() }
    @objc func moveDown() { guard let i=selectedQueueIndex(),i<queue.count-1 else { return }; queue.swapAt(i,i+1); refreshQueue() }
    @discardableResult func playQueued(_ i:Int,fadeInGain:Double?=nil)->Bool {
        guard queue.indices.contains(i) else{return false}
        let song=queue[i];failedQueueIDs.remove(song.id)
        guard validatedSong(song,checkFile:true) != nil else {
            failedQueueIDs.insert(song.id);show("Không tìm thấy file bài hát: "+song.title);return false
        }
        return play(song,queueID:song.id,fadeInGain:fadeInGain)
    }
    @discardableResult func nextSong()->Bool {
        if let previous=playbackAttempt, !previous.confirmed,let id=previous.queueID {
            failedQueueIDs.insert(id) // Skip without deletion; user can choose it again manually.
        }
        for i in queue.indices {
            let song=queue[i]
            if failedQueueIDs.contains(song.id) {continue}
            if validatedSong(song,checkFile:true)==nil {failedQueueIDs.insert(song.id);continue}
            return playQueued(i)
        }
        show(queue.isEmpty ? "Đã hết danh sách chờ":"Không còn bài sẵn sàng — bài lỗi vẫn được giữ để thử lại")
        return false
    }
    @objc func nextQueueSong() { _=nextSong() }
    @objc func changePreviewMode() {
        previewModeIndex = previewMode?.indexOfSelectedItem ?? 0
        UserDefaults.standard.set(previewModeIndex,forKey:"ytms.win31.preview.mode")
        applyPreviewVisibility()
        // Changing preview never restarts or changes the TV output.
        if pendingSong != nil { renderStagedPreview() }
        else if let current = current { updatePreview(current) }
    }
    @objc func changePreviewHeight() {
        guard previewModeIndex != 2, let slider = previewSizeSlider else { return }
        previewHeight?.constant = CGFloat(slider.doubleValue)
        UserDefaults.standard.set(slider.doubleValue,forKey:"ytms.win31.preview.height")
    }
    func applyPreviewVisibility() {
        let hidden = previewModeIndex == 2
        previewHeight?.isActive = !hidden
        previewHolder?.isHidden = hidden
        previewSizeSlider?.isEnabled = !hidden
        if layoutReady {repairLayoutConstraints()}
        if hidden {
            previewLayer?.removeFromSuperlayer(); previewLayer=nil
            previewWeb?.loadHTMLString("<html><body></body></html>",baseURL:nil)
        }
    }
    func staticPreview(_ song: Song, label: String) {
        previewLayer?.removeFromSuperlayer(); previewLayer=nil
        previewWeb.isHidden=false
        let image = videoId(song.url).map { "<img style='max-width:95%;max-height:80vh' src='https://i.ytimg.com/vi/\($0)/hqdefault.jpg'>" } ?? ""
        previewWeb.loadHTMLString("<html><body style='background:#000;color:white;font:16px sans-serif;text-align:center;margin:4px'>\(image)<p>\(label)</p></body></html>",baseURL:URL(string:"https://i.ytimg.com"))
    }
    func updatePreview(_ song:Song) {
        previewLayer?.removeFromSuperlayer(); previewLayer=nil
        if previewModeIndex == 2 { return }
        if previewModeIndex == 1 { staticPreview(song,label:"XEM TRƯỚC NHẸ — ẢNH TĨNH"); return }
        if let id = videoId(song.url) {
            // Separate muted YouTube player: visual preview, not a pixel-perfect mirror.
            let html = """
            <html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>
            <body style="margin:0;background:#000;overflow:hidden"><div id="p"></div>
            <script src="https://www.youtube.com/iframe_api"></script><script>
            var p;function onYouTubeIframeAPIReady(){p=new YT.Player('p',{width:'100%',height:'100%',videoId:'\(id)',playerVars:{autoplay:1,mute:1,controls:0,playsinline:1,cc_load_policy:0,origin:'https://example.com'},events:{onReady:e=>{e.target.mute();e.target.playVideo();}}});}
            function sync(t,playing){if(p && p.getCurrentTime){try{if(Math.abs(p.getCurrentTime()-t)>1.5)p.seekTo(t,true);if(playing&&p.getPlayerState()!==1)p.playVideo();if(!playing&&p.getPlayerState()===1)p.pauseVideo()}catch(e){}}}
            </script><style>html,body,#p,iframe{width:100%;height:100%;margin:0}</style></body></html>
            """
            previewWeb.isHidden=false
            previewWeb.loadHTMLString(html,baseURL:URL(string:"https://example.com"))
        } else if let player=tv?.avPlayer {
            previewWeb.loadHTMLString("<html><body></body></html>",baseURL:nil)
            previewWeb.isHidden=true
            let layer=AVPlayerLayer(player:player); layer.videoGravity = .resizeAspect
            previewHolder.wantsLayer=true; previewHolder.layer?.addSublayer(layer)
            layer.frame=previewHolder.bounds
            previewLayer=layer
        }
    }
    func updateProgress(_ elapsed:Double,_ duration:Double) {
        guard elapsed.isFinite, duration.isFinite else { return }
        progressTime=max(0,min(8640000,elapsed));progressDuration=max(0,min(8640000,duration))
        progressSlider.maxValue=max(1,progressDuration)
        progressSlider.doubleValue=min(progressTime,progressSlider.maxValue)
        timeLabel.stringValue="\(formatTime(progressTime)) / \(formatTime(progressDuration))"
        tv?.refreshDockPlayback()
    }
    func formatTime(_ seconds:Double)->String {
        let t=seconds.isFinite ? Int(max(0,min(8640000,seconds))):0; return String(format:"%02d:%02d",t/60,t%60)
    }
    @objc func updateLocalProgress() {
        if let player=tv?.avPlayer {
            let t=CMTimeGetSeconds(player.currentTime())
            let d=CMTimeGetSeconds(player.currentItem?.duration ?? .zero)
            updateProgress(t.isFinite ? t : 0,d.isFinite ? d : 0)
        } else if previewModeIndex == 0, pendingSong == nil, videoId(current?.url ?? "") != nil {
            previewWeb.evaluateJavaScript("typeof sync==='function' ? sync(\(progressTime),\(playbackState == .playing ? "true":"false")) : null",completionHandler:nil)
        }
        if let layer=previewLayer { layer.frame=previewHolder.bounds }
    }
    @objc func scrubVideo() {guard progressDuration>0,playbackState != .failed else{return};tv?.jump(to:min(progressDuration,progressSlider.doubleValue))}
    @objc func toggleCaptions() { tv?.setCaptions(captionsCheck.state == .on) }
    func restoreEffects() {
        customEffects=UserDefaults.standard.dictionary(forKey:"CustomStageEffects") as? [String:String] ?? [:]
        for (name,path) in customEffects where FileManager.default.fileExists(atPath:path) {
            if !names.contains(name) { names.append(name) }
            effectPaths[name]=path
        }
    }
    func refreshEffectButtons() {
        unregisterEffectLayout()
        for view in effectButtons.arrangedSubviews { effectButtons.removeArrangedSubview(view); view.removeFromSuperview() }
        effectSelector.removeAllItems(); effectSelector.addItems(withTitles:names)
        for start in stride(from:0,to:StageDefaults.names.count,by:8) {
            let row=stageRow(effectButtons,equal:true)
            for i in start..<min(start+8,StageDefaults.names.count) {
                let name=names[i]
                let b=stageButton(name,row,#selector(playEffect(_:)),.effect,layoutKey:"effect.\(i)");b.tag=i
                let menu=NSMenu();let entry=NSMenuItem(title:"Đổi file âm thanh",action:#selector(editStageEffectMenu(_:)),keyEquivalent:"");entry.target=self;entry.representedObject=name;menu.addItem(entry);b.menu=menu
                if effectPaths[name]==nil {b.toolTip="Chưa gán MP3 – nhấn để chọn file"}
            }
        }
        if layoutReady {applyStageLayout()}
        tv?.refreshDockSources()
    }
    @objc func addEffect() {
        guard configurationAllowed() else{return}
        let panel=NSOpenPanel(); panel.allowedContentTypes=["mp3","wav","m4a","aiff","aac"].compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection=true
        if panel.runModal() == .OK {
            for url in panel.urls {
                let name="🔊 \(url.deletingPathExtension().lastPathComponent)"
                if !names.contains(name) { names.append(name) }
                effectPaths[name]=url.path; customEffects[name]=url.path
            }
            UserDefaults.standard.set(customEffects,forKey:"CustomStageEffects")
            refreshEffectButtons(); show("Đã thêm \(panel.urls.count) hiệu ứng")
        }
    }
    @objc func removeEffect() {
        guard configurationAllowed() else{return}
        let index=effectSelector.indexOfSelectedItem
        guard names.indices.contains(index) else { return }
        let name=names[index]
        guard customEffects[name] != nil else { show("Không xóa hiệu ứng mặc định"); return }
        customEffects.removeValue(forKey:name); effectPaths.removeValue(forKey:name)
        if index<StageDefaults.files.count {effectPaths[name]=Bundle.main.resourcePath.map{$0+"/Effects/"+StageDefaults.files[index]}}
        if index>=StageDefaults.names.count { names.remove(at:index) }
        UserDefaults.standard.set(customEffects,forKey:"CustomStageEffects")
        refreshEffectButtons(); show("Đã xóa hiệu ứng: \(name)")
    }
    @objc func playSelectedEffect() {
        let i=effectSelector.indexOfSelectedItem
        guard names.indices.contains(i) else { show("Hãy chọn hiệu ứng cần phát"); return }
        playOrAssignEffect(names[i])
    }
    @discardableResult func playEffectNamed(_ name:String)->Bool {
        // The same path is used by the Mac buttons and phone Remote.
        pruneFinishedEffects()
        guard let path=effectPaths[name], FileManager.default.fileExists(atPath:path) else {
            if activeEffects.isEmpty {restoreAfterEffects()}
            show("Không tìm thấy tệp hiệu ứng: \(name)");return false
        }
        do {
            let player=try AVAudioPlayer(contentsOf:URL(fileURLWithPath:path))
            player.volume=Float(StageAudio.unit(effectSlider.doubleValue/100))
            player.delegate=self;player.numberOfLoops=0
            guard player.prepareToPlay(),player.play() else {
                player.delegate=nil;player.stop()
                if activeEffects.isEmpty {restoreAfterEffects()}
                show("Không phát được hiệu ứng: \(name)");return false
            }
            // Do not stop an existing sound until the replacement has started successfully.
            activeEffects.append(player)
            if activeEffects.count>4 {let old=activeEffects.removeFirst();old.delegate=nil;old.stop()}
            effectRestoreID=UUID() // invalidate any delayed restore from a preceding FX
            updateEffectsMix()
            show("Đang phát hiệu ứng: \(name)");return true
        } catch {
            if activeEffects.isEmpty {restoreAfterEffects()}
            show("Lỗi âm thanh: \(error.localizedDescription)");return false
        }
    }
    @objc func playEffect(_ sender:NSButton) { guard names.indices.contains(sender.tag) else { return }; playOrAssignEffect(names[sender.tag]) }
    func playOrAssignEffect(_ name:String) { if let path=effectPaths[name],FileManager.default.fileExists(atPath:path) {playEffectNamed(name)} else {assignEffectFile(name)} }
    // A delegate handles the exact player instance; delayed callbacks from an old FX cannot
    // end a newer one. The watchdog covers missing callbacks / interrupted playback.
    func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool) {
        DispatchQueue.main.async { [weak self] in self?.finishEffect(player) }
    }
    func audioPlayerDecodeErrorDidOccur(_ player:AVAudioPlayer,error:Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self=self,self.activeEffects.contains(where:{$0 === player}) else{return}
            player.stop();self.finishEffect(player)
            self.logStageEvent("Effect decode error: "+(error?.localizedDescription ?? "Unknown"))
        }
    }
    func finishEffect(_ player:AVAudioPlayer) {
        guard let i=activeEffects.firstIndex(where:{$0 === player}) else{return}
        let finished=activeEffects.remove(at:i);finished.delegate=nil
        updateEffectsMix()
    }
    func pruneFinishedEffects() {
        let oldCount=activeEffects.count
        for player in activeEffects where !player.isPlaying {player.delegate=nil}
        activeEffects.removeAll(where:{!$0.isPlaying})
        if oldCount != activeEffects.count {updateEffectsMix()}
    }
    func updateEffectsMix() {
        guard !activeEffects.isEmpty else {restoreAfterEffects();return}
        stageAudio.setEffects(active:activeEffects.count,autoDuck:autoDuckEffects)
        applyStageVolume()
        if effectWatchdog==nil {
            let timer=Timer(timeInterval:0.25,repeats:true) { [weak self] t in
                guard let self=self else{t.invalidate();return}
                self.pruneFinishedEffects()
            }
            effectWatchdog=timer;RunLoop.main.add(timer,forMode:.common)
        }
    }
    func restoreAfterEffects() {
        effectWatchdog?.invalidate();effectWatchdog=nil
        stageAudio.setEffects(active:0,autoDuck:autoDuckEffects)
        applyStageVolume()
        // Reassert the CURRENT effective level once audio mixing settles. Never restore
        // a captured master value or undo later Fade, MC, mute or user slider changes.
        let token=UUID(),playback=currentPlaybackID
        effectRestoreID=token
        DispatchQueue.main.asyncAfter(deadline:.now()+0.35) { [weak self] in
            guard let self=self,self.effectRestoreID==token,self.currentPlaybackID==playback,self.activeEffects.isEmpty else{return}
            self.applyStageVolume()
        }
    }
    func stopEffectPlayback(restore:Bool) {
        effectRestoreID=UUID()
        effectWatchdog?.invalidate();effectWatchdog=nil
        for player in activeEffects {player.delegate=nil;player.stop()}
        activeEffects.removeAll()
        if restore {restoreAfterEffects()} else {stageAudio.setEffects(active:0,autoDuck:autoDuckEffects)}
    }
    @objc func stopEffect() {
        stopEffectPlayback(restore:true)
        show("Đã dừng hiệu ứng — đã cập nhật lại âm lượng nhạc")
    }
    @objc func effectVolume() {
        activeEffects.forEach { $0.volume=Float(StageAudio.unit(effectSlider.doubleValue/100)) }
        updateVolumeLabels();persistStageAudio()
    }
    @objc func addMediaToQueue() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=["mp3","m4a","aac","wav","aiff","mp4","mov","m4v"].compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection=true
        if panel.runModal() == .OK { addDroppedItems(panel.urls.map { $0.absoluteString }) }
    }
    func addDroppedItems(_ items:[String], at insertion:Int? = nil) {
        var position = min(max(insertion ?? queue.count,0),queue.count)
        var added=0
        for raw in items {
            if queue.count>=1000 {break}
            let value=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if let id = videoId(value), URL(string:value)?.scheme?.lowercased() == "https" {
                if queue.contains(where:{ videoId($0.url) == id }) { continue }
                let url = "https://www.youtube.com/watch?v=\(id)"
                queue.insert(Song(title:url,url:url),at:position)
                loadThumbnail(for:url)
            } else if let url=URL(string:value), url.isFileURL,
                      ["mp3","m4a","aac","wav","aiff","mp4","mov","m4v"].contains(url.pathExtension.lowercased()) {
                queue.insert(Song(title:url.lastPathComponent,url:url.absoluteString),at:position)
            } else { continue }
            position += 1; added += 1
        }
        refreshQueue()
        show(added > 0 ? "Đã thêm \(added) bài vào danh sách" : "Chỉ nhận link video YouTube hoặc file nhạc/video hỗ trợ")
    }
    func tableView(_ tableView:NSTableView, pasteboardWriterForRow row:Int)->NSPasteboardWriting? {
        guard tableView === queueTable,filteredRows.indices.contains(row) else { return nil }
        let item=NSPasteboardItem()
        item.setString(queue[filteredRows[row]].id.uuidString,forType:NSPasteboard.PasteboardType("vn.vitinhtrinhnuisap.queue.row"))
        return item
    }
    func tableView(_ tableView:NSTableView, validateDrop info:NSDraggingInfo, proposedRow row:Int, proposedDropOperation operation:NSTableView.DropOperation)->NSDragOperation {
        if tableView === quickTable {
            guard !stageLocked,info.draggingPasteboard.canReadObject(forClasses:[NSURL.self],options:nil) else{return []}
            tableView.setDropRow(min(9,max(0,row)),dropOperation:.on);return .copy
        }
        tableView.setDropRow(row,dropOperation:.above)
        let pb=info.draggingPasteboard
        if queueSearch.stringValue.isEmpty, info.draggingSource as? NSTableView === tableView,
           pb.string(forType:NSPasteboard.PasteboardType("vn.vitinhtrinhnuisap.queue.row")) != nil { return .move }
        if pb.canReadObject(forClasses:[NSURL.self,NSString.self],options:nil) { return .copy }
        return []
    }
    func tableView(_ tableView:NSTableView, acceptDrop info:NSDraggingInfo, row:Int, dropOperation:NSTableView.DropOperation)->Bool {
        let pb=info.draggingPasteboard
        if tableView === quickTable {
            guard configurationAllowed() else{return false}
            let songs=(pb.readObjects(forClasses:[NSURL.self],options:nil) as? [URL] ?? []).compactMap{slotSong($0)}
            let start=min(9,max(0,row));guard !songs.isEmpty else{return false}
            for (offset,song) in songs.prefix(10-start).enumerated() {quickSlots[start+offset]=song}
            saveQuickSlots();quickTable?.selectRowIndexes(IndexSet(integer:start),byExtendingSelection:false);show("Đã gán ô phát nhanh");return true
        }
        if queueSearch.stringValue.isEmpty, info.draggingSource as? NSTableView === tableView,
           let text=pb.string(forType:NSPasteboard.PasteboardType("vn.vitinhtrinhnuisap.queue.row")),
           let songID=UUID(uuidString:text),let old=queue.firstIndex(where:{$0.id==songID}), queueSearch.stringValue.isEmpty {
            let item=queue.remove(at:old)
            let destination=min(max(row > old ? row-1 : row,0),queue.count)
            queue.insert(item,at:destination)
            refreshQueue()
            queueTable.selectRowIndexes(IndexSet(integer:destination),byExtendingSelection:false)
            show("Đã đổi vị trí bài hát")
            return true
        }
        let urls=(pb.readObjects(forClasses:[NSURL.self],options:nil) as? [URL] ?? []).filter { $0.isFileURL }
        if !urls.isEmpty { addDroppedItems(urls.map { $0.absoluteString },at:queueSearch.stringValue.isEmpty ? row : queue.count); return true }
        if let text=pb.string(forType:.string) {
            let links=text.components(separatedBy:.newlines).filter { !$0.trimmingCharacters(in:.whitespaces).isEmpty }
            addDroppedItems(links,at:queueSearch.stringValue.isEmpty ? row : queue.count)
            return true
        }
        return false
    }
    func numberOfRows(in tableView:NSTableView)->Int { tableView === quickTable ? quickSlots.count : filteredRows.count }
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
        if tableView === quickTable {
            guard quickSlots.indices.contains(row) else{return nil}
            let field=NSTextField(labelWithString:"Ô \(row+1): "+(quickSlots[row]?.title ?? "(trống)"))
            field.font=NSFont.systemFont(ofSize:11);field.lineBreakMode = .byTruncatingTail
            return field
        }
        guard filteredRows.indices.contains(row) else{return nil}
        let song=queue[filteredRows[row]]
        let cell=NSView()
        let thumb=NSImageView();thumb.translatesAutoresizingMaskIntoConstraints=false
        thumb.imageScaling = .scaleProportionallyUpOrDown
        if let id=videoId(song.url) {thumb.image=thumbnails[id];loadThumbnail(for:song.url)}
        else {thumb.image=NSWorkspace.shared.icon(forFile:URL(string:song.url)?.path ?? "")}
        cell.addSubview(thumb)
        let title=NSTextField(labelWithString:"\(filteredRows[row]+1). "+song.title)
        title.translatesAutoresizingMaskIntoConstraints=false;title.font=NSFont.systemFont(ofSize:11,weight:.medium);title.maximumNumberOfLines=3;title.lineBreakMode = .byTruncatingTail
        cell.addSubview(title)
        NSLayoutConstraint.activate([thumb.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:3),thumb.centerYAnchor.constraint(equalTo:cell.centerYAnchor),thumb.widthAnchor.constraint(equalToConstant:64),thumb.heightAnchor.constraint(equalToConstant:48),title.leadingAnchor.constraint(equalTo:thumb.trailingAnchor,constant:5),title.trailingAnchor.constraint(equalTo:cell.trailingAnchor,constant:-3),title.centerYAnchor.constraint(equalTo:cell.centerYAnchor)])
        return cell
    }
    // 2.6: queue persistence and filtered view; never auto-play on restore.
    func selectedQueueIndex() -> Int? { let r=queueTable.selectedRow; return filteredRows.indices.contains(r) ? filteredRows[r] : nil }
    func refreshQueue() {
        if queueRevisionContents != queue {queueRevisionContents=queue;queueRevision=UUID().uuidString;failedQueueIDs.formIntersection(Set(queue.map{$0.id}))}
        let q=queueSearch?.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() ?? ""
        filteredRows=queue.indices.filter { q.isEmpty || queue[$0].title.lowercased().contains(q) || queue[$0].url.lowercased().contains(q) }
        queueTable?.reloadData()
        tv?.refreshDockSources()
        saveQueue()
    }
    @objc func searchQueue() { refreshQueue() }
    @objc func saveQueue() {
        if let data=try? JSONEncoder().encode(queue) { UserDefaults.standard.set(data,forKey:"YTMSPQueue26") };saveStageSession()
    }
    func restoreQueue() {
        if let data=UserDefaults.standard.data(forKey:"YTMSPQueue26"),let songs=try? JSONDecoder().decode([Song].self,from:data) {
            queue=normalizedQueue(songs)
            show("Đã khôi phục \(queue.count) bài; không tự phát")
        } else if let backup=try? readStageSession(stageSessionFile) {queue=normalizedQueue(backup.queue)}
    }
    @objc func stageSelected() {
        guard let i=selectedQueueIndex() else { show("Hãy chọn một bài trong danh sách"); return }
        pendingSong=queue[i]
        if previewModeIndex==2 {previewMode?.selectItem(at:1);changePreviewMode()}
        preview.stringValue="CHỜ ĐƯA LÊN TV: \(queue[i].title)"
        renderStagedPreview()
        show("Đã chuẩn bị; TV vẫn phát bài hiện tại")
    }
    func renderStagedPreview() {
        guard previewModeIndex != 2, let song = pendingSong else { return }
        staticPreview(song,label:"ĐÃ CHUẨN BỊ — CHƯA PHÁT LÊN TV")
    }
    @objc func commitStaged() {
        guard let song=pendingSong else { show("Chưa chọn bài xem trước"); return }
        if let i=queue.firstIndex(where:{$0.id==song.id}) { _=playQueued(i) }
        else { pendingSong=nil;show("Bài đã được bỏ khỏi hàng chờ");if let current=current {updatePreview(current)} }
    }
    func fade(to target:Double,duration:Double=2.5,completion:(()->Void)?=nil) {
        fadeTimer?.invalidate()
        let start=stageAudio.fadeGain,end=StageAudio.unit(target)
        let steps=25;var tick=0
        let timer=Timer(timeInterval:max(0.05,duration/Double(steps)),repeats:true){ [weak self] timer in
            guard let self=self else{timer.invalidate();return}
            tick+=1;self.stageAudio.fadeGain=StageAudio.unit(start+(end-start)*Double(tick)/Double(steps))
            self.applyStageVolume()
            if tick>=steps {timer.invalidate();self.fadeTimer=nil;completion?()}
        }
        fadeTimer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    @objc func fadeOut() {cancelSmoothTransition();fade(to:0)}
    @objc func fadeIn() {cancelSmoothTransition();fade(to:1)}
    @objc func toggleDuck() {
        duckTimer?.invalidate();ducked.toggle()
        let start=stageAudio.duckGain,target=ducked ? stageAudio.duckTarget:1.0
        var tick=0
        let timer=Timer(timeInterval:0.04,repeats:true){ [weak self] timer in
            guard let self=self else{timer.invalidate();return}
            tick+=1;self.stageAudio.duckGain=StageAudio.unit(start+(target-start)*Double(tick)/15.0);self.applyStageVolume()
            if tick>=15 {timer.invalidate();self.duckTimer=nil}
        }
        duckTimer=timer;RunLoop.main.add(timer,forMode:.common)
        show(ducked ? "MC: đang giảm âm lượng nhạc":"MC: khôi phục âm lượng đã đặt")
    }
    @objc func preflight() {
        let hasTV=NSScreen.screens.count>1
        let effects=effectPaths.filter { FileManager.default.fileExists(atPath:$0.value) }.count
        let missingFiles=queue.filter { song in
            guard let u=URL(string:song.url),u.isFileURL else { return false }
            return !FileManager.default.fileExists(atPath:u.path)
        }.count
        let missingQuick=quickSlots.compactMap{$0}.filter{validatedSong($0,checkFile:true)==nil}.count
        let report="Màn hình: \(NSScreen.screens.count) (\(hasTV ? "có màn hình phụ" : "chưa thấy màn hình phụ"))\nHiệu ứng có file: \(effects)/\(names.count)\nFile nhạc/video bị thiếu: \(missingFiles)\nÔ nhanh thiếu file: \(missingQuick)\nRemote: \(remoteReady ? "Đã bật":"Chưa bật")\nChống ngủ LED: \(keepAwake ? "Bật":"Tắt")\nDanh sách: \(queue.count) bài\n\nChú ý: chưa xác minh được âm thanh HDMI và kết nối YouTube bằng kiểm tra này. Hãy thử phát thực tế trước sự kiện."
        let alert=NSAlert(); alert.messageText="KIỂM TRA TRƯỚC SỰ KIỆN"; alert.informativeText=report; alert.addButton(withTitle:"ĐÓNG"); alert.runModal()
    }
    @objc func checkConnection() {
        // Passive connectivity indicator: do not change TV content or replay automatically.
        guard let url=URL(string:"https://www.youtube.com/generate_204") else { return }
        var request=URLRequest(url:url); request.timeoutInterval=5
        URLSession.shared.dataTask(with:request) { [weak self] _,response,error in
            let online=(error == nil && (response as? HTTPURLResponse).map { (200...399).contains($0.statusCode) } == true)
            DispatchQueue.main.async {
                guard let self=self else { return }
                if !online && !self.networkWasOffline { self.networkWasOffline=true; self.show("Mất kết nối YouTube; giữ nguyên danh sách và nội dung TV") }
                else if online && self.networkWasOffline { self.networkWasOffline=false; self.show("Mạng đã kết nối lại; sẵn sàng phát khi bạn chọn") }
            }
        }.resume()
    }
    func windowDidChangeScreen(_ notification:Notification) {
        if let changed=notification.object as? NSWindow,changed === window,let output=tv,!screenDetached,let active=stageScreenID,let screen=NSScreen.screens.first(where:{stableScreenID($0)==active}) {configureStagePresentation(output,on:screen)}
    }
    func windowWillClose(_ notification:Notification) {
        if let closing = notification.object as? NSWindow, closing === window {
            remotePanel?.orderOut(nil);layoutPanel?.orderOut(nil)
            NSApp.terminate(nil)
        }
    }
    func applicationWillTerminate(_ notification:Notification) {
        remoteServer?.stop();stopEffectPlayback(restore:false);tv?.close();tv=nil
        if window != nil {saveQueue();saveStageSession()}
        disableStageMonitoring();duckTimer?.invalidate();sessionTimer?.invalidate();updateAwakeActivity(forceEnd:true)
        stopVoiceSearch(); progressTimer?.invalidate(); browserMuteTimer?.invalidate(); fadeTimer?.invalidate(); connectionTimer?.invalidate()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
}
if CommandLine.arguments.contains("--remote-self-test") {
    let ok = RemoteSelfTest.run() && StageDefaults.normalizedSlots([]).count == 10 && StageDefaults.names.count == 16 && StageVisibility.selfTest() && RemoteQR.selfTest() && StabilitySelfTest.run()
    print(ok ? "Remote self-test OK" : "Remote self-test FAILED")
    exit(ok ? 0 : 1)
}
let app=NSApplication.shared
let delegate=MainController()
app.delegate=delegate
app.run()
