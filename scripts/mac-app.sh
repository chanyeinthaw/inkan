#!/bin/sh
# Builds the Mac app in apps/mac into apps/mac/bin/Inkan.app. INKAN_VERSION sets its version. The workspace is staged
# in .blood, so the checks of the root workspace never see the app.
#
#   scripts/mac-app.sh            build; on Linux only the program, which draws itself for checks
#   scripts/mac-app.sh check      check and lint the app's code
#   scripts/mac-app.sh zip        build, and zip the app as a release has it
#   scripts/mac-app.sh shot PNG   build, then draw the window into PNG without a display (Linux)
#
# A shot shows made-up data. INKAN_SCRIPT clicks and types first (see apps/mac/app/src/drive.blood), INKAN_STAGE picks
# what shows (see apps/mac/stage), and INKAN_DARK=1 draws it dark.
set -eu
cd "$(dirname "$0")/.."
root=$PWD
version="${INKAN_VERSION:-0.0.0}"
scripts/setup.sh

blood_version=0.0.28
blood=$root/.toolchain/$blood_version/blood
src=.toolchain/blood-src-$blood_version
if [ ! -d "$src" ]; then
  rm -rf "$src.tmp"
  git clone -q --depth 1 --branch "v$blood_version" https://github.com/anomalyco/blood.git "$src.tmp"
  mv "$src.tmp" "$src"
fi

stage=.blood/mac-app
rm -rf "$stage/pkg" "$stage/app" "$stage/main" "$stage/stage" "$stage/packages"
mkdir -p "$stage/pkg"
for p in ui abi verify color gpu motion svg xml; do cp -r "$src/pkg/$p" "$stage/pkg/"; done
cp -r apps/mac/app "$stage/app"
# On Linux the app has a stage in place of a Mac.
if [ "$(uname -s)" = Linux ]; then entry=stage; else entry=main; fi
cp -r apps/mac/main apps/mac/stage "$stage/"
# Only what the app uses.
mkdir "$stage/packages"
for p in approval codes commands crypto db fetch health host imports keys logins logs native sync tunnel updates vault; do cp -r "packages/$p" "$stage/packages/"; done
sed "s/^pub const VERSION: str = .*/pub const VERSION: str = \"$version\"/" apps/mac/app/src/app.blood >"$stage/app/src/app.blood"
grants=$(sed -n '/grants: \[/,/^    \]/p' workspace.blood)
printf 'Workspace { members: ["packages/*", "app", "main", "stage", "pkg/verify", "pkg/abi", "pkg/color", "pkg/gpu", "pkg/motion", "pkg/svg", "pkg/xml", "pkg/ui", "pkg/ui/tokens", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/app", "pkg/ui/desktop"]\n%s\n}\n' "$grants" >"$stage/workspace.blood"

bin=apps/mac/bin
rm -rf "$bin/assets"
mkdir -p "$bin/assets" "$stage/app/lib"
if [ "$(uname -s)" = Linux ]; then
  # wgpu-native draws the window on Linux. The app loads it from beside itself.
  wgpu=.toolchain/wgpu-native-v29.0.1.1
  if [ ! -d "$wgpu" ]; then
    rm -rf "$wgpu.tmp"
    mkdir -p "$wgpu.tmp"
    curl -fsSL https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip -o "$wgpu.tmp/sdk.zip"
    echo "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a  $wgpu.tmp/sdk.zip" | sha256sum -c -
    unzip -q "$wgpu.tmp/sdk.zip" -d "$wgpu.tmp"
    mv "$wgpu.tmp" "$wgpu"
  fi
  cp -r "$wgpu/include/webgpu" "$stage/pkg/ui/linux/third_party/"
  mkdir -p "$stage/wgpu"
  # Shared, not static: it carries its own Rust std, which would clash with that of inkan_native.
  cp "$wgpu/lib/libwgpu_native.so" "$stage/wgpu/"
  cmp -s "$wgpu/lib/libwgpu_native.so" "$bin/libwgpu_native.so" || cp "$wgpu/lib/libwgpu_native.so" "$bin/"
  export LIBRARY_PATH="$root/$stage/wgpu${LIBRARY_PATH:+:$LIBRARY_PATH}"
else
  # The Secure Enclave's part is Swift, whose libraries come with macOS.
  xcrun swiftc -O -parse-as-library -emit-library -static -module-name InkanEnclave -target arm64-apple-macosx26.0 apple/Enclave.swift -o "$stage/app/lib/libinkan_enclave.a"
  export LIBRARY_PATH="$(xcrun --show-sdk-path)/usr/lib/swift${LIBRARY_PATH:+:$LIBRARY_PATH}"
fi

scripts/native.sh
for package in packages/native packages/host app; do
  mkdir -p "$stage/$package/lib"
  cp packages/native/lib/libinkan_native.a "$stage/$package/lib/"
done

if [ "${1:-}" = check ]; then
  cd "$stage"
  "$blood" pkg lock >/dev/null
  "$blood" check app main stage
  exec "$blood" lint app/src/*.blood main/src/*.blood stage/src/*.blood
fi

# The typefaces, which the app loads from beside itself.
fonts=.toolchain/mac-fonts-1
if [ ! -d "$fonts" ]; then
  rm -rf "$fonts.tmp"
  mkdir -p "$fonts.tmp/out"
  fetch() {
    curl -fsSL "$2" -o "$fonts.tmp/$1"
    echo "$3  $fonts.tmp/$1" | shasum -a 256 -c -
  }
  fetch inter.zip https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip 9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e
  fetch mono.zip https://github.com/JetBrains/JetBrainsMono/releases/download/v2.304/JetBrainsMono-2.304.zip 6f6376c6ed2960ea8a963cd7387ec9d76e3f629125bc33d1fdcd7eb7012f7bbf
  unzip -qj "$fonts.tmp/inter.zip" extras/ttf/Inter-Regular.ttf extras/ttf/Inter-Medium.ttf extras/ttf/Inter-SemiBold.ttf -d "$fonts.tmp/out"
  unzip -qj "$fonts.tmp/mono.zip" fonts/ttf/JetBrainsMono-Regular.ttf -d "$fonts.tmp/out"
  unzip -p "$fonts.tmp/inter.zip" LICENSE.txt >"$fonts.tmp/out/Inter-LICENSE.txt"
  unzip -p "$fonts.tmp/mono.zip" OFL.txt >"$fonts.tmp/out/JetBrainsMono-OFL.txt"
  mv "$fonts.tmp/out" "$fonts"
  rm -rf "$fonts.tmp"
fi
for f in "$fonts"/* apps/mac/icons.ttf icons/app/icon.svg icons/app/glyph.svg apps/mac/blank.svg icons/color/laptop.svg icons/color/server.svg icons/color/backups.svg icons/color/browser.svg icons/color/files.svg icons/color/schedules.svg icons/color/secrets.svg apps/ios/icons/color/trash.svg; do cp "$f" "$bin/assets/"; done
(cd "$stage" && "$blood" pkg lock >/dev/null && "$blood" build --release "$entry.main" -o "$root/$bin/inkan-mac")

if [ "$(uname -s)" = Darwin ]; then
  bundle=$bin/Inkan.app
  rm -rf "$bundle"
  mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources/assets"
  cp "$bin/inkan-mac" "$bundle/Contents/MacOS/inkan"
  cp "$bin"/assets/* "$bundle/Contents/Resources/assets/"
  cp scripts/update-app.sh "$bundle/Contents/Resources/"
  made=$(mktemp -d)
  iconset=$made/icon.iconset
  mkdir "$iconset"
  xcrun swift apps/mac/icon.swift icons/app/icon.svg "$made/icon.png"
  for side in 16 32 128 256 512; do
    sips -z $side $side "$made/icon.png" --out "$iconset/icon_${side}x$side.png" >/dev/null
    sips -z $((side * 2)) $((side * 2)) "$made/icon.png" --out "$iconset/icon_${side}x$side@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/icon.icns"
  rm -rf "$made"
  cat >"$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>app.inkan.mac</string>
  <key>CFBundleName</key><string>Inkan</string>
  <key>CFBundleExecutable</key><string>inkan</string>
  <key>CFBundleIconFile</key><string>icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>app.inkan.mac</string>
    <key>CFBundleURLSchemes</key><array><string>inkan</string></array>
  </dict></array>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
  codesign --force --sign - "$bundle"
  if [ "${1:-}" = zip ]; then
    rm -f "$bin/Inkan-$version-mac-arm64.zip"
    ditto -c -k --keepParent "$bundle" "$bin/Inkan-$version-mac-arm64.zip"
  fi
fi

if [ "${1:-}" = shot ]; then
  shot=${2:?usage: scripts/mac-app.sh shot PNG}
  made=$(mktemp -d)
  trap 'rm -rf "$made"' EXIT
  env -u WAYLAND_DISPLAY -u DISPLAY TMPDIR="$made" LD_LIBRARY_PATH="$root/$bin" INKAN_SHOT="$shot" timeout 60 "$bin/inkan-mac" --headless-daemon
fi
