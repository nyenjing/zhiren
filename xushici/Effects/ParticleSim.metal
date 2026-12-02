//
//  ParticleSim.metal
//  xushici — GPU particle sim + LowLevelMesh vertex populate (WWDC24-style).
//

#include <metal_stdlib>
using namespace metal;

struct Particle {
    float4 position; // xyz
    float4 velocity; // xyz
    float4 rest;     // xyz rest pose in field-local space
};

struct RepulsionSampleGPU {
    float4 positionRadius; // xyz = local position, w = radius
};

struct SimUniforms {
    float dt;
    float spring;
    float damping;
    float repulsionStrength;
    float halfExtent;
    uint particleCount;
    uint sampleCount;
    uint colorBGRA;
};

// Packed to 16 bytes — must match Swift ParticleVertex (3×float + uint).
struct ParticleVertex {
    packed_float3 position;
    uint color;
};

kernel void simulateAndPopulateParticles(
    device Particle *particles [[buffer(0)]],
    device const RepulsionSampleGPU *samples [[buffer(1)]],
    constant SimUniforms &uniforms [[buffer(2)]],
    device ParticleVertex *vertices [[buffer(3)]],
    uint id [[thread_position_in_grid]])
{
    if (id >= uniforms.particleCount) {
        return;
    }

    Particle p = particles[id];
    float3 pos = p.position.xyz;
    float3 vel = p.velocity.xyz;
    float3 rest = p.rest.xyz;

    float3 force = float3(0.0);
    uint sampleCount = uniforms.sampleCount;
    for (uint s = 0; s < sampleCount; ++s) {
        float4 sr = samples[s].positionRadius;
        float3 samplePos = sr.xyz;
        float radius = sr.w;
        float3 delta = pos - samplePos;
        float dist = length(delta);
        if (dist < radius && dist > 1e-5) {
            float t = 1.0 - dist / radius;
            float w = t * t * t;
            force += (delta / dist) * (uniforms.repulsionStrength * w);
        }
    }

    float3 toRest = rest - pos;
    float dt = uniforms.dt;
    vel += toRest * (uniforms.spring * dt) + force * dt;
    vel *= max(0.0, 1.0 - uniforms.damping * dt);
    pos += vel * dt;

    p.position = float4(pos, 0.0);
    p.velocity = float4(vel, 0.0);
    particles[id] = p;

    float he = uniforms.halfExtent;
    uint color = uniforms.colorBGRA;
    uint base = id * 4u;
    vertices[base + 0].position = pos + float3(-he, -he, 0.0);
    vertices[base + 0].color = color;
    vertices[base + 1].position = pos + float3( he, -he, 0.0);
    vertices[base + 1].color = color;
    vertices[base + 2].position = pos + float3( he,  he, 0.0);
    vertices[base + 2].color = color;
    vertices[base + 3].position = pos + float3(-he,  he, 0.0);
    vertices[base + 3].color = color;
}

// MARK: - Energy sphere self-cycling attract / repulse field

struct EnergyFieldUniforms {
    float dt;
    float spring;
    float damping;
    float centerForce; // classic: signed; inhale: magnitude (pull inward)
    float halfExtent;
    float outerRadius;
    float innerRadius;
    uint particleCount;
    uint colorBGRA;
    uint mode; // 0 = classic spring+force (red), 1 = inhale outer→inner (blue)
};

static float hash11(float x) {
    return fract(sin(x * 12.9898) * 43758.5453);
}

kernel void simulateEnergyFieldParticles(
    device Particle *particles [[buffer(0)]],
    constant EnergyFieldUniforms &uniforms [[buffer(1)]],
    device ParticleVertex *vertices [[buffer(2)]],
    uint id [[thread_position_in_grid]])
{
    if (id >= uniforms.particleCount) {
        return;
    }

    Particle p = particles[id];
    float3 pos = p.position.xyz;
    float3 vel = p.velocity.xyz;
    float3 rest = p.rest.xyz;
    float dt = uniforms.dt;

    if (uniforms.mode == 1u) {
        // Blue inhale: outer shell → core, then recycle to outer.
        float dist = length(pos);
        float3 basis = length(rest) > 1e-4 ? normalize(rest) : float3(0.0, 1.0, 0.0);
        float3 radial = dist > 1e-4 ? (pos / dist) : basis;
        float pull = abs(uniforms.centerForce);
        float3 force = -radial * pull * smoothstep(uniforms.innerRadius, uniforms.outerRadius, max(dist, uniforms.innerRadius));
        // Small jitter so paths are less radial-perfect.
        float j = hash11(float(id) * 0.17 + dt * 40.0);
        float3 tang = normalize(cross(radial, float3(0.2, 1.0, 0.1) + float3(j, 1.0 - j, j * 0.5)));
        force += tang * (pull * 0.12 * (j - 0.5));

        vel += force * dt;
        vel *= max(0.0, 1.0 - uniforms.damping * dt);
        pos += vel * dt;

        if (length(pos) < uniforms.innerRadius) {
            float rad = uniforms.outerRadius * (0.90 + 0.10 * hash11(float(id) + 9.1));
            pos = basis * rad;
            vel = -basis * (pull * 0.07) + tang * (pull * 0.03);
        }
    } else {
        // Classic: spring to rest + signed radial force (red repulse).
        float3 force = float3(0.0);
        float dist = length(pos);
        if (dist > 1e-4) {
            float w = smoothstep(0.02, 0.28, dist);
            force += (pos / dist) * (uniforms.centerForce * w);
        }
        float3 toRest = rest - pos;
        vel += toRest * (uniforms.spring * dt) + force * dt;
        vel *= max(0.0, 1.0 - uniforms.damping * dt);
        pos += vel * dt;
    }

    p.position = float4(pos, 0.0);
    p.velocity = float4(vel, 0.0);
    particles[id] = p;

    float he = uniforms.halfExtent;
    uint color = uniforms.colorBGRA;
    uint base = id * 4u;
    vertices[base + 0].position = pos + float3(-he, -he, 0.0);
    vertices[base + 0].color = color;
    vertices[base + 1].position = pos + float3( he, -he, 0.0);
    vertices[base + 1].color = color;
    vertices[base + 2].position = pos + float3( he,  he, 0.0);
    vertices[base + 2].color = color;
    vertices[base + 3].position = pos + float3(-he,  he, 0.0);
    vertices[base + 3].color = color;
}
