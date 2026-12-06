#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "=========================================================="
echo "  MATH! Player Edition Cloud Package Reassembler"
echo "=========================================================="

if [ ! -f "package-manifest.json" ]; then
  echo "Error: package-manifest.json not found in $PWD!" >&2
  exit 1
fi

python3 - << 'PYEOF'
import json, hashlib, sys, os

with open("package-manifest.json", "r", encoding="utf-8") as f:
    manifest = json.load(f)

print(f"Build ID: {manifest.get('buildId', 'unknown')}")
print(f"Created:  {manifest.get('createdAt', 'unknown')}")
parts = manifest.get("parts", [])

if not parts:
    print("Error: package-manifest.json has no parts listed!", file=sys.stderr)
    sys.exit(1)

print(f"\n1. Verifying {len(parts)} split archive part(s)...")
total_bytes_expected = manifest.get("totalBundleBytes", 0)
total_bytes_found = 0

for p in parts:
    fname = p.get("fileName")
    part_path = os.path.join("parts", fname) if not os.path.exists(fname) else fname
    if not os.path.exists(part_path):
        print(f"  ✗ MISSING: Part file '{part_path}' does not exist!", file=sys.stderr)
        sys.exit(1)

    part_size = os.path.getsize(part_path)
    expected_size = p.get("sizeBytes")
    if expected_size is not None and part_size != expected_size:
        print(f"  ✗ SIZE MISMATCH on {part_path} (got {part_size:,} B, expected {expected_size:,} B)!", file=sys.stderr)
        sys.exit(1)

    total_bytes_found += part_size

    hasher = hashlib.sha256()
    with open(part_path, "rb") as pf:
        while chunk := pf.read(1024 * 1024):
            hasher.update(chunk)
    actual_hash = hasher.hexdigest().lower()
    expected_hash = p.get("sha256", "").lower()

    if expected_hash and actual_hash != expected_hash:
        print(f"  ✗ CHECKSUM MISMATCH on {part_path}!", file=sys.stderr)
        print(f"    Expected: {expected_hash}", file=sys.stderr)
        print(f"    Actual:   {actual_hash}", file=sys.stderr)
        sys.exit(1)

    print(f"  ✓ Validated {fname} ({part_size:,} bytes) [SHA-256 OK]")

print(f"All {len(parts)} parts verified ({total_bytes_found:,} bytes).")

print("\n2. Reassembling complete bundle archive...")
out_name = manifest.get("bundleFileName", "MATH-Player-Complete-Bundle.zip")
bundle_hasher = hashlib.sha256()

with open(out_name, "wb") as out_f:
    for p in parts:
        fname = p.get("fileName")
        part_path = os.path.join("parts", fname) if not os.path.exists(fname) else fname
        with open(part_path, "rb") as pf:
            while chunk := pf.read(1024 * 1024):
                out_f.write(chunk)
                bundle_hasher.update(chunk)

reassembled_hash = bundle_hasher.hexdigest().lower()
expected_bundle_hash = manifest.get("bundleSha256", "").lower()

if expected_bundle_hash and reassembled_hash != expected_bundle_hash:
    print(f"  ✗ Reassembled bundle SHA-256 mismatch!", file=sys.stderr)
    print(f"    Expected: {expected_bundle_hash}", file=sys.stderr)
    print(f"    Actual:   {reassembled_hash}", file=sys.stderr)
    sys.exit(1)

print(f"  ✓ Reassembled '{out_name}' ({os.path.getsize(out_name):,} bytes) [SHA-256 OK]")
PYEOF

BUNDLE_ZIP="MATH-Player-Complete-Bundle.zip"
if [ ! -f "$BUNDLE_ZIP" ]; then
  echo "Error: $BUNDLE_ZIP was not created!" >&2
  exit 1
fi

echo ""
echo "3. Extracting Player Edition bundle..."
rm -rf extracted_bundle
mkdir -p extracted_bundle
unzip -q -o "$BUNDLE_ZIP" -d extracted_bundle

echo "  ✓ Extracted to extracted_bundle/"
echo "=========================================================="
echo "  ✓ Reassembly and verification succeeded!"
echo "=========================================================="
