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

# SemVer order: each tag gets a sort key of major, minor, patch, stage (alpha 0, beta 1, rc 2,
# final 3) and pre-release number, so v1.12.0 ranks above v1.12.0-alpha.4. sort -V would not.
# A failed ls-remote stops here, so it is not reported as "no release tags found" below.
tags=$(git ls-remote --tags --refs https://github.com/kubevela/kubevela.git 'v*') ||
  { echo "pin-kubevela.sh: git ls-remote on kubevela/kubevela failed" >&2; exit 1; }
latest=$(printf '%s\n' "$tags" |
  sed 's#.*refs/tags/##' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-(alpha|beta|rc)\.[0-9]+)?$' |
  awk '{ split(substr($0, 2), p, /[.-]/); stage = 3; n = 0
         if (p[4] == "alpha") stage = 0; else if (p[4] == "beta") stage = 1; else if (p[4] == "rc") stage = 2
         if (stage < 3) n = p[5]
         print p[1], p[2], p[3], stage, n, $0 }' |
  sort -k1,1n -k2,2n -k3,3n -k4,4n -k5,5n | tail -1 | awk '{print $6}' || true)
[ -n "$latest" ] || { echo "pin-kubevela.sh: no release tags found in kubevela/kubevela" >&2; exit 1; }
# [[:space:]][[:space:]]*, not [[:space:]]\+: BSD sed (macOS) has no \+ in basic regexps.
current=$(sed -n "s/^[[:space:]]*${module//\//\\/}[[:space:]][[:space:]]*//p" go.mod | awk '{print $1}')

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
# CI never runs go mod tidy, so a pin left untidied ships without go.sum and breaks every Go job.
local_go=$(go version | awk '{print $3}' | sed 's/go//')
# Compare the whole version: go 1.27.0 does not satisfy go 1.27.1. Anything that is not plain
# digits and dots (a pre-release go, an unparsed directive) stops here rather than passing.
for v in "$goversion" "$local_go"; do
  printf '%s\n' "$v" | grep -Eq '^[0-9]+(\.[0-9]+){1,2}$' ||
    { echo "pin-kubevela.sh: cannot compare go version '$v'" >&2; exit 1; }
done
if [ "$(printf '%s\n%s\n' "$goversion" "$local_go" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" != "$goversion" ]; then
  echo "pin-kubevela.sh: local go $local_go is older than go $goversion required by $latest; install go $goversion+ and rerun" >&2
  exit 1
fi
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

go mod tidy
# The generator's own dependencies come back at whatever version KubeVela's graph happens to
# carry, which for golang.org/x/image is a 2019 commit. The logo decoder reads remote images, so
# keep it on the newest release.
go get golang.org/x/image@latest
go mod tidy
echo "pin-kubevela.sh: pinned $module $current -> $latest"
