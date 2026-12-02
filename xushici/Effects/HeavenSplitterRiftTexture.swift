//
//  HeavenSplitterRiftTexture.swift
//  xushici
//
//  CPU-baked gray-white energy noise for rift interior (horizontal streaks).
//

import CoreGraphics
import RealityKit
import UIKit
import simd

enum HeavenSplitterRiftTexture {

    /// Soft gray→white energy field with elongated U streaks. Nil on failure.
    @MainActor
    static func makeInteriorTexture(size: Int = 256) -> TextureResource? {
        let w = max(64, min(512, size))
        let h = max(32, min(256, size / 2))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)

        func hash2(_ x: Int, _ y: Int) -> Float {
            var n = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
            n = (n ^ (n >> 13)) &* 1_274_126_177
            return Float(n & 0xFFFF) / Float(0xFFFF)
        }

        func smooth(_ t: Float) -> Float { t * t * (3 - 2 * t) }

        func valueNoise(_ u: Float, _ v: Float, gridU: Int, gridV: Int) -> Float {
            let gu = u * Float(gridU)
            let gv = v * Float(gridV)
            let x0 = Int(floor(gu))
            let y0 = Int(floor(gv))
            let tx = smooth(gu - Float(x0))
            let ty = smooth(gv - Float(y0))
            let guM = max(gridU, 1)
            let gvM = max(gridV, 1)
            let x0m = ((x0 % guM) + guM) % guM
            let y0m = ((y0 % gvM) + gvM) % gvM
            let x1m = (x0m + 1) % guM
            let y1m = (y0m + 1) % gvM
            let a = hash2(x0m, y0m)
            let b = hash2(x1m, y0m)
            let c = hash2(x0m, y1m)
            let d = hash2(x1m, y1m)
            let ab = a + (b - a) * tx
            let cd = c + (d - c) * tx
            return ab + (cd - ab) * ty
        }

        for y in 0..<h {
            for x in 0..<w {
                let u = Float(x) / Float(w)
                let v = Float(y) / Float(h)
                // Anisotropic: stretch noise along U for filament feel.
                let n =
                    valueNoise(u, v, gridU: 14, gridV: 3) * 0.45 +
                    valueNoise(u + 0.17, v + 0.09, gridU: 28, gridV: 5) * 0.35 +
                    valueNoise(u + 0.41, v + 0.23, gridU: 48, gridV: 9) * 0.20
                // Center of V brighter (rift core), edges darker.
                let vDist = abs(v - 0.5) * 2
                let center = max(0, 1 - vDist * 1.15)
                let bright = min(1, max(0, n * 0.75 + center * 0.55))
                // Near-black void with subtle gray-white filaments.
                let filament = 0.018 + bright * 0.46
                let r = UInt8(min(255, max(0, Int(filament * 255))))
                let g = UInt8(min(255, max(0, Int(filament * 255))))
                let b = UInt8(min(255, max(0, Int((filament + 0.012) * 255))))
                let i = (y * w + x) * 4
                // BGRA
                pixels[i + 0] = b
                pixels[i + 1] = g
                pixels[i + 2] = r
                pixels[i + 3] = 255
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
            print("HeavenSplitterRiftTexture: CGContext/makeImage failed")
            return nil
        }

        do {
            return try TextureResource(
                image: cgImage,
                options: TextureResource.CreateOptions(semantic: .color)
            )
        } catch {
            print("HeavenSplitterRiftTexture: TextureResource failed — \(error)")
            return nil
        }
    }
}
