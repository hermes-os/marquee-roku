"""A misbehaving front for a media server's ContentDirectory control URL.

Modes (set .mode between scans):
  ok            forward unchanged
  slow:S        answer every request S seconds late
  stall:N:S     answer request N (only) S seconds late
  die-after:N   after N requests, close every connection without an answer
  hang-after:N  after N requests, accept and never answer
  overlap       every page after the first starts one object early
  cap:K         serve at most K objects per page and hide TotalMatches
"""
import re
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class ControlProxy:
    def __init__(self, ip: str, port: int, upstream: str):
        self.upstream = upstream
        self.mode = "ok"
        self.count = 0
        proxy = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                body = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()
                proxy.count += 1
                mode, _, arg = proxy.mode.partition(":")
                if mode == "die-after" and proxy.count > int(arg):
                    self.close_connection = True
                    return
                if mode == "hang-after" and proxy.count > int(arg):
                    time.sleep(30)
                    return
                if mode == "slow":
                    time.sleep(float(arg))
                if mode == "stall" and proxy.count == int(arg.split(":")[0]):
                    time.sleep(float(arg.split(":")[1]))
                if mode == "overlap":
                    body = re.sub(r"<StartingIndex>(\d+)</StartingIndex>",
                                  lambda m: f"<StartingIndex>{max(0, int(m.group(1)) - 1)}</StartingIndex>", body)
                if mode == "cap":
                    body = re.sub(r"<RequestedCount>(\d+)</RequestedCount>",
                                  lambda m: f"<RequestedCount>{min(int(arg), int(m.group(1)) or int(arg))}</RequestedCount>", body)
                req = urllib.request.Request(proxy.upstream, data=body.encode(), headers={
                    "Content-Type": self.headers.get("Content-Type", "text/xml"),
                    "SOAPACTION": self.headers.get("SOAPACTION", ""),
                })
                reply = urllib.request.urlopen(req, timeout=10).read()
                if mode == "cap":
                    reply = re.sub(rb"<TotalMatches>\d+</TotalMatches>", b"<TotalMatches>0</TotalMatches>", reply)
                self.send_response(200)
                self.send_header("Content-Type", "text/xml; charset=\"utf-8\"")
                self.send_header("Content-Length", str(len(reply)))
                self.end_headers()
                self.wfile.write(reply)

        self.httpd = ThreadingHTTPServer((ip, port), Handler)
        self.httpd.daemon_threads = True
        self.control = f"http://{ip}:{port}/ctl/ContentDir"
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def set(self, mode: str) -> None:
        self.mode = mode
        self.count = 0

    def close(self) -> None:
        self.httpd.shutdown()
