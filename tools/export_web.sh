#!/bin/sh
# Exports the web build to build/web/ (needs the Web export templates installed in Godot:
# Editor > Manage Export Templates). Usage: tools/export_web.sh /path/to/godot
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
if ! grep -q '^online_enabled=false' project.godot; then
	if grep -q 'room_server="https://play.example.com' project.godot || ! grep -q '^room_server=' project.godot; then
		echo "Not exporting: online play is on, so set room_server under [card_chess] in project.godot to your real server first (see tools/DEPLOY.md), or set online_enabled=false."
		exit 1
	fi
fi
mkdir -p build/web
"$GODOT" --headless --path . --export-release "Web" build/web/index.html && echo "Exported to build/web/ - upload that folder, or try it with: python3 tools/serve_web.py"
