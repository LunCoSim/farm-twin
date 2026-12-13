# Scene textures

The ground is drawn by procedural shaders, not photographs: LunCoSim samples textures without mipmaps, so a tiled
photograph shimmers, while a shader fades its detail out below pixel size.

- `scene/shaders/earth_sky.wesl` draws the daytime sky.
- `scene/shaders/farm_soil.wesl` draws the inspection field's soil and every tilled field around it: chernozem
  coloured from Sentinel-2 reflectance of bare soil, with rounded furrows, clods and moisture patches.
- `scene/shaders/field_crop.wesl` draws every other surrounding field and the grass near the farm: canopy over
  soil, in clumps and growth patches, with more soil showing where the view looks straight down. Each field's
  colour is its crop's palette hue scaled to the measured Sentinel-2 brightness of that crop.

The one photograph left, `gravel_road_diff.jpg` ([Poly Haven](https://polyhaven.com) Gravel Road,
[CC0](https://creativecommons.org/publicdomain/zero/1.0/), an unchanged 1K diffuse map), surfaces farm tracks and
farmyards within 750 m of the farm. Farther ones use `field_grain_diff.jpg`, a coarse mottle tinted to the same
mean colour.

`foliage_clump.png` (tree crown cards) is painted procedurally by
`scripts/prepare_foliage.py`, and `field_grain_diff.jpg` (distant fields) by `scripts/prepare_field_grain.py`; neither
contains third-party imagery.

The low-poly landscape around the field is built from `data/earth/surroundings.json`, which
`scripts/prepare_surroundings.py` derives from two sources. Field blocks, roads, canals, woods, orchards,
farmyards and building footprints come from `data/earth/osm_surroundings.json`: © OpenStreetMap contributors,
available under the Open Database License (https://www.openstreetmap.org/copyright). The strip fields inside
each block, their colours and crop styles, and the tree crowns come from the pinned Sentinel-2 L2A scene in
`data/earth/sources.json`: contains modified Copernicus Sentinel data (2026).
