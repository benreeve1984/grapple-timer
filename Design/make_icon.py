import math, subprocess, sys
def arc(cx, cy, r, a0, a1):
    # angles in degrees clockwise from 12 o'clock
    def pt(a):
        t = math.radians(a - 90)
        return cx + r*math.cos(t), cy + r*math.sin(t)
    x0,y0 = pt(a0); x1,y1 = pt(a1)
    large = 1 if (a1-a0) % 360 > 180 else 0
    return f"M{x0:.1f},{y0:.1f} A{r},{r} 0 {large} 1 {x1:.1f},{y1:.1f}"

def figure(color, flip, knock="#14161B"):
    # one grappler, drawn for the left side, leaning right into a collar tie
    ax, ay = (548,548) if flip else (516,530)
    t = 'transform="translate(1024,0) scale(-1,1)"' if flip else ''
    return f'''<g {t} fill="none" stroke="{color}" stroke-width="58" stroke-linecap="round" stroke-linejoin="round">
      <circle cx="436" cy="398" r="50" fill="{color}" stroke="none"/>
      <path d="M452,488 C400,540 372,600 372,668"/>
      <path d="M456,496 L{ax},{ay}" stroke="{knock}" stroke-width="86"/>
      <path d="M452,488 C400,540 372,600 372,668"/>
      <path d="M456,496 L{ax},{ay}"/>
    </g>'''

def svg(variant):
    bg0, bg1 = ("#1B1E26", "#0C0D11")
    ring, track = "#FF5E3D", "#FF5E3D"
    a, b = "#FFFFFF", "#56ABFF"
    if variant == "dark":
        bg0, bg1 = "#000000", "#000000"
    if variant == "tinted":
        bg0 = bg1 = "#000000"; ring = track = "#FFFFFF"; a = "#FFFFFF"; b = "#9A9A9A"
    knock = "#000000" if variant != "light" else "#14161B"
    cx, cy, r = 512, 512, 348
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bg0}"/><stop offset="1" stop-color="{bg1}"/></linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#bg)"/>
  <circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="{track}" stroke-opacity="0.20" stroke-width="68"/>
  <path d="{arc(cx,cy,r,0,285)}" fill="none" stroke="{ring}" stroke-width="68" stroke-linecap="round"/>
  <g transform="translate(512,540) scale(1.24) translate(-512,-540)">
  {figure(a, False, knock)}
  {figure(b, True, knock)}
  </g>
</svg>'''

for v in ("light","dark","tinted"):
    open(f"{v}.svg","w").write(svg(v))
    subprocess.run(["rsvg-convert","-w","1024","-h","1024",f"{v}.svg","-o",f"{v}.png"],check=True)
