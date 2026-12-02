//
//  HeavenSplitterFullShaders.metal
//  xushici
//
//  Native Metal GPU compute simulation + LowLevelMesh vertex generation for
//  Heaven Splitter (一剑开天) particle families:
//    kind 0 = SlashSparks (fast bilateral white/ice-blue velocity-stretched sparks)
//    kind 1 = RiftParticles (jagged-lip drifting & twinkling energy motes)
//    kind 2 = ResidualEmbers (post-closure slow violet/ice-blue lingering motes)
//

#include <metal_stdlib>
using namespace metal;

struct HSFGPUParticle {
    float4 posAge;    // xyz = stage-local position, w = age (< 0 means delayed before birth)
    float4 velLife;   // xyz = stage-local velocity (m/s), w = lifeSpan (s)
    float4 colorSize; // rgb = base linear color, w = base half-size (m)
    float4 params;    // x = kind (0/1/2), y = seed, z = drag, w = stretchFactor
};

struct HSFParticleUniforms {
    float dt;
    float elapsed;
    float masterOpacity;
    float riftOpen;
    uint particleCount;
    uint activeFlag;
    uint pad0;
    uint pad1;
};

// 24-byte packed vertex matching Swift HSFParticleVertex (float3 + float2 + uchar4_bgra).
struct HSFParticleVertex {
    packed_float3 position;
    packed_float2 uv;
    uint color;
};

static inline uint hsfPackBGRA(float3 rgb, float alpha) {
    float a = clamp(alpha, 0.0f, 1.0f);
    float3 c = clamp(rgb, float3(0.0f), float3(1.0f));
    uint b = uint(c.z * 255.0f + 0.5f);
    uint g = uint(c.y * 255.0f + 0.5f);
    uint r = uint(c.x * 255.0f + 0.5f);
    uint au = uint(a * 255.0f + 0.5f);
    return (au << 24) | (r << 16) | (g << 8) | b;
}

static inline void hsfWriteDegenerateQuad(device HSFParticleVertex *vertices, uint base) {
    for (uint k = 0; k < 4u; ++k) {
        vertices[base + k].position = packed_float3(0.0f, 0.0f, 0.0f);
        vertices[base + k].uv = packed_float2(0.0f, 0.0f);
        vertices[base + k].color = 0u;
    }
}

kernel void simulateHeavenSplitterParticles(
    device HSFGPUParticle *particles [[buffer(0)]],
    constant HSFParticleUniforms &u [[buffer(1)]],
    device HSFParticleVertex *vertices [[buffer(2)]],
    uint id [[thread_position_in_grid]]
) {
    if (id >= u.particleCount) {
        return;
    }

    uint base = id * 4u;
    if (u.activeFlag == 0u || u.masterOpacity <= 0.001f) {
        hsfWriteDegenerateQuad(vertices, base);
        return;
    }

    HSFGPUParticle p = particles[id];
    float age = p.posAge.w + u.dt;
    float life = max(p.velLife.w, 0.05f);

    // Waiting for staggered birth delay.
    if (age < 0.0f) {
        p.posAge.w = age;
        particles[id] = p;
        hsfWriteDegenerateQuad(vertices, base);
        return;
    }

    // Expired particle.
    if (age >= life) {
        p.posAge.w = age;
        particles[id] = p;
        hsfWriteDegenerateQuad(vertices, base);
        return;
    }

    float normAge = clamp(age / life, 0.0f, 1.0f);
    float3 pos = p.posAge.xyz;
    float3 vel = p.velLife.xyz;
    float kind = p.params.x;
    float seed = p.params.y;
    float drag = p.params.z;
    float stretch = p.params.w;

    if (kind < 0.5f) {
        // 0 = SlashSparks: crisp ballistic burst with air drag and slight gravity droop.
        vel *= max(0.0f, 1.0f - drag * u.dt);
        vel.y -= 0.45f * u.dt;
        pos += vel * u.dt;
    } else if (kind < 1.5f) {
        // 1 = RiftParticles: turbulent curl drift along the torn spatial edges.
        float waveA = sin(u.elapsed * 3.6f + seed * 37.0f + pos.x * 0.55f);
        float waveB = cos(u.elapsed * 2.9f + seed * 53.0f + pos.y * 2.2f);
        float3 curl = float3(waveB * 0.35f, waveA * 0.55f, sin(u.elapsed * 2.1f + seed * 19.0f) * 0.40f);
        vel = mix(vel, curl, clamp(u.dt * 2.2f, 0.0f, 1.0f));
        pos += vel * u.dt;
    } else {
        // 2 = ResidualEmbers: slow upward/lateral ethereal float after rift closure.
        float sway = sin(u.elapsed * 1.9f + seed * 41.0f);
        vel.x += sway * 0.25f * u.dt;
        vel.y += 0.18f * u.dt;
        vel *= max(0.0f, 1.0f - drag * u.dt);
        pos += vel * u.dt;
    }

    p.posAge = float4(pos, age);
    p.velLife = float4(vel, life);
    particles[id] = p;

    // Envelope & subtle non-strobing twinkle.
    float fadeIn = smoothstep(0.0f, 0.10f, normAge);
    float fadeOut = 1.0f - smoothstep(0.45f, 1.0f, normAge);
    float twinkle = (kind > 0.5f)
        ? (0.78f + 0.22f * sin(u.elapsed * 6.5f + seed * 62.83f))
        : 1.0f;

    float alpha = fadeIn * fadeOut * twinkle * u.masterOpacity;
    if (alpha <= 0.01f) {
        hsfWriteDegenerateQuad(vertices, base);
        return;
    }

    float baseHalf = p.colorSize.w * (0.55f + 0.45f * (1.0f - normAge * 0.65f));
    float3 rightAxis = float3(baseHalf, 0.0f, 0.0f);
    float3 upAxis = float3(0.0f, baseHalf, 0.0f);

    // Velocity-aligned streak for SlashSparks.
    if (kind < 0.5f) {
        float2 v2 = vel.xy;
        float speed2 = length(v2);
        if (speed2 > 0.05f) {
            float2 dir2 = v2 / speed2;
            float2 perp2 = float2(-dir2.y, dir2.x);
            float elong = baseHalf * (1.0f + stretch * clamp(speed2 * 0.22f, 0.2f, 2.8f));
            rightAxis = float3(dir2.x * elong, dir2.y * elong, vel.z * 0.02f);
            upAxis = float3(perp2.x * baseHalf * 0.72f, perp2.y * baseHalf * 0.72f, 0.0f);
        }
    }

    uint packedColor = hsfPackBGRA(p.colorSize.xyz, alpha);

    vertices[base + 0].position = packed_float3(pos - rightAxis - upAxis);
    vertices[base + 0].uv = packed_float2(0.0f, 0.0f);
    vertices[base + 0].color = packedColor;

    vertices[base + 1].position = packed_float3(pos + rightAxis - upAxis);
    vertices[base + 1].uv = packed_float2(1.0f, 0.0f);
    vertices[base + 1].color = packedColor;

    vertices[base + 2].position = packed_float3(pos + rightAxis + upAxis);
    vertices[base + 2].uv = packed_float2(1.0f, 1.0f);
    vertices[base + 2].color = packedColor;

    vertices[base + 3].position = packed_float3(pos - rightAxis + upAxis);
    vertices[base + 3].uv = packed_float2(0.0f, 1.0f);
    vertices[base + 3].color = packedColor;
}
