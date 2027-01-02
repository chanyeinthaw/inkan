#!/bin/sh
# Builds the iPhone app in apps/ios on a Mac with Xcode.
#
#   scripts/ios-app.sh        apps/ios/bin/Inkan.ipa, unsigned: the sideloading app signs it
#   scripts/ios-app.sh sim    apps/ios/bin/sim/Inkan.app, for the simulator
#
#   INKAN_VERSION=1.2.3   sets its version
#   INKAN_DEMO=1          made-up data instead of the core library, only for the simulator
#   INKAN_CORE="a.a b.a"  the core's libraries for the same platform, instead of building them with scripts/core.sh
#   INKAN_AUTOFILL=1      adds the AutoFill extension, which needs a paid Apple account
set -eu
cd "$(dirname "$0")/.."
min=26.0
if [ "${1:-}" = sim ]; then
  sdk=iphonesimulator core=sim target=arm64-apple-ios$min-simulator out=apps/ios/bin/sim
else
  sdk=iphoneos core=ios target=arm64-apple-ios$min out=apps/ios/bin/Payload
fi
if [ "${INKAN_DEMO:-}" = 1 ]; then
  [ $sdk = iphonesimulator ] || { echo "INKAN_DEMO is only for the simulator" >&2; exit 1; }
elif [ -z "${INKAN_CORE:-}" ]; then
  scripts/core.sh $core
  INKAN_CORE="apps/core/bin/$core/libinkan_core.a apps/core/bin/$core/libinkan_native.a"
fi
app=$out/Inkan.app
rm -rf "$out"
mkdir -p "$app"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# compile <program> <identifier> <swiftc arguments>
compile() {
  program=$1 id=$2
  shift 2
  if [ "${INKAN_DEMO:-}" = 1 ]; then set -- "$@" -D INKAN_DEMO; else set -- "$@" -import-objc-header apps/core/include/inkan_core.h $INKAN_CORE; fi
  if [ "${INKAN_AUTOFILL:-}" = 1 ]; then set -- "$@" -D INKAN_AUTOFILL; fi
  # The simulator reads entitlements from the program itself. On an iPhone they come from the signature.
  if [ $sdk = iphonesimulator ]; then
    sed "s/@ID@/$id/" apps/ios/Simulator.entitlements >"$work/$id"
    set -- "$@" -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$work/$id"
  fi
  xcrun --sdk $sdk swiftc -swift-version 6 -default-isolation MainActor -O -whole-module-optimization -parse-as-library \
    -target $target apple/Enclave.swift apps/ios/Shared/*.swift "$@" -o "$program"
}

# iOS wants plain numbers here; the full version is shown in the app's settings.
version=${INKAN_VERSION:-0.0.0}
info() {
  sed -e "s/@VERSION@/$version/" -e "s/@SHORT@/${version%%-*}/" -e "s/@BUILD@/$(echo "$version" | sed 's/^[^-]*$/1/; s/.*-[a-z]*\.//')/" -e "s/@MIN@/$min/" "$1" >"$2"
}

# One 1024 pixel icon, from which the system makes the rest.
assets=$work/Assets.xcassets
mkdir -p "$assets/AppIcon.appiconset"
sips -s format png icons/app/icon.svg --out "$assets/AppIcon.appiconset/icon.png" >/dev/null
echo '{"info":{"author":"xcode","version":1}}' >"$assets/Contents.json"
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' >"$assets/AppIcon.appiconset/Contents.json"
# The shared icons and the app's own: `color-tasks` and `app-icon` as they are, and `line-vault` in the text's colour.
for icon in icons/*/*.svg apps/ios/icons/*/*.svg; do
  set=$assets/$(basename "$(dirname "$icon")")-$(basename "$icon" .svg).imageset
  intent=template
  case $icon in */color/* | icons/app/icon.svg) intent=original ;; esac
  mkdir -p "$set"
  cp "$icon" "$set/icon.svg"
  echo '{"images":[{"filename":"icon.svg","idiom":"universal"}],"info":{"author":"xcode","version":1},"properties":{"preserves-vector-representation":true,"template-rendering-intent":"'$intent'"}}' >"$set/Contents.json"
done
xcrun actool "$assets" --compile "$app" --platform $sdk --minimum-deployment-target $min --target-device iphone \
  --app-icon AppIcon --output-partial-info-plist "$work/icon.plist" >/dev/null &
icons=$!

# The programs are compiled at the same time as the icons.
extension=$app/PlugIns/AutoFill.appex
if [ "${INKAN_AUTOFILL:-}" = 1 ]; then
  mkdir -p "$extension"
  compile "$extension/AutoFill" app.inkan.ios.autofill -module-name AutoFill -application-extension -Xlinker -e -Xlinker _NSExtensionMain apps/ios/AutoFill/*.swift &
  autofill=$!
fi
compile "$app/Inkan" app.inkan.ios -module-name Inkan apps/ios/Sources/*.swift
wait $icons
# What the app puts on somebody's own Cloudflare account. `pnpm --filter @inkan/relay build` makes it.
cp apps/relay/dist/relay.js "$app/"
info apps/ios/Info.plist "$app/Info.plist"
/usr/libexec/PlistBuddy -c "Merge $work/icon.plist" "$app/Info.plist"
plutil -lint -s "$app/Info.plist"

if [ "${INKAN_AUTOFILL:-}" = 1 ]; then
  wait $autofill
  info apps/ios/AutoFill/Info.plist "$extension/Info.plist"
  plutil -lint -s "$extension/Info.plist"
  cp "$app/Assets.car" "$extension/"
  [ $sdk = iphoneos ] || codesign --force --sign - "$extension"
fi

if [ $sdk = iphonesimulator ]; then
  codesign --force --sign - "$app"
else
  rm -f apps/ios/bin/Inkan.ipa
  (cd apps/ios/bin && zip -qr Inkan.ipa Payload)
fi
