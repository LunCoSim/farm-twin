# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow", "shapely"]
# ///
"""Compose the Soil King scene via LunCoSim's USD document commands."""

import argparse
import itertools
import json
import math
import re
import time
from datetime import datetime
from pathlib import Path

from farm_scene import CARDS, GROUND, PALETTE, SHADED, Farm
from surroundings_scene import Surroundings
from field_grid import clipped_grid, cultivation_swaths
from farm_input import field_context_key
from probes import probe_map
from runtime import LunCoSim
import cenej
import tractor_model
from soil_water import balance, storage_limits, validate_profile

ROOT = Path(__file__).resolve().parents[1]
WORLD = "/World"
# The sun is LunCoSim's celestial sun: the scene declares where on Earth it is and when, and the ephemeris aims
# the DistantLight. The scene keeps only the light's warmth and shadow range. A uniform blue sky fill keeps shadows
# readable. An image-based sky is not used: the runtime refilters it every frame, which cost about two thirds of the
# frame rate in the farm views. The visible sky is a separate procedural backdrop (`sky_ops`) that lights nothing.
# Used where there is no celestial system (the verification scene); the ephemeris overrides it in the farm.
SUN_ROTATION = (-47.9, 145.8, 0.0)
SUN_COLOR = (1.0, 0.94, 0.86)
SKY_FILL = 32000.0
SKY_COLOR = (0.62, 0.74, 1.0)
EARTH_BODY = 399
# Ground height at the field above the ellipsoid used by the globe; it keeps the globe below the flat farm.
SITE_HEIGHT_M = 80.0
# Open water is smooth enough to catch a sun glint; every other ground cover is matte.
WATER_ROUGHNESS = 0.12


def julian_date_tdb(unix_s):
    """LunCoSim's celestial clock takes a TDB Julian date: UTC plus 69.184 s in 2026."""
    return unix_s / 86400 + 2440587.5 + 69.184 / 86400


def site_ops(data, epoch):
    """Put the flat farm on Earth so the built-in solar system places the sun."""
    lon, lat = data["alignment_checks"][1]["lon_lat"]
    return [schemas(WORLD, "LunCoAnchorAPI", "LunCoEpochAPI"),
            attr(WORLD, "lunco:anchor:body", "int", EARTH_BODY),
            attr(WORLD, "lunco:anchor:lat", "double", round(lat, 6)),
            attr(WORLD, "lunco:anchor:lon", "double", round(lon, 6)),
            attr(WORLD, "lunco:anchor:height", "double", SITE_HEIGHT_M),
            attr(WORLD, "lunco:time:epochJd", "double", round(julian_date_tdb(epoch), 6)),
            prim(WORLD+"/SolarSystem", "Xform", "lunco://celestial/solar_system.usda", "/SolarSystem"),
            # The solar system lights the Moon with Earthshine; on Earth it would be a second sun.
            operation("SetActive", path=WORLD+"/SolarSystem/Earth/Earthshine", active=False)]


def usd(value):
    if isinstance(value, tuple):
        return "(" + ", ".join(usd(part) for part in value) + ")"
    if isinstance(value, list):
        return "[" + ", ".join(usd(part) for part in value) + "]"
    return json.dumps(value, allow_nan=False)


def operation(kind, **params):
    return {kind: {"edit_target": "@root@", **params}}


def prim(path, schema, reference=None, reference_prim_path=None):
    parent, name = path.rsplit("/", 1)
    return operation("AddPrim", parent_path=parent or "/", name=name,
                     type_name=schema, reference=reference, reference_prim_path=reference_prim_path)


def attr(path, name, kind, value):
    literal = value if kind == "string" else usd(value)
    if kind == "asset":
        literal = f"@{value}@"
    return operation("SetAttribute", path=path, name=name, type_name=kind, value=literal)


def schemas(path, *values):
    return operation("SetApiSchemas", path=path, schemas=list(values))


def relation(path, name, target):
    return operation("SetRelationship", path=path, name=name, targets=[target])


def connect(path, name, kind, source):
    return operation("SetConnection", path=path, name=name, type_name=kind, sources=[source])


def transform(path, verb, value):
    return operation(f"Set{verb}", path=path, value=list(value))


def material(path, color, texture=None, glow=1.0, wrap="clamp", roughness=1.0):
    """`glow` scales self-emission: 1 keeps overlays legible in shade, 0 leaves scenery to the sun and sky."""
    shader = path + "/Surface"
    ops = [prim(path, "Material"), prim(shader, "Shader"),
           attr(shader, "info:id", "token", "UsdPreviewSurface"),
           attr(shader, "inputs:diffuseColor", "color3f", color),
           attr(shader, "inputs:emissiveColor", "color3f", tuple(round(c * glow, 5) for c in color)),
           attr(shader, "inputs:roughness", "float", roughness),
           attr(shader, "outputs:surface", "token", "surface"),
           connect(path, "outputs:surface", "token", shader + ".outputs:surface")]
    if texture:
        tex, reader = path + "/Pixels", path + "/UV"
        ops += [prim(tex, "Shader"), attr(tex, "info:id", "token", "UsdUVTexture"),
                attr(tex, "inputs:file", "asset", texture),
                attr(tex, "inputs:sourceColorSpace", "token", "sRGB"),
                attr(tex, "outputs:rgb", "float3", (0, 0, 0)),
                attr(tex, "inputs:wrapS", "token", wrap), attr(tex, "inputs:wrapT", "token", wrap),
                prim(reader, "Shader"), attr(reader, "info:id", "token", "UsdPrimvarReader_float2"),
                attr(reader, "inputs:varname", "token", "st"),
                attr(reader, "outputs:result", "float2", (0, 0)),
                connect(tex, "inputs:st", "float2", reader + ".outputs:result"),
                connect(shader, "inputs:diffuseColor", "color3f", tex + ".outputs:rgb")]
    return ops


def shader_material(path, stem, inputs, folder="./scene/shaders"):
    """A material drawn by the Twin shader <folder>/<stem>.wesl, with typed `inputs:` (name -> (type, value)).

    `folder` is relative to the layer that holds the material: the root scene, or a layer beside scene/shaders.
    """
    shader = path + "/Shader"
    return [prim(path, "Material"), prim(shader, "Shader"),
            attr(shader, "info:implementationSource", "token", "sourceAsset"),
            attr(shader, "info:wesl:sourceAsset", "asset", f"{folder}/{stem}.wesl"),
            *(attr(shader, "inputs:" + name, kind, value) for name, (kind, value) in inputs.items()),
            attr(shader, "outputs:surface", "token", "surface"),
            connect(path, "outputs:surface", "token", shader + ".outputs:surface")]


def sky_ops():
    """The daytime sky behind the farm: one fullscreen background pass, aimed by the live Sun."""
    sky = WORLD + "/SkyBackdrop"
    look, shader = sky + "/Looks/Daylight", sky + "/Looks/Daylight/Shader"
    return [prim(sky, "Xform"), schemas(sky, "LunCoProceduralSkyAPI", "MaterialBindingAPI"),
            prim(sky + "/Looks", "Scope"), prim(look, "Material"), prim(shader, "Shader"),
            attr(shader, "info:implementationSource", "token", "sourceAsset"),
            attr(shader, "info:wesl:sourceAsset", "asset", "./scene/shaders/earth_sky.wesl"),
            attr(shader, "outputs:surface", "token", "surface"),
            connect(look, "outputs:surface", "token", shader + ".outputs:surface"),
            relation(sky, "material:binding", look)]


def mesh(path, points, faces, look, uv=None, tint=None):
    ops = [prim(path, "Mesh"), schemas(path, "MaterialBindingAPI"),
           attr(path, "points", "point3f[]", points),
           attr(path, "faceVertexCounts", "int[]", [len(face) for face in faces]),
           attr(path, "faceVertexIndices", "int[]", [index for face in faces for index in face]),
           attr(path, "subdivisionScheme", "token", "none"),
           attr(path, "doubleSided", "bool", True), relation(path, "material:binding", look)]
    if uv is not None:
        ops.append(attr(path, "primvars:st", "texCoord2f[]", uv))
    if tint is not None:
        ops.append(attr(path, "primvars:displayColor", "color3f[]", [tint]))
    return ops


def photo_mean(stem):
    """Mean linear colour of a CC0 ground photograph."""
    from PIL import Image
    texels = Image.open(ROOT / f"scene/textures/{stem}_diff.jpg").convert("RGB").reduce(16).tobytes()
    return tuple(round(sum(((v / 255 + .055) / 1.055) ** 2.4 if v > 10 else v / 255 / 12.92 for v in channel)
                       / len(channel), 5) for channel in (texels[0::3], texels[1::3], texels[2::3]))


def ground_tint(stem, color):
    """Scale a photograph so its mean linear colour matches the palette colour it replaces."""
    return tuple(round(min(c / m, 3.0), 4) for c, m in zip(color, photo_mean(stem)))


# The surroundings are authored as separate layers: LunCoSim reads one USD document up to 16 MiB.
LAYERS = {"surroundings_fields": ("Field", "Grass", "Hay", "Road", "Water", "Cover"),
          "surroundings_trees": ("Canopy",),
          "surroundings_village": ("Wall", "Roof")}
MAX_DOCUMENT_BYTES = 16 * 1024 * 1024


def landscape_layers(data):
    """Low-poly surroundings derived from Sentinel-2 (`scripts/prepare_surroundings.py`), one op list per layer."""
    source = json.loads((ROOT / data["surroundings"]["file"]).read_text(encoding="utf-8"))
    builder = Surroundings(source, mapped_yard=data["field_id"] == "cenej-demo",
                           farm_field=data["field_ring_local_xz_m"])
    layers = {stem: [prim("/Surroundings", "Xform"), prim("/Surroundings/Looks", "Scope")] for stem in LAYERS}
    for name, (vertices, faces) in builder.build().items():
        stem = next(stem for stem, prefixes in LAYERS.items() if name.startswith(prefixes))
        look = "/Surroundings/Looks/" + name
        ops = layers[stem]
        if name in builder.shaded:
            ops += shader_material(look, builder.shaded[name][0], builder.shader_inputs(name), folder="./shaders")
            for part, (points, chunk) in enumerate(split_mesh(vertices, faces, 20000)):
                ops += mesh(f"/Surroundings/{name}_{part}", points, chunk, look)
            continue
        photo, tile = builder.textures.get(name, (None, None))
        # Layer-relative: the layers sit beside scene/textures.
        ops += material(look, (1, 1, 1) if photo else builder.colours[name],
                        f"./textures/{photo}_diff.jpg" if photo else None, glow=0, wrap="repeat",
                        roughness=WATER_ROUGHNESS if name == "Water" else 1.0)
        # Keep each mesh well below the desktop API body limit.
        for part, (points, chunk) in enumerate(split_mesh(vertices, faces, 20000)):
            uv = [(round(x / tile, 3), round(z / tile, 3)) for x, _, z in points] if photo else None
            ops += mesh(f"/Surroundings/{name}_{part}", points, chunk, look, uv,
                        ground_tint(photo, builder.colours[name]) if photo else None)
    return layers


# Vehicles rest on the flat collision ground at y = 0 (scene/vehicles/vehicles.usda). The surroundings are built
# around y = -0.4, so they are lifted until their fields and roads are within a few centimetres of it.
SURROUNDINGS_LIFT = 0.38


def landscape_ops():
    root = WORLD + "/Surroundings"
    return [prim(root, "Xform"), transform(root, "Translate", (0, SURROUNDINGS_LIFT, 0))] + [prim(f"{root}/{stem}", "Xform", f"./scene/{stem}.usda", "/Surroundings")
                                    for stem in LAYERS]


def split_mesh(vertices, faces, limit):
    points, chunk, index = [], [], {}
    for face in faces:
        if len(index) + len(face) > limit and chunk:
            yield points, chunk
            points, chunk, index = [], [], {}
        for i in face:
            if i not in index:
                index[i] = len(points)
                points.append(vertices[i])
        chunk.append([index[i] for i in face])
    if chunk:
        yield points, chunk


def outline(path, ring, look, width=4, y=.55):
    points = []
    faces = []
    for ((x1, z1), (x2, z2)) in itertools.pairwise(ring):
        dx, dz = x2-x1, z2-z1
        scale = width / 2 / (dx*dx + dz*dz)**0.5
        nx, nz = -dz*scale, dx*scale
        offset = len(points)
        points += [(x1+nx, y, z1+nz), (x1-nx, y, z1-nz),
                   (x2-nx, y, z2-nz), (x2+nx, y, z2+nz)]
        faces.append([offset, offset+1, offset+2, offset+3])
    return mesh(path, points, faces, look)


def program(path, source):
    return [prim(path, "Scope"), schemas(path, "LunCoProgramAPI"),
            attr(path, "info:implementationSource", "token", "sourceAsset"),
            attr(path, "info:sourceAsset", "asset", source)]


def billboard(path, text, position):
    return [prim(path, "Xform"), schemas(path, "LunCoBillboardAPI"),
            attr(path, "lunco:billboard", "bool", True),
            attr(path, "lunco:billboard:text", "string", text),
            attr(path, "lunco:billboard:offsetY", "float", 0.0),
            attr(path, "lunco:billboard:fadeEnd", "float", 6000.0),
            transform(path, "Translate", position)]


PROBE_MODEL = "lunco://models/LunCo/Sensors/SoilProbe/ProbeFeed.mo"
PROBE_INPUTS = ("frame_counts", "line_id", "line_frames", "frame_readable", "frame_time_s",
                "watering_seq", "feed_mode", "fault_missed", "fault_stale")
PROBE_OUTPUTS = ("wetness", "sequence", "watering", "mode", "valid", "source_time_s",
                 "raw_counts", "frames_seen")


def probe_feed_ops(probe, calibration, epoch):
    """Both USB and simulated frames enter the same calibrated Modelica boundary."""
    ops = program(probe, PROBE_MODEL)
    ops += [attr(probe, "lunco:program:realtimeSafe", "bool", True),
            attr(probe, "parameters:dry_raw", "double", calibration["dry_raw"]),
            attr(probe, "parameters:wet_raw", "double", calibration["wet_raw"]),
            attr(probe, "inputs:simulated", "double", 0),
            attr(probe, "inputs:epoch_unix_s", "double", epoch)]
    ops += [attr(probe, "inputs:" + name, "double", 0) for name in PROBE_INPUTS]
    ops += [attr(probe, "outputs:" + name, "double", 0) for name in PROBE_OUTPUTS]
    return ops


def tractor_ops():
    """The live rover references Body only. Its chassis, lights and wheels are simulated."""
    ops = [prim("/Tractor", "Xform")]
    for part, builders in [("Body", (tractor_model.bonnet, tractor_model.cab)),
                           ("RunningGear", (tractor_model.wheels,))]:
        root = "/Tractor/" + part
        ops.extend([prim(root, "Xform"), prim(root + "/Looks", "Scope")])
        model = tractor_model.Model()
        for build in builders:
            build(model)
        for name, (points, faces) in model.groups.items():
            color, roughness, metallic = tractor_model.FINISH[name]
            look = root + "/Looks/" + name
            ops += material(look, color, glow=.32 if name in ("Lens", "Amber") else 0, roughness=roughness)
            ops.append(attr(look + "/Surface", "inputs:metallic", "float", metallic))
            ops += mesh(root + "/" + name, points, faces, look)
            if part == "Body":
                # The rover's chassis collides; these panels are only seen.
                ops.append(attr(root + "/" + name, "physics:collisionEnabled", "bool", False))
    return ops


def scenery_ops(farm, probes, sites=None):
    if sites:
        farm.mapped_yard(sites)
        tx, tz = cenej.TRACTOR
        park = (tx, 1.1, tz)
    else:
        farm.landscape()
        farm.yard()
        park = farm.point(farm.east+15, 1.105, -farm.length*.14-15)
    farm.soil_floor()
    farm.verge(cenej.YARD if sites else None)
    root = WORLD + "/Farm"
    ops = [prim(root, "Xform")]
    parked = WORLD + "/ParkedTractor"
    ops += [prim(parked, "Xform", "./scene/vehicles/tractor_visual.usda", "/Tractor"),
            transform(parked, "Translate", park)]
    looks = set()
    for layer in ("", "/Beds", "/Station"):
        if layer:
            ops.append(prim(root+layer, "Xform"))
            farm.groups.clear()
            farm.cards.clear()
            if layer == "/Beds":
                farm.crop(probes[0]['local_xz_m'])
            else:
                for station in probes:
                    farm.station(station['local_xz_m'])
        for name, (vertices, faces) in farm.groups.items():
            look = WORLD + "/Looks/" + name
            if name in SHADED:
                if look not in looks:
                    ops += shader_material(look, SHADED[name], farm.shader_inputs(name))
                    looks.add(look)
                ops += mesh(root + layer + "/" + name, vertices, faces, look)
                continue
            stem, tile = GROUND.get(name, (None, None))
            if look not in looks:
                texture = f"scene/textures/{stem}_diff.jpg" if stem else None
                ops += material(look, (1, 1, 1) if stem else PALETTE[name], texture, glow=0, wrap="repeat",
                                roughness=WATER_ROUGHNESS if name == "Water" else 1.0)
                looks.add(look)
            uv = [(round(x / tile, 4), round(z / tile, 4)) for x, _, z in vertices] if stem else None
            ops += mesh(root + layer + "/" + name, vertices, faces, look, uv,
                        ground_tint(stem, PALETTE[name]) if stem else None)
        for name, (vertices, faces, uv) in farm.cards.items():
            stem, tint, cutout = CARDS[name]
            look = WORLD + "/Looks/" + name
            if look not in looks:
                ops += material(look, (1, 1, 1), f"scene/textures/{stem}.png", glow=0, roughness=0.85)
                if cutout:
                    ops.append(attr(look + "/Surface", "inputs:opacityThreshold", "float", 0.5))
                looks.add(look)
            ops += mesh(root + layer + "/" + name, vertices, faces, look, uv, tint)
    return ops


# Heights of everything drawn over the field, in metres. The ground is at 0.06 and the
# crop ridges reach 0.25, so the toggled layers sit above them. The boundary stays visible, so it
# lies on the ground, where vehicles cross it.
BOUNDARY_Y = .07
MAP_Y = .282
WETTING_Y = .290
SWATH_Y = .298
GRID_Y = .306


def grid_presets(pair):
    """Preserve the authored default and alternate, add a wider overview."""
    fine, coarse = sorted(pair)
    overview = min(100, 2 * coarse)
    if overview == coarse:
        overview = (fine + coarse) / 2
    return (*pair, overview)


def field_grid_ops(ring, grid_sizes, probe):
    from shapely.geometry import Point, Polygon
    location = Point(probe)
    missed_look = WORLD + "/Looks/InspectionZone"
    root = WORLD + "/FieldGrid"
    grid_look = WORLD + "/Looks/GridLine"
    water_look = WORLD + "/Looks/ModelWetting"
    ops = [prim(root, "Xform"), *material(grid_look, (0.03, 0.11, 0.11)),
           *material(missed_look, (1.0, 0.14, 0.01)),
           *material(water_look, (0.025, 0.36, 0.83)),
           attr(grid_look + "/Surface", "inputs:opacity", "float", 0.67),
           attr(water_look + "/Surface", "inputs:opacity", "float", 0.72)]
    for index, size in enumerate(grid_sizes):
        grid = f"{root}/Grid{index}"
        lines = grid + "/Lines"
        edges, arrivals = clipped_grid(ring, size)
        ops += [prim(grid, "Xform"), *billboard(grid + "/CellSize", f"{size:g} m", (0, 0, 0)),
                attr(grid + "/CellSize", "visibility", "token", "invisible")]
        vertices, faces = [], []
        for (x1, z1), (x2, z2) in edges:
            length = math.hypot(x2-x1, z2-z1)
            if length <= 1e-5:
                continue
            nx, nz = -0.125*(z2-z1)/length, 0.125*(x2-x1)/length
            start = len(vertices)
            vertices.extend((round(x, 4), GRID_Y, round(z, 4)) for x, z in
                            [(x1+nx, z1+nz), (x1-nx, z1-nz), (x2-nx, z2-nz), (x2+nx, z2+nz)])
            faces.append([start, start+1, start+2, start+3])
        ops += mesh(lines, vertices, faces, grid_look)
        if index:
            ops += [attr(lines, "visibility", "token", "invisible")]
        nearby = [cell for band in arrivals for cell in band
                  if Polygon(cell).distance(location) <= 18.0]
        for step, polygons in enumerate([nearby, *arrivals]):
            name = f"{grid}/Wetting{step}" if step else grid + "/Inspect"
            points, faces = [], []
            for polygon in polygons:
                faces.append(list(range(len(points), len(points) + len(polygon))))
                points.extend((round(x, 5), WETTING_Y if step else WETTING_Y + .008, round(z, 5)) for x, z in polygon)
            if faces:
                ops += mesh(name, points, faces, water_look if step else missed_look)
                ops += [attr(name, "visibility", "token", "invisible")]
    return ops


def cultivation_ops(ring):
    root = WORLD + "/CultivationPlan"
    rows = root + "/Swaths"
    look = WORLD + "/Looks/CultivationPass"
    hectares, swaths = cultivation_swaths(ring, width=2.5)
    vertices, faces = [], []
    for (x1, z1), (x2, z2) in swaths:
        start = len(vertices)
        vertices.extend([(round(x1-.39, 4), SWATH_Y, round(z1, 4)), (round(x1+.39, 4), SWATH_Y, round(z1, 4)),
                         (round(x2+.39, 4), SWATH_Y, round(z2, 4)), (round(x2-.39, 4), SWATH_Y, round(z2, 4))])
        faces.append([start, start+1, start+2, start+3])
    return [prim(root, "Xform"), *material(look, (0.46, 0.14, 0.98)),
            *billboard(root+"/AreaHa", f"{hectares:.8f}", (0, 0, 0)),
            attr(root+"/AreaHa", "visibility", "token", "invisible"),
            *mesh(rows, vertices, faces, look), attr(rows, "visibility", "token", "invisible")]


def prepared_date_count(root, data):
    index = root / "data/earth/dates/index.json"
    if not index.is_file():
        return 0
    catalog = json.loads(index.read_text(encoding="utf-8"))
    if (catalog.get("field_context_key") != field_context_key(data)
            or catalog.get("base_scene_id") != data["scene_id"]):
        return 0
    return len(catalog["dates"])


def scene_ops(data, test=False, grid_sizes=(10, 5), prepared_dates=0, water_state=None):
    w, h = data["half_size_m"]
    probes = list(probe_map(data).values())
    x, z = probes[0]["local_xz_m"]
    field_ring = data["field_ring_local_xz_m"]
    if test:
        target, eye = (0, 0, 0), (0, max(w, h)*2.1, h*1.15)
    else:
        farm = Farm(field_ring)
        target = farm.point(-.084*farm.length, 0, .168*farm.length)
        eye = farm.point(.818*farm.length, .84*farm.length, .798*farm.length)
    looks = WORLD + "/Looks"
    ndvi, boundary, marker = [f"{looks}/{name}" for name in ("SentinelNDVI", "Boundary", "ProbeMarker")]
    plane, pin, avatar = [f"{WORLD}/{name}" for name in ("SentinelMap", "ProbeMarker", "Avatar")]
    ops = [prim(looks, "Scope"), *material(ndvi, (0.04, 0.05, 0.04), "data/earth/ndvi.png"),
           *material(boundary, (0.9, 0.7, 0.18)), *material(marker, (0.1, 0.64, 1.0))]
    # The pinned native mesh path forwards UVs directly to a top-origin image sampler.
    ops += mesh(plane, [(-w, 0, h), (w, 0, h), (w, 0, -h), (-w, 0, -h)], [[0, 1, 2, 3]], ndvi,
                [(0, 1), (1, 1), (1, 0), (0, 0)])
    ops += [attr(plane, "lunco:surface:unlit", "bool", True)]
    if not test:
        ops += sky_ops() + landscape_ops()
        sites = None
        if data["field_id"] == "cenej-demo":
            source = json.loads((ROOT / data["surroundings"]["file"]).read_text(encoding="utf-8"))
            sites = cenej.placements(source)
            farm.yard_trees(source["trees"])
        ops += scenery_ops(farm, probes, sites)
        ops += [attr(plane, "visibility", "token", "invisible"),
                transform(plane, "Translate", (0,MAP_Y,0))]
    ops += outline(WORLD + "/FieldBoundary", field_ring, boundary, 4 if test else 1.65,
                   .55 if test else BOUNDARY_Y)
    ops += [prim(pin, "Sphere"), schemas(pin, "MaterialBindingAPI"), attr(pin, "radius", "double", 8.5 if test else .32),
            transform(pin, "Translate", (x, 9 if test else 4.65, z)), relation(pin, "material:binding", marker)]
    if test:
        ops += outline(WORLD + "/ProbeCrosshairX", [(x-16,z), (x+16,z)], marker, 3)
        ops += outline(WORLD + "/ProbeCrosshairZ", [(x,z-16), (x,z+16)], marker, 3)
    ops += [prim(avatar, "Camera", "lunco://components/cameras/lunar_surface_camera.usda", "/LunarSurfaceCamera"),
            schemas(avatar, "LunCoCameraAPI", "LunCoAvatarAPI"),
            attr(avatar, "lunco:avatar", "bool", True),
            attr(avatar, "lunco:cameraLookAt", "double3", target),
            attr(avatar, "focalLength", "float", 24),
            transform(avatar, "Translate", eye),
            prim(WORLD+"/Sun", "DistantLight", "lunco://lighting/sun.usda", "/Sun"),
            transform(WORLD+"/Sun", "Rotate", SUN_ROTATION),
            attr(WORLD+"/Sun", "inputs:color", "color3f", SUN_COLOR),
            attr(WORLD+"/Sun", "inputs:shadow:distance", "float", 900.0),
            attr(WORLD+"/Sun", "lunco:shadow:firstCascadeFarBound", "float", 80.0),
            prim(WORLD+"/Sky", "DomeLight"),
            attr(WORLD+"/Sky", "inputs:intensity", "float", SKY_FILL),
            attr(WORLD+"/Sky", "inputs:color", "color3f", SKY_COLOR)]
    if not test:
        # Inspection cameras. The home view stays a controllable avatar; FarmOverview holds its
        # start pose so Farm can return the avatar there after free flight.
        overview = WORLD + "/FarmOverview"
        ops += [prim(overview, "Camera"), schemas(overview, "LunCoCameraAPI"),
                attr(overview, "lunco:cameraLookAt", "double3", target),
                attr(overview, "focalLength", "float", 24),
                transform(overview, "Translate", eye)]
        px, pz = farm.local(x,z)
        bx, bz = farm.east+33, -farm.length*.14
        views = [("Probe", farm.point(px+14,12,pz+15), farm.point(px-2,2.2,pz+2), 18)]
        if sites:
            tx, tz = cenej.TRACTOR
            views.extend([
                ("Farmyard", (14, 26, -2), (-25, 4, -64), 22),
                ("TractorDetail", (tx-5.2, 2.35, tz-6.8), (tx+.8, 1.38, tz-.6), 28),
                ("Farmhouse", (-22, 7, -8), (-36, 3, -33), 24),
                ("GrainStore", (-4, 17, -52), (-34, 5, -78), 24),
                ("Village", (-820, 4000, 820), (-820, 0, 0), 16)])
        else:
            views.extend([
                ("Farmyard", farm.point(bx-34,11,bz-38), farm.point(bx-6,3.5,bz-9), 18),
                ("TractorDetail", farm.point(bx-23.2,2.35,bz-21.8), farm.point(bx-17.2,1.38,bz-15.6), 28)])
        for name, location, focus, focal in views:
            path = WORLD + "/" + name
            ops += [prim(path, "Camera"), schemas(path, "LunCoCameraAPI"),
                    attr(path, "lunco:cameraLookAt", "double3", focus),
                    attr(path, "focalLength", "float", focal),
                    transform(path, "Translate", location)]
    epoch = datetime.fromisoformat(data["acquired_at"]).timestamp()
    if not test:
        ops += site_ops(data, epoch)
    for i, station in enumerate(probes, 1):
        path = station["prim_path"]
        ops += probe_feed_ops(path, station["calibration"], epoch)
        ops += [attr(path, "soilKing:probeId", "string", station["id"])]
        if i > 1:
            sx, sz = station["local_xz_m"]
            ops += billboard(f"{WORLD}/ProbeLabel{i}", f"PROBE {i}", (sx, 8, sz))
    if not test:
        # Isolate offline cues from physical timestamps and site-specific calibration.
        fixture = json.loads((ROOT / "fixtures/probe/scenarios.json").read_text(encoding="utf-8"))
        ops += probe_feed_ops(WORLD+"/ReplayFeed", fixture["calibration"], epoch)
    ops += program(WORLD+"/Inspection", "scenarios/inspection.rhai")
    if not test:
        # A prim owns one script program, so the date chooser has its own owner.
        ops += [prim(WORLD+"/Calendar", "Scope"), *program(WORLD+"/Calendar/FieldDates", "scenarios/field_dates.rhai")]
    stamp = data["acquired_at"][:10]
    soil = data["soil"]["values"]
    description = f"Sentinel-2 NDVI | {stamp} | 10 m"
    context = f'SoilGrids clay {soil["mean"]:g}% | modeled at 250 m' if "mean" in soil else "SoilGrids unavailable"
    if "mean" in soil:
        context += (f'\n90% model interval: {soil["Q0.05"]:g}–{soil["Q0.95"]:g}%'
                    if "Q0.05" in soil and "Q0.95" in soil else '\nModel interval unavailable')
    ops += [attr(plane, "soilKing:provenance", "string", description + "\n" + context)]
    ops += billboard(WORLD+"/ProbeLabel", "PROBE 1", (x+31, 13, z-14) if test else (x,8,z))
    if test:
        ops += billboard(WORLD+"/SourceLabel", description, (-w*.52, 12, h+15))
        ops += billboard(WORLD+"/SoilLabel", context, (w*.53, 12, h+15))
        ops += billboard(WORLD+"/MapLegend", "NDVI: gold lower | green higher", (-w*.52, 12, h-35))
        ops += billboard(WORLD+"/NorthLabel", "NORTH ↑", (-w*.85, 10, -h+25))
    if test:
        ops += [prim(WORLD+"/TestHarness", "Scope"),
                *program(WORLD+"/TestHarness/Verification", "scenarios/verify.rhai")]
    else:
        pixel = data["ndvi"].get("probe_pixel")
        median = data["ndvi"]["field_median"]
        value = "masked" if pixel is None else f"{pixel:.4f}"
        note = f"NDVI {stamp} | pin {value} | median {median:.4f}"
        if "mean" in soil:
            note += f' | SoilGrids clay {soil["mean"]:g}%'
            if "Q0.05" in soil and "Q0.95" in soil:
                note += f' (90% range {soil["Q0.05"]:g}-{soil["Q0.95"]:g}%)'
        else:
            note += " | SoilGrids unavailable"
        meta = WORLD + "/FieldGrid/Context"
        grid_sizes = grid_presets(grid_sizes)
        ops += field_grid_ops(field_ring, grid_sizes, (x, z))
        ops += [*billboard(meta, note, (0, 0, 0)), attr(meta, "visibility", "token", "invisible")]
        ops += cultivation_ops(field_ring)
        panel = WORLD + "/FarmPanel"
        ops += program(panel, "models/panels/FarmPanel.mo")
        ops += [schemas(panel, "LunCoProgramAPI", "LunCoUiSchemaAPI"),
                attr(panel, "lunco:ui:surfaceId", "string", "soil-king"),
                attr(panel, "lunco:ui:visibilityMode", "string", "always"),
                attr(panel, "outputs:displayedStage", "double", 0)]
        retention = storage_limits(data.get("soil_water", {}))
        values = {"area_ha": farm.field.area/10000, "size_a": grid_sizes[0], "size_b": grid_sizes[1], "size_c": grid_sizes[2],
                      "soil_storage_mm": retention[0] - retention[1] if retention else -1,
                      "prepared_dates": prepared_dates,
                      "modeled_vwc_pct": 100 * water_state["estimated_vwc"] if water_state else -1,
                      "modeled_water_day": int(water_state["date"].replace("-", "")) if water_state else 0,
                      "image_day": int(stamp.replace("-", "")), "ndvi_field": median,
                      "ndvi_pin": pixel if pixel is not None else -2, "clay_mean": soil.get("mean",-1),
                      "clay_low": soil.get("Q0.05",-1), "clay_high": soil.get("Q0.95",-1),
                      "example_pin": int(probes[0]["placement"] == "illustrative"),
                      "cenej": int(data["field_id"] == "cenej-demo")}
        model = (ROOT / "models/panels/FarmPanel.mo").read_text(encoding="utf-8")
        for key in re.findall(r"input Real (\w+)", model):
            ops.append(attr(panel, "inputs:" + key, "double", values.get(key, 0)))
    return ops


def apply_batch(sim, doc, ops):
    for attempt in range(4):
        try:
            return sim.command("ApplyUsdOps", request_timeout=120, doc_id=doc, label="Compose Soil King", ops=ops)
        except RuntimeError as error:
            # Desktop projection can retire the stage lease before this batch commits.
            if "USD edit preparation has a retired or changed document/stage lease" not in str(error) or attempt == 3:
                raise
            time.sleep(.35)


def author(sim, path, operations):
    if path.exists():
        raise FileExistsError(f"Refusing to overwrite {path}; specify a new output folder")
    existing = {row["doc_id"] for row in sim.command("ListOpenDocuments")["open_documents"]}
    sim.command("NewDocument", kind="usd")
    for _ in range(50):
        documents = sim.command("ListOpenDocuments")["open_documents"]
        document = next((x for x in documents if x["doc_id"] not in existing and x["kind"] == "usd"), None)
        if document:
            break
        time.sleep(.1)
    else:
        raise RuntimeError("No new USD document opened")
    doc = document["doc_id"]
    # Keep each edit below the desktop HTTP body limit and preserve prim order.
    ops, size = [], 0
    for op in operations:
        length = len(json.dumps(op))
        if ops and size + length > 1_600_000:
            apply_batch(sim, doc, ops)
            ops, size = [], 0
        ops.append(op)
        size += length + 2
    apply_batch(sim, doc, ops)
    path.parent.mkdir(parents=True, exist_ok=True)
    sim.command("SaveAsDocument", request_timeout=120, doc_id=doc, path=str(path))
    if not path.is_file():
        raise RuntimeError(f"LunCoSim did not save {path}")
    sim.command("CloseDocument", doc_id=doc)
    if path.stat().st_size > MAX_DOCUMENT_BYTES:
        raise RuntimeError(f"{path} is {path.stat().st_size} bytes; LunCoSim reads at most {MAX_DOCUMENT_BYTES}")
    print(f"Saved {path}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=4317)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--output", type=Path, help="Save into a fresh directory before replacing an existing scene")
    parser.add_argument("--grid-sizes", type=float, nargs=2, default=(10, 5), metavar=("DEFAULT_M", "OTHER_M"),
                        help="Two distinct grid cell sizes in metres, between 2.5 and 100")
    parser.add_argument("--soil-water-forcing", type=Path, help="Daily soil water inputs (see docs/soil-water.md)")
    parser.add_argument("--soil-water-profile", type=Path, help="Cached retention sampled at the field's primary probe")
    parser.add_argument("--initial-vwc", type=float, help="Calibrated 0–30 cm starting fraction for the soil estimate")
    args = parser.parse_args()
    if len(set(args.grid_sizes)) != 2 or not all(2.5 <= size <= 100 for size in args.grid_sizes):
        parser.error("Grid sizes must be distinct and between 2.5 and 100 metres")
    root = args.root.resolve()
    manifest = json.loads((root / "data/earth/sources.json").read_text(encoding="utf-8"))
    runtime = LunCoSim(args.port)
    if args.soil_water_profile:
        try:
            profile = json.loads(args.soil_water_profile.read_text(encoding="utf-8"))
            manifest["soil_water"] = validate_profile(profile, manifest)
        except (TypeError, ValueError, OSError) as error:
            parser.error(f"Soil water profile: {error}")
    if (args.soil_water_forcing is None) != (args.initial_vwc is None):
        parser.error("Supply --soil-water-forcing and --initial-vwc together.")
    water_state = None
    if args.soil_water_forcing:
        try:
            forcing = json.loads(args.soil_water_forcing.read_text(encoding="utf-8"))
            days = balance(runtime, manifest.get("soil_water", {}), args.initial_vwc, forcing)["days"]
        except (KeyError, TypeError, ValueError, RuntimeError, OSError) as error:
            parser.error(f"Soil water balance: {error}")
        if not days:
            parser.error("Provide at least one day of soil water forcing.")
        water_state = days[-1]
    output = args.output.resolve() if args.output else root
    output.mkdir(parents=True, exist_ok=True)
    author(runtime, output / "scene/vehicles/tractor_visual.usda", tractor_ops())
    for stem, operations in landscape_layers(manifest).items():
        author(runtime, output / "scene" / f"{stem}.usda", operations)
    author(runtime, output / "scene.usda",
           scene_ops(manifest, False, args.grid_sizes, prepared_date_count(root, manifest), water_state))
    author(runtime, output / "verification.usda", scene_ops(manifest, True, args.grid_sizes))
