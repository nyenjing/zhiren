//
//  SkyboxFactory.swift
//  xushici
//

import RealityKit
import UIKit

enum SkyboxFactory {
    /// Unit sphere (radius 1). Caller scales. Inverted so the texture is visible from inside.
    @MainActor
    static func makeSkySphere(texture: TextureResource, opacity: Float = 1) -> ModelEntity {
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        if opacity < 0.999 {
            material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        }

        let entity = ModelEntity(
            mesh: .generateSphere(radius: 1),
            materials: [material]
        )
        entity.scale = SIMD3(-1, 1, 1)
        return entity
    }

    /// Ground group: opaque underplate + glass disk with radial blue.
    /// Mesh radius 8; caller scales via `groundR / 8`.
    @MainActor
    static func makeGroundDisk(radius: Float = 8) -> Entity {
        let root = Entity()
        root.name = "VirtualGround"

        let under = ModelEntity(
            mesh: makeDiskMesh(radius: radius, y: 0, name: "GroundUnder"),
            materials: [UnlitMaterial(color: UIColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 1))]
        )
        under.name = "GroundUnderplate"
        root.addChild(under)

        let glassMat = makeGlassGroundMaterial(texture: makeRadialBlueTexture())
        let glass = ModelEntity(
            mesh: makeDiskMesh(radius: radius * 0.998, y: 0.012, name: "GroundGlass"),
            materials: [glassMat]
        )
        glass.name = "GroundGlass"
        root.addChild(glass)

        root.position = SIMD3(0, 0.01, 0)
        return root
    }

    @MainActor
    static func makeGlassGroundMaterial(texture: TextureResource) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: .white, texture: .init(texture))
        material.roughness = .init(floatLiteral: 0.06)
        material.metallic = .init(floatLiteral: 0.0)
        material.clearcoat = .init(floatLiteral: 1.0)
        material.clearcoatRoughness = .init(floatLiteral: 0.04)
        material.specular = .init(floatLiteral: 0.85)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.78))
        return material
    }

    @MainActor
    static func makeDiskMesh(radius: Float, y: Float, name: String, rings: Int = 24, segments: Int = 48) -> MeshResource {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        let up = SIMD3<Float>(0, 1, 0)
        positions.append(SIMD3(0, y, 0))
        normals.append(up)
        uvs.append(SIMD2(0.5, 0.5))

        for ring in 1...rings {
            let rr = radius * Float(ring) / Float(rings)
            for seg in 0..<segments {
                let a = Float(seg) / Float(segments) * Float.pi * 2
                let x = sin(a) * rr
                let z = cos(a) * rr
                positions.append(SIMD3(x, y, z))
                normals.append(up)
                uvs.append(SIMD2(x / radius * 0.5 + 0.5, z / radius * 0.5 + 0.5))
            }
        }

        for seg in 0..<segments {
            let i0: UInt32 = 0
            let i1 = UInt32(1 + seg)
            let i2 = UInt32(1 + (seg + 1) % segments)
            indices.append(contentsOf: [i0, i1, i2])
        }

        for ring in 1..<rings {
            let innerBase = UInt32(1 + (ring - 1) * segments)
            let outerBase = UInt32(1 + ring * segments)
            for seg in 0..<segments {
                let next = (seg + 1) % segments
                let i0 = innerBase + UInt32(seg)
                let i1 = outerBase + UInt32(seg)
                let i2 = outerBase + UInt32(next)
                let i3 = innerBase + UInt32(next)
                indices.append(contentsOf: [i0, i1, i2, i0, i2, i3])
            }
        }

        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffer(positions)
        descriptor.normals = MeshBuffer(normals)
        descriptor.textureCoordinates = MeshBuffer(uvs)
        descriptor.primitives = .triangles(indices)
        return try! MeshResource.generate(from: [descriptor])
    }

    /// Deep blue center → light blue rim (glass disk).
    @MainActor
    static func makeRadialBlueTexture() -> TextureResource {
        let size = CGSize(width: 512, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let colors = [
                UIColor(red: 0.05, green: 0.12, blue: 0.42, alpha: 1).cgColor,
                UIColor(red: 0.18, green: 0.42, blue: 0.78, alpha: 1).cgColor,
                UIColor(red: 0.55, green: 0.78, blue: 0.98, alpha: 1).cgColor,
            ] as CFArray
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.45, 1]
            ) else { return }
            ctx.cgContext.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: size.width * 0.5,
                options: [.drawsAfterEndLocation]
            )
        }
        let cgImage = image.cgImage ?? SolidFallback.cgImage
        return try! TextureResource(
            image: cgImage,
            options: TextureResource.CreateOptions(semantic: .color)
        )
    }

    /// Sky sphere texture — deep navy starfield (replaces dusk gradient).
    @MainActor
    static func makeGradientTexture() -> TextureResource {
        makeStarfieldTexture()
    }

    @MainActor
    static func makeStarfieldTexture() -> TextureResource {
        let size = CGSize(width: 1024, height: 1024)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.01, green: 0.02, blue: 0.06, alpha: 1).cgColor,
                UIColor(red: 0.02, green: 0.05, blue: 0.14, alpha: 1).cgColor,
                UIColor(red: 0.04, green: 0.08, blue: 0.18, alpha: 1).cgColor,
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.55, 1]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: size.width * 0.5, y: size.height),
                    end: CGPoint(x: size.width * 0.5, y: 0),
                    options: []
                )
            }

            var seed: UInt64 = 0xC0FFEE
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1
                return CGFloat((seed >> 33) & 0x7FFF) / CGFloat(0x7FFF)
            }
            for _ in 0..<1600 {
                let x = rnd() * size.width
                let y = rnd() * size.height
                let s = 0.4 + rnd() * 1.8
                let a = 0.35 + rnd() * 0.65
                UIColor(red: 0.7 + rnd() * 0.3, green: 0.85 + rnd() * 0.15, blue: 1, alpha: a).setFill()
                cg.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
            }
            for _ in 0..<48 {
                let x = rnd() * size.width
                let y = rnd() * size.height
                let s = 2.0 + rnd() * 2.5
                UIColor(red: 0.6, green: 0.9, blue: 1, alpha: 0.95).setFill()
                cg.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
            }
        }
        let cgImage = image.cgImage ?? SolidFallback.cgImage
        return try! TextureResource(
            image: cgImage,
            options: TextureResource.CreateOptions(semantic: .color)
        )
    }

    private enum SolidFallback {
        static let cgImage: CGImage = {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            var rgba: [UInt8] = [8, 12, 28, 255]
            let ctx = CGContext(
                data: &rgba,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return ctx.makeImage()!
        }()
    }
}
