import json,sys,statistics as st
rows=[json.loads(l) for l in open(sys.argv[1]) if l.startswith('{')]
for r in rows:
    if 'error' in r: print('ERR',r)
g={}
for r in rows:
    if r['run']>0 and 'done' in r: g.setdefault((r['photo'],r['out'],r['lib']),[]).append(r)
for k,v in g.items():
    m=lambda f:st.median([r[f] for r in v]); a=st.median([r['peak']-r['base'] for r in v])
    print(*k,f"n={len(v)} open={m('open'):.0f} file={m('file'):.0f} [{min(r['file'] for r in v):.0f}-{max(r['file'] for r in v):.0f}] done={m('done'):.0f} [{min(r['done'] for r in v):.0f}-{max(r['done'] for r in v):.0f}] peak+={a:.0f} size={v[0]['w']}x{v[0]['h']} kB={m('bytes')/1000:.0f}")
