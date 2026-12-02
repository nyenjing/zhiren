//
//  CelNoiseCoreTexture.swift
//  xushici
//
//  Fast CPU B&W noise texture + UV sphere. Never traps (no try!).
//

import CoreGraphics
import RealityKit
import UIKit
import simd

enum CelNoiseCoreTexture {

    /// Irregular black/white regions. Returns nil on failure (caller uses solid unlit).
    @MainActor
    static func makeBWNoiseTexture(size: Int = 128, threshold: Float = 0.48) -> TextureResource? {
        let w = max(32, min(256, size))
        let h = w
        var pixels = [UInt8](repeating: 0, count: w * h * 4)

        func hash2(_ x: Int, _ y: Int) -> Float {
            var n = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
            n = (n ^ (n >> 13)) &* 1_274_126_177
            return Float(n & 0xFFFF) / Float(0xFFFF)
        }

        func smooth(_ t: Float) -> Float { t * t * (3 - 2 * t) }

        func valueNoise(_ u: Float, _ v: Float, grid: Int) -> Float {
            let gu = u * Float(grid)
            let gv = v * Float(grid)
            let x0 = Int(floor(gu))
            let y0 = Int(floor(gv))
            let tx = smooth(gu - Float(x0))
            let ty = smooth(gv - Float(y0))
            let g = max(grid, 1)
            let x0m = ((x0 % g) + g) % g
            let y0m = ((y0 % g) + g) % g
            let x1m = (x0m + 1) % g
            let y1m = (y0m + 1) % g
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
                let n =
                    valueNoise(u, v, grid: 5) * 0.55 +
                    valueNoise(u + 0.13, v + 0.07, grid: 9) * 0.30 +
                    valueNoise(u + 0.29, v + 0.41, grid: 17) * 0.15
                let c: UInt8 = n > threshold ? 255 : 10
                let i = (y * w + x) * 4
                // BGRA
                pixels[i + 0] = c
                pixels[i + 1] = c
                pixels[i + 2] = c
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
            print("CelNoiseCoreTexture: CGContext/makeImage failed")
            return nil
        }

        do {
            return try TextureResource(
                image: cgImage,
                options: TextureResource.CreateOptions(semantic: .color)
            )
        } catch {
            print("CelNoiseCoreTexture: TextureResource failed — \(error)")
            return nil
        }
    }

    static func makeUVSphereMesh(radius: Float, segments: Int = 32) throws -> MeshResource {
        let segs = max(12, min(64, segments))
        let rings = max(6, segs / 2)
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let vertCount = (rings + 1) * (segs + 1)
        positions.reserveCapacity(vertCount)
        normals.reserveCapacity(vertCount)
        uvs.reserveCapacity(vertCount)
        indices.reserveCapacity(rings * segs * 6)

        for r in 0...rings {
            let v = Float(r) / Float(rings)
            let phi = v * Float.pi
            let y = cos(phi)
            let ringR = sin(phi)
            for s in 0...segs {
                let u = Float(s) / Float(segs)
                let theta = u * 2 * Float.pi
                let dir = SIMD3(ringR * cos(theta), y, ringR * sin(theta))
                positions.append(dir * radius)
                normals.append(dir)
                uvs.append(SIMD2(u, v))
            }
        }

        let stride = segs + 1
        for r in 0..<rings {
            for s in 0..<segs {
                let i0 = UInt32(r * stride + s)
                let i1 = i0 + 1
                let i2 = i0 + UInt32(stride)
                let i3 = i2 + 1
                indices.append(contentsOf: [i0, i2, i1, i1, i2, i3])
            }
        }

        var desc = MeshDescriptor(name: "celNoiseCoreUVSphere")
        desc.positions = MeshBuffers.Positions(positions)
        desc.normals = MeshBuffers.Normals(normals)
        desc.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        desc.primitives = .triangles(indices)
        return try MeshResource.generate(from: [desc])
    }
}
