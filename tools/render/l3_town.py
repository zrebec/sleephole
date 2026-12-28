#!/usr/bin/env python3
"""A town block of level 3 candidates beside shipped buildings (same projection and draw order as demo_town.py).
usage (repo root, after the other l3_*.py): python3 tools/render/l3_town.py out.png [max_width] [wow | plan.json]"""
import json, os, sys
from PIL import Image
W=''
PLAN='''{"cols": 9, "rows": 9, "roadCols": [4], "roadRows": [4], "buildings": [["cand-church-a", 0, 0],
  ["cand-hotel-b", 2, 0],
  ["cand-sporthall-a", 0, 2],
  ["cand-pool-a", 2, 2],
  ["l3-townhall", 5, 0],
  ["l3-hospital", 7, 0],
  ["l3-school", 5, 2],
  ["cand-cinema-b", 7, 2],
  ["l3-police", 0, 5],
  ["cand-post-a", 0, 7],
  ["cand-station-a", 2, 5],
  ["cand-stadium-a", 5, 5]], "cars": [["v-ambulance-se", 6, 4],
  ["v-firetruck-sw", 4, 2],
  ["v-taxi-ne", 4, 7],
  ["v-sedan-se", 1, 4]]}'''
PPU=181.0; HW=0.70710678*PPU; HH=0.35355339*PPU
cat={}
for d in ('assets/sprites',*('build/l3-candidates/'+k for k in ('sport','civic','park','castle','observatory'))):
    p=os.path.join(W,d,'catalog.json')
    if os.path.exists(p):
        for e in json.load(open(p)): e['_p']=os.path.join(W,d,e['file']); cat[e['id']]=e
WOW='''{"cols": 9, "rows": 9, "roadCols": [4], "roadRows": [4], "buildings": [["cand-castle-ba-a", 0, 0],
  ["l3-townhall", 5, 0],
  ["l4-sky-a-0", 7, 0],
  ["l2-library-b", 5, 2],
  ["cand-observatory", 7, 2],
  ["l3-hospital", 0, 5],
  ["cand-church-a", 2, 5],
  ["cand-pool-a", 0, 7],
  ["cand-cinema-b", 2, 7],
  ["cand-park", 5, 5]], "cars": [["v-taxi-se", 6, 4],
  ["v-sedan-sw", 4, 2],
  ["v-ambulance-ne", 4, 7]]}'''   # castle, amusement park, observatory: python3 tools/render/l3_town.py out.png 2000 wow
out=sys.argv[1]; maxw=int(sys.argv[2]) if len(sys.argv)>2 else 2000
arg=sys.argv[3] if len(sys.argv)>3 else ''
plan=json.loads(WOW if arg=='wow' else PLAN) if arg in ('','wow') else json.load(open(arg))
C,R=plan['cols'],plan['rows']; rc,rr=set(plan['roadCols']),set(plan['roadRows'])
items=[]
def put(sid,c,r):
    e=cat[sid]; fw,fd=e['footprint']
    items.append(((c+fw-1)+(r+fd-1),0 if e['kind'] in('terrain','road') else 1,sid,c+(fw-1)/2,r+(fd-1)/2))
road={(c,r) for c in range(C) for r in range(R) if c in rc or r in rr}
conn_id={}
for e in cat.values():
    if e['kind']=='road' and e.get('connects') and e['id'].startswith('t-road') and 'crossing' not in e['id']: conn_id[e['connects']]=e['id']
for c in range(C):
    for r in range(R):
        if (c,r) in road:
            k=''.join(d for d,(a,b) in {'N':(0,-1),'E':(1,0),'S':(0,1),'W':(-1,0)}.items() if (c+a,r+b) in road or (c+a in rc and not 0<=r+b<R) or (r+b in rr and not 0<=c+a<C))
            put(conn_id.get(k,'t-road-crossroad-nesw'),c,r)
        else: put('t-grass-a' if (c*7+r*3)%2 else 't-grass-b',c,r)
used={}
for sid,c,r in plan['buildings']:
    fw,fd=cat[sid]['footprint']
    for a in range(fw):
        for b in range(fd):
            assert (c+a,r+b) not in road and (c+a,r+b) not in used,(sid,c,r,used.get((c+a,r+b)))
            used[(c+a,r+b)]=sid
    put(sid,c,r)
for sid,c,r in plan.get('cars',[]): items.append((c+r+.5,2,sid,c,r))
items.sort(key=lambda t:(t[0],t[1]))
xs,ys=[],[]
sc=lambda x,z:((x-z)*HW,(x+z)*HH)
for _,_,sid,x,z in items:
    e=cat[sid]; sx,sy=sc(x,z); w,h=e['size']
    xs+=[sx-e['anchor'][0]*w,sx+(1-e['anchor'][0])*w]; ys+=[sy-(1-e['anchor'][1])*h,sy+e['anchor'][1]*h]
ox,oy=-min(xs)+10,-min(ys)+10
img=Image.new('RGBA',(int(max(xs)-min(xs)+20),int(max(ys)-min(ys)+20)),(0,0,0,0))
for _,_,sid,x,z in items:
    e=cat[sid]; sp=Image.open(e['_p']).convert('RGBA'); sx,sy=sc(x,z)
    img.alpha_composite(sp,(int(round(ox+sx-e['anchor'][0]*sp.width)),int(round(oy+sy-(1-e['anchor'][1])*sp.height))))
if img.width>maxw: img=img.resize((maxw,round(img.height*maxw/img.width)),Image.LANCZOS)
img.save(out); print(out,img.size)
