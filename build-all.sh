#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KIT_ROOT="$ROOT/Extentiones/Alliekit-main"
KIT_SCRIPT="$KIT_ROOT/Scripts/build-droplet.sh"
EXT_DIR="$ROOT/Extentiones/Extentiones-main/Extentiones-files"
OUT_RELEASES="$ROOT/Allie-Extensions-Store/releases"
TMP_ROOT="/tmp/allie-ext-build"
REQUESTED_ARCHS="${ALLIE_BUILD_ARCHS:-arm64}"
case "$REQUESTED_ARCHS" in
  universal) SLICES="arm64 x86_64"; ARCH_ARG="universal" ;;
  arm64|x86_64) SLICES="$REQUESTED_ARCHS"; ARCH_ARG="$REQUESTED_ARCHS" ;;
  *) echo "error: ALLIE_BUILD_ARCHS must be arm64, x86_64 or universal" >&2; exit 2 ;;
esac
JOBS="${ALLIE_BUILD_JOBS:-2}"
ONLY="${ALLIE_BUILD_ONLY:-}"
mkdir -p "$OUT_RELEASES" "$TMP_ROOT/logs"

ln -sfn "$KIT_ROOT" "$TMP_ROOT/droppykit"

# Build DroppyKit once for every architecture this run targets, so the shared
# framework is not recompiled inside each droplet's package.
build_kit_framework() {
  local cache="$TMP_ROOT/kit-cache"
  local fw="$cache/framework/DroppyKit.framework"
  if [ -f "$fw/Versions/A/DroppyKit" ] && [ -d "$fw/Versions/A/Modules" ]; then
    local all_archs=1
    for slice in $SLICES; do
      lipo -archs "$fw/Versions/A/DroppyKit" 2>/dev/null | grep -qw "$slice" || all_archs=0
    done
    if [ "$all_archs" = "1" ]; then
      echo "=== Reusing shared DroppyKit ($SLICES) ==="
      export DROPPYKIT_PREBUILT_FRAMEWORK="$fw"
      return 0
    fi
  fi
  rm -rf "$cache"
  mkdir -p "$fw/Versions/A/Modules"
  local libs=()
  for slice in $SLICES; do
    echo "=== Building shared DroppyKit ($slice) ==="
    (cd "$KIT_ROOT" && swift build \
      --target DroppyKit --configuration release --arch "$slice" \
      --scratch-path "$cache/kit-$slice" \
      -Xswiftc -enable-library-evolution -Xswiftc -emit-module-interface >/dev/null)
    local bin
    bin="$(cd "$KIT_ROOT" && swift build --configuration release --arch "$slice" \
      --scratch-path "$cache/kit-$slice" --show-bin-path)"
    local objs=()
    if [ -f "$bin/DroppyKit.o" ]; then
      objs=("$bin/DroppyKit.o")
    else
      while IFS= read -r o; do
        [ -n "$o" ] && objs+=("$o")
      done < <(find "$bin/DroppyKit.build" -type f -name '*.o' | LC_ALL=C sort)
    fi
    if [ "${#objs[@]}" -eq 0 ]; then
      echo "error: no DroppyKit objects at $bin" >&2
      exit 1
    fi
    xcrun -sdk macosx swiftc \
      -emit-library -target "$slice-apple-macosx14.0" -module-name DroppyKit \
      -o "$cache/DroppyKit-$slice.dylib" \
      -Xlinker -install_name -Xlinker "@rpath/DroppyKit.framework/Versions/A/DroppyKit" \
      "${objs[@]}"
    libs+=("$cache/DroppyKit-$slice.dylib")
    cp -R "$bin/Modules/DroppyKit.swiftmodule" "$fw/Versions/A/Modules/" 2>/dev/null \
      || cp -R "$bin/DroppyKit.swiftmodule" "$fw/Versions/A/Modules/" 2>/dev/null \
      || true
  done
  if [ "${#libs[@]}" -gt 1 ]; then
    lipo -create "${libs[@]}" -output "$fw/Versions/A/DroppyKit"
  else
    cp "${libs[0]}" "$fw/Versions/A/DroppyKit"
  fi
  ln -sfn A "$fw/Versions/Current"
  ln -sfn Versions/Current/DroppyKit "$fw/DroppyKit"
  ln -sfn Versions/Current/Modules "$fw/Modules"
  export DROPPYKIT_PREBUILT_FRAMEWORK="$fw"
}

build_kit_framework

# Build each extension package and name the release after its manifest ID.
# When two source folders share an ID (e.g. plane-droplet-main and plane-tasks),
# build only the one with the newest version.
python3 - "$EXT_DIR" <<'PY' > "$TMP_ROOT/build-plan.tsv"
import json, os, sys
root = sys.argv[1]
best = {}
def ver(s):
    try: return tuple(int(p) for p in s.split('.'))
    except Exception: return (0,)
for name in sorted(os.listdir(root)):
    d = os.path.join(root, name)
    manifest = os.path.join(d, 'droplet.json')
    if not os.path.isdir(d) or not os.path.isfile(manifest):
        continue
    j = json.load(open(manifest))
    i = j['id']
    v = ver(j.get('version', '0'))
    if i not in best or v > best[i][0]:
        best[i] = (v, name)
for i, (_, name) in sorted(best.items()):
    print(f"{name}\t{i}")
PY

build_one() {
  local name="$1" id="$2"
  local log="$TMP_ROOT/logs/$id.log"
  local status="$TMP_ROOT/logs/$id.status"
  echo 1 > "$status"
  echo "=== Building $name -> $id.droplet.zip ==="
  local dir="$EXT_DIR/$name"
  [ -d "$dir" ] || { echo "missing source $dir"; return 0; }
  local work="$TMP_ROOT/$name"
  rm -rf "$work"
  cp -R "$dir" "$work"
  rm -rf "$work/.build"
  python3 -c '
import pathlib, re, sys
pkg = pathlib.Path(sys.argv[1]) / "Package.swift"
text = pkg.read_text()
text = re.sub(r"\.package\(\s*url:\s*\"[^\"]*droppykit\.git\"[^)]*\)", f".package(path: \"{sys.argv[2]}\")", text)
pkg.write_text(text)
' "$work" "$TMP_ROOT/droppykit"

  if (cd "$work" && bash "$KIT_SCRIPT" --arch "$ARCH_ARG") > "$log" 2>&1; then
    local bundle
    bundle=$(find "$work/.build" -maxdepth 3 -name "*.droplet" -type d | head -n 1)
    if [ -z "$bundle" ]; then
      echo "WARNING: $name produced no .droplet bundle, skipping" >> "$log"
      return 0
    fi
    local staged="$TMP_ROOT/$id.droplet.zip"
    rm -f "$staged"
    ditto -c -k --keepParent "$bundle" "$staged"
    mv -f "$staged" "$OUT_RELEASES/$id.droplet.zip"
    echo 0 > "$status"
    echo "Packaged $OUT_RELEASES/$id.droplet.zip" >> "$log"
  else
    echo "WARNING: $name failed to build (see $log)" >&2
  fi
}

pids=()
while IFS=$'\t' read -r name id; do
  if [ -n "$ONLY" ] && ! printf ',%s,' "$ONLY" | grep -q ",$id,"; then
    continue
  fi
  (
    build_one "$name" "$id"
  ) &
  pids+=("$!")
  if [ "${#pids[@]}" -ge "$JOBS" ]; then
    wait "${pids[0]}" || true
    if [ "${#pids[@]}" -gt 1 ]; then
      pids=("${pids[@]:1}")
    else
      pids=()
    fi
  fi
done < "$TMP_ROOT/build-plan.tsv"
if [ "${#pids[@]}" -gt 0 ]; then
  for pid in "${pids[@]}"; do wait "$pid" || true; done
fi

failed=0
while IFS=$'\t' read -r name id; do
  if [ "$(cat "$TMP_ROOT/logs/$id.status" 2>/dev/null || echo 1)" = "0" ] && [ -f "$OUT_RELEASES/$id.droplet.zip" ]; then
    echo "OK $id ($name)"
  else
    echo "FAIL $id ($name) — last lines of $TMP_ROOT/logs/$id.log:"
    tail -n 12 "$TMP_ROOT/logs/$id.log" 2>/dev/null || true
    failed=$((failed + 1))
  fi
done < "$TMP_ROOT/build-plan.tsv"
if [ "$failed" -ne 0 ]; then
  echo "$failed extension(s) failed" >&2
  exit 1
fi
echo "All extensions built."
