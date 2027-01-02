# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Palinsestra contributors
"""Page for probe.swift: La7 with Apple's FairPlay, as its own site gives it to Safari.

Everything comes from the broadcaster: addresses, certificate and access token are the ones its
public page declares; the system's official module asks its licence server for the licence.
"""
import http.server
import json
import pathlib
import re
import sys
import urllib.error
import urllib.request

AGENT = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
         "(KHTML, like Gecko) Version/18.0 Safari/605.1.15")
SHAKA = pathlib.Path(__file__).parents[2] / "app/assets/drm/shaka-player.js"


def get(url, data=None, **headers):
    request = urllib.request.Request(url, data, {
        "User-Agent": AGENT, "Referer": "https://www.la7.it/", **headers})
    with urllib.request.urlopen(request, timeout=20) as r:
        return r.read()


site = get("https://www.la7.it/dirette-tv").decode().replace('\\"', '"')
find = lambda pattern: re.search(pattern, site)[1]
STREAM = find(r'"mainLiveUrl":"[^"]*?\|([^"|]+\.m3u8)')
LICENCE = find(r'[;"]fairplay\|([^;"]+)')
CERTIFICATE = find(r'fairplaycertificateUri\|([^;"]+)')
TOKEN = find(r'"drmTokenEndpoint":"([^"]+)')

PAGE = """<!DOCTYPE html><video id=v muted playsinline style="width:100%%;height:100%%"></video>
<script src="shaka.js"></script><script>
const say = (...a) => fetch('log', {method: 'POST', body: a.join(' ')});
const has = (id, type, mime) => navigator.requestMediaKeySystemAccess(id, [{initDataTypes: [type],
  videoCapabilities: [{contentType: mime, robustness: ''}]}])
  .then(() => say(id, 'YES'), e => say(id, 'no', e.name));
(async () => {
  await say(navigator.userAgent, 'secure', isSecureContext);
  await has('com.widevine.alpha', 'cenc', 'video/mp4; codecs="avc1.42E01E"');
  await has('com.apple.fps', 'skd', 'application/vnd.apple.mpegurl');
  await has('com.apple.fps', 'sinf', 'video/mp4; codecs="avc1.42E01E"');
  const v = document.getElementById('v');
  for (const n of ['encrypted', 'waitingforkey', 'playing', 'error'])
    v.addEventListener(n, () => say('video', n, v.error ? v.error.code + ' ' + v.error.message : ''));
  shaka.polyfill.installAll();
  const p = new shaka.Player();
  await p.attach(v);
  p.addEventListener('error', e => say('shaka', e.detail.code, JSON.stringify(e.detail.data).slice(0, 400)));
  p.configure({drm: {servers: {'com.apple.fps': location.origin + '/licence'},
    advanced: {'com.apple.fps': {serverCertificateUri: location.origin + '/certificate'}}}});
  try { await p.load(%s); await say('loaded'); await v.play(); }
  catch (e) { await say('failed', e.code || e.name, e.message || ''); }
  setInterval(() => say('time', v.currentTime.toFixed(1), v.videoWidth + 'x' + v.videoHeight,
    'frames', v.getVideoPlaybackQuality().totalVideoFrames), 5000);
})();
</script>""" % json.dumps(STREAM)


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, body, kind="application/octet-stream", status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/shaka.js":
            self.reply(SHAKA.read_bytes(), "text/javascript")
        elif self.path == "/certificate":
            self.reply(get(CERTIFICATE))
        elif self.path == "/":
            self.reply(PAGE.encode(), "text/html; charset=utf-8")
        else:
            self.reply(b"", status=404)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path == "/log":
            print("page:", body.decode(), flush=True)
            return self.reply(b"ok")
        token = json.loads(get(TOKEN + "?id=1&contentType=LIVE"))["preAuthToken"]
        try:
            answer = json.loads(get(LICENCE, body, PreAuthorization=token,
                                    **{"Content-Type": "application/octet-stream"}))
            print("licence: request", len(body), "answer", list(answer), flush=True)
            import base64
            self.reply(base64.b64decode(answer["CkcMessage"]))
        except urllib.error.HTTPError as e:
            print("licence: refused", e.code, e.read()[:200], flush=True)
            self.reply(b"", status=502)

    def log_message(self, *args):
        pass


print("stream", STREAM, "licence", LICENCE, flush=True)
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
