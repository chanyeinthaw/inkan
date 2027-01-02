#!/bin/sh
# sh install.sh [VERSION] [--channel stable|latest]
# A mirror has releases.json (GitHub's releases array) and vVERSION/{SHA256SUMS,archive}.
set -eu
umask 077
repo=chanyeinthaw/inkan
base=${INKAN_RELEASE_BASE_URL:-https://github.com/$repo/releases/download}
dir=${INKAN_HOME:-$HOME/.inkan}/runtime
bin=$HOME/.local/bin
channel=${INKAN_CHANNEL:-}
version=${INKAN_VERSION:-}
fail() { printf 'Inkan: %s\n' "$1" >&2; exit 1; }
access="Cannot download Inkan. Run gh auth login with an account that can read $repo, or check that the release exists."
while [ "$#" -gt 0 ]; do
  case "$1" in
    --channel) [ "$#" -gt 1 ] || fail "Choose stable or latest"; shift; channel=$1 ;;
    --channel=*) channel=${1#*=} ;;
    -*) fail "Usage: sh install.sh [VERSION] [--channel stable|latest]" ;;
    *) version=${1#v} ;;
  esac
  shift
done
case "${channel:-stable}" in stable|latest) ;; *) fail "Choose stable or latest" ;; esac
case "$(uname -sm)" in
  'Linux x86_64') platform=linux-x64 ;;
  'Darwin arm64') platform=darwin-arm64 ;;
  *) fail "Supported platforms are linux-x64 and darwin-arm64" ;;
esac
case "$dir" in /*) ;; *) fail "INKAN_HOME must be absolute" ;; esac
mkdir -p "$dir/versions" "$bin"
work=$(mktemp -d "$dir/.install.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
get() {
  curl -qfsSL --proto '=https,http' --proto-redir '=https' --max-time 180 "$1" -o "$2" 2>/dev/null
}
# A private release is invisible without authentication.
tags() {
  if [ -z "${INKAN_RELEASE_BASE_URL:-}" ] && gh api --paginate "repos/$repo/releases?per_page=100" \
      --jq '.[] | select(.draft == false) | .tag_name' 2>/dev/null; then return; fi
  page=1
  while :; do
    url="https://api.github.com/repos/$repo/releases?per_page=100&page=$page"
    if [ -n "${INKAN_RELEASE_BASE_URL:-}" ]; then url="$base/releases.json"; fi
    get "$url" "$work/list" || fail "$access"
    command -v jq >/dev/null || fail "Install jq or use an explicit version"
    jq -r '.[] | select(.draft == false) | .tag_name' "$work/list"
    [ -z "${INKAN_RELEASE_BASE_URL:-}" ] && [ "$(jq length "$work/list")" -ge 100 ] || break
    page=$((page + 1))
  done
}
number='(0|[1-9][0-9]*)'
core="$number\.$number\.$number"
latest='-latest\.[0-9]{8}\.[0-9]{4}'
version=${version#v}
if [ -z "$version" ]; then
  pattern=$core
  if [ "${channel:-stable}" = latest ]; then pattern=$core$latest; fi
  tags >"$work/tags"
  version=$(grep -E "^v$pattern$" "$work/tags" | cut -c2- | tr '-' '.' |
    sort -t. -k1,1nr -k2,2nr -k3,3nr -k5,5nr -k6,6nr | head -1 | sed 's/\.latest\./-latest./')
fi
case "$version" in ''|*[!0-9a-z.-]*) fail "Missing or invalid release version" ;; esac
printf '%s\n' "$version" | grep -Eq "^$core($latest)?$" || fail "Invalid release version"
if [ -z "$channel" ]; then
  case "$version" in *-latest.*) channel=latest ;; *) channel=stable ;; esac
fi
if [ -e "$dir/launcher.lock" ] || [ -e "$dir/pending" ]; then
  fail "Use inkan update to change a launcher installation"
fi
archive=inkan-$version-$platform.tar.gz
for asset in SHA256SUMS "$archive"; do
  if ! get "$base/v$version/$asset" "$work/$asset"; then
    [ -z "${INKAN_RELEASE_BASE_URL:-}" ] || fail "Cannot download $asset from the mirror"
    gh release download "v$version" --repo "$repo" --pattern "$asset" --dir "$work" --clobber 2>/dev/null || fail "$access"
  fi
done
(
  cd "$work"
  if command -v sha256sum >/dev/null; then sum=$(sha256sum "$archive"); else sum=$(shasum -a 256 "$archive"); fi
  grep -Fxq "$sum" SHA256SUMS || fail "Checksum mismatch for $archive"
  tar -xzf "$archive" inkan
  [ "$(./inkan --version)" = "inkan v$version" ] || fail "The release does not run or has the wrong version"
)
target=$dir/versions/$version
mkdir -p "$target"
mv -f "$work/inkan" "$target/inkan"
printf '%s' "$channel" >"$work/channel"
mv -f "$work/channel" "$dir/channel"
ln -s "$target/inkan" "$bin/.inkan-$$"
mv -f "$bin/.inkan-$$" "$bin/inkan"
printf 'Installed Inkan %s in %s/inkan\n' "$version" "$bin"
case ":$PATH:" in
  *":$bin:"*) ;;
  *)
    case "${SHELL:-}" in */zsh) file='~/.zshrc' ;; */bash) file='~/.bashrc' ;; *) file="your shell's startup file" ;; esac
    printf 'Your shell does not look there yet. Add this line to %s and open a new terminal:\n  export PATH="$HOME/.local/bin:$PATH"\n' "$file" ;;
esac
