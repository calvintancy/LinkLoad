#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)
output_dir="$project_dir/.build/local-checks"

mkdir -p "$output_dir"
swiftc \
    "$project_dir"/Sources/LinkLoadCore/*.swift \
    "$project_dir/Checks/main.swift" \
    -o "$output_dir/LinkLoadCoreChecks"
"$output_dir/LinkLoadCoreChecks"
