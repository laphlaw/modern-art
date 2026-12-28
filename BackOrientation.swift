import Vision
import CoreImage
import CryptoKit

struct BackOrientation {
    static let directions:[CGImagePropertyOrientation] = [.up,.right,.down,.left]
    static func key(_ data: Data) -> String {
        "Prism.BackRotation." + SHA256.hash(data:data).map {String(format:"%02x",$0)}.joined()
    }
    // Apply embedded EXIF orientation before checking the printed text.
    static func image(_ data: Data) -> CGImage? {
        guard let src=CGImageSourceCreateWithData(data as CFData,nil) else {return nil}
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1600]
        return CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary)
    }
    static func scores(_ image: CGImage, _ turn: Int) -> [Float] {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection=false
        request.minimumTextHeight=0.009
        let handler=VNImageRequestHandler(cgImage:image,orientation:directions[turn])
        var score=[Float](repeating:0,count:4)
        do {try handler.perform([request])} catch {return score}
        for line in request.results ?? [] {
            guard let text=line.topCandidates(1).first, text.confidence>0.45,
                  line.boundingBox.width>line.boundingBox.height*2 else {continue}
            let letters=text.string.filter{$0.isLetter}.count
            guard letters>=4 else {continue}
            // Vision reads inverted lines too. The ordered corners tell us
            // whether the baseline runs to the left in this candidate.
            let direction = line.topRight.x > line.topLeft.x ? turn : turn+2
            score[direction]+=Float(min(letters,28))*text.confidence
        }
        return score
    }
    static func detect(_ image: CGImage) -> Int {
        let scores=zip(Self.scores(image,0),Self.scores(image,1)).map(+)
        let order=scores.indices.sorted {scores[$0]>scores[$1]}
        let best=order[0]
        return scores[best]>=20 && scores[best]>scores[order[1]]*1.55 ? best:0
    }
}

// Keep the source pixels for lossless quarter turns and isolate preferences
// by scan, since two releases of the same album may have different backs.
final class BackPrint {
    private let queue=DispatchQueue(label:"ModernArt.backOrientation",qos:.utility)
    private let context=CIContext(options:[.cacheIntermediates:false])
    private var revision=0
    private var source:CGImage?
    private var key=""
    private var turn=0
    private var detected=[String:Int]()
    var ready:Bool {source != nil}
    var display:((CGImage?)->Void)?

    func load(_ data:Data?) {
        revision+=1
        let token=revision
        source=nil
        display?(nil)
        guard let data else {return}
        let id=BackOrientation.key(data)
        let known=UserDefaults.standard.object(forKey:id) as? Int ?? detected[id]
        queue.async { [weak self] in
            guard let image=BackOrientation.image(data) else {return}
            let correction=known ?? BackOrientation.detect(image)
            DispatchQueue.main.async {
                guard let self,self.revision==token else {return}
                self.key=id
                self.source=image
                self.turn=correction
                self.detected[id]=correction
                self.render()
            }
        }
    }
    func rotate(){
        guard ready else {return}
        turn=(turn+1)%4
        UserDefaults.standard.set(turn,forKey:key)
        render()
    }
    private func render(){
        guard let source else {return}
        if turn==0 {display?(source);return}
        let image=CIImage(cgImage:source).oriented(BackOrientation.directions[turn])
        display?(context.createCGImage(image,from:image.extent))
    }
}
