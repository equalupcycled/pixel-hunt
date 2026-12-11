import json, numpy as np, subprocess, collections, sys
from score2 import run, pt, WIN, MERGE
meta=json.load(open('d2_labels.json'))
A=np.fromfile('d2_box.bin',np.uint8).reshape(-1,145,67,4)
sel=[i for i,m in enumerate(meta) if m['label']!='gap' and m['bd']>=0.4][::3]
rng=np.random.default_rng(1)
def perturb(a,dy,jit):
    out=np.roll(a,dy,axis=0).copy()
    if dy>0: out[:dy]=a[0:1]
    elif dy<0: out[dy:]=a[-1:]
    if jit:
        n=rng.integers(-jit,jit+1,size=out.shape[:2]+(3,))
        gain=rng.uniform(0.92,1.08)
        out[...,:3]=np.clip(out[...,:3].astype(int)*gain+n,0,255).astype(np.uint8)
    return out
tot=collections.Counter(); ok=collections.Counter()
for dy in [-6,-4,-2,0,2,4,6]:
    for jit in [0,10]:
        P=np.stack([perturb(A[i],dy,jit) for i in sel]); P.tofile('/tmp/pert.bin')
        res=run('/tmp/pert.bin',len(sel))
        c=n=0; f=fn=0
        for i,d in zip(sel,res):
            m=meta[i]; truth=MERGE.get(m['label'],m['label']); n+=1; c+= (d['scr']==truth)
            if d['scr']==truth:
                for k,(labs,wins) in WIN.items():
                    if m['label'] in labs:
                        fn+=1; p=pt(d[k])
                        if p and any(abs(p[0]-cx)<=tx and abs(p[1]-(cy+6*dy))<=ty for cx,cy,tx,ty in wins): f+=1
        print(f'shift {6*dy:+4d} pt jitter {jit:2d}: screens {c}/{n} = {100*c/n:.2f}%  finders {f}/{fn} = {100*f/fn:.2f}%')
