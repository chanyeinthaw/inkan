# PROTOTYPE: throwaway mockups of approvals, sessions, collections and items. Reuses the styles and helpers in make.py.
import pathlib
src=pathlib.Path('docs/mockups/make.py').read_text(); exec(src[:src.index('\nfind = ')])
def mark(size):
    import base64
    return f'<img alt="" width="{size}" height="{size}" style="border-radius:{size*.23:.0f}px;flex:none;border:1px solid var(--edge)" src="data:image/svg+xml;base64,{base64.b64encode((ICONS/"app/icon.svg").read_bytes()).decode()}">'
def ring(p,s=34): return f'<svg width="{s}" height="{s}" viewBox="0 0 36 36" style="transform:rotate(-90deg)"><circle cx="18" cy="18" r="15" fill="none" stroke="var(--fill)" stroke-width="3.5"/><circle cx="18" cy="18" r="15" fill="none" stroke="var(--ink)" stroke-width="3.5" stroke-linecap="round" pathLength="100" stroke-dasharray="{p} 100"/></svg>'
def tl(c,col,s=38): return f'<span class="tl" style="width:{s}px;height:{s}px;color:{col};background:color-mix(in srgb,{col} 13%,var(--raise));border-radius:{s*.3:.0f}px;font-size:{s*.44:.0f}px">{c}</span>'
K=lambda s=38: tl(color('secrets',int(s*.6)),'#d5921a',s)
L=lambda c,col,s=38: tl(c,col,s)
GH=lambda s=38:L('G','var(--ink)',s); CF=lambda s=38:L('C','#e8792b',s); AW=lambda s=38:L('A','#c58a1a',s)
def stack(*t): return '<span class="stack">'+''.join(t)+'</span>'
def r2(t,a,b='',end=''): return f'<div class="rr">{t}<div class="grow"><div class="t b">{a}</div>'+(f'<div class="s">{b}</div>' if b else '')+f'</div>{end}</div>'
ck=f'<span class="ck">{line("check",15)}</span>'; un='<span class="ck off"></span>'; ch=f'<span class="d">{line("chev",17)}</span>'
def nav2(i):
    o=''.join(f'<span class="{"on" if i==j else ""}">{line(n,24)}</span>' for j,n in enumerate(['vault','stamp','more'])); return f'<div class="dock plain"><div class="nav" style="margin:0">{o}</div></div>'
def btn(t,no='',ic=''): return f'<span class="go {no}">{ic}{t}</span>'
def fld(a,b,end='',cls=''): return f'<div class="fl"><div class="grow"><div class="s" style="margin:0 0 2px">{a}</div><div class="t {cls}">{b}</div></div><span class="d ends">{end}</span></div>'
eye,cp=line('eye',20),line('copy',19)
def seg(*o,on=0): return '<div class="seg">'+''.join(f'<b>{x}</b>' if i==on else f'<span>{x}</span>' for i,x in enumerate(o))+'</div>'
ask=f'<div class="card ask"><div class="rr">{mark(38)}<div class="grow"><div class="t b">Deploy Atlas</div><div class="s">silicon · ~/Projects/atlas</div></div><span class="s">1 h</span></div><div class="in">{stack(CF(28),K(28),AW(28))}<span class="t">Cloudflare, GitHub token, AWS</span></div><div class="two" style="padding:2px 12px 12px">{btn("Deny","no")}{btn("Approve","",line("face",20))}</div></div>'
def parts(on): return '<div class="tabs">'+''.join(f'<b>{x}</b>' if x.startswith(on) else f'<span>{x}</span>' for x in ['Requests 1','Sessions 2','History'])+'</div>'
ap=hd('scan','Approvals','plus')+parts('Requests')+ask+nav2(1)
ac=hd('scan','Approvals','plus')+parts('Sessions')+'<div class="card">'+r2(ring(70),'Fix checkout','silicon · 42 min',stack(K(26),K(26)))+r2(ring(88),'Fleet','oxygen · 6 days',stack(K(26),GH(26),AW(26)))+'</div>'+nav2(1)
hi=hd('scan','Approvals','plus')+parts('History')+'<div class="sec">Today</div><div class="card">'+r2(K(),'Postgres','silicon · Once · 15:31')+r2(L('V','#2f7cf6'),'Visa','Chrome · Denied · 14:02')+'</div><div class="sec">Yesterday</div><div class="card">'+r2(K(),'Release','silicon · Ended · 11:40')+'</div>'+nav2(1)
sheet=f'<div class="dimmed">{ap}</div><div style="position:absolute;inset:0;background:var(--veil)"></div><div class="sheet"><div class="hero">{color("server",46)}<div class="h">Deploy Atlas</div><div class="s">silicon · ~/Projects/atlas</div></div><div class="card">'+r2(CF(),'Cloudflare','API token',ck)+r2(K(),'GitHub token','Value',ck)+r2(AW(),'AWS production','Key ID, Secret',un)+f'</div>{seg("1 h","4 h","1 day","7 days","30 days")}<div class="two">{btn("Deny","no")}{btn("Approve 2","",line("face",21))}</div></div>'
ses=hd('back','','dots')+f'<div class="hero" style="padding-top:0"><div style="position:relative">{ring(70,92)}<div class="mid"><b>42</b><span>min</span></div></div><div class="h">Fix checkout</div><div class="s">silicon · ~/Projects/shop</div></div><div class="card">'+r2(K(),'Stripe key','2 min ago')+r2(K(),'Postgres','Not used')+f'<div class="rr blue">{tl(line("plus",20),"var(--blue)")}<span class="b">Add Secrets</span></div></div><div style="padding:0 16px">{btn("End Session","no")}</div>'+nav2(1)
def tabs(on): return '<div class="tabs">'+''.join(f'<b>{x}</b>' if x==on else f'<span>{x}</span>' for x in ['All','Logins','Secrets','Collections','Cards'])+'</div>'
va=hd('','Vault','plus')+tabs('Collections')+'<div class="card" style="margin-top:6px">'+r2(stack(CF(30),AW(30)),'Deploy','3 secrets',ch)+r2(stack(K(30),GH(30)),'Fleet','8 secrets · silicon, oxygen',ch)+r2(stack(K(30),K(30)),'Local','4 secrets',ch)+'</div>'+nav2(0)
co=hd('back','Fleet','dots')+f'<div style="padding:4px 16px 18px">{btn("Start Session","",line("stamp",21))}</div><div class="sec">Reads without asking</div><div class="card">'+r2(color('server',28),'silicon','',ck)+r2(color('laptop',28),'oxygen','Server',ck)+'</div><div class="sec">8 secrets</div><div class="card">'+r2(K(),'Cloudflare API token','cloudflare/api-token')+r2(GH(),'GitHub','mika@example.com')+r2(AW(),'AWS production','aws/production')+'</div>'+nav2(0)
def quick(*a): return '<div class="quick">'+''.join(f'<span>{line(i,23)}<em>{t}</em></span>' for i,t in a)+'</div>'
it=hd('back','','dots')+f'<div class="hero" style="padding-top:0">{GH(72)}<div class="h">GitHub</div><div class="s">github.com</div></div>'+quick(('copy','Password'),('copy','Code'),('globe','Open'))+'<div class="card">'+fld('Username','mika@example.com',cp)+fld('Password','••••••••••••',eye+cp)+fld('Code','••• •••',eye+cp)+'</div><div class="card">'+f'<div class="ln">{line("stamp",21)}Agents<span class="v">Ask {line("chev",16)}</span></div><div class="ln">{line("files",21)}Collections<span class="v">Fleet {line("chev",16)}</span></div><div class="ln">{line("schedules",21)}History<span class="v">3 {line("chev",16)}</span></div></div>'+nav2(0)
se=hd('back','','dots')+f'<div class="hero" style="padding-top:0">{K(72)}<div class="h">Cloudflare API token</div><div class="s mono">cloudflare/api-token</div></div>'+quick(('copy','Value'),('copy','Key'),('stamp','Session'))+'<div class="card">'+fld('Value','••••••••••••',eye+cp)+fld('Format','40 letters and digits')+'</div><div class="card">'+f'<div class="ln">{line("stamp",21)}Agents<span class="v">silicon {line("chev",16)}</span></div><div class="ln">{line("files",21)}Collections<span class="v">Deploy, Fleet {line("chev",16)}</span></div><div class="ln">{line("schedules",21)}History<span class="v">2 {line("chev",16)}</span></div></div><div class="by">Added by silicon</div>'+nav2(0)
SIDE=[('vault','All','24'),('globe','Logins','9'),('secrets','Secrets','12'),('files','Collections','3'),None,('stamp','Approvals','1'),('devices','Devices',''),('settings','Settings','')]
def win(on,mid,main): 
    s=''.join('<div style="height:12px"></div>' if x is None else f'<div class="si {"on" if x[1]==on else ""}">{line(x[0],17)}<span class="grow">{x[1]}</span>'+(f'<span class="{"pill" if x[1]=="Approvals" else "s"}">{x[2]}</span>' if x[2] else '')+'</div>' for x in SIDE)
    return f'<div class="win"><div class="side"><div class="dots"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></div>{s}</div><div class="list">{mid}</div><div class="main">{main}</div></div>'
def mr(t,a,b,on='',end=''): return f'<div class="mr {on}">{t}<div class="grow"><div class="t">{a}</div><div class="s">{b}</div></div>{end}</div>'
top='<div class="mt"><span class="grow b">Approvals</span>'+line('link',17)+line('plus',17)+'</div>'
m1=win('Approvals',top+'<div class="ms">Requests</div>'+mr(mark(28),'Deploy Atlas','silicon · now','on')+'<div class="ms">Sessions</div>'+mr(ring(70,26),'Fix checkout','silicon · 42 min')+mr(ring(88,26),'Fleet','oxygen · 6 days')+'<div class="ms">History</div>'+mr(K(28),'Postgres','Once · 15:31')+mr(L('V','#2f7cf6',28),'Visa','Denied · 14:02'),
 f'<div class="mh">{color("server",36)}<div><div class="h" style="font-size:17px">Deploy Atlas</div><div class="s">silicon · ~/Projects/atlas</div></div></div><div class="card">'+r2(CF(28),'Cloudflare','API token',ck)+r2(K(28),'GitHub token','Value',ck)+r2(AW(28),'AWS production','Key ID, Secret',un)+f'</div>{seg("1 h","4 h","1 day","7 days","30 days")}<div class="two" style="padding:0">{btn("Deny","no")}{btn("Approve 2","",line("finger",17))}</div>')
m2=win('All','<div class="mt"><span class="grow s" style="margin:0">Search</span>'+line('plus',17)+'</div>'+mr(AW(28),'AWS production','aws/production')+mr(CF(28),'Cloudflare','mika@example.com')+mr(GH(28),'GitHub','mika@example.com','on')+mr(K(28),'Postgres','services/postgres')+mr(L('V','#2f7cf6',28),'Visa','•••• 4242'),
 f'<div class="mh">{GH(44)}<div class="grow"><div class="h" style="font-size:17px">GitHub</div><div class="s">github.com</div></div><span class="d">{line("dots",18)}</span></div><div class="card">'+fld('Username','mika@example.com',cp)+fld('Password','••••••••••••',eye+cp)+fld('Code','••• •••',eye+cp)+f'</div><div class="card"><div class="ln">Agents<span class="v">Ask {line("chev",14)}</span></div><div class="ln">Collections<span class="v">Fleet {line("chev",14)}</span></div><div class="ln">History<span class="v">3 {line("chev",14)}</span></div></div>')
X='''
.b{font-weight:600}.d{color:var(--dim)}.h{font-size:21px;font-weight:650;letter-spacing:-.2px;text-align:center}
.tl{display:grid;place-items:center;flex:none;font-weight:650}
.rr{display:flex;align-items:center;gap:12px;padding:10px 14px;min-height:58px;position:relative}.rr+.rr:before{content:"";position:absolute;top:0;left:64px;right:0;border-top:1px solid var(--edge)}
.rr .s{margin-top:2px}.ask .in{display:flex;align-items:center;gap:10px;padding:0 14px 14px;font-size:14px;color:var(--dim)}.ask .go{height:44px}
.stack{display:flex;flex:none}.stack .tl+.tl{margin-left:-9px}.stack .tl{box-shadow:0 0 0 2px var(--raise)}
.ck{width:24px;height:24px;border-radius:50%;background:var(--ink);color:var(--page);display:grid;place-items:center;flex:none}.ck.off{background:none;border:1.5px solid var(--edge)}
.hero{display:grid;justify-items:center;gap:7px;padding:0 20px 20px}.hero .tl{margin-bottom:5px}.mid{position:absolute;inset:0;display:grid;place-content:center;text-align:center;line-height:1.1}.mid b{font-size:25px}.mid span{font-size:12px;color:var(--dim)}
.empty{display:grid;justify-items:center;gap:12px;color:var(--dim);padding:64px 0 70px;font-weight:500}
.quick{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;padding:0 16px 18px}.quick span{background:var(--fill);border-radius:18px;height:66px;display:grid;justify-items:center;align-content:center;gap:5px}.quick em{font-style:normal;font-size:12.5px;font-weight:550}
.fl{display:flex;align-items:center;gap:12px;padding:10px 16px;min-height:60px;position:relative}.fl+.fl:before{content:"";position:absolute;top:0;left:16px;right:0;border-top:1px solid var(--edge)}.ends{display:flex;gap:16px;align-items:center}
.ln>svg{color:var(--dim)}.by{text-align:center;color:var(--dim);font-size:13px}.seg{font-size:13.5px}.dimmed{position:absolute;inset:0}
.wide{grid-column:1/-1;max-width:none}
.win{display:grid;grid-template-columns:148px 212px 1fr;height:452px;border:1px solid var(--edge);border-radius:14px;overflow:hidden;background:var(--page);font-size:13px}
.win .s{font-size:12px}.side{background:var(--bar);padding:13px 8px}.dots{display:flex;gap:7px;padding:0 6px 16px}.dots i{width:11px;height:11px;border-radius:50%}
.si{display:flex;align-items:center;gap:8px;height:31px;border-radius:8px;padding:0 8px}.si.on,.mr.on{background:var(--fill)}.pill{background:var(--seal);color:#fff;border-radius:99px;font-size:11px;padding:1px 7px}
.list{border-left:1px solid var(--edge);border-right:1px solid var(--edge);padding:10px 8px;min-width:0}.mt{display:flex;gap:12px;align-items:center;padding:2px 8px 10px;height:34px}
.mr{display:flex;align-items:center;gap:10px;padding:7px 8px;border-radius:10px}.ms{color:var(--dim);font-size:12px;font-weight:500;padding:12px 8px 4px}
.main{padding:22px;min-width:0}.mh{display:flex;align-items:center;gap:12px;margin-bottom:16px}.mh .h{text-align:left}
.win .card{margin:0 0 14px;border-radius:13px}.win .rr{min-height:46px;padding:7px 12px}.win .rr+.rr:before{left:52px}.win .fl{min-height:48px;padding:7px 13px}.win .ln{min-height:37px;padding:3px 13px}.win .seg{margin:0 0 14px;font-size:12px;border-radius:10px}.win .seg>*{padding:5px 0;border-radius:8px}.win .go{height:34px;border-radius:10px}.win .ck{width:20px;height:20px}
@media(max-width:700px){.win{grid-template-columns:1fr;height:auto}.side,.list{display:none}}
'''
ph=''.join([phone(ap,'Requests'),phone(sheet,'Approve'),phone(ac,'Sessions'),phone(ses,'Session'),phone(hi,'History'),phone(va,'Collections, in the Vault'),phone(co,'Collection'),phone(it,'Login'),phone(se,'Secret')])
w=lambda b,c:f'<figure class="wide">{b}<figcaption>{c}</figcaption></figure>'
pathlib.Path('docs/mockups/approvals.html').write_text(f'<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body><style>{CSS}{X}</style><div class="grid">{ph}{w(m1,"Mac, Approvals")}{w(m2,"Mac, item")}</div></body></html>')
