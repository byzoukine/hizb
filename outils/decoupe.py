"""Départage les repères douteux avec les fichiers par verset, puis calcule les octets exacts à télécharger pour chaque hizb."""
import json,os,subprocess,time,urllib.request,random,concurrent.futures as cf
import numpy as np
UA={'User-Agent':'Mozilla/5.0 (hizb, usage personnel)'}
A=json.load(open('outils/qdc.json'));B=json.load(open('outils/mp3q.json'));Q=json.load(open('Resources/quran.json'))
R=8000;W=80
def req(u,h={},tries=5):
    for i in range(tries):
        try:
            r=urllib.request.urlopen(urllib.request.Request(u,headers={**UA,**h}),timeout=180);return r.status,dict(r.headers),r.read()
        except Exception:
            if i==tries-1:raise
            time.sleep(2+3*i)
def env(d):
    raw=subprocess.run(['ffmpeg','-v','error','-i','pipe:0','-ac','1','-ar',str(R),'-f','s16le','-'],input=d,capture_output=True,check=True).stdout
    x=np.frombuffer(raw,'<i2').astype(np.float32)/32768;n=len(x)//W
    return 10*np.log10((x[:n*W].reshape(n,W)**2).mean(1)+1e-10)
BR1=[0,32,40,48,56,64,80,96,112,128,160,192,224,256,320];BR2=[0,8,16,24,32,40,48,56,64,80,96,112,128,144,160]
def head(d,i):
    """Longueur, fréquence, débit, canaux d'une trame couche 3, ou None."""
    if i+4>len(d) or d[i]!=255 or d[i+1]&0xE6!=0xE2:return None
    v=(d[i+1]>>3)&3;br=d[i+2]>>4;sr=(d[i+2]>>2)&3
    if v==1 or not 0<br<15 or sr==3:return None
    f=[44100,48000,32000][sr]//{3:1,2:2,0:4}[v];b=(BR1 if v==3 else BR2)[br]
    return (144000 if v==3 else 72000)*b//f+((d[i+2]>>1)&1),f,b,1 if d[i+3]>>6==3 else 2
def frames(d):
    """Position en octets de chaque trame."""
    i=0
    if d[:3]==b'ID3':i=10+((d[6]&127)<<21|(d[7]&127)<<14|(d[8]&127)<<7|(d[9]&127))
    pos=[];rates={};skipped=0;last=i;sync=False
    while i+4<=len(d):
        h=head(d,i)
        if h and not sync:
            n=head(d,i+h[0]);h=h if n and n[1]==h[1] else None
        if h and i+h[0]<=len(d):
            pos.append(i);rates[h[1:]]=rates.get(h[1:],0)+1;i+=h[0];last=i;sync=True;continue
        i+=1;skipped+=1;sync=False
    return pos,last,rates,skipped
starts={(h['parts'][0]['s'],h['parts'][0]['a']) for h in Q['hizbs'] if h['parts'][0]['a']>1}
random.seed(1);log=[]
def find(e,v,g,head):
    """Cherche le début (ou la fin) du verset v dans la sourate e, autour de g secondes."""
    top=np.percentile(v,90);on=np.where(v>top-25)[0];lo=top-45
    if head:p=v[on[0]:on[0]+500]
    else:p=v[max(0,on[-1]-499):on[-1]+1]
    p=np.clip(p,lo,None);n=len(p);p0=(p-p.mean());best=(-1,0)
    i0=max(0,int((g-8)*100)-(0 if head else n));i1=min(len(e)-n,int((g+8)*100)+(0 if head else 0))
    off=np.percentile(e,90)-top
    for i in range(i0,max(i0+1,i1)):
        w=np.clip(e[i:i+n]-off,lo,None)
        if len(w)<n:break
        w=w-w.mean();c=float((w*p0).sum()/(np.sqrt((w*w).sum()*(p0*p0).sum())+1e-9))
        if c>best[0]:best=(c,i)
    return best[0],(best[1] if head else best[1]+n)/100
def verse(s,a):
    return env(req(f'https://everyayah.com/data/Yasser_Ad-Dussary_128kbps/{s:03d}{a:03d}.mp3')[2])
def one(s):
    a,b=A[str(s)],B[str(s)];_,hd,d=req(a['url']);assert len(d)==a['size'],(s,len(d),a['size'])
    pos,last,rates,sk=frames(d);e=env(d);k=np.convolve(e,np.ones(5)/5,'same');m=list((b if a['missing'] else a)['marks'])
    src=b if a['missing'] else a
    same=abs(a['length']-b['length'])<1 and not a['missing'];rows=[]
    for i in range(1,len(m)):
        why=[]
        if (s,i+1) in starts:why.append('hizb')
        if not same or abs(m[i]-b['marks'][i])>.3:why.append('ecart')
        if abs(src['shift'][i])>.6 or src['depth'][i]<12:why.append('doute')
        if not why and random.random()<.03:why.append('temoin')
        if not why:continue
        c1,end=find(e,verse(s,i),m[i],False);c2,st=find(e,verse(s,i+1),m[i],True)
        new=m[i];ok=c1>.85 and c2>.85 and -.3<st-end<6
        if ok:
            x0,x1=int(end*100),max(int(end*100)+1,int(st*100));z=k[x0:x1+1];q=np.where(z<=z.min()+3)[0]
            new=round((x0+q[len(q)//2])/100,2)
        rows.append([s,i+1,'+'.join(why),m[i],b['marks'][i] if same else None,round(c1,3),round(c2,3),round(end,2),round(st,2),new,ok])
        if ok:m[i]=new
    top=np.percentile(e,90);on=np.where(k>top-42)[0]
    return s,dict(marks=m,pos=pos,last=last,rates=rates,skipped=sk,first=max(0,on[0]/100-.35),stop=min(len(e)/100,on[-1]/100+.9),length=len(e)/100,size=len(d)),rows
D={}
with cf.ThreadPoolExecutor(3) as ex:
    for s,o,rows in ex.map(one,range(1,115)):D[s]=o;log+=rows
os.makedirs('sortie',exist_ok=True);json.dump(log,open('sortie/controle.json','w'))
out=[]
for n,h in enumerate(Q['hizbs'],1):
    parts=[];marks=[];t=0.0
    for p in h['parts']:
        o=D[p['s']];M=o['marks'];assert list(o['rates'])==[(44100,128,2)],(p,o['rates'])
        f=1152/44100
        x=o['first'] if p['a']==1 else M[p['a']-1];y=o['stop'] if p['b']==len(M) else M[p['b']]
        i,j=int(x/f),min(len(o['pos']),int(round(y/f)));bi=o['pos'][i];bj=o['pos'][j] if j<len(o['pos']) else o['last']
        parts.append(dict(s=p['s'],from_=bi,to=bj,size=o['size']))
        for a in range(p['a'],p['b']+1):marks.append(round(t+(0 if a==p['a'] else M[a-1]-i*f),3))
        t+=(j-i)*f
    out.append(dict(parts=[{'s':q['s'],'from':q['from_'],'to':q['to'],'size':q['size']} for q in parts],marks=marks,length=round(t,3)))
os.makedirs('sortie',exist_ok=True)
json.dump(dict(base='https://download.quranicaudio.com/quran/yasser_ad-dussary/',hizbs=out),open('sortie/dossari.json','w'),separators=(',',':'))
json.dump(log,open('sortie/controle.json','w'))
# Contrôle : télécharge par plages, réunit, compare la durée réelle.
for n in (1,59,60):
    d=b'';codes=[]
    for p in out[n-1]['parts']:
        c,hd,x=req(f"https://download.quranicaudio.com/quran/yasser_ad-dussary/{p['s']:03d}.mp3",{'Range':f"bytes={p['from']}-{p['to']-1}"});codes.append((c,hd.get('Content-Range') or hd.get('content-range')));d+=x if c==206 else x[p['from']:p['to']]
    open('/tmp/h.mp3','wb').write(d)
    r=subprocess.run(['ffmpeg','-v','warning','-i','/tmp/h.mp3','-f','null','-'],capture_output=True,text=True).stderr
    print('RAPPORT hizb',n,'codes',set(codes),'Mo',round(len(d)/1e6,1),'prévu',out[n-1]['length'],'réel',round(len(env(d))/100,2),'alertes',r.count('\n'),r[:200].replace('\n',' | '))
print('RAPPORT formats',{tuple(o['rates']) for o in D.values()},'octets hors trames',max((o['skipped'],s) for s,o in D.items()))
print('RAPPORT silences début max',max((round(o['first'],2),s) for s,o in D.items()),'fin max',max((round(o['length']-o['stop'],2),s) for s,o in D.items()))
for w in ('temoin','hizb','ecart','doute'):
    r=[x for x in log if w in x[2]];print('RAPPORT',w,len(r),'confirmés',sum(x[-1] for x in r),'corrigés >0.25 s',sum(x[-1] and abs(x[9]-x[3])>.25 for x in r),'>1 s',sum(x[-1] and abs(x[9]-x[3])>1 for x in r))
print('RAPPORT non croissants',[n for n,o in enumerate(out,1) if any(b<=a for a,b in zip(o['marks'],o['marks'][1:])) or o['marks'][-1]>=o['length']],'Mo total',round(sum(p['to']-p['from'] for o in out for p in o['parts'])/1e6))
