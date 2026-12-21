"""Réunit les mesures en qatami.json, dossari.json et media.json pour l'app Android. Arguments : dossier qatami, dossier media/q75."""
import json,glob,sys,collections
A,B=sys.argv[1:3];O='android/app/src/main/assets/';Q=json.load(open('Resources/quran.json'))
q=json.load(open(A+'/qatami.json'));z=json.load(open(B+'/q75.json'))
url=max(z,key=lambda u:(sum(r[5] for r in z[u]['rows']),z[u]['dur']));n=z[url];print('75 :',url,sum(r[5] for r in n['rows']),'/',len(n['rows']),n['dur'])
import statistics
for hi,h in enumerate(q['hizbs']):
    parts=Q['hizbs'][hi]['parts'];M=h['marks'];k=0;t=0;marks=[]
    for i,p in enumerate(h['parts']):
        c=parts[i]['b']-parts[i]['a']+1;st=M[k];en=M[k+c] if k+c<len(M) else h['length'];rel=[x-st for x in M[k:k+c]]
        r=round((p['to']-p['from'])/(en-st)/2000)*2000
        if p['s']==75:
            p.update({'from':n['from'],'to':n['to'],'size':n['size']});rel=[max(0,x-n['t0']) for x in n['marks']];r=round((n['to']-n['from'])/n['dur']/2000)*2000
        if p['s']==89 and i<len(h['parts']):
            j=24-parts[i]['a']
            if 0<=j<c:rel[j]=rel[j+1]-(263.57-243.09)
        p['rate']=float(r);d=(p['to']-p['from'])/r;marks+=[round(t+x,3) for x in rel];t+=d;k+=c
    h['marks']=marks;h['length']=round(t,3)
    assert all(a<b for a,b in zip(marks,marks[1:])) and marks[-1]<t,(hi+1,)
q['other']={'75':url};json.dump(q,open(O+'qatami.json','w'),separators=(',',':'))
print('débits',collections.Counter(p['rate'] for h in q['hizbs'] for p in h['parts']))
m={}
for f in glob.glob(B+'/media*.json'):m.update(json.load(open(f)))
print('illisibles',{k:v['err'] for k,v in m.items() if 'err' in v})
d=json.load(open('Resources/dossari.json'));d['level']=round(statistics.median(v['level'] for k,v in m.items() if k.startswith('dossari')),2);json.dump(d,open(O+'dossari.json','w'),separators=(',',':'))
out={};kinds=collections.Counter()
for k,v in m.items():
    if 'err' in v or k.startswith('dossari'):continue
    o=dict(size=v['size'],start=v['start'],end=v['end'],level=v['level'])
    if v.get('mp4'):o['dur']=v['dur'];kinds['m4a']+=1
    elif v['cbr']:
        fr=144000*v['br']/v['sr'];rate=(v['b']-v['a'])/(v['n']*v['f']);o.update(a=v['a']+round(fr),b=v['b'],rate=round(rate,3));o['dur']=round((v['b']-v['a'])/rate,2);kinds['cbr']+=1
    else:
        o.update(a=v['a'],b=v['b'],toc=v['toc'],times=[round(int(i/v['f'])*v['f'],4) for i in range(0,int(v['n']*v['f']),5)][:len(v['toc'])],dur=round(v['n']*v['f'],2));kinds['vbr']+=1
    out[k]=o
json.dump(out,open(O+'media.json','w'),separators=(',',':'));print(kinds,len(out))
print('niveaux',q['level'],d['level'])
