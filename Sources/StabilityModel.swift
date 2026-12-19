import Foundation

// UUID survives renames and reordering; older V2.x/V3.x JSON remains readable.
struct Song: Codable, Equatable {
    var id:UUID
    var title:String
    var url:String
    init(id:UUID=UUID(),title:String,url:String) {self.id=id;self.title=title;self.url=url}
    enum CodingKeys:String,CodingKey {case id,title,url}
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        id=(try? c.decode(UUID.self,forKey:.id)) ?? UUID()
        title=try c.decode(String.self,forKey:.title)
        url=try c.decode(String.self,forKey:.url)
    }
}
enum StagePlaybackState:String,Codable {
    case idle, loading, buffering, playing, paused, stopped, ended, failed
    var label:String {
        switch self {
        case .idle:return "Chưa phát"
        case .loading:return "Đang tải"
        case .buffering:return "Đang chờ dữ liệu"
        case .playing:return "Đang phát"
        case .paused:return "Tạm dừng"
        case .stopped:return "Đã dừng"
        case .ended:return "Đã hết bài"
        case .failed:return "Lỗi phát"
        }
    }
}
struct PlaybackAttempt {
    let generation:UUID
    let queueID:UUID?
    private(set) var confirmed=false
    init(generation:UUID,queueID:UUID?) {self.generation=generation;self.queueID=queueID}
    mutating func confirm(_ incoming:UUID)->UUID? {
        guard incoming==generation,!confirmed else{return nil}
        confirmed=true;return queueID
    }
}
struct StageAudio {
    var master:Double=0.7
    var fadeGain:Double=1
    var duckGain:Double=1
    var muted=false
    // FX is an independent, temporary gain. Never modify master, Fade or MC to play a sound effect.
    var fxGain:Double=1
    mutating func setEffects(active:Int,autoDuck:Bool) {fxGain=autoDuck && active>0 ? 0.5:1}
    static func unit(_ n:Double)->Double {n.isFinite ? max(0,min(1,n)) : 0}
    var effective:Double {muted ? 0 : Self.unit(master)*Self.unit(fadeGain)*min(Self.unit(duckGain),Self.unit(fxGain))}
    var duckTarget:Double {master>0 ? min(1,0.15/master) : 1}
}
// Single screen or the screen shared with the operator gets the dock.
// Primary is the fallback only when the operator window has no screen.
enum StageDisplayMode {
    static func showsControls(count:Int,target:String,primary:String?,operatorScreen:String?)->Bool {
        if count<=1 {return true}
        guard let active=operatorScreen ?? primary else{return false}
        return target==active
    }
    static func dockHeight(collapsed:Bool)->Double {collapsed ? 40:200}
    static func reservedHeight(total:Double,requested:Double)->Double {max(0,min(total,requested))}
}
struct StageSession:Codable {
    var schema=1
    var savedAt:Date=Date()
    var queue:[Song]
    var quickSlots:[Song?]
    var current:Song?
    var position:Double
    var music:Double
    var effects:Double
    var muted:Bool
    var hidden:[String]
    var customEffects:[String:String]
}
enum StabilitySelfTest {
    static func run()->Bool {
        let data=Data("[{\"title\":\"A\",\"url\":\"https://youtu.be/dQw4w9WgXcQ\"}]".utf8)
        guard let old=try? JSONDecoder().decode([Song].self,from:data),let first=old.first else{return false}
        let generation=UUID();var a=PlaybackAttempt(generation:generation,queueID:first.id)
        guard a.confirm(UUID())==nil,!a.confirmed,a.confirm(generation)==first.id,a.confirm(generation)==nil else{return false}
        guard let encoded=try? JSONEncoder().encode(old),let read=try? JSONDecoder().decode([Song].self,from:encoded),read==old else{return false}
        var sound=StageAudio(master:0.4,fadeGain:1,duckGain:1,muted:true)
        guard sound.effective==0 else{return false}
        sound.muted=false;sound.fadeGain=0;guard sound.effective==0 else{return false}
        sound.fadeGain=1;guard abs(sound.effective-0.4)<0.00001 else{return false}
        sound.duckGain=sound.duckTarget;guard abs(sound.effective-0.15)<0.00001 else{return false}
        // Effects must not lower music by default, and releasing the last effect restores
        // exactly the current user gain (not a stale slider value or a hard-coded 100%).
        var fx=StageAudio(master:0.7)
        fx.setEffects(active:1,autoDuck:false);guard abs(fx.effective-0.7)<0.00001 else{return false}
        fx.setEffects(active:2,autoDuck:true);guard abs(fx.effective-0.35)<0.00001 else{return false}
        fx.setEffects(active:1,autoDuck:true);guard abs(fx.effective-0.35)<0.00001 else{return false}
        fx.master=0.6 // intentional operator change during effects
        fx.setEffects(active:0,autoDuck:true);guard abs(fx.effective-0.6)<0.00001 else{return false}
        fx.fadeGain=0.8;fx.duckGain=0.25
        fx.setEffects(active:1,autoDuck:true);guard abs(fx.effective-0.12)<0.00001 else{return false}
        fx.setEffects(active:0,autoDuck:true);guard abs(fx.effective-0.12)<0.00001 else{return false}
        fx.muted=true;fx.setEffects(active:1,autoDuck:true);fx.setEffects(active:0,autoDuck:true)
        guard fx.effective==0,fx.muted,fx.master==0.6,fx.fadeGain==0.8,fx.duckGain==0.25,fx.fxGain==1 else{return false}
        fx.muted=false;fx.fadeGain=1;fx.duckGain=1
        fx.setEffects(active:1,autoDuck:true);fx.setEffects(active:1,autoDuck:false)
        guard abs(fx.effective-0.6)<0.00001 else{return false}
        guard StageDisplayMode.showsControls(count:1,target:"a",primary:"a",operatorScreen:"a"),
              StageDisplayMode.showsControls(count:2,target:"a",primary:"a",operatorScreen:"a"),
              StageDisplayMode.showsControls(count:2,target:"b",primary:"a",operatorScreen:"b"),
              !StageDisplayMode.showsControls(count:2,target:"b",primary:"a",operatorScreen:"a"),
              !StageDisplayMode.showsControls(count:2,target:"a",primary:"a",operatorScreen:"b"),
              StageDisplayMode.showsControls(count:2,target:"a",primary:"a",operatorScreen:nil),
              StageDisplayMode.dockHeight(collapsed:false)==200,
              StageDisplayMode.dockHeight(collapsed:true)==40,
              StageDisplayMode.reservedHeight(total:80,requested:200)==80,
              StageDisplayMode.reservedHeight(total:768,requested:0)==0 else{return false}
        let snapshot=StageSession(queue:old,quickSlots:[first,nil],current:first,position:25,music:0.4,effects:0.6,muted:true,hidden:["fx"],customEffects:[:])
        guard let blob=try? JSONEncoder().encode(snapshot),
              let restored=try? JSONDecoder().decode(StageSession.self,from:blob),
              restored.schema==1,restored.queue==old,restored.quickSlots==snapshot.quickSlots,
              restored.current==first,restored.position==25,restored.muted,
              restored.hidden==["fx"] else{return false}
        return true
    }
}
