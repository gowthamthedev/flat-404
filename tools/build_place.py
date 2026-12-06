#!/usr/bin/env python3
"""
Builds build/Flat404.rbxlx: a complete Roblox place you can open in Studio.

  * The apartment map (walls, furniture, doors, lights, markers) is defined
    in this file (see build_map()).
  * Every .luau file under src/ is packed in using Rojo's naming rules:
        Foo.server.luau -> Script, Foo.client.luau -> LocalScript,
        Foo.luau -> ModuleScript, folders -> Folder
    so later you can switch to Rojo without moving any files.

Run:  python3 tools/build_place.py
"""
import math
import os
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
OUT_DIR = os.path.join(ROOT, "build")
OUT = os.path.join(OUT_DIR, "Flat404.rbxlx")

# ---------------------------------------------------------------------------
# Tiny XML instance model
# ---------------------------------------------------------------------------

MATERIAL = {
    "Plastic": 256, "SmoothPlastic": 272, "Neon": 288, "Wood": 512, "WoodPlanks": 528,
    "Marble": 784, "Slate": 800, "Concrete": 816, "Granite": 832, "Brick": 848,
    "Metal": 1088, "Fabric": 1312, "Glass": 1568, "CorrodedMetal": 1040, "DiamondPlate": 1056,
}
SHAPE = {"Ball": 0, "Block": 1, "Cylinder": 2}

_ref = [0]


def next_ref():
    _ref[0] += 1
    return "RBX%08X" % _ref[0]


class Inst:
    def __init__(self, cls, name, props=None):
        self.cls = cls
        self.name = name
        self.props = props or []  # list of (xml_type, prop_name, value_xml)
        self.children = []

    def add(self, child):
        self.children.append(child)
        return child

    def to_xml(self, out, depth=0):
        pad = "  " * depth
        out.append('%s<Item class="%s" referent="%s">' % (pad, self.cls, next_ref()))
        out.append("%s  <Properties>" % pad)
        out.append('%s    <string name="Name">%s</string>' % (pad, escape(self.name)))
        for typ, pname, val in self.props:
            out.append('%s    <%s name="%s">%s</%s>' % (pad, typ, pname, val, typ))
        out.append("%s  </Properties>" % pad)
        for c in self.children:
            c.to_xml(out, depth + 1)
        out.append("%s</Item>" % pad)


def rot_matrix(rx=0.0, ry=0.0, rz=0.0):
    """Same as Roblox CFrame.Angles(rx, ry, rz) (degrees): R = Rx * Ry * Rz."""
    ax, ay, az = math.radians(rx), math.radians(ry), math.radians(rz)
    cx, sx, cy, sy, cz, sz = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(az), math.sin(az)
    Rx = [[1, 0, 0], [0, cx, -sx], [0, sx, cx]]
    Ry = [[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]
    Rz = [[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]]

    def mul(a, b):
        return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]

    return mul(mul(Rx, Ry), Rz)


def num(v):
    text = ("%.6f" % v).rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def cframe_xml(pos, rot=(0, 0, 0)):
    m = rot_matrix(*rot)
    s = "<X>%s</X><Y>%s</Y><Z>%s</Z>" % (num(pos[0]), num(pos[1]), num(pos[2]))
    for i in range(3):
        for j in range(3):
            s += "<R%d%d>%s</R%d%d>" % (i, j, num(m[i][j]), i, j)
    return s


def color_xml(rgb):
    r, g, b = rgb
    return str(0xFF000000 | (r << 16) | (g << 8) | b)


def vec3_xml(v):
    return "<X>%s</X><Y>%s</Y><Z>%s</Z>" % (num(v[0]), num(v[1]), num(v[2]))


# Facing helpers: the yaw that makes a part's FRONT face point that way.
FACE = {"N": 0, "S": 180, "E": -90, "W": 90}


def part(name, size, pos, color=(200, 200, 200), material="SmoothPlastic", rot=(0, 0, 0),
         shape="Block", transparency=0.0, collide=True, query=True, shadow=True, cls="Part", extra=None):
    props = [
        ("bool", "Anchored", "true"),
        ("token", "BottomSurface", "0"),
        ("token", "TopSurface", "0"),
        ("bool", "CanCollide", "true" if collide else "false"),
        ("bool", "CanQuery", "true" if query else "false"),
        ("bool", "CanTouch", "true" if collide else "false"),
        ("bool", "CastShadow", "true" if shadow else "false"),
        ("CoordinateFrame", "CFrame", cframe_xml(pos, rot)),
        ("Color3uint8", "Color3uint8", color_xml(color)),
        ("token", "Material", str(MATERIAL[material])),
        ("float", "Transparency", num(transparency)),
        ("Vector3", "size", vec3_xml(size)),
        ("token", "shape", str(SHAPE[shape])),
    ]
    if extra:
        props.extend(extra)
    return Inst(cls, name, props)


def marker(name, pos, rot=(0, 0, 0), size=(1, 1, 1)):
    """Invisible, non-colliding helper part that scripts look up by name."""
    return part(name, size, pos, color=(255, 0, 255), rot=rot, transparency=1,
                collide=False, query=False, shadow=False)


def folder(name):
    return Inst("Folder", name)


# ---------------------------------------------------------------------------
# Map
# ---------------------------------------------------------------------------
H = 12          # wall height
T = 1           # wall thickness
DOOR_W = 5
DOOR_H = 8

C_WALL_HALL = (212, 222, 196)     # pale green plaster
C_WALL_BED = (196, 214, 228)      # light blue
C_WALL_KITCHEN = (232, 220, 170)  # turmeric-ish cream
C_WALL_BATH = (170, 200, 205)
C_WALL_POOJA = (236, 214, 160)
C_WALL_CORRIDOR = (186, 180, 160)
C_WALL_OUT = (150, 146, 136)
C_WOOD = (110, 70, 40)
C_DARKWOOD = (70, 42, 25)


class Map:
    def __init__(self):
        self.root = folder("Map")
        self.structure = self.root.add(folder("Structure"))
        self.decor = self.root.add(folder("Decor"))
        self.doors = self.root.add(folder("Doors"))
        self.lights = self.root.add(folder("Lights"))
        self.interact = self.root.add(folder("Interact"))
        self.markers = self.root.add(folder("Markers"))
        self.signs = self.root.add(folder("Signs"))
        self.outside = self.root.add(folder("Outside"))

    # walls along X (constant z), from x0..x1, with door gaps [(centerX, width, height)]
    def wall_x(self, z, x0, x1, color, gaps=(), h=H, name="Wall"):
        cuts = sorted(gaps)
        x = x0
        for (cx, w, gh) in cuts:
            a, b = cx - w / 2, cx + w / 2
            if a > x:
                self.structure.add(part(name, (a - x, h, T), ((x + a) / 2, h / 2, z), color))
            # lintel above the gap
            self.structure.add(part(name, (w, h - gh, T), (cx, gh + (h - gh) / 2, z), color))
            x = b
        if x1 > x:
            self.structure.add(part(name, (x1 - x, h, T), ((x + x1) / 2, h / 2, z), color))

    # walls along Z (constant x), from z0..z1, with gaps [(centerZ, width, height)]
    def wall_z(self, x, z0, z1, color, gaps=(), h=H, name="Wall"):
        cuts = sorted(gaps)
        z = z0
        for (cz, w, gh) in cuts:
            a, b = cz - w / 2, cz + w / 2
            if a > z:
                self.structure.add(part(name, (T, h, a - z), (x, h / 2, (z + a) / 2), color))
            self.structure.add(part(name, (T, h - gh, w), (x, gh + (h - gh) / 2, cz), color))
            z = b
        if z1 > z:
            self.structure.add(part(name, (T, h, z1 - z), (x, h / 2, (z + z1) / 2), color))

    def floor(self, name, x0, x1, z0, z1, color, material="Marble"):
        self.structure.add(part(name, (x1 - x0, 1, z1 - z0), ((x0 + x1) / 2, -0.5, (z0 + z1) / 2), color, material))

    def door(self, name, center, along):
        """A door panel filling a gap. along='x': wall runs along X; 'z': along Z."""
        x, z = center
        rot = (0, 0, 0) if along == "x" else (0, 90, 0)
        self.doors.add(part(name, (DOOR_W - 0.2, DOOR_H - 0.1, 0.35), (x, (DOOR_H - 0.1) / 2, z),
                            C_WOOD, "Wood", rot=rot))

    def light(self, name, x, z, y=H - 0.35):
        self.lights.add(part(name, (4, 0.3, 0.6), (x, y, z), (90, 90, 95), "SmoothPlastic",
                             collide=False, shadow=False))

    def sign(self, text, size, pos, facing, color=(30, 30, 35)):
        self.signs.add(part(text, size, pos, color, "SmoothPlastic", rot=(0, FACE[facing], 0)))


def build_map():
    m = Map()
    S, D, I = m.structure, m.decor, m.interact

    # ---------------- floors & ceiling ----------------
    m.floor("Floor_Corridor", -60, 60, -40, -28, (120, 118, 112), "Granite")
    m.floor("Floor_Hall", -15, 15, -28, 28, (226, 218, 200), "Marble")
    m.floor("Floor_Kitchen", 15, 40, -28, 0, (205, 205, 200), "Slate")
    m.floor("Floor_Store", 15, 40, 0, 28, (130, 125, 118), "Concrete")
    m.floor("Floor_Bedroom", -40, -15, -28, 4, (214, 204, 186), "Marble")
    m.floor("Floor_Bath", -40, -15, 4, 28, (110, 120, 125), "Slate")
    m.floor("Floor_Balcony", -40, 40, 28, 40, (140, 135, 128), "Concrete")
    # pooja room floor sits on top of hall floor slightly (white marble)
    S.add(part("Floor_Pooja", (15, 0.06, 18), (-7.5, 0.03, 19), (245, 242, 235), "Marble"))
    S.add(part("Ceiling", (121, 1, 69), (0, H + 0.5, -6), (60, 60, 64), "Concrete"))
    S.add(part("Roof_Balcony", (81, 1, 3), (0, H + 0.5, 29.5), (60, 60, 64), "Concrete"))

    # ---------------- corridor ----------------
    m.wall_x(-40.5, -61, 61, C_WALL_CORRIDOR)                                     # north
    m.wall_x(-27.5, -61, 61, C_WALL_CORRIDOR, gaps=[(0, DOOR_W, DOOR_H)])        # south (flat front)
    m.wall_z(-60.5, -40, -28, C_WALL_CORRIDOR)                                    # west end
    m.wall_z(60.5, -40, -28, C_WALL_CORRIDOR)                                     # east end (stairs)

    # ---------------- flat 404 outer walls ----------------
    m.wall_z(-40.5, -28, 41, C_WALL_OUT)  # west
    m.wall_z(40.5, -28, 41, C_WALL_OUT)   # east
    # balcony railing (low wall + rail)
    S.add(part("BalconyWall", (81, 3.2, 1), (0, 1.6, 40.5), C_WALL_OUT, "Concrete"))
    S.add(part("BalconyRail", (81, 0.3, 0.4), (0, 4.2, 40.5), (40, 40, 42), "Metal"))
    for x in range(-38, 40, 4):
        S.add(part("RailBar", (0.15, 1.1, 0.15), (x, 3.75, 40.5), (40, 40, 42), "Metal"))

    # ---------------- interior walls ----------------
    m.wall_z(-15, -28, 28, C_WALL_HALL, gaps=[(-10, DOOR_W, DOOR_H), (7, DOOR_W, DOOR_H)])
    m.wall_x(4, -40, -15, C_WALL_BATH)                                   # bedroom | bathroom
    m.wall_z(15, -28, 28, C_WALL_HALL, gaps=[(-14, DOOR_W, DOOR_H), (19, DOOR_W, DOOR_H)])
    m.wall_x(0, 15, 40, C_WALL_KITCHEN)                                  # kitchen | store
    m.wall_x(10, -15, 0, C_WALL_POOJA, gaps=[(-7.5, DOOR_W, DOOR_H)])    # pooja front
    m.wall_z(0, 10, 28, C_WALL_POOJA)                                    # pooja | dining
    m.wall_x(28, -40, 40, C_WALL_OUT, gaps=[(7.5, DOOR_W, DOOR_H)])      # balcony wall

    # ---------------- doors ----------------
    m.door("Door_Front", (0, -27.5), "x")
    m.door("Door_Bedroom", (-15, -10), "z")
    m.door("Door_Bathroom", (-15, 7), "z")
    m.door("Door_Kitchen", (15, -14), "z")
    m.door("Door_Store", (15, 19), "z")
    m.door("Door_Pooja", (-7.5, 10), "x")
    m.door("Door_Balcony", (7.5, 28), "x")

    # ---------------- lights ----------------
    for i, x in enumerate((-48, -24, 0, 24, 48)):
        m.light("Light_Corridor%d" % (i + 1), x, -34)
    m.light("Light_Hall1", 0, -18)
    m.light("Light_Hall2", 0, 0)
    m.light("Light_Dining", 7.5, 19)
    m.light("Light_Kitchen", 27, -14)
    m.light("Light_Bedroom", -27, -12)
    m.light("Light_Bath", -27, 16)
    m.light("Light_Pooja", -7.5, 19)
    m.light("Light_Store", 27, 14)
    m.light("Light_Balcony", 0, 28.9, y=9)

    # ---------------- corridor details ----------------
    for name, x in (("NeighbourDoor_401", -25), ("NeighbourDoor_402", 5), ("NeighbourDoor_403", 35)):
        I.add(part(name, (DOOR_W - 0.2, DOOR_H - 0.1, 0.4), (x, (DOOR_H - 0.1) / 2, -39.9), C_DARKWOOD, "Wood"))
        m.sign(name[-3:], (1.6, 0.8, 0.1), (x, DOOR_H + 1, -39.95), "S")
        # chappals (slippers) outside each door
        D.add(part("Chappal", (0.6, 0.15, 1.2), (x - 1.2, 0.08, -38.4), (120, 60, 40)))
        D.add(part("Chappal", (0.6, 0.15, 1.2), (x - 0.4, 0.08, -38.3), (120, 60, 40)))
    m.sign("404", (1.6, 0.8, 0.1), (0, DOOR_H + 1, -28.05), "N")
    # Lift
    I.add(part("LiftDoor", (6, 8, 0.4), (-50, 4, -39.9), (150, 155, 160), "Metal"))
    S.add(part("LiftFrame", (7.2, 9, 0.3), (-50, 4.5, -40.05), (60, 60, 64), "Metal"))
    m.sign("4", (1.4, 0.8, 0.1), (-50, 9.6, -39.95), "S", color=(10, 10, 10))
    # Stairwell gate (locked grille)
    for z in range(-39, -28, 1):
        S.add(part("GrilleBar", (0.2, 8, 0.2), (59.8, 4, z + 0.5), (45, 45, 48), "Metal"))
    S.add(part("GrilleTop", (0.3, 0.3, 12), (59.8, 8, -34), (45, 45, 48), "Metal"))
    # Newspapers, a dead plant
    D.add(part("Newspapers", (2, 0.6, 1.5), (38, 0.3, -38.5), (200, 195, 180)))
    D.add(part("PlantPot", (1.5, 1.5, 1.5), (-57, 0.75, -38.5), (150, 70, 40), "Concrete", shape="Block"))
    D.add(part("DeadPlant", (0.3, 3, 0.3), (-57, 3, -38.5), (80, 70, 50)))
    # Kolam (rice-flour pattern) outside our front door + mango-leaf thoranam
    for i in range(-2, 3):
        for j in range(-2, 3):
            if abs(i) + abs(j) <= 3:
                D.add(part("KolamDot", (0.35, 0.04, 0.35), (i * 0.9, 0.02, -31 + j * 0.9), (245, 245, 240),
                           collide=False, shadow=False))
    for k in range(16):
        a = math.radians(k * 360 / 16)
        D.add(part("KolamLine", (0.25, 0.04, 0.9), (math.cos(a) * 2.8, 0.02, -31 + math.sin(a) * 2.8),
                   (245, 245, 240), rot=(0, -math.degrees(a), 0), collide=False, shadow=False))
    for k in range(9):
        D.add(part("MangoLeaf", (0.35, 1.1, 0.08), (-2.2 + k * 0.55, DOOR_H - 0.6, -28.1),
                   (40, 120, 40), rot=(0, 0, 10 if k % 2 else -10), collide=False, shadow=False))

    # ---------------- hall ----------------
    D.add(part("TVStand", (2.2, 2.5, 6), (-13.8, 1.25, -20), C_WOOD, "Wood"))
    D.add(part("TVBody", (2.6, 3.2, 3.8), (-13.4, 4.1, -20), (45, 45, 48)))
    I.add(part("TVScreen", (3.1, 2.4, 0.1), (-12.06, 4.1, -20), (12, 14, 16), "Glass",
               rot=(0, FACE["E"], 0)))
    D.add(part("Antenna", (0.1, 2, 0.1), (-13.4, 6.5, -21), (60, 60, 60), rot=(25, 0, 0)))
    D.add(part("Antenna", (0.1, 2, 0.1), (-13.4, 6.5, -19), (60, 60, 60), rot=(-25, 0, 0)))
    I.add(part("WallClock", (0.3, 1.8, 1.8), (-14.35, 8.6, -20), (240, 235, 220), shape="Block"))
    # Intercom by the front door (Intercom.luau buzzes it; the old neighbour talks)
    I.add(part("Intercom", (0.9, 1.3, 0.25), (4.2, 5, -26.85), (60, 58, 54), "SmoothPlastic"))
    # sofa facing the TV
    D.add(part("SofaSeat", (3, 1.6, 7.5), (2, 0.8, -20), (110, 30, 35), "Fabric"))
    D.add(part("SofaBack", (1, 3, 7.5), (3.6, 1.5, -20), (110, 30, 35), "Fabric"))
    D.add(part("SofaArm", (3.6, 2.2, 0.8), (2.3, 1.1, -24.1), (110, 30, 35), "Fabric"))
    D.add(part("SofaArm", (3.6, 2.2, 0.8), (2.3, 1.1, -15.9), (110, 30, 35), "Fabric"))
    D.add(part("ShoeRack", (3, 2.5, 1.2), (-5, 1.25, -26.8), C_WOOD, "Wood"))
    D.add(part("Swing", (6, 0.4, 3), (-4, 2.5, 2), C_DARKWOOD, "Wood"))  # oonjal
    for sx in (-6.7, -1.3):
        D.add(part("SwingChain", (0.1, 9.3, 0.1), (sx, 7.2, 2), (90, 90, 92), "Metal", collide=False))
    D.add(part("PhotoFrame", (0.1, 2.4, 1.8), (-14.45, 6.5, -4), (60, 40, 25), "Wood"))
    D.add(part("Calendar", (0.1, 2, 1.4), (14.45, 6, -5), (230, 225, 210)))
    # dining
    D.add(part("DiningTop", (6, 0.4, 4), (7.5, 3, 18), C_WOOD, "Wood"))
    for lx in (5, 10):
        for lz in (16.4, 19.6):
            D.add(part("DiningLeg", (0.4, 2.8, 0.4), (lx, 1.4, lz), C_WOOD, "Wood"))
    for cz in (14.8, 21.2):
        D.add(part("Chair", (1.8, 1.8, 1.8), (6, 0.9, cz), C_DARKWOOD, "Wood"))
        D.add(part("Chair", (1.8, 1.8, 1.8), (9, 0.9, cz), C_DARKWOOD, "Wood"))

    # ---------------- kitchen ----------------
    D.add(part("Counter", (4, 3.5, 20), (37.5, 1.75, -17), (60, 60, 62), "Granite"))
    D.add(part("Stove", (2.5, 0.4, 3.5), (37.5, 3.7, -20), (30, 30, 30), "Metal"))
    D.add(part("GasCylinder", (2.8, 1.6, 1.6), (37.5, 1.4, -10), (190, 30, 30), "Metal",
               shape="Cylinder", rot=(0, 0, 90)))
    I.add(part("Fridge", (3, 7, 3.2), (37.8, 3.5, -3), (235, 235, 230), "SmoothPlastic"))
    D.add(part("KitchenShelf", (8, 0.4, 2), (25, 4, -26.8), C_WOOD, "Wood"))
    D.add(part("SteelVessels", (1.4, 1.2, 1.4), (22, 4.8, -26.8), (190, 190, 195), "Metal", shape="Cylinder",
               rot=(0, 0, 90)))
    D.add(part("Grinder", (1.6, 1.8, 1.6), (37.5, 4.4, -13), (230, 230, 225)))

    # ---------------- bedroom ----------------
    for lx in (-30.2, -25.8):
        for lz in (-21.7, -14.3):
            D.add(part("CotLeg", (0.4, 1.8, 0.4), (lx, 0.9, lz), C_DARKWOOD, "Wood"))
    I.add(part("Cot", (5, 0.4, 8), (-28, 2.0, -18), C_DARKWOOD, "Wood"))
    D.add(part("Mattress", (4.8, 0.6, 7.6), (-28, 2.5, -18), (200, 190, 220), "Fabric"))
    D.add(part("Pillow", (3, 0.5, 1.2), (-28, 3.05, -21), (240, 240, 245), "Fabric"))
    D.add(part("CotHead", (5, 2.5, 0.4), (-28, 3.2, -22.2), C_DARKWOOD, "Wood"))
    I.add(part("Beero", (2.6, 7.5, 4.5), (-38.2, 3.75, -4), (125, 130, 135), "Metal"))
    D.add(part("BeeroHandle", (0.2, 0.8, 0.2), (-36.8, 3.8, -4), (60, 60, 60), "Metal"))
    D.add(part("DressingTable", (2, 3, 4), (-16.6, 1.5, -24), C_WOOD, "Wood"))
    D.add(part("Mirror", (0.1, 3, 2.6), (-15.55, 4.8, -24), (180, 200, 210), "Glass", rot=(0, 0, 0)))
    D.add(part("FanRod", (0.15, 1.5, 0.15), (-27, 11.2, -10), (230, 230, 230)))
    for a in (0, 120, 240):
        D.add(part("FanBlade", (4.5, 0.08, 0.6), (-27 + math.cos(math.radians(a)) * 2.25, 10.4,
                                                    -10 + math.sin(math.radians(a)) * 2.25),
                   (235, 235, 235), rot=(0, -a, 0), collide=False))

    # ---------------- bathroom ----------------
    I.add(part("BathDrum", (6, 4, 4), (-36, 3, 23), (20, 20, 22), "SmoothPlastic",
               shape="Cylinder", rot=(0, 0, 90)))  # black Sintex tank
    D.add(part("Bucket", (1.6, 1.8, 1.8), (-20, 0.8, 24), (40, 90, 200), shape="Cylinder", rot=(0, 0, 90)))
    D.add(part("Mug", (0.6, 0.5, 0.5), (-18.6, 0.3, 24), (220, 60, 60), shape="Cylinder", rot=(0, 0, 90)))
    D.add(part("Tap", (0.3, 0.3, 1), (-20, 3, 27.3), (180, 180, 185), "Metal"))
    D.add(part("BathMirror", (3, 2.4, 0.1), (-22, 6.5, 27.45), (150, 170, 180), "Glass"))

    # ---------------- pooja room ----------------
    D.add(part("PoojaPlatform", (8, 3, 2.5), (-7.5, 1.5, 26.3), C_WOOD, "Wood"))
    for k, x in enumerate((-10.5, -7.5, -4.5)):
        D.add(part("FrameGold", (2, 2.6, 0.12), (x, 6, 27.4), (200, 160, 60), "Metal"))
        D.add(part("FrameInner", (1.6, 2.2, 0.06), (x, 6, 27.32), ((150, 40, 40), (40, 70, 140), (200, 120, 40))[k]))
    D.add(part("LampBase", (1.3, 0.3, 1.3), (-7.5, 3.15, 26), (200, 160, 60), "Metal", shape="Cylinder",
               rot=(0, 0, 90)))
    I.add(part("PoojaLamp", (0.35, 1.6, 0.35), (-7.5, 4.1, 26), (205, 165, 65), "Metal"))
    D.add(part("LampTop", (1.0, 0.25, 1.0), (-7.5, 4.95, 26), (205, 165, 65), "Metal", shape="Cylinder",
               rot=(0, 0, 90)))
    D.add(part("Bell", (0.6, 0.8, 0.6), (-4, 3.4, 26), (205, 165, 65), "Metal"))
    for k in range(12):
        a = math.radians(k * 30)
        D.add(part("KolamLine", (0.25, 0.04, 0.8), (-7.5 + math.cos(a) * 2.2, 0.08, 19 + math.sin(a) * 2.2),
                   (245, 245, 240), rot=(0, -math.degrees(a), 0), collide=False, shadow=False))

    # ---------------- store room ----------------
    I.add(part("StoreChest", (5, 5.5, 3), (36, 2.75, 23), C_DARKWOOD, "Wood"))
    for (bx, bz, s) in ((20, 26, 2), (23, 26.2, 1.6), (20, 23.5, 1.8), (32, 4, 2.4), (35, 3, 2)):
        D.add(part("Box", (s, s, s), (bx, s / 2, bz), (160, 130, 90), "Wood"))
    D.add(part("OilBox", (2, 2, 2), (25, 1, 26), (150, 120, 80), "Wood"))
    D.add(part("Loft", (25, 0.6, 5), (27.5, 8.5, 2.8), (120, 118, 112), "Concrete"))  # paran
    D.add(part("OldCycle", (0.3, 2.5, 5), (17, 1.25, 10), (30, 30, 30), "Metal"))

    # ---------------- balcony ----------------
    D.add(part("WashingMachine", (3, 3.6, 3), (20, 1.8, 37), (230, 230, 232)))
    D.add(part("TulsiMaadam", (2, 3, 2), (-10, 1.5, 36), (200, 120, 80), "Concrete"))
    D.add(part("Tulsi", (1.4, 1.6, 1.4), (-10, 3.8, 36), (50, 120, 50), "Fabric", shape="Ball"))
    D.add(part("ClothesLine", (40, 0.08, 0.08), (0, 7.5, 34), (220, 220, 220), collide=False))
    for k, x in enumerate((-12, -7, 3, 9)):
        D.add(part("Cloth", (2.5, 3, 0.1), (x, 5.9, 34), ((180, 40, 60), (40, 60, 150), (230, 200, 60), (240, 240, 240))[k],
                   "Fabric", collide=False))
    D.add(part("PlasticChair", (2, 2.5, 2), (-25, 1.25, 35), (40, 120, 60)))

    # ---------------- markers ----------------
    K = m.markers
    K.add(marker("Spawn_Hall", (0, 0.5, -10)))
    K.add(marker("Routine_Kolam", (0, 0, -19.5)))
    K.add(marker("GhostLair", (27, 0.5, 12)))
    # Hiding: pose = where your body goes, exit = where you step out
    K.add(marker("Hide_Cot", (-28, 1.0, -18), rot=(90, 0, 0)))
    K.add(marker("HideExit_Cot", (-23.5, 0.5, -18)))
    K.add(marker("Hide_Beero", (-38.2, 3.2, -4), rot=(0, FACE["E"], 0)))
    K.add(marker("HideExit_Beero", (-34.5, 0.5, -4)))
    K.add(marker("Hide_Chest", (36, 3.2, 26), rot=(0, FACE["N"], 0)))
    K.add(marker("HideExit_Chest", (31, 0.5, 20)))
    K.add(marker("Hide_Bath", (-38.8, 3.2, 26.6), rot=(0, FACE["E"], 0)))
    K.add(marker("HideExit_Bath", (-32, 0.5, 19)))
    # Item spots
    K.add(marker("Item_Key_Fridge", (35.9, 3.5, -3), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Oil_Kitchen", (27, 4.75, -26.8), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Oil_Balcony", (17, 0.6, 37.5), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Oil_Store", (25, 2.6, 26), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Matches_Cot", (-29.5, 0.15, -16), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Matches_Bathroom", (-18.8, 0.15, 25.2), size=(0.5, 0.5, 0.5)))
    K.add(marker("Item_Matches_Dining", (7.5, 0.15, 18), size=(0.5, 0.5, 0.5)))
    # Torch- and lightning-lit writing (thin plates on walls; FRONT face points into the room)
    K.add(marker("Writing_Hall", (14.44, 6, -22), rot=(0, FACE["W"], 0), size=(7, 3.5, 0.05)))
    K.add(marker("Writing_Kitchen", (27, 6.5, -0.56), rot=(0, FACE["N"], 0), size=(7, 3, 0.05)))
    K.add(marker("Writing_Bathroom", (-27, 6.5, 4.56), rot=(0, FACE["S"], 0), size=(6, 3, 0.05)))
    K.add(marker("Writing_Bedroom", (-24, 6.5, -27.44), rot=(0, FACE["S"], 0), size=(6, 3.5, 0.05)))
    # Ghost wander points (all inside the flat)
    wps = [(-5, -20), (6, -6), (0, 6), (8, 22), (25, -20), (30, -8), (-25, -24), (-22, -4), (-25, 10),
           (-22, 22), (-7.5, 18), (25, 8), (24, 20), (-20, 34), (0, 34), (25, 33)]
    for i, (x, z) in enumerate(wps):
        K.add(marker("GhostWP_%d" % (i + 1), (x, 0.5, z)))

    # Lobby spawn in the corridor (a real SpawnLocation, invisible)
    S.add(part("LobbySpawn", (6, 0.2, 6), (-44, 0.1, -34), (120, 118, 112), "Granite", transparency=1,
               cls="SpawnLocation", extra=[("int", "Duration", "0"), ("bool", "Neutral", "true"),
                                          ("bool", "AllowTeamChangeOnTouch", "false")]))

    # ---------------- outside: Chennai at night ----------------
    O = m.outside
    O.add(part("Ground", (900, 2, 900), (0, -81, 150), (25, 27, 30), "Concrete"))
    O.add(part("BuildingBase", (122, 80, 82), (0, -40.5, 0), (90, 88, 84), "Concrete"))  # our building below us
    import random
    rnd = random.Random(404)
    blocks = [(-140, 120, 40, 60), (-80, 150, 50, 90), (-10, 130, 36, 50), (60, 160, 44, 110),
              (130, 125, 50, 70), (-200, 200, 60, 100), (190, 210, 60, 80), (20, 230, 70, 130)]
    for (bx, bz, w, top) in blocks:
        h = top + 80
        O.add(part("Building", (w, h, w * 0.8), (bx, -80 + h / 2, bz), (40 + rnd.randint(0, 15),) * 3, "Concrete"))
        for _ in range(14):
            wx = bx + rnd.uniform(-w / 2 + 3, w / 2 - 3)
            wy = rnd.uniform(-70, top - 8)
            lit = rnd.random() < 0.55
            col = (255, 210, 140) if lit else (30, 32, 36)
            O.add(part("Window", (2.5, 2.2, 0.2), (wx, wy, bz - w * 0.4 - 0.15), col,
                       "Neon" if lit else "SmoothPlastic", collide=False, shadow=False))
    # A temple gopuram on the horizon
    gx, gz = -60, 320
    for k in range(7):
        w = 46 - k * 6
        O.add(part("Gopuram", (w, 14, w * 0.6), (gx, -60 + k * 14 + 7, gz), (55, 50, 45), "Concrete"))
    O.add(part("GopuramLight", (3, 3, 3), (gx, 46, gz), (255, 120, 60), "Neon", shape="Ball",
               collide=False, shadow=False))
    return m.root


# ---------------------------------------------------------------------------
# Scripts from src/ (Rojo naming)
# ---------------------------------------------------------------------------

def cdata(text):
    return "<![CDATA[" + text.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def script_inst(path, base):
    with open(path, "r", encoding="utf-8") as f:
        source = f.read()
    if base.endswith(".server.luau"):
        cls, name = "Script", base[: -len(".server.luau")]
    elif base.endswith(".client.luau"):
        cls, name = "LocalScript", base[: -len(".client.luau")]
    else:
        cls, name = "ModuleScript", base[: -len(".luau")]
    inst = Inst(cls, name, [("ProtectedString", "Source", cdata(source))])
    if cls != "ModuleScript":
        inst.props.append(("bool", "Disabled", "false"))
    return inst


def load_dir(path, inst):
    for entry in sorted(os.listdir(path)):
        if entry.startswith(".") or entry.startswith("._"):
            continue  # skip macOS metadata files (._Foo.luau) and hidden files
        full = os.path.join(path, entry)
        if os.path.isdir(full):
            load_dir(full, inst.add(folder(entry)))
        elif entry.endswith(".luau"):
            inst.add(script_inst(full, entry))


def service(cls, name=None, props=None):
    return Inst(cls, name or cls, props)


def main():
    services = []

    workspace = service("Workspace")
    workspace.add(build_map())
    services.append(workspace)

    lighting = service("Lighting", props=[
        ("token", "Technology", "4"),  # Future (best for torch light + shadows)
        ("float", "ClockTime", "0"),
        ("bool", "GlobalShadows", "true"),
    ])
    services.append(lighting)

    for svc in ("ReplicatedStorage", "ServerScriptService"):
        inst = service(svc)
        load_dir(os.path.join(SRC, svc), inst)
        services.append(inst)

    starter_player = service("StarterPlayer", props=[
        ("token", "CameraMode", "1"),  # LockFirstPerson: much scarier
        ("float", "CharacterWalkSpeed", "10"),
        ("bool", "CharacterUseJumpPower", "true"),
        ("float", "CharacterJumpPower", "30"),
    ])
    sps = starter_player.add(Inst("StarterPlayerScripts", "StarterPlayerScripts"))
    load_dir(os.path.join(SRC, "StarterPlayer", "StarterPlayerScripts"), sps)
    scs = starter_player.add(Inst("StarterCharacterScripts", "StarterCharacterScripts"))
    scs_path = os.path.join(SRC, "StarterPlayer", "StarterCharacterScripts")
    if os.path.isdir(scs_path):
        load_dir(scs_path, scs)
    services.append(starter_player)

    out = ['<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
           'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
           'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">',
           "  <External>null</External>", "  <External>nil</External>"]
    for s in services:
        s.to_xml(out, 1)
    out.append("</roblox>")

    os.makedirs(OUT_DIR, exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")

    count = sum(1 for line in out if "<Item " in line)
    print("Wrote %s (%d instances)" % (os.path.relpath(OUT, ROOT), count))


if __name__ == "__main__":
    sys.exit(main())
