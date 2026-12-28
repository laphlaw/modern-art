import Foundation

final class CoverFixture:URLProtocol {
    static let image=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    static let first="12345678-1234-4123-8234-123456789012"
    static let second="12345678-1234-4123-8234-123456789013"
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func stopLoading(){}
    override func startLoading(){
        let url=request.url!
        var data=Data()
        var status=200
        if url.host=="musicbrainz.org" {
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
        let covers=BackCover(session:URLSession(configuration:config),directory:folder)
        var result:Data?
        covers.select(CoverAlbum("Other","Evening")){result=$0}
        covers.select(query){result=$0}
        try await Task.sleep(nanoseconds:900_000_000)
        precondition(result==CoverFixture.image)
        covers.select(nil){result=$0}
        precondition(result==nil)
        covers.select(query){result=$0}
        precondition(result != nil)
        let reopened=BackCover(session:URLSession(configuration:config),directory:folder)
        result=nil
        reopened.select(query){result=$0}
        precondition(result==CoverFixture.image)
        reopened.select(CoverAlbum("Other","Evening")){result=$0}
        precondition(result==nil)
        reopened.select(query){result=$0}
        precondition(result==CoverFixture.image)
        let discs=BackCover(disc:true,session:URLSession(configuration:config),directory:folder)
        var loaded=0
        discs.select(query){if $0 != nil {loaded+=1}}
        try await Task.sleep(nanoseconds:1_500_000_000)
        precondition(loaded==1 && discs.discs.map{$0.lastPathComponent}==["main.jpg","extra.jpg"])
        discs.nextDisc {if $0 != nil {loaded+=1}}
        try await Task.sleep(nanoseconds:650_000_000)
        precondition(loaded==2)
        discs.nextDisc {if $0 != nil {loaded+=1}}
        precondition(loaded==3)
        print("Original disc selection, bonus switching and cache passed")
        print("Cover lookup, missing scan, cache, cancellation and rotation tests passed")
    }
}
