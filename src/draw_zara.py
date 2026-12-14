"""Desenha a Zara (pastor belga malinois) em pixel art e gera o sprite sheet.

Cada quadro e montado a partir de uma "pose" (posicoes de quadril, ombro,
cabeca, patas e rabo). As camadas recebem contorno proprio, o que da o
visual de pixel art com linhas internas.
"""
import math, json, os, sys
from PIL import Image, ImageDraw, ImageFont

W, H = 48, 48          # tamanho de cada quadro
G = 44                 # linha do chao (centro da pata)

C = dict(
    outline=(44, 27, 18, 255),
    tan=(207, 143, 74, 255),
    tan_l=(234, 184, 116, 255),
    tan_d=(170, 109, 52, 255),
    brown=(110, 68, 38, 255),
    black=(36, 30, 30, 255),
    black_l=(74, 63, 60, 255),
    eye=(200, 132, 46, 255),
    pupil=(30, 18, 12, 255),
    white=(255, 250, 238, 255),
    nose=(16, 14, 14, 255),
    nose_l=(120, 108, 108, 255),
    tongue=(236, 112, 128, 255),
    tongue_d=(196, 72, 94, 255),
    mouth=(92, 28, 40, 255),
    closed=(150, 112, 84, 255),
    zzz=(120, 150, 220, 255),
)
CLEAR = (0, 0, 0, 0)


class Layer:
    def __init__(self):
        self.img = Image.new("RGBA", (W, H), CLEAR)
        self.px = self.img.load()

    def put(self, x, y, c):
        x, y = int(x), int(y)
        if 0 <= x < W and 0 <= y < H:
            self.px[x, y] = c

    def filled(self, x, y):
        return 0 <= x < W and 0 <= y < H and self.px[x, y][3] > 0

    # --- formas ---------------------------------------------------------
    def capsule(self, p0, p1, r0, r1, fn):
        (x0, y0), (x1, y1) = p0, p1
        dx, dy = x1 - x0, y1 - y0
        L2 = dx * dx + dy * dy or 1e-9
        for y in range(H):
            for x in range(W):
                px, py = x + 0.5, y + 0.5
                t = max(0.0, min(1.0, ((px - x0) * dx + (py - y0) * dy) / L2))
                cx, cy = x0 + t * dx, y0 + t * dy
                r = r0 + (r1 - r0) * t
                if math.hypot(px - cx, py - cy) <= r:
                    c = fn((px - cx) / r, (py - cy) / r, t)
                    if c:
                        self.px[x, y] = c

    def ellipse(self, c, rx, ry, fn, only_on_filled=False):
        cx, cy = c
        for y in range(H):
            for x in range(W):
                u, v = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
                if u * u + v * v <= 1:
                    if only_on_filled and not self.filled(x, y):
                        continue
                    col = fn(u, v, 0)
                    if col:
                        self.px[x, y] = col

    def tri(self, a, b, c, fn):
        def s(p, q, r):
            return (p[0] - r[0]) * (q[1] - r[1]) - (q[0] - r[0]) * (p[1] - r[1])
        for y in range(H):
            for x in range(W):
                p = (x + 0.5, y + 0.5)
                d1, d2, d3 = s(p, a, b), s(p, b, c), s(p, c, a)
                neg = d1 < 0 or d2 < 0 or d3 < 0
                pos = d1 > 0 or d2 > 0 or d3 > 0
                if not (neg and pos):
                    self.px[x, y] = fn(p)

    def outlined(self):
        out = self.img.copy()
        op = out.load()
        for y in range(H):
            for x in range(W):
                if self.px[x, y][3] == 0:
                    for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                        if self.filled(nx, ny):
                            op[x, y] = C["outline"]
                            break
        return out


def solid(c):
    return lambda u, v, t: c


def body_shade(u, v, t):
    if v < -0.62:
        return C["brown"]
    if v < -0.18:
        return C["tan_d"]
    if v < 0.5:
        return C["tan"]
    return C["tan_l"]


def neck_shade(u, v, t):
    if u > 0.35:
        return C["tan_l"]
    if u < -0.5:
        return C["tan_d"]
    return C["tan"]


def leg_shade(far):
    def fn(u, v, t):
        if far:
            return C["tan_d"]
        return C["tan_l"] if u > 0.45 else C["tan"]
    return fn


# --- partes ------------------------------------------------------------
def draw_paw(L, foot, far):
    fx, fy = foot
    L.ellipse((fx + 0.9, fy + 0.4), 2.3, 1.4, solid(C["tan"] if far else C["tan_l"]))


def draw_front_leg(L, leg, far):
    pts = leg
    for a, b in zip(pts, pts[1:]):
        L.capsule(a, b, 1.8, 1.6, leg_shade(far))
    draw_paw(L, pts[-1], far)


def draw_hind_leg(L, leg, far, thigh=True):
    pts = leg
    if thigh and not far:
        hx, hy = pts[0]
        L.ellipse((hx, hy + 0.5), 4.3, 4.8,
                  lambda u, v, t: C["tan_d"] if v < -0.45 else (C["tan_l"] if v > 0.55 else C["tan"]))
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        r0 = 2.3 if i == 0 else 1.7
        L.capsule(a, b, r0, 1.6, leg_shade(far))
    draw_paw(L, pts[-1], far)


def draw_tail(L, pts):
    n = len(pts) - 1
    for i, (a, b) in enumerate(zip(pts, pts[1:])):
        f0, f1 = i / n, (i + 1) / n
        r0, r1 = 2.3 - 0.9 * f0, 2.3 - 0.9 * f1

        def fn(u, v, t, f0=f0, f1=f1):
            f = f0 + (f1 - f0) * t
            if f > 0.86:
                return C["black"]
            if f > 0.6:
                return C["brown"]
            return C["tan_d"] if v < -0.3 else C["tan"]
        L.capsule(a, b, r0, r1, fn)


def ear_pts(hx, hy, mode, near):
    if mode == "up":
        if near:
            return (hx - 2.6, hy - 3.6), (hx + 3.0, hy - 4.6), (hx + 0.2, hy - 12.2)
        return (hx - 6.2, hy - 2.2), (hx - 1.2, hy - 4.8), (hx - 4.4, hy - 11.0)
    # back (correndo / relaxada)
    if near:
        return (hx - 2.8, hy - 3.8), (hx + 2.6, hy - 5.0), (hx - 6.8, hy - 9.6)
    return (hx - 5.8, hy - 1.8), (hx - 1.6, hy - 4.6), (hx - 9.4, hy - 6.0)


def draw_far_ear(L, p):
    hx, hy = p["head"]
    L.tri(*ear_pts(hx, hy, p.get("ears", "up"), False), lambda q: C["black"])


def draw_near_ear(L, p):
    hx, hy = p["head"]
    L.tri(*ear_pts(hx, hy, p.get("ears", "up"), True),
          lambda q: C["black_l"] if q[0] > hx + 0.8 else C["black"])


def draw_head(L, p):
    hx, hy = p["head"]
    ears = p.get("ears", "up")
    # cranio
    L.ellipse((hx, hy), 6.6, 6.3,
              lambda u, v, t: C["tan_d"] if (v < -0.55 or u < -0.6) else C["tan"])
    # mascara preta (frente do rosto)
    L.ellipse((hx + 2.6, hy + 1.2), 4.7, 5.4,
              lambda u, v, t: C["black_l"] if (v < -0.72 or u < -0.82) else C["black"],
              only_on_filled=True)
    # focinho
    mouth = p.get("mouth", "closed")
    L.capsule((hx + 3, hy + 2.4), (hx + 7.6, hy + 3.2), 3.0, 2.4,
              lambda u, v, t: C["black_l"] if v < -0.62 else C["black"])
    if mouth == "yawn":
        L.capsule((hx + 3, hy + 6.2), (hx + 6.8, hy + 7.4), 1.5, 1.2, solid(C["black"]))
        for x in range(int(hx + 4), int(hx + 8)):
            L.put(x, hy + 5, C["mouth"])
        for x in range(int(hx + 4), int(hx + 8)):
            L.put(x, hy + 6, C["tongue"])
    # nariz
    nx, ny = int(hx + 8), int(hy + 1)
    for (x, y) in ((nx, ny), (nx + 1, ny), (nx, ny + 1), (nx + 1, ny + 1), (nx + 2, ny + 1)):
        L.put(x, y, C["nose"])
    L.put(nx, ny, C["nose_l"])
    # olho (avela)
    ex, ey = int(hx + 2), int(hy - 1)
    eyes = p.get("eyes", "open")
    if eyes == "open":
        L.put(ex, ey - 1, C["white"]); L.put(ex + 1, ey - 1, C["eye"])
        L.put(ex - 1, ey, C["eye"]); L.put(ex, ey, C["eye"]); L.put(ex + 1, ey, C["pupil"])
        L.put(ex - 1, ey + 1, C["eye"]); L.put(ex, ey + 1, C["pupil"]); L.put(ex + 1, ey + 1, C["pupil"])
    elif eyes == "happy":
        L.put(ex - 1, ey + 1, C["closed"]); L.put(ex, ey, C["closed"]); L.put(ex + 1, ey, C["closed"]); L.put(ex + 2, ey + 1, C["closed"])
    else:  # closed
        for x in (ex - 1, ex, ex + 1, ex + 2):
            L.put(x, ey + 1, C["closed"])
    # lingua
    if mouth == "open":
        tx, ty = int(hx + 4), int(hy + 5)
        for x in range(tx, tx + 3):
            L.put(x, ty, C["mouth"])
        for (x, y) in ((tx, ty + 1), (tx + 1, ty + 1), (tx + 2, ty + 1),
                       (tx, ty + 2), (tx + 1, ty + 2)):
            L.put(x, y, C["tongue"])
        L.put(tx + 1, ty + 1, C["tongue_d"])


def draw_zzz(L, x, y, size):
    if size == 1:
        for (a, b) in ((0, 0), (1, 0), (1, 1), (0, 2), (1, 2)):
            L.put(x + a, y + b, C["zzz"])
    else:
        for (a, b) in ((0, 0), (1, 0), (2, 0), (2, 1), (1, 2), (0, 3), (1, 3), (2, 3)):
            L.put(x + a, y + b, C["zzz"])


def render(p):
    frame = Image.new("RGBA", (W, H), CLEAR)
    oy = p.get("oy", 0)

    def sh(pt):
        return (pt[0], pt[1] + oy)
    for k in ("hip", "shoulder", "head"):
        p[k] = sh(p[k])
    for k in ("ff", "nf", "fh", "nh", "tail"):
        if p.get(k):
            p[k] = [sh(q) for q in p[k]]

    # sombra no chao
    sw = p.get("shadow", 13)
    if sw:
        sl = Image.new("RGBA", (W, H), CLEAR)
        d = ImageDraw.Draw(sl)
        cx = p.get("shadow_x", 23)
        d.ellipse((cx - sw, G + 1, cx + sw, G + 3), fill=(0, 0, 0, 55))
        frame.alpha_composite(sl)

    far = Layer()
    if p.get("ff"):
        draw_front_leg(far, p["ff"], True)
    if p.get("fh"):
        draw_hind_leg(far, p["fh"], True)
    tail = Layer()
    if p.get("tail"):
        draw_tail(tail, p["tail"])
    body = Layer()
    if p.get("nf") and not p.get("nf_over"):
        draw_front_leg(body, p["nf"], False)
    hx, hy = p["head"]
    sx, sy = p["shoulder"]
    body.capsule((sx - 1, sy), (hx - 1, hy + 2), 4.6, 4.0, neck_shade)
    body.capsule(p["hip"], p["shoulder"], p.get("rh", 6), p.get("rs", 7), body_shade)
    near = Layer()
    if p.get("nh"):
        draw_hind_leg(near, p["nh"], False, thigh=p.get("thigh", True))
    if p.get("nf") and p.get("nf_over"):
        draw_front_leg(near, p["nf"], False)
    fear = Layer(); draw_far_ear(fear, p)
    head = Layer(); draw_head(head, p)
    near_ear = Layer(); draw_near_ear(near_ear, p)
    fx = Layer()
    for z in p.get("zzz", []):
        draw_zzz(fx, *z)

    order = [far, tail, body, near, fear, head, near_ear] if not p.get("tail_front") \
        else [far, body, tail, near, fear, head, near_ear]
    for L in order:
        frame.alpha_composite(L.outlined())
    frame.alpha_composite(fx.img)
    return frame


# --- poses ---------------------------------------------------------------
def stand(bob=0, eyes="open", mouth="closed", ears="up", wag=0, head_dy=0):
    return dict(
        hip=(15, 31 + bob), shoulder=(28, 30 + bob), head=(34, 20 + bob + head_dy),
        rh=6, rs=7,
        ff=[(26, 33 + bob), (26, G)],
        nf=[(29, 33 + bob), (30, G)],
        fh=[(18, 33 + bob), (16, 38), (17, G)],
        nh=[(15, 33 + bob), (13, 38), (14, G)],
        tail=[(10, 29 + bob), (6, 31 + bob), (4 + wag, 35), (4 + wag * 2, 38)],
        eyes=eyes, mouth=mouth, ears=ears,
    )


def anim_idle():
    bobs = [0, 0, 1, 1, 1, 0]
    wag = [0, 1, 1, 0, -1, -1]
    eyes = ["open", "open", "open", "closed", "open", "open"]
    return [render(stand(bobs[i], eyes[i], wag=wag[i])) for i in range(6)]


def anim_walk(n=6):
    out = []
    for f in range(n):
        ph = 2 * math.pi * f / n
        bob = 1 if f % 3 == 1 else 0
        p = stand(bob=bob, wag=round(math.sin(ph)))

        def foot(base, phi):
            s, c = math.sin(ph + phi), math.cos(ph + phi)
            return (base[0] + 2.8 * s, G - round(1.8 * max(0.0, c)))
        a, b = p["nf"][0], foot(p["nf"][1], 0)
        p["nf"] = [a, b]
        p["ff"] = [p["ff"][0], foot(p["ff"][1], math.pi)]
        for k, phi in (("fh", 0), ("nh", math.pi)):
            hip, knee, ft = p[k]
            nft = foot(ft, phi)
            p[k] = [hip, (knee[0] + (nft[0] - ft[0]) * 0.6, knee[1] - (G - nft[1]) * 0.5), nft]
        out.append(render(p))
    return out


def anim_run(n=6):
    out = []
    for f in range(n):
        ph = 2 * math.pi * f / n
        s = math.sin(ph)
        lift = round(2 * max(0.0, math.sin(ph + 0.6)))
        p = stand(mouth="open", ears="back")
        p["shoulder"] = (28 + 1.8 * s, 29 - lift)
        p["hip"] = (15 - 1.8 * s, 31 - lift + round(s))
        p["head"] = (35 + 1.5 * s, 21 - lift)
        sx, sy = p["shoulder"]; hx, hy = p["hip"]

        def leg(base_x, phi, top):
            c = math.cos(ph + phi)
            fx = base_x + 4.5 * c
            fy = G - round(3 * max(0.0, math.sin(ph + phi + 1.2))) - lift
            return [top, (fx, fy)]
        p["nf"] = leg(31, 0.0, (sx + 1, sy + 3))
        p["ff"] = leg(29, 0.5, (sx - 2, sy + 3))
        for k, phi, dx in (("nh", math.pi * 0.85, 0), ("fh", math.pi * 1.05, 3)):
            top = (hx + dx, hy + 2)
            c = math.cos(ph + phi)
            fx = 14 + dx + 4.5 * c
            fy = G - round(3 * max(0.0, math.sin(ph + phi + 1.2))) - lift
            knee = ((top[0] + fx) / 2 - 2.5, (top[1] + fy) / 2 + 1)
            p[k] = [top, knee, (fx, fy)]
        p["tail"] = [(hx - 5, hy - 2), (hx - 9, hy - 3 + round(s)), (hx - 13, hy - 3 - round(s))]
        p["shadow"] = 14
        out.append(render(p))
    return out


def sit_pose(eyes="open", mouth="closed", tail_up=0):
    return dict(
        hip=(18, 36), shoulder=(27, 29), head=(32, 18), rh=6.2, rs=6.4,
        ff=[(25, 33), (25, G)],
        nf=[(28, 33), (28.5, G)],
        fh=[(20, 41), (21, G)],
        nh=[(17, 38), (22, G)],
        tail=[(12, 40), (8, 42 - tail_up), (3, 43 - tail_up * 2)],
        eyes=eyes, mouth=mouth, shadow=12, shadow_x=21,
    )


def anim_sit():
    cfg = [("open", "closed", 0), ("open", "open", 1), ("open", "open", 0), ("closed", "open", 1)]
    return [render(sit_pose(*c)) for c in cfg]


def sleep_pose(breath, zzz):
    r = 5.4 + 0.5 * breath
    return dict(
        hip=(16, 39 - breath * 0.5), shoulder=(28, 39 - breath * 0.5), head=(34, 37),
        rh=r, rs=r + 0.2,
        ff=[(27, 42), (35, G)],
        nf=[(30, 42), (38, G)], nf_over=True,
        nh=[(16, 41), (22, G)],
        tail=[(10, 41), (7, 44), (12, 45), (18, 45)], tail_front=True,
        eyes="closed", mouth="closed", ears="back", shadow=15, shadow_x=22,
        zzz=zzz,
    )


def anim_sleep():
    return [
        render(sleep_pose(0, [])),
        render(sleep_pose(1, [(41, 26, 1)])),
        render(sleep_pose(1, [(41, 24, 1), (43, 18, 2)])),
        render(sleep_pose(0, [(43, 16, 2)])),
    ]


def anim_jump():
    out = []
    # 0 agachar
    p = stand(bob=3, head_dy=1)
    p["nh"] = [(15, 36), (11, 40), (14, G)]
    p["fh"] = [(18, 36), (14, 40), (17, G)]
    out.append(render(p))
    # 1 impulso
    p = stand(mouth="open")
    p.update(oy=-3, shoulder=(28, 27), hip=(15, 31), head=(34, 17))
    p["nf"] = [(29, 30), (33, 35)]; p["nf_over"] = True
    p["ff"] = [(26, 30), (30, 36)]
    p["nh"] = [(15, 33), (11, 38), (8, 43)]
    p["fh"] = [(18, 33), (14, 38), (11, 43)]
    p["tail"] = [(10, 29), (5, 29), (1, 27)]
    p["shadow"] = 11
    out.append(render(p))
    # 2 subindo
    p = stand(mouth="open")
    p.update(oy=-7)
    p["nf"] = [(29, 33), (33, 37)]; p["nf_over"] = True
    p["ff"] = [(26, 33), (30, 38)]
    p["nh"] = [(15, 33), (11, 36), (15, 39)]
    p["fh"] = [(18, 33), (14, 36), (18, 39)]
    p["tail"] = [(10, 29), (5, 27), (2, 24)]
    p["shadow"] = 9
    out.append(render(p))
    # 3 pico (estendida)
    p = stand(mouth="open", eyes="happy", ears="back")
    p.update(oy=-8)
    p["nf"] = [(29, 33), (36, 35)]; p["nf_over"] = True
    p["ff"] = [(26, 33), (33, 36)]
    p["nh"] = [(15, 33), (10, 35), (5, 35)]
    p["fh"] = [(18, 33), (13, 36), (8, 36)]
    p["tail"] = [(10, 29), (5, 28), (1, 26)]
    p["shadow"] = 8
    out.append(render(p))
    # 4 descendo
    p = stand(mouth="open")
    p.update(oy=-4, shoulder=(28, 32), hip=(15, 29), head=(35, 23))
    p["nf"] = [(29, 35), (32, 41)]
    p["ff"] = [(26, 35), (29, 41)]
    p["nh"] = [(15, 31), (10, 34), (8, 38)]
    p["fh"] = [(18, 31), (13, 35), (11, 39)]
    p["tail"] = [(10, 27), (6, 24), (3, 21)]
    p["shadow"] = 10
    out.append(render(p))
    # 5 aterrissar
    p = stand(bob=2, eyes="happy")
    p["nh"] = [(15, 35), (12, 39), (14, G)]
    p["fh"] = [(18, 35), (15, 39), (17, G)]
    out.append(render(p))
    return out


def bow_pose(near_paw, far_paw, eyes="open", mouth="open", wag=0, head_dy=0):
    return dict(
        hip=(15, 30), shoulder=(28, 36), head=(34, 31 + head_dy), rh=6, rs=6.3,
        ff=[(26, 39), far_paw], nf=[(29, 39), near_paw], nf_over=True,
        fh=[(18, 33), (16, 38), (17, G)],
        nh=[(15, 33), (13, 38), (14, G)],
        tail=[(10, 27), (7, 23), (6 + wag, 19), (7 + wag * 2, 16)],
        eyes=eyes, mouth=mouth,
    )


def anim_play():
    cfg = [
        ((37, G), (34, G), "open", 0, 0),
        ((39, 39), (34, G), "open", 1, 0),
        ((41, 35), (34, G), "happy", 2, -1),
        ((38, G), (36, 40), "open", 1, 0),
        ((37, G), (38, 36), "happy", 0, -1),
        ((37, G), (34, G), "open", -1, 0),
    ]
    return [render(bow_pose(n, f, e, "open", w, d)) for n, f, e, w, d in cfg]


def anim_stretch():
    out = [render(stand())]
    p = stand(eyes="closed")
    p.update(shoulder=(28, 34), hip=(15, 30), head=(35, 27))
    p["nf"] = [(29, 37), (34, G)]; p["ff"] = [(26, 37), (31, G)]
    p["tail"] = [(10, 27), (7, 23), (6, 19)]
    out.append(render(p))
    for mouth in ("yawn", "yawn"):
        p = stand(eyes="closed", mouth=mouth, ears="back")
        p.update(shoulder=(29, 38), hip=(14, 29), head=(36, 33), rs=5.8)
        p["nf"] = [(30, 41), (40, G)]; p["nf_over"] = True
        p["ff"] = [(27, 41), (37, G)]
        p["tail"] = [(9, 26), (7, 21), (8, 17)]
        out.append(render(p))
    # alongando as patas de tras
    p = stand(eyes="happy")
    p.update(shoulder=(30, 29), hip=(17, 33), head=(36, 18))
    p["nf"] = [(31, 32), (32, G)]; p["ff"] = [(28, 32), (29, G)]
    p["nh"] = [(16, 35), (10, 40), (5, G)]
    p["fh"] = [(19, 35), (13, 40), (8, G)]
    p["tail"] = [(12, 31), (7, 32), (4, 36)]
    out.append(render(p))
    out.append(render(stand(eyes="happy")))
    return out


ANIMS = [
    ("idle", "Parada (piscando)", anim_idle, 6),
    ("walk", "Andando", anim_walk, 9),
    ("run", "Correndo", anim_run, 12),
    ("sit", "Sentada", anim_sit, 4),
    ("sleep", "Dormindo", anim_sleep, 3),
    ("jump", "Pulando", anim_jump, 9),
    ("play", "Brincando com as patas", anim_play, 9),
    ("stretch", "Espreguicando", anim_stretch, 6),
]


def main(outdir):
    rows = [(k, label, fn(), fps) for k, label, fn, fps in ANIMS]
    cols = max(len(r[2]) for r in rows)
    sheet = Image.new("RGBA", (cols * W, len(rows) * H), CLEAR)
    meta = {"frameWidth": W, "frameHeight": H, "animations": {}}
    for ri, (k, label, frames, fps) in enumerate(rows):
        for ci, fr in enumerate(frames):
            sheet.paste(fr, (ci * W, ri * H))
        meta["animations"][k] = {"label": label, "row": ri, "frames": len(frames), "fps": fps,
                                 "loop": k not in ("jump", "stretch")}
    sheet.save(os.path.join(outdir, "zara_spritesheet.png"))
    sheet.resize((sheet.width * 4, sheet.height * 4), Image.NEAREST).save(
        os.path.join(outdir, "zara_spritesheet_4x.png"))
    with open(os.path.join(outdir, "zara_spritesheet.json"), "w") as f:
        json.dump(meta, f, indent=2, ensure_ascii=False)
    make_preview(rows, os.path.join(outdir, "zara_preview.gif"))


def make_preview(rows, path, scale=4):
    cw, ch = W * scale, H * scale + 22
    gcols = 4
    grows = math.ceil(len(rows) / gcols)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 13)
    except Exception:
        font = ImageFont.load_default()
    ticks, out = 80, []
    for tk in range(ticks):
        im = Image.new("RGB", (gcols * cw, grows * ch), (246, 240, 228))
        d = ImageDraw.Draw(im)
        for i, (k, label, frames, fps) in enumerate(rows):
            gx, gy = (i % gcols) * cw, (i // gcols) * ch
            fi = int(tk * fps / 20) % len(frames)
            fr = frames[fi].resize((W * scale, H * scale), Image.NEAREST)
            im.paste(fr, (gx, gy + 18), fr)
            d.text((gx + 8, gy + 4), label.replace("Espreguicando", "Espreguiçando"),
                   fill=(70, 45, 30), font=font)
        out.append(im.convert("P", palette=Image.ADAPTIVE, colors=128))
    out[0].save(path, save_all=True, append_images=out[1:], duration=50, loop=0, disposal=2)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
