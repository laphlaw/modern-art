import Foundation

struct LyricLine: Equatable {
    let at: Double
    let text: String
}

struct LyricSheet {
    let lines: [LyricLine]
    init(_ source: String) {
        let tag = try! NSRegularExpression(pattern: #"\[(\d+):(\d{1,2}(?:[.:]\d+)?)\]"#)
        let shift = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\]"#)
        let body = source as NSString
        let offset = shift.firstMatch(in:source,range:NSRange(location:0,length:body.length))
            .flatMap { Double(body.substring(with:$0.range(at:1))) } ?? 0
        var timed: [LyricLine] = []
        for row in source.components(separatedBy:.newlines) {
            let line = row as NSString
            let matches = tag.matches(in:row,range:NSRange(location:0,length:line.length))
            guard let last = matches.last else {continue}
            let words = line.substring(from:NSMaxRange(last.range))
                .replacingOccurrences(of:#"<\d+:\d+(?:\.\d+)?>"#,with:"",options:.regularExpression)
                .trimmingCharacters(in:.whitespacesAndNewlines)
            for m in matches {
                guard let min = Double(line.substring(with:m.range(at:1))),
                      let sec = Double(line.substring(with:m.range(at:2)).replacingOccurrences(of:":",with:".")),
                      sec < 60 else {continue}
                timed.append(LyricLine(at:min*60+sec-offset/1000,text:words))
            }
        }
        lines = timed.sorted { $0.at < $1.at }
    }

    func queue(_ time: Double) -> [String] {
        var lo=0, hi=lines.count
        while lo < hi {
            let mid=(lo+hi)/2
            if lines[mid].at <= time {lo=mid+1} else {hi=mid}
        }
        guard lo > 0 else {return []}
        let line=lines[lo-1]
        guard !line.text.isEmpty, time-line.at < 16 else {return []}
        var rows=[line.text]
        for i in lo..<lines.count {
            let next=lines[i]
            // Leave instrumental breaks clear and skip superseded timestamps.
            if next.at-lines[i-1].at >= 16 {break}
            if i+1 < lines.count && next.at==lines[i+1].at {continue}
            if next.text.isEmpty {break}
            rows.append(next.text)
            if rows.count==4 {break}
        }
        return rows
    }
}

struct LyricTrack: Equatable {
    let title,artist,album:String
    let duration:Double
    static func clean(_ s:String)->String {
        s.replacingOccurrences(of:#"(?i)\s*(?:\(|\[| - )[^\[\]()]*?(?:remaster(?:ed)?|official (?:music )?(?:video|audio)|lyrics? video)[^\[\]()]*(?:\)|\]|$)"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func key(_ text:String)->String {
        clean(text).folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .components(separatedBy:CharacterSet.alphanumerics.inverted).joined()
    }
    func request(cleaned:Bool)->URLRequest? {
        let song = cleaned ? Self.clean(title):title
        guard !song.isEmpty,!artist.isEmpty else {return nil}
        var url=URLComponents(string:"https://lrclib.net/api/search")!
        url.queryItems=[URLQueryItem(name:"track_name",value:song),URLQueryItem(name:"artist_name",value:artist)]
        url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let endpoint=url.url else {return nil}
        var request=URLRequest(url:endpoint,timeoutInterval:10)
        request.setValue("ModernArt/1.0 (macOS personal visualizer)",forHTTPHeaderField:"User-Agent")
        return request
    }
    func best(_ results:[LRCHit])->LRCHit? {
        let titleKey=Self.key(title), artistKey=Self.key(artist)
        guard !titleKey.isEmpty,!artistKey.isEmpty else {return nil}
        var best: LRCHit?, score = -Double.infinity
        for hit in results {
            guard Self.key(hit.trackName)==titleKey, Self.key(hit.artistName)==artistKey else {continue}
            let delta=duration>0 && hit.duration>0 ? abs(hit.duration-duration):0
            guard delta <= 4 else {continue}
            var value = -delta
            if !album.isEmpty && Self.key(hit.albumName ?? "")==Self.key(album) {value+=2}
            if hit.trackName.lowercased()==title.lowercased(){value+=1}
            if !(hit.syncedLyrics ?? "").isEmpty {value+=10}
            if value>score {best=hit;score=value}
        }
        return best
    }
}

struct LRCHit: Decodable {
    let trackName,artistName:String
    let albumName:String?
    let duration:Double
    let instrumental:Bool?
    let syncedLyrics:String?
}

private func seconds(_ info:[String:Any], _ key:String)->Double? {
    if let micros=info[key+"Micros"] as? NSNumber {return micros.doubleValue/1_000_000}
    return (info[key] as? NSNumber)?.doubleValue
}

struct LyricClock {
    var position:Double=0, anchor:Double=0, speed:Double=0
    var ready=false
    func time(_ now:Double)->Double {position+max(0,now-anchor)*speed}
    mutating func sync(_ info:[String:Any], now:Double, wall:Double){
        let playing=info["playing"] as? Bool ?? true
        let rate=(info["playbackRate"] as? NSNumber)?.doubleValue ?? 1
        let nextSpeed=playing ? (rate>0 ? rate:1):0
        var estimate=(info["elapsedTimeNow"] as? NSNumber)?.doubleValue
        if estimate==nil, let elapsed=seconds(info,"elapsedTime") {
            var delay:Double=0
            if let stamp=seconds(info,"timestampEpoch") {
                delay=max(0,wall-stamp)
            }
            estimate=elapsed+delay*nextSpeed
        }
        let predicted=time(now)
        if let estimate,estimate.isFinite,estimate>=0 {
            if !ready || abs(estimate-predicted)>0.16 || speed != nextSpeed {position=estimate}
            else {position=predicted}
            ready=true
        } else {position=predicted}
        anchor=now
        speed=nextSpeed
    }
}

// All state changes run on the main queue. Never persist lyrics or playback metadata.
final class Lyrics {
    private let session:URLSession
    init(session:URLSession=URLSession(configuration:.ephemeral)) {self.session=session}
    private var pending:DispatchWorkItem?
    private var task:URLSessionDataTask?
    private var generation=0
    private var track:LyricTrack?
    private var sheet:LyricSheet?
    private var clock=LyricClock()
    // The transport runs even when lyric lookup is disabled or unavailable.
    var playback: (position:Float,duration:Float)? {
        guard clock.ready,let track,!track.title.isEmpty,track.duration.isFinite,track.duration>0 else {return nil}
        let elapsed=clock.time(ProcessInfo.processInfo.systemUptime)
        return (Float(min(track.duration,max(0,elapsed))),Float(track.duration))
    }
    private var lastRows=[String]()
    var onRows:(([String])->Void)?
    var onState:((String)->Void)?
    var enabled = !UserDefaults.standard.bool(forKey:"LyricsDisabled")
    private var status="" {
        didSet {onState?(status)}
    }
    func toggle() {
        enabled.toggle()
        UserDefaults.standard.set(!enabled,forKey:"LyricsDisabled")
        reset()
    }
    private func show(_ rows:[String]){
        guard lastRows != rows else {return}
        lastRows=rows; onRows?(rows)
    }
    func tick(){
        guard let sheet,enabled else {return}
        let state=clock.ready ? "Lyrics on":"No timing"
        if state != status {status=state}
        guard clock.ready else {return}
        let time=clock.time(ProcessInfo.processInfo.systemUptime)
        show((track?.duration ?? 0)>0 && time >= (track?.duration ?? 0) ? [] : sheet.queue(time))
    }
    func update(_ info:[String:Any]){
        let title=info["title"] as? String ?? ""
        let artist=info["artist"] as? String ?? ""
        let duration=seconds(info,"duration") ?? 0
        let album=info["album"] as? String ?? ""
        let song=LyricTrack(title:title,artist:artist,album:album,duration:duration)
        let changed=track?.title != title || track?.artist != artist || track?.album != album ||
            (duration>0 && ((track?.duration ?? 0)==0 || abs((track?.duration ?? 0)-duration)>1))
        if changed {
            track=song
            clock=LyricClock()
            reset()
        }
        clock.sync(info,now:ProcessInfo.processInfo.systemUptime,wall:Date().timeIntervalSince1970)
        tick()
    }
    private func reset() {
        generation+=1
        pending?.cancel(); task?.cancel()
        sheet=nil; show([])
        guard enabled else {status="Lyrics off";return}
        guard let track,!track.title.isEmpty,!track.artist.isEmpty else {status="Lyrics on";return}
        status="Finding lyrics…"
        schedule(track,cleaned:false,retry:false,delay:0.45)
    }
    private func schedule(_ song:LyricTrack,cleaned:Bool,retry:Bool,delay:Double) {
        let token=generation
        let job=DispatchWorkItem { [weak self] in
            guard let self,self.generation==token,let request=song.request(cleaned:cleaned) else {return}
            let task=self.session.dataTask(with:request) { [weak self] data,response,error in
                let code=(response as? HTTPURLResponse)?.statusCode ?? 0
                let hits=data.flatMap { try? JSONDecoder().decode([LRCHit].self,from:$0) }
                let match=hits.flatMap {song.best($0)}
                let parsed=match?.syncedLyrics.map(LyricSheet.init)
                DispatchQueue.main.async { [weak self] in
                    guard let self,self.generation==token else {return}
                    if code==429 {
                        self.status="Lyrics busy"
                        if !retry {self.schedule(song,cleaned:cleaned,retry:true,delay:60)}
                    } else if error != nil || code != 200 || hits==nil {
                        self.status="Lyrics offline"
                        if !retry {self.schedule(song,cleaned:cleaned,retry:true,delay:12)}
                    } else if let parsed,parsed.lines.contains(where:{!$0.text.isEmpty}) {
                        self.sheet=parsed
                        self.tick()
                    } else if !cleaned && LyricTrack.clean(song.title) != song.title {
                        self.schedule(song,cleaned:true,retry:false,delay:0.45)
                    } else { self.status=match?.instrumental==true ? "Instrumental":"No synced lyrics" }
                }
            }
            self.task=task; task.resume()
        }
        pending=job
        DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
    }
}
