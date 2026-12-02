#!/usr/bin/env python3
"""Serve the Flutter web build over HTTPS, plus a plain-HTTP page to install the CA.

  HTTPS  https://<host>:8443/       the app (build/web)
  HTTP   http://<host>:8080/        one-time setup page with the CA certificate
                                    (turn off with --no-setup once iPads are set up)

Usage:
  python3 tool/serve_https.py --host <server-ip> [--certs ~/.inspection_reports_certs] [--web build/web]
                              [--bind <ip>] [--no-setup]

Create the certificates first with tool/make_certs.sh <server-ip>.

Security notes
  * The CA certificate is offered over plain HTTP, which someone on the same
    network could tamper with. The server prints the CA's SHA-256 fingerprint;
    on the iPad compare it (Settings > General > VPN & Device Management >
    the profile > More Details) BEFORE trusting the certificate.
  * Reports never reach this server: they stay in the iPad's browser storage.
"""
import argparse
import functools
import hashlib
import http.server
import os
import ssl
import subprocess
import sys
import threading
import urllib.parse

SETUP_PAGE = """<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Inspection Reports setup</title>
<style>body{{font:17px -apple-system,sans-serif;max-width:640px;margin:24px auto;padding:0 16px;line-height:1.5}}
a.btn{{display:inline-block;background:#3f51b5;color:#fff;padding:12px 18px;border-radius:10px;text-decoration:none}}</style>
</head><body>
<h1>Inspection Reports: one-time setup</h1>
<ol>
<li><a class="btn" href="/ca.crt">Download certificate</a> and tap <b>Allow</b>.</li>
<li>Open <b>Settings</b> &rsaquo; <b>Profile Downloaded</b>. Before tapping Install, tap the
    certificate &rsaquo; <b>More Details</b> and check that the <b>SHA-256</b> fingerprint matches the one
    shown on the server's screen (ask the person who set up the server). If it does not match, stop.</li>
<li>Tap <b>Install</b> (enter passcode).</li>
<li>Open <b>Settings &rsaquo; General &rsaquo; About &rsaquo; Certificate Trust Settings</b> and switch on
    <b>Inspection Reports Local CA</b>.</li>
<li>Open <a href="{app}">{app}</a> in Safari, then Share &rsaquo; <b>Add to Home Screen</b>.</li>
</ol>
<p>The certificate can only vouch for this server's address.</p>
</body></html>"""

# Flutter web (CanvasKit) needs wasm and inline styles; fonts come from Google
# Fonts unless bundled. Everything else is same-origin.
CSP = ("default-src 'self'; "
       "script-src 'self' 'wasm-unsafe-eval'; "
       "style-src 'self' 'unsafe-inline'; "
       "img-src 'self' blob: data:; "
       "font-src 'self' data: https://fonts.gstatic.com; "
       "connect-src 'self' blob: data: https://fonts.gstatic.com; "
       "worker-src 'self' blob:; "
       "object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'")

SECURITY_HEADERS = [
    ("X-Content-Type-Options", "nosniff"),
    ("X-Frame-Options", "DENY"),
    ("Referrer-Policy", "no-referrer"),
    ("Permissions-Policy", "camera=(self), microphone=(), geolocation=(), payment=()"),
    ("Cross-Origin-Opener-Policy", "same-origin"),
]


class QuietServerMixin:
    server_version = "InspectionReports"
    sys_version = ""


class SetupHandler(QuietServerMixin, http.server.BaseHTTPRequestHandler):
    ca_bytes = b""
    page = b""

    def do_HEAD(self):
        self.do_GET(head=True)

    def do_GET(self, head=False):
        if self.path == "/ca.crt":
            body, ctype = self.ca_bytes, "application/x-x509-ca-cert"
            extra = [("Content-Disposition", 'attachment; filename="InspectionReportsCA.crt"')]
        elif self.path in ("/", "/index.html"):
            body, ctype, extra = self.page, "text/html; charset=utf-8", []
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
        for k, v in extra + SECURITY_HEADERS:
            self.send_header(k, v)
        self.end_headers()
        if not head:
            self.wfile.write(body)


class AppHandler(QuietServerMixin, http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".mjs": "text/javascript", ".js": "text/javascript"}

    def send_head(self):
        path = urllib.parse.unquote(self.path.split("?", 1)[0].split("#", 1)[0])
        # No hidden files (.last_build_id etc.), also when percent-encoded.
        if any(part.startswith(".") for part in path.split("/") if part):
            self.send_error(404)
            return None
        # Nothing outside the web root, even via symlinks.
        root = os.path.realpath(self.directory)
        real = os.path.realpath(self.translate_path(self.path))
        if real != root and not real.startswith(root + os.sep):
            self.send_error(404)
            return None
        if any(part.startswith(".") for part in os.path.relpath(real, root).split(os.sep) if part != "."):
            self.send_error(404)
            return None
        return super().send_head()

    def list_directory(self, path):
        self.send_error(404)  # never list directories
        return None

    def end_headers(self):
        self.send_header("Content-Security-Policy", CSP)
        for k, v in SECURITY_HEADERS:
            self.send_header(k, v)
        # Always revalidate the entry points so app updates show up.
        path = self.path.split("?", 1)[0]
        if path in ("/", "/index.html", "/flutter_bootstrap.js", "/main.dart.js",
                    "/flutter_service_worker.js", "/manifest.json"):
            self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def cert_ip_sans(cert_path):
    out = subprocess.run(["openssl", "x509", "-in", cert_path, "-noout", "-ext", "subjectAltName"],
                         capture_output=True, text=True, check=True).stdout
    return {p.split(":", 1)[1].strip() for p in out.replace("\n", ",").split(",")
            if p.strip().startswith("IP Address:")}


def sha256_fingerprint(pem_bytes):
    der = ssl.PEM_cert_to_DER_cert(pem_bytes.decode())
    h = hashlib.sha256(der).hexdigest().upper()
    return " ".join(h[i:i + 2] for i in range(0, len(h), 2))


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", required=True, help="the server IP the iPad uses (must be in the certificate)")
    ap.add_argument("--certs", default=os.path.expanduser("~/.inspection_reports_certs"))
    ap.add_argument("--web", default=os.path.join(here, "..", "build", "web"))
    ap.add_argument("--bind", default=None, help="listen address (default: --host)")
    ap.add_argument("--https-port", type=int, default=8443)
    ap.add_argument("--http-port", type=int, default=8080)
    ap.add_argument("--no-setup", action="store_true", help="do not serve the plain-HTTP CA setup page")
    a = ap.parse_args()
    bind = a.bind or a.host

    server_crt = os.path.join(a.certs, "server.crt")
    sans = cert_ip_sans(server_crt)
    if a.host not in sans:
        sys.exit(f"--host {a.host} is not in the server certificate (it covers: "
                 f"{', '.join(sorted(sans)) or 'nothing'}). Run tool/make_certs.sh {a.host} <new-dir>.")

    app_url = f"https://{a.host}:{a.https_port}/"
    with open(os.path.join(a.certs, "ca.crt"), "rb") as f:
        ca_bytes = f.read()
    if not a.no_setup:
        SetupHandler.ca_bytes = ca_bytes
        SetupHandler.page = SETUP_PAGE.format(app=app_url).encode()
        setup = http.server.ThreadingHTTPServer((bind, a.http_port), SetupHandler)
        threading.Thread(target=setup.serve_forever, daemon=True).start()

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.options |= ssl.OP_NO_COMPRESSION
    ctx.load_cert_chain(server_crt, os.path.join(a.certs, "server.key"))
    handler = functools.partial(AppHandler, directory=os.path.abspath(a.web))
    app = http.server.ThreadingHTTPServer((bind, a.https_port), handler)
    app.socket = ctx.wrap_socket(app.socket, server_side=True)
    print(f"App:         {app_url}  (listening on {bind})", flush=True)
    if not a.no_setup:
        print(f"Setup page:  http://{a.host}:{a.http_port}/", flush=True)
    print(f"CA SHA-256:  {sha256_fingerprint(ca_bytes)}", flush=True)
    print("             (compare on the iPad before trusting the certificate)", flush=True)
    app.serve_forever()


if __name__ == "__main__":
    main()
