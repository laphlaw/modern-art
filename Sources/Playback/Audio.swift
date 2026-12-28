import CoreAudio
import Foundation

final class Meter {
    var tap: AudioObjectID = 0, device: AudioObjectID = 0
    var proc: AudioDeviceIOProcID?
    private var low: Float = 0, baseline: Float = 0.001
    private var last = -1.0
    private let lock = NSLock()
    private var peak: Float = 0
    private var midLP: Float = 0
    private var bands = SIMD3<Float>.zero
    private var average = SIMD3<Float>(repeating:0.01)
    private var transientTime = -1.0
    private var raw = SIMD3<Float>.zero
    private var frames: Float = 0
    func snapshot() -> (SIMD4<Float>,SIMD3<Float>) {
        lock.lock(); defer { lock.unlock() }
        defer { peak = 0; bands = .zero; raw = .zero; frames = 0 }
        return (SIMD4(peak,bands.x,bands.y,bands.z),raw/max(1,frames))
    }
    func analyze(_ samples: UnsafePointer<Float>, _ count: Int, _ strideSize: Int, _ now: Double) {
        var sum: Float = 0, mids: Float = 0, highs: Float = 0
        for i in stride(from: 0, to: count, by: strideSize) {
            low += 0.019 * (samples[i] - low)
            midLP += 0.32 * (samples[i] - midLP)
            let mid = midLP - low, high = samples[i] - midLP
            mids += mid * mid
            highs += high * high
            sum += low * low
        }
        let energy = sqrt(sum / Float(max(1,count / strideSize)))
        let hit = energy > max(0.004, baseline * 1.55) && now-last > 0.23
        baseline += (energy-baseline) * 0.055
        if hit { last = now }
        let n = Float(max(1,count / strideSize))
        let m = sqrt(mids/n), h = sqrt(highs/n)
        let attack = now-transientTime > 0.14 && (hit || m > max(0.015,average.x*2.3) || h > max(0.009,average.y*3))
        if attack { transientTime = now }
        average += (SIMD3(m,h,energy)-average)*0.025
        if lock.try() {
            raw += SIMD3(energy,m,h)*n; frames += n
            peak = max(peak, hit ? 1 : min(0.48, energy / max(baseline,0.018) * 0.23))
            bands.x = max(bands.x,min(1,m/max(0.045,average.x*1.6)))
            bands.y = max(bands.y,min(1,h/max(0.018,average.y*1.9)))
            if attack { bands.z = 1 }
            lock.unlock()
        }
    }
    func start() -> Bool {
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.name = "Modern Art Beat Sync"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(desc,&tap) == noErr else { return false }
        let properties: [String:Any] = [
            kAudioAggregateDeviceNameKey:"Modern Art",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:desc.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(properties as CFDictionary,&device) == 0,
              AudioDeviceCreateIOProcIDWithBlock(&proc,device,nil,{ [weak self] _, input, _, _, _ in
                let buf = input.pointee.mBuffers
                guard let ptr = buf.mData else { return }
                self?.analyze(ptr.assumingMemoryBound(to:Float.self),Int(buf.mDataByteSize)/4,max(1,Int(buf.mNumberChannels)),ProcessInfo.processInfo.systemUptime)
              }) == 0, AudioDeviceStart(device,proc) == 0 else { stop(); return false }
        return true
    }
    func stop() {
        if let proc { AudioDeviceStop(device,proc); AudioDeviceDestroyIOProcID(device,proc) }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; device = 0; tap = 0
    }
}

// One depth impulse per onset. Unlike the continuous energy meter, the
// attack takes about 40 ms and relaxes even if the bass note is sustained.
struct BeatDisplacement {
    private var age:Float=1
    private var amplitude:Float=0
    private(set) var value:Float=0
    mutating func step(dt:Float,levels:SIMD4<Float>) {
        guard dt>0 else {return}
        let kick=levels.x>=0.99
        let accent=levels.w>=0.99 && levels.y>0.45
        if (kick || accent) && age>0.095 {
            amplitude=kick ? 1:0.52
            age=0
        }
        age+=dt
        let x=age/0.041
        value=amplitude*x*exp(1-x)
    }
}
