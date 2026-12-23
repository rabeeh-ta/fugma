"""Draws the pictures on the page as SVG. Usage: python3 docs/art/draw.py docs/img"""
import sys, os
OUT = sys.argv[1]
INK, GREY, LIGHT = "#111", "#8a8a8a", "#d4d4d4"
def P(d, fill="#fff", w=9, stroke=INK, x=""): return f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{w}" {x}/>'
def L(d, w=6, stroke=INK): return P(d, "none", w, stroke)
def E(cx, cy, rx, ry, fill="#fff", w=9, x=""): return f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{fill}" stroke="{INK}" stroke-width="{w}" {x}/>'
def G(t, *k): return f'<g transform="{t}">' + "".join(k) + "</g>"
def shadow(cx, cy, rx): return f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="20" fill="url(#dots)"/>'
def save(name, *k, box="0 0 1000 1000"):
    defs = f'<defs><pattern id="dots" width="11" height="11" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><circle cx="5.5" cy="5.5" r="3.1" fill="{INK}"/></pattern></defs>'
    open(os.path.join(OUT, name), "w").write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}" stroke-linecap="round" stroke-linejoin="round">{defs}' + "".join(k) + "</svg>")

def head(look=0, down=0):
    """Centred on 0,0, about 260 wide. look moves the eyes sideways, down moves them down."""
    return "".join([
        P("M-122,-8 C-160,-22 -166,48 -120,46 Z"), P("M122,-8 C160,-22 166,48 120,46 Z"),
        P("M-122,-62 L-126,52 C-126,112 -84,146 -50,150 L50,150 C84,146 126,112 126,52 L122,-62 Z"),
        # stubble on the jaw
        P("M-122,56 C-112,72 -92,66 -78,76 L78,76 C92,66 112,72 122,56 C122,112 84,142 50,146 L-50,146 C-84,142 -122,112 -122,56 Z", "url(#dots)", 0, "none", 'opacity=".55"'),
        L("M-16,128 Q0,120 16,128", 5),
        # eyes under a heavy brow
        E(-48, 4, 21, 17, "#fff", 6), E(48, 4, 21, 17, "#fff", 6),
        f'<circle cx="{-46+look}" cy="{6+down}" r="8.5" fill="{INK}"/><circle cx="{46+look}" cy="{6+down}" r="8.5" fill="{INK}"/>',
        P("M-90,-22 C-70,-44 -34,-32 -14,-8 C-34,-10 -64,-12 -88,-2 Z", INK, 4), P("M90,-22 C70,-44 34,-32 14,-8 C34,-10 64,-12 88,-2 Z", INK, 4),
        L("M-66,30 Q-48,38 -32,29", 4), L("M66,30 Q48,38 32,29", 4),
        # moustache, then the nose over it
        P("M0,58 C-26,42 -62,54 -84,80 C-98,94 -118,88 -114,68 C-138,96 -112,124 -78,114 C-46,110 -20,102 0,84 C20,102 46,110 78,114 C112,124 138,96 114,68 C118,88 98,94 84,80 C62,54 26,42 0,58 Z", INK, 4),
        P("M-15,8 C-20,26 -40,34 -34,54 C-28,70 28,70 34,54 C40,34 20,26 15,8", "#fff", 7),
        # flat cap
        P("M-134,-54 C-166,-126 -84,-176 8,-172 C104,-170 164,-122 134,-54 C70,-78 -70,-78 -134,-54 Z", GREY),
        P("M-112,-60 C-60,-88 60,-88 112,-60 C138,-46 116,-26 88,-34 C40,-50 -40,-50 -88,-34 C-116,-26 -138,-46 -112,-60 Z", INK, 6),
        L("M4,-170 C-30,-150 -44,-120 -46,-92", 4), L("M4,-170 C44,-150 60,-120 62,-90", 4), E(4, -172, 13, 7, INK, 4)])

def legs():
    return "".join([shadow(500, 946, 300),
        P("M352,676 L336,892 L478,892 L500,752 L522,892 L664,892 L648,676 Z", LIGHT), L("M424,728 L414,860", 4), L("M576,728 L586,860", 4),
        P("M330,878 L484,878 L486,944 L262,944 C254,906 292,902 330,898 Z", INK), P("M670,878 L516,878 L514,944 L738,944 C746,906 708,902 670,898 Z", INK),
        L("M280,928 L478,928", 5, "#fff"), L("M720,928 L522,928", 5, "#fff")])
def torso():
    return "".join([P("M500,326 C390,328 262,352 232,440 C226,520 316,600 346,706 L654,706 C684,600 774,520 768,440 C738,352 610,328 500,326 Z", INK),
        P("M340,690 L660,690 L656,738 L344,738 Z", INK), P("M468,694 L532,694 L532,732 L468,732 Z", "#fff", 6), L("M500,694 L500,716", 5),
        L("M368,352 L392,688", 9, "#fff"), L("M632,352 L608,688", 9, "#fff"),
        P("M394,318 C430,298 570,298 606,318 L610,362 C570,384 430,384 390,362 Z", GREY)] + [L(f"M{x},{y} l0,34", 4) for x, y in ((430, 328), (465, 332), (500, 334), (535, 332), (570, 328))])

def fist(t, flip=1):
    """A closed hand; fingers face up, the wrist is at 0,0."""
    return G(f"{t} scale({flip},1)", P("M-46,4 C-72,-40 -62,-92 -34,-100 C-4,-112 42,-108 56,-86 C72,-50 60,-14 46,4 Z"),
        L("M-22,-102 C-26,-86 -24,-70 -18,-58", 6), L("M6,-106 C2,-88 4,-72 8,-60", 6), L("M32,-102 C28,-86 30,-72 34,-60", 6),
        P("M-54,-28 C-40,-58 -6,-60 26,-50 C44,-42 36,-22 18,-24 C-4,-26 -20,-22 -30,-6"))
def forearm(t, flip=1):
    """From the elbow at 0,0 up to the wrist at 0,-260. Much thicker than the arm above it."""
    return G(f"{t} scale({flip},1)", P("M-46,14 C-128,-52 -118,-168 -44,-262 L44,-262 C110,-170 116,-54 46,14 C20,32 -20,32 -46,14 Z"),
        L("M66,-150 C74,-110 62,-66 36,-40", 5), P("M66,-176 C112,-120 90,-30 46,10 C70,-50 80,-110 66,-176 Z", "url(#dots)", 0, "none", 'opacity=".55"'),
        *[L(f"M{x},{y} l-9,13", 4) for x, y in ((-58, -120), (-40, -92), (-62, -72), (-30, -132), (-34, -56))])
def cuff(t): return G(t, P("M-62,-6 C-40,-24 40,-24 62,-6 L58,34 C36,46 -36,46 -58,34 Z", GREY), L("M-30,-10 L-28,32", 4), L("M0,-14 L0,36", 4), L("M30,-10 L28,32", 4))

# 1. arms crossed
crossed = "".join([
    P("M262,398 C206,440 190,540 214,622 C250,664 320,650 336,606 C346,540 340,450 322,400 Z", INK), P("M738,398 C794,440 810,540 786,622 C750,664 680,650 664,606 C654,540 660,450 678,400 Z", INK),
    L("M326,436 C344,500 344,560 334,604", 6, "#fff"), L("M674,436 C656,500 656,560 666,604", 6, "#fff"),
    forearm("translate(742,628) rotate(-77) scale(1.12)", -1), fist("translate(452,562) rotate(-80) scale(.92)", 1), cuff("translate(748,628) rotate(-77) scale(1.1)"),
    forearm("translate(258,628) rotate(79) scale(1.2)"), fist("translate(566,566) rotate(76) scale(.96)", -1), cuff("translate(250,630) rotate(79) scale(1.14)")])
save("hero.svg", legs(), torso(), crossed, G("translate(500,208) scale(1.06)", head()))
save("face.svg", G("translate(160,186)", head()), box="0 0 320 350")

man = legs() + torso() + crossed
# 2. the younger brother: thin arms, big head, sitting on his suitcase, waiting
def boy():
    return "".join([shadow(0, 0, 190),
        P("M-132,-150 L132,-150 C146,-150 150,-142 150,-130 L150,-20 C150,-8 146,0 132,0 L-132,0 C-146,0 -150,-8 -150,-20 L-150,-130 C-150,-142 -146,-150 -132,-150 Z", GREY),
        P("M-34,-150 L-34,-172 L34,-172 L34,-150", "none", 9), L("M-96,-148 L-96,-2", 5), L("M96,-148 L96,-2", 5),
        P("M-62,-168 C-66,-240 -50,-300 0,-302 C50,-300 66,-240 62,-168 Z", LIGHT), *[L(f"M-58,{y} Q0,{y+14} 58,{y}", 4) for y in (-250, -222, -194)],
        P("M-58,-184 C-30,-196 -8,-190 -6,-168 L-14,-40 L-56,-40 L-54,-150 Z", INK), P("M58,-184 C30,-196 8,-190 6,-168 L14,-40 L56,-40 L54,-150 Z", INK),
        P("M-12,-44 L-62,-44 C-92,-36 -98,-14 -92,-6 L-12,-6 Z", "#fff"), P("M12,-44 L62,-44 C92,-36 98,-14 92,-6 L12,-6 Z", "#fff"),
        # one arm props up the head, the other holds the hourglass
        L("M-52,-270 C-98,-236 -92,-196 -44,-182", 30), L("M-52,-270 C-98,-236 -92,-196 -44,-182", 14, "#fff"),
        L("M52,-268 C86,-244 104,-226 132,-226", 30), L("M52,-268 C86,-244 104,-226 132,-226", 14, "#fff"),
        P("M112,-326 L188,-326 C188,-286 160,-276 160,-262 C160,-248 188,-238 188,-198 L112,-198 C112,-238 140,-248 140,-262 C140,-276 112,-286 112,-326 Z", "#fff", 7),
        P("M126,-304 L174,-304 C168,-284 154,-278 150,-266 C146,-278 132,-284 126,-304 Z", GREY, 0), P("M130,-202 L170,-202 L150,-216 Z", GREY, 0),
        L("M102,-330 L198,-330", 13), L("M102,-194 L198,-194", 13), E(140, -224, 19, 15, "#fff", 7),
        # his head: five stacked shapes, a joke about the family business
        '<g transform="translate(0,-318) scale(1.36) translate(0,326)">',
        P("M0,-516 L-38,-516 A38,38 0 0 0 -38,-440 L0,-440 Z", "#F24E1E", 8), P("M0,-516 L38,-516 A38,38 0 0 1 38,-440 L0,-440 Z", "#FF7262", 8),
        P("M0,-440 L-38,-440 A38,38 0 0 0 -38,-364 L0,-364 Z", "#A259FF", 8), E(38, -402, 38, 38, "#1ABCFE", 8),
        P("M0,-364 L-38,-364 A38,38 0 1 0 0,-326 Z", "#0ACF83", 8),
        # tired eyes and a small mouth
        E(-32, -402, 17, 18, "#fff", 5), E(36, -402, 17, 18, "#fff", 5), f'<circle cx="-28" cy="-395" r="6.5" fill="{INK}"/><circle cx="40" cy="-395" r="6.5" fill="{INK}"/>',
        P("M-49,-405 C-45,-426 -19,-426 -15,-405 Z", "#7A35D6", 5), P("M19,-405 C23,-426 49,-426 53,-405 Z", "#0A8FC7", 5), L("M-52,-334 Q-37,-344 -22,-334", 5), "</g>"])
save("brothers.svg", G("translate(-138,20) scale(.96)", man, G("translate(500,208) scale(1.06)", head(12, 4))), G("translate(784,938)", boy()))

# 3. everything he carries: a stack of framed drawings, up on one hand
def frame(x, y, w, h, a, inner=""):
    return G(f"translate({x},{y}) rotate({a})", f'<rect x="{-w/2}" y="{-h}" width="{w}" height="{h}" rx="6" fill="{INK}" stroke="{INK}" stroke-width="8"/><rect x="{-w/2+14}" y="{-h+14}" width="{w-28}" height="{h-28}" fill="#fff"/>', inner)
def rows(x, y, *w): return "".join(L(f"M{x},{y+i*17} l{k},0", 6, GREY) for i, k in enumerate(w))
stack = "".join([frame(500, 262, 660, 74, 1, L("M-290,-37 L40,-37", 8, GREY) + E(280, -37, 11, 11, INK, 0)),
    frame(486, 188, 560, 66, -2, "".join(f'<rect x="{x}" y="-46" width="74" height="26" fill="{LIGHT}"/>' for x in (-240, -146, -52, 42, 136))),
    frame(516, 122, 440, 58, 2, L("M-180,-29 L60,-29", 7, GREY)), frame(494, 64, 300, 50, -3, E(-105, -25, 9, 9, GREY, 0) + L("M-74,-25 L90,-25", 6, GREY))])
hip = "".join([P("M262,398 C200,440 168,520 172,590 C196,636 262,632 290,600 C326,540 344,450 322,400 Z", INK), L("M322,440 C330,500 312,560 290,598", 6, "#fff"),
    G("translate(212,610) rotate(118) scale(.74)", forearm("")), G("translate(384,706) rotate(100) scale(.7)", fist("")), cuff("translate(206,606) rotate(118) scale(.84)")])
up = "".join([P("M640,352 C700,330 716,300 736,268 C780,226 872,252 880,318 C876,420 800,500 700,520 C660,500 646,420 640,352 Z", INK), L("M700,500 C770,480 826,430 846,372", 6, "#fff"),
    forearm("translate(806,300) rotate(-3) scale(.98,.86)", -1), cuff("translate(808,304) rotate(-3) scale(1.04)"),
    G("translate(794,66) rotate(-2)", P("M-46,10 C-60,-10 -96,-22 -112,-34 C-116,-52 -92,-56 -70,-46 L88,-46 C104,-44 100,-26 84,-20 C66,-8 54,0 46,10 Z"), L("M-30,-44 L-34,-24", 5), L("M4,-44 L2,-24", 5), L("M38,-44 L38,-24", 5))])
lifter = legs() + torso() + hip + up + G("translate(500,226) scale(1.0)", head(6, -3))
save("lift.svg", G("translate(70,226) scale(.78)", G("translate(196,-252)", stack), lifter))

# 4. a close look at a very small drawing
table = "".join([f'<rect x="60" y="760" width="880" height="44" rx="8" fill="{INK}"/>', P("M150,804 L190,804 L176,960 L136,960 Z", INK), P("M850,804 L810,804 L824,960 L864,960 Z", INK), L("M90,774 L700,774", 5, "#fff")])
sheet = G("translate(500,750)", P("M-92,0 L-70,-34 L70,-34 L92,0 Z", "#fff", 7), L("M-50,-22 L-6,-22", 5, GREY), L("M-58,-11 L30,-11", 5, GREY), P("M22,-26 L50,-26 L54,-17 L24,-17 Z", LIGHT, 3))
arms = "".join([
    P("M262,398 C200,440 172,560 184,650 C214,700 292,690 314,646 C336,560 344,450 322,400 Z", INK), L("M324,440 C338,510 332,590 316,642", 6, "#fff"),
    P("M738,398 C800,440 828,540 816,630 C786,680 708,670 686,626 C664,550 656,450 678,400 Z", INK), L("M676,440 C662,510 668,580 684,624", 6, "#fff"),
    forearm("translate(236,682) rotate(82) scale(.8,.72)"), fist("translate(428,706) rotate(84) scale(.66)", -1), cuff("translate(230,680) rotate(82) scale(.82)")])
lens = "".join([L("M612,610 L700,664", 40), L("M618,613 L694,660", 16, GREY), E(520, 556, 118, 118, "#fff", 20),
    f'<rect x="444" y="500" width="152" height="106" rx="8" fill="#fff" stroke="{INK}" stroke-width="7"/>', L("M464,526 L536,526", 9, GREY), L("M464,548 L574,548", 6, LIGHT), f'<rect x="506" y="566" width="70" height="26" rx="6" fill="{INK}"/>', L("M432,520 C442,486 466,464 498,456", 7, LIGHT)])
right = "".join([forearm("translate(790,664) rotate(-78) scale(.8,.5)", -1), fist("translate(738,690) rotate(-66) scale(.74)", 1), cuff("translate(776,662) rotate(-70) scale(.86)")])
save("inspect.svg", shadow(500, 962, 430), legs(), torso(), f'<rect x="452" y="684" width="96" height="60" fill="{INK}"/>', arms, G("translate(500,218) scale(1.06) rotate(-3)", head(2, 8)), table, sheet, lens, right)

# 5. the logo: a heavy F in blocks, with half his moustache as the middle bar. The family colours, older and deeper.
def block(fill, x, y, w, h, tl=0, tr=0, br=0, bl=0):
    return f'<path fill="{fill}" d="M{x+tl},{y} H{x+w-tr} a{tr},{tr} 0 0 1 {tr},{tr} V{y+h-br} a{br},{br} 0 0 1 -{br},{br} H{x+bl} a{bl},{bl} 0 0 1 -{bl},-{bl} V{y+tl} a{tl},{tl} 0 0 1 {tl},-{tl} Z"/>'
save("logo.svg", block("#A33020", 10, 10, 108, 108, tl=30), block("#C4584A", 128, 10, 150, 108, tr=30, br=30), block("#53308A", 10, 128, 108, 108), block("#146B49", 10, 246, 108, 108, br=30, bl=30),
    f'<path fill="{INK}" d="M128,128 C176,126 206,150 232,178 C252,198 276,190 270,158 C312,196 284,240 236,232 C196,228 156,226 128,236 Z"/>', box="0 0 300 364")
