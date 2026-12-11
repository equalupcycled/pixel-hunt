import json, numpy as np, collections, subprocess, sys
from score2 import run
meta=json.load(open('d2_labels.json'))
def load(binf):
    res=run(binf,len(meta)); return res
def dist_to_box(p,b):
    dx=max(b[0]-p[0],0,p[0]-b[2]); dy=max(b[1]-p[1],0,p[1]-b[3]); return (dx*dx+dy*dy)**.5
def det(d):
    s=d['bird']
    if s=='-': return None
    x,y,m=s.split(':'); return (float(x),float(y),int(m))
def main(binf):
    res=load(binf)
    G=collections.defaultdict(list)   # vid -> [(t, idx)]
    for i,m in enumerate(meta):
        if m.get('game'): G[m['vid']].append((m['t'],i))
    for v in G: G[v].sort()
    # 1) detection quality
    print('== detection vs hi-res truth (game windows) ==')
    tot=collections.Counter()
    for v,L in G.items():
        c=collections.Counter()
        for t,i in L:
            birds=meta[i]['birds']; d=det(res[i])
            c['frames']+=1
            if birds:
                c['bird_frames']+=1
                if d:
                    c['det']+=1
                    dd=min(dist_to_box((d[0],d[1]),b) for b in birds)
                    c['det_in10']+= dd<=10
                    c['det_in25']+= dd<=25
            else:
                c['empty_frames']+=1
                if d: c['false_pos']+=1
        print(v,dict(c))
        tot.update(c)
    print('ALL',dict(tot))
    print(' recall(det on bird frames) %.1f%%, within hit zone(10pt) %.1f%%, within 25pt %.1f%%, false-pos on empty %.1f%%'%(100*tot['det']/max(1,tot['bird_frames']),100*tot['det_in10']/max(1,tot['bird_frames']),100*tot['det_in25']/max(1,tot['bird_frames']),100*tot['false_pos']/max(1,tot['empty_frames'])))
    # 2) replay of aim: pair (f1,f2) spaced P, tap lands at t2+L ; hit if within hit zone of a bird in the frame at t2+L
    print('== aim replay (hit = tap within 10 pt of the bird sprite box at tap time) ==')
    def nearest(L,t):
        ts=np.array([x[0] for x in L]); k=int(np.abs(ts-t).argmin())
        return (L[k][1] if abs(ts[k]-t)<=0.06 else None)
    import itertools
    out=[]
    for P in (0.5,):
        for lat in (0.45,0.6,0.8,1.0,1.3):
            for scale in (0.0,0.4,0.6,0.75,0.9,1.0):
                n=h=0; hz=0
                for v,L in G.items():
                    for t,i in L:
                        i1=nearest(L,t-P); i3=nearest(L,t+lat)
                        if i1 is None or i3 is None: continue
                        d2=det(res[i]); d1=det(res[i1])
                        if not d2 or not d1: continue
                        truth=meta[i3]['birds']
                        if not truth: continue
                        # tracked bird must exist: the one nearest to d2 earlier
                        # evaluate only when a bird exists at both times (bird not yet gone)
                        if not meta[i]['birds']: continue
                        # aim (same math as Swift aimPoint)
                        dt=P; dx=d2[0]-d1[0]; dy=d2[1]-d1[1]
                        tx,ty=d2[0],d2[1]
                        if dt>0.08 and dt<2.5 and abs(dx)<220 and abs(dy)<160:
                            tx+=max(-90,min(90,dx/dt*lat*scale)); ty+=max(-60,min(60,dy/dt*lat*scale))
                        tx=max(8,min(394,tx)); ty=max(87.4,min(603,ty))
                        n+=1
                        dd=min(dist_to_box((tx,ty),b) for b in truth)
                        h+= dd<=10; hz+= dd<=25
                print(f'  period {P} latency {lat} lead x{scale}: hit {h}/{n} = {100*h/max(1,n):.1f}% (within 25pt: {100*hz/max(1,n):.1f}%)')
if __name__=='__main__': main(sys.argv[1] if len(sys.argv)>1 else 'd2_box.bin')
