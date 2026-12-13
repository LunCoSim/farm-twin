import bevy_core_pipeline::fullscreen_vertex_shader::FullscreenVertexOutput;
import bevy_pbr::render::utils::coords_to_viewport_uv;
import bevy_render::view::View;

//! Daytime sky over the farm, drawn by LunCoSim's procedural-sky background pass.
//!
//! It is a function of the view direction and the live Sun direction, with no texture and no
//! loop: a blue gradient from horizon to zenith, a brighter haze band at the horizon, a forward
//! glow around the Sun and the Sun disc. Below the horizon it fades into hazy ground, so the
//! edge of the mapped surroundings meets a distant land colour instead of empty sky.
//!
//! The colour goes straight into the HDR target, like LunCoSim's starfield: it is a backdrop,
//! tuned by eye against the sunlit fields, and is not a radiometric sky model. The uniform
//! blue DomeLight in the scene still lights the ground; this pass only draws the background,
//! so it costs one fullscreen fragment per sky pixel and nothing per frame on the CPU.

@group(0) @binding(0) var<uniform> view: View;

//!@ui      zenith_color    color "Zenith colour"
//!@default zenith_color    0.16,0.34,0.78
//!@ui      brightness      0 4   "Brightness"
//!@default brightness      1.0
//!@ui      horizon_color   color "Horizon haze colour"
//!@default horizon_color   0.62,0.73,0.86
//!@ui      haze_height     0.02 1 "Haze band height"
//!@default haze_height     0.22
//!@ui      ground_color    color "Distant ground colour"
//!@default ground_color    0.23,0.26,0.21
//!@ui      glow_strength   0 4   "Glow around the Sun"
//!@default glow_strength   0.8
//!@ui      glow_color      color "Glow colour"
//!@default glow_color      1.0,0.86,0.66
//!@ui      dusk_color      color "Low-Sun horizon colour"
//!@default dusk_color      0.96,0.58,0.34
//!@engine  sun_dir_world
//!@default sun_dir_world   0,1,0
//!@engine  sun_tan_radius
//!@default sun_tan_radius  0
struct Material {
    zenith_color:   vec3<f32>,
    brightness:     f32,
    horizon_color:  vec3<f32>,
    haze_height:    f32,
    ground_color:   vec3<f32>,
    glow_strength:  f32,
    glow_color:     vec3<f32>,
    dusk_color:     vec3<f32>,
    sun_dir_world:  vec3<f32>,
    sun_tan_radius: f32,
}

@group(constants::MATERIAL_BIND_GROUP) @binding(0)
var<uniform> mat: Material;

/// Sub-quantum dither so the long, smooth gradient does not band after tonemapping.
fn dither(p: vec2<f32>) -> f32 {
    let q = fract(p * vec2(0.1031, 0.1030));
    let r = q + dot(q, q.yx + 33.33);
    return fract((r.x + r.y) * r.x) - 0.5;
}

@fragment
fn fragment(in: FullscreenVertexOutput) -> @location(0) vec4<f32> {
    // The same ray reconstruction as LunCoSim's starfield and Bevy's skybox.
    let viewport_uv = coords_to_viewport_uv(in.position.xy, view.viewport);
    let clip = view.view_from_clip * vec4(viewport_uv * vec2(2.0, -2.0) + vec2(-1.0, 1.0), 1.0, 1.0);
    let d = normalize((view.world_from_view * vec4(clip.xyz / clip.w, 0.0)).xyz);
    let px = max(length(fwidth(d)), 1.0e-7);

    let sun = normalize(mat.sun_dir_world);
    let sun_height = sun.y;
    // 1 in full day, falling through sunset to a dim blue hour.
    let day = smoothstep(-0.12, 0.18, sun_height);
    // Warm the horizon when the Sun is low, and only on the Sun's side of the sky.
    let low_sun = 1.0 - smoothstep(0.0, 0.35, sun_height);
    let toward_sun = max(dot(normalize(vec2(d.x, d.z) + 1.0e-5), normalize(vec2(sun.x, sun.z) + 1.0e-5)), 0.0);
    let horizon = mix(mat.horizon_color, mat.dusk_color, low_sun * toward_sun * toward_sun * 0.85);

    let h = d.y;
    var color: vec3<f32>;
    if (h >= 0.0) {
        // Haze sits low; the blue deepens quickly above it, as seen from the ground.
        let up = pow(clamp(h / mat.haze_height, 0.0, 1.0), 0.55);
        let high = smoothstep(0.0, 1.0, h);
        color = mix(horizon, mat.zenith_color, up);
        color = mix(color, mat.zenith_color * 0.82, high * 0.5);
    } else {
        // Hazy ground beyond the mapped land: horizon haze close to the edge, then land colour.
        color = mix(horizon * 0.9, mat.ground_color, smoothstep(0.0, 0.12, -h));
    }
    color *= mix(0.08, 1.0, day);

    // Forward scattering: a broad halo and a tight aureole around the Sun.
    let mu = max(dot(d, sun), 0.0);
    let glow = (0.18 * pow(mu, 6.0) + 0.55 * pow(mu, 90.0)) * mat.glow_strength;
    color += mat.glow_color * glow * smoothstep(-0.05, 0.05, h) * mix(0.25, 1.0, day);

    if (mat.sun_tan_radius > 0.0) {
        let angle = atan2(length(cross(d, sun)), dot(d, sun));
        let radius = atan(mat.sun_tan_radius);
        let edge = max(px * 0.5, 1.0e-6);
        let disc = 1.0 - smoothstep(max(radius - edge, 0.0), radius + edge, angle);
        color += vec3(14.0, 12.5, 10.0) * disc * smoothstep(-0.01, 0.01, h);
    }

    color *= mat.brightness;
    color += dither(in.position.xy) / 255.0;
    return vec4(max(color, vec3(0.0)), 1.0);
}
