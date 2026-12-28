import Foundation
import CoreGraphics
import ImageIO

final class CoverFixture:URLProtocol {
    static let image=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    static var busyOnce=false
    static let disc:Data = {
        let context=CGContext(data:nil,width:256,height:256,bitsPerComponent:8,bytesPerRow:256,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0)!
        context.setFillColor(gray:1,alpha:1)
        context.fillEllipse(in:CGRect(x:8,y:8,width:240,height:240))
        let data=NSMutableData()
        let output=CGImageDestinationCreateWithData(data,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(output,context.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(output))
        return data as Data
    }()
    static let first="12345678-1234-4123-8234-123456789012"
    static let second="12345678-1234-4123-8234-123456789013"
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func stopLoading(){}
    override func startLoading(){
        let url=request.url!
        var data=Data()
        var status=200
        if url.host=="api.discogs.com" {
            precondition(request.value(forHTTPHeaderField:"Authorization")=="Discogs token=test")
            if url.path=="/database/search" {
                data=Data(#"{"results":[{"id":42,"title":"Third - Evening","format":["CD"]}]}"#.utf8)
            } else {
                data=Data(#"{"images":[{"type":"primary","width":600,"height":600,"uri":"https://i.discogs.com/front"},{"type":"secondary","width":600,"height":600,"uri":"https://i.discogs.com/disc"},{"type":"secondary","width":600,"height":500,"uri":"https://i.discogs.com/back"}]}"#.utf8)
            }
        } else if url.host=="i.discogs.com" {
            precondition(request.value(forHTTPHeaderField:"Authorization")==nil && url.path != "/front")
            data=url.path=="/disc" ? Self.disc : Self.image
        } else if url.host=="www.theaudiodb.com" {
            data=Data(#"{"album":[{"strArtist":"Fallback","strAlbum":"Evening","strAlbumBack":"https://r2.theaudiodb.com/back","strAlbumCDart":"https://r2.theaudiodb.com/disc"}]}"#.utf8)
        } else if url.host=="r2.theaudiodb.com" {
            precondition(url.path=="/back" || url.path=="/disc")
            data=Self.image
        } else if url.host=="musicbrainz.org" {
            if Self.busyOnce {status=503; Self.busyOnce=false}
            let releases=[Self.first,Self.second].map { id in
                ["id":id,"title":"Evening","artist-credit":[["artist":["name":"Test Artist"]]],"media":[["format":"CD"]]] as [String:Any]
            }
            data=try! JSONSerialization.data(withJSONObject:["releases":releases])
        } else if url.path=="/release/"+Self.second {
            let base="https://coverartarchive.org/release/"+Self.second
            let images:[[String:Any]]=[
                ["image":base+"/front.jpg","types":["Front"]],
                ["image":base+"/extra.jpg","types":["Medium"],"comment":"Bonus CD"],
                ["image":base+"/main.jpg","types":["Medium"],"thumbnails":["1200":base+"/small.jpg"]]
            ]
            data=try! JSONSerialization.data(withJSONObject:["images":images])
        } else if url.path.hasSuffix("/front") {data=Self.image
        } else if url.path.hasSuffix("/main.jpg") || url.path.hasSuffix("/extra.jpg") {
            data=Self.image
        } else if url.path.contains(Self.first){status=404}
        else {
            precondition(url.absoluteString=="https://coverartarchive.org/release/\(Self.second)/back")
            data=CoverFixture.image
        }
        let response=HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct CoverTests {
    @MainActor static func main() async throws {
        var view=JewelCaseView(.rotate)
        view.advance(5)
        precondition(abs(view.angle - .pi/2)<0.001)
        view.advance(5,speed:0.25)
        precondition(abs(view.angle - 5 * .pi/8)<0.001)
        view.advance(2.5,speed:4)
        precondition(abs(view.angle - 13 * .pi/8)<0.001)
        view.select(.front)
        view.advance(12,speed:4)
        precondition(view.angle==0)
        view.flip()
        view.advance(12,speed:0.25)
        precondition(view.mode == .back && view.angle == .pi)
        view.flip()
        precondition(view.mode == .front && view.angle==0)
        view.select(.back)
        view.select(.rotate)
        precondition(view.angle == .pi)
        view.advance(1)
        precondition(view.angle > .pi)
        view.flip()
        precondition(view.mode == .rotate && view.angle==0)
        precondition(JewelCaseView(.back).angle == .pi)
        var delayed=JewelCaseView(.rotate)
        delayed.advance(10)
        delayed.receivedBack()
        precondition(delayed.waitingForFront && delayed.angle == .pi)
        delayed.advance(0)
        delayed.advance(4)
        precondition(delayed.waitingForFront)
        delayed.advance(2)
        precondition(!delayed.waitingForFront && cos(delayed.angle)>0)
        delayed.advance(14)
        precondition(!delayed.waitingForFront && cos(delayed.angle)<0)
        delayed.receivedBack()
        delayed.flip()
        precondition(!delayed.waitingForFront)
        delayed.receivedBack()
        precondition(!delayed.waitingForFront)
        delayed.flip()
        delayed.receivedBack()
        delayed.select(.back)
        precondition(!delayed.waitingForFront)
        delayed.receivedBack()
        precondition(!delayed.waitingForFront)
        print("Jewel Case rotation, delayed scans and fixed sides passed")
        for speed:Float in [0.25,1,4] {
            for behind in [false,true] {
                var moving=JewelCaseView(.rotate)
                moving.advance(4.99)
                let start=moving.angle
                moving.beginShot(speed:speed)
                precondition(cos(start)>0 && cos(moving.contactAngle)<0)
                let rate=speed*Float.pi/10
                var shot=GlassReplay(behind:behind)
                var poses=[Float]()
                while !shot.finished {
                    moving.sampleShot(shot.time)
                    let pose=moving.angle-moving.fragmentYaw(shot.time)
                    if shot.time<=GlassReplay.contact {
                        precondition(abs(pose-start-rate*shot.time/GlassReplay.speed)<0.00001)
                    }
                    poses.append(pose)
                    shot.step(poses.count%2==0 ? 1/60 : 1/90)
                }
                moving.sampleShot(shot.time)
                poses.append(moving.angle)
                precondition(poses.elementsEqual(poses.reversed()))
                precondition(abs(-moving.fragmentYaw(GlassReplay.contact+0.001)/0.001-rate)<0.002)
            }
        }
        for side:JewelCaseView.Mode in [.front,.back] {
            var fixed=JewelCaseView(side)
            let angle=fixed.angle
            fixed.beginShot(speed:4)
            fixed.sampleShot(4)
            precondition(fixed.angle==angle && fixed.fragmentYaw(4)==0)
        }
        print("Continuous approach, impact velocity, side crossing and exact rewind passed")
        var turn=CoverTurn()
        for n in 0...80 {
            let angle=turn.rotation(remaining:8-Float(n)/10,duration:8,available:true)
            if n==40 {precondition(abs(angle-Float.pi)<0.001)}
            if n==80 {precondition(angle==0)}
        }
        precondition(turn.rotation(remaining:4,duration:8,available:true)==0)
        precondition(turn.rotation(remaining:8,duration:8,available:false)==0)
        let query=CoverAlbum("Test Artist","Evening (Remastered 2020)")!
        precondition(query.title=="Evening")
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[CoverFixture.self]
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:folder)}
        let covers=BackCover(session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
        var states=[BackCover.ScanState]()
        covers.onState = { [weak covers] in states.append(covers?.status(for:query) ?? .idle) }
        var result:Data?
        covers.select(CoverAlbum("Other","Evening")){result=$0}
        covers.select(query){result=$0}
        try await Task.sleep(nanoseconds:900_000_000)
        precondition(result==CoverFixture.image)
        precondition(states.suffix(2)==[.downloading,.downloaded])
        covers.select(nil){result=$0}
        precondition(covers.status(for:query) == .downloaded)
        precondition(covers.status(for:CoverAlbum("Other","Evening")) == .idle)
        precondition(result==nil)
        covers.select(query){result=$0}
        precondition(result != nil && covers.status(for:query) == .cached)
        let reopened=BackCover(session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
        result=nil
        reopened.select(query){result=$0}
        precondition(result==CoverFixture.image)
        precondition(reopened.status(for:query) == .cached)
        reopened.select(CoverAlbum("Other","Evening")){result=$0}
        precondition(result==nil)
        reopened.select(query){result=$0}
        precondition(result==CoverFixture.image)
        let discs=BackCover(.disc,session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
        var loaded=0
        discs.select(query){if $0 != nil {loaded+=1}}
        try await Task.sleep(nanoseconds:1_500_000_000)
        precondition(discs.status(for:query) == .downloaded)
        precondition(loaded==1 && discs.discs.map{$0.lastPathComponent}==["main.jpg","extra.jpg"])
        discs.nextDisc {if $0 != nil {loaded+=1}}
        try await Task.sleep(nanoseconds:650_000_000)
        precondition(loaded==2 && discs.status(for:query) == .cached)
        discs.nextDisc {if $0 != nil {loaded+=1}}
        precondition(loaded==3 && discs.status(for:query) == .cached)
        let other=CoverAlbum("Other","Evening")!
        covers.select(other){result=$0}
        for _ in 0..<40 where covers.status(for:other) == .loading {
            try await Task.sleep(nanoseconds:50_000_000)
        }
        precondition(covers.status(for:other) == .missing)
        covers.select(other){result=$0}
        precondition(covers.status(for:other) == .missing)
        CoverFixture.busyOnce=true
        let busy=BackCover(session:URLSession(configuration:config),directory:nil)
        var progress=[BackCover.ScanState]()
        busy.onState = { [weak busy] in progress.append(busy?.status(for:query) ?? .idle) }
        busy.select(query){result=$0}
        for _ in 0..<60 where busy.status(for:query) != .downloaded {
            try await Task.sleep(nanoseconds:100_000_000)
        }
        precondition(progress.contains(.retrying("MusicBrainz busy",2)) && progress.contains(.retrying("MusicBrainz busy",1)))
        precondition(progress.suffix(2)==[.downloading,.downloaded])
        precondition(result==CoverFixture.image)
        precondition(busy.provider == .archive)
        print("MusicBrainz 503 countdown and recovery passed")
        let fallback=CoverAlbum("Fallback","Evening")!
        for disc in [false,true] {
            let loader=BackCover(disc ? .disc : .back,session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
            CoverFixture.busyOnce=disc
            loader.select(fallback){result=$0}
            for _ in 0..<40 where result==nil {try await Task.sleep(nanoseconds:50_000_000)}
            precondition(result==CoverFixture.image && loader.label(for:fallback)=="TheAudioDB Downloaded")
            let fresh=BackCover(disc ? .disc : .back,session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
            fresh.select(fallback){result=$0}
            precondition(result==CoverFixture.image && fresh.label(for:fallback)=="TheAudioDB Cached")
            try fresh.setLocal(CoverFixture.image,for:fallback)
            fresh.select(fallback){result=$0}
            precondition(fresh.provider == .local)
            try fresh.setLocal(nil,for:fallback)
            fresh.select(fallback){result=$0}
            precondition(fresh.provider == .audio)
        }
        let third=CoverAlbum("Third","Evening")!
        let authenticated=BackCover(session:URLSession(configuration:config),directory:folder,localDirectory:folder.appendingPathComponent("Local"))
        authenticated.setDiscogsToken("test")
        authenticated.select(third){result=$0}
        for _ in 0..<80 where result==nil {try await Task.sleep(nanoseconds:50_000_000)}
        precondition(result==CoverFixture.image && authenticated.provider == .discogs)
        precondition(authenticated.releaseLink?.lastPathComponent=="42")
        let authDisc=BackCover(.disc,session:URLSession(configuration:config),directory:nil,localDirectory:nil)
        authDisc.setDiscogsToken("test")
        authDisc.select(third){result=$0}
        for _ in 0..<80 where result==nil {try await Task.sleep(nanoseconds:50_000_000)}
        precondition(result==CoverFixture.disc && authDisc.provider == .discogs)
        let shared=BackCover.ReleaseSearch()
        let all:[BackCover]=[.front,.back,.disc].map { (kind:BackCover.Kind) in
            BackCover(kind,search:shared,session:URLSession(configuration:config),directory:folder.appendingPathComponent("all"),localDirectory:nil)
        }
        for loader in all {loader.select(query){_ in}}
        for _ in 0..<60 where !all.allSatisfy({$0.status(for:query) == .downloaded}) {
            try await Task.sleep(nanoseconds:50_000_000)
        }
        precondition(all.allSatisfy{$0.status(for:query) == .downloaded})
        print("Concurrent front, back and CD downloads passed")
        print("Provider fallback, cache identity, local overrides and Discogs attribution passed")
        print("Original disc selection, bonus switching and cache passed")
        print("Cover lookup, missing scan, cache, cancellation and rotation tests passed")
    }
}
