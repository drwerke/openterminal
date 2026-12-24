#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# check.sh cartella.app cartella_bin versione
set -u
APP=$1 B=$2 VERSION=$3 BIN=$1/OpenTerminal fail=0
bad() { echo "FAIL: $*"; fail=1; }
for f in "$BIN" build/ot-selftest; do
    "${B}otool" -hv "$f" | grep -q 'ARM *V7 ' || bad "$f: not armv7"
    "${B}otool" -l "$f" | grep -A3 'LC_VERSION_MIN_IPHONEOS\|LC_BUILD_VERSION' | grep -Eq '(version|minos) 6.0' || bad "$f: minos"
    # simboli che su iOS 6 non ci sono
    "${B}nm" -u "$f" | grep -E '_clock_gettime|__tlv|_objc_alloc_init|_memset_s|_openat|_getentropy|_CTRunDraw2|___isOSVersionAtLeast|_objc_unsafeClaim|_objc_opt_' && bad "$f: symbol not in iOS 6"
    grep -aq '/home/' "$f" && bad "$f: path /home"
    "${B}ldid" -h "$f" >/dev/null 2>&1 || bad "$f: not signed"
done
"${B}ldid" -e "$BIN" | grep -q '<key>' && bad "unexpected entitlements"
grep -rIl '/home/' "$APP" && bad "path /home in resources"
python3 -I -c 'import plistlib,sys; p=plistlib.load(open(sys.argv[1],"rb")); assert p["MinimumOSVersion"]=="6.0" and p["CFBundleShortVersionString"]==sys.argv[2]' "$APP/Info.plist" "$VERSION" || bad Info.plist
DEB=debs/io.github.drwerke.openterminal_${VERSION}_iphoneos-arm.deb
[ "$(ar t "$DEB" | tr '\n' ' ')" = "debian-binary control.tar.gz data.tar.gz " ] || bad "deb members"
dpkg-deb -c "$DEB" | awk '$2 != "root/root"' | grep . && bad "deb owners"
dpkg-deb -c "$DEB" | grep -E '^-rws|^-rwxr-s' && bad "setuid"
[ $fail = 0 ] && echo "check: ok"
exit $fail
