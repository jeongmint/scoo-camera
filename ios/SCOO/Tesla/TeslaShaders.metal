// 테슬라 모드 셰이더: RealityKit custom surface shaders (CustomMaterial, unlit).
// custom_parameter: xyz = camera position in the world, w = distance (m) where the fog is complete.
// TeslaScene falls back to plain materials if this library cannot be loaded, so the scene still draws.

#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

constant half3 kNight = half3(0.043h, 0.055h, 0.075h);

// 0 near the camera, 1 at the far fog distance: buildings fade into the night instead of ending at a hard edge.
static half fog(realitykit::surface_parameters params) {
    float4 custom = params.uniforms().custom_parameter();
    float d = distance(params.geometry().world_position(), custom.xyz);
    return half(smoothstep(custom.w * 0.3, custom.w, d));
}

// Translucent grey blocks, a little lighter on faces turned to the key light and toward the roof line.
[[visible]]
void teslaBuilding(realitykit::surface_parameters params) {
    half f = fog(params);
    float3 n = normalize(params.geometry().normal());
    half light = half(0.55 + 0.45 * saturate(dot(n, normalize(float3(-0.4, 0.8, 0.45)))));
    float2 uv = params.geometry().uv0();
    // uv.y is meters up the wall (roofs carry x/z instead, so clamp): a soft lift toward the top.
    half lift = half(saturate(uv.y / 40.0)) * 0.12h;
    half3 color = half3(0.58h, 0.63h, 0.70h) * light + lift;
    params.surface().set_base_color(mix(color, kNight, f));
    params.surface().set_opacity(0.5h * (1.0h - f));
}

// The outline bars: bright cyan, fogged like the walls.
[[visible]]
void teslaEdge(realitykit::surface_parameters params) {
    half f = fog(params);
    params.surface().set_base_color(mix(half3(0.55h, 0.86h, 1.0h), kNight, f));
    params.surface().set_opacity(1.0h - f * 0.95h);
}

// Ground grid every 20 m with a finer one every 5 m, drawn from the world position (no texture).
[[visible]]
void teslaGround(realitykit::surface_parameters params) {
    float3 p = params.geometry().world_position();
    float2 major = abs(fract(p.xz / 20.0 - 0.5) - 0.5) * 20.0;
    float2 minor = abs(fract(p.xz / 5.0 - 0.5) - 0.5) * 5.0;
    half line = half(1.0 - smoothstep(0.0, 0.45, min(major.x, major.y)));
    half fine = half(1.0 - smoothstep(0.0, 0.2, min(minor.x, minor.y))) * 0.35h;
    half3 color = half3(0.06h, 0.08h, 0.11h) + half3(0.20h, 0.40h, 0.55h) * max(line, fine);
    params.surface().set_base_color(mix(color, kNight, fog(params)));
}

// A soft pulsing disc under the friend's feet (uv 0…1 across the plane).
[[visible]]
void teslaGlow(realitykit::surface_parameters params) {
    float2 uv = params.geometry().uv0();
    float r = length(uv - 0.5) * 2.0;
    float pulse = 0.75 + 0.25 * sin(params.uniforms().time() * 2.4);
    half alpha = half(pow(saturate(1.0 - r), 2.2) * pulse);
    params.surface().set_base_color(half3(0.35h, 0.95h, 0.75h));
    params.surface().set_opacity(alpha);
}
