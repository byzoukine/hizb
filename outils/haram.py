"""Contrôle des 114 sourates du « مصحف الحرم » : fichier présent, MP3 valide, durée cohérente avec la sourate."""
import json,subprocess,urllib.request,concurrent.futures as cf,os,sys,time
P=json.load(open('Resources/haram.json'));Q=json.load(open('outils/qdc.json'))
def one(it):
    u=P['base']+it['file'];p=f"/tmp/{it['s']:03d}.mp3"
    for k in range(4):
        try:
            r=urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':'Mozilla/5.0'}),timeout=300);open(p,'wb').write(r.read());break
        except Exception as e:
            if k==3:return it['s'],repr(e)[:80],0,0,''
            time.sleep(5)
    o=subprocess.run(['ffprobe','-v','error','-show_entries','format=duration,bit_rate:format_tags=title','-of','json',p],capture_output=True,text=True).stdout
    f=json.loads(o).get('format',{});size=os.path.getsize(p);os.remove(p)
    return it['s'],'ok',float(f.get('duration',0)),size,f.get('tags',{}).get('title','')
res=[]
only={int(x) for x in sys.argv[1:]}
with cf.ThreadPoolExecutor(6) as ex:
    for r in ex.map(one,[i for i in P['surahs'] if not only or i['s'] in only]):res.append(r);print('LIGNE',r,flush=True)
tot=sum(r[3] for r in res);print('RAPPORT total Go',round(tot/1e9,2),'durée h',round(sum(r[2] for r in res)/3600,1))
for s,st,d,size,t in res:
    ref=Q[str(s)]['length'];ratio=d/ref if ref else 0
    if st!='ok' or not 0.75<ratio<1.8:print('RAPPORT douteux',s,st,round(d),'s, murattal',round(ref),'s, rapport',round(ratio,2),t)
print('RAPPORT rapports',sorted(round(r[2]/Q[str(r[0])]['length'],2) for r in res if r[2])[::10])
