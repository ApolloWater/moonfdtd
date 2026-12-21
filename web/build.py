"""Build the static site and its self-contained counterpart."""
import base64
import gzip
import html as markup
import json
from pathlib import Path
import shutil
import subprocess

web = Path(__file__).resolve().parent
root = web.parent
site = root / "dist" / "site"
site.mkdir(parents=True, exist_ok=True)
for target, ext in [("wasm-gc", "wasm"), ("js", "js")]:
    subprocess.run(["moon", "build", "web/engine", "--target", target,
                    "--release", "--frozen", "--deny-warn"], cwd=root, check=True)
    path = root / "_build" / target / "release/build/web/engine" / ("engine."+ext)
    shutil.copyfile(path, site / path.name)
for filename in ("style.css", "lab.js"):
    shutil.copyfile(web / filename, site / filename)
wasm = (site / "engine.wasm").read_bytes()
payload = json.dumps(dict(wasm=base64.b64encode(wasm).decode(),
                          js=(site / "engine.js").read_text()))
js = (web / "lab.js").read_text().replace("const inline = null", "const inline = "+payload)
notices = "\n".join((root / name).read_text() for name in ("THIRD_PARTY_NOTICES", "LICENSE"))
page = (web / "index.html").read_text().replace("__NOTICES__", markup.escape(notices))
(site / "index.html").write_text(page)
html = page.replace(
    '<link rel="stylesheet" href="style.css">',
    "<style>"+(web / "style.css").read_text()+"</style>").replace(
    '<script type="module" src="lab.js"></script>',
    '<script type="module">'+js.replace("</script", r"<\/script")+"</script>")
(site.parent / "moonfdtd.html").write_text(html, encoding="utf-8")
print(f"Wasm-GC {len(wasm)} bytes | gzip -9 {len(gzip.compress(wasm, 9, mtime=0))} bytes")
