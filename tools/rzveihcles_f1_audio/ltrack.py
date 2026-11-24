import numpy as np, soundfile as sf
SR=44100
X_ALL,_=sf.read("full.wav")
def local_track(t0,t1,rpm0,hop=128,n=4096,tol=0.05,x=X_ALL):
    """Segue o giro (pente de harmonicos do ciclo = rpm/120) com continuidade a partir de rpm0."""
    a=int(t0*SR); b=int(t1*SR); y=x[max(0,a-n//2):b+n//2]
    NF=16384; df=SR/NF; win=np.hanning(n); K=np.arange(1,31)
    out=[]; r=rpm0
    for i in range(0,b-a,hop):
        seg=y[i:i+n]
        if len(seg)<n: seg=np.pad(seg,(0,n-len(seg)))
        Xl=np.log1p(30*np.abs(np.fft.rfft(seg*win,NF)))
        cands=r*np.linspace(1-tol,1+tol,81)
        c=cands/120.0
        def at(f):
            bb=f/df; b0=np.floor(bb).astype(int); w=bb-b0; b0=np.clip(b0,0,len(Xl)-2); return Xl[b0]*(1-w)+Xl[b0+1]*w
        hits=K[:,None]*c[None]; gaps=(K[:,None]+0.5)*c[None]; v=hits<6000
        sc=((at(np.where(v,hits,1))-at(np.where(v,gaps,1)))*v).sum(0)/v.sum(0)
        j=int(np.argmax(sc)); jj=min(max(j,1),79)
        A,B,C=sc[jj-1],sc[jj],sc[jj+1]; den=A-2*B+C; off=0.5*(A-C)/den if abs(den)>1e-9 else 0
        r=cands[jj]*(1+np.clip(off,-1,1)*(cands[1]/cands[0]-1))
        out.append((t0+i/SR, r, B))
    return np.array(out)

def line_track(t0, t1, rpm0, order=24.0, hop=128, n=4096, tol=0.04, x=X_ALL):
    """Segue o pico mais forte perto de rpm/order (linha dominante) com continuidade; devolve (t, rpm, nivel)."""
    a=int(t0*SR); b=int(t1*SR); y=x[max(0,a-n//2):b+n//2]
    NF=65536; df=SR/NF; win=np.hanning(n); out=[]; f=rpm0/order
    for i in range(0,b-a,hop):
        seg=y[i:i+n]
        if len(seg)<n: seg=np.pad(seg,(0,n-len(seg)))
        X=np.abs(np.fft.rfft(seg*win,NF))
        lo,hi=int(f*(1-tol)/df),int(f*(1+tol)/df)+1
        j=lo+int(np.argmax(X[lo:hi]))
        A,B,C=np.log(X[j-1]+1e-9),np.log(X[j]+1e-9),np.log(X[j+1]+1e-9); den=A-2*B+C
        off=0.5*(A-C)/den if abs(den)>1e-12 else 0
        f=(j+np.clip(off,-1,1))*df
        out.append((t0+i/SR, f*order, X[j]))
    return np.array(out)

def dp_track(t0, t1, r_start, r_end, rmin=4500, rmax=19500, step=20.0, hop=256, n=4096, maxjump=120.0, anchor=600.0, x=X_ALL):
    """Viterbi sobre o pente harmonico (contraste acerto-lacuna); caminho suave ancorado nas pontas."""
    a=int(t0*SR); b=int(t1*SR); y=x[max(0,a-n//2):b+n//2]
    NF=16384; df=SR/NF; win=np.hanning(n); K=np.arange(1,31)
    R=np.arange(rmin,rmax,step); c=R/120.0
    hits=K[:,None]*c[None]; gaps=(K[:,None]+0.5)*c[None]; v=hits<6000
    def idx(f):
        bb=f/df; b0=np.floor(bb).astype(int); return np.clip(b0,0,NF//2-1), bb-np.floor(bb)
    hb,hw=idx(np.where(v,hits,1)); gb,gw=idx(np.where(v,gaps,1))
    frames=list(range(0,b-a,hop)); S=np.zeros((len(frames),len(R)))
    for k,i in enumerate(frames):
        seg=y[i:i+n]
        if len(seg)<n: seg=np.pad(seg,(0,n-len(seg)))
        X=np.log1p(30*np.abs(np.fft.rfft(seg*win,NF)))
        H=X[hb]*(1-hw)+X[np.minimum(hb+1,len(X)-1)]*hw; G=X[gb]*(1-gw)+X[np.minimum(gb+1,len(X)-1)]*gw
        S[k]=((H-G)*v).sum(0)/v.sum(0)
    S=(S-S.mean(1,keepdims=True))/(S.std(1,keepdims=True)+1e-9)
    J=int(maxjump/step)
    S[0]-=((R-r_start)/anchor)**2; S[-1]-=((R-r_end)/anchor)**2
    D=S[0].copy(); back=np.zeros(S.shape,dtype=np.int32)
    for k in range(1,len(S)):
        best=np.full(len(R),-1e18); arg=np.zeros(len(R),dtype=np.int32)
        for s in range(-J,J+1):
            sh=np.roll(D,s)-0.02*abs(s)
            if s>0: sh[:s]=-1e18
            elif s<0: sh[s:]=-1e18
            m=sh>best; best[m]=sh[m]; arg[m]=(np.arange(len(R))-s)[m]
        D=best+S[k]; back[k]=arg
    path=[int(np.argmax(D))]
    for k in range(len(S)-1,0,-1): path.append(back[k][path[-1]])
    path=path[::-1]
    return np.array([(t0+frames[k]/SR, R[p], S[k,p]) for k,p in enumerate(path)])
