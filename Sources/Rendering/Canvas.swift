import Cocoa
import MetalKit

final class Canvas: MTKView, MTKViewDelegate {
    var director = Director()
    var playbackPaused = false {
        didSet {
            guard oldValue != playbackPaused else { return }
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
    let depthModel = AlbumDepth()
    var relief: MTLTexture?
    private let depthQueue = DispatchQueue(label: "ModernArt.coverDepth", qos: .utility)
    private var depthSource: Data?
    private var depthJob: Operation?
    var cover: MTLTexture?
    var ashPhoto: MTLTexture!
    var asphalt: MTLTexture!
    var blank: MTLTexture!
    var iceSkyPipeline: MTLRenderPipelineState!
    var iceTerrain: MTLRenderPipelineState!
    var discBody: MTLRenderPipelineState!
    var discShards: MTLRenderPipelineState!
    var discPipeline: MTLRenderPipelineState!
    var discTexture: MTLTexture? { didSet { discFade = 0 } }
    var discAngle: Float = 0
    var discFade: Float = 0
    var worldBackground: MTLRenderPipelineState!
    var worldTerrain: MTLRenderPipelineState!
    var worldTime: Float = 0
    private(set) var depthFinished = false
    private var bordersFinished = false
    var worldReady: Bool { relief != nil && bordersFinished }
    private let depthCache = NSCache<NSData, AnyObject>()
    var iceView = 0
    var iceTime: Float = 0
    var mode: Visualization = .orbit {
        didSet {
            prepareDepth()
            if oldValue != mode { subviews.compactMap { $0 as? Caption }.first?.needsDisplay = true }
        }
    }
    var preview = true, hud = true, sync = false
    let meter = Meter()
    let layers = Layers()
    var job = Operation()
    var maps = [MTLTexture?](repeating: nil, count: 4)
    var energy = SIMD4<Float>.zero
    var lastFrame = CACurrentMediaTime()
    var playback: (() -> (position: Float, duration: Float)?)?
    var burnTime: Float = 0
    var clock: Float = 0
    var phase: Float = 0
    var onLayers: (() -> Void)?
    var dropped: ((Data) -> Void)?
    private func prepareDepth() {
        guard mode == .livingWorlds,
            depthJob == nil, let source = depthSource, let gpu = device, cover != nil
        else { return }
        depthCache.totalCostLimit = 32 * 1024 * 1024
        if let cached = depthCache.object(forKey: source as NSData) as? MTLTexture {
            relief = cached
            depthFinished = true
            return
        }
        let task = Operation()
        depthJob = task
        depthQueue.async { [weak self, depthModel] in
            guard !task.isCancelled else { return }
            let map = autoreleasepool { try? depthModel.predict(source, device: gpu) }
            DispatchQueue.main.async { [weak self] in
                guard !task.isCancelled else { return }
                if let map {
                    self?.depthCache.setObject(
                        map, forKey: source as NSData, cost: source.count + map.allocatedSize)
                }
                self?.depthFinished = true
                self?.relief = map
                self?.onLayers?()
            }
        }
    }
    func load(_ data: Data?) {
        cover = data.flatMap {
            try? MTKTextureLoader(device: device!).newTexture(
                data: $0, options: [.SRGB: false, .generateMipmaps: true])
        }
        depthJob?.cancel()
        depthJob = nil
        depthSource = data
        bordersFinished = false
        depthFinished = false
        worldTime = 0
        relief = nil
        prepareDepth()
        job.cancel()
        maps = Array(repeating: nil, count: 4)
        clock = 0
        phase = 0
        guard let data, cover != nil, let gpu = device else { return }
        let task = Operation()
        job = task
        layers.queue.async { [layers, weak self] in
            guard !task.isCancelled else { return }
            autoreleasepool {
                layers.generate(data, device: gpu, task: task) { index, texture in
                    DispatchQueue.main.async { [weak self] in
                        guard !task.isCancelled else { return }
                        self?.maps[index] = texture
                        self?.onLayers?()
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard !task.isCancelled else { return }
                self?.bordersFinished = true
                self?.onLayers?()
            }
        }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = NSURL(from: sender.draggingPasteboard) as URL?, url.isFileURL,
            let data = try? Data(contentsOf: url), NSImage(data: data) != nil
        else { return false }
        dropped?(data)
        return true
    }

    // MARK: - Jewel Case and disc motion
    var bullets = UserDefaults.standard.bool(forKey: "SlowGlassBullets") {
        didSet {
            guard bullets != oldValue else { return }
            UserDefaults.standard.set(bullets, forKey: "SlowGlassBullets")
            scheduleGlass()
        }
    }
    var discBullets = UserDefaults.standard.bool(forKey: "DiscBullets") {
        didSet {
            guard oldValue != discBullets else { return }
            UserDefaults.standard.set(discBullets, forKey: "DiscBullets")
            scheduleGlass()
        }
    }
    var discSpins = UserDefaults.standard.object(forKey: "DiscSpins") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(discSpins, forKey: "DiscSpins")
            // An active shot has already locked the predicted angle at contact.
            if discBullets && replay.waitRemaining == 0 { scheduleGlass() }
        }
    }
    var discSpinSpeed = UserDefaults.standard.object(forKey: "DiscSpinSpeed") as? Float ?? 1 {
        didSet { UserDefaults.standard.set(discSpinSpeed, forKey: "DiscSpinSpeed") }
    }
    var discTurnSpeed = UserDefaults.standard.object(forKey: "DiscTurnSpeed") as? Float ?? 1 {
        didSet { UserDefaults.standard.set(discTurnSpeed, forKey: "DiscTurnSpeed") }
    }
    private var spinRate: Float { discSpins ? GlassReplay.discSpinRate * discSpinSpeed : 0 }
    private var turnRate: Float { discTurns ? GlassReplay.discTurnRate * discTurnSpeed : 0 }
    var discTurns = UserDefaults.standard.bool(forKey: "DiscTurns") {
        didSet {
            UserDefaults.standard.set(discTurns, forKey: "DiscTurns")
            if !discTurns {
                discYaw = 0
                scheduleGlass()
            }
        }
    }
    var shotsEnabled: Bool { mode == .spinningCD ? discBullets : bullets }
    private(set) var discYaw: Float = 0
    private(set) var caseView = JewelCaseView(
        JewelCaseView.Mode(rawValue: UserDefaults.standard.integer(forKey: "JewelCaseView")) ?? .rotate)
    var caseSpeed = UserDefaults.standard.object(forKey: "JewelCaseSpeed") as? Float ?? 1 {
        didSet { UserDefaults.standard.set(caseSpeed, forKey: "JewelCaseSpeed") }
    }
    var angle: Float { caseView.angle }
    private(set) var impactScan: MTLTexture?
    private(set) var impactDisc: MTLTexture?
    private(set) var impactFade: Float = 0
    private(set) var contactSpin: Float = 0
    private(set) var contactTurn: Float = 0
    // Keep the trajectory and rewind consistent if a slider moves mid-shot.
    private var shotSpinRate: Float = 0
    private var shotTurnRate: Float = 0
    private func lockArtwork() {
        if mode == .jewelCase { caseView.beginShot(speed: caseSpeed) }
        impactScan = mode == .jewelCase ? backCover : nil
        impactDisc = mode == .spinningCD ? discTexture : nil
        impactFade = discFade
        shotSpinRate = spinRate
        shotTurnRate = turnRate
        let flight = GlassReplay.contact / GlassReplay.speed
        contactSpin = discAngle + flight * shotSpinRate
        contactTurn = discYaw + flight * shotTurnRate
        replay.lockFlight(
            orientation: mode == .spinningCD ? contactTurn : caseView.contactAngle, disc: mode == .spinningCD)
    }
    func scheduleGlass(behind: Bool? = nil) {
        impactScan = nil
        impactDisc = nil
        replay.schedule(behind: behind, disc: mode == .spinningCD)
    }
    // Predict the moving surface at contact once so the projectile flies straight.
    func fireGlass(behind: Bool, miss: Bool? = nil) {
        replay.restart(behind: behind, disc: mode == .spinningCD, miss: miss)
        lockArtwork()
    }
    func stepGlass(_ dt: Float) {
        guard dt > 0 else { return }
        let bullets = shotsEnabled
        if bullets && replay.finished { scheduleGlass() }
        var approachRemainder: Float = 0
        if !bullets || replay.waitRemaining > 0 {
            let elapsed = bullets ? min(dt, replay.waitRemaining) : dt
            if mode == .spinningCD {
                discAngle = (discAngle + elapsed * spinRate).truncatingRemainder(dividingBy: 2 * .pi)
                if discTurns {
                    discYaw = (discYaw + elapsed * turnRate).truncatingRemainder(dividingBy: 2 * .pi)
                }
            } else {
                caseView.advance(elapsed, speed: caseSpeed)
            }
            if bullets && dt >= replay.waitRemaining {
                lockArtwork()
                if mode == .jewelCase { approachRemainder = dt - elapsed }
            }
        }
        if bullets {
            replay.step(dt)
            if approachRemainder > 0 { replay.step(approachRemainder) }
            if mode == .jewelCase && replay.waitRemaining == 0 { caseView.sampleShot(replay.time) }
            if mode == .spinningCD && replay.waitRemaining == 0 {
                discAngle = contactSpin + replay.discOffset * shotSpinRate
                discYaw = contactTurn + replay.discOffset * shotTurnRate
            }
        }
    }
    func changeCaseView(_ choice: JewelCaseView.Mode? = nil, remember: Bool = true) {
        if let choice {
            guard caseView.mode != choice else { return }
            caseView.select(choice)
        } else {
            caseView.flip()
        }
        if remember { UserDefaults.standard.set(caseView.mode.rawValue, forKey: "JewelCaseView") }
        scheduleGlass(behind: replay.fromBehind)
    }
    var backCover: MTLTexture? { caseView.waitingForFront ? nil : loadedBack }
    var loadedBack: MTLTexture? {
        didSet {
            if oldValue == nil && loadedBack != nil { caseView.receivedBack() }
            if mode == .jewelCase && bullets && replay.waitRemaining == 0 {
                impactScan = backCover
            }
        }
    }
}
