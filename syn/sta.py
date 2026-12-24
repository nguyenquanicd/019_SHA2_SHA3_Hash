"""Pre-layout STA + logic depth of a flattened gscl45nm netlist (Yosys JSON).
usage: sta.py <net.json> <lib> [period_ps=2000] [max_stages=99] [-top N]
NLDM cell delays with slew and pin load, clk-to-q and setup from Liberty; no wire load, no clock
tree. Copied from 017_QSPI_Controller/syn/sta.py (686cbf4), adapted to this top. Stage = every combinational cell on the path, inverters and buffers included. Rise/fall use
the worse arc (pessimistic). Paths between different clocks are reported apart (CDC, max-delay)."""
import sys, re, json, bisect, collections
a=[x for x in sys.argv[1:] if not x.startswith('-')]
N=int(sys.argv[sys.argv.index('-top')+1]) if '-top' in sys.argv else 6
if '-top' in sys.argv: a.remove(str(N))
net,lib=a[0],a[1]; PER=float(a[2]) if len(a)>2 else 2000.; MAXS=int(a[3]) if len(a)>3 else 99
# ---- Liberty
t=re.sub(r'/\*.*?\*/','',open(lib,errors='replace').read(),flags=re.S).replace('\\\n',' ').replace('\\\r\n',' ')
tok=re.findall(r'"[^"]*"|[\w.+\-\[\]!*\']+|[(){}:;,]',t); i=0
def group():
    global i
    g={'attr':{},'sub':[]}
    while tok[i]!='}':
        if tok[i]==';': i+=1; continue
        n=tok[i]; i+=1
        if tok[i]==':':
            i+=1; v=[]
            while tok[i]!=';' : v.append(tok[i]); i+=1
            g['attr'][n]=' '.join(v).strip('"'); i+=1
        elif tok[i]=='(':
            i+=1; ar=[]
            while tok[i]!=')':
                if tok[i]!=',': ar.append(tok[i].strip('"'))
                i+=1
            i+=1
            if i<len(tok) and tok[i]=='{':
                i+=1; s=group(); s['type']=n; s['arg']=ar; g['sub'].append(s); i+=1
            else: g['attr'][n]=ar
        else: raise SystemExit('parse '+n+' '+tok[i])
    return g
i=tok.index('{')+1; L=group()
fl=lambda s:[float(x) for x in re.split(r'[ ,]+',s.strip()) if x]
tpl={s['arg'][0]:s for s in L['sub'] if s['type'].endswith('template')}
def tab(s):
    T=tpl.get(s['arg'][0]) if s['arg'] else None
    ix=[]
    for k in ('index_1','index_2'):
        v=s['attr'].get(k) or (T and T['attr'].get(k))
        if v: ix.append(fl(' '.join(v)))
    var=[T['attr'].get('variable_%d'%n,'') for n in (1,2)] if T else ['','']
    return var,ix,[fl(r) for r in s['attr']['values']]
def lut(T,slew,load):
    var,ix,V=T
    if not ix: return V[0][0]
    v=[slew if ('transition' in x or 'related_pin' in x or 'constrained' in x) else load for x in var]
    if len(ix)==1: V=[V[0]]; ix=[[0.],ix[0]]; v=[0,v[0]]
    if len(V)==1 and len(ix[0])>1: n=len(ix[1]); V=[V[0][k:k+n] for k in range(0,len(V[0]),n)]
    def f(X,x):
        if len(X)==1: return 0,0.
        k=min(max(bisect.bisect_right(X,x)-1,0),len(X)-2); return k,(x-X[k])/(X[k+1]-X[k])
    p,u=f(ix[0],v[0]); q,w=f(ix[1],v[1]); g=lambda r:V[r][q]*(1-w)+(V[r][q+1]*w if w else 0)
    return g(p)*(1-u)+(g(p+1)*u if u else 0)
C={}
for c in L['sub']:
    if c['type']!='cell': continue
    d={'cap':{},'arc':[],'setup':[],'ff':any(s['type']=='ff' for s in c['sub']),'out':set(),'area':float(c['attr'].get('area',0))}
    for s in c['sub']:
        if s['type']=='ff': d['clk']=re.findall(r'\w+',s['attr']['clocked_on'])[0]
    for p in c['sub']:
        if p['type']!='pin': continue
        P=p['arg'][0]; d['cap'][P]=float(p['attr'].get('capacitance',0))
        if p['attr'].get('direction')=='output': d['out'].add(P)
        for m in p['sub']:
            if m['type']!='timing': continue
            tt=m['attr'].get('timing_type','combinational'); r=m['attr']['related_pin'].split()
            sub={s['type']:tab(s) for s in m['sub']}
            if tt.startswith('setup'): d['setup'].append((P,sub))
            elif 'combinational' in tt or tt.endswith('_edge'):
                for q in r: d['arc'].append((q,P,sub))
    C[c['arg'][0]]=d
# ---- Netlist
m=json.load(open(net))['modules']; m=next(v for k,v in m.items() if k.endswith('m_vlsit_sha_top')) if len(m)>1 else list(m.values())[0]
name={}
for n,v in m['netnames'].items():
    for k,b in enumerate(v['bits']):
        s=n+('[%d]'%k if len(v['bits'])>1 else '')
        if isinstance(b,int) and (b not in name or (v.get('hide_name',0),len(s))<name[b][0]): name[b]=((v.get('hide_name',0),len(s)),s)
nm=lambda b:name[b][1] if b in name else 'n%s'%b
load=collections.Counter(); drv={}; area=0; cells=[]
unk=collections.Counter()
for n,c in m['cells'].items():
    if c['type'] not in C: unk[c['type']]+=1; continue
    L_=C[c['type']]; area+=L_['area']; con={p:b[0] for p,b in c['connections'].items() if b}
    cells.append((c['type'],L_,con))
    for p,b in con.items():
        if p in L_['out']: drv[b]=len(cells)-1
        else: load[b]+=L_['cap'][p]
if unk: print('unmapped cells',dict(unk))
port_in={b:p for p,v in m['ports'].items() if v['direction']=='input' for b in v['bits']}
outs=[(p,b) for p,v in m['ports'].items() if v['direction']=='output' for b in v['bits'] if isinstance(b,int)]
for p,b in outs: load[b]+=0.01
# ABC leaves flop and port nets unbuffered and builds chains of unit buffers elsewhere, so its
# repeaters are removed and every net gets one balanced tree, as a placer would do: at
# most FO sinks per driver, BUFX4 repeaters, the sinks with the longest logic behind them kept
# nearest. Every repeater counts as a stage. Clock and asynchronous reset pins are ideal trees.
FO=10; nold=0; al={}
for ty,L_,con in cells:
    if ty.startswith('BUFX'):
        o=next(con[p] for p in con if p in L_['out']); al[o]=next(con[p] for p in con if p not in L_['out'])
def ali(b):
    while b in al: b=al[b]
    return b
keepc=[c for c in cells if not c[0].startswith('BUFX')]; nold=len(cells)-len(keepc)
area-=sum(c[1]['area'] for c in cells if c[0].startswith('BUFX'))
cells=[(ty,L_,{p:(b if p in L_['out'] else ali(b)) for p,b in con.items()}) for ty,L_,con in keepc]
outs=[(p,ali(b)) for p,b in outs]; load=collections.Counter(); drv={}
for n,(ty,L_,con) in enumerate(cells):
    for p,b in con.items():
        if p in L_['out']: drv[b]=n
        else: load[b]+=L_['cap'][p]
for p,b in outs: load[b]+=0.01
sinks=collections.defaultdict(list)
for n,(ty,L_,con) in enumerate(cells):
    for p,b in con.items():
        if p in L_['out']: continue
        if L_['ff'] and p in (L_['clk'],'R','S'): load[b]-=L_['cap'][p]; continue
        sinks[b].append((n,p))
tl={}
def tail(n):
    st=[n]
    while st:
        x=st[-1]
        if x in tl: st.pop(); continue
        ty,L_,con=cells[x]
        if L_['ff']: tl[x]=0; st.pop(); continue
        o=next(con[p] for p in con if p in L_['out']); need=[k for k,_ in sinks[o] if k not in tl]
        if need: st.extend(need); continue
        tl[x]=1+max([tl[k] for k,_ in sinks[o]]+[0]); st.pop()
    return tl[n]
nbuf=0; fresh=-1; BL=C['BUFX4']; bo=next(iter(BL['out'])); bi=next(p for p in BL['cap'] if p!=bo)
for b in list(sinks):
    if not isinstance(b,int) or len(sinks[b])<=FO: continue
    if b not in drv and b not in port_in: continue
    k=sorted(sinks[b],key=lambda z:-tail(z[0]))
    lvl=[(t,tail(t[0])) for t in k]
    while len(lvl)>FO:
        lvl.sort(key=lambda z:-z[1]); ng=1
        while (len(lvl)-(FO-ng))>ng*FO and ng<FO: ng+=1
        keep=FO-ng if ng<FO else 0; rest=lvl[keep:]; grp=[rest[j:j+FO] for j in range(0,len(rest),FO)]; lvl=lvl[:keep]
        for g_ in grp:
            nb=fresh; fresh-=1; nbuf+=1; cells.append(('BUFX4',BL,{bi:b,bo:nb})); idx=len(cells)-1; drv[nb]=idx; area+=BL['area']; name[nb]=(1,nm(b)+'~buf')
            for (n,p),_ in g_:
                cells[n][2][p]=nb; load[nb]+=cells[n][1]['cap'][p]; load[b]-=cells[n][1]['cap'][p]
            load[b]+=BL['cap'][bi]; lvl.append(((idx,bi),1+max(z[1] for z in g_)))
print('ABC buffers removed %d, repeaters inserted %d'%(nold,nbuf))
sys.setrecursionlimit(100000)
def root(b,seen=()):
    if b in port_in: return {port_in[b]}
    if b not in drv: return {'const'}
    ty,L_,con=cells[drv[b]]; r=set()
    if L_['ff']: return set()
    for p,x in con.items():
        if p not in L_['out'] and p!='S' : r|=root(x)
    return r or {'?'}
ck={}
def clk(b):
    if b not in ck:
        r={x for x in root(b) if x not in('const','?')}; ck[b]='/'.join(sorted(r)) or '?'
    return ck[b]
# Arrival is kept per launching clock, so a cross-domain start point never hides a same-clock path.
arr={}
def at(b):
    st=[b]
    while st:
        x=st[-1]
        if x in arr: st.pop(); continue
        if not isinstance(x,int): arr[x]={}; st.pop(); continue
        if x in port_in: arr[x]={'in:'+port_in[x]:(0.,.05,0,None,None)} ; st.pop(); continue
        if x not in drv: arr[x]={}; st.pop(); continue
        ty,L_,con=cells[drv[x]]; op=next(p for p in con if con[p]==x and p in L_['out'])
        if L_['ff']:
            dl=sl=0
            for q,P,s in L_['arc']:
                if P==op and q==L_['clk']:
                    dl=max([dl]+[lut(s[k],.05,load[x]) for k in('cell_rise','cell_fall') if k in s]); sl=max([sl]+[lut(s[k],.05,load[x]) for k in('rise_transition','fall_transition') if k in s])
            arr[x]={clk(con[L_['clk']]):(dl,sl,0,None,ty)}; st.pop(); continue
        ins=[con[p] for p in con if p not in L_['out']]
        need=[y for y in ins if y not in arr]
        if need: st.extend(need); continue
        o={}
        for q,P,s in L_['arc']:
            if P!=op: continue
            for k0,v in arr[con[q]].items():
                k='in' if k0.startswith('in:') else k0
                dl=max(lut(s[k1],v[1],load[x]) for k1 in('cell_rise','cell_fall') if k1 in s); sl=max(lut(s[k1],v[1],load[x]) for k1 in('rise_transition','fall_transition') if k1 in s)
                c=o.get(k); 
                if c is None: o[k]=[v[0]+dl,sl,v[2]+1,(con[q],k0),ty,v[2]+1,(con[q],k0)]
                else:
                    if v[0]+dl>c[0]: c[0]=v[0]+dl; c[3]=(con[q],k0); c[4]=ty
                    c[1]=max(c[1],sl)
                    if v[2]+1>c[2]: c[2]=v[2]+1; c[6]=(con[q],k0)
        arr[x]={k:tuple(v) for k,v in o.items()}; st.pop()
    return arr[b]
def path(b,k,deep=False):
    r=[]
    while True:
        v=arr[b][k]; r.append('%s(%s)'%(nm(b),v[4] or 'port'))
        nx=v[6] if deep and len(v)>6 else v[3]
        if nx is None: return ' <- '.join(r)
        b,k=nx
R=collections.defaultdict(dict)
def rec(g,e,b,k,su):
    v=arr[b][k]; d=(v[0]+su)*1000; e=re.sub(r'\[\d+\]$','',e)
    o=R[g].get(e); 
    if o is None: R[g][e]=[d,v[2],(b,k),(b,k)]
    else:
        if d>o[0]: o[0]=d; o[2]=(b,k)
        if v[2]>o[1]: o[1]=v[2]; o[3]=(b,k)
nff=0
for ty,L_,con in cells:
    if not L_['ff']: continue
    nff+=1; q=next(con[p] for p in con if p in L_['out']); c=clk(con[L_['clk']])
    for p,s in L_['setup']:
        if p not in con: continue
        for k in at(con[p]):
            su=max([0]+[lut(s[x],arr[con[p]][k][1],.05) for x in s])
            kk='in' if k.startswith('in') else k
            rec(c if kk==c else ('in -> '+c if kk=='in' else 'CDC -> '+c),nm(q),con[p],k,su)
for p,b in outs:
    for k in at(b): rec('in -> out' if k.startswith('in') else k+' -> out',p,b,k,0)
print('flops %d cells %d area %.0f um2 period %.0f ps, stage limit %d'%(nff,len(cells),area,PER,MAXS)); bad=0
for g in sorted(R,key=lambda g:-max(v[0] for v in R[g].values())):
    v=R[g]; wd=max(x[0] for x in v.values()); ws=max(x[1] for x in v.values()); nb=sum(x[0]>PER or x[1]>MAXS for x in v.values())
    if 'CDC' not in g: bad+=nb
    print('\n== %-34s worst %5.0f ps  max stages %2d  end registers %d, over limit %d'%(g,wd,ws,len(v),nb))
    for e,x in sorted(v.items(),key=lambda z:(-z[1][1],-z[1][0]))[:N]: print('   %-58s %5.0f ps %3d stages'%(e,x[0],x[1]))
    if '-v' in sys.argv and nb:
        e=max(v,key=lambda e:v[e][0]); print('   DELAY PATH',e,':',path(*v[e][2]))
        e=max(v,key=lambda e:v[e][1]); print('   DEPTH PATH',e,':',path(*v[e][3],deep=True))
print('\nRESULT: %s (%d registers or ports over limit)'%('PASS' if not bad else 'FAIL',bad))
