"""Metres, Y up, cab facing -Z. Only the parked display owns static wheels and chassis."""

import math
from model_geometry import Model

# Linear base colour, roughness, metallic. Paint and glass have distinct highlights.
FINISH = {
    "Enamel": ((.016, .285, .085), .28, .14),
    "Edge": ((.048, .44, .127), .32, .12),
    "Pine": ((.008, .096, .048), .38, .1),
    "Graphite": ((.019, .026, .036), .42, .25),
    "Rubber": ((.013, .016, .019), .92, 0),
    "Tread": ((.029, .033, .034), .85, 0),
    "Steel": ((.32, .38, .41), .34, .65),
    "Glass": ((.046, .145, .20), .14, .26),
    "Sky": ((.105, .26, .33), .17, .25),
    "Ochre": ((.64, .28, .018), .4, .15),
    "Gold": ((.99, .63, .035), .32, .14),
    "Lens": ((.95, .92, .73), .18, .1),
    "Amber": ((1, .27, .009), .23, .12),
    "Brake": ((.65, .016, .007), .2, .08),
    "Shade": ((.087, .072, .055), 1, 0),
}


def bonnet(m):
    # Rising, chamfered bonnet with a narrower nose and recessed radiator.
    def section(z, w, top):
        return [(x, y, z) for x, y in [(-w+.065, -.13), (w-.065, -.13), (w, -.045),
                (w, top-.11), (w-.09, top-.025), (w-.21, top), (.21-w, top), (.09-w, top-.025),
                (-w, top-.11), (-w, -.045)]]

    m.loft("Enamel", section(-1.695, .405, .425), section(-1.54, .46, .475), section(-.18, .47, .55))
    m.box("Graphite", 0, .155, -1.704, .75, .43, .034, .012)
    for i in range(8):
        m.box("Steel", 0, -.025+i*.035, -1.726, .678, .011, .017)
    m.box("Pine", 0, .11, -1.736, .054, .306, .018)
    m.rod("Gold", (0, .296, -1.72), (0, .296, -1.744), .059, 6)
    m.box("Graphite", 0, -.223, -1.64, 1.02, .19, .29, .055)
    for i in range(-4, 5):
        m.box("Tread", .09*i, -.23, -1.786, .077, .23, .155, .014)
    for s in (-1, 1):
        m.box("Gold", s*.466, .304, -.88, .022, .047, 1.33)
        m.box("Pine", s*.467, .115, -1.125, .024, .245, .74)
        for i in range(9):
            z = -1.45+i*.079
            m.rod("Graphite", (s*.485, .012, z), (s*.485, .218, z+.065), .019, 6)
        m.box("Steel", s*.474, .125, -.50, .023, .155, .265)
        for j in range(3):
            m.box("Pine", s*.49, .126, -.571+j*.071, .016, .095, .033)
        m.box("Amber", s*.425, .296, -1.57, .067, .064, .086)
    # Heat shield, stack, swept tip and collar.
    for finish, r, y, h in [("Graphite", .077, .38, .68), ("Steel", .068, .68, 1.24),
                             ("Graphite", .048, 1.24, 1.55)]:
        m.rod(finish, (.347, y, -.54), (.347, h, -.54), r, 14)
    for y in (.71, .77, 1.16, 1.22):
        m.rod("Graphite", (.347, y, -.54), (.347, y+.018, -.54), .072, 14)
    m.rod("Graphite", (.347, 1.53, -.54), (.347, 1.626, -.64), .049, 14)


def cab(m):
    m.box("Graphite", 0, .002, .55, 1.32, .142, 1.59, .055)
    m.box("Enamel", 0, .284, .555, 1.29, .43, 1.55, .058)
    m.box("Graphite", 0, .504, .55, 1.345, .083, 1.61, .065)

    def pane(y, half, front, rear):
        return [(-half, y, front), (-half, y, rear), (half, y, rear), (half, y, front)]

    low, high = pane(.53, .64, -.225, 1.31), pane(1.535, .589, -.112, 1.253)
    m.loft("Glass", low, high)
    for a, b in zip(low, high):
        m.rod("Graphite", a, b, .057, 8)
    for s in (-1, 1):
        m.rod("Graphite", (.644*s, .52, .817), (.59*s, 1.535, .817), .033, 8)
        m.rod("Steel", (.659*s, .65, .727), (.656*s, .795, .727), .019)
        # Side mirrors and steps with anti-slip nosings.
        m.rod("Graphite", (.58*s, 1.46, -.114), (s*.925, 1.46, -.267), .024)
        m.rod("Graphite", (.925*s, 1.46, -.267), (s*.925, 1.31, -.267), .021)
        m.box("Graphite", .925*s, 1.242, -.267, .158, .268, .082, .024)
        m.box("Sky", .925*s, 1.244, -.22, .13, .235, .016)
        for z in (-.143, .235):
            m.rod("Graphite", (.576*s, 0, z), (.83*s, -.649, z), .032)
        for i in range(3):
            x, y = (.738+i*.066)*s, -.187-i*.223
            m.box("Graphite", x, y, .046, .286, .05, .445, .03)
            m.box("Steel", x+.132*s, y+.018, .046, .024, .036, .398)
        m.rod("Graphite", (.645*s, .147, -.20), (.71*s, .147, -.20), .02)
        m.rod("Graphite", (.71*s, .147, -.20), (.646*s, .936, -.20), .02)
        # Rolled rear mudguards, concentric with the 750 mm rear wheels.
        angles = [math.radians(a) for a in range(-54, 61, 6)]
        def strip(t):
            return [(x*s, -.35+r*math.cos(t), 1.225+r*math.sin(t))
                    for x, r in [(.615, .837), (1.299, .837), (1.299, .911), (.615, .911)][::s]]
        m.loft("Enamel", *map(strip, angles))
        m.box("Graphite", s*1.067, .191, 1.949, .36, .166, .125, .035)
        m.box("Brake", s*1.018, .192, 2.018, .209, .11, .025)
        m.box("Amber", s*1.183, .192, 2.018, .093, .11, .025)
    # Framed raked windscreen, wiper, sun visor, stepped roof and work lights.
    m.rod("Graphite", (-.35, .55, -.25), (.247, 1.12, -.18), .014)
    m.rod("Graphite", (.046, .927, -.212), (.438, 1.32, -.167), .021)
    m.box("Graphite", 0, 1.529, .536, 1.445, .105, 1.68, .112)
    m.box("Edge", 0, 1.609, .536, 1.503, .09, 1.747, .143)
    m.box("Enamel", 0, 1.667, .536, 1.327, .064, 1.496, .157)
    for x in (-.43, -.215, 0, .215, .43):
        m.box("Edge", x, 1.702, .626, .056, .024, 1.076, .02)
    for s in (-1, 1):
        for x in (-.493, .493):
            m.box("Graphite", x, 1.526, .536+s*.814, .267, .127, .12, .031)
            m.box("Lens", x, 1.527, .536+s*.88, .205, .08, .021)
    for finish, y, h, r in [("Graphite", 1.694, 1.767, .098), ("Amber", 1.767, 1.905, .077),
                            ("Gold", 1.905, 1.925, .065)]:
        m.rod(finish, (.46, y, .2), (.46, h, .2), r, 16)
    m.box("Steel", 0, -.414, 1.766, .49, .118, .466, .043)
    m.rod("Graphite", (0, -.501, 1.893), (0, -.281, 1.893), .055)
    for s in (-1, 1):
        m.rod("Graphite", (s*.45, -.239, 1.37), (s*.21, -.407, 1.932), .051)


def wheels(m):
    # Subtle contact directly below the parked display, clear of the moving vehicle.
    m.face("Shade", *((1.19*math.cos(i*math.tau/20), -1.092, .09+1.81*math.sin(i*math.tau/20))
                      for i in reversed(range(20))))
    m.box("Graphite", 0, -.30, .05, 1, .42, 3.1)
    m.box("Graphite", 0, -.56, -1.225, .512, .279, .389, .064)
    for s in (-1, 1):
        m.rod("Graphite", (.3*s, .30, -1.60), (.3*s, .30, -1.75), .101, 20)
        m.rod("Lens", (.3*s, .30, -1.75), (.3*s, .30, -1.77), .09, 20)
    for z, r, width, count in [(-1.225, .45, .32, 16), (1.225, .75, .48, 22)]:
        y = r - 1.1
        m.rod("Graphite", (-1, y, z), (1, y, z), .118, 16)
        for x in (-1, 1):
            half = width/2
            def radial(dx, angle, radius):
                return x+dx, y+radius*math.cos(angle), z+radius*math.sin(angle)
            def ring(dx, radius):
                return [radial(dx, i*math.tau/32, radius) for i in range(32)]
            m.loft("Rubber", *[ring(half*d, r*k) for d, k in
                               [(-1, .81), (-.79, .94), (.79, .94), (1, .81)]])
            # Paired chevron lugs run from each shoulder to the centreline.
            for s in (-1, 1):
                for i in range(count):
                    angle = i*math.tau/count
                    def lug(d, t):
                        return [radial(d, t+a, r*b) for a, b in
                                [(-.05, .855), (-.05, 1), (.05, 1), (.05, .855)]]
                    pair = [lug(0, angle), lug(.89*half*s, angle+.133)]
                    m.loft("Tread", *pair[::s])
                for finish, radius, start, end in [
                    ("Tread", .73, .98, 1.035), ("Ochre", .59, 1, 1.085),
                    ("Gold", .53, 1.07, 1.103), ("Ochre", .30, 1.10, 1.134),
                    ("Graphite", .175, 1.13, 1.20), ("Steel", .12, 1.19, 1.222)]:
                    m.rod(finish, (x+s*start*half, y, z), (x+s*end*half, y, z), r*radius, 24)
                if s == x:
                    for i in range(8):
                        a = i*math.tau/8
                        m.rod("Steel", radial(1.13*s*half, a, r*.231),
                              radial(1.19*s*half, a, r*.231), r*.031, 6)
