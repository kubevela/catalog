#!/usr/bin/env bash
# pin-kubevela.sh: pins the generator to KubeVela's newest tagged release, including alpha, beta and
# release-candidate pre-releases (e.g. v1.12.0-alpha.4), found from the tags in kubevela/kubevela,
# and copies that release's replace block into go.mod (Go ignores a dependency's replace directives,
# so the generator needs its own copy).
#
#   hack/addon-docs/pin-kubevela.sh [--check]
#
# --check changes nothing and exits 1 when go.mod is behind the newest tag. Prints the pin it set or found.
set -euo pipefail

cd "$(dirname "$0")"
module=github.com/oam-dev/kubevela
check=false
[ "${1:-}" = "--check" ] && check=true

latest=$(git ls-remote --tags --refs https://github.com/kubevela/kubevela.git 'v*' |
  sed 's#.*refs/tags/##' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta|rc)\.[0-9]+)?$' | sort -V | tail -1 || true)
[ -n "$latest" ] || { echo "pin-kubevela.sh: no release tags found in kubevela/kubevela" >&2; exit 1; }
current=$(sed -n "s/^[[:space:]]*${module//\//\\/}[[:space:]]\+//p" go.mod | awk '{print $1}')

if $check; then
  if [ "$current" != "$latest" ]; then
    echo "pin-kubevela.sh: go.mod pins $current; the newest tag is $latest (run hack/addon-docs/pin-kubevela.sh)" >&2
    exit 1
  fi
  echo "pin-kubevela.sh: $current is the newest tag"
  exit 0
fi

# Fetch the upstream go.mod directly — avoids running the local go toolchain against a module that
# may require a newer Go version than what is installed here.
repo="kubevela/kubevela"
upstream_gomod=$(curl -sf "https://raw.githubusercontent.com/$repo/$latest/go.mod") ||
  { echo "pin-kubevela.sh: could not fetch go.mod for $repo@$latest" >&2; exit 1; }

# go.mod is written fresh, so nothing from the previous pin outlives it: the module, our Go version, KubeVela at the
# tag, and the tag's replace block (its comments included). go mod tidy resolves the rest from KubeVela's own
# requirements.
# Use the Go version from the upstream module's go.mod so the directive stays in sync with KubeVela's toolchain.
goversion=$(printf '%s\n' "$upstream_gomod" | sed -n 's/^go //p' | head -1)
replaces=$(printf '%s\n' "$upstream_gomod" | sed -n '/^replace (/,/^)/p')
[ -n "$replaces" ] || { echo "pin-kubevela.sh: $module@$latest's go.mod has no replace block; check what it needs" >&2; exit 1; }
{
  echo "module github.com/kubevela/catalog/hack/addon-docs"
  echo
  echo "go $goversion"
  echo
  echo "// Set by pin-kubevela.sh: KubeVela's newest tag (including pre-releases), and its replace block."
  echo "require $module $latest"
  echo
  printf '%s\n' "$replaces"
} > go.mod
rm -f go.sum

# go mod tidy requires a toolchain that matches the go directive (go $goversion).
# Skip it with a warning when the local version is too old; CI runs with the right version.
local_go=$(go version | awk '{print $3}' | sed 's/go//')
min_minor=$(echo "$goversion" | cut -d. -f2)
local_minor=$(echo "$local_go" | cut -d. -f2)
if [ "$local_minor" -lt "$min_minor" ] 2>/dev/null; then
  echo "pin-kubevela.sh: WARNING: local go $local_go is older than go $goversion required by $latest; skipping go mod tidy — run it manually with go $goversion+" >&2
else
  go mod tidy
fi
echo "pin-kubevela.sh: pinned $module $current -> $latest"
