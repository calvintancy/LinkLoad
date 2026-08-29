#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)
configuration=${CONFIGURATION:-release}
app_dir="$project_dir/dist/LinkLoad.app"
contents_dir="$app_dir/Contents"

cd "$project_dir"
if [ "${UNIVERSAL:-0}" = "1" ]; then
    swift build -c "$configuration" --arch arm64 --arch x86_64 --product LinkLoad
    binary_dir=$(swift build -c "$configuration" --arch arm64 --arch x86_64 --show-bin-path)
else
    swift build -c "$configuration" --product LinkLoad
    binary_dir=$(swift build -c "$configuration" --show-bin-path)
fi

rm -rf "$app_dir"
mkdir -p "$contents_dir/MacOS" "$contents_dir/Resources"
cp "$binary_dir/LinkLoad" "$contents_dir/MacOS/LinkLoad"
cp "$project_dir/Support/Info.plist" "$contents_dir/Info.plist"
chmod 755 "$contents_dir/MacOS/LinkLoad"

plutil -lint "$contents_dir/Info.plist"
test -x "$contents_dir/MacOS/LinkLoad"
if [ "${UNIVERSAL:-0}" = "1" ]; then
    lipo -verify_arch arm64 x86_64 "$contents_dir/MacOS/LinkLoad"
fi

codesign --force --sign - "$app_dir"
codesign --verify --deep --strict --verbose=2 "$app_dir"

echo "Built and verified ad-hoc signed app at $app_dir"
