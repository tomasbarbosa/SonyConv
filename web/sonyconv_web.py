#!/usr/bin/env python3
"""SonyConv — website local para transferir fotos originais da Sony A6000.

Uso (num Mac/PC/Linux ligado ao Wi-Fi "DIRECT-xxxx" da câmara):

    python3 web/sonyconv_web.py
    # abre http://127.0.0.1:8080 no navegador

Opções:
    --camera URL   endereço da descrição UPnP (padrão: http://192.168.122.1:64321/DmsRmtDesc.xml)
    --out PASTA    onde guardar os originais (padrão: ~/Pictures/SonyA6000)
    --port N       porta do website (padrão: 8080)

Só usa a biblioteca padrão do Python 3.8+. Os ficheiros são gravados byte a byte,
sem qualquer conversão ou redimensionamento.
"""
import argparse
import html
import json
import os
import re
import threading
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
import xml.etree.ElementTree as ET
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DEFAULT_CAMERA = "http://192.168.122.1:64321/DmsRmtDesc.xml"
TIMEOUT = 30


def local(tag):
    return tag.rsplit("}", 1)[-1]


def find_all(node, name):
    return [e for e in node.iter() if local(e.tag) == name]


def find_first(node, name):
    for e in node.iter():
        if local(e.tag) == name:
            return e
    return None


def child(node, name):
    for e in node:
        if local(e.tag) == name:
            return e
    return None


def text(node):
    return (node.text or "").strip() if node is not None else ""


class CameraError(Exception):
    pass


def http(url, data=None, headers=None, timeout=TIMEOUT):
    req = urllib.request.Request(url, data=data, headers=headers or {}, method="POST" if data else "GET")
    try:
        return urllib.request.urlopen(req, timeout=timeout)
    except urllib.error.HTTPError as e:
        return e  # o corpo pode ter um SOAP Fault
    except (urllib.error.URLError, OSError) as e:
        raise CameraError(
            "Não foi possível contactar a câmara. Confirma que o computador está ligado ao Wi-Fi "
            f"DIRECT-… da câmara e que ela está em 'Enviar p/ Smartphone'. ({e})")


# ---------------------------------------------------------------- UPnP / DLNA

class Resource:
    def __init__(self, url, protocol_info, size=None, width=None, height=None):
        self.url, self.protocol_info, self.size, self.width, self.height = url, protocol_info, size, width, height
        parts = protocol_info.split(":", 3)
        self.mime = parts[2].strip().lower() if len(parts) >= 3 else ""
        params = {}
        if len(parts) == 4:
            for p in parts[3].split(";"):
                if "=" in p:
                    k, v = p.split("=", 1)
                    params[k.strip().upper()] = v.strip()
        self.profile = params.get("DLNA.ORG_PN", "").upper() or None
        ci = params.get("DLNA.ORG_CI")
        self.converted = True if ci == "1" else False if ci == "0" else None

    @property
    def pixels(self):
        return self.width * self.height if self.width and self.height else None


def profile_rank(r):
    p = r.profile
    if not p:
        return 3
    for i, suf in enumerate(("_TN", "_SM", "_MED")):
        if p.endswith(suf):
            return i
    return 3


def original_rank(r):
    return {False: 2, None: 1, True: 0}[r.converted]


def is_better(a, b):
    if original_rank(a) != original_rank(b):
        return original_rank(a) > original_rank(b)
    if a.size and b.size and a.size != b.size:
        return a.size > b.size
    if a.pixels and b.pixels and a.pixels != b.pixels:
        return a.pixels > b.pixels
    return profile_rank(a) > profile_rank(b)


def pick_original(resources, kind):
    prefix = "image/" if kind == "photo" else "video/"
    cands = [r for r in resources if r.mime.startswith(prefix)] or [r for r in resources if not r.mime]
    best = None
    for r in cands:
        if best is None or is_better(r, best):
            best = r
    return best


def pick_thumbnail(resources, album_art):
    if album_art:
        return album_art
    imgs = [r for r in resources if r.mime.startswith("image/")]
    for suf in ("_TN", "_SM"):
        for r in imgs:
            if r.profile and r.profile.endswith(suf):
                return r.url
    best = None
    for r in imgs:
        if best is None or is_better(best, r):
            best = r
    return best.url if best else None


SAFE_NAME = re.compile(r'[/\\:?%*|"<>\x00]')


def safe_filename(title, res, kind):
    name = SAFE_NAME.sub("_", title).strip()
    if name in ("", ".", ".."):
        name = os.path.splitext(os.path.basename(urllib.parse.urlparse(res.url).path))[0] or (
            "foto" if kind == "photo" else "video")
    if not os.path.splitext(name)[1]:
        ext = os.path.splitext(urllib.parse.urlparse(res.url).path)[1]
        if not ext:
            ext = {"image/jpeg": ".JPG", "image/png": ".PNG", "video/mp4": ".MP4", "video/quicktime": ".MOV"}.get(
                res.mime, ".JPG" if kind == "photo" else ".MP4")
        name += ext
    return name


class Camera:
    def __init__(self, description_url):
        self.description_url = description_url
        self.control_url = None
        self.service_type = None
        self.name = None

    def discover(self):
        resp = http(self.description_url)
        body = resp.read()
        if resp.getcode() >= 300:
            raise CameraError(f"A câmara respondeu HTTP {resp.getcode()}")
        root = ET.fromstring(body)
        base = text(child(root, "URLBase")) or self.description_url
        self.name = text(find_first(root, "friendlyName")) or None
        for svc in find_all(root, "service"):
            stype = text(child(svc, "serviceType"))
            if ":service:ContentDirectory:" in stype:
                self.control_url = urllib.parse.urljoin(base, text(child(svc, "controlURL")))
                self.service_type = stype
                return
        raise CameraError("A câmara não anunciou o serviço ContentDirectory.")

    def browse(self, object_id):
        objects, start = [], 0
        while True:
            body = (
                '<?xml version="1.0" encoding="utf-8"?>'
                '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                f'<u:Browse xmlns:u="{html.escape(self.service_type)}">'
                f'<ObjectID>{html.escape(object_id)}</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag>'
                f'<Filter>*</Filter><StartingIndex>{start}</StartingIndex><RequestedCount>50</RequestedCount>'
                '<SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>').encode()
            resp = http(self.control_url, body, {
                "Content-Type": 'text/xml; charset="utf-8"',
                "SOAPACTION": f'"{self.service_type}#Browse"'})
            data = resp.read()
            root = ET.fromstring(data)
            fault = find_first(root, "Fault")
            if fault is not None:
                desc = text(find_first(fault, "errorDescription")) or text(find_first(fault, "faultstring"))
                raise CameraError(f"A câmara recusou o pedido: {desc}")
            if resp.getcode() >= 300:
                raise CameraError(f"A câmara respondeu HTTP {resp.getcode()}")
            didl = text(find_first(root, "Result"))
            page = self.parse_didl(didl) if didl else []
            objects.extend(page)
            returned = int(text(find_first(root, "NumberReturned")) or len(page))
            total = int(text(find_first(root, "TotalMatches")) or returned)
            returned = max(returned, len(page))
            start += returned
            if returned == 0 or start >= total:
                return objects

    def parse_didl(self, didl):
        root = ET.fromstring(didl)
        out = []
        for node in root:
            tag = local(node.tag)
            if tag not in ("container", "item"):
                continue
            resources = []
            for r in node:
                if local(r.tag) != "res" or not text(r):
                    continue
                size = r.get("size")
                w = h = None
                m = re.fullmatch(r"\s*(\d+)\s*[xX]\s*(\d+)\s*", r.get("resolution", ""))
                if m:
                    w, h = int(m.group(1)), int(m.group(2))
                resources.append(Resource(urllib.parse.urljoin(self.control_url, text(r)),
                                          r.get("protocolInfo", ""),
                                          int(size) if size and size.strip().isdigit() else None, w, h))
            art = text(child(node, "albumArtURI"))
            out.append({
                "id": node.get("id", ""), "container": tag == "container",
                "title": text(child(node, "title")), "class": text(child(node, "class")).lower(),
                "date": text(child(node, "date")) or None, "resources": resources,
                "art": urllib.parse.urljoin(self.control_url, art) if art else None})
        return out

    def list_media(self):
        queue, visited, seen, media = [("0", 0)], set(), set(), []
        while queue:
            oid, depth = queue.pop(0)
            if oid in visited:
                continue
            visited.add(oid)
            for o in self.browse(oid):
                if o["container"]:
                    if depth < 10 and o["id"]:
                        queue.append((o["id"], depth + 1))
                    continue
                cls, mimes = o["class"], [r.mime for r in o["resources"]]
                if cls.startswith("object.item.videoitem"):
                    kind = "video"
                elif cls.startswith("object.item.imageitem") or any(m.startswith("image/") for m in mimes):
                    kind = "photo"
                elif any(m.startswith("video/") for m in mimes):
                    kind = "video"
                else:
                    continue
                orig = pick_original(o["resources"], kind)
                if not orig or orig.url in seen:
                    continue
                seen.add(orig.url)
                media.append({"id": str(len(media)), "filename": safe_filename(o["title"], orig, kind), "kind": kind,
                              "date": o["date"], "size": orig.size, "url": orig.url, "mime": orig.mime,
                              "thumb": pick_thumbnail(o["resources"], o["art"])})
        media.sort(key=lambda m: (m["date"] or "", m["filename"]), reverse=True)
        for i, m in enumerate(media):
            m["id"] = str(i)
        return media


def download(item, out_dir):
    """Grava o original byte a byte; verifica o tamanho; nunca sobrescreve um ficheiro diferente."""
    os.makedirs(out_dir, exist_ok=True)
    final = os.path.join(out_dir, item["filename"])
    if os.path.exists(final) and item["size"] and os.path.getsize(final) == item["size"]:
        return final, True
    base, ext = os.path.splitext(final)
    n = 1
    while os.path.exists(final):
        final = f"{base}_{n}{ext}"
        n += 1
    tmp = final + ".part"
    resp = http(item["url"], timeout=120)
    if resp.getcode() >= 300:
        raise CameraError(f"HTTP {resp.getcode()} ao transferir {item['filename']}")
    expected = item["size"] or (int(resp.headers["Content-Length"]) if resp.headers.get("Content-Length") else None)
    received = 0
    try:
        with open(tmp, "wb") as f:
            while True:
                chunk = resp.read(1 << 20)
                if not chunk:
                    break
                f.write(chunk)
                received += len(chunk)
        if expected and received != expected:
            raise CameraError(f"Transferência incompleta de {item['filename']} ({received}/{expected} bytes)")
        if item["mime"] in ("image/jpeg", "image/jpg"):
            with open(tmp, "rb") as f:
                if f.read(2) != b"\xff\xd8":
                    raise CameraError(f"{item['filename']} não é um JPEG válido")
        os.replace(tmp, final)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    return final, False


# ---------------------------------------------------------------- estado e servidor web

class State:
    def __init__(self, camera_url, out_dir):
        self.camera = Camera(camera_url)
        self.out_dir = out_dir
        self.media = []
        self.lock = threading.Lock()
        self.job = {"running": False, "done": 0, "total": 0, "current": None, "errors": [], "saved": [],
                    "skipped": 0}

    def scan(self):
        self.camera.discover()
        media = self.camera.list_media()
        with self.lock:
            self.media = media
        return media

    def start_job(self, ids):
        with self.lock:
            if self.job["running"]:
                raise CameraError("Já há uma transferência em curso.")
            by_id = {m["id"]: m for m in self.media}
            items = [by_id[i] for i in ids if i in by_id]
            self.job = {"running": True, "done": 0, "total": len(items), "current": None, "errors": [],
                        "saved": [], "skipped": 0}
        threading.Thread(target=self._run, args=(items,), daemon=True).start()

    def _run(self, items):
        for item in items:
            with self.lock:
                self.job["current"] = item["filename"]
            try:
                try:
                    path, existed = download(item, self.out_dir)
                except CameraError:
                    path, existed = download(item, self.out_dir)  # uma nova tentativa
                with self.lock:
                    if existed:
                        self.job["skipped"] += 1
                    else:
                        self.job["saved"].append(os.path.basename(path))
            except Exception as e:  # noqa: BLE001 — reportar qualquer falha ao utilizador
                with self.lock:
                    self.job["errors"].append(f"{item['filename']}: {e}")
            with self.lock:
                self.job["done"] += 1
        with self.lock:
            self.job["running"] = False
            self.job["current"] = None


PAGE = r"""<!DOCTYPE html>
<html lang="pt">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SonyConv</title>
<style>
  :root { color-scheme: light dark; --accent: #f47a2e; --bg: #fafafa; --card: #fff; --fg: #1c1c1e; --muted: #6e6e73; }
  @media (prefers-color-scheme: dark) { :root { --bg: #111113; --card: #1c1c1e; --fg: #f2f2f7; --muted: #98989f; } }
  * { box-sizing: border-box; }
  body { margin: 0; font: 15px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: var(--bg); color: var(--fg); }
  header { position: sticky; top: 0; z-index: 2; display: flex; gap: 12px; align-items: center; flex-wrap: wrap;
           padding: 12px 20px; background: color-mix(in srgb, var(--bg) 85%, transparent); backdrop-filter: blur(12px);
           border-bottom: 1px solid color-mix(in srgb, var(--fg) 10%, transparent); }
  h1 { font-size: 18px; margin: 0 auto 0 0; }
  button { font: inherit; border: 0; border-radius: 10px; padding: 9px 16px; cursor: pointer; background: color-mix(in srgb, var(--fg) 8%, transparent); color: var(--fg); }
  button.primary { background: var(--accent); color: #fff; font-weight: 600; }
  button:disabled { opacity: .45; cursor: default; }
  main { padding: 20px; max-width: 1200px; margin: 0 auto; }
  .steps { background: var(--card); border-radius: 14px; padding: 18px 22px; max-width: 640px; }
  .steps li { margin: 6px 0; }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 6px; }
  .cell { position: relative; aspect-ratio: 1; background: var(--card); border-radius: 8px; overflow: hidden; cursor: pointer; outline: 3px solid transparent; outline-offset: -3px; }
  .cell img { width: 100%; height: 100%; object-fit: cover; display: block; }
  .cell .ph { display: grid; place-items: center; height: 100%; font-size: 40px; opacity: .6; }
  .cell.sel { outline-color: var(--accent); }
  .cell .tick { position: absolute; top: 6px; right: 6px; width: 22px; height: 22px; border-radius: 50%; border: 2px solid #fff; background: rgba(0,0,0,.25); }
  .cell.sel .tick { background: var(--accent); }
  .cell .name { position: absolute; left: 0; right: 0; bottom: 0; padding: 4px 6px; font-size: 11px; color: #fff; background: linear-gradient(transparent, rgba(0,0,0,.6)); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .status { color: var(--muted); }
  .error { color: #d33; white-space: pre-wrap; }
  progress { width: 220px; accent-color: var(--accent); }
</style>
</head>
<body>
<header>
  <h1>SonyConv</h1>
  <span class="status" id="status"></span>
  <progress id="prog" hidden></progress>
  <button id="scan">Ligar / atualizar</button>
  <button id="all" disabled>Selecionar todas</button>
  <button id="none" disabled>Limpar</button>
  <button id="go" class="primary" disabled>Transferir originais</button>
</header>
<main>
  <div class="steps" id="help">
    <strong>Como ligar</strong>
    <ol>
      <li>Na câmara: MENU → Sem fios → <em>Enviar p/ Smartphone</em> → <em>Selec. no Smartphone</em>.</li>
      <li>Liga este computador ao Wi-Fi <code>DIRECT-xxxx:ILCE-6000</code> com a palavra-passe mostrada na câmara.</li>
      <li>Carrega em <strong>Ligar / atualizar</strong>.</li>
    </ol>
    <p class="status">Os originais são guardados byte a byte em <code id="outdir"></code> — sem redimensionar nem recomprimir.</p>
  </div>
  <p class="error" id="err"></p>
  <div class="grid" id="grid"></div>
</main>
<script>
const $ = id => document.getElementById(id);
let media = [], sel = new Set(), polling = null;

function setStatus(t) { $("status").textContent = t; }
function setError(t) { $("err").textContent = t || ""; }
function refreshButtons(busy) {
  $("go").disabled = busy || sel.size === 0;
  $("all").disabled = $("none").disabled = busy || media.length === 0;
  $("scan").disabled = busy;
  $("go").textContent = sel.size ? `Transferir ${sel.size} originais` : "Transferir originais";
}
async function api(path, body) {
  const r = await fetch(path, body ? {method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(body)} : {});
  const j = await r.json();
  if (!r.ok) throw new Error(j.error || r.statusText);
  return j;
}
function render() {
  const g = $("grid"); g.replaceChildren();
  for (const m of media) {
    const c = document.createElement("div");
    c.className = "cell" + (sel.has(m.id) ? " sel" : "");
    if (m.thumb) { const i = new Image(); i.loading = "lazy"; i.src = "/thumb/" + m.id; i.alt = m.filename; c.append(i); }
    else { const ph = document.createElement("div"); ph.className = "ph"; ph.textContent = m.kind === "video" ? "🎬" : "🖼"; c.append(ph); }
    const t = document.createElement("span"); t.className = "tick"; c.append(t);
    const n = document.createElement("span"); n.className = "name";
    n.textContent = (m.kind === "video" ? "🎬 " : "") + m.filename + (m.size ? ` · ${(m.size / 1048576).toFixed(1)} MB` : "");
    c.append(n);
    c.onclick = () => { sel.has(m.id) ? sel.delete(m.id) : sel.add(m.id); c.classList.toggle("sel"); refreshButtons(false); };
    g.append(c);
  }
}
$("scan").onclick = async () => {
  setError(""); setStatus("A ligar à câmara…"); refreshButtons(true);
  try {
    const j = await api("/api/scan", {});
    media = j.media; sel = new Set(media.map(m => m.id));
    $("help").hidden = media.length > 0;
    setStatus(`${j.camera || "Câmara"} · ${media.length} ficheiros`);
    render();
  } catch (e) { setError(e.message); setStatus(""); }
  refreshButtons(false);
};
$("all").onclick = () => { sel = new Set(media.map(m => m.id)); render(); refreshButtons(false); };
$("none").onclick = () => { sel.clear(); render(); refreshButtons(false); };
$("go").onclick = async () => {
  setError("");
  try { await api("/api/download", {ids: [...sel]}); poll(); } catch (e) { setError(e.message); }
};
function poll() {
  refreshButtons(true); $("prog").hidden = false;
  clearInterval(polling);
  polling = setInterval(async () => {
    const j = await api("/api/status");
    $("prog").max = j.total || 1; $("prog").value = j.done;
    setStatus(j.running ? `A transferir ${j.done + 1}/${j.total}: ${j.current || ""}` :
      `Concluído: ${j.saved.length} guardados` + (j.skipped ? `, ${j.skipped} já existiam` : "") + (j.errors.length ? `, ${j.errors.length} com erro` : ""));
    setError(j.errors.join("\n"));
    if (!j.running) { clearInterval(polling); $("prog").hidden = true; refreshButtons(false); }
  }, 700);
}
api("/api/status").then(j => { $("outdir").textContent = j.out_dir; if (j.running) poll(); });
</script>
</body>
</html>
"""


def make_handler(state):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            pass

        def reply(self, code, body, ctype="application/json; charset=utf-8"):
            if isinstance(body, (dict, list)):
                body = json.dumps(body, ensure_ascii=False).encode()
            elif isinstance(body, str):
                body = body.encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def public_media(self):
            return [dict({k: m[k] for k in ("id", "filename", "kind", "date", "size")}, thumb=bool(m["thumb"]))
                    for m in state.media]

        def do_GET(self):
            path = urllib.parse.urlparse(self.path).path
            if path == "/":
                return self.reply(200, PAGE, "text/html; charset=utf-8")
            if path == "/api/status":
                with state.lock:
                    job = dict(state.job, out_dir=state.out_dir)
                return self.reply(200, job)
            m = re.fullmatch(r"/thumb/(\d+)", path)
            if m:
                # proxy da miniatura (o navegador não pode pedir diretamente à câmara)
                with state.lock:
                    item = next((x for x in state.media if x["id"] == m.group(1)), None)
                if not item or not item["thumb"]:
                    return self.reply(404, {"error": "sem miniatura"})
                try:
                    resp = http(item["thumb"], timeout=15)
                    data = resp.read()
                    return self.reply(200 if resp.getcode() < 300 else 502, data,
                                      resp.headers.get("Content-Type", "image/jpeg"))
                except CameraError as e:
                    return self.reply(502, {"error": str(e)})
            self.reply(404, {"error": "não encontrado"})

        def do_POST(self):
            path = urllib.parse.urlparse(self.path).path
            length = int(self.headers.get("Content-Length") or 0)
            try:
                body = json.loads(self.rfile.read(length) or b"{}")
            except ValueError:
                return self.reply(400, {"error": "JSON inválido"})
            try:
                if path == "/api/scan":
                    state.scan()
                    return self.reply(200, {"camera": state.camera.name, "media": self.public_media()})
                if path == "/api/download":
                    ids = body.get("ids") or []
                    if not isinstance(ids, list) or not ids:
                        return self.reply(400, {"error": "Nada selecionado."})
                    state.start_job([str(i) for i in ids])
                    return self.reply(200, {"ok": True})
            except CameraError as e:
                return self.reply(502, {"error": str(e)})
            except ET.ParseError as e:
                return self.reply(502, {"error": f"Resposta inválida da câmara: {e}"})
            self.reply(404, {"error": "não encontrado"})

    return Handler


def main():
    ap = argparse.ArgumentParser(description="Website local para transferir fotos originais da Sony A6000.")
    ap.add_argument("--camera", default=DEFAULT_CAMERA, help="URL da descrição UPnP da câmara")
    ap.add_argument("--out", default=os.path.join(os.path.expanduser("~"), "Pictures", "SonyA6000"))
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--no-browser", action="store_true")
    args = ap.parse_args()

    state = State(args.camera, os.path.abspath(args.out))
    server = ThreadingHTTPServer((args.host, args.port), make_handler(state))
    url = f"http://{'127.0.0.1' if args.host in ('0.0.0.0', '') else args.host}:{args.port}"
    print(f"SonyConv a correr em {url}  (Ctrl+C para sair)\nOriginais vão para: {state.out_dir}", flush=True)
    if not args.no_browser:
        threading.Timer(0.8, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
