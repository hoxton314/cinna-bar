#!/usr/bin/env bash
# Build the staged AUR package from the local tarball (no download) to prove the PKGBUILD
# works before anything is published. makepkg uses a source file that already exists in the
# build directory instead of fetching it, and verifies its checksum.
#
#   test-pkgbuild.sh OUT_DIR VERSION      (OUT_DIR as given to stage-release.sh)
set -euo pipefail

out=${1:?output dir}
version=${2:?version}
root=$(git rev-parse --show-toplevel)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$out/aur/PKGBUILD" "$out/cinna-bar-${version}.tar.gz" "$work/"
(cd "$work" && makepkg --nodeps --force --noconfirm)
pkg=$(ls "$work"/cinna-bar-"${version}"-1-any.pkg.tar.*)
mkdir "$work/root"
tar -xf "$pkg" -C "$work/root"
# Every file of the shell has to be in the package, unchanged.
diff -r -x __pycache__ "$root/shell" "$work/root/usr/share/cinna-bar"
[ "$("$work/root/usr/bin/cinna-bar" --version)" = "cinna-bar $version" ]
[ -s "$work/root/usr/share/licenses/cinna-bar/LICENSE" ]
cp "$pkg" "$out/"
echo "ok: $(basename "$pkg")"
