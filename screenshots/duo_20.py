#!/usr/bin/env python3
"""iPhone Duo screenshots for 2.0, at the App Store's two iPhone Duo sizes:
the inner screen at 2007 x 2853 and the outer screen at 1398 x 2034.

Every screen is a real capture from the app in the iPhone Duo simulator, kept in
captures/duo-2.0/ (duo_capture.sh saves them there). This script only adds the
background, the headline and a plain bezel around the capture; it draws none of
the app. Same look as ipad_19.py.

    python3 duo_20.py              # both sets
    python3 duo_20.py inner        # one set
    python3 duo_20.py outer 02     # one screen

Output goes to variants/Duo-2.0/inner/ and variants/Duo-2.0/outer/, RGB with no
alpha channel, exactly the size of the set.
"""
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CAPTURES = ROOT / "captures" / "duo-2.0"
OUT = ROOT / "variants" / "Duo-2.0"

GREEN = dict(bg="linear-gradient(200deg,#009000 0%,#007600 100%)", eyebrow="#BCE39D")
ORANGE = dict(bg="linear-gradient(200deg,#FF4F0C 0%,#FA300C 60%)", eyebrow="#FFD362")
BLUE = dict(bg="linear-gradient(200deg,#001EAA 0%,#0017A6 100%)", eyebrow="#4CC5E9")
PURPLE = dict(bg="linear-gradient(200deg,#B933AD 0%,#9B2593 100%)", eyebrow="#F6CDF2")
BLACK = dict(bg="#000", eyebrow="#00C853")

# Each set: its size, then its screens (id, colors, eyebrow, headline with <br>
# for a line break, and the capture's name in captures/duo-2.0/)
SETS = {
    "inner": dict(W=2007, H=2853, screens=[
        dict(id="01", **GREEN, eb="New · Made for iPhone Duo", head="Unfold for<br>every train.",
             capture="inner-dashboard-portrait"),
        dict(id="02", **ORANGE, eb="Sideways too", head="Your trains,<br>beside the map.",
             capture="inner-dashboard-landscape"),
        dict(id="03", **BLUE, eb="Countdown", head="Know when your<br>train is coming.",
             capture="inner-train-landscape"),
    ]),
    "outer": dict(W=1398, H=2034, screens=[
        dict(id="01", **BLACK, eb="NYC Subway · Free · No ads", head="Your station,<br>folded.",
             capture="outer-nearby"),
        dict(id="02", **PURPLE, eb="Tabs on the side", head="More trains<br>on screen.",
             capture="outer-favorites"),
        dict(id="03", **BLUE, eb="Countdown", head="One train.<br>One number.",
             capture="outer-train"),
    ]),
}

CSS = """
@font-face{font-family:'BG';font-weight:800;src:url('../../../fonts/BricolageGrotesque-800.woff2') format('woff2')}
html,body{margin:0;background:#000}
.board{width:%(W)dpx;height:%(H)dpx;box-sizing:border-box;padding:%(top)dpx %(padx)dpx 0;display:flex;flex-direction:column;
  align-items:center;gap:%(gap)dpx;overflow:hidden;background:%(bg)s;color:#fff;font-family:'BG',system-ui,sans-serif}
.copy{align-self:stretch;display:flex;flex-direction:column;gap:%(copygap)dpx;flex-shrink:0}
.eyebrow{font-size:%(ebsize)dpx;line-height:1;font-weight:800;letter-spacing:1.5px;text-transform:uppercase;color:%(eyebrow)s}
h1{margin:0;font-size:%(h1)dpx;line-height:.93;font-weight:800;letter-spacing:%(track)dpx}
.device{flex-shrink:0;background:#0b0b0c;padding:%(bezel)dpx;border-radius:%(outer)dpx;
  box-shadow:0 0 0 4px rgba(255,255,255,.14),0 80px 160px -40px rgba(0,0,0,.6)}
.device img{display:block;border-radius:%(inner)dpx}
"""


def find_chrome():
    for c in (os.environ.get("CHROME"),
              "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
              "/Applications/Chromium.app/Contents/MacOS/Chromium",
              shutil.which("google-chrome"), shutil.which("chromium"), shutil.which("chromium-browser")):
        if c and Path(c).exists():
            return c
    sys.exit("Could not find Chrome. Set CHROME=/path/to/chrome and run again.")


def device(capture, W, k):
    from PIL import Image
    w, h = Image.open(CAPTURES / (capture + ".png")).size
    # Upright screens run off the bottom edge; a sideways one fits whole
    width = round(W * 0.84) if h > w else round(W - 2 * 140 * k - 52 * k)
    height = round(h * width / w)
    return ('<div class="device"><img src="../../../captures/duo-2.0/%s.png" style="width:%dpx;height:%dpx" alt=""></div>'
            % (capture, width, height))


def main():
    from PIL import Image
    args = sys.argv[1:]
    want_sets = [a for a in args if a in SETS] or list(SETS)
    want_ids = {a for a in args if a not in SETS}
    chrome = find_chrome()
    for name in want_sets:
        spec = SETS[name]
        W, H = spec["W"], spec["H"]
        k = W / 2064   # sizes below are the iPad set's, scaled to this width
        out = OUT / name
        out.mkdir(parents=True, exist_ok=True)
        for s in spec["screens"]:
            if want_ids and s["id"] not in want_ids:
                continue
            if not (CAPTURES / (s["capture"] + ".png")).exists():
                print(name, s["id"], "skipped: no captures/duo-2.0/%s.png yet" % s["capture"])
                continue
            sideways = Image.open(CAPTURES / (s["capture"] + ".png")).size[0] > Image.open(CAPTURES / (s["capture"] + ".png")).size[1]
            css = CSS % dict(W=W, H=H, bg=s["bg"], eyebrow=s["eyebrow"], top=round(170 * k), padx=round(140 * k),
                             gap=round((330 if sideways else 110) * k), copygap=round(36 * k), ebsize=round(68 * k),
                             h1=round(200 * k), track=round(-7 * k), bezel=round(26 * k), outer=round(118 * k),
                             inner=round(92 * k))
            doc = ('<!doctype html><html><head><meta charset="utf-8"><style>%s</style></head><body><div class="board">'
                   '<div class="copy"><div class="eyebrow">%s</div><h1>%s</h1></div>%s</div></body></html>'
                   % (css, s["eb"], s["head"], device(s["capture"], W, k)))
            src = out / (s["id"] + ".html")
            src.write_text(doc)
            dst = out / (s["id"] + ".png")
            subprocess.run([chrome, "--headless=new", "--disable-gpu", "--no-sandbox", "--hide-scrollbars",
                            "--force-device-scale-factor=1", "--window-size=%d,%d" % (W, H),
                            "--allow-file-access-from-files", "--virtual-time-budget=3000",
                            "--screenshot=%s" % dst, src.as_uri()],
                           check=True, capture_output=True)
            im = Image.open(dst)
            if im.size != (W, H):
                sys.exit("%s/%s is %dx%d, not %dx%d" % (name, dst.name, im.size[0], im.size[1], W, H))
            im.convert("RGB").save(dst)
            src.unlink()
            print(name, s["id"], "%dx%d RGB" % (W, H))


if __name__ == "__main__":
    main()
