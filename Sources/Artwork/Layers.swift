import Vision
import CoreML
import MetalKit
import CoreImage

// All Vision and Core ML work runs on the serial artwork queue.
final class Layers {
    let queue = DispatchQueue(label:"ModernArt.artwork",qos:.utility)
    private lazy var context = CIContext(options:[.cacheIntermediates:false])
    private lazy var model = try? MLModel(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("LaMa.mlmodelc"))
    private let rect = CGRect(x:0,y:0,width:800,height:800)
    private let black = CIImage(color:.black)
    private let white = CIImage(color:.white)
    private func fill(_ image:CIImage,_ mask:CIImage) throws -> CIImage {
        guard let model else {throw CocoaError(.fileReadUnknown)}
        func buffer(_ image:CIImage,_ gray:Bool) throws -> MLFeatureValue {
            var pixel:CVPixelBuffer?
            CVPixelBufferCreate(nil,800,800,gray ? kCVPixelFormatType_OneComponent8 : kCVPixelFormatType_32BGRA,
                [kCVPixelBufferIOSurfacePropertiesKey as String:[:]] as CFDictionary,&pixel)
            guard let pixel else {throw CocoaError(.fileReadUnknown)}
            context.render(image,to:pixel,bounds:rect,colorSpace:gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name:CGColorSpace.sRGB)!)
            return MLFeatureValue(pixelBuffer:pixel)
        }
        let input = try MLDictionaryFeatureProvider(dictionary:["image":buffer(image,false),"mask":buffer(mask,true)])
        guard let output = try model.prediction(from:input).featureValue(for:"output")?.imageBufferValue else {throw CocoaError(.fileReadCorruptFile)}
        return CIImage(cvPixelBuffer:output)
    }
    func generate(_ data:Data, device:MTLDevice, task:Operation, publish:@escaping(Int,MTLTexture)->Void) {
        guard let source = CIImage(data:data) else {return}
        let loader = MTKTextureLoader(device:device)
        func send(_ image:CIImage,_ index:Int) {
            guard !task.isCancelled, let cg = context.createCGImage(image,from:rect),
                  let texture = try? loader.newTexture(cgImage:cg,options:[.SRGB:false]) else {return}
            publish(index,texture)
        }
        let square = source.transformed(by:CGAffineTransform(scaleX:800/source.extent.width,y:800/source.extent.height))
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage:square)
        do {
            try handler.perform([request])
            if let result = request.results?.first, !task.isCancelled {
                let mask = try result.generateScaledMaskForImage(forInstances:result.allInstances,from:handler)
                let matte = CIImage(cvPixelBuffer:mask)
                // Pack up to three independently moving groups into one RGB texture.
                var groups = [IndexSet(), IndexSet(), IndexSet()]
                for (i,id) in result.allInstances.enumerated() { groups[i%3].insert(id) }
                var packed = black.cropped(to:rect)
                for (i,ids) in groups.enumerated() where !ids.isEmpty {
                    let layer = try result.generateScaledMaskForImage(forInstances:ids,from:handler)
                    let tint = CIColor(red:i==0 ? 1:0,green:i==1 ? 1:0,blue:i==2 ? 1:0)
                    packed = CIImage(color:tint).applyingFilter("CIBlendWithMask",parameters:[
                        kCIInputBackgroundImageKey:packed,kCIInputMaskImageKey:CIImage(cvPixelBuffer:layer)])
                }
                send(packed,0)
                let dilated = matte.applyingFilter("CIMorphologyMaximum",parameters:["inputRadius":5])
                send(try fill(square,dilated),1)
            }
        } catch { NSLog("Subject layers unavailable %@",error.localizedDescription) }
        var image = square
        let region = rect.insetBy(dx:120,dy:120)
        let border = black.cropped(to:region).composited(over:white)
        for i in 2...3 {
            if task.isCancelled {return}
            let inset = image.transformed(by:CGAffineTransform(a:0.7,b:0,c:0,d:0.7,tx:120,ty:120)).cropped(to:region)
            do {
                let expanded = try fill(inset.composited(over:black),border)
                image = inset.composited(over:expanded)
                send(image,i)
            } catch { NSLog("Zoom unavailable %@",error.localizedDescription); return }
        }
    }
}
