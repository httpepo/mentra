import functools
import http.server
import os
import sys
import time

folder, seconds = sys.argv[1], float(sys.argv[2])


class Handler(http.server.SimpleHTTPRequestHandler):
    def copyfile(self, source, outputfile):
        if not self.path.endswith(".dmg"):
            return super().copyfile(source, outputfile)
        size = os.fstat(source.fileno()).st_size
        while chunk := source.read(max(1, size // 40)):
            outputfile.write(chunk)
            time.sleep(seconds * len(chunk) / size)


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=folder))
print(server.server_port, flush=True)
server.serve_forever()
