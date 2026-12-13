#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KIT_ROOT="$ROOT/Extentiones/Alliekit-main"
KIT_SCRIPT="$KIT_ROOT/Scripts/build-droplet.sh"
EXT_DIR="$ROOT/Extentiones/Extentiones-main/Extentiones-files"
OUT_RELEASES="$ROOT/Allie-Extensions-Store/releases"
TMP_ROOT="/tmp/allie-ext-build"
mkdir -p "$OUT_RELEASES" "$TMP_ROOT"

ln -sfn "$KIT_ROOT" "$TMP_ROOT/droppykit"

for dir in "$EXT_DIR"/*; do
  [ -d "$dir" ] || continue
  id="$(basename "$dir")"
  echo "=== Building $id ==="
  work="$TMP_ROOT/$id"
  rm -rf "$work"
  cp -R "$dir" "$work"
  rm -rf "$work/.build"
  python3 -c '
import pathlib, re, sys
pkg = pathlib.Path(sys.argv[1]) / "Package.swift"
text = pkg.read_text()
text = re.sub(r"\.package\(url:\s*\"[^\"]*droppykit\.git\"[^)]*\)", f".package(path: \"{sys.argv[2]}\")", text)
pkg.write_text(text)
' "$work" "$TMP_ROOT/droppykit"

  if (cd "$work" && bash "$KIT_SCRIPT" --arch universal); then
    bundle=$(find "$work/.build" -maxdepth 2 -name "*.droplet" -type d | head -n 1)
    if [ -n "$bundle" ]; then
      ditto -c -k --keepParent "$bundle" "$OUT_RELEASES/$id.droplet.zip"
      echo "Packaged $OUT_RELEASES/$id.droplet.zip"
    fi
  else
    echo "WARNING: $id failed to build, skipping" >&2
  fi
done
