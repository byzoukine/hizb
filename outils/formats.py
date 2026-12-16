import json,sys,collections
src=open('outils/decoupe.py').read();exec(src[:src.index("starts={(h")])
for name,S in (('mp3q',A),('qdc',B)):
    c=collections.defaultdict(list)
    def f(s):
        d=req(S[s]['url'])[2];p,l,r,k=frames(d);return s,tuple(sorted(r.items(),key=lambda x:-x[1])[:3]),k,len(p)
    with cf.ThreadPoolExecutor(4) as ex:
        for s,r,k,n in ex.map(f,S):c[tuple(x[0] for x in r)].append((s,k,n))
    for k,v in c.items():print('RAPPORT',name,k,len(v),v[:14] if len(v)<40 else [x for x in v if x[1]>3000][:14],flush=True)
