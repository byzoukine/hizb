"""Repères de temps de chaque aya dans les sourates complètes de Yasser Ad-Dossari.
Compare deux sources, cale chaque repère sur le creux de silence voisin, et contrôle avec les durées par verset d'EveryAyah."""
import json, subprocess, sys, time, urllib.request, os, concurrent.futures as cf
import numpy as np
UA={'User-Agent':'Mozilla/5.0 (hizb, usage personnel)'}
Q=json.load(open('Resources/quran.json'));N=[0]*114
for h in Q['hizbs']:
    for p in h['parts']:N[p['s']-1]=max(N[p['s']-1],p['b'])
def get(u,binary=False,tries=4):
    for i in range(tries):
        try:
            d=urllib.request.urlopen(urllib.request.Request(u,headers=UA),timeout=120).read();return d if binary else json.loads(d)
        except Exception as e:
            if i==tries-1:raise
            time.sleep(2+3*i)
def qdc(s):
    f=get(f'https://api.qurancdn.com/api/qdc/audio/reciters/97/audio_files?chapter={s}&segments=true')['audio_files'][0]
    return f['audio_url'].replace('//0','/0').replace('//1','/1') if 'http' not in f['audio_url'] else f['audio_url'],{int(v['verse_key'].split(':')[1]):(v['timestamp_from']/1000,v['timestamp_to']/1000) for v in f['verse_timings']}
def mp3q(s):
    t=get(f'https://www.mp3quran.net/api/v3/ayat_timing?surah={s}&read=92')
    return f'https://cdn.mp3quran.net/audio/yasser-dosari/r1/{s:03d}.mp3',{int(v['ayah']):(v['start_time']/1000,v['end_time']/1000) for v in t}
R=8000;W=80 # 10 ms
def energy(path):
    raw=subprocess.run(['ffmpeg','-v','error','-i',path,'-ac','1','-ar',str(R),'-f','s16le','-'],capture_output=True,check=True).stdout
    x=np.frombuffer(raw,'<i2').astype(np.float32)/32768;n=len(x)//W
    return 10*np.log10((x[:n*W].reshape(n,W)**2).mean(1)+1e-10),len(x)/R
def one(src,s):
    url,t=(qdc if src=='qdc' else mp3q)(s);p=f'/tmp/{src}{s:03d}.mp3';open(p,'wb').write(get(url,True));size=os.path.getsize(p)
    e,length=energy(p);os.remove(p)
    k=np.convolve(e,np.ones(9)/9,'same');voice=np.percentile(e,85)
    out=dict(url=url,size=size,length=round(length,2),missing=[a for a in range(1,N[s-1]+1) if a not in t],marks=[0.0],shift=[0.0],depth=[0.0])
    if out['missing']:return s,out
    for a in range(2,N[s-1]+1):
        g=(t[a-1][1]+t[a][0])/2 if abs(t[a][0]-t[a-1][1])<3 else t[a][0]
        i0,i1=max(0,int((g-1.2)*100)),min(len(k),int((g+1.2)*100))
        if i1-i0<5:out['marks'].append(round(g,2));out['shift'].append(9);out['depth'].append(0);continue
        z=k[i0:i1];idx=np.arange(i0,i1)/100
        lo=z.min();quiet=np.where(z<lo+4)[0];j=quiet[np.argmin(abs(idx[quiet]-g))]
        # milieu du creux
        a0=b0=j
        while a0>0 and z[a0-1]<lo+4:a0-=1
        while b0<len(z)-1 and z[b0+1]<lo+4:b0+=1
        m=idx[(a0+b0)//2];out['marks'].append(round(float(m),2));out['shift'].append(round(float(m-g),2));out['depth'].append(round(float(voice-lo),1))
    return s,out
src=sys.argv[1];res={}
with cf.ThreadPoolExecutor(4) as ex:
    for f in cf.as_completed([ex.submit(one,src,s) for s in range(1,115)]):
        try:s,o=f.result();res[s]=o
        except Exception as e:print('ERREUR',repr(e)[:200],flush=True)
os.makedirs('sortie',exist_ok=True);json.dump(res,open(f'sortie/{src}.json','w'))
sh=np.array([x for o in res.values() for x in o['shift'][1:]]);dp=np.array([x for o in res.values() for x in o['depth'][1:]])
bad=[s for s,o in res.items() if o['missing'] or any(b<=a for a,b in zip(o['marks'],o['marks'][1:])) or o['marks'][-1]>=o['length']]
print('RAPPORT',src,'sourates',len(res),'durée h',round(sum(o['length'] for o in res.values())/3600,2),'Mo',round(sum(o['size'] for o in res.values())/1e6),'problèmes',sorted(bad))
print('RAPPORT',src,'décalage médian',np.median(abs(sh)).round(2),'p95',np.percentile(abs(sh),95).round(2),'creux médian',np.median(dp).round(1),'p5',np.percentile(dp,5).round(1),'creux<12dB',int((dp<12).sum()),'/',len(dp))
