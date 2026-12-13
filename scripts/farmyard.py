"""Detail for the illustrative farmstead, in the field frame. Y is height in metres."""

import math

from model_geometry import Model


def roof(m, width, length, eave, ridge):
    """Twin pitched roof, boxed verges, raised ridge and overlapping courses."""
    for s in (-1, 1):
        def point(t, dy, z):
            return s*width*t, ridge+(eave-ridge)*t+dy, z

        def slab(finish, t0, t1, y0, y1, front, back, thickness):
            sections = []
            for z in (front, back):
                profile = [point(t0, y0, z), point(t1, y1, z),
                           point(t1, y1+thickness, z), point(t0, y0+thickness, z)]
                sections.append(profile[::s])
            m.loft(finish, *sections)

        slab("Wood", 0, 1, -.16, -.16, -length, length, .16)
        rows = math.ceil(width/.44)
        for i in range(rows):
            slab(("Terracotta", "Copper", "Terracotta", "Brick")[i%4], i/rows, (i+1)/rows,
                 0, .04, -length, length, .05)
        for z in (-length, length):
            slab("Ivory", 0, 1, -.17, -.17, z-.055, z+.055, .21)
        m.box("Tin", s*width, eave-.087, 0, .15, .17, 2*length+.12)
    m.rod("Terracotta", (0, ridge+.058, -length-.1), (0, ridge+.058, length+.1), .145, 10)


def sash(m, x, z, side=0):
    """Six panes, broad sills and paired louvred shutters."""
    def piece(material, u, y, depth, w, h, d):
        if side:
            m.box(material, x+side*depth, y, z+u, d, h, w)
        else:
            m.box(material, x+u, y, z-depth, w, h, d)

    piece("Ivory", 0, 1.83, .025, 1.51, 1.61, .14)
    piece("Glass", 0, 1.83, .111, 1.31, 1.395, .046)
    piece("Glaze", 0, 2.28, .138, 1.31, .45, .012)
    piece("Ivory", 0, 1.83, .151, .071, 1.44, .056)
    for y in (1.6, 2.06):
        piece("Ivory", 0, y, .152, 1.35, .056, .055)
    piece("Stone", 0, 1.012, .109, 1.68, .125, .286)
    for sign in (-1, 1):
        piece("Shutter", sign*1.012, 1.83, .063, .46, 1.58, .092)
        for j in range(9):
            piece("Sage", sign*1.012, 1.212+j*.153, .12, .368, .091, .046)


def house(m):
    m.box("Stone", 0, .226, 0, 8.16, .452, 10.15)
    m.box("Plaster", 0, 2.02, 0, 8, 3.16, 10)
    m.loft("Plaster", *[[(-4, 3.59, z), (4, 3.59, z), (0, 6.0, z)] for z in (-5, 5)])
    roof(m, 4.57, 5.57, 3.405, 6.195)
    for s in (-1, 1):
        for z in (-3.23, 0, 3.23):
            sash(m, s*4, z, s)
        sash(m, s*2.23, -5)
        m.box("Ivory", s*3.92, 2.01, -5, .23, 3.2, .19)
        m.rod("Tin", (s*4.086, .179, -4.82), (s*4.086, 3.26, -4.82), .065)
        m.rod("Tin", (s*4.086, 3.26, -4.82), (s*4.57, 3.33, -4.82), .065)
        m.box("Ivory", 0, 3.57, s*5, 8.13, .146, .275)
        m.box("Shutter", 0, 4.51, s*5.034, 1, 1.13, .092)
        for i in range(7):
            m.box("Sage", 0, 4.051+i*.149, s*5.09, .875, .092, .084)
        m.box("Stone", 0, 3.92, s*5.11, 1.15, .108, .266)
        # Paired geranium boxes on the veranda.
        m.box("Terracotta", s*2.23, .886, -5.228, 1.28, .218, .306, .036)
        for j in range(7):
            x = s*2.23+(j-3)*.172
            m.rod("Leaf" if j%2 else "Forest", (x, .982, -5.25), (x, 1.1, -5.31), .133, 6)
            m.rod("Flowers" if j%3 else "Clay", (x, 1.1, -5.34), (x, 1.20, -5.35), .071, 6)
    # Chimney with stepped cap and two pots.
    m.box("Brick", -2.075, 5.44, 2.56, .77, 1.91, .66)
    m.box("Terracotta", -2.075, 6.285, 2.56, .864, .129, .762)
    m.box("Stone", -2.075, 6.421, 2.56, .946, .132, .815)
    for x in (-2.26, -1.89):
        m.rod("Copper", (x, 6.48, 2.56), (x, 6.78, 2.56), .149)
        m.rod("Wood", (x, 6.78, 2.56), (x, 6.79, 2.56), .116)
    # Covered porch with a shallow lean-to roof and braced posts.
    m.box("Stone", 0, .215, -5.921, 7.835, .43, 1.861)
    for j in range(3):
        m.box("Stone", 0, .071+j*.071, -7.606+j*.308, 2.136, .142*(j+1), .307)
    m.box("Ivory", 0, 1.603, -5.035, 1.43, 2.364, .11)
    m.box("Shutter", 0, 1.538, -5.107, 1.19, 2.214, .095)
    for x in (-.262, .262):
        m.box("Sage", x, 1.018, -5.158, .428, .882, .055)
        m.box("Glass", x, 2.044, -5.158, .428, .872, .055)
    m.rod("Gold", (.486, 1.479, -5.15), (.486, 1.479, -5.264), .056)
    m.box("Wood", 0, 2.885, -6.654, 8.06, .179, .178)
    m.loft("Terracotta", *[[(x, 2.867, -7.067), (x, 2.999, -7.067),
                            (x, 3.405, -4.975), (x, 3.273, -4.975)] for x in (-4.11, 4.11)])
    for i in range(25):
        x = -3.96+i*.33
        m.rod("Copper", (x, 3, -7.05), (x, 3.406, -5), .035, 6)
    for s in (-1, 1):
        for x in (s*1.099, s*3.703):
            m.box("Wood", x, 1.625, -6.653, .154, 2.45, .154)
            m.box("Ivory", x, .655, -6.653, .241, .48, .24)
            m.rod("Wood", (x, 2.36, -6.653), (x+.515*s*(1 if abs(x)<2 else -1), 2.85, -6.653), .083, 6)
        for y in (.651, 1.226):
            m.box("Wood", 2.4*s, y, -6.65, 2.63, .092, .109)
        for j in range(10):
            m.box("Sage", s*(1.364+.23*j), .937, -6.65, .073, .556, .073)


def barn_trim(m):
    # The broad doors face both approaches. Planks, ironwork and tracks sit proud of the slab.
    m.box("Brick", 0, .386, 0, 16.18, .742, 29.076)
    for s in (-1, 1):
        for end in (-1, 1):
            z = end*14.778
            m.box("Wood", s*4.208, 3.16, z, .235, 6.32, .279)
            m.box("Ivory", s*7.82, 3.57, end*14.53, .37, 7.12, .212)
            for i in range(11):
                m.box(("Oak", "Timber", "Oak", "Wood")[i%4], s*(.223+i*.346), 3.03,
                      end*14.711, .329, 5.902, .066)
            if end < 0:
                m.rod("Rail", (s*3.86, .27, z), (s*.142, 5.804, z), .14, 6)
                for y in (.185, 5.855):
                    m.box("Rail", s*2, y, z, 4, .258, .212)
            for y in (.791, 4.899):
                m.box("Pipe", s*3.51, y, end*14.889, 1.28, .14, .055)
            m.box("Pipe", s*.381, 1.524, end*14.829, .108, .55, .188)
            m.rod("Wood", (0, 11.195, end*15.559), (s*9, 6.843, end*15.559), .161, 6)
        m.box("Tin", 0, 6.305, s*14.805, 11.6, .167, .28)
        m.box("Ivory", 0, 6.94, s*14.555, 16.44, .31, .25)
        if s < 0:
            m.box("Wood", 0, 8.649, -14.536, 2.41, 1.89, .129)
            for j in range(6):
                m.box("Oak", 0, 7.937+j*.283, -14.653, 2.225, .152, .169)
        m.box("Tin", s*8.993, 6.843, 0, .298, .24, 31.28)
        for offset in (-10, -4, 2, 8):
            for dz in (-1.6, 1.6):
                m.box("Ivory", s*8.085, 4.27, offset+dz, .167, 2.28, .111)
            m.box("Ivory", s*8.085, 5.41, offset, .167, .127, 3.331)
        for end in (-1, 1):
            m.rod("Tin", (s*8.198, .303, end*13.408), (s*8.198, 6.444, end*13.408), .105)
            m.rod("Tin", (s*8.198, 6.444, end*13.408), (s*8.99, 6.787, end*13.408), .105)


def supplies(m):
    """Two pallet loads beside the barn, on the gravel apron."""
    for x in (-1.08, 1.08):
        for dx in (-.72, 0, .72):
            m.box("Wood", x+dx, .088, 0, .16, .142, 1.36)
        for j in range(7):
            m.box("Rail", x, .187, -.594+j*.198, 1.92, .066, .163)
        if x < 0:
            for dx in (-.42, .42):
                m.rod("Shutter", (x+dx, .22, 0), (x+dx, 1.267, 0), .386, 20)
                for y in (.232, .523, .942, 1.242):
                    m.rod("Tin", (x+dx, y, 0), (x+dx, y+.044, 0), .402, 20)
                m.rod("Wood", (x+dx+.194, 1.28, 0), (x+dx+.194, 1.316, 0), .046)
        else:
            for dx in (-.454, .454):
                for y in (.22, .805):
                    for a in (-1, 1):
                        for b in (-1, 1):
                            m.box("Wood", x+dx+a*.372, y+.282, b*.507, .089, .563, .085)
                        for i in range(4):
                            m.box("Oak", x+dx, y+.076+i*.14, a*.557, .862, .116, .042)
                            m.box("Rail", x+dx+a*.411, y+.076+i*.14, 0, .043, .116, 1.075)
                    m.box("Timber", x+dx, y+.552, 0, .861, .051, 1.124)


def place(farm, build, x, z):
    model = Model()
    build(model)
    for finish, (vertices, faces) in model.groups.items():
        for face in faces:
            farm.face(finish, *((vertices[i][0]+x, vertices[i][1], vertices[i][2]+z) for i in face))
