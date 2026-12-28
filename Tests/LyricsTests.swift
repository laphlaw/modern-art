import Foundation

final class Fixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {request}
    override func startLoading() {
        let response=HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        let result = #"[{"trackName":"A+B","artistName":"C & D","duration":180,"syncedLyrics":"[00:01]First\n[00:04]Second"}]"#
        client?.urlProtocol(self,didLoad:Data(result.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct LyricsTests {
    static func main() {
        let sheet=LyricSheet("[offset:+100]\n[00:01.00][00:03.250]First\n[00:02]\n[00:04]<00:04.2>Second")
        assert(sheet.queue(0.8)==[] && sheet.queue(0.91)==["First"])
        assert(sheet.queue(2)==[] && sheet.queue(3.16)==["First","Second"])
        assert(sheet.queue(5)==["Second"] && sheet.queue(21)==[])
        let run=LyricSheet("[00:00]A\n[00:02]B\n[00:04]C\n[00:06]D\n[00:08]E\n[00:29]F")
        assert(run.queue(0)==["A","B","C","D"])
        assert(run.queue(2)==["B","C","D","E"])
        assert(run.queue(8)==["E"] && run.queue(28).isEmpty)
        var clock=LyricClock()
        clock.sync(["elapsedTimeMicros":1000000,"timestampEpochMicros":9500000,"playbackRate":2],now:1,wall:10)
        assert(clock.time(2)==4)
        clock.sync(["playing":false,"elapsedTimeNow":4],now:2,wall:11)
        assert(clock.time(12)==4)
        clock.sync(["playing":true,"elapsedTimeNow":1],now:12,wall:21)
        assert(clock.time(13)==2)
        let song=LyricTrack(title:"A+B (Remastered 2012)",artist:"C & D",album:"Example",duration:180)
        assert(song.request(cleaned:true)!.url!.absoluteString.contains("A%2BB&artist_name=C%20%26%20D"))
        let wrong=LRCHit(trackName:"A+B",artistName:song.artist,albumName:nil,duration:195,instrumental:false,syncedLyrics:"[00:01]Wrong")
        assert(song.best([wrong])==nil)
        let config=URLSessionConfiguration.ephemeral
        config.protocolClasses=[Fixture.self]
        let lyrics=Lyrics(session:URLSession(configuration:config))
        lyrics.enabled=true
        var displayed=[String](), state=""
        lyrics.onRows={displayed=$0}
        lyrics.onState={state=$0}
        var info:[String:Any]=["title":song.title,"artist":song.artist,"playing":false,"elapsedTimeNow":5,"duration":180]
        lyrics.update(info)
        let deadline=Date().addingTimeInterval(3)
        while state=="Finding lyrics…" && Date()<deadline {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        assert(displayed==["Second"] && state=="Lyrics on")
        info["elapsedTimeNow"]=1.5
        lyrics.update(info)
        assert(displayed==["First","Second"])
        info["title"]="Another"
        lyrics.update(info)
        assert(displayed.isEmpty)
        lyrics.update([:])
        assert(state=="Lyrics on")
        lyrics.enabled=false
        assert(lyrics.playback==nil)
        var sample:[String:Any]=["title":"Test","playing":false,"durationMicros":240000000,"elapsedTimeMicros":120000000]
        lyrics.update(sample)
        assert(lyrics.playback?.position==120 && lyrics.playback?.duration==240)
        sample["elapsedTimeMicros"]=241000000
        lyrics.update(sample)
        assert(lyrics.playback?.position==240)
        sample["elapsedTimeMicros"]=30000000
        lyrics.update(sample)
        assert(lyrics.playback?.position==30)
        lyrics.update(["title":"Next","duration":200])
        assert(lyrics.playback==nil)
        lyrics.update(["title":"Live","elapsedTimeNow":8])
        assert(lyrics.playback==nil)
        print("Lyrics and playback tests passed")
    }
}
