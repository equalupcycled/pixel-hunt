import numpy as np, glob, json, os, sys
from PIL import Image
from scipy import ndimage as ndi
from multiprocessing import Pool
from seg import SEG, times_for, files_for, R
GAME_WIN={'b6':(46.0,76.0),'b7':(177.6,203.0),'b9':(86.5,165.0)}
def truth_birds(arr, scale):
    # arr: full-res RGB (H,W,3) ; scale px per pt
    H,W,_=arr.shape
    y0=int(64*scale); y1=int(0.69*874*scale)
    a=arr[y0:y1].astype(int); r,g,b=a[...,0],a[...,1],a[...,2]
    m=~((b>r+40)|((r>200)&(g>200)))
    # pause button + HUD
    m[: int((118-64)*scale), int(340*scale):]=False
    m=ndi.binary_opening(m,iterations=1)
    d=ndi.binary_dilation(m,iterations=int(3*scale))
    lab,n=ndi.label(d)
    out=[]
    for i,sl in enumerate(ndi.find_objects(lab)):
        sub=m[sl]&(lab[sl]==i+1)
        cnt=int(sub.sum())
        if cnt<int(60*scale*scale/9*3): continue   # >= ~60 pt^2 of opaque pixels
        ys,xs=np.nonzero(sub)
        out.append([float((xs.min()+sl[1].start)/scale),float((ys.min()+sl[0].start+y0)/scale),float((xs.max()+1+sl[1].start)/scale),float((ys.max()+1+sl[0].start+y0)/scale),cnt])
    return out
def reload_truth(arr,scale):
    c=arr[int(822*scale):int(858*scale), int(272*scale):int(390*scale)].astype(int)
    r,g,b=c[...,0],c[...,1],c[...,2]
    nO=((r>150)&(r-g>60)&(r-b>80)).mean(); nG=((g>100)&(g-r>25)&(g-b>15)).mean(); nS=((r<110)&(g>45)&(g<120)&(b>r+10)).mean()
    return [float(nO),float(nG),float(nS)]
def work(a):
    b,i,f,t,game=a
    im=Image.open(f).convert('RGB')
    scale=im.size[0]/402.0
    res=dict(box=np.asarray(im.resize((67,145),Image.BOX)).tobytes(), nn=np.asarray(im.resize((67,145),Image.NEAREST)).tobytes())
    if game:
        arr=np.asarray(im)
        res['birds']=truth_birds(arr,scale); res['rel']=reload_truth(arr,scale)
    return res
def label_at(b,t):
    for (s,e,l) in SEG[b]:
        if s<=t<=e: return l
    return None
if __name__=='__main__':
    jobs=[];meta=[]
    for b in ['b6','b7','b9','b10','b11']:
        pts=np.array(times_for(b)); fs=files_for(b); n=min(len(pts),len(fs))
        times=set()
        for t in np.arange(0.25,pts[n-1],0.25): times.add(round(float(t),3))
        game=False
        if b in GAME_WIN:
            s,e=GAME_WIN[b]
            for t in np.arange(s,e,0.1): times.add(round(float(t),3))
        for t in sorted(times):
            l=label_at(b,t)
            if l is None: l='gap'
            i=int(min(np.searchsorted(pts[:n],t,side='right')-1,n-1))
            ig = b in GAME_WIN and GAME_WIN[b][0]<=t<=GAME_WIN[b][1]
            bd=min(min(abs(t-s),abs(t-e)) for (s,e,_) in SEG[b])
            jobs.append((b,i,fs[max(i,0)],t,ig)); meta.append(dict(vid=b,t=t,idx=i,label=l,bd=round(float(bd),2),game=ig))
    print(len(jobs),flush=True)
    with Pool(int(sys.argv[1]) if len(sys.argv)>1 else 4) as p: res=p.map(work,jobs,chunksize=8)
    box=b''.join(np.concatenate([np.frombuffer(r['box'],np.uint8).reshape(145,67,3),np.full((145,67,1),255,np.uint8)],axis=2).tobytes() for r in res)
    nn=b''.join(np.concatenate([np.frombuffer(r['nn'],np.uint8).reshape(145,67,3),np.full((145,67,1),255,np.uint8)],axis=2).tobytes() for r in res)
    open('d2_box.bin','wb').write(box); open('d2_nn.bin','wb').write(nn)
    for m,r in zip(meta,res):
        if m['game']: m['birds']=r['birds']; m['rel']=r['rel']
    json.dump(meta,open('d2_labels.json','w'))
    print('done')
