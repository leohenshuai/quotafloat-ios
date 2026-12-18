#!/bin/bash
# Run on a clean Apple Silicon macOS runner, not on a phone.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
export PYTHONDONTWRITEBYTECODE=1
export PATH="$(brew --prefix libarchive)/bin:$PATH"
rev=91901db77349579890c2449d607a19e93caf5274
cd "$work"
git init -q upstream
cd upstream
git remote add origin https://github.com/OpenMinis/OpenMinis.git
git fetch --depth=1 origin "$rev"
git checkout --detach FETCH_HEAD
git submodule update --init --recursive deps/ish
python3 "$here/prepare.py" "$PWD"
for step in build_lame build_ffmpeg build_ish prepare_alpine_rootfs build_rclone_ios; do
  echo "::group::$step"; bash "deps/$step.sh"; echo '::endgroup::'
done
xcodebuild -project src/ios/Minis.xcodeproj -scheme Minis -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$work/Derived" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$work/Derived/Build/Products/Release-iphoneos/Minis.app"
test -x "$app/Minis"
# Strip only build-copy extensions; no extension registration for this app.
for folder in PlugIns Extensions; do
  if [ -d "$app/$folder" ]; then mv "$app/$folder" "$work/unused-$folder"; fi
done
for f in "$app"/Frameworks/*.framework "$app"/Frameworks/*.dylib; do
  [ -e "$f" ] || continue
  codesign -f -s - --timestamp=none "$f"
done
codesign -f -s - --timestamp=none --entitlements "$here/One.entitlements" "$app"
for arch in arm64 arm64e; do
  xcrun --sdk iphoneos clang -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fblocks -dynamiclib -O2 -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore -install_name /var/jb/Library/MobileSubstrate/DynamicLibraries/QuotaHUD.dylib "$here/HUD/QuotaHUD.m" -o "$work/$arch.dylib"
done
lipo -create "$work/arm64.dylib" "$work/arm64e.dylib" -output "$work/QuotaHUD.dylib"
codesign -f -s - --timestamp=none "$work/QuotaHUD.dylib"
python3 "$here/stage.py" "$app" "$work/QuotaHUD.dylib" "$work/tree"
export COPYFILE_DISABLE=1
pkg="$here/QuotaOne_0.7.0_iphoneos-arm64.deb"
dpkg-deb --root-owner-group -Zxz --build "$work/tree" "$pkg"
dpkg-deb --info "$pkg"
dpkg-deb --extract "$pkg" "$work/verify"
cmp "$app/Minis" "$work/verify/var/jb/Applications/QuotaOne.app/Minis"
cmp "$work/QuotaHUD.dylib" "$work/verify/var/jb/Library/MobileSubstrate/DynamicLibraries/QuotaHUD.dylib"
shasum -a 256 "$pkg"
