#!/usr/bin/env python3
"""Forward 127.0.0.1:<port> to an upstream base URL, for debug builds that expect a local API stand-in.

Usage: lane-proxy.py <port> <upstream-base-url>
"""
import http.server
import socketserver
import sys
import urllib.error
import urllib.request

HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailers",
       "transfer-encoding", "upgrade", "host", "accept-encoding", "content-length"}


class Proxy(http.server.BaseHTTPRequestHandler):
    upstream = ""

    def do_any(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        headers = {k: v for k, v in self.headers.items() if k.lower() not in HOP}
        req = urllib.request.Request(self.upstream + self.path, data=body, headers=headers, method=self.command)
        try:
            resp = urllib.request.urlopen(req, timeout=60)
        except urllib.error.HTTPError as err:
            resp = err
        except Exception as err:
            self.send_error(502, str(err)[:120])
            return
        data = resp.read()
        self.send_response(resp.status if hasattr(resp, "status") else resp.code)
        for k, v in resp.headers.items():
            if k.lower() not in HOP:
                self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = do_OPTIONS = do_any

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.address_string(), fmt % args))


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    Proxy.upstream = sys.argv[2].rstrip("/")
    Server(("127.0.0.1", int(sys.argv[1])), Proxy).serve_forever()
