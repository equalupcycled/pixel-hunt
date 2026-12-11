import json, subprocess, sys, collections, numpy as np
MERGE={'howto':'panel','upgrades':'panel','credits':'panel'}
def load(tag):
    meta=json.load(open('d2_labels.json'))
    return meta
def run(binf,n):
    out=subprocess.run(['.build/vrun',binf,str(n)],capture_output=True,text=True).stdout.splitlines()
    res=[]
    for l in out:
        t=l.split(); d={'scr':t[1]}
        for kv in t[2:]:
            k,v=kv.split('=',1); d[k]=v
        res.append(d)
    return res
def pt(s):
    if s=='-': return None
    a=s.split(':'); return (float(a[0]),float(a[1]))
WIN={ # finder -> (labels, list of acceptable (cx,cy,tolx,toly) centres)
 'claim':(['daily'],[(183,510,18,14),(183,537,18,14)]),
 'play':(['title'],[(201,517,16,14)]),
 'up':(['title'],[(138,573,16,14)]),
 'how':(['title'],[(252,736,18,14)]),
 'cred':(['title'],[(265,815,20,16)]),
 'cont':(['cont'],[(201,429,16,14)]),
 'no':(['cont'],[(201,494,16,14)]),
}
def score(binf,minbd=0.4,verbose=0,show=True):
    meta=load(None); res=run(binf,len(meta))
    per=collections.defaultdict(lambda:[0,0]); bad=[]; conf=collections.Counter()
    fin=collections.defaultdict(lambda:[0,0]); finbad=collections.defaultdict(list)
    xs=collections.defaultdict(lambda:[0,0])
    for m,d in zip(meta,res):
        if m['bd']<minbd or m['label']=='gap': continue
        truth=MERGE.get(m['label'],m['label']); pred=d['scr']
        per[truth][1]+=1; conf[(truth,pred)]+=1
        if truth==pred: per[truth][0]+=1
        else: bad.append((m['vid'],m['t'],truth,pred))
        if truth!=pred: continue   # finders are judged on frames the classifier got right
        for k,(labs,wins) in WIN.items():
            if m['label'] in labs:
                fin[k][1]+=1
                p=pt(d[k])
                if p and any(abs(p[0]-cx)<=tx and abs(p[1]-cy)<=ty for cx,cy,tx,ty in wins): fin[k][0]+=1
                else: finbad[k].append((m['vid'],m['t'],d[k]))
        if m['label'] in ('daily','results','panel','howto','upgrades','credits') :
            xs[truth][1]+=1
            p=pt(d['x'])
            if p and abs(p[0]-376)<=10 and (abs(p[1]-27)<=10 or abs(p[1]-88)<=10): xs[truth][0]+=1
            else: finbad['x_'+truth].append((m['vid'],m['t'],d['x']))
    tot=sum(v[1] for v in per.values()); ok=sum(v[0] for v in per.values())
    if show:
        print(f'{binf}: screens overall {ok}/{tot} = {100*ok/tot:.2f}%')
        for k,v in sorted(per.items()): print(f'  {k:8s} {v[0]:4d}/{v[1]:4d} {100*v[0]/v[1]:.1f}%')
        print(' confusions:',{k:v for k,v in conf.items() if k[0]!=k[1]})
        for k,v in fin.items(): print(f'  finder {k:6s} {v[0]}/{v[1]} in window')
        for k,v in xs.items(): print(f'  X button on {k:8s} {v[0]}/{v[1]}')
        for k,v in finbad.items(): print('   finder miss',k,len(v),v[:4])
        for b in bad[:verbose]: print('   BAD',b)
    return per,bad,res
if __name__=='__main__':
    for b in ['d2_box.bin','d2_nn.bin']: score(b,verbose=int(sys.argv[1]) if len(sys.argv)>1 else 0)
