SEG={
 'b11':[(0,2.0,'home'),(3.5,15.0,'blank'),(17.5,29.5,'daily'),(35.0,202.5,'howto')],
 'b6':[(0,4.5,'home'),(4.5,29.8,'blank'),(29.8,46,'daily'),(46,76.5,'game'),(76.5,84.9,'cont'),(84.9,143.7,'results'),
       (143.7,149,'title'),(149.5,155.7,'upgrades'),(156.0,161,'title'),(162,167.6,'credits'),(167.8,175.2,'title')],
 'b7':[(0,3.2,'home'),(3.3,21.1,'blank'),(21.3,33.0,'daily'),(33.1,34.2,'blank'),(34.3,34.95,'title'),(35.0,80.6,'howto'),
       (80.7,177.4,'title'),(177.5,202.9,'game'),(203.0,209.1,'cont')],
 'b9':[(0,2.0,'home'),(2.1,41.1,'blank'),(41.3,76.6,'daily'),(76.8,86.1,'blank'),(86.3,164.6,'game'),(164.8,173.3,'cont'),(173.5,303.1,'results')],
 'b10':[(0,3.4,'home'),(3.5,27.0,'blank'),(27.1,254.8,'daily')],
}

def label_at(b,t):
    for (s,e,l) in SEG[b]:
        if s<=t<=e: return l
    return None
def bdist(b,t): return min(min(abs(t-s),abs(t-e)) for (s,e,_) in SEG[b])
import glob
R='/workspace/pixelhunt-review/'
def times_for(b):
    if b=='b11': return [i/4.0 for i in range(len(glob.glob(R+'b11/full/f_*.png')))]
    if b=='b6': return sorted(float(l.split(',')[0]) for l in open(R+'b6/pts.txt') if l[0].isdigit())
    return [float(x) for x in open(R+f'{b}/mkv/pts.txt').read().split()]
def files_for(b):
    if b=='b11': return sorted(glob.glob(R+'b11/full/f_*.png'))
    if b=='b6': return sorted(glob.glob(R+'b6/pres/p_*.png'))
    return sorted(glob.glob(R+f'{b}/full/f_*.png'))
