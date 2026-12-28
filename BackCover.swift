import Foundation
import CryptoKit
import ImageIO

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
    func candidates(_ data:Data,disc:Bool=false) throws -> [String] {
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
            guard disc || art?["back"] as? Bool != false,!ids.contains(id) else {continue}
            if art?["back"] as? Bool == true {ids.insert(id,at:0)} else {ids.append(id)}
        }
        return ids
    }
}

// Serial lookups keep MusicBrainz requests over a second apart, including
// after a skip. Only the current album may replace the texture on screen.
final class BackCover {
    private let disc:Bool
    private(set) var discs=[URL]()
    private var index=0
    private let cache=NSCache<NSString,NSData>()
    private var missing=[String:Date]()
    private var current:CoverAlbum?
    private var lookup:Task<Void,Never>?
    @MainActor private static var nextSearch=Date.distantPast
    private let directory:URL?
    private func cacheFile(_ album:CoverAlbum)->URL? {
        let hash=SHA256.hash(data:Data(album.key.utf8)).map{String(format:"%02x",$0)}.joined()
        return directory?.appendingPathComponent(hash)
    }
    private func usable(_ data:Data)->Bool {
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetStatus(source) == .statusComplete else {return false}
        return CGImageSourceCreateImageAtIndex(source,0,nil) != nil
    }
    private let session:URLSession
    init(disc:Bool=false,session:URLSession=URLSession(configuration:.ephemeral),
         directory:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.prism.albumart/BackScans")){
        self.disc=disc
        self.directory=disc ? directory?.appendingPathComponent("Discs"):directory
        self.session=session
        cache.totalCostLimit=32*1024*1024
    }
    func nextDisc(show:@escaping (Data?)->Void){
        guard disc,discs.count>1,let album=current else {return}
        let next=(index+1)%discs.count
        current=nil
        select(album,number:next,show:show)
    }
    func select(_ album:CoverAlbum?,number:Int=0,show:@escaping (Data?)->Void){
        guard album != current else {return}
        lookup?.cancel()
        if number==0 && current?.key != album?.key {discs=[]}
        index=number
        current=album
        if number==0 {show(nil)}
        guard let album else {return}
        let cacheKey=(album.key+"#"+String(number)) as NSString
        let file=cacheFile(album).map { disc ? $0.appendingPathExtension(String(number)) : $0 }
        let manifest=cacheFile(album)?.appendingPathExtension("json")
        if disc,let manifest,let saved=try? Data(contentsOf:manifest),
           let urls=try? DiscCatalog.originals(saved) {discs=urls}
        if let data=cache.object(forKey:cacheKey){show(data as Data);return}
        if let file,let data=try? Data(contentsOf:file),usable(data) {
            cache.setObject(data as NSData,forKey:cacheKey,cost:data.count)
            show(data)
            return
        }
        if let until=missing[album.key],until>Date(){current=nil;return}
        lookup=Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds:300_000_000)
                for delay in [0,4,15,60] {
                    do {
                        try await Task.sleep(nanoseconds:UInt64(delay)*1_000_000_000)
                        var ids=[String]()
                        if disc && discs.indices.contains(number) {
                            ids=["cached"]
                        } else {
                            while Self.nextSearch>Date() {
                                try await Task.sleep(nanoseconds:UInt64(max(0,Self.nextSearch.timeIntervalSinceNow)*1e9))
                            }
                            try Task.checkCancellation()
                            Self.nextSearch=Date().addingTimeInterval(1.2)
                            let results=try await fetch(album.search)
                            ids=try album.candidates(results,disc:disc)
                        }
                        var temporaryFailure=false
                        for id in ids.prefix(8) {
                            try Task.checkCancellation()
                            do {
                                let base=URL(string:"https://coverartarchive.org/release/\(id)")!
                                var url=base.appendingPathComponent("back")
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
                                let data=try await fetch(url)
                                try Task.checkCancellation()
                                guard current==album else {return}
                                guard usable(data) else {temporaryFailure=true;continue}
                                if let catalog {discs=try DiscCatalog.originals(catalog)}
                                if let directory,let file {
                                    try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                                    if let manifest,let catalog {try? catalog.write(to:manifest,options:.atomic)}
                                    try? data.write(to:file,options:.atomic)
                                }
                                cache.setObject(data as NSData,forKey:cacheKey,cost:data.count)
                                show(data)
                                return
                            } catch URLError.fileDoesNotExist {continue}
                            catch {
                                try Task.checkCancellation()
                                temporaryFailure=true
                            }
                        }
                        if temporaryFailure {continue}
                        missing[album.key]=Date().addingTimeInterval(1800)
                        current=nil
                        return
                    } catch {
                        if Task.isCancelled {return}
                    }
                }
                if !Task.isCancelled && current==album {missing[album.key]=Date().addingTimeInterval(120);current=nil}
            } catch {return}
        }
    }
    private func fetch(_ url:URL) async throws ->Data {
        var request=URLRequest(url:url,timeoutInterval:35)
        request.setValue("ModernArtMac/1.0 (local macOS album art visualizer)",forHTTPHeaderField:"User-Agent")
        let (data,response)=try await session.data(for:request)
        let code=(response as? HTTPURLResponse)?.statusCode
        if code==404 {throw URLError(.fileDoesNotExist)}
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
