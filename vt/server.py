import http.server, json, re
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        b = s.rfile.read(int(s.headers['Content-Length'])); i = b.index(b'\r\n\r\n') + 4; e = b.rindex(b'\r\n--')
        open('/tmp/vt/http.png', 'wb').write(b[i:e]); print(b[:i], flush=True)
        r = json.dumps({'data': {'link': 'http://localhost:8099/pic'}}).encode()
        s.send_response(200); s.send_header('Content-Length', str(len(r))); s.end_headers(); s.wfile.write(r)
http.server.HTTPServer(('127.0.0.1', 8099), H).serve_forever()
