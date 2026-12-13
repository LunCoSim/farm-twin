"""Closed polygon meshes batched by finish for the farm and vehicle USD layers."""

import math
from collections import defaultdict


class Model:
    def __init__(self):
        self.groups = defaultdict(lambda: ([], []))

    def face(self, finish, *corners):
        points, faces = self.groups[finish]
        faces.append(list(range(len(points), len(points) + len(corners))))
        points.extend(tuple(round(v, 4) for v in p) for p in corners)

    def loft(self, finish, *rings):
        """Rings run counterclockwise looking back along the extrusion."""
        self.face(finish, *reversed(rings[0]))
        for a, b in zip(rings, rings[1:]):
            for i in range(len(a)):
                self.face(finish, a[i-1], a[i], b[i], b[i-1])
        self.face(finish, *rings[-1])

    def box(self, finish, x, y, z, w, h, d, bevel=0):
        a, b = w/2, d/2
        outline = [(-a, -b), (-a, b), (a, b), (a, -b)]
        if bevel:
            r = bevel
            outline = [(-a+r, -b), (-a, -b+r), (-a, b-r), (-a+r, b),
                       (a-r, b), (a, b-r), (a, -b+r), (a-r, -b)]
        self.loft(finish, *[[(x+i, t, z+j) for i, j in outline] for t in (y-h/2, y+h/2)])

    def rod(self, finish, start, end, r, n=10):
        def unit(v):
            length = math.hypot(*v)
            return tuple(i / length for i in v)

        def cross(a, b):
            x, y, z = a
            u, v, w = b
            return y*w-z*v, z*u-x*w, x*v-y*u

        axis = unit([b-a for a, b in zip(start, end)])
        u = unit(cross(axis, (0, 1, 0) if abs(axis[1]) < .9 else (1, 0, 0)))
        v = cross(axis, u)
        angles = [i*math.tau/n for i in range(n)]
        self.loft(finish, *[[tuple(c+r*(a*math.cos(t)+b*math.sin(t)) for c, a, b in zip(p, u, v))
                              for t in angles] for p in (start, end)])
