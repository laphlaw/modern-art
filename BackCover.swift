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
    func candidates(_ data:Data) throws -> [String] {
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
            guard art?["back"] as? Bool != false,!ids.contains(id) else {continue}
            if art?["back"] as? Bool == true {ids.insert(id,at:0)} else {ids.append(id)}
        }
        return ids
    }
}

// Serial lookups keep MusicBrainz requests over a second apart, including
// after a skip. Only the current album may replace the texture on screen.
final class BackCover {
    private let cache=NSCache<NSString,NSData>()
    private var missing=[String:Date]()
    private var current:CoverAlbum?
    private var lookup:Task<Void,Never>?
    private var nextSearch=Date.distantPast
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
    init(session:URLSession=URLSession(configuration:.ephemeral),
         directory:URL?=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?.appendingPathComponent("local.prism.albumart/BackScans")){
        self.directory=directory
        self.session=session
        cache.totalCostLimit=32*1024*1024
    }
    func select(_ album:CoverAlbum?,show:@escaping (Data?)->Void){
        guard album != current else {return}
        lookup?.cancel()
        current=album
        show(nil)
        guard let album else {return}
        if let data=cache.object(forKey:album.key as NSString){show(data as Data);return}
        if let file=cacheFile(album),let data=try? Data(contentsOf:file),usable(data) {
            cache.setObject(data as NSData,forKey:album.key as NSString,cost:data.count)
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
                        let wait=nextSearch.timeIntervalSinceNow
                        if wait>0 {try await Task.sleep(nanoseconds:UInt64(wait*1e9))}
                        try Task.checkCancellation()
                        nextSearch=Date().addingTimeInterval(1.2)
                        let results=try await fetch(album.search)
                        let ids=try album.candidates(results)
                        var temporaryFailure=false
                        for id in ids.prefix(8) {
                            try Task.checkCancellation()
                            let url=URL(string:"https://coverartarchive.org/release/\(id)/back-1200")!
                            do {
                                let data=try await fetch(url)
                                try Task.checkCancellation()
                                guard current==album else {return}
                                guard usable(data) else {temporaryFailure=true;continue}
                                if let directory,let file=cacheFile(album) {
                                    try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                                    try? data.write(to:file,options:.atomic)
                                }
                                cache.setObject(data as NSData,forKey:album.key as NSString,cost:data.count)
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
        var request=URLRequest(url:url,timeoutInterval:12)
        request.setValue("ModernArtMac/1.0 (local macOS album art visualizer)",forHTTPHeaderField:"User-Agent")
        let (data,response)=try await session.data(for:request)
        let code=(response as? HTTPURLResponse)?.statusCode
        if code==404 {throw URLError(.fileDoesNotExist)}
        guard code==200,!data.isEmpty else {throw URLError(.badServerResponse)}
        return data
    }
}
