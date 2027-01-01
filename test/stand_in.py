"""Plays automatio.ai: answers by the words in the question and writes every request down."""
import http.server
import json

LOG = open("sent.jsonl", "a", buffering=1)
jobs = {}
TEXT = 'Caf\u00e9 "Zur Br\u00fccke" & S\u00f6hne: 50% of $9_{x} #1 \\ ~ ^ <b> \u2248 3\u202f000 \u2265 2\nopens at 9.'
SOURCES = ["https://example.org/a_b?c=%C3%A9&d=1,2#top", "not an address", "https://example.com/~x"]
ROWS = [["Volga", 3530], ["Danube & co", 2850.5], ["[Ural]", None], ["Caf\u00e9", -3]]


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        job = jobs[self.path.split("/")[-1]]
        job["polls"] += 1
        goal = job["goal"]
        if "SHAKY" in goal and job["polls"] == 1:
            return self.reply(502, "bad gateway")
        if job["polls"] < 2:
            return self.reply(200, {"status": "running"})
        if "ENDS" in goal:
            return self.reply(200, {"status": "failed", "result": None, "creditsSpent": 3})
        answer = {"rows": ROWS, "sources": SOURCES} if '{"rows"' in goal else {"answer": TEXT, "sources": SOURCES}
        text = "I found nothing." if "NOTHING" in goal else "```json\n" + json.dumps(answer, ensure_ascii="Rivers" in goal) + "\n```"
        self.reply(200, {"status": "completed", "result": text, "creditsSpent": 57})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        LOG.write(json.dumps({"key": self.headers.get("Authorization"), "agent": self.headers.get("User-Agent"), **body}) + "\n")
        if self.headers.get("Authorization") != "Bearer test-key":
            return self.reply(401, {"error": "no"})
        name = f"job-{len(jobs)}"
        jobs[name] = {"goal": body["goal"], "polls": 0}
        self.reply(202, {"jobId": name, "status": "running"})

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", 9000), Handler).serve_forever()
