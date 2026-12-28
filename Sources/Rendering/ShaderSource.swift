import Foundation

enum ShaderSource {
    static func load(from resources: URL) throws -> String {
        // Compile as one translation unit so effects share geometry and lens helpers.
        let shaders = [
            "Scene", "Glass", "Projectile", "Burn", "Lens", "Debris", "Case", "Ash", "Insert", "KidA",
            "World", "Disc",
        ]
        return try shaders.map { name in
            try String(contentsOf: resources.appendingPathComponent(name + ".metal"), encoding: .utf8)
        }.joined(separator: "\n")
    }
}
