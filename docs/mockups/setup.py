# PROTOTYPE: throwaway setup screens. Reuses the styles and helpers in make.py.
import pathlib, random, shutil, subprocess
exec(pathlib.Path("docs/mockups/make.py").read_text())
def qr(size, text="https://vault.example.com/j#K7QXM2PD"):
    r = random.Random(7); n = 29; cells = set()
    for y in range(n):
        for x in range(n):
            if r.random() < .48: cells.add((x, y))
    for ox, oy in ((0, 0), (n-7, 0), (0, n-7)):
        for y in range(-1, 8):
            for x in range(-1, 8):
                p = (ox+x, oy+y); cells.discard(p)
                if 0 <= x < 7 and 0 <= y < 7 and (x in (0, 6) or y in (0, 6) or (2 <= x <= 4 and 2 <= y <= 4)): cells.add(p)
    d = "".join(f"M{x} {y}h1v1h-1z" for x, y in cells if 0 <= x < n and 0 <= y < n)
    return f'<span style="background:#fff;padding:{size//14}px;border-radius:20px;border:1px solid var(--edge);display:inline-block"><svg width="{size}" height="{size}" viewBox="0 0 {n} {n}" shape-rendering="crispEdges"><path d="{d}" fill="#141414"/></svg></span>'
W = "orbit velvet canoe amber ladder frost pigeon mellow anchor tunnel harvest quiz".split()
S = CSS + """
.foot{position:absolute;left:0;right:0;bottom:0;padding:0 16px 30px;display:grid;gap:10px}
.h1{font-size:25px;font-weight:600;text-align:center;letter-spacing:-.2px}
.words{display:grid;grid-template-columns:1fr 1fr;gap:9px;padding:0 16px}.w{height:46px;border:1px solid var(--edge);background:var(--raise);border-radius:14px;display:flex;align-items:center;gap:10px;padding:0 13px;font-weight:500}.w em{font-style:normal;color:var(--dim);font-size:13px;width:17px;text-align:right;font-weight:400}.w.now{border-color:var(--blue)}
.dotsrow{display:flex;gap:16px;justify-content:center}.dotsrow i{width:14px;height:14px;border-radius:50%;border:1.500px solid var(--ink)}.dotsrow i.f{background:var(--ink)}
.pad{display:grid;grid-template-columns:repeat(3,74px);gap:13px 22px;justify-content:center}.pad span{height:74px;border-radius:50%;background:var(--fill);display:grid;place-items:center;font-size:29px}.pad .n{background:none}
.kb{position:absolute;left:0;right:0;bottom:0;background:var(--fill);border-radius:26px 26px 0 0;padding:9px 5px 34px;display:grid;gap:9px}.kb div{display:flex;justify-content:center;gap:5px}.kb span{background:var(--raise);border-radius:6px;height:40px;flex:0 1 31px;display:grid;place-items:center;font-size:19px}
.kb .sug span{flex:1;background:none;font-size:16px;height:30px;border-radius:0}.kb .sug span+span{border-left:1px solid var(--edge)}
.chips{display:flex;flex-wrap:wrap;gap:9px;justify-content:center;padding:0 16px}.chips span{padding:11px 18px;border:1px solid var(--edge);background:var(--raise);border-radius:99px;font-weight:500}
"""
def go(t, no="", ic=""): return f'<span class="go {no}">{ic}{t}</span>'
def word(i, t="", c=""): return f'<span class="w {c}"><em>{i}</em>{t}</span>'
welcome = f'<div style="display:grid;justify-items:center;gap:20px;padding-top:150px">{mark(104)}<div class="h1" style="font-size:31px">Inkan</div></div><div class="foot">{go("Create Vault")}{go("Join a Vault","no")}<span class="go blue" style="background:none">Recover</span></div>'
connect = hd("back","Server","scan") + f'<div style="height:6px"></div><div class="card">{ln("Address","vault.example.com","ink")}{ln("Setup code","K7QX-M2PD","ink mono")}</div><div class="foot">{go("Continue")}</div>'
phrase = hd("back","Recovery Phrase","") + '<div style="height:10px"></div><div class="words">' + "".join(word(i+1, w) for i, w in enumerate(W)) + f'</div><div class="foot">{go("I Wrote It Down")}</div>'
check = hd("back","Check","") + f'<div style="height:10px"></div><div class="words" style="grid-template-columns:1fr">{word(3,"canoe")}{word(7,"","now")}{word(11)}</div><div style="height:26px"></div><div class="chips">' + "".join(f"<span>{w}</span>" for w in ["harvest","amber","pigeon","quiz","velvet","tunnel"]) + f'</div><div class="foot"><span class="go no" style="color:var(--dim)">Continue</span></div>'
pin = hd("back","Set a PIN","") + '<div style="height:36px"></div><div class="dotsrow">' + '<i class="f"></i>'*3 + '<i></i>'*3 + '</div><div style="height:44px"></div><div class="pad">' + "".join(f"<span>{i}</span>" for i in range(1,10)) + f'<span class="n">{line("face",30)}</span><span>0</span><span class="n">{line("back",26)}</span></div>'
kb = '<div class="kb"><div class="sug"><span>ladder</span><span>lady</span><span>lake</span></div>' + "".join("<div>" + "".join(f"<span>{c}</span>" for c in r) + "</div>" for r in ("qwertyuiop","asdfghjkl","zxcvbnm")) + "</div>"
recover = hd("back","Recover","") + '<div style="height:4px"></div><div class="words">' + "".join(word(i+1, W[i] if i < 4 else ("la" if i == 4 else ""), "now" if i == 4 else "") for i in range(12)) + "</div>" + kb
join = hd("back","Join a Vault","") + f'<div style="display:grid;justify-items:center;gap:26px;padding-top:44px">{qr(232)}<div class="h1" style="font-size:21px">Scan with your iPhone</div></div><div class="foot">{go("Copy Link","no",line("link",20))}</div>'
add = hd("","Devices","scan") + f'<div class="card" style="margin-top:6px">{ln("iPhone","Now",icon=color("devices",24))}{ln("silicon","Meeting point",icon=color("server",24))}</div><div style="position:absolute;inset:0;background:var(--veil)"></div><div class="sheet"><div style="display:grid;justify-items:center;gap:12px;padding-bottom:18px">{color("laptop",60)}<div style="font-size:20px;font-weight:600">Add oxygen?</div></div><div class="card">{ln("Kind","Mac app")}{ln("Key","<span class=mono style=font-size:14px>7F2A 91C4</span>")}<div class="ln">Can approve<i class="sw"></i></div></div><div class="two"><span class="go no">Cancel</span>{go("Add","",line("face",21))}</div></div>'
ph = f'<style>{S}</style><div class="grid">{phone(welcome,"1. Welcome")}{phone(connect,"2. Connect")}{phone(phrase,"3. Phrase")}{phone(check,"4. Check three words")}{phone(pin,"5. PIN, after Face ID")}{phone(recover,"Recover")}{phone(join,"New device")}{phone(add,"Your iPhone, after scanning it")}</div>'

M = MAC + S + """
.sw2{min-width:0;height:388px;border:1px solid var(--edge);border-radius:14px;background:var(--page);font-size:13px;position:relative;padding:12px 24px}
.sw2 .h1{font-size:19px;margin:16px 0 20px}.sw2 .foot{padding:0 24px 20px;grid-template-columns:1fr auto;align-items:center}.sw2 .go{height:33px;border-radius:9px;font-size:13px;padding:0 20px}
.sw2 .words{grid-template-columns:repeat(3,1fr);gap:8px;padding:0}.sw2 .w{height:38px;border-radius:9px;padding:0 9px;gap:7px}.sw2 .w em{font-size:11px;width:14px}
.opt{display:flex;align-items:center;gap:13px;border:1px solid var(--edge);background:var(--raise);border-radius:12px;height:56px;padding:0 15px;margin-bottom:9px;font-weight:500;font-size:14px}.opt.on{border-color:var(--ink);box-shadow:inset 0 0 0 1px var(--ink)}
.sw2 .card{margin:0;border-radius:11px}.sw2 .ln{min-height:40px;padding:4px 13px}
.term{background:#111214;color:#e8e8ea;border-radius:14px;padding:16px 18px;font-size:12.500px;line-height:1.650;white-space:pre-wrap;height:388px;overflow:hidden}.term b{color:#7fe0a8;font-weight:500}.term u{color:#8ab4ff;text-decoration:none}.term i{color:#8e8e96;font-style:normal}
.g2{display:grid;grid-template-columns:repeat(auto-fit,minmax(310px,1fr));gap:22px 18px}.g2 figure{max-width:none}
"""
DOTS = '<div class="dots" style="padding:0"><i style="background:#ff5f57"></i><i style="background:#febc2e"></i><i style="background:#28c840"></i></div>'
def w2(t, b, f, cap): return f'<figure><div class="sw2">{DOTS}<div class="h1">{t}</div>{b}<div class="foot"><span></span>{f}</div></div><figcaption>{cap}</figcaption></figure>'
def opt(i, t, on=""): return f'<div class="opt {on}">{i}{t}</div>'
where = opt(color("laptop",27),"This Mac","on") + opt(color("server",27),"Another computer")
expose = opt(line("globe",23),"My own address") + opt(line("link",23),"Cloudflare Tunnel","on") + f'<div class="card" style="margin-top:14px">{ln("API token","••••••••••••","ink")}{ln("Address","vault.example.com "+line("sort",14),"ink")}</div>'
words = '<div class="words">' + "".join(word(i+1, w) for i, w in enumerate(W)) + "</div>"
touch = f'<div style="display:grid;justify-items:center;padding:34px 0 0;color:var(--seal)">{line("finger",92)}</div>'
t1 = '<div class="term mono"><i>silicon</i> $ inkan serve\n\nListening on <b>127.0.0.1:7900</b>\n\nOpen Inkan on your Mac or iPhone:\n\n  Address     <u>https://vault.example.com</u>\n  Setup code  <b>K7QX-M2PD</b>\n\nWaiting…\n<b>✓</b> Vault created by oxygen\n<b>✓</b> silicon added</div>'
t2 = '<div class="term mono"><i>silicon</i> $ inkan env cloudflare/api-token -- \\\n            wrangler deploy\n\nWaiting for approval\n<u>https://vault.example.com/r/9KD2#u8Zt…</u>\n\n<b>✓</b> Approved by iPhone, cached for 8 h\n\nDeployed atlas\n\n<i>silicon</i> $ inkan insert stripe/key --stdin &lt; key\n\n<b>✓</b> Saved stripe/key</div>'
fig = lambda b, c: f'<figure>{b}<figcaption>{c}</figcaption></figure>'
mc = f'<style>{M}</style><div class="g2">{w2("Where should your vault live?",where,go("Continue"),"1. First meeting point")}{w2("Public address",expose,go("Continue"),"2. If it is this Mac")}{w2("Recovery phrase",words,go("I Wrote It Down"),"3. Phrase, then the same check")}{w2("Unlock with Touch ID",touch,go("Turn On"),"4. Touch ID, then a PIN")}{fig(t1,"If the vault starts on another computer")}{fig(t2,"Reading needs you, writing does not")}</div>'
for n, h in dict(setup_iphone=ph, setup_mac=mc).items():
    pathlib.Path(f"docs/mockups/{n}.html").write_text(f'<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body>{h}</body></html>')
