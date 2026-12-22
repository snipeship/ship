#!/usr/bin/env python3
"""Writes the app icons that go with the themes: Packaging/AppIcon<Theme>.icon, each the porthole of AppIcon.icon with
the theme's own view through it (iOSClient/SeaThemes.swift has the colours; SeaScene.swift draws the same sights).
The porthole itself, AppIcon.icon, is Open Sea's and is not written here. Then run Scripts/app-icon-previews.sh.

    python3 design/theme-icons.py
"""
import copy, json, math, os

here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
base = os.path.join(here, "Packaging/AppIcon.icon")
R, HY, C = 378, 540, 512                       # the pane's radius under the rim, the horizon, the centre
chord = lambda y: math.sqrt(max(0, R * R - (y - C) ** 2))

def rgb(h): return "srgb:%.5f,%.5f,%.5f,1.00000" % tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))
def grad(a, b): return {"linear-gradient": [rgb(a), rgb(b)], "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}}
def svg(body, defs=""): return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
                                + (f"<defs>{defs}</defs>" if defs else "") + body + "\n</svg>\n")
def lin(id, stops, x1, y1, x2, y2): return (f'<linearGradient id="{id}" gradientUnits="userSpaceOnUse" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">'
    + "".join(f'<stop offset="{s[0]}" stop-color="#{s[1]}"' + (f' stop-opacity="{s[2]}"' if len(s) > 2 else "") + "/>" for s in stops) + "</linearGradient>")
def rad(id, x, y, r, c, o): return (f'<radialGradient id="{id}" gradientUnits="userSpaceOnUse" cx="{x}" cy="{y}" r="{r}"><stop offset="0" stop-color="#{c}" stop-opacity="{o}"/>'
                                    f'<stop offset="1" stop-color="#{c}" stop-opacity="0"/></radialGradient>')
PANE = f'<clipPath id="p"><circle cx="{C}" cy="{C}" r="{R}"/></clipPath><clipPath id="sky"><path d="M{C-chord(HY):.1f} {HY}A{R} {R} 0 1 1 {C+chord(HY):.1f} {HY}Z"/></clipPath>'

def stars(n):
    seed, out = 0x5EA57A25, []
    def nxt():
        nonlocal seed
        seed = (seed * 6364136223846793005 + 1442695040888963407) & (2 ** 64 - 1)
        return (seed >> 40 & 0xFFFF) / 65535
    for _ in range(n):
        x, y, s = nxt(), nxt() ** 1.35, nxt()
        out.append(f'<circle cx="{134 + x * 756:.0f}" cy="{134 + y * 400:.0f}" r="{2.6 + 4.6 * s * s:.1f}" fill="#FFFFFF" fill-opacity="{(.35 + .65 * s) * (1 - .8 * y):.2f}"/>')
    return "\n".join(out)

def aurora():
    """Curtains, not hills: narrow strips, each bright at its hem and gone at its top, as SeaScene draws them."""
    out, defs, step = [], "", 9
    for i, (c, hem, tall, amp, ph, o) in enumerate([("A06BFF", 330, 230, 34, .6, .75), ("3FE6E0", 395, 210, 40, 2.1, .7), ("46F5A2", 462, 300, 36, 4, 1)]):
        defs += (f'<linearGradient id="a{i}" x1="0" y1="0" x2="0" y2="1">' + "".join(f'<stop offset="{a}" stop-color="#{c}" stop-opacity="{b}"/>' for a, b in [(0, 0), (.55, .22), (.93, 1), (1, 0)])
                 + "</linearGradient>")
        for x in range(126, 900, step):
            t = (x - 126) / 390
            h = hem + amp * (math.sin(t * 5.1 + ph) + .5 * math.sin(t * 11.3 + ph * 2))
            long = tall * (.72 + .28 * math.sin(t * 8.9 + ph))
            fold = .55 + .45 * math.sin(t * 23 + ph * 3) * math.sin(t * 7.7 + ph)
            out.append(f'<rect x="{x}" y="{h - long:.0f}" width="{step}" height="{long:.0f}" fill="url(#a{i})" fill-opacity="{o * fold:.2f}"/>')
    return "\n".join(out), defs

def bars(sx, color, o=1, rows=((32, 300, 0, 26), (80, 196, -34, 25), (127, 250, 26, 24), (173, 128, -18, 22), (214, 70, 20, 20))):
    out = []
    for i, (y, w, x, t) in enumerate(rows):
        a, b, k, e = sx + x - w / 2, sx + x + w / 2, HY + y, t * .28
        out.append(f'<path d="M{a+e:.1f} {k-e:.1f}C{a+w*.3:.1f} {k-t/2:.1f} {b-w*.3:.1f} {k-t/2:.1f} {b-e:.1f} {k-e:.1f}A{e:.1f} {e:.1f} 0 0 1 {b-e:.1f} {k+e:.1f}'
                   f'C{b-w*.3:.1f} {k+t/2:.1f} {a+w*.3:.1f} {k+t/2:.1f} {a+e:.1f} {k+e:.1f}A{e:.1f} {e:.1f} 0 0 1 {a+e:.1f} {k-e:.1f}Z" fill="#{color}" fill-opacity="{o * (1 - i * .13):.2f}"/>')
    return svg("\n".join(out))

def crescent(x, y, r):       # a disc less a disc, as one path
    dx, dy, q = -r * .44, -r * .26, r * .93
    d = math.hypot(dx, dy); a = (r * r - q * q + d * d) / (2 * d); h = math.sqrt(r * r - a * a)
    mx, my = x + a * dx / d, y + a * dy / d
    p1, p2 = (mx - h * dy / d, my + h * dx / d), (mx + h * dy / d, my - h * dx / d)
    return f'M{p2[0]:.1f} {p2[1]:.1f}A{r} {r} 0 1 1 {p1[0]:.1f} {p1[1]:.1f}A{q:.1f} {q:.1f} 0 1 0 {p2[0]:.1f} {p2[1]:.1f}Z'

def lighthouse(x):
    top = 262; half = lambda t: 24 + 19 * t; y = lambda t: top + 34 + (HY - 6 - top - 34) * t
    def part(a, b, fill): return f'<path d="M{x-half(a):.1f} {y(a):.1f}H{x+half(a):.1f}L{x+half(b):.1f} {y(b):.1f}H{x-half(b):.1f}Z" fill="{fill}"/>'
    beam = "".join(f'<path d="M{x} {top-9}L{x+w*900} {top+(r-.15)*900}L{x+w*900} {top+(r+.15)*900}L{x} {top+9}Z" fill="url(#b{i})"/>' for i, (w, r) in enumerate([(-1, -.12), (1, .10)]))
    defs = PANE + "".join(lin(f"b{i}", [(0, "FFEBC0", .8), (.5, "FFEBC0", .3), (1, "FFEBC0", 0)], x, 0, x + w * 560, 0) for i, w in enumerate((-1, 1))) \
        + lin("t", [(0, "FFFFFF"), (1, "B7B0AA")], x - 43, 0, x + 43, 0) + rad("l", x, top, 120, "FFEBC0", .95)
    body = (f'<g clip-path="url(#sky)">{beam}</g><g clip-path="url(#p)"><circle cx="{x}" cy="{top}" r="120" fill="url(#l)"/>' + part(0, 1, "url(#t)") + part(.18, .42, "#C24B41") + part(.64, .88, "#C24B41")
            + f'<path d="M{x-190} {HY+22}C{x-70} {HY-56} {x+90} {HY-52} {x+210} {HY+22}Z" fill="#0A0E22"/>'
            + f'<rect x="{x-38}" y="{top+22}" width="76" height="13" rx="4" fill="#0A0E22"/><rect x="{x-19}" y="{top-22}" width="38" height="44" rx="7" fill="#FFFDF4"/>'
            + f'<path d="M{x-29} {top-19}L{x} {top-54}L{x+29} {top-19}Z" fill="#0A0E22"/></g>')
    return svg(body, defs)

RIMS = {"brass": {"FFFFFF": "FFF6DC", "D3DEE3": "D9AF66", "F4F8F9": "F7DFA6", "B9C9D1": "B98A3E", "E2EAEE": "EBCB88", "DCE6EA": "E3BE78", "7E95A1": "845C22", "C3D1D8": "C79B4E"},
        "black": {"FFFFFF": "A3B0BA", "D3DEE3": "3A434A", "F4F8F9": "6B7881", "B9C9D1": "262D32", "E2EAEE": "4C575F", "DCE6EA": "56626B", "7E95A1": "0E1215", "C3D1D8": "39434A"}}

# name: hull, dark hull, sky stops, water, glint, glow, rim, light, stars, sight
T = {
 "Midnight": dict(hull=("16202B", "000000"), sky=[(0, "000000"), (1, "1A2C41")], sea=("142536", "000000"), glint="CFE2EE", rim="black", light="moon", stars=70),
 "NorthernLights": dict(hull=("0F4A4A", "03161C"), sky=[(0, "030E18"), (1, "14454C")], sea=("1B5F63", "020B11"), glint="A9F7D6", light="none", stars=46, sight="aurora"),
 "RedSky": dict(hull=("8A2438", "2A0813"), sky=[(0, "4B1128"), (.5, "B23B3E"), (.82, "FF8D50"), (1, "FFC07A")], sea=("A93B42", "24070F"), glint="FFD3A0", rim="brass", light="sun", sun="FFE9BE"),
 "Lagoon": dict(hull=("1FB5AC", "04606A"), sky=[(0, "128AA0"), (.6, "8FE3DE"), (1, "E4FBF1")], sea=("33D0C2", "04505E"), glint="FFFFFF", light="sun", sun="FFFFFF", sight="island"),
 "Fog": dict(hull=("8D999F", "39434A"), sky=[(0, "6A767C"), (1, "D3DADD")], sea=("87949A", "1F2629"), glint="F3F6F7", light="sun", sun="F6F9FA", sight="fog"),
 "VioletHour": dict(hull=("6B3FA0", "1D0E40"), sky=[(0, "2D1A58"), (.55, "9A5BB0"), (1, "F7ABCF")], sea=("8F5DB4", "180C35"), glint="FFDCF0", light="crescent", stars=26),
 "Lighthouse": dict(hull=("2B3670", "070A20"), sky=[(0, "080D28"), (1, "3F4C86")], sea=("2C3870", "050819"), glint="FFE2A4", rim="brass", light="none", stars=46, sight="lighthouse"),
}

doc0 = json.load(open(f"{base}/icon.json"))
for name, t in T.items():
    d = f"{here}/Packaging/AppIcon{name}.icon"
    os.makedirs(f"{d}/Assets", exist_ok=True)
    files, h, sx = {}, chord(HY), 580
    sky = f'<circle cx="{C}" cy="{C}" r="{R}" fill="url(#s)"/>'
    defs = PANE + lin("s", t["sky"], C, C - R, C, HY)
    if t.get("stars"): sky += f'\n<g clip-path="url(#sky)">{stars(t["stars"])}</g>'
    if t.get("sight") == "aurora":
        body, more = aurora(); sky += f'\n<g clip-path="url(#sky)">{body}</g>'; defs += more
    if t["light"] == "sun": sky += f'\n<circle cx="{C}" cy="{C}" r="{R}" fill="url(#h)"/>'; defs += rad("h", sx, HY - 45, 300, t["sun"], .6)
    files["sky.svg"] = svg(sky, defs)
    if t.get("sight") == "lighthouse": files["sun.svg"] = lighthouse(560)
    elif t["light"] == "moon": files["sun.svg"] = svg(f'<circle cx="{sx}" cy="330" r="92" fill="#EDF4F8"/><circle cx="{sx-30}" cy="312" r="22" fill="#C6D3DC"/><circle cx="{sx+28}" cy="346" r="15" fill="#C6D3DC"/><circle cx="{sx-8}" cy="370" r="11" fill="#C6D3DC"/>')
    elif t["light"] == "crescent": files["sun.svg"] = svg(f'<path d="{crescent(sx, 340, 92)}" fill="#FFF3F8"/>')
    elif t["light"] == "sun":
        r = 134; body = f'<path d="M{sx-126.3:.1f} {HY}A{r} {r} 0 1 1 {sx+126.3:.1f} {HY}Z" fill="#{t["sun"]}"/>'
        if t.get("sight") == "island": body += f'<g clip-path="url(#p)"><path d="M150 {HY}C230 {HY-150} 330 {HY-96} 452 {HY}Z" fill="#0E7F83"/><path d="M80 {HY}C170 {HY-210} 250 {HY-120} 340 {HY}Z" fill="#08646C"/></g>'
        files["sun.svg"] = svg(body, PANE)
    P = f"M{C-h:.1f} {HY}H{C+h:.1f}A{R} {R} 0 0 1 {C-h:.1f} {HY}Z"
    def swell(y, l): return f'<path d="M{C-chord(y):.1f} {y}Q512 {y-l} {C+chord(y):.1f} {y}A{R} {R} 0 0 1 {C-chord(y):.1f} {y}Z" fill="#{t["sea"][1]}" fill-opacity=".28"/>'
    sea = f'<path d="{P}" fill="url(#w)"/>\n{swell(HY+110, -34)}\n{swell(HY+196, 40)}'; defs = PANE + lin("w", [(0, t["sea"][0]), (1, t["sea"][1])], C, HY, C, C + R)
    if t.get("sight") == "fog":
        for i, (y, tall, o) in enumerate([(430, 150, .9), (520, 130, .95), (640, 110, .5)]):
            defs += lin(f"f{i}", [(0, "E4E9EB", 0), (.5, "E4E9EB", o), (1, "E4E9EB", 0)], 0, y, 0, y + tall)
            sea += f'<g clip-path="url(#p)"><rect x="120" y="{y}" width="784" height="{tall}" fill="url(#f{i})"/></g>'
    if t.get("sight") == "aurora": defs += rad("r", C, HY, 330, "46F5A2", .45); sea += f'<path d="{P}" fill="url(#r)"/>'
    files["sea.svg"] = svg(sea, defs)
    files["glints.svg"] = bars(560 if t.get("sight") == "lighthouse" else C if t.get("sight") == "aurora" else sx, t["glint"], .5 if t.get("sight") == "fog" else 1)
    rim = open(f"{base}/Assets/rim.svg").read()
    for a, b in RIMS.get(t.get("rim"), {}).items(): rim = rim.replace("#" + a, "@" + b)
    files["rim.svg"] = rim.replace("@", "#")
    for f, s in files.items(): open(f"{d}/Assets/{f}", "w").write(s)

    # The document: AppIcon's groups, glass and grey (tinted) fills; the dark look keeps each picture as drawn.
    doc = copy.deepcopy(doc0)
    doc["fill-specializations"] = [{"value": grad(*t["hull"])}, {"appearance": "dark", "value": grad(t["hull"][1], "05070A")}]
    for group in doc["groups"]:
        group["layers"] = [l for l in group["layers"] if l["image-name"] in files]      # the northern lights have no sun
        for layer in group["layers"]:
            if "fill-specializations" in layer:
                layer["fill-specializations"] = [f for f in layer["fill-specializations"] if f["appearance"] == "tinted" and layer["name"] in ("glints",)]
                if not layer["fill-specializations"]: del layer["fill-specializations"]
    json.dump(doc, open(f"{d}/icon.json", "w"), indent=2)
    print(os.path.relpath(d, here))
