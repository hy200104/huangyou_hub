"""
生成站点图标：深色圆角底 + 金色光圈环 + 橘色光点（尘光映画「一束光」的意象）。
纯 Python 实现（zlib 手写 PNG，3x 超采样抗锯齿），无第三方依赖。

    # 一次性装依赖（不进仓库）
    python3 -m pip install --target ./.pylib pillow
    PYTHONPATH=./.pylib python3 scripts/make-icon.py

输出到 webapp/public/：
  favicon.svg  favicon.ico  favicon-32.png  apple-touch-icon.png  icon-192.png  icon-512.png
"""
import math, os, struct, zlib

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..', 'webapp', 'public'))
BG   = (15, 17, 21)      # #0F1115
GOLD = (224, 176, 96)    # #E0B060
CORAL = (255, 107, 91)   # #FF6B5B
SS   = 3                 # 超采样倍数


def _rounded(x, y, size, pad, r):
    x0, y0, x1, y1 = pad, pad, size - pad, size - pad
    if x < x0 or y < y0 or x > x1 or y > y1:
        return False
    for cx, cy in ((x0 + r, y0 + r), (x1 - r, y0 + r), (x0 + r, y1 - r), (x1 - r, y1 - r)):
        zx = (x < x0 + r) if cx == x0 + r else (x > x1 - r)
        zy = (y < y0 + r) if cy == y0 + r else (y > y1 - r)
        if zx and zy:
            return (x - cx) ** 2 + (y - cy) ** 2 <= r * r
    return True


def _render(size):
    S = size * SS
    pad, rad = S * 0.03, S * 0.22
    cx = cy = S / 2
    ring_r, ring_w = S * 0.30, S * 0.095     # 光圈环
    dot_r = S * 0.075                        # 中心光点
    gap = S * 0.055                          # 环的缺口半径（开口朝右上，像进光口）
    gap_a = math.radians(-55)

    acc = [[0, 0, 0, 0] for _ in range(size * size)]
    for py in range(S):
        yy = py + 0.5
        for px in range(S):
            xx = px + 0.5
            if not _rounded(xx, yy, S, pad, rad):
                continue
            col = BG
            d = math.hypot(xx - cx, yy - cy)
            if abs(d - ring_r) <= ring_w / 2:
                # 环上留一个开口
                ang = math.atan2(yy - cy, xx - cx)
                diff = abs((ang - gap_a + math.pi) % (2 * math.pi) - math.pi)
                if diff * ring_r > gap:
                    col = GOLD
            if d <= dot_r:
                col = CORAL
            o = (py // SS) * size + (px // SS)
            a = acc[o]
            a[0] += col[0]; a[1] += col[1]; a[2] += col[2]; a[3] += 255

    n = SS * SS
    raw = bytearray()
    for py in range(size):
        raw.append(0)
        for px in range(size):
            r, g, b, a = acc[py * size + px]
            if a == 0:
                raw += bytes((0, 0, 0, 0))
            else:
                raw += bytes((min(255, r // n), min(255, g // n),
                              min(255, b // n), min(255, a // n)))
    return bytes(raw)


def _png(size):
    raw = _render(size)

    def chunk(tag, data):
        c = tag + data
        return struct.pack('>I', len(data)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)

    ihdr = struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr)
            + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b''))


def _ico(items):
    n = len(items)
    head = struct.pack('<HHH', 0, 1, n)
    entry, off = b'', 6 + 16 * n
    for size, data in items:
        s = 0 if size >= 256 else size
        entry += struct.pack('<BBBBHHII', s, s, 0, 0, 1, 32, len(data), off)
        off += len(data)
    return head + entry + b''.join(d for _, d in items)


def _svg():
    ring = 18.5
    pts = ''.join(
        f'\n  <circle cx="32" cy="32" r="{ring}" fill="none" stroke="#E0B060" '
        f'stroke-width="5.5" stroke-dasharray="{2 * math.pi * ring * 0.86:.1f} {2 * math.pi * ring:.1f}" '
        f'transform="rotate({-55} 32 32)"/>' for _ in (0,))
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
  <rect x="2" y="2" width="60" height="60" rx="14" fill="#0F1115"/>{pts}
  <circle cx="32" cy="32" r="4.6" fill="#FF6B5B"/>
</svg>
'''


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for size, name in [(32, 'favicon-32.png'), (180, 'apple-touch-icon.png'),
                       (192, 'icon-192.png'), (512, 'icon-512.png')]:
        with open(os.path.join(OUT, name), 'wb') as f:
            f.write(_png(size))
        print('  ', name)
    with open(os.path.join(OUT, 'favicon.ico'), 'wb') as f:
        f.write(_ico([(16, _png(16)), (32, _png(32)), (48, _png(48))]))
    print('   favicon.ico')
    with open(os.path.join(OUT, 'favicon.svg'), 'w') as f:
        f.write(_svg())
    print('   favicon.svg')
