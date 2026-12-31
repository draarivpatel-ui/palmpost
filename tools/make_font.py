#!/usr/bin/env python3
"""Draws the Palmpost sign font: heavy strokes whose free arms end in a point, like the arms of a signpost.
It holds only what the app needs: the letters of the name and the numbers.
Everything is made from the lines and arcs below. Needs fonttools.  Usage: make_font.py OUT.ttf"""
import math, sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

CAP, W, TIP = 700, 128, 62          # height, stroke, length of the point
H = W / 2

def ccw(p):
    area = sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(p, p[1:]+p[:1]))
    return p if area < 0 else p[::-1]        # TrueType fills clockwise outlines

def line(a, b, start='flat', end='flat'):
    """A stroke from a to b. 'point' ends reach the given spot with their tip, 'on' ends run on under a joint."""
    dx, dy = b[0]-a[0], b[1]-a[1]; L = math.hypot(dx, dy); u = (dx/L, dy/L); n = (-u[1], u[0])
    at = lambda d, s: (a[0]+u[0]*d+n[0]*s, a[1]+u[1]*d+n[1]*s)
    s, e = (TIP if start == 'point' else 0), (L-TIP if end == 'point' else L)
    p = [at(s, H), at(e, H)] + ([at(L, 0)] if end == 'point' else []) + [at(e, -H), at(s, -H)] + ([at(0, 0)] if start == 'point' else [])
    return ccw(p)

def arc(c, rx, ry, t0, t1):
    """A thick piece of an ellipse, angles in degrees, radii measured to the middle of the stroke."""
    n = max(6, int(abs(t1-t0)/7)); ts = [math.radians(t0+(t1-t0)*i/n) for i in range(n+1)]
    out = [(c[0]+(rx+H)*math.cos(t), c[1]+(ry+H)*math.sin(t)) for t in ts]
    inn = [(c[0]+(rx-H)*math.cos(t), c[1]+(ry-H)*math.sin(t)) for t in ts]
    return ccw(out+inn[::-1])

T, M, B = CAP-H, CAP/2, H
def bowl(x, y0, y1, w):                      # a D shaped bowl to the right of x
    r = (y1-y0)/2; c = x+w-r
    return [line((x, y1), (c, y1)), line((x, y0), (c, y0)), arc((c, y0+r), r, r, -90, 90)]
def ring(cx, rx): return [arc((cx, M), rx, M-H, 0, 180), arc((cx, M), rx, M-H, 180, 360)]
def diag(a, b): return line(a, b)
def slant(a, b):                             # a diagonal whose ends are cut level
    h = H*math.hypot(b[0]-a[0], b[1]-a[1])/abs(b[1]-a[1])
    return ccw([(a[0]-h, a[1]), (a[0]+h, a[1]), (b[0]+h, b[1]), (b[0]-h, b[1])])

def neck(c, rx, ry, t):                      # goes on straight from the end of an arc down to the ground
    t = math.radians(t); m = ry*math.cos(t)/(rx*math.sin(t))
    ends = [(c[0]+(rx+s)*math.cos(t), c[1]+(ry+s)*math.sin(t)) for s in (H, -H)]
    return ccw([ends[0], ends[1]] + [(x+y/m, 0) for x, y in ends[::-1]])

G = {
 'A': (640, [slant((84, 0), (290, CAP)), slant((556, 0), (350, CAP)), line((170, 200), (470, 200))]),
 'L': (530, [line((H+60, 0), (H+60, CAP)), line((H+60, B), (505, B), end='point')]),
 'M': (760, [line((H+60, 0), (H+60, CAP)), line((636, 0), (636, CAP)), slant((380, 170), (150, CAP)), slant((380, 170), (610, CAP))]),
 'O': (660, ring(330, 206)),
 'P': (570, [line((H+60, 0), (H+60, CAP))] + bowl(H+60, 270, T, 340)),
 'S': (570, [arc((285, 501.5), 176, 134.5, 20, 270), arc((285, 215.5), 186, 151.5, -160, 90)]),
 'T': (600, [line((300, 0), (300, CAP)), line((20, T), (580, T), start='point', end='point')]),
 '0': (560, ring(280, 160)),
 '1': (560, [line((310, 0), (310, CAP)), diag((130, 510), (300, 640))]),
 '2': (560, [arc((280, 490), 158, 146, -34, 170), neck((280, 490), 158, 146, -34), line((114, B), (520, B), end='point')]),
 '3': (560, [arc((270, 501.5), 150, 134.5, -90, 160), arc((270, 215.5), 168, 151.5, -160, 90), line((200, 367), (272, 367))]),
 '4': (560, [line((390, 0), (390, CAP)), line((40, 200), (535, 200), end='point'), slant((111, 200), (376, CAP))]),
 '5': (560, [line((105, T), (500, T), end='point'), line((160, 350), (160, CAP)), arc((262, 226), 176, 162, -155, 90), line((160, 388), (262, 388))]),
 '6': (560, [arc((280, 222), 166, 158, 0, 180), arc((280, 222), 166, 158, 180, 360), diag((130, 270), (370, CAP-20))]),
 '7': (560, [line((60, T), (430, T)), slant((210, 0), (430, CAP))]),
 '8': (560, [arc((280, 510), 142, 126, 0, 180), arc((280, 510), 142, 126, 180, 360), arc((280, 208), 170, 144, 0, 180), arc((280, 208), 170, 144, 180, 360)]),
 '9': (560, [arc((280, 478), 166, 158, 0, 180), arc((280, 478), 166, 158, 180, 360), diag((430, 430), (190, 20))]),
 '%': (800, []),
}
half = lambda polys, dx, dy: [[(x*0.46+dx, y*0.46+dy) for x, y in p] for p in polys]
G['%'] = (800, half(G['0'][1], 30, 378) + half(G['0'][1], 510, 0) + [line((210, 0), (590, CAP))])
SPACE = 240

def main(out):
    names = {' ': 'space', '%': 'percent', **{str(i): n for i, n in enumerate('zero one two three four five six seven eight nine'.split())}}
    glyphs, widths, cmap = {}, {}, {}
    pen = TTGlyphPen(None); pen.moveTo((60, 0)); pen.lineTo((60, CAP)); pen.lineTo((440, CAP)); pen.lineTo((440, 0)); pen.closePath()
    glyphs['.notdef'] = pen.glyph(); widths['.notdef'] = 500
    glyphs['space'] = TTGlyphPen(None).glyph(); widths['space'] = SPACE; cmap[32] = 'space'
    for ch, (w, polys) in G.items():
        n = names.get(ch, ch); pen = TTGlyphPen(None)
        for p in polys:
            q = [(round(x), round(y)) for x, y in p]; pen.moveTo(q[0]); [pen.lineTo(c) for c in q[1:]]; pen.closePath()
        g = pen.glyph()
        if g.numberOfContours > 0: g.flags[0] |= 0x40      # the strokes overlap on purpose
        glyphs[n] = g; widths[n] = w; cmap[ord(ch)] = n
        if ch.isalpha(): cmap[ord(ch.lower())] = n
    fb = FontBuilder(1000, isTTF=True); order = list(glyphs)
    fb.setupGlyphOrder(order); fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({n: (widths[n], getattr(glyphs[n], 'xMin', 0) or 0) for n in order})
    fb.setupHorizontalHeader(ascent=800, descent=-200)
    fb.setupNameTable({'familyName': 'Palmpost Sign', 'styleName': 'Regular', 'uniqueFontIdentifier': 'Palmpost Sign 1',
        'fullName': 'Palmpost Sign', 'psName': 'PalmpostSign', 'version': 'Version 1.000', 'licenseDescription': 'MIT License, part of Palmpost'})
    fb.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800, usWinDescent=200, sCapHeight=CAP, sxHeight=CAP, usWeightClass=800)
    fb.setupPost(); fb.font['head'].created = fb.font['head'].modified = 3849984000
    fb.font.recalcTimestamp = False; fb.save(out)
main(sys.argv[1] if len(sys.argv) > 1 else 'PalmpostSign.ttf')
