#!/usr/bin/env python3
"""Pick the newest standard iOS simulator runtime and the newest iPhone device type it supports.
Prints one line:  <runtime identifier> <device type identifier> <device name with spaces as _>
Diagnostics go to stderr. Input can be overridden for local tests:
  pick_sim.py [runtimes.json]
  pick_sim.py --fallback-device [devices.json]   (existing available iPhone on the newest standard iOS runtime; prints udid)
Otherwise runs `xcrun simctl list runtimes -j` / `xcrun simctl list devicetypes -j`.
Skips special "variant" runtimes whose identifier has a device suffix, e.g.
com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4.
"""
import json, re, subprocess, sys

STD_RT = re.compile(r'^com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+)(?:-(\d+))?(?:-(\d+))?$')

def load(arg_index, cmd):
    if len(sys.argv) > arg_index:
        with open(sys.argv[arg_index]) as f:
            return json.load(f)
    return json.loads(subprocess.check_output(cmd))

def vtuple(s):
    return tuple(int(x) for x in re.findall(r'\d+', s or ''))

def main():
    rts = load(1, ['xcrun', 'simctl', 'list', 'runtimes', '-j']).get('runtimes', [])
    cands = []
    for r in rts:
        ident = r.get('identifier', '')
        m = STD_RT.match(ident)
        if not m:
            if 'SimRuntime.iOS-' in ident:
                print('skip variant/non-standard runtime:', ident, file=sys.stderr)
            continue
        if r.get('isAvailable') is False:
            print('skip unavailable runtime:', ident, file=sys.stderr)
            continue
        ver = tuple(int(x) for x in m.groups() if x is not None)
        cands.append((ver, ident, r))
    if not cands:
        print('no standard iOS runtime found', file=sys.stderr)
        return 2
    cands.sort(key=lambda c: c[0])
    _, rt_id, rt = cands[-1]

    types = rt.get('supportedDeviceTypes') or []
    if not types:
        types = load(2, ['xcrun', 'simctl', 'list', 'devicetypes', '-j']).get('devicetypes', [])
    iph = [t for t in types if (t.get('productFamily') == 'iPhone') or str(t.get('name', '')).startswith('iPhone')]
    if not iph:
        print('no iPhone device type for runtime', rt_id, file=sys.stderr)
        return 3

    def key(t):
        n = t.get('name', '')
        m = re.search(r'iPhone (\d+)', n)
        gen = int(m.group(1)) if m else 0
        # within a generation prefer "Pro" (6.3"), then "Pro Max", then the base model
        if re.search(r'\bPro$', n):
            pref = 3
        elif 'Pro Max' in n:
            pref = 2
        elif re.fullmatch(r'iPhone \d+', n):
            pref = 1
        else:
            pref = 0   # Air, e, Plus, SE ...
        return (gen, pref)

    iph.sort(key=key)
    t = iph[-1]
    print(rt_id, t['identifier'], t['name'].replace(' ', '_'))
    print('candidates:', ', '.join(c[1] for c in cands), '| iphones:', ', '.join(x.get('name', '') for x in iph), file=sys.stderr)
    return 0

def fallback():
    if len(sys.argv) > 2:
        with open(sys.argv[2]) as f:
            d = json.load(f)['devices']
    else:
        d = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j']))['devices']
    best = None
    for rt, devs in d.items():
        m = STD_RT.match(rt)
        if not m:
            continue
        ver = tuple(int(x) for x in m.groups() if x is not None)
        for dv in devs:
            n = dv.get('name', '')
            if dv.get('isAvailable') is False or not n.startswith('iPhone'):
                continue
            g = re.search(r'iPhone (\d+)', n)
            key = (ver, int(g.group(1)) if g else 0, 3 if re.search(r'\bPro$', n) else 2 if 'Pro Max' in n else 0)
            if best is None or key > best[0]:
                best = (key, dv['udid'], n, rt)
    if not best:
        print('no existing iPhone simulator', file=sys.stderr)
        return 4
    print(best[1])
    print('fallback device: %s (%s)' % (best[2], best[3]), file=sys.stderr)
    return 0

if __name__ == '__main__':
    sys.exit(fallback() if len(sys.argv) > 1 and sys.argv[1] == '--fallback-device' else main())
