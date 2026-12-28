import Foundation

enum Section: String, CaseIterable {
    case intro, verse, buildup, chorus, solo, breakdown, outro
}

// Estimate form causally from output dynamics. No access to future audio.
struct Director {
    private(set) var section = Section.intro
    private var pending = Section.intro
    private var sectionAge: Float = 0
    private var dwell: Float = 0
    private var fast = SIMD3<Float>.zero, slow = SIMD3<Float>.zero
    private var crest: Float = 0, history: Float = 0, attacks: Float = 0
    private var leadTime: Float = 0, previousHit: Float = -1
    private var period: Float = 0, confidence = 0
    private(set) var position: Float = 0
    var duration: Float = 0, rate: Float = 1
    var playing = true
    private var weights = SIMD8<Float>.zero
    private var outroStart = SIMD8<Float>.zero
    private var outroLength: Float = 1
    private var example: Float = 0
    var bpm: Int? { confidence >= 3 && period > 0 ? Int((60/period).rounded()) : nil }
    var label: String { section.rawValue.uppercased() + (bpm.map { "  ·  \($0) BPM" } ?? "") }
    var uniforms: [Float] { (0..<7).map { weights[$0] } }

    mutating func transport(changed:Bool, time:Float?, duration:Float, playing:Bool, rate:Float) {
        let seek = time.map { abs($0-position) > 3.5 } ?? false
        if changed || seek {self = Director()}
        if let time, time.isFinite {position = max(0,time)}
        self.duration = duration.isFinite ? duration : 0
        self.playing = playing
        self.rate = rate > 0 ? rate : 1
    }
    mutating func step(_ dt:Float, raw:SIMD3<Float>, hit:Bool, demo:Bool) {
        if demo {
            example = (example+dt).truncatingRemainder(dividingBy:42)
            apply(Section.allCases[Int(example/6)],dt,remaining:42-example)
            return
        }
        guard playing else {return}
        position += dt*rate
        history += dt; sectionAge += dt
        if hit {
            let gap = position-previousHit
            if previousHit >= 0 && gap > 0.27 && gap < 1 {
                if abs(period-gap) < 0.065 {
                    period += (gap-period)*0.22
                    confidence = min(8,confidence+1)
                } else if confidence > 2 {confidence -= 1}
                else {period = gap; confidence = 1}
            }
            previousHit = position
        }
        if position-previousHit > 2 {confidence = 0}
        attacks = attacks*exp(-dt/1.6)+(hit ? 1:0)
        fast += (raw-fast)*(1-exp(-dt/0.65))
        slow += (raw-slow)*(1-exp(-dt/min(12,history)))
        let volume = fast.x+fast.y+fast.z
        let reference = max(0.0001,slow.x+slow.y+slow.z)
        crest = max(volume,crest*exp(-dt/35))
        let level = volume/reference
        let midShare = fast.y/max(volume,0.0001)
        let leading = midShare > max(0.54,slow.y/reference+0.075) && volume > 0.0003
        leadTime = leading ? leadTime+dt : max(0,leadTime-dt*2)
        let remaining = duration-position
        let endWindow = min(12,duration*0.14)
        let candidate:Section
        if duration > 0 && remaining <= endWindow {
            candidate = .outro
        } else if position < (duration > 0 ? min(9,duration*0.10) : 8) {
            candidate = .intro
        } else if history < 2 || crest < 0.0003 {
            candidate = .verse
        } else if level < 0.60 && volume < crest*0.52 {
            candidate = .breakdown
        } else if leadTime > 1.25 || (section == .solo && midShare > 0.53 && level > 0.78) {
            candidate = .solo
        } else if (level > 1.62 && volume > crest*0.86 && attacks > 1.1)
                    || (section == .buildup && sectionAge > 5 && level > 1.35 && attacks > 2.4)
                    || (section == .chorus && level > 0.94 && volume > crest*0.72) {
            candidate = .chorus
        } else if level > 1.12 || (section == .buildup && level > 1.04) {
            candidate = .buildup
        } else {candidate = .verse}
        if pending != candidate { pending = candidate; dwell = 0 }
        dwell += dt
        let immediate = candidate == .outro || candidate == .intro || section == .outro || section == .intro
        let accept = immediate || dwell > (candidate == .chorus ? 0.38 : 1.05)
        apply(accept ? candidate : section,dt,remaining:remaining)
    }
    private mutating func apply(_ next:Section,_ dt:Float,remaining:Float) {
        if next == .outro && section != .outro {
            outroStart = weights
            outroLength = max(0.1,remaining)
        }
        if section != next { sectionAge = 0 }
        section = next
        if next == .outro {
            let x = min(1,max(0,remaining/outroLength))
            let fade = x*x*(3-2*x)
            weights = outroStart*fade
            weights[6] = 1-fade
        } else {
            var target = SIMD8<Float>.zero
            target[Section.allCases.firstIndex(of:next)!] = 1
            weights += (target-weights)*(1-exp(-dt*(next == .chorus ? 3.4 : 1.7)))
        }
    }
}
