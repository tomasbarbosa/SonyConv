#!/usr/bin/env python3
"""Simulador da Sony A6000 em modo "Enviar p/ Smartphone" (servidor UPnP/DLNA).

Serve exatamente as mesmas rotas que a câmara real usa, para testar a app
e o website sem a câmara:

    python3 tools/mock_camera.py --port 64321 --photos 6

Depois usa o endereço http://127.0.0.1:64321/DmsRmtDesc.xml na app/website.
Os ficheiros "originais" gerados ficam na pasta indicada por --dir, para
poderes comparar (sha256) com o que foi transferido.
"""
import argparse
import hashlib
import html
import io
import json
import os
import re
import socket
import struct
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

PAGE_LIMIT = 2  # a câmara real também devolve resultados por páginas

DESCRIPTION = """<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:av="urn:schemas-sony-com:av">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>
    <friendlyName>ILCE-6000 (simulador)</friendlyName>
    <manufacturer>Sony Corporation</manufacturer>
    <modelName>SonyImagingDevice</modelName>
    <UDN>uuid:00000000-0000-1010-8000-000000000000</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>
        <SCPDURL>/CmsDesc.xml</SCPDURL>
        <controlURL>/upnp/control/ConnectionManager</controlURL>
        <eventSubURL></eventSubURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
        <serviceId>urn:upnp-org:serviceId:ContentDirectory</serviceId>
        <SCPDURL>/CdsDesc.xml</SCPDURL>
        <controlURL>/upnp/control/ContentDirectory</controlURL>
        <eventSubURL></eventSubURL>
      </service>
    </serviceList>
  </device>
</root>
"""


def make_jpeg(width, height, seed, quality=90, exif=False):
    from PIL import Image, ImageDraw  # pip install pillow

    img = Image.new("RGB", (width, height), ((seed * 70) % 256, (seed * 130) % 256, (seed * 40 + 90) % 256))
    d = ImageDraw.Draw(img)
    for i in range(0, width, max(1, width // 12)):
        d.line([(i, 0), (width - i, height)], fill=(255, 255, 255), width=max(1, width // 300))
    d.text((width // 20, height // 20), f"SonyConv mock {seed}", fill=(0, 0, 0))
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=quality, **({"exif": make_exif()} if exif else {}))
    return buf.getvalue()


def make_exif():
    from PIL import Image
    from PIL.TiffImagePlugin import IFDRational

    exif = Image.Exif()
    exif[0x010F] = "SONY"
    exif[0x0110] = "ILCE-6000"
    ifd = {}
    ifd[0x829A] = IFDRational(1, 250)
    ifd[0x829D] = IFDRational(28, 10)
    ifd[0x8827] = 400
    ifd[0x9003] = "2026:12:24 18:30:05"
    ifd[0x9204] = IFDRational(-7, 10)
    ifd[0x920A] = IFDRational(350, 10)
    ifd[0xA434] = "E 35mm F1.8 OSS"
    exif[0x8769] = ifd  # funciona também nas versões antigas do Pillow
    return exif


class Library:
    def __init__(self, count, directory):
        os.makedirs(directory, exist_ok=True)
        self.files = {}  # path -> (bytes, mime)
        self.items = []
        for n in range(1, count + 1):
            name = f"DSC{n:05d}.JPG"
            orig = make_jpeg(6000, 4000, n, exif=True)
            with open(os.path.join(directory, name), "wb") as f:
                f.write(orig)
            day = "2026-12-%02d" % (10 + n % 3)
            self.files[f"/{n}/ORG_{name}"] = (orig, "image/jpeg")
            self.files[f"/{n}/LRG_{name}"] = (make_jpeg(1616, 1080, n, 80), "image/jpeg")
            self.files[f"/{n}/TN_{name}"] = (make_jpeg(160, 120, n, 70), "image/jpeg")
            self.items.append({"id": f"PH_{n}", "parent": f"DAY_{day}", "title": name, "day": day,
                               "date": f"{day}T10:{n % 60:02d}:00", "n": n, "kind": "photo",
                               "size": len(orig)})
        # um vídeo MP4
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "mock_video.mp4"), "rb") as f:
            video = f.read()
        with open(os.path.join(directory, "MAH00001.MP4"), "wb") as f:
            f.write(video)
        self.files["/v/MAH00001.MP4"] = (video, "video/mp4")
        self.items.append({"id": "VI_1", "parent": "DAY_2026-12-12", "title": "MAH00001.MP4", "day": "2026-12-12",
                           "date": "2026-12-12T18:00:00", "n": 0, "kind": "video", "size": len(video)})
        self.days = sorted({i["day"] for i in self.items})

    def children(self, object_id, base):
        if object_id == "0":
            return [("container", "PhotoRoot", "0", "Foto & Vídeo", None)]
        if object_id == "PhotoRoot":
            return [("container", f"DAY_{d}", "PhotoRoot", d, None) for d in self.days]
        if object_id.startswith("DAY_"):
            return [("item", i["id"], object_id, i["title"], i) for i in self.items if i["parent"] == object_id]
        return None

    def didl(self, entries, base):
        out = ['<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
               'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">']
        for kind, oid, parent, title, item in entries:
            t = html.escape(title)
            if kind == "container":
                out.append(f'<container id="{oid}" parentID="{parent}" restricted="1"><dc:title>{t}</dc:title>'
                           '<upnp:class>object.container</upnp:class></container>')
                continue
            if item["kind"] == "video":
                out.append(f'<item id="{oid}" parentID="{parent}" restricted="1"><dc:title>{t}</dc:title>'
                           f'<upnp:class>object.item.videoItem.movie</upnp:class><dc:date>{item["date"]}</dc:date>'
                           f'<res protocolInfo="http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_BL_L32_HD_AAC;DLNA.ORG_CI=0"'
                           f' size="{item["size"]}">{base}/v/{item["title"]}</res></item>')
                continue
            n, name = item["n"], item["title"]
            # a ordem (miniatura, original, 2M) é propositada: a app tem de escolher pelo conteúdo, não pela posição
            out.append(
                f'<item id="{oid}" parentID="{parent}" restricted="1"><dc:title>{t}</dc:title>'
                f'<upnp:class>object.item.imageItem.photo</upnp:class><dc:date>{item["date"]}</dc:date>'
                f'<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN;DLNA.ORG_CI=1">{base}/{n}/TN_{name}</res>'
                f'<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=0" size="{item["size"]}"'
                f' resolution="6000x4000">{base}/{n}/ORG_{name}</res>'
                f'<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=1"'
                f' resolution="1616x1080">{base}/{n}/LRG_{name}</res>'
                '</item>')
        out.append("</DIDL-Lite>")
        return "".join(out)


def make_handler(lib):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            sys.stderr.write("[camera] " + fmt % args + "\n")

        def send(self, code, body, ctype):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def do_GET(self):
            if self.path == "/DmsRmtDesc.xml":
                return self.send(200, DESCRIPTION.encode(), 'text/xml; charset="utf-8"')
            if self.path in lib.files:
                data, mime = lib.files[self.path]
                return self.send(200, data, mime)
            self.send(404, b"not found", "text/plain")

        do_HEAD = do_GET

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0"))
            body = self.rfile.read(length).decode("utf-8", "replace")
            if self.path != "/upnp/control/ContentDirectory" or "#Browse" not in self.headers.get("SOAPACTION", ""):
                return self.send(404, b"not found", "text/plain")

            def field(name):
                m = re.search(rf"<{name}>(.*?)</{name}>", body, re.S)
                return html.unescape(m.group(1)) if m else ""

            host = self.headers.get("Host", "127.0.0.1")
            base = f"http://{host}"
            entries = lib.children(field("ObjectID"), base)
            if entries is None:
                fault = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
                         '<s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>'
                         '<detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0"><errorCode>701</errorCode>'
                         '<errorDescription>No such object</errorDescription></UPnPError></detail></s:Fault>'
                         '</s:Body></s:Envelope>')
                return self.send(500, fault.encode(), 'text/xml; charset="utf-8"')
            start = int(field("StartingIndex") or 0)
            count = int(field("RequestedCount") or 0) or len(entries)
            page = entries[start:start + min(count, PAGE_LIMIT)]
            result = html.escape(lib.didl(page, base), quote=False)
            resp = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                    's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                    '<u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1">'
                    f'<Result>{result}</Result><NumberReturned>{len(page)}</NumberReturned>'
                    f'<TotalMatches>{len(entries)}</TotalMatches><UpdateID>1</UpdateID>'
                    '</u:BrowseResponse></s:Body></s:Envelope>')
            self.send(200, resp.encode(), 'text/xml; charset="utf-8"')

    return Handler


REMOTE_DESCRIPTION = """<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:Basic:1</deviceType>
    <friendlyName>ILCE-6000 (simulador)</friendlyName>
    <av:X_ScalarWebAPI_DeviceInfo xmlns:av="urn:schemas-sony-com:av">
      <av:X_ScalarWebAPI_Version>1.0</av:X_ScalarWebAPI_Version>
      <av:X_ScalarWebAPI_ServiceList>
        <av:X_ScalarWebAPI_Service>
          <av:X_ScalarWebAPI_ServiceType>guide</av:X_ScalarWebAPI_ServiceType>
          <av:X_ScalarWebAPI_ActionList_URL>{base}/sony</av:X_ScalarWebAPI_ActionList_URL>
        </av:X_ScalarWebAPI_Service>
        <av:X_ScalarWebAPI_Service>
          <av:X_ScalarWebAPI_ServiceType>camera</av:X_ScalarWebAPI_ServiceType>
          <av:X_ScalarWebAPI_ActionList_URL>{base}/sony</av:X_ScalarWebAPI_ActionList_URL>
        </av:X_ScalarWebAPI_Service>
      </av:X_ScalarWebAPI_ServiceList>
    </av:X_ScalarWebAPI_DeviceInfo>
  </device>
</root>
"""


def liveview_packet(jpeg, sequence, padding=3):
    common = struct.pack(">BBHI", 0xFF, 0x01, sequence & 0xFFFF, (sequence * 100) & 0xFFFFFFFF)
    header = b"\x24\x35\x68\x79" + len(jpeg).to_bytes(3, "big") + bytes([padding]) + bytes(120)
    return common + header + jpeg + bytes(padding)


def make_remote_handler(supports_original):
    """Controlo remoto (Camera Remote API): startRecMode, imagem ao vivo e disparo."""
    state = {"ready": False, "size": "2M", "capturing": False, "shots": 0}
    frames = [make_jpeg(640, 424, i, 70) for i in range(1, 9)]
    photos = {}

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            sys.stderr.write("[remoto] " + fmt % args + "\n")

        def send(self, code, body, ctype):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def base(self):
            return "http://" + self.headers.get("Host", "127.0.0.1")

        def do_GET(self):
            if self.path == "/scalarwebapi_dd.xml":
                return self.send(200, REMOTE_DESCRIPTION.format(base=self.base()).encode(), "text/xml")
            if self.path in photos:
                return self.send(200, photos[self.path], "image/jpeg")
            if self.path == "/liveview":
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Connection", "close")
                self.end_headers()
                n = 0
                try:
                    while True:
                        self.wfile.write(liveview_packet(frames[n % len(frames)], n))
                        n += 1
                        time.sleep(0.1)
                except OSError:
                    self.close_connection = True
                    return
            self.send(404, b"not found", "text/plain")

        def do_POST(self):
            request = json.loads(self.rfile.read(int(self.headers.get("Content-Length", "0"))))
            method, params = request["method"], request["params"]

            def reply(**kw):
                self.send(200, json.dumps({**kw, "id": request["id"]}).encode(), "application/json")

            if self.path != "/sony/camera":
                return self.send(404, b"not found", "text/plain")
            apis = ["getAvailableApiList", "startRecMode", "stopRecMode"]
            if state["ready"]:
                apis += ["actTakePicture", "awaitTakePicture", "startLiveview", "stopLiveview"]
                if supports_original:
                    apis += ["setPostviewImageSize"]
            if method == "getAvailableApiList":
                return reply(result=[apis])
            if method == "stopRecMode":
                state["ready"] = False
                return reply(result=[0])
            if method == "startRecMode":
                threading.Timer(0.7, lambda: state.update(ready=True)).start()
                return reply(result=[0])
            if method not in apis:
                return reply(error=[12, "No Such Method"])
            if method == "startLiveview":
                return reply(result=[self.base() + "/liveview"])
            if method == "setPostviewImageSize":
                state["size"] = params[0]
                return reply(result=[0])
            if method == "actTakePicture":
                state["capturing"] = True  # a 1.ª resposta diz que ainda está a fotografar
                return reply(error=[40403, "Still Capturing Not Finished"])
            if method == "awaitTakePicture":
                if state["capturing"]:
                    state["capturing"] = False
                    return reply(error=[40403, "Still Capturing Not Finished"])
                state["shots"] += 1
                w, h = (6000, 4000) if state["size"] == "Original" else (1616, 1080)
                path = f"/postview/pict{state['shots']}.JPG"
                photos[path] = make_jpeg(w, h, state["shots"] + 1, exif=True)  # a 1.ª é igual à DSC00002
                return reply(result=[[self.base() + path]])
            reply(result=[0])

    return Handler


def ssdp_responder(host, ssdp_port, http_port):
    """Responde a M-SEARCH (unicast) como a câmara: indica onde está a descrição UPnP."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((host, ssdp_port))
    while True:
        data, addr = sock.recvfrom(4096)
        if not data.startswith(b"M-SEARCH"):
            continue
        st = re.search(rb"(?im)^ST:\s*(.+?)\r?$", data)
        st = st.group(1).decode() if st else "ssdp:all"
        resp = ("HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nEXT:\r\n"
                f"LOCATION: http://{host}:{http_port}/DmsRmtDesc.xml\r\nSERVER: UPnP/1.0 SonyImagingDevice/1.0\r\n"
                f"ST: {st}\r\nUSN: uuid:00000000-0000-1010-8000-000000000000::{st}\r\n\r\n")
        sock.sendto(resp.encode(), addr)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=64321)
    ap.add_argument("--photos", type=int, default=5)
    ap.add_argument("--dir", default="mock_originals", help="onde guardar os originais gerados")
    ap.add_argument("--ssdp-port", type=int, default=0, help="porta UDP para responder a SSDP (0 = desligado; a câmara usa 1900)")
    ap.add_argument("--remote-port", type=int, default=0,
                    help="porta do controlo remoto (0 = desligado; a câmara usa 61000)")
    ap.add_argument("--remote-2m", action="store_true", help="o controlo remoto só envia a versão de 2 MP")
    ap.add_argument("--remote-only", action="store_true", help="só o controlo remoto, sem o servidor de fotos")
    args = ap.parse_args()
    if args.remote_port:
        remote = ThreadingHTTPServer((args.host, args.remote_port), make_remote_handler(not args.remote_2m))
        if args.remote_only:
            print("Simulador pronto (controlo remoto)", flush=True)
            return remote.serve_forever()
        threading.Thread(target=remote.serve_forever, daemon=True).start()
    lib = Library(args.photos, args.dir)
    for name in sorted(os.listdir(args.dir)):
        with open(os.path.join(args.dir, name), "rb") as f:
            print(f"{hashlib.sha256(f.read()).hexdigest()}  {name}")
    if args.ssdp_port:
        threading.Thread(target=ssdp_responder, args=(args.host, args.ssdp_port, args.port), daemon=True).start()
    print(f"Simulador pronto: http://{args.host}:{args.port}/DmsRmtDesc.xml", flush=True)
    ThreadingHTTPServer((args.host, args.port), make_handler(lib)).serve_forever()


if __name__ == "__main__":
    main()
