import Foundation
@main struct Test {
    static func main(){
        var disc=GlassReplay()
        var recent=[Bool](),directions=Set<Int>()
        var misses=0
        for i in 0..<1000 {
            disc.schedule(disc:true)
            if i%3==0 {disc.schedule(disc:true)}
            disc.lockFlight(orientation:0,disc:true)
            recent.append(disc.throughHole)
            if recent.count>10 {recent.removeFirst()}
            if recent.count==10 {precondition(recent.filter{$0}.count>=3)}
            if disc.throughHole {misses+=1}
            let path=disc.launchVector
            let quadrant=(path.x>0 ? 1:0)+(path.y>0 ? 2:0)
            directions.insert(quadrant+(disc.fromBehind ? 4:0)+(disc.throughHole ? 8:0))
            let p=disc.target
            let r=sqrt(p.x*p.x+p.y*p.y)
            precondition(disc.throughHole ? r==0 : r>=0.22 && r<0.95)
            disc.restart()
            disc.lockFlight(orientation:0,disc:false)
            precondition(!disc.throughHole)
        }
        precondition(directions.count==16 && misses>=300)
        print("Every 10 CD launches include at least 3 misses. All quadrants covered. 1,000 Jewel Case hits.")
        for rear in [false,true] {
            disc.restart(behind:rear,disc:true,miss:true)
            let v=disc.launchVector
            let slope=sqrt(v.x*v.x+v.y*v.y)/abs(v.z)
            precondition(disc.target == .zero && 0.05*sqrt(1+slope*slope)+GlassReplay.shardDepth*slope < 0.125)
            for degree in -90...90 {
                let yaw=Float(degree) * .pi/180
                let path=disc.aimedFlight(faceYaw:yaw)
                let dz=path.x*sin(yaw)+path.z*cos(yaw)
                precondition(rear ? dz>0 : dz<0)
                let lateral=hypot(path.x*cos(yaw)-path.z*sin(yaw),path.y)
                if !rear {
                    // At the end of the pass even a 32:9 frame must be clear.
                    precondition((lateral*12/3.5-0.25)*0.40/1.25 > 1.85)
                }
                let slope=hypot(path.x,path.y)/abs(path.z)
                precondition(0.05*sqrt(1+slope*slope)+GlassReplay.shardDepth*slope < 0.125)
            }
            disc.lockFlight(orientation:0.75,disc:true)
            for fps:Float in [30,60,120] {
                var run=disc
                var frame=0
                while !run.finished {
                    run.step(1/fps)
                    frame+=1
                    precondition(Float(frame)/fps<2.2)
                    precondition(abs(run.projectileTime-Float(frame)*GlassReplay.speed/fps)<0.001)
                }
            }
            var elapsed:Float=0
            var lingering=false
            while !disc.finished {
                elapsed+=1/60
                disc.step(1/60)
                precondition(disc.projectileTime==disc.time && elapsed<3.1)
                if disc.time<GlassReplay.contact {precondition(disc.rearWakeVisible==rear)}
                if rear && disc.time>GlassReplay.contact+3.98 && disc.rearWakeVisible {lingering=true}
                precondition(abs(disc.discOffset-(disc.time-GlassReplay.contact)/GlassReplay.speed)<0.0001)
            }
            precondition(disc.time>disc.clearance && lingering==rear && !disc.rearWakeVisible)
            disc.restart(behind:rear,disc:true,miss:false)
            var wake=[disc.rearWakeVisible]
            var offsets=[disc.discOffset]
            while !disc.finished {
                let prior=disc.time
                disc.step(1/60)
                if prior<disc.clearance && disc.time>prior {
                    precondition(disc.discOffset>offsets.last!)
                }
                if disc.time<GlassReplay.contact {precondition(!disc.rearWakeVisible)}
                wake.append(disc.rearWakeVisible)
                offsets.append(disc.discOffset)
            }
            precondition(wake.contains(true)==rear && wake.elementsEqual(wake.reversed()))
            precondition(offsets.contains(where:{$0>0}))
            precondition(offsets.elementsEqual(offsets.reversed()))
        }
        print("CD full-speed passes at 30/60/120 fps, smoke, impact and reverse passed")
        let meter = Meter()
        var hits = 0, cracks = 0
        for i in 0..<200 {
            let samples:[Float] = (0..<480).map {j in i%50 < 8 ? Float(sin(Double(j)*0.013)*0.2) : 0 }
            samples.withUnsafeBufferPointer{meter.analyze($0.baseAddress!,480,1,Double(i)*0.01)}
            let levels = meter.snapshot().0
            if levels.x == 1 {hits += 1}
            if levels.w == 1 {cracks += 1}
        }
        precondition(hits == 4 && cracks == 4)
        func band(_ freq:Double)->SIMD4<Float>{
            let m = Meter()
            let samples = (0..<480).map {Float(0.03*sin(2*Double.pi*freq*Double($0)/48000))}
            samples.withUnsafeBufferPointer{m.analyze($0.baseAddress!,480,1,0)}
            return m.snapshot().0
        }
        let mid = band(700), high = band(9000)
        precondition(mid.y > high.y && high.z > mid.z)
        print("Bass, attacks, mids and treble passed")
        for hz:Float in [30,60,120] {
            var drum=BeatDisplacement()
            drum.step(dt:1/hz,levels:SIMD4(0.48,1,1,0))
            precondition(drum.value==0)
            drum.step(dt:1/hz,levels:SIMD4(1,1,1,1))
            let held=drum.value
            drum.step(dt:0,levels:.zero)
            precondition(drum.value==held)
            var peak=held
            for _ in 0..<Int(hz*0.4) {
                drum.step(dt:1/hz,levels:SIMD4(0.48,1,1,0))
                peak=max(peak,drum.value)
            }
            precondition(peak>0.95 && peak<=1 && drum.value<0.002)
            drum.step(dt:1/hz,levels:SIMD4(0,1,1,1))
            precondition(drum.value>0 && drum.value<=0.52)
        }
        print("Beat displacement, pause, decay and accent tests passed")
        var scheduled = GlassReplay()
        var waits = Set<Float>()
        for _ in 0..<100 {
            scheduled.schedule()
            let wait = scheduled.waitDuration
            waits.insert(wait)
            precondition((7...9).contains(wait))
            scheduled.step(wait/2)
            let held = scheduled.waitRemaining
            scheduled.step(0)
            precondition(scheduled.waitRemaining == held && scheduled.idlePhase == 0.5)
            scheduled.step(held)
            precondition(scheduled.time == 0 && scheduled.idlePhase == 0)
            scheduled.step(1/60)
            precondition(scheduled.time > 0)
        }
        precondition(waits.count > 90)
        print("Randomized idle intervals and pause passed")
        var replay = GlassReplay()
        var times:[Float] = [0]
        let target = replay.target, seed = replay.seed
        while !replay.finished {
            replay.step(times.count % 3 == 0 ? 0.027:0.016)
            times.append(replay.time)
            precondition(replay.target == target && replay.seed == seed && times.count < 2000)
        }
        precondition(times == Array(times.reversed()))
        replay.step(1/60)
        precondition((7...9).contains(replay.waitRemaining))
        for _ in 0..<100 {
            var flight = GlassReplay(behind: Bool.random())
            for frame in 1...23 {
                let before = flight.time
                flight.step(1/60)
                if Float(frame)/60 < 0.28+flight.clearance-3.5 {
                    precondition(abs(flight.projectileTime-Float(frame)*12.5/60)<0.0001)
                }
                if before >= flight.clearance {precondition(flight.time-before < 0.006)}
            }
        }
        print("Full speed through clearance, then slow motion: 100 strikes passed")
        print("Matched",times.count,"clock samples in both directions")
        for _ in 0..<100 {
            let old = replay.target, previousSeed = replay.seed
            replay.restart()
            precondition(previousSeed != replay.seed)
            precondition(abs(replay.target.x-old.x)+abs(replay.target.y-old.y)>=0.34)
        }
        for gain:Float in [0.01,0.0007] {
            var d = Director()
            d.transport(changed:true,time:0,duration:80,playing:true,rate:1)
            var seen = Set<Section>()
            for i in 0..<4800 {
                let t = Float(i)/60
                var signal = SIMD3<Float>(1,1,0.5)
                if t >= 20 && t < 30 {signal *= 1+(t-20)*0.075}
                if t >= 30 && t < 44 {signal *= 2.4}
                if t >= 44 && t < 56 {signal = SIMD3(0.7,4,0.6)}
                if t >= 56 && t < 65 {signal *= 0.18}
                d.step(1/60,raw:signal*gain,hit:i%30==0,demo:false)
                if seen.insert(d.section).inserted {print(Int(t),d.section)}
            }
            precondition(seen.count == 7 && d.bpm == 120 && d.uniforms[6] > 0.99)
            d.transport(changed:false,time:20,duration:80,playing:false,rate:1)
            d.step(1,raw:.zero,hit:false,demo:false)
            precondition(d.position == 20 && d.bpm == nil)
            d.transport(changed:true,time:0,duration:80,playing:true,rate:1)
            precondition(d.section == .intro && d.position == 0)
        }
    }
}
