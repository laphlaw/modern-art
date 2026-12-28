import Foundation

struct GlassReplay {
    private(set) var target = SIMD2<Float>(0,0)
    private(set) var seed = 0
    private(set) var time: Float = 0
    // The projectile moves 12.5 scene seconds per wall second. Once the
    // nose hits, effects run at normal speed until the entire jacket exits.
    static let shardDepth: Float = 0.024
    static let contact: Float = 3.5
    static let speed: Float = 12.5
    private(set) var fromBehind = false
    private(set) var throughHole=false
    private var recentDiscShots=[Bool]()
    private var flight:SIMD3<Float>?
    private var azimuth:Float=0
    private var radius:Float=0
    // Sample the entry or exit point around the entire lens, then transform
    // into the surface frame. Cap the total slope to clear both spindle lips.
    func aimedFlight(faceYaw:Float)->SIMD3<Float> {
        let c=cos(faceYaw),s=sin(faceYaw)
        var lensX=radius*cos(azimuth)
        let lensY=radius*sin(azimuth)
        // On steeply turned discs, prefer the approach that clears the
        // rim in screen space without grazing the spindle wall.
        if throughHole && lensX*s>0 && abs(faceYaw)+atan2(abs(lensX),2.6275)>0.84 {
            lensX = -lensX
        }
        let foreground = !fromBehind && !throughHole
        let depth:Float=foreground ? 1.14 : 2.62 + Self.shardDepth/2 - 0.0045
        let dx=lensX*c+depth*s-target.x
        let dz=depth*c-lensX*s+(throughHole ? 0 : (fromBehind ? 1 : -1)*Self.shardDepth/2)
        let dy=lensY-target.y
        let distance=sqrt(dx*dx+dy*dy+dz*dz)
        let limit:Float=throughHole ? 1.12 : 2.8
        let slope=min(limit,hypot(dx,dy)/max(0.001,dz))
        let scale=slope/max(0.00001,hypot(dx,dy))
        let towardLens=SIMD3(dx*scale,dy*scale,1)*(distance/sqrt(1+slope*slope))
        return fromBehind ? towardLens : -towardLens
    }
    // Only launched shots count. Replacing a scheduled shot during a track
    // change must never use up one of the guaranteed misses.
    mutating func lockFlight(orientation:Float,disc:Bool) {
        guard flight==nil else {return}
        if disc {
            recentDiscShots.append(throughHole)
            if recentDiscShots.count>9 {recentDiscShots.removeFirst()}
        }
        let yaw=atan2(-sin(orientation),cos(orientation))
        let face=cos(yaw)<0 ? yaw+(yaw<0 ? Float.pi : -Float.pi) : yaw
        flight=aimedFlight(faceYaw:face)
    }
    var launchVector: SIMD3<Float> {
        if let flight {return flight}
        if throughHole {return aimedFlight(faceYaw:0)}
        if fromBehind {
            // The tip passes just to one side of the lens.
            let side:Float = target.x < 0 ? 0.15 : -0.15
            return SIMD3(side-target.x,0.05-target.y,2.62-0.0045+Self.shardDepth)
        }
        return SIMD3(target.x+1.72,target.y+0.41,-1.1355)
    }
    // Time in seconds relative to first contact. Follow normal playback until
    // the jacket clears the print, then share the slow-motion replay clock.
    var discOffset: Float {
        if throughHole {return (time-Self.contact)/Self.speed}
        let flight = min(time,clearance) - Self.contact
        return flight/Self.speed + max(0,time-clearance)*0.32
    }
    static let discSpinRate:Float = .pi/4
    static let discTurnRate:Float = .pi/10
    // Let smoke dissipate after the bullet has left the frame.
    static let rearWakeDuration:Float=1.85
    var rearWakeVisible:Bool {
        guard fromBehind,throughHole ? time>0 : time>=Self.contact else {return false}
        return time-Self.contact < Self.rearWakeDuration * (throughHole ? Self.speed : 1)
    }
    var projectileTime: Float {
        if throughHole || time <= Self.contact {return time}
        let fast = min(time,clearance)-Self.contact
        // After clearance the projectile joins the slowed scene clock.
        return Self.contact + fast*Self.speed + max(0,time-clearance)*(fromBehind ? 4.3:2.1)
    }
    var clearance: Float {
        let dx = launchVector.x, dy = launchVector.y, dz = abs(launchVector.z)
        let cosine = dz/sqrt(dx*dx+dy*dy+dz*dz)
        // Bound the jacket by a cylinder and include both faces of the pane.
        let depth = Self.shardDepth + 0.24*cosine + 0.05*sqrt(1-cosine*cosine)
        return Self.contact + depth*Self.contact/(dz*Self.speed)
    }
    private var samples = [Float]()
    private var reversing = false
    private(set) var waitDuration: Float = 0
    private(set) var waitRemaining: Float = 0
    var idlePhase: Float {
        waitRemaining > 0 ? 1-waitRemaining/waitDuration : 0
    }
    mutating func schedule(behind:Bool? = nil,disc:Bool = false) {
        restart(behind:behind,disc:disc)
        waitDuration = Float.random(in:7...9)
        waitRemaining = waitDuration
    }
    private(set) var finished = false
    init(behind: Bool = false) { restart(behind:behind) }
    mutating func restart(behind: Bool? = nil,disc:Bool = false,miss:Bool? = nil) {
        fromBehind = behind ?? (disc ? Bool.random() : !fromBehind)
        // At most seven hits in any ten CD shots. The random choice still
        // allows clusters of misses and independent front/rear approaches.
        let sevenHits=recentDiscShots.filter{!$0}.count>=7
        throughHole = disc && (miss ?? (sevenHits || Int.random(in:0..<3)==0))
        flight=nil
        azimuth=Float.random(in:0..<(2 * .pi))
        radius=fromBehind ? Float.random(in:0.24...0.36) :
            (throughHole ? Float.random(in:2.45...2.85) : Float.random(in:1.25...2.0))
        if throughHole {
            target = .zero
        } else {
            var next:SIMD2<Float>
            repeat {
                next = SIMD2(Float.random(in:-0.54...0.54),Float.random(in:-0.52...0.52))
            } while abs(next.x-target.x)+abs(next.y-target.y)<0.34 || (disc && next.x*next.x+next.y*next.y < 0.22*0.22)
            target = next
        }
        seed = (seed + Int.random(in:1...0xffffff)) & 0xffffff
        samples.removeAll(keepingCapacity:true)
        reversing = false; time = 0; waitRemaining = 0; finished = false
    }
    // Store just one clock value per rendered frame, so even variable
    // frame intervals retrace the exact same set of poses in reverse.
    mutating func step(_ dt:Float, once:Bool = false) {
        guard dt>0 else { return }
        if finished {
            if !once {schedule()}
        } else if waitRemaining > 0 {
            waitRemaining = max(0,waitRemaining-dt)
        } else if throughHole {
            time += dt*Self.speed
            finished = time >= Self.contact + Self.rearWakeDuration*Self.speed
        } else if reversing {
            time = samples.removeLast()
            finished = samples.isEmpty
        } else {
            samples.append(time)
            // Carry the remainder of a frame through both timing boundaries.
            var remaining = dt
            if time < Self.contact {
                let approach = min(remaining,(Self.contact-time)/Self.speed)
                time += approach*Self.speed
                remaining -= approach
            }
            if time < clearance {
                let crossing = min(remaining,clearance-time)
                time += crossing
                remaining -= crossing
            }
            if remaining > 0 {
                let x = min(1,max(0,(time-clearance)/0.47))
                let rate: Float = 0.30+0.70*x*x*(3-2*x)
                time = min(11.78,time+remaining*rate)
            }
            reversing = time >= 11.78
        }
    }
}

// Join the existing idle sway at its current angle. Slow down around the
// back artwork without stopping, then meet the original bullet approach.
struct CoverTurn {
    private var start:Float?
    private var initial:Float=0
    private var lastRemaining:Float=0
    mutating func rotation(remaining:Float,duration:Float,available:Bool)->Float {
        defer {lastRemaining=remaining}
        if remaining>lastRemaining || !available || remaining<=0 {start=nil}
        guard available,remaining>0,duration>0 else {return 0}
        if start==nil && remaining>=5.5 {
            start=remaining
            initial=0.30*sin(.pi*(1-remaining/duration))
        }
        guard let start else {return 0}
        let p=1-remaining/start
        let angle=2*Float.pi*p
        let travel=angle-0.73*sin(2*angle)/2
        return initial+(2*Float.pi-initial)*travel/(2*Float.pi)
    }
}

struct JewelCaseView {
    enum Mode:Int {case rotate, front, back}
    private(set) var mode:Mode
    private(set) var angle:Float
    private(set) var waitingForFront=false
    // If the placeholder back is already visible, keep it for this pass.
    mutating func receivedBack(){
        waitingForFront = mode == .rotate && cos(angle)<0
    }
    init(_ mode:Mode){
        self.mode=mode
        angle = mode == .back ? .pi : 0
    }
    mutating func select(_ choice:Mode){
        mode=choice
        if choice != .rotate {
            angle = choice == .back ? .pi : 0
            waitingForFront=false
        }
    }
    private var launchAngle:Float=0
    private var shotRate:Float=0
    mutating func beginShot(speed:Float){
        launchAngle=angle
        shotRate = mode == .rotate ? speed * (.pi/10) : 0
    }
    var contactAngle:Float {launchAngle + shotRate * (GlassReplay.contact/GlassReplay.speed)}
    // Sample the same pose on rewind, including shots that cross the spine.
    mutating func sampleShot(_ time:Float){
        angle=launchAngle + shotRate * (min(time,GlassReplay.contact)/GlassReplay.speed)
        if waitingForFront && cos(angle)>=0 {waitingForFront=false}
    }
    func fragmentYaw(_ time:Float)->Float {
        // Match the lid's angular velocity at contact, then damp the inherited
        // drift as the baked fracture takes over. Metal turns by -angle.
        let elapsed=max(0,time-GlassReplay.contact)
        return -shotRate * 0.65 * (1-exp(-elapsed/0.65))
    }
    mutating func advance(_ elapsed:Float,speed:Float=1){
        guard mode == .rotate else {return}
        angle = (angle + elapsed * speed * (.pi/10)).truncatingRemainder(dividingBy:2 * .pi)
        if waitingForFront && cos(angle)>=0 {waitingForFront=false}
    }
    mutating func flip(){
        waitingForFront=false
        angle = cos(angle) < 0 ? 0 : .pi
        if mode != .rotate {mode = angle == 0 ? .front : .back}
    }
}
