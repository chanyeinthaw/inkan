#!/bin/sh
# update-app.sh VERSION /Applications/Inkan.app [PID]
set -eu
version=${1#v} app=$2 running=${3:-$PPID}
repo=chanyeinthaw/inkan
base=${INKAN_RELEASE_BASE_URL:-https://github.com/$repo/releases/download}
zip=Inkan-$version-mac-arm64.zip
fail() { echo "$1" >&2; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print $2" "$1/Contents/Info.plist"; }
case "$app" in */AppTranslocation/*) fail "Move Inkan to Applications first" ;; */Inkan.app) ;; *) fail "Expected Inkan.app" ;; esac
case "$version" in ''|*[!0-9a-z.-]*) fail "Invalid version" ;; esac
printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-latest\.[0-9]{8}\.[0-9]{4})?$' || fail "Invalid version"
[ "${INKAN_NO_UPDATE:-}" != 1 ] && [ "$(plist "$app" CFBundleVersion)" != 0.0.0 ] || fail "Updates are disabled"
work=$(mktemp -d "$(dirname "$app")/.inkan-update.XXXXXX") || fail "Cannot write beside Inkan.app"
trap 'rm -rf "$work"' EXIT
for asset in SHA256SUMS "$zip"; do
  if ! curl -qfsSL --proto '=https,http' --proto-redir '=https' --max-time 180 "$base/v$version/$asset" -o "$work/$asset" 2>/dev/null; then
    [ -z "${INKAN_RELEASE_BASE_URL:-}" ] || fail "Cannot download $asset from the mirror"
    PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" gh release download "v$version" --repo "$repo" --pattern "$asset" --dir "$work" --clobber 2>/dev/null ||
      fail "Cannot download Inkan. Run gh auth login with an account that can read $repo."
  fi
done
sum=$(cd "$work" && shasum -a 256 "$zip")
grep -Fxq "$sum" "$work/SHA256SUMS" || fail "Checksum mismatch for $zip"
ditto -x -k "$work/$zip" "$work/new"
new=$work/new/Inkan.app
codesign --verify --deep --strict "$new" || fail "Invalid app signature"
[ "$(plist "$new" CFBundleIdentifier)" = "$(plist "$app" CFBundleIdentifier)" ] || fail "Wrong app"
[ "$(plist "$new" CFBundleVersion)" = "$version" ] || fail "Wrong version"

# Darwin RENAME_SWAP exchanges both directories in one filesystem operation.
/usr/bin/osascript -l JavaScript - "$app" "$new" <<'JXA'
ObjC.bindFunction('renamex_np', ['int', ['char *', 'char *', 'unsigned int']])
function run(paths) {
  if ($.renamex_np(paths[0], paths[1], 2) !== 0) throw Error('Cannot replace Inkan.app')
}
JXA
(
  trap '' HUP
  n=0
  while kill -0 "$running" 2>/dev/null && [ "$n" -lt 300 ]; do sleep 0.1; n=$((n+1)); done
  open "$app"
) </dev/null >/dev/null 2>&1 &
echo true
