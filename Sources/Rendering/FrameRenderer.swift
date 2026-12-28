import Cocoa
import MetalKit

extension Canvas {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pass = currentRenderPassDescriptor, let image = currentDrawable,
            let cmd = queue.makeCommandBuffer()
        else { return }
        let renderLens = mode == .jewelCase || mode == .director || mode == .slowBurn || mode == .spinningCD
        if renderLens {
            if lens?.width != image.texture.width || lens?.height != image.texture.height {
                let d = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: colorPixelFormat, width: image.texture.width, height: image.texture.height,
                    mipmapped: false)
                d.storageMode = .private
                d.usage = [.renderTarget, .shaderRead]
                lens = device!.makeTexture(descriptor: d)
                d.pixelFormat = .depth32Float
                lensDepth = device!.makeTexture(descriptor: d)
            }
            pass.colorAttachments[0].texture = lens
            pass.depthAttachment.texture = lensDepth
            pass.depthAttachment.storeAction = .store
        }
        let now = CACurrentMediaTime()
        let demo = demoDirector || (preview && !sync)
        let frozen = playbackPaused
        let dt: Float = frozen ? 0 : Float(min(0.08, now - lastFrame))
        lastFrame = now
        let (live, raw) = meter.snapshot()
        if !frozen {
            clock += dt
            if mode == .kidA { iceTime += dt }
            if mode == .slowBurn { burnTime += dt }
            let pulse = exp(-clock.truncatingRemainder(dividingBy: 0.61) * 10)
            let levels: SIMD4<Float> =
                demo
                ? SIMD4(pulse, 0.5 + 0.4 * sin(clock * 2), 0.4 + 0.4 * sin(clock * 17), pulse)
                : (sync ? live : .zero)
            director.step(dt, raw: sync ? raw : .zero, hit: live.x == 1 && sync, demo: demo)
            let label = (demo ? "DEMO  /  " : "") + director.label
            if label != sectionLabel {
                sectionLabel = label
                if mode == .director { onLayers?() }
            }
            energy.x = max(levels.x, energy.x * exp(-dt * 7))
            energy.y += (levels.y - energy.y) * (1 - exp(-dt * 5))
            energy.z = max(levels.z, energy.z * exp(-dt * 18))
            energy.w = max(levels.w, energy.w * exp(-dt * 9))
            phase += dt * (0.075 + 0.032 * energy.x)
        }
        var u: [Float] = [
            Float(drawableSize.width), Float(drawableSize.height), clock, energy.x, Float(mode.rawValue),
            cover == nil ? 1 : 0, hud ? 1 : 0,
            energy.y, energy.z, energy.w, maps[1] == nil ? 0 : 1, maps[3] == nil ? 0 : 1, phase,
        ]
        u += director.uniforms
        // A compact cut of the same shot plays once on entering a breakdown.
        if !frozen {
            let breakdown = mode == .director && director.section == .breakdown
            if breakdown && !inBreakdown { shortReplay = GlassReplay(behind: Bool.random()) }
            inBreakdown = breakdown
            if mode != .director || shortReplay?.finished == true { shortReplay = nil }
            if mode == .jewelCase || mode == .spinningCD { stepGlass(dt) }
            let cutSpeed: Float = shortReplay.map { $0.time < $0.clearance ? 1 : 3.3 } ?? 1
            shortReplay?.step(dt * cutSpeed, once: true)
        }
        let glassMode = mode == .jewelCase || mode == .spinningCD || (mode == .director && shortReplay != nil)
        let shot = shortReplay?.time ?? (glassMode ? (shotsEnabled ? replay.time : 0) : -1)
        let target = shortReplay?.target ?? replay.target
        u[18] = 0
        if mode == .slowBurn {
            // Reserve the lyric column from frame one, independent of lookup state.
            let aspect = u[0] / min(u[0], u[1])
            u[10] = 0.156 * aspect
            u[11] = min(1.26, 0.75 * aspect)
            let song = playback?()
            u[2] = song?.position ?? burnTime
            u[12] = song?.duration ?? 0
        }
        let inShot = mode == .jewelCase && bullets && replay.waitRemaining == 0
        let scan = inShot ? impactScan : backCover
        let rearImpact = inShot && cos(caseView.contactAngle) < 0 && scan != nil
        if glassMode {
            u[4] = Float(Visualization.jewelCase.rawValue)
            u[2] = shot
            u[10] = mode == .jewelCase ? angle : 0
            u[11] = mode == .jewelCase && scan != nil ? 1 : 0
        }
        u += [
            shot - 3.23, Float(shardCount), Float(frameCount), shot, 3.5, Float(vertexCount), target.x,
            target.y,
        ]
        u.append(Float(shortReplay?.seed ?? replay.seed))
        let impact = GlassReplay.contact
        let projectile = shortReplay?.projectileTime ?? (shotsEnabled ? replay.projectileTime : 0)
        u.append(projectile)
        let behind = shortReplay?.fromBehind ?? replay.fromBehind
        // A back-facing print has its own right-handed local frame.
        let discShot = mode == .spinningCD && discBullets && replay.waitRemaining == 0
        let orientation: Float =
            mode == .spinningCD
            ? (discShot ? contactTurn : discYaw)
            : (inShot ? caseView.contactAngle : (mode == .jewelCase ? angle : 0))
        let yaw = atan2(-sin(orientation), cos(orientation))
        let faceYaw = cos(yaw) < 0 ? yaw + (yaw < 0 ? Float.pi : -Float.pi) : yaw
        let launch = shortReplay?.launchVector ?? replay.launchVector
        let throughHole = discShot && replay.throughHole
        u += [
            behind ? 1 : 0, launch.x, launch.y, launch.z, mode == .jewelCase ? replay.idlePhase : 0,
            GlassReplay.shardDepth,
        ]
        u.append(rearImpact ? 1 : 0)
        u.append(faceYaw)
        u.append(mode == .spinningCD ? 1 : 0)
        u.append(cos(yaw) < 0 ? 1 : 0)
        // The bullet stays in the contact frame. Only the rotating body and
        // the fragments receive the additional angular displacement.
        u.append(discShot ? (discAngle - contactSpin) * (cos(yaw) < 0 ? -1 : 1) : 0)
        u.append(discShot ? contactTurn - discYaw : (inShot ? caseView.fragmentYaw(shot) : 0))
        u.append(inShot ? 1 : 0)
        u.append(throughHole ? 1 : 0)
        if mode == .spinningCD {
            if discTexture != nil && !discShot { discFade = playbackPaused ? 1 : min(1, discFade + dt * 2.5) }
            u[10] = discShot ? impactFade : discFade
            u[12] = discShot ? contactSpin : discAngle
        }
        if mode == .kidA {
            u[10] = Float(iceView)
            u[12] = iceTime
        }
        let world = mode == .livingWorlds && cover != nil
        if world {
            if worldReady { worldTime += dt }
            u[11] = maps[3] != nil ? 1 : 0
            u[12] = worldTime
        }
        guard let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(
            mode == .spinningCD
                ? discPipeline : (world ? worldBackground : (mode == .kidA ? iceSkyPipeline : pipeline)))
        encoder.setFragmentTexture(cover ?? blank, index: 0)
        for i in maps.indices { encoder.setFragmentTexture(maps[i] ?? blank, index: i + 1) }
        if mode == .spinningCD {
            encoder.setFragmentTexture((discShot ? impactDisc : discTexture) ?? blank, index: 1)
        }
        encoder.setFragmentBytes(&u, length: u.count * 4, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if world {
            encoder.setRenderPipelineState(worldTerrain)
            encoder.setDepthStencilState(depth)
            encoder.setVertexTexture(relief ?? cover, index: 0)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 224 * 224 * 6)
        } else if mode == .kidA {
            encoder.setRenderPipelineState(iceTerrain)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(
                type: .triangle, vertexStart: 0, vertexCount: 80 * 40 * 6, instanceCount: 36)
        }
        if !glassMode && mode == .director && u[15] + u[16] > 0.001 {
            encoder.setRenderPipelineState(particles)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.setVertexTexture(cover ?? blank, index: 0)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 160 * 160)
        }
        if mode == .spinningCD && (throughHole || shot < impact) {
            encoder.setRenderPipelineState(discBody)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 256 * 4 * 6)
        } else if mode == .slowBurn || (glassMode && shot < impact) {
            encoder.setRenderPipelineState(caseShell)
            encoder.setFragmentTexture(scan ?? blank, index: 1)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36)
        } else if glassMode {
            encoder.setRenderPipelineState(mode == .spinningCD ? discShards : glass)
            if rearImpact, let scan { encoder.setFragmentTexture(scan, index: 0) }
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.setVertexBuffer(geometry, offset: 16, index: 1)
            encoder.setVertexBuffer(geometry, offset: posesOffset, index: 2)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertexCount)
            if shot >= impact {
                encoder.setRenderPipelineState(debris)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 12 * 2400)
            }
        }
        let outgoingWake = discShot && !behind && shot > 0 && (throughHole || shot < impact + 6.5)
        if outgoingWake || (glassMode && shot > 0 && (shortReplay ?? replay).rearWakeVisible) {
            encoder.setRenderPipelineState(rearVapor)
            encoder.setDepthStencilState(sparkDepth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(
                type: .triangle, vertexStart: 0,
                vertexCount: (outgoingWake ? 336 : (throughHole ? 189 : 84)) * 6)
        }
        if glassMode && shot > 0 && (!behind || throughHole || shot >= impact)
            && (mode == .spinningCD || behind || projectile < impact + 7.5)
        {
            encoder.setRenderPipelineState(bullet)
            encoder.setDepthStencilState(depth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 48 * 16 * 6)
        }
        if glassMode && !throughHole && shot >= impact && shot < impact + 1.65 {
            encoder.setRenderPipelineState(impactSparks)
            encoder.setDepthStencilState(sparkDepth)
            encoder.setVertexBytes(&u, length: u.count * 4, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6 * 156)
        }
        encoder.endEncoding()
        if renderLens {
            let post = MTLRenderPassDescriptor()
            post.colorAttachments[0].texture = image.texture
            post.colorAttachments[0].storeAction = .store
            guard let fx = cmd.makeRenderCommandEncoder(descriptor: post) else { return }
            fx.setRenderPipelineState(focus)
            fx.setFragmentTexture(lens, index: 0)
            fx.setFragmentTexture(lensDepth, index: 1)
            fx.setFragmentTexture(asphalt, index: 2)
            fx.setFragmentTexture(ashPhoto, index: 3)
            fx.setFragmentBytes(&u, length: u.count * 4, index: 0)
            fx.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if mode == .slowBurn {
                fx.setRenderPipelineState(ash)
                fx.setVertexBytes(&u, length: u.count * 4, index: 0)
                fx.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 780)
            }
            fx.endEncoding()
        }
        cmd.present(image)
        cmd.commit()
    }
}
