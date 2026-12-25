#!/usr/bin/env python3
"""Read an Auction Desk beacon out of a WoW screenshot.

The Claude Companion addon ("Send picture" in the Desk panel, or /desk send; switch it on with
show = { picture = true } in Profile.lua) draws its fresh auction house
data as a block of colored squares in the top-left corner of the screen and takes a screenshot. This script
finds the block in the picture and turns it back into exact numbers. No /reload is needed in game.

usage:
  python3 beacon.py                      newest beacon among the last 6 screenshots
  python3 beacon.py --latest 20          look further back
  python3 beacon.py path/to/shot.jpg     one file
  options: --dir <Screenshots folder>   --json <out.json>   --quiet   --all (every beacon found, newest first)

Needs Pillow and numpy. Squares: 8 colors (red, green, blue each on or off) = 3 bits each.
Row 0 repeats white, black, red, green, blue, cyan, magenta, yellow (finder + color calibration);
column 0 alternates white and black down the rows (row timing). Data fills the rest, row by row.
Bytes: "CD", version (1 or 2), payload length (3 bytes), Adler-32 (4 bytes), payload (LEB128 varints).

Version 2 adds what the save file on disk does not have yet: which character sent it, how long
the session has run, the trades logged since login, and this session's older Desk tape lines (newest first, as
many as fit). The 'cut' number says what was left out: 1 = older tape lines, 2 = more than 80 trades,
4 = the addon did not know yet which trades were new, 8 = the addon could not build this part at all
(its fault is in the save's errorLog under "desk beacon tail"); the ladders are complete in every case.
"""
import glob
import json
import os
import re
import sys
import time

import numpy as np
from PIL import Image

CAL = [7, 0, 4, 2, 1, 3, 5, 6]      # color index = R*4 + G*2 + B
DIRS = [
    r'C:\Program Files (x86)\World of Warcraft\_forever_\Screenshots',
    '/mnt/c/Program Files (x86)/World of Warcraft/_forever_/Screenshots',
]
NAMES = {}


def classify(a):
    """uint8 (..., 3) -> color index 0..7 by a per-channel threshold."""
    b = (a > 127).astype(np.int16)
    return b[..., 0] * 4 + b[..., 1] * 2 + b[..., 2]


def runs_of(line):
    """color index line -> list of (start, length, value). Runs of 1 or 2 pixels (the smear between two
    squares after scaling or compression) are shared out between their neighbours."""
    change = np.flatnonzero(np.diff(line)) + 1
    starts = np.concatenate(([0], change))
    ends = np.concatenate((change, [len(line)]))
    out = []
    carry = 0
    for s, e in zip(starts, ends):
        s, ln, v = int(s), int(e - s), int(line[s])
        if ln <= 2 and out:
            half = ln // 2
            ps, pl, pv = out[-1]
            out[-1] = (ps, pl + half, pv)
            carry = ln - half
            continue
        s, ln = s - carry, ln + carry
        carry = 0
        if out and out[-1][2] == v:
            ps, pl, pv = out[-1]
            out[-1] = (ps, pl + ln, pv)
        else:
            out.append((s, ln, v))
    return out


def find_header(idx):
    """Find the calibration row. Returns (x0, y_top, y_bottom, pitch_x, cols) or None."""
    h, w = idx.shape
    best = None
    y = 0
    while y < min(h, 700):
        rs = runs_of(idx[y])
        found = None
        for i in range(len(rs)):
            s, ln, v = rs[i]
            if v != CAL[0] or ln < 3 or ln > 40:
                continue
            k, lens = 0, []
            while i + k < len(rs):
                s2, l2, v2 = rs[i + k]
                if v2 != CAL[k % 8] or abs(l2 - ln) > max(2, ln * 0.35):
                    break
                lens.append(l2)
                k += 1
            if k >= 24:
                found = (s, k, float(np.mean(lens)))
                break
        if found:
            if best is None:
                best = [found[0], y, y, found[2], found[1]]
            elif abs(found[0] - best[0]) <= 2:
                best[2] = y
                if found[1] > best[4]:
                    best[3], best[4] = found[2], found[1]
            else:
                break
        elif best is not None:
            break
        y += 1
    if best is None:
        return None
    return tuple(best)


def read_block(arr, x0, ytop, cell_h, px, py, cols):
    """Read the squares with this geometry. Returns (data dict, None) or (None, reason)."""
    # color calibration from row 0
    yc = ytop + cell_h / 2.0
    m = max(1, int(min(px, py) / 2) - 1)

    def patch(cx_, cy_):
        x1 = int(round(cx_ - m / 2.0))
        y1 = int(round(cy_ - m / 2.0))
        return arr[y1:y1 + m, x1:x1 + m].reshape(-1, 3).astype(np.float64).mean(0)

    cal_sum = np.zeros((8, 3))
    cal_n = np.zeros(8)
    for c in range(cols):
        v = CAL[c % 8]
        cal_sum[v] += patch(x0 + (c + 0.5) * px, yc)
        cal_n[v] += 1
    cal = cal_sum / np.maximum(cal_n, 1)[:, None]
    per = cols - 1
    margin = [1e9]

    def cell(k):
        """k = 0-based data cell number -> color index."""
        r = k // per + 1
        c = k % per + 1
        p = patch(x0 + (c + 0.5) * px, ytop + (r + 0.5) * py)
        if p.shape != (3,) or np.isnan(p).any():
            raise IndexError('outside the picture')
        d = ((cal - p) ** 2).sum(1)
        o = np.argsort(d)
        margin[0] = min(margin[0], float(d[o[1]] ** 0.5 - d[o[0]] ** 0.5))
        return int(o[0])

    def read_bytes(first, count):
        """bytes number first .. first+count-1 (0-based); 3 bytes = 8 cells."""
        out = []
        g0 = first // 3
        g1 = (first + count - 1) // 3
        for g in range(g0, g1 + 1):
            v = 0
            for j in range(8):
                v = v * 8 + cell(g * 8 + j)
            out += [(v >> 16) & 255, (v >> 8) & 255, v & 255]
        off = first - g0 * 3
        return out[off:off + count]

    max_rows = (arr.shape[0] - ytop) / py - 1
    try:
        head = read_bytes(0, 10)
    except IndexError:
        return None, 'the block is cut off'
    if head[0] != 67 or head[1] != 68:
        return None, 'block found but the header is wrong (%s)' % head[:3]
    if head[2] not in (1, 2):
        return None, 'beacon version %d is newer than this script' % head[2]
    n = head[3] * 65536 + head[4] * 256 + head[5]
    need_rows = ((10 + n + 2) // 3 * 8) / per + 1
    if need_rows > max_rows:
        return None, 'the block is cut off (needs %d rows)' % need_rows
    body = read_bytes(10, n)
    a, b = 1, 0
    for x in body:
        a = (a + x) % 65521
        b = (b + a) % 65521
    if [b >> 8, b & 255, a >> 8, a & 255] != head[6:10]:
        return None, 'checksum does not match (the picture is damaged or cropped)'
    try:
        out = parse_payload(body, head[2])
    except IndexError:
        return None, 'the payload ends early (version %d)' % head[2]
    out['decode'] = {'cols': cols, 'cell_px': round(px, 2), 'row_px': round(py, 2), 'origin': [int(x0), int(ytop)],
                     'bytes': n + 10, 'color_margin': round(margin[0], 1)}
    return out, None


KINDS = {0: 'b', 1: 's', 2: 'x', 3: 'c'}


def parse_payload(body, version):
    """The checked payload bytes -> dict. Raises IndexError when the bytes run out."""
    pos = [0]

    def vi():
        v, sh = 0, 0
        while True:
            x = body[pos[0]]
            pos[0] += 1
            v |= (x & 127) << sh
            if x < 128:
                return v
            sh += 7

    def text():
        return bytes(vi() & 255 for _ in range(vi())).decode('utf-8', 'replace')

    t = vi()
    out = {'version': version, 'time': t, 'gold_copper': vi(), 'since_full_pass_s': vi(), 'playbook': vi(), 'items': []}
    for _ in range(vi()):
        it = {'id': vi(), 'bags': vi(), 'age_s': vi(), 'listed': vi()}
        r2 = vi()
        it['rows_read'], it['partial'] = r2 // 2, bool(r2 & 1)
        it['mine'] = [[vi(), vi()] for _ in range(vi())]
        steps, prev = [], 0
        for _ in range(vi()):
            prev += vi()
            steps.append([prev, vi()])
        it['steps'] = steps
        if it['id'] in NAMES:
            it['name'] = NAMES[it['id']]
        out['items'].append(it)
    if version < 2:
        return out
    out['char_key'] = text()
    out['acct_tag'] = vi()
    out['session_s'] = vi()
    out['trades'] = []
    for _ in range(vi()):
        tms = t * 1000 - vi()
        tr = {'tms': tms, 't': tms / 1000.0, 'k': KINDS.get(vi(), '?')}
        tr['id'] = vi()
        if tr['id'] == 0:
            tr['name'] = text()
        elif tr['id'] in NAMES:
            tr['name'] = NAMES[tr['id']]
        tr['q'] = vi()
        fl = vi()
        for bit, f in ((1, 'p'), (2, 'net'), (4, 'cut'), (8, 'dep')):
            tr[f] = vi() if fl & bit else None
        tr['est'] = bool(fl & 16)
        out['trades'].append(tr)
    out['history'] = []
    for _ in range(vi()):
        h = {'id': vi(), 'age_s': vi(), 'listed': vi(), 'mine_qty': vi()}
        h['t'] = t - h['age_s']
        r2 = vi()
        h['rows_read'], h['partial'] = r2 // 2, bool(r2 & 1)
        h['mine'] = [[vi(), vi()] for _ in range(vi())]
        steps, prev = [], 0
        for _ in range(vi()):
            prev += vi()
            steps.append([prev, vi()])
        h['steps'] = steps
        out['history'].append(h)
    out['cut'] = vi()
    return out


def decode(path):
    """Returns (data dict, None) or (None, reason)."""
    try:
        im = Image.open(path).convert('RGB')
    except Exception as e:      # noqa: BLE001
        return None, 'cannot open: %s' % e
    W, H = im.size
    arr = np.asarray(im.crop((0, 0, min(W, 2600), min(H, 2200))))
    idx = classify(arr)
    hd = find_header(idx)
    if hd is None:
        return None, 'no beacon in this picture'
    x0, ytop, ybot, px, cols = hd
    cell_h = ybot - ytop + 1
    # row timing down column 0: white, black, white, ... gives the row pitch
    cx = int(round(x0 + px / 2))
    want, lens = 7, []
    for s, ln, v in runs_of(idx[ytop:, cx]):
        if v != want or abs(ln - px) > max(2, px * 0.35):
            break
        lens.append(ln)
        want = 0 if want == 7 else 7
    py = float(np.mean(lens)) if len(lens) >= 3 else px
    tries, seen = [], set()
    for c_ in (cols, 200):
        for p_ in (py, px):
            if (c_, round(p_, 3)) not in seen:
                seen.add((c_, round(p_, 3)))
                tries.append((c_, p_))
    out, why = None, None
    for c_, p_ in tries:
        out, why = read_block(arr, x0, ytop, cell_h, px, p_, c_)
        if out:
            break
    if not out:
        return None, why
    out['file'] = os.path.basename(path)
    return out, None


def coins(c):
    if c >= 10000:
        return ('%.2fg' if c % 100 == 0 else '%.4fg') % (c / 10000.0)
    if c >= 100:
        return '%.2fs' % (c / 100.0)
    return '%dc' % c


def load_names():
    """Item names from the addon's own MarketData.lua and Notes.lua, when this file sits in the repository."""
    here = os.path.dirname(os.path.abspath(__file__))
    addon = os.path.join(here, '..', 'addon', 'ClaudeCompanion')
    for f, pat in (('MarketData.lua', r'\["(\d+)"\] = \{ n = "([^"]+)"'), ('Notes.lua', r'\[(\d+)\] = "([^"]+)"')):
        try:
            text = open(os.path.join(addon, f), encoding='utf-8').read()
        except OSError:
            continue
        for k, v in re.findall(pat, text):
            NAMES.setdefault(int(k), v)


def main(argv):
    args = [a for a in argv if not a.startswith('--')]
    opt = {}
    i = 0
    while i < len(argv):
        if argv[i] in ('--dir', '--json', '--latest'):
            if i + 1 < len(argv) and not argv[i + 1].startswith('--'):
                opt[argv[i]] = argv[i + 1]
                if argv[i + 1] in args:
                    args.remove(argv[i + 1])
                i += 1
            else:
                opt[argv[i]] = None
        elif argv[i].startswith('--'):
            opt[argv[i]] = True
        i += 1
    load_names()
    files = list(args)
    if not files:
        d = opt.get('--dir')
        if not d:
            for cand in DIRS:
                if os.path.isdir(cand):
                    d = cand
                    break
        if not d:
            print('No Screenshots folder found; pass --dir.')
            return 2
        allf = [f for f in glob.glob(os.path.join(d, '*')) if f.lower().endswith(('.jpg', '.jpeg', '.png', '.tga'))]
        allf.sort(key=os.path.getmtime, reverse=True)
        files = allf[:int(opt.get('--latest') or 6)]
    found = []
    for f in files:
        data, why = decode(f)
        if data:
            data['file_time'] = int(os.path.getmtime(f))
            found.append(data)
            if '--all' not in opt:
                break
        elif len(files) == 1:
            print('%s: %s' % (os.path.basename(f), why))
    if not found:
        print('No beacon in %d picture(s).' % len(files))
        return 1
    if opt.get('--json'):
        json.dump(found if '--all' in opt else found[0], open(opt['--json'], 'w'), indent=1)
    if '--quiet' not in opt:
        for data in found:
            age = time.time() - data['time']
            print('%s  taken %s  (%d min ago)  gold %s  %d items  last full pass %d s before  [%s px squares, color margin %s]' % (
                data['file'], time.strftime('%a %b %d %H:%M:%S', time.localtime(data['time'])), age / 60, coins(data['gold_copper']),
                len(data['items']), data['since_full_pass_s'], data['decode']['cell_px'], data['decode']['color_margin']))
            for it in data['items']:
                steps = '  '.join('%s x%d' % (coins(p), q) for p, q in it['steps'][:6])
                mine = (' | MINE ' + ', '.join('%d at %s' % (q, coins(p)) for p, q in it['mine'])) if it['mine'] else ''
                print('  %-30s bags %-4d listed %-6d age %3ds%s | %s%s' % (
                    (it.get('name') or ('item %d' % it['id']))[:30], it['bags'], it['listed'], it['age_s'], '+' if it['partial'] else ' ', steps, mine))
            if data.get('version', 1) >= 2:
                cut = data.get('cut') or 0
                left = [w for bit, w in ((1, 'older tape lines left out for size'), (2, 'more than 80 trades, the oldest left out'),
                                         (4, 'the addon did not know yet which trades were new'),
                                         (8, 'THE ADDON COULD NOT BUILD THE TRADES AND TAPE PART, see errorLog "desk beacon tail"')) if cut & bit]
                print('  from %s (account tag %s), %d min into the session; %d trade(s) since login, %d older tape line(s)%s' % (
                    data.get('char_key') or '?', data.get('acct_tag') or '?', (data.get('session_s') or 0) / 60,
                    len(data['trades']), len(data['history']), ('; ' + '; '.join(left)) if left else ''))
                what = {'b': 'bought', 's': 'sold', 'x': 'expired', 'c': 'cancelled'}
                for tr in data['trades']:
                    print('    %s  %-9s %-5d %-30s %s%s' % (
                        time.strftime('%a %H:%M:%S', time.localtime(tr['t'])), what.get(tr['k'], tr['k']), tr['q'],
                        (tr.get('name') or ('item %d' % tr['id']))[:30],
                        ('for ' + coins(tr['p'])) if tr['p'] is not None else '',
                        (', net ' + coins(tr['net'])) if tr['net'] is not None else ''))
                if data['history']:
                    oldest = max(h['age_s'] for h in data['history'])
                    print('    tape lines reach back %d min' % (oldest / 60))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
