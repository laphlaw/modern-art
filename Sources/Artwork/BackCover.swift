import Foundation
import CryptoKit
import ImageIO
import CoreGraphics

struct CoverAlbum: Equatable {
    let artist:String
    let title:String
    init?(_ artist:String,_ album:String){
        self.artist=artist.trimmingCharacters(in:.whitespacesAndNewlines)
        title=LyricTrack.clean(album).replacingOccurrences(of:#"(?i)\s*[\[(](?:super )?(?:deluxe|expanded|anniversary|special)(?: edition| version)?[\])]$"#,with:"",options:.regularExpression)
        guard !LyricTrack.key(self.artist).isEmpty,!LyricTrack.key(title).isEmpty else {return nil}
    }
    var key:String {LyricTrack.key(artist)+"|"+LyricTrack.key(title)}
    var search:URL {
        func quote(_ s:String)->String {
            s.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"")
        }
        var url=URLComponents(string:"https://musicbrainz.org/ws/2/release/")!
        let query="release:\"\(quote(title))\" AND artist:\"\(quote(artist))\" AND format:CD"
        url.queryItems=[.init(name:"query",value:query),.init(name:"fmt",value:"json"),.init(name:"limit",value:"12")]
        url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return url.url!
    }
    func candidates(_ data:Data,kind:BackCover.Kind) throws -> [String] {
        let result=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        guard let releases=result?["releases"] as? [[String:Any]] else {throw URLError(.cannotParseResponse)}
        var ids=[String]()
        for release in releases {
            guard let id=release["id"] as? String,UUID(uuidString:id) != nil,
                  let name=release["title"] as? String,
                  let credits=release["artist-credit"] as? [[String:Any]],
                  release["status"] as? String != "Bootleg" else {continue}
            let names=credits.map { ($0["artist"] as? [String:Any])?["name"] as? String ?? "" }
            let credited=credits.map { ($0["name"] as? String ?? "")+($0["joinphrase"] as? String ?? "") }.joined()
            guard (names+[credited]).contains(where:{CoverAlbum($0,name)?.key==key}) else {continue}
            if let media=release["media"] as? [[String:Any]],!media.isEmpty,
               !media.contains(where:{($0["format"] as? String ?? "").contains("CD")}) {continue}
            let art=release["cover-art-archive"] as? [String:Any]
            guard kind == .disc || art?[kind.rawValue] as? Bool != false,!ids.contains(id) else {continue}
            if art?[kind.rawValue] as? Bool == true {ids.insert(id,at:0)} else {ids.append(id)}
        }
        return ids
    }
}

// Serial lookups keep MusicBrainz requests over a second apart, including
// after a skip. Only the current album may replace the texture on screen.
final class BackCover {
    enum Kind:String {case front,back,disc}
    private let kind:Kind
    private var disc:Bool {kind == .disc}
    // The three lookups share release metadata, but keep separate artwork caches.
    final class ReleaseSearch {
        var last:(key:String,data:Data,until:Date)?
        func cached(_ album:CoverAlbum)->Data? {
            guard let last,last.key==album.key,last.until>Date() else {return nil}
            return last.data
        }
    }
    private let search:ReleaseSearch
    private var prefetch:Task<Void,Never>?
    private(set) var discs=[URL]()
    private var index=0
    private let cache=NSCache<NSString,NSData>()
    enum Provider:String {case archive="Cover Art Archive", audio="TheAudioDB", discogs="Discogs", local="Local file"}
    private(set) var provider:Provider = .archive
    private(set) var releaseLink:URL?
    private var expires:Date?
    var needsRefresh:Bool {expires.map{$0<=Date()} ?? false}
    private enum ProviderError:Error {case unauthorized}
    private var token:String?
    func setDiscogsToken(_ value:String?) {
        token=value
        missing.removeAll()
        invalidate()
    }
    private func invalidate(){
        lookup?.cancel()
        prefetch?.cancel()
        current=nil
        releaseLink=nil
        expires=nil
        discs=[]
        state = .idle
    }
    func label(for album:CoverAlbum)->String {
        let progress=status(for:album)
        switch progress {
        case .loading,.downloading,.downloaded,.cached:
            if provider == .local {return provider.rawValue}
            return provider.rawValue+" "+progress.label
        default: return progress.label
        }
    }
    enum ScanState:Equatable {
        case idle, loading, downloading, retrying(String,Int), downloaded, cached, missing, failed(String)
        var label:String {
            switch self {
            case .idle: return "Idle"
            case .loading: return "Searching…"
            case .downloading: return "Downloading…"
            case let .retrying(reason,seconds): return "\(reason) · retry in \(seconds)s"
            case .downloaded: return "Downloaded"
            case .cached: return "Cached"
            case .missing: return "Not found"
            case let .failed(reason): return "Failed (\(reason))"
            }
        }
    }
    private struct LookupFailure:Error {
        let reason:String
        init(_ reason:String){self.reason=reason}
        static func describe(_ error:Error)->String {
            if let failure=error as? LookupFailure {return failure.reason}
            switch (error as? URLError)?.code {
            case .timedOut: return "Timed out"
            case .notConnectedToInternet: return "Offline"
            case .cannotParseResponse: return "Invalid response"
            default: return "Request error \((error as NSError).code)"
            }
        }
    }
    var onState:(()->Void)?
    private var stateKey:String?
    private var state:ScanState = .idle { didSet {onState?()} }
    func status(for album:CoverAlbum?) -> ScanState {
        guard let album,album.key==stateKey else {return .idle}
        return state
    }
    private var missing=[String:(until:Date,state:ScanState)]()
    private var current:CoverAlbum?
    private var lookup:Task<Void,Never>?
    @MainActor private static var nextSearch=Date.distantPast
    private let directory:URL?
    private let localDirectory:URL?
    private func hash(_ album:CoverAlbum)->String {
        SHA256.hash(data:Data(album.key.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    private func localFile(_ album:CoverAlbum)->URL? {
        return localDirectory?.appendingPathComponent(hash(album)+"."+kind.rawValue)
    }
    func setLocal(_ data:Data?,for album:CoverAlbum) throws {
        guard let file=localFile(album) else {throw URLError(.cannotCreateFile)}
        if let data {
            guard usable(data) else {throw URLError(.cannotDecodeContentData)}
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:file,options:.atomic)
        } else if FileManager.default.fileExists(atPath:file.path) {
            try FileManager.default.removeItem(at:file)
        }
        missing.removeValue(forKey:album.key)
        invalidate()
    }
    private func cacheFile(_ album:CoverAlbum)->URL? {
        return directory?.appendingPathComponent(hash(album))
    }
    private func usable(_ data:Data)->Bool {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetStatus(source) == .statusComplete else {return false}
        return CGImageSourceCreateImageAtIndex(source,0,nil) != nil
    }
    private let session:URLSession
    init(_ kind:Kind = .back,search:ReleaseSearch=ReleaseSearch(),session:URLSession=URLSession(configuration:.ephemeral),
         directory:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.prism.albumart/BackScans"),
         localDirectory:URL?=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("Modern Art/Artwork")){
        self.kind=kind
        self.search=search
        self.localDirectory=localDirectory
        switch kind {
        case .disc: self.directory=directory?.appendingPathComponent("Discs")
        case .front: self.directory=directory?.appendingPathComponent("Fronts")
        case .back: self.directory=directory
        }
        self.session=session
        cache.totalCostLimit=32*1024*1024
    }
    private func cacheOtherDiscs(_ album:CoverAlbum) {
        guard disc,discs.count>1,let base=cacheFile(album) else {return}
        let selected=index,urls=discs
        prefetch=Task { @MainActor in
            for (number,url) in urls.enumerated() where number != selected {
                guard !Task.isCancelled,current==album else {return}
                let file=base.appendingPathExtension(String(number))
                if let bytes=try? Data(contentsOf:file),usable(bytes) {continue}
                // A missed bonus disc can still be requested explicitly with N.
                guard let data=try? await fetch(url),!Task.isCancelled,current==album,usable(data) else {continue}
                try? data.write(to:file,options:.atomic)
            }
        }
    }
    func nextDisc(show:@escaping (Data?)->Void){
        guard disc,discs.count>1,let album=current else {return}
        let next=(index+1)%discs.count
        current=nil
        select(album,number:next,show:show)
    }
    func select(_ album:CoverAlbum?,number:Int=0,show:@escaping (Data?)->Void){
        if needsRefresh {invalidate()}
        guard album != current else {return}
        releaseLink=nil
        expires=nil
        lookup?.cancel()
        prefetch?.cancel()
        if number==0 && current?.key != album?.key {discs=[]}
        index=number
        current=album
        if number==0 {show(nil)}
        guard let album else {
            switch state {
            case .loading,.downloading,.retrying: state = .idle
            default: break
            }
            return
        }
        stateKey=album.key
        if let local=localFile(album),let bytes=try? Data(contentsOf:local),usable(bytes) {
            provider = .local
            discs=[]
            state = .cached
            show(bytes)
            return
        }
        provider = .archive
        let cacheKey=(album.key+"#"+String(number)) as NSString
        let file=cacheFile(album).map { disc ? $0.appendingPathExtension(String(number)) : $0 }
        let manifest=cacheFile(album)?.appendingPathExtension("json")
        if disc,let manifest,let saved=try? Data(contentsOf:manifest),
           let urls=try? DiscCatalog.originals(saved) {discs=urls}
        if let data=cache.object(forKey:cacheKey){
            state = .cached
            cacheOtherDiscs(album)
            show(data as Data)
            return
        }
        if let file,let data=try? Data(contentsOf:file),usable(data) {
            cache.setObject(data as NSData,forKey:cacheKey,cost:data.count)
            state = .cached
            cacheOtherDiscs(album)
            show(data)
            return
        }
        let alternate=file?.appendingPathExtension("audiodb")
        if number==0,let alternate,let bytes=try? Data(contentsOf:alternate),usable(bytes) {
            provider = .audio
            discs=[]
            state = .cached
            show(bytes)
            return
        }
        if let miss=missing[album.key],miss.until>Date(){current=nil;state=miss.state;return}
        state = .loading
        lookup=Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds:300_000_000)
                var pending:Set<Provider>=[.archive]
                if number==0 {
                    pending.insert(.audio)
                    if token != nil {pending.insert(.discogs)}
                }
                var reason="Request failed"
                var tokenRejected=false
                for delay in [0,2,5,12,30,60] {
                    do {
                        try Task.checkCancellation()
                        for seconds in stride(from:delay,to:0,by:-1) {
                            state = .retrying(reason,seconds)
                            try await Task.sleep(nanoseconds:1_000_000_000)
                        }
                        var failure:Error?
                        for source in [Provider.archive,.audio,.discogs] where pending.contains(source) {
                            try Task.checkCancellation()
                            provider=source
                            state = .loading
                            do {
                                let bytes:Data
                                var catalog:Data?
                                var destination:URL?
                                var link:URL?
                                switch source {
                                case .archive:
                                    guard let hit=try await archive(album,number) else {pending.remove(source);continue}
                                    (bytes,catalog)=hit
                                    destination=file
                                case .audio:
                                    guard let hit=try await audioDB(album) else {pending.remove(source);continue}
                                    bytes=hit
                                    destination=alternate
                                case .discogs:
                                    guard let hit=try await discogs(album) else {pending.remove(source);continue}
                                    (bytes,link)=hit
                                case .local: continue
                                }
                                try Task.checkCancellation()
                                guard current==album else {return}
                                if source != .archive {discs=[]}
                                if let catalog {discs=try DiscCatalog.originals(catalog)}
                                if let directory,let destination {
                                    try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                                    if let manifest,let catalog {try? catalog.write(to:manifest,options:.atomic)}
                                    try? bytes.write(to:destination,options:.atomic)
                                }
                                if source == .archive {cache.setObject(bytes as NSData,forKey:cacheKey,cost:bytes.count)}
                                releaseLink=link
                                if link != nil {expires=Date().addingTimeInterval(5*3600)}
                                cacheOtherDiscs(album)
                                state = .downloaded
                                show(bytes)
                                return
                            } catch URLError.fileDoesNotExist {pending.remove(source)}
                            catch ProviderError.unauthorized {
                                pending.remove(source)
                                tokenRejected=true
                            }
                            catch {
                                try Task.checkCancellation()
                                if failure==nil {failure=error}
                            }
                        }
                        if let failure {throw failure}
                        try Task.checkCancellation()
                        if tokenRejected {reason="Check Discogs token";break}
                        missing[album.key]=(Date().addingTimeInterval(1800),.missing)
                        state = .missing
                        current=nil
                        return
                    } catch {
                        if Task.isCancelled {return}
                        reason=LookupFailure.describe(error)
                    }
                }
                if !Task.isCancelled && current==album {
                    missing[album.key]=(Date().addingTimeInterval(120),.failed(reason))
                    current=nil
                    state = .failed(reason)
                }
            } catch {return}
        }
    }
    @MainActor private func archive(_ album:CoverAlbum,_ number:Int) async throws ->(Data,Data?)? {
        var ids=[String]()
        if disc && discs.indices.contains(number) {
            ids=["cached"]
        } else {
            while search.cached(album)==nil && Self.nextSearch>Date() {
                try await Task.sleep(nanoseconds:UInt64(max(0,Self.nextSearch.timeIntervalSinceNow)*1e9))
            }
            try Task.checkCancellation()
            let results:Data
            if let cached=search.cached(album) {results=cached}
            else {
                Self.nextSearch=Date().addingTimeInterval(1.2)
                results=try await fetch(album.search)
            }
            ids=try album.candidates(results,kind:kind)
            search.last=(album.key,results,Date().addingTimeInterval(300))
        }
        var failure:Error?
        for id in ids.prefix(8) {
            try Task.checkCancellation()
            do {
                let base=URL(string:"https://coverartarchive.org/release/\(id)")!
                var url=base.appendingPathComponent(kind.rawValue)
                var catalog:Data?
                if disc {
                    if id=="cached" {url=discs[number]}
                    else {
                        let response=try await fetch(base)
                        let urls=try DiscCatalog.originals(response)
                        guard urls.indices.contains(number) else {continue}
                        url=urls[number]
                        catalog=response
                    }
                }
                try Task.checkCancellation()
                state = .downloading
                let data=try await fetch(url)
                try Task.checkCancellation()
                guard usable(data) else {throw LookupFailure("Invalid image")}
                return (data,catalog)
            } catch URLError.fileDoesNotExist {continue}
            catch {
                try Task.checkCancellation()
                if error is URLError || failure != nil {throw error}
                failure=error
            }
        }
        if let failure {throw failure}
        return nil
    }
    private func query(_ endpoint:String,_ items:[String:String])->URL {
        var parts=URLComponents(string:endpoint)!
        parts.queryItems=items.sorted{$0.key<$1.key}.map{URLQueryItem(name:$0.key,value:$0.value)}
        parts.percentEncodedQuery=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        return parts.url!
    }
    @MainActor private func audioDB(_ album:CoverAlbum) async throws ->Data? {
        let url=query("https://www.theaudiodb.com/api/v1/json/123/searchalbum.php",["s":album.artist,"a":album.title])
        let data=try await fetch(url)
        guard let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let rows=root["album"] as? [[String:Any]] else {return nil}
        for row in rows {
            guard let artist=row["strArtist"] as? String,let title=row["strAlbum"] as? String,
                  CoverAlbum(artist,title)?.key==album.key,
                  let link=row[disc ? "strAlbumCDart":kind == .front ? "strAlbumThumb":"strAlbumBack"] as? String,
                  let image=URL(string:link),image.scheme=="https",let host=image.host,
                  host=="theaudiodb.com" || host.hasSuffix(".theaudiodb.com") else {continue}
            try Task.checkCancellation()
            state = .downloading
            let bytes=try await fetch(image)
            guard usable(bytes) else {throw LookupFailure("Invalid TheAudioDB image")}
            return bytes
        }
        return nil
    }
    // Discogs only labels images primary/secondary. Require a landscape tray
    // insert for the back and a visible circular edge for a disc.
    private func circular(_ data:Data)->Bool {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {return false}
        var pixels=[UInt8](repeating:0,count:128*128)
        return pixels.withUnsafeMutableBytes { buffer in
            guard let context=CGContext(data:buffer.baseAddress,width:128,height:128,bitsPerComponent:8,
                bytesPerRow:128,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0) else {return false}
            context.draw(image,in:CGRect(x:0,y:0,width:128,height:128))
            let bytes=buffer.bindMemory(to:UInt8.self)
            for radius in 54...63 {
                var hits=0
                for i in 0..<64 {
                    let a=(Double(i)+0.5)*Double.pi/32
                    func sample(_ r:Int)->Int {
                        let x=Int(64+cos(a)*Double(r)),y=Int(64+sin(a)*Double(r))
                        return Int(bytes[y*128+x])
                    }
                    if max(abs(cos(a)),abs(sin(a)))*Double(radius+3)>=64 {continue}
                    if abs(sample(radius-3)-sample(radius+3))>28 {hits+=1}
                }
                if hits>=45 {return true}
            }
            return false
        }
    }
    @MainActor private func discogs(_ album:CoverAlbum) async throws ->(Data,URL)? {
        let search=query("https://api.discogs.com/database/search",["artist":album.artist,"release_title":album.title,"type":"release","format":"CD","per_page":"8"])
        let data=try await fetch(search)
        let root=try JSONSerialization.jsonObject(with:data) as? [String:Any]
        guard let rows=root?["results"] as? [[String:Any]] else {return nil}
        var checked=0
        for row in rows {
            guard let id=row["id"] as? Int,let name=row["title"] as? String,
                  LyricTrack.key(name)==LyricTrack.key(album.artist+" - "+album.title),
                  let formats=row["format"] as? [String],formats.contains("CD"),!formats.contains("Unofficial Release") else {continue}
            if checked>=3 {break}
            checked+=1
            let info=try await fetch(URL(string:"https://api.discogs.com/releases/\(id)")!)
            let release=try JSONSerialization.jsonObject(with:info) as? [String:Any]
            guard let images=release?["images"] as? [[String:Any]] else {continue}
            var attempts=0
            for image in images {
                guard image["type"] as? String=="secondary",let w=image["width"] as? Double,
                      let h=image["height"] as? Double,h>=200,
                      (disc ? 0.94...1.06 : 1.12...1.32).contains(w/h),
                      let link=image["uri"] as? String,let url=URL(string:link),url.scheme=="https",
                      url.host?.hasSuffix(".discogs.com")==true else {continue}
                if attempts>=3 {break}
                attempts+=1
                try Task.checkCancellation()
                state = .downloading
                let bytes:Data
                do {bytes=try await fetch(url)} catch URLError.fileDoesNotExist {continue}
                guard usable(bytes),!disc || circular(bytes) else {continue}
                return (bytes,URL(string:"https://www.discogs.com/release/\(id)")!)
            }
        }
        return nil
    }
    @MainActor private static var nextDiscogs=Date.distantPast
    @MainActor private func fetch(_ url:URL) async throws ->Data {
        try Task.checkCancellation()
        var request=URLRequest(url:url,timeoutInterval:url.host=="musicbrainz.org" ? 8:15)
        if url.host=="api.discogs.com",let token {
            while Self.nextDiscogs>Date() {
                try await Task.sleep(nanoseconds:UInt64(max(0,Self.nextDiscogs.timeIntervalSinceNow)*1e9))
            }
            Self.nextDiscogs=Date().addingTimeInterval(1.1)
            try Task.checkCancellation()
            request.setValue("Discogs token="+token,forHTTPHeaderField:"Authorization")
        }
        request.setValue("ModernArtMac/1.0 (local macOS album art visualizer)",forHTTPHeaderField:"User-Agent")
        if provider == .discogs {request.cachePolicy = .reloadIgnoringLocalCacheData}
        let (data,response)=try await session.data(for:request)
        try Task.checkCancellation()
        let code=(response as? HTTPURLResponse)?.statusCode
        if url.host=="api.discogs.com" && (code==401 || code==403) {throw ProviderError.unauthorized}
        if code==404 {throw URLError(.fileDoesNotExist)}
        if let code,code != 200 {
            let service=url.host=="musicbrainz.org" ? "MusicBrainz" : provider.rawValue
            if code==503 || code==429 {throw LookupFailure(service+" busy")}
            throw LookupFailure("\(service) HTTP \(code)")
        }
        guard code==200,!data.isEmpty else {throw URLError(.badServerResponse)}
        return data
    }
}

// The archive lists the physical CD as "Medium". Retain the order on the
// release, except for explicitly labeled bonus discs. Never use thumbnails.
struct DiscCatalog {
    static func originals(_ data:Data) throws -> [URL] {
        guard let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let images=root["images"] as? [[String:Any]] else {throw URLError(.cannotParseResponse)}
        var regular=[URL](),bonus=[URL]()
        for item in images {
            guard let types=item["types"] as? [String],types.contains("Medium"),
                  let link=item["image"] as? String,var url=URLComponents(string:link),
                  url.host=="coverartarchive.org",url.path.hasPrefix("/release/") else {continue}
            url.scheme="https"
            guard let file=url.url else {continue}
            if (item["comment"] as? String ?? "").localizedCaseInsensitiveContains("bonus") {
                bonus.append(file)
            } else {regular.append(file)}
        }
        return regular+bonus
    }
}
