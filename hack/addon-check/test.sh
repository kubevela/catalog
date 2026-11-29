#!/usr/bin/env bash
# Tests check.sh against a chart repository served from a temporary directory.
#
# Each case is a catalog of one addon in its own temporary tree, holding a copy of check.sh, tags.txt and, where the
# case needs one, homes.yaml and a definition; its chart repository is served on 127.0.0.1.
#
#   hack/addon-check/test.sh        run every case
#   hack/addon-check/test.sh -v     also print check.sh's output for each case
#
# Needs python3 with PyYAML, and curl.
# Exit codes: 0 every case passes, 1 a case fails, 2 a missing tool.
set -euo pipefail

verbose=0
[ "${1:-}" = -v ] && verbose=1
src=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
server=""
cleanup() {
	if [ -n "$server" ]; then
		kill "$server" 2>/dev/null || true
		wait "$server" 2>/dev/null || true
	fi
	rm -rf "$tmp"
}
trap cleanup EXIT

for t in python3 curl; do
	command -v "$t" >/dev/null 2>&1 || {
		echo "$t not found" >&2
		exit 2
	}
done

# The repository: chart homed has a home, chart homeless has none. Icons aren't fetched.
mkdir -p "$tmp/serve"
cat >"$tmp/serve/index.yaml" <<'EOF'
apiVersion: v1
entries:
  homed:
    - {name: homed, version: 1.0.0, home: "https://homed.example.com"}
  homeless:
    - {name: homeless, version: 1.0.0}
EOF
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -B -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/serve" >/dev/null 2>&1 &
server=$!
base="http://127.0.0.1:$port"
for _ in $(seq 50); do
	curl -sf -o /dev/null "$base/index.yaml" && break
	sleep 0.1
done

passed=0
failed=0

# run_case <name> <chart> <metadata url> <homes.yaml content, or ""> <expected: pass, or a FAIL line's text>
#   [definitions/demo.cue content]
run_case() {
	local name=$1 chart=$2 url=$3 homes=$4 want=$5 definition=${6:-} root="$tmp/case-$((passed + failed))"
	local addon="$root/addons/demo"
	mkdir -p "$root/hack/addon-check" "$addon/resources" "$addon/docs" "$addon/tests"
	cp "$src/check.sh" "$src/tags.txt" "$root/hack/addon-check/"
	[ -z "$homes" ] || printf '%s\n' "$homes" >"$root/hack/addon-check/homes.yaml"
	if [ -n "$definition" ]; then
		mkdir -p "$addon/definitions"
		printf '%s\n' "$definition" >"$addon/definitions/demo.cue"
	fi
	cat >"$addon/metadata.yaml" <<EOF
name: demo
version: 1.0.0
description: A demo
url: $url
icon: https://icons.example.com/demo.png
tags: [Sandbox, Scheduling & Orchestration]
system: {vela: ">=1.12.0-alpha.3"}
EOF
	cat >"$addon/template.cue" <<EOF
_install: chart: {source: "$chart", repoURL: "$base", version: "1.0.0"}
EOF
	: >"$addon/resources/install.cue"
	: >"$addon/README.md"
	printf -- '---\ntitle: Demo\n---\n' >"$addon/docs/index.md"
	: >"$addon/tests/addon_test.cue"

	local out ok=0
	out=$(bash "$root/hack/addon-check/check.sh" --no-icons 2>&1) || true
	if [ "$want" = pass ]; then
		printf '%s\n' "$out" | grep -q '^addon-check: 1 passed, 0 failed$' && ok=1
	else
		printf '%s\n' "$out" | grep -qF "FAIL addons/demo: $want" && ok=1
	fi
	if [ "$ok" = 1 ]; then
		passed=$((passed + 1))
		[ "$verbose" = 0 ] || printf 'ok   %s\n%s\n' "$name" "$out"
	else
		failed=$((failed + 1))
		printf 'FAIL %s: wanted %s, got:\n%s\n' "$name" "$want" "$out"
	fi
}

run_case "a chart's own home matches url" homed https://homed.example.com "" pass
run_case "a chart's own home differs from url" homed https://other.example.com "" \
	"metadata.yaml: url https://other.example.com is not the chart's home, https://homed.example.com"
run_case "a chart without a home and no entry" homeless https://homeless.example.com "" \
	"chart homeless has no home to compare url with: name one for demo in hack/addon-check/homes.yaml"
run_case "a chart without a home takes the entry" homeless https://homeless.example.com \
	"demo: https://homeless.example.com" pass
run_case "the entry must match url too" homeless https://other.example.com "demo: https://homeless.example.com" \
	"metadata.yaml: url https://other.example.com is not the chart's home, https://homeless.example.com (hack/addon-check/homes.yaml)"
run_case "an entry beside a chart's own home is refused" homed https://homed.example.com \
	"demo: https://homed.example.com" \
	"chart homed has its own home, https://homed.example.com: remove demo from hack/addon-check/homes.yaml"

run_case "help in angle brackets is refused" homed https://homed.example.com "" \
	"definitions/demo.cue:1: +usage has text in angle brackets, which VelaUX drops as an HTML tag" \
	'// +usage=Secret to read. Default: <name>-key'
run_case "a component of the chart's own CRD is refused" homed https://homed.example.com "" \
	"definitions/demo.cue: workload widgets.demo.example.com may not exist when the definition is applied" \
	'"demo": {type: "component", attributes: workload: type: "widgets.demo.example.com"}
template: {}'
run_case "a component naming the CRD's kind is refused" homed https://homed.example.com "" \
	"definitions/demo.cue: workload demo.example.com/v1 may not exist when the definition is applied" \
	'"demo": {type: "component", attributes: workload: {definition: {apiVersion: "demo.example.com/v1", kind: "Widget"}}}
template: {}'
run_case "a trait applying to the chart's own CRD is refused" homed https://homed.example.com "" \
	"definitions/demo.cue: workload widgets.demo.example.com may not exist when the definition is applied" \
	'"demo": {type: "trait", attributes: appliesToWorkloads: ["widgets.demo.example.com"]}
template: {}'
run_case "autodetects and built-in kinds pass" homed https://homed.example.com "" pass \
	'"demo": {type: "trait", attributes: appliesToWorkloads: ["deployments.apps", "autodetects.core.oam.dev", "*"]}
"demo-web": {type: "component", attributes: workload: {definition: {apiVersion: "apps/v1", kind: "Deployment"}, type: "deployments.apps"}}
template: {output: {apiVersion: "demo.example.com/v1", kind: "Widget"}}'

echo "addon-check tests: $passed passed, $failed failed"
[ "$failed" = 0 ]
