import Cocoa
import MetalKit

final class App: NSObject, NSApplicationDelegate {
    let win = NSWindow(
        contentRect: NSMakeRect(0, 0, 1020, 720),
        styleMask: [.resizable, .closable, .miniaturizable, .titled, .fullSizeContentView],
        backing: .buffered, defer: false)
    let canvas = Canvas(frame: .zero, device: MTLCreateSystemDefaultDevice())
    let lyrics = Lyrics()
    let frontIndicator = ArtworkIndicator("Front cover")
    let backIndicator = ArtworkIndicator("Back cover")
    let discIndicator = ArtworkIndicator("CD art")
    lazy var artStatus = NSStackView(views: [frontIndicator, backIndicator, discIndicator])
    let discogsCredit = NSButton(title: "Data provided by Discogs.", target: nil, action: nil)
    var activeScan: BackCover? {
        canvas.mode == .jewelCase ? backCovers : canvas.mode == .spinningCD ? discScans : nil
    }
    var showArtStatus = true
    private let releaseSearch = BackCover.ReleaseSearch()
    lazy var frontCovers = BackCover(.front, search: releaseSearch)
    lazy var backCovers = BackCover(.back, search: releaseSearch)
    lazy var discScans = BackCover(.disc, search: releaseSearch)
    var usingFrontScan = false
    let discQueue = DispatchQueue(label: "ModernArt.disc", qos: .userInitiated)
    var discRevision = 0
    let backPrint = BackPrint()
    let speedSlider = NSSlider(value: 1, minValue: 0.25, maxValue: 4, target: nil, action: nil)
    let speedLabel = NSTextField(labelWithString: "")
    let spinSlider = NSSlider(value: 1, minValue: 0.25, maxValue: 4, target: nil, action: nil)
    let spinLabel = NSTextField(labelWithString: "")
    let caseSelector = NSSegmentedControl(
        labels: ["Rotate", "Front", "Back"], trackingMode: .selectOne, target: nil, action: nil)
    let rotateBackButton = NSButton(title: "Rotate back ↻", target: nil, action: nil)
    var album: CoverAlbum?
    let caption = Caption()
    let controls = PlaybackBar(frame: .zero)
    let commands = DispatchQueue(label: "ModernArt.playback")
    var nextHoleFromBehind = true
    let spinButton = NSButton(title: "Spin on", target: nil, action: nil)
    let turnButton = NSButton(title: "Rotate off", target: nil, action: nil)
    let bulletButton = NSButton(title: "Bullet off", target: nil, action: nil)
    let lyricsButton = NSButton(title: "Lyrics on", target: nil, action: nil)
    let title = NSTextField(labelWithString: "Modern Art")
    let artist = NSTextField(labelWithString: "Play a track or drop a cover here")
    let status = NSTextField(labelWithString: "MODERN ART   /   PREVIEW")
    let modes = NSPopUpButton(frame: .zero, pullsDown: false)
    let button = NSButton(title: "Enable beat sync", target: nil, action: nil)
    var playbackStream: Process?
    var playbackRevision = 0
    var process: Process?
    var previewOnly = false
    var previous: Data?, custom = false, track = ""
    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try canvas.setup() } catch {
            NSLog("%@", String(describing: error))
            NSApp.terminate(nil)
            return
        }
        canvas.playback = { [weak self] in self?.lyrics.playback }
        configureWindow()
        configureArtwork()
        configurePlayback()
        layoutControls()
        installShortcuts()
        if CommandLine.arguments.contains("--glass") {
            modes.selectItem(at: Visualization.jewelCase.rawValue)
            change()
        }
        if CommandLine.arguments.contains("--show-back") && canvas.mode == .jewelCase
            && cos(canvas.caseView.angle) >= 0
        {
            canvas.changeCaseView(remember: false)
            updateMotionControls()
        }
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if CommandLine.arguments.contains("--disc") {
            modes.selectItem(at: Visualization.spinningCD.rawValue)
            change()
        }
        if CommandLine.arguments.contains("--world") {
            modes.selectItem(at: Visualization.livingWorlds.rawValue)
            change()
        }
        if CommandLine.arguments.contains("--kid-a") {
            modes.selectItem(at: Visualization.kidA.rawValue)
            change()
        }
        if CommandLine.arguments.contains("--burn") {
            modes.selectItem(at: Visualization.slowBurn.rawValue)
            change()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--preview-art"),
            i + 1 < CommandLine.arguments.count,
            let data = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 1])),
            NSImage(data: data) != nil
        {
            canvas.dropped?(data)
            if custom {
                previewOnly = true
                canvas.hud = false
                canvas.subviews.filter { $0 !== caption }.forEach { $0.isHidden = true }
                return
            }
        }
        watchPlayback()
        listen()
    }
    func refresh() {
        updateMotionControls()
        canvas.preview = track.isEmpty
        refreshArtwork()
        if canvas.mode == .spinningCD {
            discStatus()
            return
        }
        if canvas.mode == .livingWorlds {
            let state =
                canvas.cover == nil
                ? "DROP ART"
                : canvas.worldReady
                    ? "3D" : canvas.depthFinished && canvas.relief == nil ? "FLAT" : "BUILDING"
            status.stringValue = "LIVING WORLDS   /   " + state + (canvas.playbackPaused ? "    PAUSED" : "")
            return
        }
        if canvas.mode == .kidA {
            let angle = ["TOUR", "FRONT", "RIDGE", "VALLEY", "AERIAL"][canvas.iceView]
            status.stringValue =
                "KID A   /   " + angle + "    ·    C  CAMERA" + (canvas.playbackPaused ? "    PAUSED" : "")
            return
        }
        if canvas.playbackPaused && canvas.mode != .jewelCase {
            status.stringValue = "MODERN ART   /   PAUSED"
            return
        }
        status.stringValue =
            "MODERN ART   /   "
            + (custom
                ? "CUSTOM ART" : track.isEmpty ? "PREVIEW" : canvas.cover == nil ? "NO COVER" : "NOW PLAYING")
        if canvas.mode == .jewelCase {
            status.stringValue =
                (canvas.playbackPaused ? "PAUSED    " : "") + "X  FLIP    P  BULLET"
                + (canvas.bullets ? "    G  FIRE" : "")
        } else if canvas.mode == .slowBurn {
            status.stringValue =
                lyrics.playback == nil ? "SLOW BURN    /    8  RESTART" : "SLOW BURN    /    SONG SYNC"
        } else if canvas.mode == .director {
            status.stringValue = "DIRECTOR   /   " + canvas.sectionLabel
        } else if (canvas.mode == .livingCover || canvas.mode == .infiniteZoom) && canvas.cover != nil {
            if canvas.maps[1] != nil { status.stringValue += "   /   DEPTH" }
            if canvas.maps[3] != nil { status.stringValue += "   /   AI ZOOM" }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let playbackStream, playbackStream.isRunning { playbackStream.terminate() }
        if let process, process.isRunning { process.terminate() }
        canvas.meter.stop()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
