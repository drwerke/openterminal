#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Pacchetto Cydia: membri gzip, root:wheel.  make_deb.sh cartella.app versione
set -eu
cd "$(dirname "$0")/.."
APP=$1 VERSION=$2 PKG=io.github.drwerke.openterminal
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
mkdir -p "$S/DEBIAN" "$S/Applications" "$S/usr/share/doc/$PKG" debs
cp -R "$APP" "$S/Applications/OpenTerminal.app"
cp packaging/README.txt "$S/usr/share/doc/$PKG/"
cp packaging/postinst packaging/postrm "$S/DEBIAN/"
find "$S" -type d -exec chmod 755 {} +
find "$S" -type f -exec chmod 644 {} +
chmod 755 "$S/Applications/OpenTerminal.app/OpenTerminal" "$S/DEBIAN/postinst" "$S/DEBIAN/postrm"
SIZE=$(cd "$S" && du -sk --apparent-size --exclude=DEBIAN . | cut -f1)
sed -e "s/@VERSION@/$VERSION/" -e "s/@SIZE@/$SIZE/" packaging/control > "$S/DEBIAN/control"
(cd "$S" && find . -type f ! -path './DEBIAN/*' | sed 's|^\./||' | LC_ALL=C sort | xargs -d '\n' md5sum) > "$S/DEBIAN/md5sums"
chmod 644 "$S/DEBIAN/control" "$S/DEBIAN/md5sums"
OUT="debs/${PKG}_${VERSION}_iphoneos-arm.deb"
dpkg-deb --root-owner-group -Zgzip -z9 --build "$S" "$OUT"
ls -l "$OUT"
