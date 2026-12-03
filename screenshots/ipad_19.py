#!/usr/bin/env python3
"""iPad screenshots for 1.9, the iPad edition, at 2064 x 2752 (13-inch iPad).

Every screen is a real capture from the app in the iPad Pro 13-inch (M5)
Simulator, kept in captures/ipad-1.9/. This script only adds the background,
the headline and a plain bezel around the capture; it draws none of the app.

    python3 ipad_19.py            # all screens
    python3 ipad_19.py 01 03      # some

Output goes to variants/iPad-1.9/, RGB with no alpha channel, exactly 2064 x 2752.
"""
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CAPTURES = ROOT / "captures" / "ipad-1.9"
OUT = ROOT / "variants" / "iPad-1.9"
W, H = 2064, 2752
PADX = 140

# Background, eyebrow colour, eyebrow, headline (<br> breaks the line), capture
SCREENS = [
    dict(id="01", bg="linear-gradient(200deg,#009000 0%,#007600 100%)", eyebrow="#BCE39D",
         eb="New · Made for iPad", head="Every train,<br>one screen.", capture="dashboard-portrait"),
    dict(id="02", bg="linear-gradient(200deg,#FF4F0C 0%,#FA300C 60%)", eyebrow="#FFD362",
         eb="Line maps · Live trains", head="Watch your train<br>come to you.", capture="linemap-portrait"),
    dict(id="03", bg="linear-gradient(200deg,#001EAA 0%,#0017A6 100%)", eyebrow="#4CC5E9",
         eb="Countdown", head="Know when your<br>train is coming.", capture="train-portrait"),
    dict(id="04", bg="linear-gradient(200deg,#B933AD 0%,#9B2593 100%)", eyebrow="#F6CDF2",
         eb="Stations", head="Every line,<br>both ways.", capture="station-portrait"),
    dict(id="05", bg="#000", eyebrow="#00C853",
         eb="Portrait or landscape", head="Turn it<br>sideways.", capture="dashboard-landscape"),
    dict(id="06", bg="#000", eyebrow="#00C853",
         eb="NYC Subway · Free · No ads", head="Ready in<br>a few taps.", capture="welcome-portrait"),
]

CSS = """
@font-face{font-family:'BG';font-weight:800;src:url('../../fonts/BricolageGrotesque-800.woff2') format('woff2')}
html,body{margin:0;background:#000}
.board{width:%(W)dpx;height:%(H)dpx;box-sizing:border-box;padding:170px %(PADX)dpx 0;display:flex;flex-direction:column;
  align-items:center;gap:%(gap)dpx;overflow:hidden;background:%(bg)s;color:#fff;font-family:'BG',system-ui,sans-serif}
.copy{align-self:stretch;display:flex;flex-direction:column;gap:36px;flex-shrink:0}
.eyebrow{font-size:68px;line-height:1;font-weight:800;letter-spacing:1.5px;text-transform:uppercase;color:%(eyebrow)s}
h1{margin:0;font-size:200px;line-height:.93;font-weight:800;letter-spacing:-7px}
.device{flex-shrink:0;background:#0b0b0c;padding:26px;border-radius:118px;
  box-shadow:0 0 0 4px rgba(255,255,255,.14),0 80px 160px -40px rgba(0,0,0,.6)}
.device img{display:block;border-radius:92px}
"""


def find_chrome():
    for c in (os.environ.get("CHROME"),
              "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
              "/Applications/Chromium.app/Contents/MacOS/Chromium",
              shutil.which("google-chrome"), shutil.which("chromium"), shutil.which("chromium-browser")):
        if c and Path(c).exists():
            return c
    sys.exit("Could not find Chrome. Set CHROME=/path/to/chrome and run again.")


def device(capture):
    from PIL import Image
    w, h = Image.open(CAPTURES / (capture + ".png")).size
    # Portrait screens run off the bottom edge; a landscape one fits whole
    width = 1732 if h > w else W - 2 * PADX - 52
    height = round(h * width / w)
    return ('<div class="device"><img src="../../captures/ipad-1.9/%s.png" style="width:%dpx;height:%dpx" alt=""></div>'
            % (capture, width, height))


def main():
    from PIL import Image
    want = set(sys.argv[1:])
    chrome = find_chrome()
    OUT.mkdir(parents=True, exist_ok=True)
    for s in SCREENS:
        if want and s["id"] not in want:
            continue
        landscape = "landscape" in s["capture"]
        css = CSS % dict(W=W, H=H, PADX=PADX, bg=s["bg"], eyebrow=s["eyebrow"], gap=330 if landscape else 110)
        doc = ('<!doctype html><html><head><meta charset="utf-8"><style>%s</style></head><body><div class="board">'
               '<div class="copy"><div class="eyebrow">%s</div><h1>%s</h1></div>%s</div></body></html>'
               % (css, s["eb"], s["head"], device(s["capture"])))
        src = OUT / (s["id"] + ".html")
        src.write_text(doc)
        dst = OUT / (s["id"] + ".png")
        subprocess.run([chrome, "--headless=new", "--disable-gpu", "--no-sandbox", "--hide-scrollbars",
                        "--force-device-scale-factor=1", "--window-size=%d,%d" % (W, H),
                        "--allow-file-access-from-files", "--virtual-time-budget=3000",
                        "--screenshot=%s" % dst, src.as_uri()],
                       check=True, capture_output=True)
        im = Image.open(dst)
        if im.size != (W, H):
            sys.exit("%s is %dx%d, not %dx%d" % (dst.name, im.size[0], im.size[1], W, H))
        im.convert("RGB").save(dst)
        src.unlink()
        print(s["id"], "%dx%d RGB" % (W, H))


if __name__ == "__main__":
    main()
