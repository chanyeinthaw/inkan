# PROTOTYPE: throwaway mockups of the iPhone app, Mac app and browser extension.
import pathlib, re
ICONS = pathlib.Path("icons")
def svg(path, size):
    s = (ICONS / path).read_text().replace("\n", "")
    return s.replace("<svg ", f'<svg width="{size}" height="{size}" aria-hidden="true" ', 1)
def color(n, size=26): return svg(f"color/{n}.svg", size)
LINE = {
 "plus":'<path d="M12 5v14M5 12h14"/>', "back":'<path d="m14.5 5.5-6.5 6.5 6.5 6.5"/>', "chev":'<path d="m9.5 6 6 6-6 6"/>',
 "dots":'<g fill="currentColor" stroke="none"><circle cx="5.5" cy="12" r="1.6"/><circle cx="12" cy="12" r="1.6"/><circle cx="18.5" cy="12" r="1.6"/></g>',
 "eye":'<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="2.8"/>',
 "copy":'<rect x="8.5" y="8.5" width="12" height="12" rx="3"/><path d="M15.5 5.5v-.2A2 2 0 0 0 13.500 3.500H5.500a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h.2"/>',
 "x":'<path d="m6 6 12 12M18 6 6 18"/>', "check":'<path d="m5 12.5 4.500 4.500L19 7.500"/>',
 "globe":'<circle cx="12" cy="12" r="8.500"/><path d="M3.500 12h17M12 3.500c5 5 5 12 0 17c-5-5-5-12 0-17z"/>',
 "card":'<rect x="3" y="5.500" width="18" height="13" rx="3"/><path d="M3 10h18M6.500 14.800h3.500"/>',
 "note":'<path d="M6.500 3.500h11a2 2 0 0 1 2 2v8.500l-6 6.500h-7a2 2 0 0 1-2-2v-13a2 2 0 0 1 2-2zM13.500 20v-4a2 2 0 0 1 2-2h4M8.500 8.500h7"/>',
 "clip":'<path d="m19.500 11.500-7.300 7.300a4.500 4.500 0 0 1-6.400-6.400l7.600-7.600a3 3 0 0 1 4.300 4.300l-7.500 7.500a1.500 1.500 0 0 1-2.200-2.200l6.800-6.700"/>',
 "vault":'<rect x="3.500" y="4" width="17" height="15" rx="3.500"/><circle cx="12" cy="11.500" r="3.200"/><path d="M12 8.300V7M12 16v-1.300M8.800 11.500H7.500M16.500 11.500h-1.300M7 19v1.500M17 19v1.500"/>',
 "stamp":'<path d="M9.800 13.500c.6-2.600-1.300-4-1.300-6.300a3.500 3.500 0 0 1 7 0c0 2.300-1.900 3.700-1.300 6.300M6 13.500h12a1.500 1.500 0 0 1 1.500 1.500v2.500h-15V15A1.500 1.500 0 0 1 6 13.500zM6 21h12"/>',
 "scan":'<path d="M4 8.500V7a3 3 0 0 1 3-3h1.500M15.500 4H17a3 3 0 0 1 3 3v1.500M20 15.500V17a3 3 0 0 1-3 3h-1.500M8.500 20H7a3 3 0 0 1-3-3v-1.500M8.500 8.500h2.500v2.500H8.500zM13.500 13.500h2v2M13.500 9h2M9 13.500v2"/>',
 "face":'<path d="M4 8.500V7a3 3 0 0 1 3-3h1.500M15.500 4H17a3 3 0 0 1 3 3v1.500M20 15.500V17a3 3 0 0 1-3 3h-1.500M8.500 20H7a3 3 0 0 1-3-3v-1.500M9 9.500V11M15 9.500V11M12.200 9.500v3.300h-.9M9.300 15.300c1.600 1.300 3.800 1.300 5.400 0"/>',
 "finger":'<path d="M6 17.500c1-2 1.300-3.600 1.300-5.500a4.700 4.700 0 0 1 9.400 0c0 2-.2 4.200-.9 6.500M9 20c1.300-2.600 1.700-5 1.700-8a1.300 1.300 0 0 1 2.600 0c0 3.200-.4 6-1.600 8.700M4 14c.3-.7.400-1.300.4-2A7.600 7.600 0 0 1 16 5.500M18.400 8c.8 1.200 1.200 2.500 1.200 4 0 1.400-.1 2.700-.3 4"/>',
 "refresh":'<path d="M19.500 12a7.500 7.500 0 1 1-2.300-5.400M19.500 3.500v4h-4"/>', "trash":'<path d="M4.500 6.500h15M9 6.500V5a1.500 1.500 0 0 1 1.500-1.500h3A1.500 1.500 0 0 1 15 5v1.500M6.500 6.500l.8 12a2 2 0 0 0 2 2h5.400a2 2 0 0 0 2-2l.8-12"/>',
 "link":'<path d="M10 14a4 4 0 0 0 5.700 0l3-3A4 4 0 0 0 13 5.300l-1 1M14 10a4 4 0 0 0-5.700 0l-3 3a4 4 0 0 0 5.700 5.700l1-1"/>',
 "sort":'<path d="m8.500 9.500 3.500-3.500 3.500 3.500M8.500 14.500l3.500 3.500 3.500-3.500"/>',
}
def line(n, size=22):
    if n in LINE: return f'<svg width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">{LINE[n]}</svg>'
    return svg(f"line/{n}.svg", size)
def art(body, size=26): return f'<svg width="{size}" height="{size}" viewBox="0 0 32 32" fill="none" aria-hidden="true">{body}</svg>'
TRASH = '<path d="M7 10h18l-1.300 15a4 4 0 0 1-4 3.600h-7.400a4 4 0 0 1-4-3.600z" fill="#9AA8BF"/><rect x="4.500" y="6.500" width="23" height="4.600" rx="2.300" fill="#66768F"/><rect x="12" y="3.500" width="8" height="5" rx="2" fill="#66768F"/><path d="M13 15.500v8M19 15.500v8" stroke="#fff" stroke-width="2.200" stroke-linecap="round"/>'
DICE = '<rect x="4" y="4" width="24" height="24" rx="7" fill="#2FB67C"/><g fill="#fff"><circle cx="11" cy="11" r="2.300"/><circle cx="21" cy="11" r="2.300"/><circle cx="16" cy="16" r="2.300"/><circle cx="11" cy="21" r="2.300"/><circle cx="21" cy="21" r="2.300"/></g>'
def mark(size): return f'<span class="mark" style="width:{size}px;height:{size}px;font-size:{size*.56:.1f}px">印</span>'

CSS = """
:root{--page:#fcfcfc;--raise:#fff;--ink:#141414;--dim:#8a8a8f;--edge:rgba(0,0,0,.1);--fill:#ececee;--blue:#2f7cf6;--seal:#d5402b;--ok:#26a544;--bar:#f3f3f4;--btn:#141414;--btnink:#fff;--veil:rgba(0,0,0,.28)}
@media (prefers-color-scheme:dark){:root{--page:#0b0b0c;--raise:#1a1a1c;--ink:#f4f4f5;--dim:#98989f;--edge:rgba(255,255,255,.13);--fill:#2c2c2f;--blue:#5b9bff;--seal:#e2523c;--ok:#3cc45c;--bar:#151517;--btn:#f4f4f5;--btnink:#141414;--veil:rgba(0,0,0,.6)}}
*{box-sizing:border-box}svg{display:block;flex:none}
body{font-family:-apple-system,"SF Pro Text",Inter,system-ui,sans-serif;color:var(--ink)}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(310px,1fr));gap:26px 20px;justify-items:center}
figure{margin:0;width:100%;max-width:348px}figcaption{font-size:13px;color:var(--muted-foreground);text-align:center;margin-top:9px}
.mark{display:inline-grid;place-items:center;border-radius:50%;background:var(--seal);color:#fff;font-family:"Hiragino Mincho ProN","Noto Serif CJK JP","Noto Serif JP",serif;font-weight:700;line-height:1;flex:none}
.phone{position:relative;height:712px;border-radius:46px;background:var(--page);border:1px solid var(--edge);overflow:hidden;font-size:16px}
.stat{display:flex;justify-content:space-between;padding:16px 30px 0;font-weight:600;font-size:15px}
.bat{width:24px;height:12px;border-radius:4px;background:currentColor;align-self:center}
.hd{display:grid;grid-template-columns:44px 1fr 44px;align-items:center;padding:12px 16px 10px;font-weight:600;font-size:17px;text-align:center}
.rb{width:44px;height:44px;border-radius:50%;border:1px solid var(--edge);background:var(--raise);display:grid;place-items:center}
.tabs{display:flex;padding:2px 10px 8px;font-weight:500;color:var(--dim);font-size:15.500px}.tabs b,.tabs span{padding:10px 14px;border-radius:99px;font-weight:500}.tabs b{background:var(--fill);color:var(--ink)}
.row{display:flex;align-items:center;gap:13px;padding:8px 18px}.row>div,.grow{flex:1;min-width:0}
.t{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.s{color:var(--dim);font-size:13px;margin-top:1px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.tile{width:42px;height:42px;border-radius:12px;border:1px solid var(--edge);background:var(--raise);display:grid;place-items:center;flex:none;font-weight:600}
.card{margin:0 16px 18px;border:1px solid var(--edge);background:var(--raise);border-radius:24px;overflow:hidden}
.ln{display:flex;align-items:center;gap:12px;min-height:50px;padding:6px 16px;position:relative}.ln+.ln:before{content:"";position:absolute;top:0;left:16px;right:0;border-top:1px solid var(--edge)}
.ln .v{margin-left:auto;color:var(--dim);display:flex;align-items:center;gap:8px;min-width:0;white-space:nowrap}.ln .v.ink{color:var(--ink)}.ln .v svg{color:var(--dim)}
.sec{padding:0 30px 8px;color:var(--dim);font-size:14px;font-weight:500}
.dock{position:absolute;left:0;right:0;bottom:0;padding:26px 16px 22px;background:linear-gradient(transparent,var(--page) 34%)}
.dock.plain{background:var(--page);padding-top:8px}
.find{height:48px;border-radius:99px;border:1px solid var(--edge);background:var(--raise);display:flex;align-items:center;padding:0 16px;color:var(--dim)}.find svg{color:var(--ink)}.find span{flex:1;text-align:center;padding-right:22px}
.nav{display:flex;justify-content:center;gap:12px;margin-top:12px;color:var(--dim)}.nav span{width:62px;height:40px;border-radius:99px;display:grid;place-items:center;position:relative}.nav .on{background:var(--fill);color:var(--ink)}
.badge{position:absolute;top:5px;right:14px;width:9px;height:9px;border-radius:50%;background:var(--seal)}
.wait{display:flex;align-items:center;gap:12px;border:1px solid var(--edge);background:var(--raise);border-radius:22px;padding:11px 13px;margin-bottom:10px}
.go{background:var(--btn);color:var(--btnink);border-radius:99px;font-weight:600;display:flex;align-items:center;justify-content:center;gap:8px;height:50px}.no{background:var(--fill);color:var(--ink)}
.sheet{position:absolute;left:8px;right:8px;bottom:8px;border-radius:38px;background:var(--page);border:1px solid var(--edge);padding:24px 0 18px}
.seg{display:flex;background:var(--fill);border-radius:99px;padding:3px;margin:0 16px 18px;font-size:14.500px;text-align:center}.seg>*{flex:1;padding:8px 0;border-radius:99px;font-weight:500}.seg b{background:var(--raise)}
.two{display:grid;grid-template-columns:1fr 1.600fr;gap:10px;padding:0 16px}
.tiles{display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:6px 16px}.big{height:104px;border:1px solid var(--edge);background:var(--raise);border-radius:24px;padding:16px;display:flex;flex-direction:column;justify-content:space-between;font-weight:500}
.mono{font-family:"SF Mono",ui-monospace,Menlo,monospace}.blue{color:var(--blue)}.red{color:var(--seal)}
.sw{width:46px;height:28px;border-radius:99px;background:var(--ok);position:relative;margin-left:auto}.sw:after{content:"";position:absolute;width:24px;height:24px;border-radius:50%;background:#fff;top:2px;right:2px}
.track{height:5px;border-radius:9px;background:var(--fill);position:relative;flex:1}.track i{position:absolute;inset:0 45% 0 0;background:var(--ink);border-radius:9px}.track:after{content:"";position:absolute;left:55%;top:-9px;margin-left:-11px;width:22px;height:22px;border-radius:50%;background:#fff;border:1px solid rgba(0,0,0,.18)}
"""
def row(icon, t, s, end=""): return f'<div class="row">{icon}<div><div class="t">{t}</div><div class="s">{s}</div></div>{end}</div>'
def tile(x, c="var(--ink)"): return f'<span class="tile" style="color:{c}">{x}</span>'
def ln(a, b="", cls="", icon=""): return f'<div class="ln">{icon}<span class="t">{a}</span><span class="v {cls}">{b}</span></div>'
def nav(on):
    o = ""
    for i, n in enumerate(["vault", "stamp", "more"]):
        ic = svg("solid/more.svg", 23) if n == "more" and on == 2 else line(n, 24)
        o += f'<span class="{"on" if i == on else ""}">{ic}{"<i class=badge></i>" if n == "stamp" and on != 1 else ""}</span>'
    return f'<div class="nav">{o}</div>'
def phone(body, cap): return f'<figure><div class="phone"><div class="stat"><span>9:41</span><i class="bat"></i></div>{body}</div><figcaption>{cap}</figcaption></figure>'
def hd(l, t, r): return f'<div class="hd">{f"<span class=rb>{line(l)}</span>" if l else "<span></span>"}<span>{t}</span>{f"<span class=rb>{line(r)}</span>" if r else "<span></span>"}</div>'
find = f'<div class="find">{line("search")}<span>Search</span></div>'
ENT = [(tile("G"), "GitHub", "mika@example.com"), (tile("C", "#e8792b"), "Cloudflare", "mika@example.com"), (tile(line("secrets"), "#c58a1a"), "Cloudflare API token", "cloudflare/api-token"),
       (tile(line("card"), "#2f7cf6"), "Visa", "•••• 4242"), (tile("F", "#8b5cf6"), "Figma", "mika"), (tile(line("note"), "#26a544"), "Router", "Note"), (tile(line("secrets"), "#c58a1a"), "Postgres", "services/postgres")]
vault = hd("", "Vault", "plus") + '<div class="tabs"><b>All</b><span>Logins</span><span>Cards</span><span>Secrets</span></div>' + "".join(row(*e) for e in ENT[:6]) + \
  f'<div class="dock"><div class="wait">{mark(34)}<div class="grow"><div class="t" style="font-weight:600">Cloudflare API token</div><div class="s">silicon · now</div></div>{line("chev",18)}</div>{find}{nav(0)}</div>'
sheet = hd("", "Vault", "plus") + "".join(row(*e) for e in ENT[:4]) + '<div style="position:absolute;inset:0;background:var(--veil)"></div>' + \
  f'<div class="sheet"><div style="display:grid;justify-items:center;gap:10px;padding-bottom:18px">{mark(58)}<div style="font-size:20px;font-weight:600">Cloudflare API token</div></div><div class="card">{ln("Device","silicon",icon=color("server",24))}{ln("Command","<span class=mono style=font-size:13px>wrangler deploy</span>",icon=color("terminal",24))}{ln("Folder","~/Projects/atlas",icon=color("files",24))}</div><div class="seg"><b>Once</b><span>1 h</span><span>8 h</span><span>24 h</span></div><div class="two"><span class="go no">Deny</span><span class="go">{line("face",21)}Approve</span></div></div>'
entry = hd("back", "GitHub", "dots") + f'<div style="height:6px"></div><div class="card">{ln("Username","mika@example.com "+line("copy",18))}{ln("Password","••••••••••• "+line("eye",19)+line("copy",18))}{ln("Code","<span class=mono style=font-size:17px>482 913</span> <span style=font-size:13px>18</span>"+line("copy",18),"ink")}</div><div class="card">{ln("Website","github.com")}{ln("recovery-codes.txt","1 KB",icon=line("clip",20))}</div><div class="card">{ln("Agents","Ask, then cache 8 h "+line("sort",17))}{ln("History","4 "+line("chev",17))}</div><div class="dock plain">{nav(0)}</div>'
appr = hd("", "Approvals", "scan") + f'<div class="sec">Waiting</div><div class="card">{row(mark(38),"Cloudflare API token","silicon · wrangler deploy",line("chev",18))}</div><div class="sec">Cached</div><div class="card">{ln("Postgres","silicon · 5 h left "+line("x",17))}{ln("GitHub","Chrome · 40 min left "+line("x",17))}</div><div class="sec">Today</div><div class="card">{ln("Figma","9:12",icon="<span style=color:var(--ok)>"+line("check",19)+"</span>")}{ln("Postgres","8:40",icon="<span style=color:var(--ok)>"+line("check",19)+"</span>")}{ln("Visa","8:02",icon="<span class=red>"+line("x",19)+"</span>")}</div><div class="dock plain">{nav(1)}</div>'
new = hd("x", "New Login", "check") + f'<div style="height:6px"></div><div class="card">{ln("Name","Linear","ink")}{ln("Website","linear.app","ink")}{ln("Username","mika@example.com","ink")}</div><div class="card"><div style="padding:22px 16px 18px;text-align:center;font-size:19px;line-height:1.5" class="mono">hV<span class=blue>7</span><span class=red>!</span>qRt<span class=blue>2</span>mZ<span class=red>-</span>xKw<span class=blue>94</span>bE<span class=red>@</span>u</div>{ln("Length",f"<span style=color:var(--ink)>20</span>").replace("<span class=\"v \">","<span class=track><i></i></span><span class=v style=margin-left:6px>")}{ln("Numbers","").replace("<span class=\"v \"></span>","<i class=sw></i>")}{ln("Symbols","").replace("<span class=\"v \"></span>","<i class=sw></i>")}<div class="ln" style="justify-content:center;color:var(--blue);font-weight:500">{line("refresh",19)}Regenerate</div></div><div class="card">{ln("Add File","",icon=line("clip",20))}{ln("Add Code","",icon=line("scan",20))}</div>'
def big(t, i): return f'<div class="big">{t}{i}</div>'
more = hd("", "", "settings") + f'<div class="tiles">{big("Devices",color("devices",28))}{big("Generator",art(DICE,28))}{big("Unattended",color("server",28))}{big("Backups",color("backups",28))}{big("Extension",color("browser",28))}{big("Trash",art(TRASH,28))}</div><div class="dock">{find}{nav(2)}</div>'
iphone = f'<style>{CSS}</style><div class="grid">{phone(vault,"Vault")}{phone(sheet,"Approve")}{phone(entry,"Login")}{phone(appr,"Approvals")}{phone(new,"New login")}{phone(more,"More")}</div>'

MAC = CSS + """
.scroll{overflow-x:auto}.win{min-width:700px;height:470px;border:1px solid var(--edge);border-radius:14px;background:var(--page);display:grid;grid-template-columns:158px 212px 1fr;overflow:hidden;font-size:13px}
.side{background:var(--bar);border-right:1px solid var(--edge);padding:12px 9px}.dots{display:flex;gap:7px;padding:2px 5px 16px}.dots i{width:11px;height:11px;border-radius:50%}
.it{display:flex;align-items:center;gap:9px;height:30px;padding:0 9px;border-radius:7px;color:var(--ink)}.it.on{background:var(--fill);font-weight:500}.it em{margin-left:auto;font-style:normal;color:var(--dim);font-size:12px}.it em.hot{background:var(--seal);color:#fff;border-radius:9px;padding:0 6px;font-size:11px;line-height:17px}
.list{border-right:1px solid var(--edge);padding:10px 8px}.fs{height:30px;border:1px solid var(--edge);border-radius:8px;display:flex;align-items:center;gap:7px;padding:0 8px;color:var(--dim);background:var(--raise);margin-bottom:8px}
.m{display:flex;gap:10px;align-items:center;padding:7px 8px;border-radius:8px}.m.on{background:var(--fill)}.m .tile{width:30px;height:30px;border-radius:8px;font-size:13px}.m .s{font-size:12px;margin:0}
.det{padding:14px 20px;min-width:0}.win .card,.pop .card{margin:0 0 14px;border-radius:11px}.win .ln,.pop .ln{min-height:38px;padding:4px 13px;gap:9px}.win .ln .v,.pop .ln .v{gap:9px}
.mb{height:28px;background:var(--bar);border:1px solid var(--edge);border-radius:9px;display:flex;justify-content:flex-end;align-items:center;gap:15px;padding:0 13px;font-size:12.500px}
.pop{width:300px;border:1px solid var(--edge);border-radius:15px;background:var(--page);padding:14px;font-size:13px}.pop .go{height:34px;border-radius:9px;font-size:13px}.pop .seg{margin:0 0 12px;font-size:12px;border-radius:9px}.pop .seg>*{padding:5px 0;border-radius:7px}.pop .two{padding:0}
.pops{display:flex;flex-wrap:wrap;gap:16px;justify-content:flex-end;margin-top:8px;align-items:flex-start}
"""
def it(i, t, n="", on="", hot=""): return f'<div class="it {on}">{line(i,17)}{t}{f"<em class={hot or chr(39)*2}>{n}</em>" if n else ""}</div>'
def m(e, on=""): return f'<div class="m {on}">{re.sub(chr(119)+"idth=.22. height=.22.", "width=\"17\" height=\"17\"", e[0])}<div style="min-width:0"><div class="t">{e[1]}</div><div class="s">{e[2]}</div></div></div>'
side = f'<div class="side"><div class="dots"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></div>{it("vault","All","128","on")}{it("globe","Logins","94")}{it("card","Cards","5")}{it("note","Notes","11")}{it("secrets","Secrets","18")}<div style="height:16px"></div>{it("stamp","Approvals","1","","hot")}{it("devices","Devices")}{it("trash","Trash")}</div>'
mdet = f'<div class="det"><div style="display:flex;align-items:center;gap:11px;margin-bottom:16px"><span class="tile" style="width:36px;height:36px;border-radius:10px">G</span><span style="font-size:17px;font-weight:600" class="grow">GitHub</span>{line("dots",18)}</div><div class="card">{ln("Username","mika@example.com "+line("copy",15))}{ln("Password","••••••••••• "+line("eye",16)+line("copy",15))}{ln("Code","<span class=mono>482 913</span> 18"+line("copy",15),"ink")}{ln("Website","github.com")}</div><div class="card">{ln("Agents","Ask, then cache 8 h "+line("sort",14))}{ln("History","4 "+line("chev",14))}</div><div class="card">{ln("recovery-codes.txt","1 KB",icon=line("clip",16))}</div></div>'
win = f'<div class="scroll"><div class="win">{side}<div class="list"><div style="display:flex;gap:7px"><div class="fs grow">{line("search",15)}Search</div><div class="fs">{line("plus",15)}</div></div>{m(ENT[0],"on")}{"".join(m(e) for e in ENT[1:])}</div>{mdet}</div></div>'
ask = f'<div class="pop"><div style="display:flex;align-items:center;gap:11px;margin-bottom:13px">{mark(34)}<div style="font-weight:600;font-size:14.500px">Cloudflare API token</div></div><div class="card">{ln("Device","silicon")}{ln("Command","<span class=mono style=font-size:12px>wrangler deploy</span>")}{ln("Folder","~/Projects/atlas")}</div><div class="seg"><b>Once</b><span>1 h</span><span>8 h</span><span>24 h</span></div><div class="two"><span class="go no">Deny</span><span class="go">{line("finger",17)}Approve</span></div></div>'
menu = f'<div class="pop"><div class="fs" style="height:34px">{line("link",16)}Paste request link</div><div class="sec" style="padding:6px 2px;font-size:12px">Cached</div><div class="card" style="margin:0">{ln("Postgres","silicon · 5 h "+line("x",14))}{ln("GitHub","Chrome · 40 min "+line("x",14))}</div></div>'
mac = f'<style>{MAC}</style>{win}<div style="height:22px"></div><div class="mb"><span class="mark" style="width:17px;height:17px;font-size:9.500px">印</span><span>Fri 9:41</span></div><div class="pops">{menu}{ask}</div>'

EXT = MAC + """
.ex{height:372px;width:100%;border:1px solid var(--edge);border-radius:16px;background:var(--page);overflow:hidden;font-size:14px;position:relative;display:flex;flex-direction:column}
.eh{display:flex;align-items:center;gap:9px;padding:13px 14px;font-weight:600}.eh svg{margin-left:auto;color:var(--dim)}
.ex .m{margin:0 7px;padding:9px 8px}.ex .m .tile{width:34px;height:34px;border-radius:10px}.fill{margin-left:auto;background:var(--btn);color:var(--btnink);border-radius:99px;padding:5px 14px;font-weight:600;font-size:13px}
.mid{flex:1;display:grid;place-content:center;justify-items:center;gap:16px;text-align:center}
.pin{display:flex;gap:9px}.pin i{width:38px;height:46px;border-radius:11px;border:1px solid var(--edge);background:var(--raise);display:grid;place-items:center;font-style:normal;font-size:20px}
.site{padding:34px 26px;background:var(--bar)}.in{height:42px;border-radius:10px;border:1px solid var(--edge);background:var(--raise);display:flex;align-items:center;padding:0 11px;color:var(--dim)}
.drop{border:1px solid var(--edge);border-radius:13px;background:var(--page);margin-top:6px;padding:5px 0}
"""
def ex(b, cap, c=""): return f'<figure><div class="ex {c}">{b}</div><figcaption>{cap}</figcaption></figure>'
eh = lambda t, i="settings": f'<div class="eh">{mark(22)}{t}{line(i,18)}</div>'
e1 = eh("github.com") + m(ENT[0]).replace("</div></div></div>", '</div></div><span class="fill">Fill</span></div>') + m((tile("G"), "GitHub (work)", "mika@work.example")).replace("</div></div></div>", '</div></div><span class="fill">Fill</span></div>') + f'<div style="border-top:1px solid var(--edge);margin:9px 14px"></div>{m(ENT[1])}{m(ENT[4])}<div style="margin-top:auto;padding:10px 12px;display:flex;gap:8px"><div class="fs grow" style="margin:0;height:36px">{line("search",16)}Search</div><div class="fs" style="margin:0;height:36px">{art(DICE,18)}</div><div class="fs" style="margin:0;height:36px">{line("plus",16)}</div></div>'
e2 = eh("github.com", "x") + f'<div class="mid">{mark(62)}<div style="font-size:18px;font-weight:600">Approve on iPhone or Mac</div><div class="card" style="margin:0;width:250px;border-radius:13px;text-align:left">{ln("Login","GitHub")}{ln("Cache","8 h "+line("sort",15))}</div></div>'
e3 = eh("Locked") + f'<div class="mid">{mark(62)}<div class="pin"><i>•</i><i>•</i><i>•</i><i></i><i></i><i></i></div><span class="blue" style="font-weight:500">Approve instead</span></div>'
e4 = f'<div class="grow site"><div style="font-size:19px;font-weight:600;margin-bottom:16px">Sign in to GitHub</div><div class="in" style="border-color:var(--blue)"><span class="grow">Email</span>{mark(20)}</div><div class="drop">{m(ENT[0])}{m((tile("G"),"GitHub (work)","mika@work.example"))}</div><div class="in" style="margin-top:10px">Password</div></div>'
ext = f'<style>{EXT}</style><div class="grid">{ex(e4,"On the page")}{ex(e1,"Popup")}{ex(e2,"No PIN set")}{ex(e3,"PIN set")}</div>'
for n, h in dict(iphone=iphone, mac=mac, ext=ext).items():
    pathlib.Path(f"docs/mockups/{n}.html").write_text(f'<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body>{h}</body></html>')
