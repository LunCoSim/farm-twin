import bevy_pbr::render::forward_io::VertexOutput;
import lunco::shaders::pbr_lit::lit_n_occluded;
import lunco::shaders::lunco_noise::{fbm2d, fbm2d_gradient, noise_footprint_weight};

//! Tilled chernozem for the inspection field, lit by the scene sun.
//!
//! The field mesh carries the ridges as two flat facets each; this shader shades them as rounded ridges from the
//! row geometry below, and adds clods, a pale dry crust on the crests, damp furrow bottoms and broad moisture
//! patches. Everything is computed in world space, so nothing repeats, and every scale fades out once it is smaller
//! than a few pixels, so far ground stays steady without mipmaps. The field is level, so the noise is planar (x, z),
//! which costs half as much as the 3D noise.
//!
//! Colours are linear albedo. The defaults follow Sentinel-2 surface reflectance of bare chernozem in Vojvodina
//! (red about 0.13, green 0.10, blue 0.07); wet soil is roughly half as bright.

//!@ui      dry_color      color       "Dry soil"
//!@default dry_color      0.14,0.095,0.062
//!@ui      roughness      0.3 1       "Dry roughness"
//!@default roughness      0.95
//!@ui      wet_color      color       "Wet soil"
//!@default wet_color      0.055,0.04,0.031
//!@ui      moisture       0 1         "Surface moisture"
//!@default moisture      0.2
//!@ui      crust_color    color       "Dry crust"
//!@default crust_color    0.2,0.155,0.115
//!@ui      row_pitch      0.3 5       "Row pitch (m)"
//!@default row_pitch      1.75
//!@ui      row_across_x   -1 1        "Across-row direction, x"
//!@default row_across_x   1
//!@ui      row_across_z   -1 1        "Across-row direction, z"
//!@default row_across_z   0
//!@ui      row_offset     -1000 1000  "Ridge crest offset along the across-row direction (m)"
//!@default row_offset     0
//!@ui      ridge_height   0 0.5       "Ridge height (m)"
//!@default ridge_height   0.22
//!@ui      clod_size      0.01 0.5    "Clod size (m)"
//!@default clod_size      0.22
//!@ui      patch_size     1 100       "Moisture patch size (m)"
//!@default patch_size     14
struct Material {
    dry_color: vec3<f32>,
    roughness: f32,
    wet_color: vec3<f32>,
    moisture: f32,
    crust_color: vec3<f32>,
    row_pitch: f32,
    row_across_x: f32,
    row_across_z: f32,
    row_offset: f32,
    ridge_height: f32,
    clod_size: f32,
    patch_size: f32,
}
@group(constants::MATERIAL_BIND_GROUP) @binding(0) var<uniform> mat: Material;

const PI: f32 = 3.14159265;
const CLOD_RELIEF_M: f32 = 0.04;

@fragment
fn fragment(in: VertexOutput, @builtin(front_facing) is_front: bool) -> @location(0) vec4<f32> {
    let p = in.world_position.xyz;
    // Metres per pixel, taken in uniform control flow.
    let footprint_m = max(max(length(dpdx(p)), length(dpdy(p))), 1e-5);

    // Ridges: height H cos^2(pi t), crest at t = 0 and furrow bottom at t = +-0.5.
    let across = normalize(vec2(mat.row_across_x, mat.row_across_z) + vec2(1e-6, 0.0));
    let pitch = max(mat.row_pitch, 0.1);
    let t = fract((dot(p.xz, across) - mat.row_offset) / pitch + 0.5) - 0.5;
    // Level soil (ridge_height 0) has no furrows at all; ridges fade out once a row is a few pixels wide.
    let ridge_w = select(0.0, noise_footprint_weight(footprint_m / pitch, vec2(4.0, 4.0)), mat.ridge_height > 0.0);
    let ridge_slope = -mat.ridge_height * PI * sin(2.0 * PI * t) / pitch * ridge_w;
    let furrow = sin(PI * t) * sin(PI * t); // 0 on the crest, 1 in the furrow

    // Clods from fist-sized lumps down to crumbs: four octaves, each fading as it shrinks below a few pixels.
    let clod_scale = max(mat.clod_size, 0.005);
    let clods = fbm2d_gradient(p.xz / clod_scale, 4, 0.55, footprint_m / clod_scale, vec2(1.5, 2.5));
    let clod_grad = clods.yz * (CLOD_RELIEF_M / clod_scale);
    // Moisture patches span metres, so two plain octaves never alias.
    let patches = fbm2d(p.xz / max(mat.patch_size, 0.5), 2, 0.5);

    // Shading normal: the rounded ridge plus clod relief, on near-level ground only; walls keep their own normal.
    let geo_n = normalize(in.world_normal);
    let level = smoothstep(0.55, 0.8, abs(geo_n.y));
    let height_n = normalize(vec3(-ridge_slope * across.x - clod_grad.x, 1.0, -ridge_slope * across.y - clod_grad.y));
    let n = normalize(mix(geo_n, height_n * sign(geo_n.y + 1e-6), level));

    // Moisture: the authored level, damper in furrows and in low patches.
    let wet = saturate(mat.moisture + (0.5 - patches) * 0.3 + furrow * ridge_w * 0.25);
    var albedo = mix(mat.dry_color, mat.wet_color, wet);
    // Clod faces vary in tone, with crisp edges between lumps; dry crest tops crust over and turn pale.
    albedo *= 0.7 + 0.6 * smoothstep(0.3, 0.7, clods.x);
    // Loose fine soil settles in the furrow bottoms, which also stay in the ridges' shade longer.
    albedo *= 1.0 - 0.25 * furrow * ridge_w;
    let crust = smoothstep(0.5, 0.75, clods.x) * (1.0 - furrow * ridge_w) * (1.0 - wet);
    albedo = mix(albedo, mat.crust_color, crust * 0.55);

    let roughness = mix(mat.roughness, 0.6, wet);
    // Furrow bottoms and the gaps between clods see less of the sky.
    let occlusion = (1.0 - 0.35 * furrow * ridge_w) * (0.75 + 0.25 * clods.x);
    return lit_n_occluded(in, is_front, n, albedo, roughness, 0.0, vec3(0.0), vec3(occlusion));
}
