"""Données de la version Android : القطامي découpé en 60 hizbs, et mesures (octets, voix, volume) des fichiers écoutés en ligne."""
import json,os,subprocess,sys,time,urllib.request,concurrent.futures as cf
import numpy as np
src=open('outils/decoupe.py').read()
exec(src[src.index('BR1='):src.index('starts=')])   # head(), frames()
UA={'User-Agent':'Mozilla/5.0 (hizb, usage personnel)'}
Q=json.load(open('Resources/quran.json'));N=[0]*114
for h in Q['hizbs']:
    for p in h['parts']:N[p['s']-1]=max(N[p['s']-1],p['b'])
os.makedirs('sortie',exist_ok=True)
def get(u,tries=6):
    for i in range(tries):
        try:return urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=180).read()
        except Exception as e:
            if i==tries-1 or getattr(e,'code',0)==404:raise
            time.sleep(2+4*i)
def pcm(d,r):
    raw=subprocess.run(['ffmpeg','-v','error','-i','pipe:0','-ac','1','-ar',str(r),'-f','s16le','-'],input=d,capture_output=True).stdout
    return np.frombuffer(raw,'<i2').astype(np.float32)/32768
def env(d):
    x=pcm(d,8000);n=len(x)//80;return 10*np.log10((x[:n*80].reshape(n,80)**2).mean(1)+1e-10)
def voice(d):
    x=pcm(d,16000);n=len(x)//320;e=(x[:n*320].reshape(n,320).astype(np.float64)**2).mean(1);ref=np.sort(e)[int((n-1)*.9)]
    v=e[e>ref/316];on=np.where(e>ref/3162)[0]
    return max(0,on[0]*.02-.12),min(n*.02,(on[-1]+1)*.02+.35),float(10*np.log10(v.mean()))
def corr(e,p,i0,i1):
    n=len(p);i0=max(0,i0);i1=min(len(e)-n,i1)
    if i1<=i0 or p.std()<1e-6:return -1,0
    w=np.lib.stride_tricks.sliding_window_view(e[i0:i1+n],n);w=w-w.mean(1,keepdims=True);q=p-p.mean()
    c=(w@q)/(np.sqrt((w*w).sum(1)*(q*q).sum())+1e-6);j=int(c.argmax());return float(c[j]),i0+j
def qatami(s,url=None):
    d=get(url or f'https://cdn.mp3quran.net/audio/nasser-qatami/r1/{s:03d}.mp3')
    t={int(v['ayah']):(v['start_time']/1000,v['end_time']/1000) for v in json.loads(get(f'https://www.mp3quran.net/api/v3/ayat_timing?surah={s}&read=86'))}
    pos,last,rates,sk=frames(d);e=env(d);k=np.convolve(e,np.ones(7)/7,'same');top=np.percentile(e,90);E=np.clip(e-top,-45,None)
    a,b,lev=voice(d);m=[0.0];rows=[]
    def ay(x):
        try:return env(get(f'https://everyayah.com/data/Nasser_Alqatami_128kbps/{s:03d}{x:03d}.mp3'))
        except Exception:return None
    with cf.ThreadPoolExecutor(5) as ex:V=list(ex.map(ay,range(1,N[s-1]+1)))
    st=a;L=len(k)/100
    for x in range(2,N[s-1]+1):
        g=t[x][0] if x in t else None;c=(-1,0);pv=V[x-2];dur=5.
        if pv is not None:
            on=np.where(pv>np.percentile(pv,90)-25)[0];dur=(on[-1]-on[0]+1)/100+.4
        chain=st+dur
        if V[x-1] is not None:
            v=V[x-1];tp=np.percentile(v,90);on=np.where(v>tp-25)[0];p=np.clip(v[on[0]:on[0]+600]-tp,-45,None)
            for q in ([g] if g is not None else [])+[chain]:
                if q>L:continue
                c2=corr(E,p,int(q*100)-400,int(q*100)+400)
                if c2[0]>c[0]+.03 and c2[1]/100>st+.5:c=c2
        ok=c[0]>.85;at=c[1]/100 if ok else (g if g is not None and st+.5<g<L-1 and abs(g-chain)<20 else chain)
        at=min(at,L-.5)
        i0,i1=(int(at*100)-45,int(at*100)+1) if ok else (int(at*100)-80,int(at*100)+80)
        i0=min(max(int(m[-1]*100)+20,i0),len(k)-2);z=k[i0:max(min(i1,len(k)),i0+1)];n=round((i0+int(z.argmin()))/100,2);st=max(at,n)
        rows.append([s,x,g,round(c[0],3),n,ok,round(float(top-z.min()),1)]);m.append(n)
    if t and max(v[1] for v in t.values())>L+3:print('RAPPORT sourate',s,'repères jusqu\'à',max(v[1] for v in t.values()),'fichier',round(L,1),flush=True)
    f=1152/next(iter(rates))[0]
    return s,dict(marks=m,pos=pos,last=last,rates=rates,skipped=sk,first=a,stop=b,level=lev,size=len(d),f=f,missing=[x for x in range(1,N[s-1]+1) if x not in t]),rows
def run_qatami():
    D={};log=[]
    with cf.ThreadPoolExecutor(4) as ex:
        for s,o,r in ex.map(qatami,range(1,115)):D[s]=o;log+=r
    fm={}
    for s,o in D.items():
        key=tuple(sorted(o['rates']));fm.setdefault(str(key),[]).append(s)
    print('RAPPORT formats',{k:(len(v),v[:12]) for k,v in fm.items()})
    out=[]
    for h in Q['hizbs']:
        parts=[];marks=[];t=0.0
        for p in h['parts']:
            o=D[p['s']];M=o['marks'];f=o['f'];P=o['pos']
            x=o['first'] if p['a']==1 else M[p['a']-1];y=o['stop'] if p['b']==len(M) else M[p['b']]
            i=max(0,int(x/f));j=min(len(P),int(round(y/f)));bi=P[i];bj=P[j] if j<len(P) else o['last']
            parts.append({'s':p['s'],'from':bi,'to':bj,'size':o['size']})
            for a in range(p['a'],p['b']+1):marks.append(round(t+(0 if a==p['a'] else M[a-1]-i*f),3))
            t+=(j-i)*f
        out.append(dict(parts=parts,marks=marks,length=round(t,3)))
    json.dump(dict(base='https://cdn.mp3quran.net/audio/nasser-qatami/r1/',level=round(float(np.median([o['level'] for o in D.values()])),2),hizbs=out),open('sortie/qatami.json','w'),separators=(',',':'),default=float)
    json.dump(log,open('sortie/controle_qatami.json','w'),default=float)
    print('RAPPORT sans repère',{s:o['missing'] for s,o in D.items() if o['missing']},'octets hors trames',sorted(((o['skipped'],s) for s,o in D.items()),reverse=True)[:5])
    ok=[r for r in log if r[5]];sh=[abs(r[4]-r[2]) for r in log if r[2] is not None];print('RAPPORT non confirmées',[(r[0],r[1],r[2],r[3],r[4]) for r in log if not r[5]][:60])
    print('RAPPORT ayas',len(log),'confirmées',len(ok),'écart repère p50/95/99/max',np.percentile(sh,[50,95,99,100]).round(2),'creux p1/p5/p50',np.percentile([r[6] for r in log],[1,5,50]))
    st={(h['parts'][0]['s'],h['parts'][0]['a']) for h in Q['hizbs']}
    for r in log:
        if (r[0],r[1]) in st:print('RAPPORT début de hizb',r)
    for n,h in enumerate(out,1):
        if any(b<=a for a,b in zip(h['marks'],h['marks'][1:])) or h['marks'][-1]>=h['length']:print('RAPPORT PROBLÈME hizb',n)
    for n in (1,30,60):
        d=b''
        for p in out[n-1]['parts']:
            r=urllib.request.Request(f"https://cdn.mp3quran.net/audio/nasser-qatami/r1/{p['s']:03d}.mp3",headers={**UA,'Range':f"bytes={p['from']}-{p['to']-1}"})
            with urllib.request.urlopen(r,timeout=180) as q:c=q.status;d+=q.read()
        print('RAPPORT hizb',n,'code',c,'octets',len(d),'prévu',out[n-1]['length'],'réel',round(len(env(d))/100,2))
def run_q75():
    out={}
    for u in ('https://download.quranicaudio.com/quran/nasser_bin_ali_alqatami/075.mp3','https://server6.mp3quran.net/qtm/075.mp3','https://cdn.mp3quran.net/audio/nasser-qatami/r1/075.mp3'):
        try:s,o,r=qatami(75,u)
        except Exception as x:print('RAPPORT',u,repr(x)[:150]);continue
        o['rates']={str(k):v for k,v in o['rates'].items()};o['rows']=r;f=o['f'];P=o['pos'];i=int(o['first']/f);j=min(len(P),int(round(o['stop']/f)))
        o['from']=P[i];o['to']=P[j] if j<len(P) else o['last'];o['t0']=i*f;o['dur']=(j-i)*f;del o['pos'];out[u]=o
        print('RAPPORT',u,o['size'],o['rates'],'confirmées',sum(x[5] for x in r),'/',len(r),'durée',o['dur'],[x for x in r if not x[5]],flush=True)
    json.dump(out,open('sortie/q75.json','w'),default=float)
def entier(d):
    open('/tmp/e%d'%id(d),'wb').write(d);n='/tmp/e%d'%id(d)
    global pcm;old=pcm
    raw=subprocess.run(['ffmpeg','-v','error','-i',n,'-vn','-ac','1','-ar','16000','-f','s16le','-'],capture_output=True).stdout;os.remove(n)
    x=np.frombuffer(raw,'<i2').astype(np.float32)/32768;k=len(x)//320;e=(x[:k*320].reshape(k,320).astype(np.float64)**2).mean(1);ref=np.sort(e)[int((k-1)*.9)]
    v=e[e>ref/316];on=np.where(e>ref/3162)[0]
    return max(0,on[0]*.02-.12),min(k*.02,(on[-1]+1)*.02+.35),float(10*np.log10(v.mean())),k*.02
def media(job):
    key,url,times=job
    try:d=get(url)
    except Exception as x:return key,dict(err=repr(x)[:80])
    pos,last,rates,sk=frames(d)
    if not rates or len(pos)*417<len(d)*.2:
        try:a,b,l,n=entier(d)
        except Exception as x:return key,dict(err='illisible '+d[:24].hex()+' %d'%len(d)+repr(x)[:60])
        return key,dict(size=len(d),mp4=True,start=round(a,2),end=round(b,2),level=round(l,2),dur=round(n,2),sk=0,cbr=False)
    r=max(rates,key=rates.get);f=1152/r[0] if r[0]>=32000 else 576/r[0];a,b,l=voice(d)
    o=dict(size=len(d),sr=r[0],ch=r[2],br=r[1],cbr=len(rates)==1,a=pos[0],b=last,n=len(pos),f=f,start=round(a,2),end=round(min(b,len(pos)*f),2),level=round(l,2),sk=sk)
    if not o['cbr']:o['rates']={str(k):v for k,v in rates.items()};o['toc']=[pos[int(i/f)] for i in range(0,int(len(pos)*f),5)]
    return key,o
def run_media():
    H=json.load(open('Resources/haram.json'));K=json.load(open('Resources/dakheel.json'));J=[]
    for x in H['surahs']:J.append(('h:%d'%x['s'],H['base']+x['file'],[]))
    for x in K['items']:
        if x.get('r'):J.append((x['u'],K['base']+x['u']+'.mp3',[]))
    J+=[('dossari:%d'%s,f'https://download.quranicaudio.com/quran/yasser_ad-dussary/{s:03d}.mp3',[]) for s in (1,36,55,67,78)]
    part,of=int(sys.argv[2]),int(sys.argv[3]);out={}
    with cf.ThreadPoolExecutor(3) as ex:
        for k,o in ex.map(media,J[part::of]):out[k]=o;print(k,{q:o[q] for q in o if q not in('toc','rates')},flush=True)
    json.dump(out,open(f'sortie/media{part}.json','w'),default=float)
{'qatami':run_qatami,'media':run_media,'q75':run_q75}[sys.argv[1]]()
