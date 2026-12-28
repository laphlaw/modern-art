import Foundation
import Metal

@main struct LensTests {
    static func main() throws {
        guard let gpu = MTLCreateSystemDefaultDevice() else {
            print("Skipping lens tests without a Metal device")
            return
        }
        let shader = try ShaderSource.load(from: URL(fileURLWithPath: "Shaders"))
        let lib = try gpu.makeLibrary(source: shader, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = lib.makeFunction(name: "bulletVertex")
        d.fragmentFunction = lib.makeFunction(name: "bulletSurface")
        let b = d.colorAttachments[0]!
        b.pixelFormat = .bgra8Unorm
        b.isBlendingEnabled = true
        b.sourceRGBBlendFactor = .sourceAlpha
        b.destinationRGBBlendFactor = .oneMinusSourceAlpha
        let pipeline = try gpu.makeRenderPipelineState(descriptor: d)
        let td = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 512, height: 512, mipmapped: false)
        td.storageMode = .shared
        td.usage = [.renderTarget, .shaderRead]
        let tex = gpu.makeTexture(descriptor: td)!
        let queue = gpu.makeCommandQueue()!
        let blank = gpu.makeTexture(descriptor: td)!
        // Compare projected bullet area after contact and near the camera.
        for disc: Float in [0, 1] {
            for angle: Float in [-89, -60, 0, 60, 89] {
                let yaw = angle * Float.pi / 180
                var counts = [Int]()
                for step: Float in [0.1, 0.5, 0.8] {
                    var u = [Float](repeating: 0, count: 44)
                    u[0] = 512
                    u[1] = 512
                    u[5] = 1
                    u[24] = 3.5
                    u[29] = 3.5 + step * 3.5
                    u[30] = 1
                    u[31] = 0.27 * cos(yaw) + 2.63 * sin(yaw)
                    u[32] = 0.1
                    u[33] = 2.63 * cos(yaw) - 0.27 * sin(yaw) + 0.012
                    u[35] = 0.024
                    u[37] = yaw
                    u[38] = disc
                    let pass = MTLRenderPassDescriptor()
                    let a = pass.colorAttachments[0]!
                    a.texture = tex
                    a.loadAction = .clear
                    a.storeAction = .store
                    let cmd = queue.makeCommandBuffer()!
                    let en = cmd.makeRenderCommandEncoder(descriptor: pass)!
                    en.setRenderPipelineState(pipeline)
                    en.setVertexBytes(&u, length: 176, index: 0)
                    en.setFragmentTexture(blank, index: 0)
                    en.setFragmentBytes(&u, length: 176, index: 0)
                    en.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 48 * 16 * 6)
                    en.endEncoding()
                    cmd.commit()
                    cmd.waitUntilCompleted()
                    var pixels = [UInt32](repeating: 0, count: 512 * 512)
                    tex.getBytes(
                        &pixels, bytesPerRow: 2048, from: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0)
                    counts.append(pixels.filter { ($0 & 0xffffff) > 0 }.count)
                }
                print(disc == 0 ? "Jewel Case" : "CD", angle, counts)
                precondition(counts[0] >= 50 && counts[1] > counts[0] && counts[2] >= counts[0] * 6)
            }
        }
    }
}
