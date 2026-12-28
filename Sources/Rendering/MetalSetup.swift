import Cocoa
import MetalKit

extension Canvas {
    func setup() throws {
        let gpu = device!
        let mesh = try Data(contentsOf: resources.appendingPathComponent("Glass.bin"))
        let header = mesh.prefix(16).withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
        guard header.count == 4, header[3] == 1 else { throw CocoaError(.fileReadCorruptFile) }
        vertexCount = Int(header[0])
        shardCount = Int(header[1])
        frameCount = Int(header[2])
        posesOffset = 16 + 48 * vertexCount
        guard frameCount > 1, shardCount > 0, mesh.count == posesOffset + 32 * shardCount * frameCount else {
            throw CocoaError(.fileReadCorruptFile)
        }
        geometry = mesh.withUnsafeBytes {
            gpu.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }
        let source = try ShaderSource.load(from: resources)
        let lib = try gpu.makeLibrary(source: source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = lib.makeFunction(name: "plane")
        descriptor.fragmentFunction = lib.makeFunction(name: "scene")
        depthStencilPixelFormat = .depth32Float
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.fragmentFunction = lib.makeFunction(name: "discPlayer")
        discPipeline = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "discVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "discSurface")
        discBody = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "glassVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "discFragments")
        discShards = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "plane")
        descriptor.fragmentFunction = lib.makeFunction(name: "worldBackground")
        worldBackground = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "worldVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "worldSurface")
        worldTerrain = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "plane")
        descriptor.fragmentFunction = lib.makeFunction(name: "iceSky")
        iceSkyPipeline = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "iceVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "iceSurface")
        iceTerrain = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "scatter")
        descriptor.fragmentFunction = lib.makeFunction(name: "spark")
        let blend = descriptor.colorAttachments[0]!
        blend.isBlendingEnabled = true
        blend.sourceRGBBlendFactor = .sourceAlpha
        blend.destinationRGBBlendFactor = .one
        particles = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "impactVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "impactSurface")
        impactSparks = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "glassVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "glassSurface")
        blend.destinationRGBBlendFactor = .oneMinusSourceAlpha
        glass = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "caseVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "caseSurface")
        caseShell = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "chipVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "chipSurface")
        debris = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "bulletVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "bulletSurface")
        bullet = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "rearVaporVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "rearVaporSurface")
        rearVapor = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "plane")
        descriptor.fragmentFunction = lib.makeFunction(name: "lensPass")
        blend.isBlendingEnabled = false
        descriptor.depthAttachmentPixelFormat = .invalid
        focus = try gpu.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = lib.makeFunction(name: "ashVertex")
        descriptor.fragmentFunction = lib.makeFunction(name: "ashSurface")
        blend.isBlendingEnabled = true
        ash = try gpu.makeRenderPipelineState(descriptor: descriptor)
        let z = MTLDepthStencilDescriptor()
        z.depthCompareFunction = .less
        z.isDepthWriteEnabled = true
        depth = gpu.makeDepthStencilState(descriptor: z)
        z.isDepthWriteEnabled = false
        sparkDepth = gpu.makeDepthStencilState(descriptor: z)
        queue = gpu.makeCommandQueue()
        blank = gpu.makeTexture(
            descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))
        ashPhoto = try MTKTextureLoader(device: gpu).newTexture(
            URL: resources.appendingPathComponent("Wood_ash.jpg"),
            options: [.SRGB: false, .generateMipmaps: true])
        asphalt = try MTKTextureLoader(device: gpu).newTexture(
            URL: resources.appendingPathComponent("asphalt.jpg"),
            options: [.SRGB: false, .generateMipmaps: true])
        preferredFramesPerSecond = 60
        delegate = self
        registerForDraggedTypes([.fileURL])
    }
}
