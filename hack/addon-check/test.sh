#!/usr/bin/env bash
# Tests check.sh against a chart repository served from a temporary directory.
#
# Each case is a catalog of one addon in its own temporary tree, holding a copy of check.sh, examples.py, tags.txt and,
# where the case needs them, homes.yaml, untested-examples.txt, a definition, a crate and a definition page; its chart repository is served on 127.0.0.1.
#
#   hack/addon-check/test.sh        run every case
#   hack/addon-check/test.sh -v     also print check.sh's output for each case
#
# VELA names the vela binary check.sh lints with (default: vela on PATH), 1.12.0 or later.
# Needs python3 with PyYAML, curl and the vela CLI.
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

export VELA=${VELA:-vela}
for t in python3 curl "$VELA"; do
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
#   [definitions/demo.cue content] [a function that adds files, given the addon's directory]
run_case() {
	local name=$1 chart=$2 url=$3 homes=$4 want=$5 definition=${6:-} setup=${7:-} root="$tmp/case-$((passed + failed))"
	local addon="$root/addons/demo"
	mkdir -p "$root/hack/addon-check" "$addon/resources" "$addon/docs" "$addon/tests"
	cp "$src/check.sh" "$src/examples.py" "$src/tags.txt" "$root/hack/addon-check/"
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
system: {vela: ">=1.12.0"}
EOF
	cat >"$addon/template.cue" <<EOF
_install: chart: {source: "$chart", repoURL: "$base", version: "1.0.0"}
output: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", spec: components: []}
EOF
	printf 'parameter: {}\n' >"$addon/parameter.cue"
	: >"$addon/resources/install.cue"
	: >"$addon/README.md"
	printf -- '---\ntitle: Demo\n---\n' >"$addon/docs/index.md"
	: >"$addon/tests/addon_test.cue"
	[ -z "$setup" ] || "$setup" "$addon"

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

# datasource_label <addon>: a label whose key ends in source, quoted and bare, ahead of the chart.
datasource_label() {
	{
		printf '_labels: {grafana_datasource: "1", "loki_datasource": "1"}\n'
		cat "$1/template.cue"
	} >"$1/template.cue.new"
	mv "$1/template.cue.new" "$1/template.cue"
}
# helmchart_component <addon>: no _install, a helmchart component installing chart homeless, after a source label.
helmchart_component() {
	cat >"$1/template.cue" <<EOF
output: {apiVersion: "core.oam.dev/v1beta1", kind: "Application", spec: components: [{
	name: "demo"
	type: "helmchart"
	properties: {
		values: podLabels: source: "demo"
		chart: {repoURL: "$base", source: "homeless", version: "1.0.0"}
	}
}]}
EOF
}

run_case "a label ending in source isn't read as the chart" homed https://homed.example.com "" pass "" datasource_label
run_case "a helmchart component's chart is read" homed https://homeless.example.com "" \
	"chart homeless has no home to compare url with: name one for demo in hack/addon-check/homes.yaml" "" helmchart_component

run_case "help in angle brackets is refused" homed https://homed.example.com "" \
	"definitions/demo.cue:1: +usage has text in angle brackets, which VelaUX drops as an HTML tag" \
	'// +usage=Secret to read. Default: <name>-key'
run_case "a definition names its own CRD's kind" homed https://homed.example.com "" pass \
	'"demo": {type: "component", attributes: workload: {definition: {apiVersion: "demo.example.com/v1", kind: "Widget"}, type: "widgets.demo.example.com"}}
template: {output: {apiVersion: "demo.example.com/v1", kind: "Widget"}, parameter: {}}'
run_case "a plain definition with a crate's identity is refused" homed https://homed.example.com "" \
	"definitions/demo.cue: sets definition.oam.dev/crate, which the crate install stamps" \
	'"demo": {type: "trait", labels: "definition.oam.dev/crate": "demo", attributes: appliesToWorkloads: ["*"]}
template: {patch: {}, parameter: {}}'

# crate <addon> [crate name] [line] [_version.cue apiVersion] [definition key] [extra attribute line]: a crate of one
# definition, demo/v1alpha1/gadget unless told otherwise.
crate() {
	local addon=$1 c=${2:-demo} line=${3:-v1alpha1} api=${4:-v1alpha1} key=${5:-gadget} extra=${6:-}
	mkdir -p "$addon/crates/$c/$line/definitions"
	printf 'crate:   "%s"\nversion: "1.0.0"\n' "$c" >"$addon/crates/$c/_crate.cue"
	printf 'apiVersion: "%s"\n' "$api" >"$addon/crates/$c/$line/_version.cue"
	printf '%s: {\n\ttype: "trait"\n\tattributes: {\n%s\t\tappliesToWorkloads: ["*"]\n\t}\n}\ntemplate: {patch: {}, parameter: {}}\n' \
		"$key" "$extra" >"$addon/crates/$c/$line/definitions/gadget.cue"
}
crate_ok() { crate "$1"; }
crate_other_name() { crate "$1" other; }
crate_bad_line() { crate "$1" demo v1 v1alpha1; }
crate_bad_key() { crate "$1" demo v1alpha1 v1alpha1 '"demo-v1alpha1-gadget"'; }
crate_identity() { crate "$1" demo v1alpha1 v1alpha1 gadget $'\t\tcrate:      "demo"\n\t\tapiVersion: "v1alpha1"\n'; }
crate_gated() {
	crate "$1" other
	printf 'scenarios: on: {label: "On", when: true, example: parameter: {}}\ncrates: other: lines: v1alpha1: scenario: "on"\n' >"$1/metadata.cue"
}
unknown_scenario() {
	printf 'scenarios: on: {label: "On", when: true}\ndefinitions: [{name: "demo", scenario: "off"}]\n' >"$1/metadata.cue"
}

run_case "an addon's crate passes" homed https://homed.example.com "" pass "" crate_ok
run_case "a crate named for another addon is refused" homed https://homed.example.com "" \
	"crates/other: an addon's crate is named for the addon, demo" "" crate_other_name
run_case "a crate of another name passes when metadata.cue switches it on by scenario" homed https://homed.example.com "" \
	pass "" crate_gated
run_case "a line's _version.cue names its folder" homed https://homed.example.com "" \
	"crates/demo/v1/_version.cue: apiVersion is not v1" "" crate_bad_line
run_case "a line's definition is keyed by its file name" homed https://homed.example.com "" \
	"crates/demo/v1alpha1/definitions/gadget.cue: keyed demo-v1alpha1-gadget; a line's definition is keyed by its file name, gadget" \
	"" crate_bad_key
run_case "a line's definition declares no crate of its own" homed https://homed.example.com "" \
	"crates/demo/v1alpha1/definitions/gadget.cue: declares crate; a crate's folders give its definitions their identity" \
	"" crate_identity
run_case "vela's lint refuses an entry for an undeclared scenario" homed https://homed.example.com "" \
	"vela lint: addon demo: metadata.cue:" "" unknown_scenario

# page <addon> <section heading> [the Application's component name]: docs/definitions/demo-v1alpha1-gadget.md, its
# example (lines 6 to 11) in that section.
page() {
	mkdir -p "$1/docs/definitions"
	printf '%s\n\nA gadget.\n\n```yaml\napiVersion: core.oam.dev/v1beta1\nkind: Application\nspec:\n  components:\n    - name: %s\n      type: demo/v1alpha1/gadget\n```\n' \
		"$2" "${3:-g}" >"$1/docs/definitions/demo-v1alpha1-gadget.md"
}
# held <addon> [component name]: tests/examples_test.cue holds the example from line 3, its own indentation stripped.
held() {
	printf 'import "encoding/yaml"\n\n_gadget: yaml.Unmarshal(#"""\n\tapiVersion: core.oam.dev/v1beta1\n\tkind: Application\n\tspec:\n\t  components:\n\t    - name: %s\n\t      type: demo/v1alpha1/gadget\n\t"""#)\n' \
		"${2:-g}" >"$1/tests/examples_test.cue"
}
untested() { printf '# exempt\ndemo\n' >"$1/../../hack/addon-check/untested-examples.txt"; }
example_held() { page "$1" "## Example" && held "$1"; }
example_unheld() { page "$1" "## Example"; }
example_differs() { page "$1" "## Examples" && held "$1" other; }
example_elsewhere() { page "$1" "## Status"; }
example_unheld_listed() { example_unheld "$1" && untested "$1"; }
example_held_listed() { example_held "$1" && untested "$1"; }

run_case "a page's example a test holds passes" homed https://homed.example.com "" pass "" example_held
run_case "a page's example no test holds is refused" homed https://homed.example.com "" \
	"docs/definitions/demo-v1alpha1-gadget.md:6: example in no test" "" example_unheld
run_case "a page's example that differs from its test names the test" homed https://homed.example.com "" \
	"docs/definitions/demo-v1alpha1-gadget.md:10: example differs from _gadget (tests/examples_test.cue:3) at its line 5: page '    - name: g', test '    - name: other'" \
	"" example_differs
run_case "yaml outside the Example section is not an example" homed https://homed.example.com "" pass "" example_elsewhere
run_case "an addon listed as untested passes with an untested example" homed https://homed.example.com "" pass "" \
	example_unheld_listed
run_case "an addon listed as untested whose examples are tested is refused" homed https://homed.example.com "" \
	"every example is tested: remove demo from hack/addon-check/untested-examples.txt" "" example_held_listed

echo "addon-check tests: $passed passed, $failed failed"
[ "$failed" = 0 ]
