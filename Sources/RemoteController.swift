import AppKit
import CoreImage
import CryptoKit

extension MainController {
    @objc func showRemoteSettings() {
        if remotePanel == nil {
            let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:530,height:620),
                                styleMask:[.titled,.closable],backing:.buffered,defer:false)
            panel.title = "QR kết nối Android / iPhone"
            panel.appearance = NSAppearance(named:.aqua)
            panel.isReleasedWhenClosed = false
            panel.center()
            remotePanel = panel
        }
        refreshRemotePanel()
        remotePanel?.makeKeyAndOrderFront(nil)
        // A click on the dedicated QR control is explicit intent to open LAN Remote.
        // The listener still starts only on an eligible local IPv4 address.
        if remoteServer == nil,let selected=remoteIPSelector,remoteAddresses.indices.contains(selected.indexOfSelectedItem) {
            startRemoteFromPanel()
        }
    }
    func refreshRemotePanel() {
        guard let panel = remotePanel else { return }
        let body = NSView(frame:NSRect(x:0,y:0,width:530,height:620))
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .centerX
        stack.spacing = 10; stack.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo:body.topAnchor,constant:18),
            stack.leadingAnchor.constraint(equalTo:body.leadingAnchor,constant:20),
            stack.trailingAnchor.constraint(equalTo:body.trailingAnchor,constant:-20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo:body.bottomAnchor,constant:-12)
        ])
        func title(_ string:String, size:CGFloat = 13, color:NSColor = .labelColor) -> NSTextField {
            let t = NSTextField(wrappingLabelWithString:string)
            t.font = NSFont.systemFont(ofSize:size,weight:size>=17 ? .semibold : .regular)
            t.textColor = color; t.alignment = .center
            t.preferredMaxLayoutWidth = 470
            return t
        }
        func action(_ string:String,_ sel:Selector) -> NSButton {
            let b=NSButton(title:string,target:self,action:sel); b.bezelStyle = .rounded; return b
        }
        stack.addArrangedSubview(title("QUÉT QR ĐỂ ĐIỀU KHIỂN",size:20))
        stack.addArrangedSubview(title(remoteStatusText,color:remoteReady ? .systemGreen : .secondaryLabelColor))
        if let server = remoteServer, let credentials = remoteCredentials {
            stack.addArrangedSubview(title(server.baseURL,size:16))
            let pin = title("PIN: " + credentials.pin,size:20)
            pin.isSelectable = true; stack.addArrangedSubview(pin)
            if remoteReady {
                if let cg=RemoteQR.image(server.baseURL + "/?pair=" + credentials.token) {
                    let image=NSImage(cgImage:cg,size:NSSize(width:CGFloat(cg.width),height:CGFloat(cg.height)))
                    let qr=NSImageView(image:image);qr.imageScaling = .scaleNone;qr.imageAlignment = .alignCenter
                    qr.wantsLayer=true;qr.layer?.backgroundColor=NSColor.white.cgColor
                    qr.widthAnchor.constraint(equalToConstant:242).isActive=true
                    qr.heightAnchor.constraint(equalToConstant:242).isActive=true
                    stack.addArrangedSubview(qr)
                    stack.addArrangedSubview(title("Dùng Camera trên điện thoại quét mã này.",size:13))
                } else {
                    stack.addArrangedSubview(title("Không tạo được ảnh QR. Mở địa chỉ trên và nhập PIN hoặc sao chép link ghép đôi.",color:.systemRed))
                }
            } else {
                stack.addArrangedSubview(title("Đang chờ máy chủ sẵn sàng. QR sẽ hiện tại đây khi Remote mở thành công.",color:.secondaryLabelColor))
            }
            let row=NSStackView(); row.spacing=8; row.distribution = .fillEqually
            let copy = action("SAO CHÉP LINK GHÉP ĐÔI",#selector(copyRemoteLink)); copy.isEnabled=remoteReady; row.addArrangedSubview(copy)
            row.addArrangedSubview(action("ĐỔI PIN / QR",#selector(resetRemotePairing)))
            row.addArrangedSubview(action("TẮT / ĐỔI IP",#selector(stopRemoteFromPanel)))
            stack.addArrangedSubview(row)
            stack.addArrangedSubview(title("Quét QR bằng Camera hoặc mở địa chỉ trên Safari/Chrome rồi nhập PIN. Giữ kín liên kết ghép đôi."))
        } else {
            remoteAddresses = RemoteAddress.interfaces()
            let popup=NSPopUpButton(frame:NSRect(x:0,y:0,width:320,height:28),pullsDown:false)
            popup.addItems(withTitles:remoteAddresses.map { "\($0.name)   \($0.ip)" })
            if let selected=remoteAddresses.firstIndex(where:{ $0.ip == UserDefaults.standard.string(forKey:"ytms.remote.ip") }) {
                popup.selectItem(at:selected)
            }
            popup.widthAnchor.constraint(equalToConstant:305).isActive=true
            remoteIPSelector=popup; stack.addArrangedSubview(popup)
            let start=action("BẬT KẾT NỐI ĐIỆN THOẠI",#selector(startRemoteFromPanel)); start.isEnabled = !remoteAddresses.isEmpty
            stack.addArrangedSubview(start)
            stack.addArrangedSubview(action("↻ Làm mới IP Wi-Fi",#selector(refreshRemoteIPs)))
            stack.addArrangedSubview(action("Đặt lại PIN/QR đã lưu",#selector(resetRemotePairing)))
            if remoteAddresses.isEmpty {
                stack.addArrangedSubview(title("Chưa tìm được IPv4 Wi-Fi/Ethernet nội bộ. Kết nối Mac với cùng mạng Wi-Fi của điện thoại rồi thử lại."))
            }
        }
        let auto=NSButton(checkboxWithTitle:"Tự bật Remote khi mở chương trình",target:self,action:#selector(changeRemoteAutostart(_:)))
        auto.state=UserDefaults.standard.bool(forKey:"ytms.remote.auto") ? .on : .off
        stack.addArrangedSubview(auto)
        stack.addArrangedSubview(title("Chỉ dùng mạng Wi-Fi tin cậy. HTTP nội bộ chưa mã hóa; không mở cổng 8765 ra Internet.",color:.secondaryLabelColor))
        panel.contentView=body
    }
    @objc func refreshRemoteIPs() {
        remoteStatusText="Chọn địa chỉ mạng Wi-Fi / Ethernet của Mac"
        refreshRemotePanel()
    }
    @objc func startRemoteFromPanel() {
        guard let selector=remoteIPSelector, remoteAddresses.indices.contains(selector.indexOfSelectedItem) else { return }
        startRemote(address:remoteAddresses[selector.indexOfSelectedItem].ip,showPanel:true)
    }
    func startRemote(address:String,showPanel:Bool) {
        guard remoteServer == nil else { if showPanel { showRemoteSettings() }; return }
        do {
            let credentials=try RemoteCredentials.load()
            let session=UUID()
            remoteSessionID=session
            let server=try RemoteServer(address:address,credentials:credentials) { [weak self] command,value,expected in
                guard let self=self,self.remoteSessionID==session,self.remoteServer != nil,self.remoteReady else {
                    return ["error":"Remote đã tắt hoặc chưa sẵn sàng"]
                }
                return self.remoteCommand(command,value,expected)
            }
            remoteCredentials=credentials; remoteServer=server; remoteReady=false
            remoteStatusText="Đang mở kết nối trên \(address):8765…"
            UserDefaults.standard.set(address,forKey:"ytms.remote.ip")
            if showPanel { refreshRemotePanel() }
            server.start { [weak self] text,ready,terminal in
                guard let self=self,self.remoteSessionID==session else { return }
                self.remoteReady=ready; self.remoteStatusText=text; self.show(text)
                self.remoteButton?.title=ready ? "📱 QR: ĐANG BẬT" : "📱 QR ĐIỆN THOẠI"
                if terminal {
                    self.remoteServer?.stop(); self.remoteServer=nil
                    self.remoteSessionID=UUID()
                }
                self.refreshRemotePanel()
            }
        } catch {
            remoteStatusText="Lỗi Remote: " + error.localizedDescription
            show(remoteStatusText); refreshRemotePanel()
        }
    }
    @objc func copyRemoteLink() {
        guard remoteReady,let server=remoteServer,let credentials=remoteCredentials else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(server.baseURL + "/?pair=" + credentials.token,forType:.string)
        remoteStatusText="Đã sao chép link riêng — không chia sẻ công khai"
        refreshRemotePanel()
    }
    @objc func resetRemotePairing() {
        do {
            let credentials=RemoteCredentials.fresh(); try credentials.save()
            remoteCredentials=credentials; remoteServer?.replaceCredentials(credentials)
            remoteStatusText="Đã đổi PIN/QR; mọi token cũ bị thu hồi."
            show(remoteStatusText); refreshRemotePanel()
        } catch {
            remoteStatusText="Lỗi lưu PIN: " + error.localizedDescription
            show(remoteStatusText); refreshRemotePanel()
        }
    }
    @objc func stopRemoteFromPanel() {
        remoteSessionID=UUID(); remoteServer?.stop(); remoteServer=nil; remoteReady=false
        UserDefaults.standard.set(false,forKey:"ytms.remote.auto")
        remoteButton?.title="📱 QR ĐIỆN THOẠI"
        remoteStatusText="Remote đã tắt"; show(remoteStatusText); refreshRemotePanel()
    }
    @objc func changeRemoteAutostart(_ sender:NSButton) {
        UserDefaults.standard.set(sender.state == .on,forKey:"ytms.remote.auto")
    }
    private func remoteSongID(_ song:Song)->String {song.id.uuidString}
    private func remoteStatus(_ message:String="",knownQueue:String="")->[String:Any] {
        var info:[String:Any]=["queueCount":queue.count,"queueRevision":queueRevision,"title":current?.title ?? "",
            "songID":current != nil ? currentPlaybackID.uuidString:"",
            "position":progressTime.isFinite ? progressTime:0,"duration":progressDuration.isFinite ? progressDuration:0,
            "volume":musicSlider.doubleValue,"effectiveVolume":Int((stageAudio.effective*100).rounded()),"muted":isMusicMuted,
            "effectVolume":effectSlider.doubleValue,"effects":names,"stageState":playbackState.rawValue,
            "stageLabel":playbackState.label,"stageError":playbackState == .failed ? lastPlaybackError:"",
            "led":tv != nil && !screenDetached,"autoNext":autoNext,"ducked":ducked,
            "fxPlaying":!activeEffects.isEmpty,"fxCount":activeEffects.count,"fxAutoDuck":autoDuckEffects,"fxDucking":stageAudio.fxGain<1,"message":message]
        if knownQueue != queueRevision {
            info["queue"]=queue.prefix(1000).map {song -> [String:Any] in
                var result:[String:Any]=["title":String(song.title.prefix(180)),"id":remoteSongID(song)]
                if let id=videoId(song.url) {result["thumb"]="https://i.ytimg.com/vi/\(id)/mqdefault.jpg"}
                return result
            }
        }
        info["quickSlots"]=quickSlots.enumerated().map { index,song -> [String:Any] in
            ["slot":index,"title":song?.title ?? "(trống)","id":song.map{remoteSongID($0)} ?? ""]
        }
        return info
    }
    private func remoteCommand(_ command:String,_ value:String,_ expected:String)->[String:Any] {
        var message="Đã gửi lệnh"
        func unavailable()->[String:Any] { ["error":"Hãy bật LED OUT và chọn bài trên Mac trước."] }
        switch command {
        case "status": return remoteStatus(knownQueue:expected)
        case "shareAdd":
            guard let url=URL(string:value),url.scheme?.lowercased()=="https",videoId(value) != nil else { return ["error":"Chỉ thêm video YouTube HTTPS hợp lệ"] }
            guard queue.count < 1000 else { return ["error":"Danh sách đã đạt giới hạn 1000 bài"] }
            message=addUniqueYouTube(value,title:expected)
        case "searchMac":
            let query=value.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !query.isEmpty,query.count<=200 else { return ["error":"Tên bài hát không hợp lệ"] }
            urlField.stringValue=query; searchYouTube(); message="Đang tìm trên Mac"
        case "queuePlay","queueRemove","queueUp","queueDown":
            guard let i=Int(value),queue.indices.contains(i),i<1000,
                  remoteSongID(queue[i])==expected else { return ["error":"Danh sách đã thay đổi. Hãy cập nhật rồi thử lại."] }
            if command=="queuePlay" {
                guard playQueued(i) else { return ["error":"Không mở được bài hoặc màn hình LED"] }
                message="Đã yêu cầu phát — chờ trình phát xác nhận"
            } else if command=="queueRemove" {
                if pendingSong?.id==queue[i].id {pendingSong=nil}
                failedQueueIDs.remove(queue[i].id);queue.remove(at:i);refreshQueue();message="Đã bỏ bài khỏi danh sách chờ"
            } else {
                let target=i+(command=="queueUp" ? -1:1)
                guard queue.indices.contains(target) else{return ["error":"Bài đã ở đầu hoặc cuối danh sách"]}
                queue.swapAt(i,target);refreshQueue();message="Đã đổi thứ tự"
            }
        case "quickPlay":
            guard let i=Int(value),quickSlots.indices.contains(i),let song=quickSlots[i],remoteSongID(song)==expected else{return ["error":"Ô nhanh trống hoặc đã thay đổi"]}
            guard play(song) else{return ["error":"Không mở được ô nhanh"]}
            message="Đã yêu cầu phát ô nhanh"
        case "retry":
            guard current != nil,!screenDetached else{return unavailable()};guard retryPlayback() else{return ["error":"Không thể thử lại bài"]};message="Đã yêu cầu thử lại"
        case "offlineFallback": guard startOfflineFallback() else{return ["error":"Không có file offline sẵn sàng"]};message="Đã yêu cầu phát nhạc offline"
        case "fadeIn": fadeIn()
        case "fadeOut": fadeOut()
        case "duck": toggleDuck()
        case "autoNext": toggleAutoNext()
        case "next":
            guard !queue.isEmpty else { return ["error":"Danh sách chờ đang trống"] }
            guard nextSong() else { return ["error":"Không có bài sẵn sàng hoặc chưa mở được LED"] }
            message="Đã yêu cầu chuyển bài"
        case "play": guard tv != nil,current != nil,!screenDetached else { return unavailable() }; playTV()
        case "pause": guard tv != nil,current != nil else { return unavailable() }; pauseTV()
        case "stop": guard tv != nil,current != nil else { return unavailable() }; stopTV()
        case "back": guard tv != nil,current != nil else { return unavailable() }; back10()
        case "forward": guard tv != nil,current != nil else { return unavailable() }; forward10()
        case "seek":
            guard tv != nil,current != nil,!screenDetached,playbackState != .failed else { return unavailable() }
            guard current != nil,currentPlaybackID.uuidString==expected else {return ["error":"Bài đang phát đã thay đổi. Hãy kiểm tra thời gian rồi tua lại."]}
            guard let fraction=Double(value),fraction.isFinite,(0...1).contains(fraction),progressDuration>0 else { return ["error":"Chưa có thời lượng hợp lệ"] }
            tv?.jump(to:progressDuration*fraction)
        case "setVolume":
            guard let amount=Double(value),amount.isFinite,(0...100).contains(amount) else { return ["error":"Âm lượng không hợp lệ"] }
            musicSlider.doubleValue=amount; changeVolume()
        case "mute": mute()
        case "unmute": unmute()
        case "effectVolume":
            guard let amount=Double(value),amount.isFinite,(0...100).contains(amount) else { return ["error":"Âm lượng hiệu ứng không hợp lệ"] }
            effectSlider.doubleValue=amount; effectVolume()
        case "effectPlay":
            guard let index=Int(value),names.indices.contains(index),expected==names[index] else { return ["error":"Không tìm thấy hiệu ứng"] }
            guard let path=effectPaths[names[index]],FileManager.default.fileExists(atPath:path) else { return ["error":"Thiếu file hiệu ứng"] }
            effectSelector.selectItem(at:index);guard playEffectNamed(names[index]) else{return ["error":"Không phát được hiệu ứng"]}; message="Đã phát hiệu ứng"
        case "effectStop": stopEffect();message="Đã dừng hiệu ứng — âm lượng nhạc đã được cập nhật lại"
        default: return ["error":"Lệnh không được hỗ trợ trong bản Mac 3.3.2"]
        }
        show(message)
        return remoteStatus(message)
    }
}
