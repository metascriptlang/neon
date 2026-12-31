#!/bin/sh
# The Xcode project of an example, for the iOS lanes: HOST=swiftui builds it on the SwiftUI host, else UIKit.
# Usage: generate.sh <examples/.../project.ms> <output directory>, with the `ion` installed in ION_HOME, else beside the output.
set -eu
project=$1
if [ "${HOST:-uikit}" = swiftui ]; then
	project=$(dirname "$1")/.swiftui-$$.ms
	trap 'rm -f "$project"' EXIT
	sed 's/\(Target\.iosApp([^)]*)\)/{ ...\1, defines: ["neonSwiftUI"], deploymentTarget: "18.0" }/' "$1" > "$project"
	grep -q neonSwiftUI "$project" || { echo "generate.sh: no Target.iosApp in $1" >&2; exit 1; }
fi
home=${ION_HOME:-$2-home}
[ -x "$home/.metascript/bin/ion" ] || { mkdir -p "$home"; HOME=$home msc install -g "@metascript/ion@file:${ION:-$PWD/../ion}"; }
HOME=$home "$home/.metascript/bin/ion" generate "$project" "$2"
