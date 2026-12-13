#!/usr/bin/env python3
"""Alertmanager 웹훅 수신기. 받은 알림을 수신 시각과 함께 한 줄 JSON으로 남긴다.
탐지 지연(T1 - T0) 측정에 쓴다."""
import json
import sys
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

LOG = "/var/log/alert-sink.log"


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(min(length, 1_000_000))
        now = datetime.now(timezone.utc).isoformat()
        try:
            payload = json.loads(body)
        except ValueError:
            payload = {"raw": body.decode("utf-8", "replace")}
        for a in payload.get("alerts", [payload]):
            line = {
                "received_utc": now,
                "status": a.get("status"),
                "alertname": a.get("labels", {}).get("alertname"),
                "labels": a.get("labels"),
                "startsAt": a.get("startsAt"),
                "summary": a.get("annotations", {}).get("summary"),
            }
            with open(LOG, "a", encoding="utf-8") as f:
                f.write(json.dumps(line, ensure_ascii=False) + "\n")
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    HTTPServer((sys.argv[1], 9099), Handler).serve_forever()
