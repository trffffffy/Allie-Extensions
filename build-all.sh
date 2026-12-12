#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KIT_SCRIPT="$ROOT/Extentiones/Alliekit-main/Scripts/build-droplet.sh"
EXT_DIR="$ROOT/Extentiones/Extentiones-main/Extentiones-files"
OUT_RELEASES="$ROOT/Allie-Extensions-Store/releases"
mkdir -p "$OUT_RELEASES"

for dir in "$EXT_DIR"/*; do
  [ -d "$dir" ] || continue
  id="$(basename "$dir")"
  echo "=== Building $id ==="
  (
    cd "$dir"
    bash "$KIT_SCRIPT" --arch universal
    bundle=$(find .build -maxdepth 4 -name "*.droplet" -type d | head -n 1)
    if [ -n "$bundle" ]; then
      ditto -c -k --keepParent "$bundle" "$OUT_RELEASES/$id.droplet.zip"
      echo "Packaged $OUT_RELEASES/$id.droplet.zip"
    fi
  )
done
