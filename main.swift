import Cocoa
import MetalKit
import UniformTypeIdentifiers

let resources = Bundle.main.resourceURL!
final class Canvas: MTKView, MTKViewDelegate {
    var director = Director()
    var playbackPaused = false {
        didSet {
            guard oldValue != playbackPaused else {return}
            lastFrame = CACurrentMediaTime()
            _ = meter.snapshot()
        }
    }
    var demoDirector = false
    var transportBackup = Director()
    var sectionLabel = ""
    var glass: MTLRenderPipelineState!
    var ash: MTLRenderPipelineState!
    var caseShell: MTLRenderPipelineState!
    var debris: MTLRenderPipelineState!
    var impactSparks: MTLRenderPipelineState!
    var sparkDepth: MTLDepthStencilState!
    var bullet: MTLRenderPipelineState!
    var rearVapor: MTLRenderPipelineState!
    var inBreakdown = false
    var shortReplay: GlassReplay?
    var focus: MTLRenderPipelineState!
    var lens: MTLTexture?
    var lensDepth: MTLTexture?
    var geometry: MTLBuffer!
    var vertexCount = 0
    var posesOffset = 0
    var shardCount = 0
    var frameCount = 0
    var depth: MTLDepthStencilState!
    var replay = GlassReplay()
    var particles: MTLRenderPipelineState!
    var pipeline: MTLRenderPipelineState!
    var queue: MTLCommandQueue!
    let depthModel=AlbumDepth()
    var relief:MTLTexture?
    private let depthQueue=DispatchQueue(label:"ModernArt.coverDepth",qos:.utility)
    private var depthSource:Data?
    private var depthJob:Operation?
    var bullets = UserDefaults.standard.bool(forKey:"SlowGlassBullets") {
        didSet {
            guard bullets != oldValue else {return}
            UserDefaults.standard.set(bullets,forKey:"SlowGlassBullets")
            scheduleGlass()
        }
    }
    var discBullets=UserDefaults.standard.bool(forKey:"DiscBullets") {
        didSet {
            guard oldValue != discBullets else {return}
            UserDefaults.standard.set(discBullets,forKey:"DiscBullets")
            scheduleGlass()
        }
    }
    var discSpins=UserDefaults.standard.object(forKey:"DiscSpins") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(discSpins,forKey:"DiscSpins")
            // An active shot has already locked the predicted angle at contact.
            if discBullets && replay.waitRemaining == 0 {scheduleGlass()}
        }
    }
    var discSpinSpeed=UserDefaults.standard.object(forKey:"DiscSpinSpeed") as? Float ?? 1 {
        didSet {UserDefaults.standard.set(discSpinSpeed,forKey:"DiscSpinSpeed")}
    }
    var discTurnSpeed=UserDefaults.standard.object(forKey:"DiscTurnSpeed") as? Float ?? 1 {
        didSet {UserDefaults.standard.set(discTurnSpeed,forKey:"DiscTurnSpeed")}
    }
    private var spinRate:Float {discSpins ? GlassReplay.discSpinRate * discSpinSpeed : 0}
    private var turnRate:Float {discTurns ? GlassReplay.discTurnRate * discTurnSpeed : 0}
    var discTurns=UserDefaults.standard.bool(forKey:"DiscTurns") {
        didSet {
            UserDefaults.standard.set(discTurns,forKey:"DiscTurns")
            if !discTurns {discYaw=0; scheduleGlass()}
        }
    }
    var shotsEnabled:Bool {mode == 10 ? discBullets : bullets}
    private var discYaw:Float=0
    private(set) var caseView=JewelCaseView(JewelCaseView.Mode(rawValue:UserDefaults.standard.integer(forKey:"JewelCaseView")) ?? .rotate)
    var caseSpeed=UserDefaults.standard.object(forKey:"JewelCaseSpeed") as? Float ?? 1 {
        didSet {UserDefaults.standard.set(caseSpeed,forKey:"JewelCaseSpeed")}
    }
    private var angle:Float {caseView.angle}
    private var impactScan: MTLTexture?
    private var impactDisc: MTLTexture?
    private var impactFade:Float=0
    private var contactSpin:Float=0
    private var contactTurn:Float=0
    // Keep the trajectory and rewind consistent if a slider moves mid-shot.
    private var shotSpinRate:Float=0
    private var shotTurnRate:Float=0
    private func lockArtwork(){
        if mode==4 {caseView.beginShot(speed:caseSpeed)}
        impactScan = mode==4 ? backCover : nil
        impactDisc = mode==10 ? discTexture : nil
        impactFade = discFade
        shotSpinRate=spinRate
        shotTurnRate=turnRate
        let flight=GlassReplay.contact/GlassReplay.speed
        contactSpin=discAngle + flight*shotSpinRate
        contactTurn=discYaw + flight*shotTurnRate
        replay.lockFlight(orientation:mode==10 ? contactTurn : caseView.contactAngle,disc:mode==10)
    }
    func scheduleGlass(behind: Bool? = nil) {
        impactScan = nil
        impactDisc = nil
        replay.schedule(behind:behind,disc:mode==10)
    }
    // Predict the moving surface at contact once so the projectile flies straight.
    func fireGlass(behind: Bool,miss:Bool?=nil) {
        replay.restart(behind:behind,disc:mode==10,miss:miss)
        lockArtwork()
    }
    func stepGlass(_ dt: Float) {
        guard dt > 0 else {return}
        let bullets=shotsEnabled
        if bullets && replay.finished {scheduleGlass()}
        var approachRemainder:Float=0
        if !bullets || replay.waitRemaining > 0 {
            let elapsed = bullets ? min(dt,replay.waitRemaining) : dt
            if mode==10 {
                discAngle = (discAngle + elapsed * spinRate).truncatingRemainder(dividingBy:2 * .pi)
                if discTurns {discYaw = (discYaw + elapsed * turnRate).truncatingRemainder(dividingBy:2 * .pi)}
            } else {
                caseView.advance(elapsed,speed:caseSpeed)
            }
            if bullets && dt >= replay.waitRemaining {
                lockArtwork()
                if mode==4 {approachRemainder=dt-elapsed}
            }
        }
        if bullets {
            replay.step(dt)
            if approachRemainder>0 {replay.step(approachRemainder)}
            if mode==4 && replay.waitRemaining==0 {caseView.sampleShot(replay.time)}
            if mode==10 && replay.waitRemaining==0 {
                discAngle=contactSpin + replay.discOffset*shotSpinRate
                discYaw=contactTurn + replay.discOffset*shotTurnRate
            }
        }
    }
    func changeCaseView(_ choice:JewelCaseView.Mode? = nil,remember:Bool=true){
        if let choice {
            guard caseView.mode != choice else {return}
            caseView.select(choice)
        } else {
            caseView.flip()
        }
        if remember {UserDefaults.standard.set(caseView.mode.rawValue,forKey:"JewelCaseView")}
        scheduleGlass(behind:replay.fromBehind)
    }
    private var backCover:MTLTexture? {caseView.waitingForFront ? nil : loadedBack}
    var loadedBack: MTLTexture? {
        didSet {
            if oldValue == nil && loadedBack != nil {caseView.receivedBack()}
            if mode == 4 && bullets && replay.waitRemaining == 0 {
                impactScan=backCover
            }
        }
    }
    var cover: MTLTexture?
    var ashPhoto: MTLTexture!
    var asphalt: MTLTexture!
    var blank: MTLTexture!
    var iceSkyPipeline: MTLRenderPipelineState!
    var iceTerrain: MTLRenderPipelineState!
    var discBody: MTLRenderPipelineState!
    var discShards: MTLRenderPipelineState!
    var discPipeline: MTLRenderPipelineState!
    var discTexture: MTLTexture? {didSet {discFade=0}}
    var discAngle: Float = 0
    var discFade: Float = 0
    var worldBackground: MTLRenderPipelineState!
    var worldTerrain: MTLRenderPipelineState!
    var worldTime: Float = 0
    private(set) var depthFinished = false
    private var bordersFinished = false
    var worldReady: Bool {relief != nil && bordersFinished}
    private let depthCache = NSCache<NSData,AnyObject>()
    var iceView = 0
    var iceTime: Float = 0
    var mode = 0 { didSet {
        prepareDepth()
        if oldValue != mode {subviews.compactMap{$0 as? Caption}.first?.needsDisplay=true}
    } }
    var preview = true, hud = true, sync = false
    let meter = Meter()
    let layers = Layers()
    var job = Operation()
    var maps = [MTLTexture?](repeating:nil,count:4)
    var energy = SIMD4<Float>.zero
    var lastFrame = CACurrentMediaTime()
    var playback: (() -> (position:Float,duration:Float)?)?
    var burnTime:Float = 0
    var clock:Float = 0
    var phase:Float = 0
    var onLayers:(()->Void)?
    var dropped: ((Data)->Void)?
    func setup() throws {
        let gpu = device!
        let mesh = try Data(contentsOf: resources.appendingPathComponent("Glass.bin"))
        let header = mesh.prefix(16).withUnsafeBytes { Array($0.bindMemory(to:UInt32.self)) }
        guard header.count == 4, header[3] == 1 else {throw CocoaError(.fileReadCorruptFile)}
        vertexCount = Int(header[0]); shardCount = Int(header[1]); frameCount = Int(header[2])
        posesOffset = 16 + 48*vertexCount
        guard frameCount > 1, shardCount > 0, mesh.count == posesOffset + 32*shardCount*frameCount else {throw CocoaError(.fileReadCorruptFile)}
        geometry = mesh.withUnsafeBytes { gpu.makeBuffer(bytes:$0.baseAddress!,length:$0.count,options:.storageModeShared) }
        let source = try String(contentsOf: resources.appendingPathComponent("Scene.metal"),encoding:.utf8)
            + "\n" + String(contentsOf: resources.appendingPathComponent("KidA.metal"),encoding:.utf8)
            + "\n" + String(contentsOf: resources.appendingPathComponent("World.metal"),encoding:.utf8)
            + "\n" + String(contentsOf: resources.appendingPathComponent("Disc.metal"),encoding:.utf8)
        let lib = try gpu.makeLibrary(source:source,options:nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = lib.makeFunction(name:"plane")
        descriptor.fragmentFunction = lib.makeFunction(name:"scene")
        depthStencilPixelFormat = .depth32Float
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.fragmentFunction = lib.makeFunction(name:"discPlayer")
        discPipeline = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction=lib.makeFunction(name:"discVertex")
        descriptor.fragmentFunction=lib.makeFunction(name:"discSurface")
        discBody=try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction=lib.makeFunction(name:"glassVertex")
        descriptor.fragmentFunction=lib.makeFunction(name:"discFragments")
        discShards=try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction=lib.makeFunction(name:"plane")
        descriptor.fragmentFunction = lib.makeFunction(name:"worldBackground")
        worldBackground = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"worldVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"worldSurface")
        worldTerrain = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"plane")
        descriptor.fragmentFunction = lib.makeFunction(name:"iceSky")
        iceSkyPipeline = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"iceVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"iceSurface")
        iceTerrain = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"scatter")
        descriptor.fragmentFunction = lib.makeFunction(name:"spark")
        let blend = descriptor.colorAttachments[0]!
        blend.isBlendingEnabled = true
        blend.sourceRGBBlendFactor = .sourceAlpha
        blend.destinationRGBBlendFactor = .one
        particles = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"impactVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"impactSurface")
        impactSparks = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"glassVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"glassSurface")
        blend.destinationRGBBlendFactor = .oneMinusSourceAlpha
        glass = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"caseVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"caseSurface")
        caseShell = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"chipVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"chipSurface")
        debris = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"bulletVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"bulletSurface")
        bullet = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"rearVaporVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"rearVaporSurface")
        rearVapor = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"plane")
        descriptor.fragmentFunction = lib.makeFunction(name:"lensPass")
        blend.isBlendingEnabled = false
        descriptor.depthAttachmentPixelFormat = .invalid
        focus = try gpu.makeRenderPipelineState(descriptor:descriptor)
        descriptor.vertexFunction = lib.makeFunction(name:"ashVertex")
        descriptor.fragmentFunction = lib.makeFunction(name:"ashSurface")
        blend.isBlendingEnabled = true
        ash = try gpu.makeRenderPipelineState(descriptor:descriptor)
        let z = MTLDepthStencilDescriptor()
        z.depthCompareFunction = .less
        z.isDepthWriteEnabled = true
        depth = gpu.makeDepthStencilState(descriptor:z)
        z.isDepthWriteEnabled = false
        sparkDepth = gpu.makeDepthStencilState(descriptor:z)
        queue = gpu.makeCommandQueue()
        blank = gpu.makeTexture(descriptor:.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:1,height:1,mipmapped:false))
        ashPhoto = try MTKTextureLoader(device:gpu).newTexture(URL:resources.appendingPathComponent("Wood_ash.jpg"),options:[.SRGB:false,.generateMipmaps:true])
        asphalt = try MTKTextureLoader(device:gpu).newTexture(URL:resources.appendingPathComponent("asphalt.jpg"),options:[.SRGB:false,.generateMipmaps:true])
        preferredFramesPerSecond = 60
        delegate = self
        registerForDraggedTypes([.fileURL])
    }
    private func prepareDepth(){
        guard mode == 9,
              depthJob==nil,let source=depthSource,let gpu=device,cover != nil else {return}
        depthCache.totalCostLimit = 32*1024*1024
        if let cached=depthCache.object(forKey:source as NSData) as? MTLTexture {
            relief=cached
            depthFinished=true
            return
        }
        let task=Operation()
        depthJob=task
        depthQueue.async { [weak self,depthModel] in
            guard !task.isCancelled else {return}
            let map=autoreleasepool {try? depthModel.predict(source,device:gpu)}
            DispatchQueue.main.async { [weak self] in
                guard !task.isCancelled else {return}
                if let map {
                    self?.depthCache.setObject(map,forKey:source as NSData,cost:source.count+map.allocatedSize)
                }
                self?.depthFinished=true
                self?.relief=map
                self?.onLayers?()
            }
        }
    }
    func load(_ data:Data?) {
        cover = data.flatMap { try? MTKTextureLoader(device:device!).newTexture(data:$0,options:[.SRGB:false,.generateMipmaps:true]) }
        depthJob?.cancel()
        depthJob=nil
        depthSource=data
        bordersFinished=false
        depthFinished=false
        worldTime=0
        relief=nil
        prepareDepth()
        job.cancel()
        maps = Array(repeating:nil,count:4)
        clock = 0; phase = 0
        guard let data,cover != nil,let gpu = device else {return}
        let task = Operation()
        job = task
        layers.queue.async { [layers,weak self] in
            guard !task.isCancelled else {return}
            autoreleasepool {
                layers.generate(data,device:gpu,task:task) { index,texture in
                    DispatchQueue.main.async { [weak self] in
                        guard !task.isCancelled else {return}
                        self?.maps[index] = texture
                        self?.onLayers?()
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard !task.isCancelled else {return}
                self?.bordersFinished=true
                self?.onLayers?()
            }
        }
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation { .copy }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard let url = NSURL(from:sender.draggingPasteboard) as URL?, url.isFileURL,
              let data = try? Data(contentsOf:url), NSImage(data:data) != nil else {return false}
        dropped?(data); return true
    }
    func mtkView(_ view:MTKView,drawableSizeWillChange size:CGSize){}
    func draw(in view:MTKView) {
        guard let pass = currentRenderPassDescriptor, let image = currentDrawable,
              let cmd = queue.makeCommandBuffer() else {return}
        let renderLens = mode == 4 || mode == 6 || mode == 7 || mode == 10
        if renderLens {
            if lens?.width != image.texture.width || lens?.height != image.texture.height {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:colorPixelFormat,width:image.texture.width,height:image.texture.height,mipmapped:false)
                d.storageMode = .private; d.usage = [.renderTarget,.shaderRead]
                lens = device!.makeTexture(descriptor:d)
                d.pixelFormat = .depth32Float
                lensDepth = device!.makeTexture(descriptor:d)
            }
            pass.colorAttachments[0].texture = lens
            pass.depthAttachment.texture = lensDepth
            pass.depthAttachment.storeAction = .store
        }
        let now = CACurrentMediaTime()
        let demo = demoDirector || (preview && !sync)
        let frozen = playbackPaused
        let dt:Float = frozen ? 0 : Float(min(0.08,now-lastFrame)); lastFrame = now
        let (live,raw) = meter.snapshot()
        if !frozen {
            clock += dt
            if mode == 8 {iceTime += dt}
            if mode == 7 {burnTime += dt}
            let pulse = exp(-clock.truncatingRemainder(dividingBy:0.61)*10)
            let levels:SIMD4<Float> = demo ? SIMD4(pulse,0.5+0.4*sin(clock*2),0.4+0.4*sin(clock*17),pulse) : (sync ? live : .zero)
            director.step(dt,raw:sync ? raw : .zero,hit:live.x == 1 && sync,demo:demo)
            let label = (demo ? "DEMO  /  " : "") + director.label
            if label != sectionLabel {
                sectionLabel = label
                if mode == 6 {onLayers?()}
            }
            energy.x = max(levels.x,energy.x*exp(-dt*7))
            energy.y += (levels.y-energy.y)*(1-exp(-dt*5))
            energy.z = max(levels.z,energy.z*exp(-dt*18))
            energy.w = max(levels.w,energy.w*exp(-dt*9))
            phase += dt*(0.075+0.032*energy.x)
        }
        var u:[Float] = [Float(drawableSize.width),Float(drawableSize.height),clock,energy.x,Float(mode),cover == nil ? 1:0,hud ? 1:0,
                         energy.y,energy.z,energy.w,maps[1] == nil ? 0:1,maps[3] == nil ? 0:1,phase]
        u += director.uniforms
        // A compact cut of the same shot plays once on entering a breakdown.
        if !frozen {
            let breakdown = mode == 6 && director.section == .breakdown
            if breakdown && !inBreakdown {shortReplay = GlassReplay(behind:Bool.random())}
            inBreakdown = breakdown
            if mode != 6 || shortReplay?.finished == true {shortReplay = nil}
            if mode == 4 || mode == 10 { stepGlass(dt) }
            let cutSpeed:Float = shortReplay.map { $0.time < $0.clearance ? 1 : 3.3 } ?? 1
            shortReplay?.step(dt*cutSpeed,once:true)
        }
        let glassMode = mode == 4 || mode == 10 || (mode == 6 && shortReplay != nil)
        let shot = shortReplay?.time ?? (glassMode ? (shotsEnabled ? replay.time : 0) : -1)
        let target = shortReplay?.target ?? replay.target
        u[18] = 0
        if mode == 7 {
            // Reserve the lyric column from frame one, independent of lookup state.
            let aspect=u[0]/min(u[0],u[1])
            u[10] = 0.156*aspect
            u[11] = min(1.26,0.75*aspect)
            let song=playback?()
            u[2] = song?.position ?? burnTime
            u[12] = song?.duration ?? 0
        }
        let inShot = mode == 4 && bullets && replay.waitRemaining == 0
        let scan = inShot ? impactScan : backCover
        let rearImpact = inShot && cos(caseView.contactAngle)<0 && scan != nil
        if glassMode {
            u[4] = 4; u[2] = shot
            u[10] = mode == 4 ? angle : 0
            u[11] = mode == 4 && scan != nil ? 1:0
        }
        u += [shot-3.23,Float(shardCount),Float(frameCount),shot,3.5,Float(vertexCount),target.x,target.y]
        u.append(Float(shortReplay?.seed ?? replay.seed))
        let impact = GlassReplay.contact
        let projectile = shortReplay?.projectileTime ?? (shotsEnabled ? replay.projectileTime : 0)
        u.append(projectile)
        let behind = shortReplay?.fromBehind ?? replay.fromBehind
        // A back-facing print has its own right-handed local frame.
        let discShot = mode==10 && discBullets && replay.waitRemaining==0
        let orientation:Float = mode == 10 ? (discShot ? contactTurn : discYaw) : (inShot ? caseView.contactAngle : (mode == 4 ? angle : 0))
        let yaw = atan2(-sin(orientation),cos(orientation))
        let faceYaw = cos(yaw) < 0 ? yaw + (yaw < 0 ? Float.pi : -Float.pi) : yaw
        let launch = shortReplay?.launchVector ?? replay.launchVector
        let throughHole=discShot && replay.throughHole
        u += [behind ? 1:0,launch.x,launch.y,launch.z,mode == 4 ? replay.idlePhase : 0,GlassReplay.shardDepth]
        u.append(rearImpact ? 1:0)
        u.append(faceYaw)
        u.append(mode==10 ? 1:0)
        u.append(cos(yaw)<0 ? 1:0)
        // The bullet stays in the contact frame. Only the rotating body and
        // the fragments receive the additional angular displacement.
        u.append(discShot ? (discAngle-contactSpin)*(cos(yaw)<0 ? -1:1) : 0)
        u.append(discShot ? contactTurn-discYaw : (inShot ? caseView.fragmentYaw(shot) : 0))
        u.append(inShot ? 1:0)
        u.append(throughHole ? 1:0)
        if mode == 10 {
            if discTexture != nil && !discShot {discFade=playbackPaused ? 1 : min(1,discFade+dt*2.5)}
            u[10]=discShot ? impactFade : discFade
            u[12]=discShot ? contactSpin : discAngle
        }
        if mode == 8 {u[10]=Float(iceView); u[12]=iceTime}
        let world = mode == 9 && cover != nil
        if world {
            if worldReady {worldTime += dt}
            u[11]=maps[3] != nil ? 1:0
            u[12]=worldTime
        }
        guard let encoder = cmd.makeRenderCommandEncoder(descriptor:pass) else {return}
        encoder.setRenderPipelineState(mode == 10 ? discPipeline : (world ? worldBackground : (mode == 8 ? iceSkyPipeline : pipeline)))
        encoder.setFragmentTexture(cover ?? blank,index:0)
        for i in maps.indices {encoder.setFragmentTexture(maps[i] ?? blank,index:i+1)}
        if mode == 10 {encoder.setFragmentTexture((discShot ? impactDisc : discTexture) ?? blank,index:1)}
        encoder.setFragmentBytes(&u,length:u.count*4,index:0)
        encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        if world {
            encoder.setRenderPipelineState(worldTerrain)
            encoder.setDepthStencilState(depth)
            encoder.setVertexTexture(relief ?? cover,index:0)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:224*224*6)
        } else if mode == 8 {
            encoder.setRenderPipelineState(iceTerrain)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:80*40*6,instanceCount:36)
        }
        if !glassMode && mode == 6 && u[15]+u[16] > 0.001 {
            encoder.setRenderPipelineState(particles)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.setVertexTexture(cover ?? blank,index:0)
            encoder.drawPrimitives(type:.point,vertexStart:0,vertexCount:160*160)
        }
        if mode == 10 && (throughHole || shot < impact) {
            encoder.setRenderPipelineState(discBody)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:256*4*6)
        } else if mode == 7 || (glassMode && shot < impact) {
            encoder.setRenderPipelineState(caseShell)
            encoder.setFragmentTexture(scan ?? blank,index:1)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:36)
        } else if glassMode {
            encoder.setRenderPipelineState(mode == 10 ? discShards : glass)
            if rearImpact,let scan {encoder.setFragmentTexture(scan,index:0)}
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.setVertexBuffer(geometry,offset:16,index:1)
            encoder.setVertexBuffer(geometry,offset:posesOffset,index:2)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:vertexCount)
            if shot >= impact {
                encoder.setRenderPipelineState(debris)
                encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:12*2400)
            }
        }
        let outgoingWake=discShot && !behind && shot>0 && (throughHole || shot<impact+6.5)
        if outgoingWake || (glassMode && shot > 0 && (shortReplay ?? replay).rearWakeVisible) {
            encoder.setRenderPipelineState(rearVapor)
            encoder.setDepthStencilState(sparkDepth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:(outgoingWake ? 336 : (throughHole ? 189 : 84))*6)
        }
        if glassMode && shot > 0 && (!behind || throughHole || shot >= impact) && (mode==10 || behind || projectile < impact+7.5) {
            encoder.setRenderPipelineState(bullet)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:48*16*6)
        }
        if glassMode && !throughHole && shot >= impact && shot < impact+1.65 {
            encoder.setRenderPipelineState(impactSparks)
            encoder.setDepthStencilState(sparkDepth)
            encoder.setVertexBytes(&u,length:u.count*4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6*156)
        }
        encoder.endEncoding()
        if renderLens {
            let post = MTLRenderPassDescriptor()
            post.colorAttachments[0].texture = image.texture
            post.colorAttachments[0].storeAction = .store
            guard let fx = cmd.makeRenderCommandEncoder(descriptor:post) else {return}
            fx.setRenderPipelineState(focus)
            fx.setFragmentTexture(lens,index:0)
            fx.setFragmentTexture(lensDepth,index:1)
            fx.setFragmentTexture(asphalt,index:2)
            fx.setFragmentTexture(ashPhoto,index:3)
            fx.setFragmentBytes(&u,length:u.count*4,index:0)
            fx.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
            if mode == 7 {
                fx.setRenderPipelineState(ash)
                fx.setVertexBytes(&u,length:u.count*4,index:0)
                fx.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6,instanceCount:780)
            }
            fx.endEncoding()
        }
        cmd.present(image); cmd.commit()
    }
}

// The lyric layer stays available in the clean, controls-hidden view.
final class Caption: NSView {
    private var previous = [String]()
    private var animation:CADisplayLink?
    private var start:CFTimeInterval=0
    private var progress:CGFloat=1
    var rows = [String]() {
        didSet {
            guard rows != oldValue else {return}
            animation?.invalidate()
            animation=nil
            previous=[]
            progress=1
            needsDisplay=true
            guard oldValue.count>1, rows.first==oldValue[1],
                  !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  (superview as? Canvas)?.playbackPaused != true else {return}
            previous=oldValue
            progress=0
            start=CACurrentMediaTime()
            let link=displayLink(target:self,selector:#selector(advance(_:)))
            animation=link
            link.add(to:.main,forMode:.common)
        }
    }
    @objc private func advance(_ link:CADisplayLink) {
        let t=max(0,min(1,(link.targetTimestamp-start)/0.36))
        progress=t*t*(3-2*t)
        if t>=1 {
            link.invalidate()
            animation=nil
            previous=[]
        }
        needsDisplay=true
    }
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func draw(_ dirtyRect:NSRect) {
        guard let current=rows.first else {return}
        let side=(superview as? Canvas)?.mode == 7
        let width=bounds.width*(side ? 0.325:0.9)
        let base=side ? min(39,max(17,bounds.width*0.025),bounds.height*0.046)
                      : min(46,max(21,bounds.width*0.03),bounds.height*0.052)
        let scales:[CGFloat]=[1,0.81,0.71,0.63]
        let opacity:[CGFloat]=side ? [1,0.79,0.64,0.49]:[1,0.72,0.51,0.34]
        // Slot centers are independent of text length, wrapping and animation.
        let offsets:[CGFloat]=side ? [0,2.14,3.94,5.54]:[0,1.45,2.66,3.74]
        let mountains=(superview as? Canvas)?.mode == 8
        let anchor=mountains ? bounds.height*0.79 : bounds.midY+(side ? 2.44*base:0)
        let options:NSString.DrawingOptions=[.usesLineFragmentOrigin,.usesFontLeading]
        NSGraphicsContext.saveGraphicsState()
        defer {NSGraphicsContext.restoreGraphicsState()}
        if side {
            let shadow=NSShadow()
            shadow.shadowColor=NSColor.black.withAlphaComponent(0.75)
            shadow.shadowOffset=NSSize(width:base*0.23,height:-base*0.87)
            shadow.shadowBlurRadius=base*0.34
            shadow.set()
        } else if mountains || (superview as? Canvas)?.mode == 9 {
            let shadow=NSShadow()
            shadow.shadowColor=NSColor.black
            shadow.shadowOffset=NSSize(width:0,height:-base*0.06)
            shadow.shadowBlurRadius=base*0.12
            shadow.set()
        }
        func drawLine(_ words:String,slot:Int,fade:CGFloat,rise:CGFloat=0) {
            guard fade>0 else {return}
            let alpha=fade*(opacity[slot]+rise*(1-opacity[slot]))
            let scale=scales[slot]+rise*(1-scales[slot])
            let y=anchor-base*offsets[slot]*(1-rise)
            func text(_ pt:CGFloat)->NSAttributedString {
                NSAttributedString(string:words,attributes:[.font:NSFont.systemFont(ofSize:pt,weight:.semibold),
                    .foregroundColor:NSColor.white.withAlphaComponent(alpha)])
            }
            let fit=min(1,width/max(1,text(base).size().width))
            let line=text(base*(side ? max(0.81,fit):fit))
            let box=NSSize(width:width+1,height:1000)
            let h=ceil(line.boundingRect(with:box,options:options).height)+2
            let transform=NSAffineTransform()
            transform.translateX(by:side ? bounds.width*0.045:bounds.midX,yBy:y)
            transform.scale(by:scale*min(1,2.06*base/h))
            NSGraphicsContext.saveGraphicsState()
            transform.concat()
            if side {line.draw(with:NSRect(x:0,y:-h/2,width:box.width,height:h),options:options,context:nil)}
            else {line.draw(at:NSPoint(x:-line.size().width/2,y:-line.size().height/2))}
            NSGraphicsContext.restoreGraphicsState()
        }
        // Fade the previous words in place. Only the promoted line travels.
        if let old=previous.first {
            drawLine(old,slot:0,fade:max(0,1-progress*2.4))
            for i in 2..<max(2,min(previous.count,4)) {
                drawLine(previous[i],slot:i,fade:max(0,1-progress*2))
            }
        }
        for i in 1..<min(rows.count,4) {
            drawLine(rows[i],slot:i,fade:max(0,progress*2-1))
        }
        drawLine(current,slot:1,fade:1,rise:progress)
    }
}

final class ArtworkIndicator:NSStackView {
    private let result=NSTextField(labelWithString:"")
    private let source=NSTextField(labelWithString:"")
    init(_ name:String){
        super.init(frame:.zero)
        orientation = .vertical
        alignment = .leading
        spacing=2
        edgeInsets=NSEdgeInsets(top:6,left:10,bottom:6,right:10)
        wantsLayer=true
        layer?.backgroundColor=NSColor.black.withAlphaComponent(0.78).cgColor
        layer?.cornerRadius=7
        let title=NSTextField(labelWithString:name)
        title.font = .systemFont(ofSize:12,weight:.semibold)
        title.textColor = .white
        result.font = .systemFont(ofSize:11,weight:.semibold)
        source.font = .systemFont(ofSize:11)
        source.textColor = .init(white:0.82,alpha:1)
        let row=NSStackView(views:[title,result])
        row.spacing=6
        row.alignment = .firstBaseline
        addArrangedSubview(row)
        addArrangedSubview(source)
        widthAnchor.constraint(equalToConstant:200).isActive=true
        source.widthAnchor.constraint(lessThanOrEqualToConstant:180).isActive=true
        source.lineBreakMode = .byTruncatingTail
    }
    required init?(coder:NSCoder){fatalError()}
    func show(_ state:String,_ detail:String,_ color:NSColor = .lightGray){
        result.stringValue=state
        result.textColor=color
        source.stringValue=detail
    }
    func update(_ loader:BackCover,_ album:CoverAlbum?){
        guard let album else {show("—","No album selected");return}
        let provider=loader.provider.rawValue
        let state=loader.status(for:album)
        switch state {
        case .downloaded: show("✓ Downloaded",provider,.systemGreen)
        case .cached: show(loader.provider == .local ? "✓ Loaded":"✓ Cached",provider,.systemGreen)
        case .loading,.downloading: show(state.label,provider,.systemYellow)
        case .retrying(let reason,let seconds): show("Retry in \(seconds)s",reason,.systemYellow)
        case .missing: show("Not found","No matching image",.systemOrange)
        case .failed(let reason): show("Failed",reason,.systemRed)
        case .idle: show("Waiting","Album lookup")
        }
    }
}

final class App:NSObject,NSApplicationDelegate {
    let win = NSWindow(contentRect:NSMakeRect(0,0,1020,720),styleMask:[.resizable,.closable,.miniaturizable,.titled,.fullSizeContentView],backing:.buffered,defer:false)
    let canvas = Canvas(frame:.zero,device:MTLCreateSystemDefaultDevice())
    let lyrics = Lyrics()
    let frontIndicator=ArtworkIndicator("Front cover")
    let backIndicator=ArtworkIndicator("Back cover")
    let discIndicator=ArtworkIndicator("CD art")
    lazy var artStatus=NSStackView(views:[frontIndicator,backIndicator,discIndicator])
    let discogsCredit=NSButton(title:"Data provided by Discogs.",target:nil,action:nil)
    var activeScan:BackCover? {canvas.mode==4 ? backCovers : canvas.mode==10 ? discScans : nil}
    @objc func openDiscogs(){
        if let link=activeScan?.releaseLink {NSWorkspace.shared.open(link)}
    }
    func configureDiscogs(){
        let alert=NSAlert()
        alert.messageText="Discogs artwork fallback"
        alert.informativeText="Enter a personal access token from Discogs Settings → Developers. The token stays in memory until you quit. Leave blank to disable Discogs."
        let input=NSSecureTextField(frame:NSRect(x:0,y:0,width:310,height:24))
        alert.accessoryView=input
        alert.addButton(withTitle:"Apply")
        alert.addButton(withTitle:"Cancel")
        alert.window.initialFirstResponder=input
        alert.beginSheetModal(for:win){ [weak self] response in
            guard let self,response == .alertFirstButtonReturn else {return}
            let value=input.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            guard value.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-" || $0=="_")}) else {NSSound.beep();return}
            for loader in [self.backCovers,self.discScans] {
                loader.setDiscogsToken(value.isEmpty ? nil:value)
            }
            self.refresh()
        }
    }
    func chooseArtwork(){
        guard let album,let loader=activeScan,!custom else {NSSound.beep();return}
        let panel=NSOpenPanel()
        panel.title="Choose "+(canvas.mode==4 ? "back cover":"CD art")+" for "+album.title
        panel.allowedContentTypes=[.image]
        panel.beginSheetModal(for:win){ [weak self] response in
            guard response == .OK,let url=panel.url,let self else {return}
            do {
                try loader.setLocal(Data(contentsOf:url),for:album)
                self.refresh()
            } catch {self.win.presentError(error)}
        }
    }
    var showArtStatus=true
    func updateArtStatus(){
        discogsCredit.isHidden = activeScan?.releaseLink == nil
        artStatus.isHidden = !canvas.hud || !showArtStatus
        if custom || (canvas.cover != nil && !usingFrontScan) {
            frontIndicator.show("✓ Loaded",custom ? "Local file":"Now Playing",.systemGreen)
        } else if usingFrontScan && canvas.cover == nil {
            frontIndicator.show("Failed","Could not display image",.systemRed)
        } else {
            frontIndicator.update(frontCovers,album)
        }
        if custom {
            backIndicator.show("Off","Custom artwork")
            discIndicator.show("Off","Custom artwork")
        } else {
            backIndicator.update(backCovers,album)
            discIndicator.update(discScans,album)
        }
    }
    private let releaseSearch=BackCover.ReleaseSearch()
    lazy var frontCovers=BackCover(.front,search:releaseSearch)
    lazy var backCovers=BackCover(.back,search:releaseSearch)
    lazy var discScans=BackCover(.disc,search:releaseSearch)
    private var usingFrontScan=false
    private let discQueue=DispatchQueue(label:"ModernArt.disc",qos:.userInitiated)
    private var discRevision=0
    func loadDisc(_ data:Data?) {
        discRevision+=1
        let token=discRevision
        guard let data,let gpu=canvas.device else {canvas.discTexture=nil;return}
        discQueue.async { [weak self] in
            let texture=try? MTKTextureLoader(device:gpu).newTexture(data:data,options:[.SRGB:false,.generateMipmaps:true])
            DispatchQueue.main.async {
                guard let self,self.discRevision==token else {return}
                self.canvas.discTexture=texture
                self.discStatus()
            }
        }
    }
    func discStatus(){
        guard canvas.mode==10 else {return}
        let state=canvas.discTexture == nil ? "REFLECTIVE" : discScans.discs.count>1 ? "N  NEXT DISC" : "CD SCAN"
        status.stringValue="SPINNING CD   /   "+state+(canvas.playbackPaused ? "    PAUSED":"")
    }
    let backPrint=BackPrint()
    let speedSlider=NSSlider(value:1,minValue:0.25,maxValue:4,target:nil,action:nil)
    let speedLabel=NSTextField(labelWithString:"")
    let spinSlider=NSSlider(value:1,minValue:0.25,maxValue:4,target:nil,action:nil)
    let spinLabel=NSTextField(labelWithString:"")
    let caseSelector=NSSegmentedControl(labels:["Rotate","Front","Back"],trackingMode:.selectOne,target:nil,action:nil)
    let rotateBackButton=NSButton(title:"Rotate back ↻",target:nil,action:nil)
    var album:CoverAlbum?
    let caption = Caption()
    let controls = PlaybackBar(frame:.zero)
    private let commands=DispatchQueue(label:"ModernArt.playback")
    private var nextHoleFromBehind=true
    let spinButton=NSButton(title:"Spin on",target:nil,action:nil)
    let turnButton=NSButton(title:"Rotate off",target:nil,action:nil)
    let bulletButton = NSButton(title:"Bullet off",target:nil,action:nil)
    let lyricsButton = NSButton(title:"Lyrics on",target:nil,action:nil)
    let title = NSTextField(labelWithString:"Modern Art")
    let artist = NSTextField(labelWithString:"Play a track or drop a cover here")
    let status = NSTextField(labelWithString:"MODERN ART   /   PREVIEW")
    let modes = NSPopUpButton(frame:.zero,pullsDown:false)
    let button = NSButton(title:"Enable beat sync",target:nil,action:nil)
    var playbackStream: Process?
    var playbackRevision = 0
    var process: Process?
    var previewOnly = false
    var previous:Data?, custom = false, track = ""
    func applicationDidFinishLaunching(_ notification:Notification) {
        do { try canvas.setup() } catch { NSLog("%@",String(describing:error)); NSApp.terminate(nil);return }
        canvas.playback = { [weak self] in self?.lyrics.playback }
        win.title = "Modern Art"; win.titleVisibility = .hidden; win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true; win.minSize = NSMakeSize(680,480)
        win.appearance = NSAppearance(named:.darkAqua)
        win.contentView = canvas
        title.font = .systemFont(ofSize:29,weight:.semibold)
        artist.font = .systemFont(ofSize:15); artist.textColor = .lightGray
        status.font = .monospacedSystemFont(ofSize:12,weight:.medium)
        artStatus.orientation = .horizontal
        artStatus.spacing=6
        artStatus.toolTip="A • Toggle status   U • Choose local artwork   Shift-U • Clear override   K • Discogs token"
        discogsCredit.target=self
        discogsCredit.action=#selector(openDiscogs)
        discogsCredit.bezelStyle = .inline
        discogsCredit.controlSize = .small
        frontCovers.onState = { [weak self] in self?.updateArtStatus() }
        backCovers.onState = { [weak self] in self?.updateArtStatus() }
        discScans.onState = { [weak self] in self?.updateArtStatus() }
        updateArtStatus()
        modes.addItems(withTitles:["1   Orbit","2   Kaleidoscope","3   Liquid","4   Living cover","5   Jewel Case","6   Infinite zoom","7   Director","8   Slow burn","9   Kid A","0   Living Worlds","S   Spinning CD"])
        modes.target = self; modes.action = #selector(change); modes.selectItem(at:6)
        canvas.mode = 6
        canvas.demoDirector = CommandLine.arguments.contains("--demo")
        canvas.onLayers = { [weak self] in self?.refresh() }
        modes.toolTip = "D previews all seven Director sections. Enable beat sync for live analysis. Press H to hide controls and F for full screen."
        button.target = self; button.action = #selector(toggle)
        lyricsButton.title=lyrics.enabled ? "Lyrics on":"Lyrics off"
        for (slider,label) in [(speedSlider,speedLabel),(spinSlider,spinLabel)] {
            slider.target=self
            slider.action=#selector(changeSpeed(_:))
            slider.isContinuous=true
            slider.numberOfTickMarks=16
            slider.allowsTickMarkValuesOnly=true
            label.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        }
        speedSlider.toolTip="Rotation speed. 1× is one turn every 20 seconds."
        spinSlider.toolTip="CD spin speed. 1× is one revolution every 8 seconds."
        speedSlider.setAccessibilityLabel("Rotation speed")
        spinSlider.setAccessibilityLabel("CD spin speed")
        caseSelector.target=self
        caseSelector.action=#selector(selectCaseView)
        caseSelector.toolTip="Rotate continuously or hold the front or back in view. X flips sides."
        rotateBackButton.target=self
        rotateBackButton.action=#selector(rotateBack)
        rotateBackButton.toolTip="O • Rotate the back scan clockwise and remember this correction"
        backPrint.display = { [weak self] image in
            guard let self,let gpu=self.canvas.device else {return}
            self.canvas.loadedBack=image.flatMap {try? MTKTextureLoader(device:gpu).newTexture(cgImage:$0,options:[.SRGB:false,.generateMipmaps:true])}
            self.updateBulletButton()
        }
        spinButton.target=self; spinButton.action=#selector(toggleSpin)
        spinButton.toolTip="I • Spin the disc around its center"
        turnButton.target=self; turnButton.action=#selector(toggleTurn)
        turnButton.toolTip="T • Turn the disc around its vertical axis"
        bulletButton.target=self; bulletButton.action=#selector(toggleBullet)
        bulletButton.toolTip="P • Toggle automatic shots. M alternates center-hole shots. Shift-B fires from behind, Shift-V from the front."
        lyricsButton.target=self; lyricsButton.action=#selector(toggleLyrics)
        lyricsButton.toolTip="L • Toggle timed lyrics. Sends title and artist to LRCLIB."
        lyrics.onRows = { [weak self] rows in self?.caption.rows=rows }
        lyrics.onState = { [weak self] state in self?.lyricsButton.title=state }
        controls.send = { [weak self] args in
            self?.commands.async {
                let action=Process()
                action.executableURL=URL(fileURLWithPath:"/usr/bin/perl")
                action.arguments=[resources.path+"/mediaremote-adapter.pl",resources.path+"/MediaRemoteAdapter.framework"]+args
                do {try action.run(); action.waitUntilExit()}
                catch {NSLog("Playback command failed: %@",error.localizedDescription)}
            }
        }
        _ = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in
            if self?.backCovers.needsRefresh==true || self?.discScans.needsRefresh==true {self?.refresh()}
        }
        _ = Timer.scheduledTimer(withTimeInterval:0.05,repeats:true) { [weak self] _ in
            guard let self else {return}
            self.lyrics.tick()
            self.controls.tick(self.lyrics.playback)
        }
        for item in [caption,title,artist,status,artStatus,discogsCredit,modes,button,lyricsButton,bulletButton,spinButton,turnButton,caseSelector,speedSlider,speedLabel,spinSlider,spinLabel,rotateBackButton,controls] as [NSView] {
            item.translatesAutoresizingMaskIntoConstraints = false; canvas.addSubview(item)
        }
        for item in [title,artist] {
            item.lineBreakMode = .byTruncatingTail
            item.leadingAnchor.constraint(equalTo:canvas.leadingAnchor,constant:32).isActive = true
            item.trailingAnchor.constraint(lessThanOrEqualTo:modes.leadingAnchor,constant:-18).isActive = true
        }
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        NSLayoutConstraint.activate([
            caption.centerYAnchor.constraint(equalTo:canvas.centerYAnchor),
            caption.heightAnchor.constraint(equalTo:canvas.heightAnchor),
            caption.leadingAnchor.constraint(equalTo:canvas.leadingAnchor),
            caption.trailingAnchor.constraint(equalTo:canvas.trailingAnchor),
            lyricsButton.leadingAnchor.constraint(equalTo:canvas.leadingAnchor,constant:32),
            lyricsButton.centerYAnchor.constraint(equalTo:status.centerYAnchor),
            status.leadingAnchor.constraint(greaterThanOrEqualTo:lyricsButton.trailingAnchor,constant:10),
            status.trailingAnchor.constraint(lessThanOrEqualTo:button.leadingAnchor,constant:-10),
            controls.leadingAnchor.constraint(equalTo:canvas.leadingAnchor,constant:24),
            controls.trailingAnchor.constraint(equalTo:canvas.trailingAnchor,constant:-24),
            controls.bottomAnchor.constraint(equalTo:canvas.bottomAnchor,constant:-16),
            artist.bottomAnchor.constraint(equalTo:controls.topAnchor,constant:-10),
            title.bottomAnchor.constraint(equalTo:artist.topAnchor,constant:-4),
            spinButton.trailingAnchor.constraint(equalTo:turnButton.leadingAnchor,constant:-6),
            spinButton.centerYAnchor.constraint(equalTo:turnButton.centerYAnchor),
            turnButton.trailingAnchor.constraint(equalTo:bulletButton.leadingAnchor,constant:-6),
            turnButton.centerYAnchor.constraint(equalTo:bulletButton.centerYAnchor),
            spinSlider.trailingAnchor.constraint(equalTo:speedSlider.trailingAnchor),
            spinSlider.bottomAnchor.constraint(equalTo:speedSlider.topAnchor,constant:-4),
            spinSlider.widthAnchor.constraint(equalTo:speedSlider.widthAnchor),
            spinLabel.trailingAnchor.constraint(equalTo:spinSlider.leadingAnchor,constant:-8),
            spinLabel.centerYAnchor.constraint(equalTo:spinSlider.centerYAnchor),
            speedSlider.trailingAnchor.constraint(equalTo:bulletButton.trailingAnchor),
            speedSlider.bottomAnchor.constraint(equalTo:bulletButton.topAnchor,constant:-8),
            speedSlider.widthAnchor.constraint(equalToConstant:160),
            speedLabel.trailingAnchor.constraint(equalTo:speedSlider.leadingAnchor,constant:-8),
            speedLabel.centerYAnchor.constraint(equalTo:speedSlider.centerYAnchor),
            caseSelector.trailingAnchor.constraint(equalTo:bulletButton.leadingAnchor,constant:-6),
            caseSelector.centerYAnchor.constraint(equalTo:bulletButton.centerYAnchor),
            rotateBackButton.trailingAnchor.constraint(equalTo:caseSelector.leadingAnchor,constant:-6),
            rotateBackButton.centerYAnchor.constraint(equalTo:bulletButton.centerYAnchor),
            bulletButton.trailingAnchor.constraint(equalTo:modes.trailingAnchor),
            bulletButton.bottomAnchor.constraint(equalTo:modes.topAnchor,constant:-8),
            modes.trailingAnchor.constraint(equalTo:canvas.trailingAnchor,constant:-32),
            modes.bottomAnchor.constraint(equalTo:controls.topAnchor,constant:-18),
            discogsCredit.centerXAnchor.constraint(equalTo:status.centerXAnchor),
            discogsCredit.topAnchor.constraint(equalTo:artStatus.bottomAnchor,constant:4),
            artStatus.widthAnchor.constraint(lessThanOrEqualTo:canvas.widthAnchor,constant:-32),
            artStatus.centerXAnchor.constraint(equalTo:status.centerXAnchor),
            artStatus.topAnchor.constraint(equalTo:status.bottomAnchor,constant:8),
            status.centerXAnchor.constraint(equalTo:canvas.centerXAnchor),
            status.topAnchor.constraint(equalTo:canvas.topAnchor,constant:34),
            button.trailingAnchor.constraint(equalTo:modes.trailingAnchor),
            button.centerYAnchor.constraint(equalTo:status.centerYAnchor)])
        canvas.dropped = { [weak self] data in
            guard let self else {return}
            self.usingFrontScan=false; self.canvas.load(data); self.custom = self.canvas.cover != nil; self.refresh()
        }
        NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [self] event in
            if let sheet=win.attachedSheet {
                if event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="v",
                   let editor=sheet.firstResponder as? NSTextView {
                    editor.paste(nil)
                    return nil
                }
                return event
            }
            let key = event.charactersIgnoringModifiers ?? ""
            if event.modifierFlags.contains(.command) {
                if key=="q" || key=="w" { NSApp.terminate(nil); return nil }
                return event
            }
            switch key {
            case "1","2","3","4","5","6","7","8","9": modes.selectItem(at:Int(key)!-1); change()
            case "s": modes.selectItem(at:10); change()
            case "n" where canvas.mode==10: discScans.nextDisc { [weak self] in self?.loadDisc($0) }
            case "0": modes.selectItem(at:9); change()
            case "c" where canvas.mode == 8:
                canvas.iceView = (canvas.iceView+1)%5
                refresh()
            case "m" where canvas.mode==10, "B" where canvas.mode==10, "V" where canvas.mode==10:
                canvas.discBullets=true
                let rear=key=="m" ? nextHoleFromBehind : key=="B"
                canvas.fireGlass(behind:rear,miss:true)
                nextHoleFromBehind = !rear
                refresh()
            case "b","v","g":
                if canvas.mode==10 {canvas.discBullets=true}
                else {canvas.bullets=true; modes.selectItem(at:4); change()}
                canvas.fireGlass(behind:key=="g" ? (canvas.mode==10 ? Bool.random() : canvas.replay.fromBehind) : key=="b")
                refresh()
            case "d":
                modes.selectItem(at:6); canvas.mode = 6
                canvas.demoDirector.toggle()
                if canvas.demoDirector {
                    canvas.transportBackup = canvas.director
                    canvas.director = Director()
                } else {canvas.director = canvas.transportBackup; refresh()}
            case "f": win.toggleFullScreen(nil)
            case "x" where canvas.mode == 4: canvas.changeCaseView(); updateBulletButton()
            case "o" where canvas.mode == 4: rotateBack()
            case "i" where canvas.mode==10: toggleSpin()
            case "t" where canvas.mode==10: toggleTurn()
            case "p" where canvas.mode == 4 || canvas.mode==10: toggleBullet()
            case "k": configureDiscogs()
            case "U" where event.modifierFlags.contains(.shift):
                if let album,let loader=activeScan,!custom {
                    do {try loader.setLocal(nil,for:album); refresh()} catch {win.presentError(error)}
                }
            case "u": chooseArtwork()
            case "a": showArtStatus.toggle(); updateArtStatus()
            case "l": toggleLyrics()
            case "h"," ":
                canvas.hud.toggle()
                canvas.subviews.filter{$0 !== caption}.forEach{$0.isHidden = !canvas.hud}
                updateBulletButton()
                updateArtStatus()
            case "r":
                if previewOnly {
                    previewOnly=false
                    canvas.hud=true
                    canvas.subviews.filter{$0 !== caption}.forEach{$0.isHidden=false}
                    watchPlayback()
                    listen()
                }
                custom = false; usingFrontScan=false; canvas.load(previous); refresh()
            default: return event
            }
            return nil
        }
        if CommandLine.arguments.contains("--glass") {modes.selectItem(at:4); change()}
        if CommandLine.arguments.contains("--show-back") && canvas.mode == 4 && cos(canvas.caseView.angle)>=0 {
            canvas.changeCaseView(remember:false)
            updateBulletButton()
        }
        win.center(); win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true)
        if CommandLine.arguments.contains("--disc") {modes.selectItem(at:10); change()}
        if CommandLine.arguments.contains("--world") {modes.selectItem(at:9); change()}
        if CommandLine.arguments.contains("--kid-a") {modes.selectItem(at:8); change()}
        if CommandLine.arguments.contains("--burn") {modes.selectItem(at:7); change()}
        if let i=CommandLine.arguments.firstIndex(of:"--preview-art"),
           i+1<CommandLine.arguments.count,
           let data=try? Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[i+1])),
           NSImage(data:data) != nil {
            canvas.dropped?(data)
            if custom {
                previewOnly=true
                canvas.hud=false
                canvas.subviews.filter{$0 !== caption}.forEach{$0.isHidden=true}
                return
            }
        }
        watchPlayback()
        listen()
    }
    @objc func change(){if canvas.demoDirector {canvas.director = canvas.transportBackup;canvas.demoDirector = false}; canvas.mode = modes.indexOfSelectedItem; canvas.burnTime = 0; canvas.iceTime = 0; canvas.iceView = 0; canvas.worldTime = 0; canvas.scheduleGlass(); canvas.shortReplay = nil; canvas.inBreakdown = false; canvas.phase = 0; refresh()}
    func updateBulletButton(){
        bulletButton.isHidden = !canvas.hud || (canvas.mode != 4 && canvas.mode != 10)
        turnButton.isHidden = !canvas.hud || canvas.mode != 10
        spinButton.isHidden = turnButton.isHidden
        spinButton.title = canvas.discSpins ? "Spin on" : "Spin off"
        turnButton.title = canvas.discTurns ? "Rotate on" : "Rotate off"
        caseSelector.isHidden = !canvas.hud || canvas.mode != 4
        spinSlider.isHidden = spinButton.isHidden
        spinLabel.isHidden = spinSlider.isHidden
        speedSlider.isHidden = turnButton.isHidden && (caseSelector.isHidden || canvas.caseView.mode != .rotate)
        speedSlider.floatValue = canvas.mode == 10 ? canvas.discTurnSpeed : canvas.caseSpeed
        spinSlider.floatValue = canvas.discSpinSpeed
        updateSpeedLabel()
        speedLabel.isHidden = speedSlider.isHidden
        caseSelector.selectedSegment=canvas.caseView.mode.rawValue
        rotateBackButton.isHidden = caseSelector.isHidden || !backPrint.ready
        bulletButton.title = canvas.shotsEnabled ? "Bullet on" : "Bullet off"
    }
    @objc func selectCaseView(){
        guard let choice=JewelCaseView.Mode(rawValue:caseSelector.selectedSegment) else {return}
        canvas.changeCaseView(choice)
        updateBulletButton()
    }
    func updateSpeedLabel(){
        speedLabel.stringValue=String(format:canvas.mode == 10 ? "Rotate %.2f×":"Speed %.2f×",speedSlider.floatValue)
        spinLabel.stringValue=String(format:"Spin %.2f×",spinSlider.floatValue)
    }
    @objc func changeSpeed(_ slider:NSSlider){
        if slider === spinSlider {canvas.discSpinSpeed=slider.floatValue}
        else if canvas.mode == 10 {canvas.discTurnSpeed=slider.floatValue}
        else {canvas.caseSpeed=slider.floatValue}
        updateSpeedLabel()
    }
    @objc func rotateBack(){backPrint.rotate()}
    @objc func toggleSpin(){canvas.discSpins.toggle(); updateBulletButton()}
    @objc func toggleTurn(){canvas.discTurns.toggle(); refresh()}
    @objc func toggleBullet(){
        if canvas.mode==10 {canvas.discBullets.toggle()} else {canvas.bullets.toggle()}
        refresh()
    }
    @objc func toggleLyrics(){lyrics.toggle()}
    @objc func toggle(){
        if canvas.demoDirector {change()}
        if canvas.sync {canvas.meter.stop(); canvas.sync = false}
        else {canvas.sync = canvas.meter.start()}
        button.title = canvas.sync ? "Disable beat sync" : "Enable beat sync"
        refresh()
    }
    func refresh(){
        updateBulletButton()
        canvas.preview = track.isEmpty
        let playingAlbum=custom ? nil:album
        frontCovers.select(canvas.cover == nil || usingFrontScan ? playingAlbum:nil) { [weak self] bytes in
            guard let self,let bytes else {return}
            self.usingFrontScan=true
            self.canvas.load(bytes)
            self.updateArtStatus()
        }
        backCovers.select(playingAlbum) { [weak self] data in
            self?.backPrint.load(data)
        }
        discScans.select(playingAlbum) { [weak self] in self?.loadDisc($0) }
        updateArtStatus()
        if canvas.mode == 10 {discStatus(); return}
        if canvas.mode == 9 {
            let state = canvas.cover == nil ? "DROP ART" : canvas.worldReady ? "3D" : canvas.depthFinished && canvas.relief == nil ? "FLAT" : "BUILDING"
            status.stringValue = "LIVING WORLDS   /   "+state+(canvas.playbackPaused ? "    PAUSED":"")
            return
        }
        if canvas.mode == 8 {
            let angle = ["TOUR","FRONT","RIDGE","VALLEY","AERIAL"][canvas.iceView]
            status.stringValue = "KID A   /   "+angle+"    ·    C  CAMERA"+(canvas.playbackPaused ? "    PAUSED":"")
            return
        }
        if canvas.playbackPaused && canvas.mode != 4 {status.stringValue = "MODERN ART   /   PAUSED"; return}
        status.stringValue = "MODERN ART   /   " + (custom ? "CUSTOM ART" : track.isEmpty ? "PREVIEW" : canvas.cover == nil ? "NO COVER" : "NOW PLAYING")
        if canvas.mode == 4 {
            status.stringValue = (canvas.playbackPaused ? "PAUSED    " : "") + "X  FLIP    P  BULLET" + (canvas.bullets ? "    G  FIRE" : "")
        }
        else if canvas.mode == 7 {status.stringValue = lyrics.playback == nil ? "SLOW BURN    /    8  RESTART" : "SLOW BURN    /    SONG SYNC"}
        else if canvas.mode == 6 {
            status.stringValue = "DIRECTOR   /   " + canvas.sectionLabel
        } else if canvas.mode >= 3 && canvas.cover != nil {
            if canvas.maps[1] != nil {status.stringValue += "   /   DEPTH"}
            if canvas.maps[3] != nil {status.stringValue += "   /   AI ZOOM"}
        }
    }
    // Stream lightweight transport events. Keep the periodic snapshot for
    // artwork and players that occasionally miss a Now Playing notification.
    func watchPlayback(){
        let pipe = Pipe()
        let stream = Process()
        stream.executableURL = URL(fileURLWithPath:"/usr/bin/perl")
        stream.arguments = [resources.path+"/mediaremote-adapter.pl",resources.path+"/MediaRemoteAdapter.framework","stream","--no-diff","--no-artwork","--micros"]
        stream.standardOutput = pipe
        do { try stream.run() } catch { return }
        playbackStream = stream
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty {break}
                buffer.append(chunk)
                while let end = buffer.firstIndex(of:10) {
                    let line = buffer[..<end]
                    buffer.removeSubrange(...end)
                    guard let event = try? JSONSerialization.jsonObject(with:line) as? [String:Any],
                          let info = event["payload"] as? [String:Any],
                          let playing = info["playing"] as? Bool else {continue}
                    DispatchQueue.main.async {
                        guard let self else {return}
                        self.lyrics.update(info)
                        self.controls.update(info)
                        if self.canvas.playbackPaused == playing || info["title"] as? String != self.title.stringValue { self.playbackRevision += 1 }
                        self.canvas.playbackPaused = !playing
                        if self.canvas.demoDirector {self.canvas.transportBackup.playing = playing}
                        else {self.canvas.director.playing = playing}
                        self.refresh()
                    }
                }
            }
        }
    }
    func update(_ payload:[String:Any], revision:Int){
        guard revision == playbackRevision else {return}
        lyrics.update(payload)
        controls.update(payload)
        let name = payload["title"] as? String ?? ""
        let playing = name.isEmpty || (payload["playing"] as? Bool ?? true)
        canvas.playbackPaused = !playing
        let by = payload["artist"] as? String ?? ""
        let lastAlbum=album
        album = name.isEmpty ? nil : CoverAlbum(by,payload["album"] as? String ?? "")
        let id = name.isEmpty ? "" : name+" • "+by+" • "+(payload["album"] as? String ?? "")
        if id == track && canvas.playbackPaused && !custom && previous != nil {return}
        let incoming = (payload["artworkData"] as? String).flatMap{Data(base64Encoded:$0,options:.ignoreUnknownCharacters)}
        let data = incoming ?? (id == track ? previous : nil)
        if id != track {canvas.scheduleGlass(behind:canvas.replay.fromBehind); canvas.shortReplay = nil; canvas.inBreakdown = false; canvas.energy = .zero; canvas.phase = 0; canvas.clock = 0; canvas.burnTime = 0}
        do {
            let time = (payload["elapsedTimeNow"] ?? payload["elapsedTime"]) as? NSNumber
            var transport = canvas.demoDirector ? canvas.transportBackup : canvas.director
            transport.transport(changed:id != track,time:time?.floatValue,
                duration:(payload["duration"] as? NSNumber)?.floatValue ?? 0,
                playing: playing,
                rate:(payload["playbackRate"] as? NSNumber)?.floatValue ?? 1)
            if canvas.demoDirector {canvas.transportBackup = transport} else {canvas.director = transport}
        }
        if id != track || !custom {
            if custom || data != previous || (usingFrontScan && album != lastAlbum) {
                usingFrontScan=false
                canvas.load(data)
            }
            custom=false
            track=id
        }
        previous = data
        title.stringValue = name.isEmpty ? "Modern Art" : name
        artist.stringValue = name.isEmpty ? "Play a track or drop a cover here" : by
        refresh()
    }
    func listen(){
        let revision = playbackRevision
        let pipe = Pipe()
        let reader = Process()
        process = reader
        reader.executableURL = URL(fileURLWithPath:"/usr/bin/perl")
        reader.arguments = [resources.path+"/mediaremote-adapter.pl",resources.path+"/MediaRemoteAdapter.framework","get","--now"]
        reader.standardOutput = pipe
        do { try reader.run() } catch {
            status.stringValue = "NOW PLAYING UNAVAILABLE"
            return
        }
        DispatchQueue.global().async { [self] in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            reader.waitUntilExit()
            let result = try? JSONSerialization.jsonObject(with:data,options:.fragmentsAllowed)
            DispatchQueue.main.async {
                if let payload = result as? [String:Any] { self.update(payload,revision:revision) }
                else if result is NSNull { self.update([:],revision:revision) }
                else { self.status.stringValue = "NOW PLAYING UNAVAILABLE" }
                self.process = nil
                DispatchQueue.main.asyncAfter(deadline:.now()+2) { self.listen() }
            }
        }
    }
    func applicationWillTerminate(_ notification:Notification){if let playbackStream, playbackStream.isRunning {playbackStream.terminate()}; if let process, process.isRunning {process.terminate()}; canvas.meter.stop()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
