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
    var launchVector: SIMD3<Float> {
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
        let flight = min(time,clearance) - Self.contact
        return flight/Self.speed + max(0,time-clearance)*0.32
    }
    static let discSpinRate:Float = .pi/4
    static let discTurnRate:Float = .pi/10
    var projectileTime: Float {
        if time <= Self.contact {return time}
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
    mutating func restart(behind: Bool? = nil,disc:Bool = false) {
        fromBehind = behind ?? !fromBehind
        var next:SIMD2<Float>
        repeat {
            next = SIMD2(Float.random(in:-0.54...0.54),Float.random(in:-0.52...0.52))
        } while abs(next.x-target.x)+abs(next.y-target.y)<0.34 || (disc && next.x*next.x+next.y*next.y < 0.22*0.22)
        target = next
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
    init(_ mode:Mode){
        self.mode=mode
        angle = mode == .back ? .pi : 0
    }
    mutating func select(_ choice:Mode){
        mode=choice
        if choice != .rotate {angle = choice == .back ? .pi : 0}
    }
    mutating func advance(_ elapsed:Float,speed:Float=1){
        guard mode == .rotate else {return}
        angle = (angle + elapsed * speed * (.pi/10)).truncatingRemainder(dividingBy:2 * .pi)
    }
    mutating func flip(){
        angle = cos(angle) < 0 ? 0 : .pi
        if mode != .rotate {mode = angle == 0 ? .front : .back}
    }
}
