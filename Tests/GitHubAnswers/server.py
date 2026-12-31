# A stand-in GitHub on this Mac. /repos/<name> answers with an ETag and says 304 when asked with it;
# /change makes the next answers new; /old/<name> redirects like a renamed repo; /log lists what was asked.
import http.server, socketserver, sys

version = 1
log = []


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def reply(self, status, body=b"", **headers):
        self.send_response(status)
        for name, value in headers.items():
            self.send_header(name.replace("_", "-"), value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        global version
        if self.path == "/log":
            text = "\n".join(log).encode()
            log.clear()
            return self.reply(200, text)
        if self.path == "/change":
            version += 1
            return self.reply(200)
        if self.path.startswith("/old/"):
            return self.reply(301, Location="/repos/" + self.path[5:])
        accept = self.headers.get("Accept", "")
        tag = 'W/"%s-%d"' % (self.path, version)  # the same for every format, like a README's on GitHub
        same = self.headers.get("If-None-Match") == tag
        status = 404 if "missing" in self.path else 304 if same else 200
        log.append("%d %s %s" % (status, self.path, "token" if self.headers.get("Authorization") else "no-token"))
        body = b"" if status == 304 else ("%s v%d %s" % (self.path, version, accept)).encode() + b"." * 6000
        self.reply(status, body, ETag=tag, Cache_Control="private, max-age=60, s-maxage=60",
                   Vary="Accept, Authorization, Cookie, X-GitHub-OTP", Content_Type="application/json")


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


server = Server(("127.0.0.1", 0), Handler)
with open(sys.argv[1], "w") as f:
    f.write("%d\n" % server.server_port)
server.serve_forever()
