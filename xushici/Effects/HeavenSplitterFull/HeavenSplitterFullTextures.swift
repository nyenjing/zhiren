//
//  HeavenSplitterFullTextures.swift
//  xushici
//
//  CPU-baked procedural tileable noise & radial energy textures for Heaven Splitter.
//  Channels in `makeAbyssNoiseTexture`:
//    R = high-frequency jagged tear noise (for irregular upper/lower rift edges)
//    G = anisotropic horizontal energy filaments (for flowing rift abyss & outer mist)
//    B = broad cosmic nebula swirl (for deep purple-black void modulation & shockwave)
//

import CoreGraphics
import RealityKit
import UIKit

enum HeavenSplitterFullTextures {

    @MainActor private static var cachedAbyssNoise: TextureResource?
    @MainActor private static var cachedParticleGlow: TextureResource?

    /// Tileable 3-channel procedural noise texture (cached across triggers/sessions).
    @MainActor
    static func sharedAbyssNoiseTexture() -> TextureResource? {
        if let cachedAbyssNoise { return cachedAbyssNoise }
        let built = makeAbyssNoiseTexture(width: 256, height: 128)
        cachedAbyssNoise = built
        return built
    }

    /// Soft radial glow texture for billboard energy particles (cached).
    @MainActor
    static func sharedParticleGlowTexture() -> TextureResource? {
        if let cachedParticleGlow { return cachedParticleGlow }
        let built = makeSoftParticleTexture(size: 64)
        cachedParticleGlow = built
        return built
    }

    @MainActor
    private static func makeAbyssNoiseTexture(width: Int, height: Int) -> TextureResource? {
        let w = max(64, width)
        let h = max(32, height)
        var pixels = [UInt8](repeating: 255, count: w * h * 4)

        func hash2(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
            var n = UInt32(truncatingIfNeeded: x) &* 374_761_393
                &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
                &+ seed &* 2_246_822_519
            n = (n ^ (n >> 13)) &* 1_274_126_177
            n ^= (n >> 16)
            return Float(n & 0xFFFF) / Float(0xFFFF)
        }

        func smooth(_ t: Float) -> Float {
            t * t * (3 - 2 * t)
        }

        func tileNoise(_ u: Float, _ v: Float, gx: Int, gy: Int, seed: UInt32) -> Float {
            let su = u * Float(gx)
            let sv = v * Float(gy)
            let x0 = Int(floor(su))
            let y0 = Int(floor(sv))
            let tx = smooth(su - Float(x0))
            let ty = smooth(sv - Float(y0))
            let x0m = ((x0 % gx) + gx) % gx
            let y0m = ((y0 % gy) + gy) % gy
            let x1m = (x0m + 1) % gx
            let y1m = (y0m + 1) % gy

            let a = hash2(x0m, y0m, seed)
            let b = hash2(x1m, y0m, seed)
            let c = hash2(x0m, y1m, seed)
            let d = hash2(x1m, y1m, seed)
            let ab = a + (b - a) * tx
            let cd = c + (d - c) * tx
            return ab + (cd - ab) * ty
        }

        for y in 0..<h {
            let v = Float(y) / Float(h)
            for x in 0..<w {
                let u = Float(x) / Float(w)

                // R: Crisp ridge/jagged tear noise for irregular rift boundaries.
                let rBase =
                    tileNoise(u, v, gx: 16, gy: 8, seed: 11) * 0.50 +
                    tileNoise(u, v, gx: 32, gy: 16, seed: 23) * 0.32 +
                    tileNoise(u, v, gx: 64, gy: 24, seed: 37) * 0.18
                let ridge = 1.0 - abs(rBase * 2.0 - 1.0)
                let rVal = min(1.0, max(0.0, rBase * 0.55 + ridge * ridge * 0.65))

                // G: Anisotropic horizontal filaments (stretched along U).
                let gFil =
                    tileNoise(u, v, gx: 10, gy: 28, seed: 53) * 0.46 +
                    tileNoise(u + 0.13, v + 0.07, gx: 22, gy: 52, seed: 71) * 0.34 +
                    tileNoise(u + 0.31, v + 0.19, gx: 44, gy: 80, seed: 97) * 0.20

                // B: Broad nebula billows for deep cosmic purple-black interior.
                let bNeb =
                    tileNoise(u, v, gx: 6, gy: 6, seed: 131) * 0.55 +
                    tileNoise(u + 0.29, v + 0.41, gx: 12, gy: 12, seed: 163) * 0.30 +
                    tileNoise(u + 0.61, v + 0.17, gx: 24, gy: 20, seed: 199) * 0.15

                let idx = (y * w + x) * 4
                // BGRA byte layout (premultipliedFirst + byteOrder32Little)
                pixels[idx + 0] = UInt8(min(255, max(0, Int(bNeb * 255.0))))
                pixels[idx + 1] = UInt8(min(255, max(0, Int(gFil * 255.0))))
                pixels[idx + 2] = UInt8(min(255, max(0, Int(rVal * 255.0))))
                pixels[idx + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
        )
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ), let cgImage = ctx.makeImage() else {
            return nil
        }

        // Use `.raw` so R/G/B noise channels stay linear when sampled in ShaderGraph.
        return try? TextureResource(
            image: cgImage,
            options: TextureResource.CreateOptions(semantic: .raw)
        )
    }

    @MainActor
    private static func makeSoftParticleTexture(size: Int) -> TextureResource? {
        let s = max(32, size)
        var pixels = [UInt8](repeating: 0, count: s * s * 4)

        for y in 0..<s {
            let fy = (Float(y) + 0.5) / Float(s) * 2.0 - 1.0
            for x in 0..<s {
                let fx = (Float(x) + 0.5) / Float(s) * 2.0 - 1.0
                let r = sqrt(fx * fx + fy * fy)
                let core = max(0.0, 1.0 - r / 0.35)
                let halo = max(0.0, 1.0 - r)
                let a = min(1.0, halo * halo * 0.65 + core * core * 0.55)
                let premul = UInt8(min(255, max(0, Int(a * 255.0))))
                let idx = (y * s + x) * 4
                pixels[idx + 0] = premul
                pixels[idx + 1] = premul
                pixels[idx + 2] = premul
                pixels[idx + 3] = premul
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
        )
        guard let ctx = CGContext(
            data: &pixels,
            width: s,
            height: s,
            bitsPerComponent: 8,
            bytesPerRow: s * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ), let cgImage = ctx.makeImage() else {
            return nil
        }

        return try? TextureResource(
            image: cgImage,
            options: TextureResource.CreateOptions(semantic: .color)
        )
    }
}
