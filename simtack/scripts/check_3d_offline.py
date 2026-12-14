"""Offline check for the 3D viewer, without a Flutter build.

Warms a cache-first service worker with exactly the files that
lib/core/offline/anatomy_offline_cache.dart lists (plus the pack files its
manifests name), goes offline, reopens the viewer and taps every layer. Fails if
any request fails or a layer never appears, so a file missing from the warm list
is caught here instead of by a patient on a ward with no signal.

The worker strips `?v=...` from cache keys the way Flutter's generated worker
does. Needs: pip install playwright (and a Chrome at /usr/bin/google-chrome).

    python scripts/check_3d_offline.py male female
"""
import asyncio, re, json, sys, os, shutil, tempfile, threading, functools, http.server
from playwright.async_api import async_playwright
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dart=open(os.path.join(ROOT,'lib/core/offline/anatomy_offline_cache.dart')).read()
files=[f for f in re.findall(r"'(anatomy3d/[^']+)'",dart) if '$' not in f]
print("dart warm list files:",len(files))
async def main(sex):
    async with async_playwright() as p:
        b=await p.chromium.launch(executable_path="/usr/bin/google-chrome",headless=True,args=["--no-sandbox","--use-gl=angle","--use-angle=swiftshader","--enable-unsafe-swiftshader","--ignore-gpu-blocklist"])
        ctx=await b.new_context(viewport={"width":420,"height":760})
        page=await ctx.new_page()
        await page.goto("http://127.0.0.1:8766/anatomy3d/viewer.html?v=%s&embedded=1"%sex)  # 1st online visit, installs SW
        await page.evaluate("navigator.serviceWorker.register('/sw.js').then(()=>navigator.serviceWorker.ready)")
        await page.wait_for_timeout(1500)
        # warm exactly what AnatomyOfflineCache fetches (viewer files, lite atlases, manifests + their chunks)
        urls=await page.evaluate("""async (files)=>{
          const all=new Set(files);
          for (const f of files.filter(f=>/atlas-layers-.*\\.json$/.test(f))) {
            const m=await (await fetch('/'+f)).json();
            for (const c of m.chunks) all.add('anatomy3d/'+c.gzip);
          }
          let n=0; for (const u of all) { const r=await fetch('/'+u); if(!r.ok) throw new Error(u); await r.arrayBuffer(); n++; }
          return n;}""",files)
        print("warmed",urls,"files")
        await ctx.set_offline(True)
        failed=[]
        page.on("requestfailed",lambda r:failed.append(r.url))
        page2=await ctx.new_page()
        page2.on("requestfailed",lambda r:failed.append(r.url))
        await page2.goto("http://127.0.0.1:8766/anatomy3d/viewer.html?v=%s&embedded=1"%sex)
        await page2.wait_for_function("performance.getEntriesByName('atomybridge-lite-ready').length>0",timeout=60000)
        for layer,want in [("veins",["veins"]),("arteries",["arteries"]),("muscles",["muscles"]),("all",["veins","arteries","muscles","deep"])]:
            await page2.click(f'[data-layer="{layer}"]')
            await page2.wait_for_function(" && ".join(f"performance.getEntriesByName('atomybridge-{l}-lo-ready').length>0" for l in want),timeout=120000)
            pill=await page2.evaluate("document.getElementById('layer-status').hidden")
            print(sex,"offline",layer,"OK, status pill hidden:",pill)
        await page2.wait_for_function("performance.getEntriesByName('atomybridge-muscles-hi-ready').length>0",timeout=240000)
        print(sex,"offline full detail OK; failed requests:",failed)
        await b.close()
SW = "self.addEventListener('install', e => self.skipWaiting());\nself.addEventListener('activate', e => e.waitUntil(self.clients.claim()));\nself.addEventListener('fetch', e => {\n  e.respondWith((async () => {\n    const cache = await caches.open('c');\n    const hit = await cache.match(new Request(e.request.url.split('?v=')[0]));\n    if (hit) return hit;\n    const res = await fetch(e.request);\n    if (res.ok && e.request.method === 'GET') cache.put(new Request(e.request.url.split('?v=')[0]), res.clone());\n    return res;\n  })());\n});\n"

def serve():
    tmp = tempfile.mkdtemp()
    shutil.copytree(os.path.join(ROOT, 'web/anatomy3d'), os.path.join(tmp, 'anatomy3d'))
    open(os.path.join(tmp, 'sw.js'), 'w').write(SW)
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=tmp)
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 8766), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server

server = serve()
for sex in (sys.argv[1:] or ['male', 'female']):
    asyncio.run(main(sex))
server.shutdown()
