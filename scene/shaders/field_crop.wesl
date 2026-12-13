import bevy_pbr::render::{forward_io::VertexOutput, mesh_view_bindings::view};
import lunco::shaders::pbr_lit::lit_n_occluded;
import lunco::shaders::lunco_noise::{fbm2d, fbm2d_gradient};

//! Crop, stubble and grass cover for the fields around the farm, lit by the scene sun.
//!
//! A field is a canopy of `canopy_color` over `gap_color` ground (soil, or straw under stubble). `cover` is the
//! fraction of ground the canopy hides seen from straight above; the generator picks the two colours so that their
//! cover-weighted mean is the field's measured Sentinel-2 colour, so the field matches the satellite from above.
//! Seen at a low angle the plants hide more of the gaps between them, so a field reads denser toward the horizon.
//!
//! Plant clumps give the canopy lit tops, shaded hollows and a bumpy normal, and fade out once they shrink below a
//! few pixels, so far fields stay steady without mipmaps; their mean is kept, so a field's tone does not change with
//! distance. Broad growth patches make each field uneven. The noise is planar (x, z): fields are level.

//!@ui      canopy_color   color       "Canopy"
//!@default canopy_color   0.06,0.11,0.04
//!@ui      cover          0 1         "Cover seen from above"
//!@default cover          0.85
//!@ui      gap_color      color       "Ground between plants"
//!@default gap_color      0.115,0.09,0.067
//!@ui      roughness      0.3 1       "Roughness"
//!@default roughness      0.85
//!@ui      clump_size     0.05 5      "Plant clump size (m)"
//!@default clump_size     0.6
//!@ui      patch_size     2 200       "Growth patch size (m)"
//!@default patch_size     30
//!@ui      patch_contrast 0 1         "Growth patch contrast"
//!@default patch_contrast 0.35
struct Material {
    canopy_color: vec3<f32>,
    cover: f32,
    gap_color: vec3<f32>,
    roughness: f32,
    clump_size: f32,
    patch_size: f32,
    patch_contrast: f32,
}
@group(constants::MATERIAL_BIND_GROUP) @binding(0) var<uniform> mat: Material;

// Height of plant-clump relief relative to the clump size, for the shading normal.
const CLUMP_RELIEF: f32 = 0.35;

@fragment
fn fragment(in: VertexOutput, @builtin(front_facing) is_front: bool) -> @location(0) vec4<f32> {
    let p = in.world_position.xyz;
    let footprint_m = max(max(length(dpdx(p)), length(dpdy(p))), 1e-5);
    let geo_n = normalize(in.world_normal);

    // Clumps: two octaves, faded below a few pixels to their mean (0.5).
    let clump_scale = max(mat.clump_size, 0.02);
    let clumps = fbm2d_gradient(p.xz / clump_scale, 2, 0.5, footprint_m / clump_scale, vec2(1.5, 2.5));
    // Growth patches: thinner and paler in some places, denser in others.
    let growth = (fbm2d(p.xz / max(mat.patch_size, 1.0), 2, 0.5) - 0.5) * 2.0 * mat.patch_contrast;

    // Seen at a low angle, plants hide the ground between them.
    let to_eye = normalize(view.world_position.xyz - p);
    let nadir = saturate(abs(dot(to_eye, geo_n)));
    let cover_seen = 1.0 - (1.0 - saturate(mat.cover + growth * 0.3)) * nadir;
    // The ground shows where a clump is low, and the clump value is 0.5 once it fades, which keeps the mean.
    let gap = saturate((1.0 - cover_seen) + (0.5 - clumps.x) * 1.6 * (1.0 - cover_seen) * 2.0);
    var albedo = mix(mat.canopy_color, mat.gap_color, gap);
    // Clump tops catch the light and hollows sit in the canopy's own shade; growth patches shift the tone.
    albedo *= (0.8 + 0.4 * clumps.x) * (1.0 + growth * 0.25);

    let level = smoothstep(0.55, 0.8, abs(geo_n.y));
    let bump = clumps.yz * (CLUMP_RELIEF * (1.0 - gap));
    let height_n = normalize(vec3(-bump.x, 1.0, -bump.y)) * sign(geo_n.y + 1e-6);
    let n = normalize(mix(geo_n, height_n, level));
    let occlusion = 0.7 + 0.3 * clumps.x;
    return lit_n_occluded(in, is_front, n, albedo, mat.roughness, 0.0, vec3(0.0), vec3(occlusion));
}
