import CoreML
import MetalKit
import Vision

// All loading and inference happens on the cover depth queue. Core ML returns
// relative inverse depth in a padded Float16 image, not a displayable mask.
final class AlbumDepth {
    private lazy var model = try? MLModel(contentsOf:resources.appendingPathComponent("DepthAnythingSmallF16.mlmodelc"))
    func predict(_ data:Data,device:MTLDevice) throws ->MTLTexture? {
        guard let model,let size=model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint,
              let source=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateImageAtIndex(source,0,nil) else {return nil}
        let imageValue=try MLFeatureValue(cgImage:image,constraint:size,options:[.cropAndScale:VNImageCropAndScaleOption.scaleFill.rawValue])
        let input=try MLDictionaryFeatureProvider(dictionary:["image":imageValue])
        guard let buffer=try model.prediction(from:input).featureValue(for:"depth")?.imageBufferValue,
              CVPixelBufferGetPixelFormatType(buffer)==kCVPixelFormatType_OneComponent16Half,
              CVPixelBufferLockBaseAddress(buffer,.readOnly)==kCVReturnSuccess else {return nil}
        defer {CVPixelBufferUnlockBaseAddress(buffer,.readOnly)}
        guard let address=CVPixelBufferGetBaseAddress(buffer) else {return nil}
        let w=CVPixelBufferGetWidth(buffer), h=CVPixelBufferGetHeight(buffer)
        let stride=CVPixelBufferGetBytesPerRow(buffer)
        var values=[Float](repeating:0,count:w*h)
        for y in 0..<h {
            let row=address.advanced(by:y*stride).assumingMemoryBound(to:UInt16.self)
            for x in 0..<w {
                let d=Float(Float16(bitPattern:row[x]))
                guard d.isFinite else {return nil}
                values[y*w+x]=d
            }
        }
        // Robust bounds prevent one bright outlier from flattening the relief.
        let sample=Swift.stride(from:0,to:values.count,by:23).map {values[$0]}.sorted()
        let low=sample[sample.count/50], high=sample[sample.count*49/50]
        guard high-low>0.0001 else {return nil}
        let pixels=values.map {UInt8(255*max(0,min(1,($0-low)/(high-low))))}
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:w,height:h,mipmapped:false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let map=device.makeTexture(descriptor:desc) else {return nil}
        map.replace(region:MTLRegionMake2D(0,0,w,h),mipmapLevel:0,withBytes:pixels,bytesPerRow:w)
        return map
    }
}

// A separate offscreen insert keeps the case shell, back scan and shards
// on the original geometry. Hold this same texture for the entire replay.
final class DepthInsert {
    let pipeline:MTLRenderPipelineState
    let color:MTLTexture
    private let z:MTLTexture
    private var time:Float=0, strength:Float=0
    private var drum=BeatDisplacement()
    private(set) var ready=false
    init?(device:MTLDevice,lib:MTLLibrary){
        let p=MTLRenderPipelineDescriptor()
        p.vertexFunction=lib.makeFunction(name:"insertVertex")
        p.fragmentFunction=lib.makeFunction(name:"insertSurface")
        p.colorAttachments[0].pixelFormat = .bgra8Unorm
        p.depthAttachmentPixelFormat = .depth32Float
        let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:1024,height:1024,mipmapped:true)
        d.usage=[.renderTarget,.shaderRead]
        d.storageMode = .private
        guard let state=try? device.makeRenderPipelineState(descriptor:p),let target=device.makeTexture(descriptor:d) else {return nil}
        d.pixelFormat = .depth32Float
        d.mipmapLevelCount=1
        d.usage = .renderTarget
        guard let depth=device.makeTexture(descriptor:d) else {return nil}
        pipeline=state; color=target; z=depth
    }
    func reset(){ready=false; strength=0; time=0; drum=BeatDisplacement()}
    func render(_ cmd:MTLCommandBuffer,cover:MTLTexture,map:MTLTexture,depth:MTLDepthStencilState,dt:Float,levels:SIMD4<Float>,turn:Float){
        if dt<=0 && ready {return}
        time+=dt
        strength=min(1,strength+dt*1.3)
        drum.step(dt:dt,levels:levels)
        var params=SIMD4<Float>(time,strength,drum.value,turn)
        let pass=MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture=z
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth=1
        guard let encoder=cmd.makeRenderCommandEncoder(descriptor:pass) else {return}
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depth)
        encoder.setVertexBytes(&params,length:16,index:0)
        encoder.setVertexTexture(map,index:0)
        encoder.setFragmentTexture(cover,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:160*160*6)
        encoder.endEncoding()
        guard let blit=cmd.makeBlitCommandEncoder() else {return}
        blit.generateMipmaps(for:color)
        blit.endEncoding()
        ready=true
    }
}
