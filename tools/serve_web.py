"""Serves build/web/ on http://localhost:8000 so you can try the web build. A browser won't run it from file://.
Run the room server (python3 tools/room_server.py) in another terminal for online play."""
import http.server
import os
import socketserver

os.chdir(os.path.join(os.path.dirname(__file__), "..", "build", "web"))
Handler = http.server.SimpleHTTPRequestHandler
Handler.extensions_map[".wasm"] = "application/wasm"
with socketserver.TCPServer(("127.0.0.1", 8000), Handler) as server:
    print("Serving the web build at http://localhost:8000")
    server.serve_forever()
