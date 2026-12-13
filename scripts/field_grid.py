"""Clip square farm cells and group them by illustrative wetting arrival."""

import itertools
import math

BANDS = 20


def cultivation_swaths(ring, width):
    from shapely.geometry import LineString, Polygon

    field = Polygon(ring)
    west, south, east, north = field.bounds
    count = math.ceil((east - west) / width)
    spacing = (east - west) / count
    # Keep the viewport legible on wide parcels while preserving centerline spacing.
    stride = max(1, math.ceil(count / 160))
    lines = []
    for column in range(0, count, stride):
        x = west + (column + 0.5) * spacing
        cut = field.intersection(LineString([(x, south - 1), (x, north + 1)]))
        for part in getattr(cut, "geoms", (cut,)):
            if part.geom_type == "LineString" and part.length > 0.1:
                lines.append((part.coords[0], part.coords[-1]))
    return field.area / 10_000, lines


def clipped_grid(ring, size):
    from shapely.geometry import Polygon, box

    field = Polygon(ring)
    if field.is_empty or not field.is_valid or field.area <= 0:
        raise ValueError("The field grid needs one valid field polygon")
    from farm_scene import FieldFrame
    frame = FieldFrame(ring)
    min_x, min_z, max_x, max_z = field.bounds
    if math.ceil((max_x - min_x) / size + 1) * math.ceil((max_z - min_z) / size + 1) > 12000:
        raise ValueError("This grid is too dense for the authored scene. Choose wider cells.")

    edges = set()
    arrivals = [[] for _ in range(BANDS)]
    area = 0.0
    for row in range(math.floor(min_z / size), math.ceil(max_z / size)):
        z = row * size
        for column in range(math.floor(min_x / size), math.ceil(max_x / size)):
            x = column * size
            cut = field.intersection(box(x, z, x + size, z + size))
            for part in getattr(cut, "geoms", (cut,)):
                if part.geom_type != "Polygon" or part.area <= 1e-8:
                    continue
                area += part.area
                center = part.representative_point()
                # Nearest emitter on a 0.75 m bed, supplied from the NE corner.
                across, along = frame.local(center.x, center.y)
                header = max(0, round((frame.east - across) / .75)) * .75
                lateral = max(0, round((along - frame.north) / .50)) * .50
                # Assumed startup velocities (m/s). Leave unserved cells dry.
                seconds = header / 1.2 + lateral / .38
                phase = int(seconds * BANDS / 900)
                face = list(part.exterior.coords)
                if phase < BANDS:
                    arrivals[phase].append(face[:-1])
                for a, b in itertools.pairwise(face):
                    if math.dist(a, b) > 1e-5:
                        edges.add(tuple(sorted((tuple(round(v, 5) for v in a), tuple(round(v, 5) for v in b)))))
    if not math.isclose(area, field.area, rel_tol=1e-7):
        raise ValueError("Clipped cells did not cover the field")
    return sorted(edges), arrivals
