#!/usr/bin/env bash
# Checks that each addon built on the shared install, or shipping a crate, has what an addon needs.
#
# An addon with resources/install.cue or crates/ must have:
#   metadata.yaml   name, version, description, url, a system.vela floor, tags from
#                   hack/addon-check/tags.txt (a CNCF maturity and a landscape subcategory),
#                   and an icon URL that serves an image; url is the chart's home, read from
#                   the chart repository in template.cue (both fetched unless --offline), or for
#                   a chart with no home, the addon's entry in hack/addon-check/homes.yaml; an
#                   addon that installs no chart has no home to compare url with
#   README.md       for the catalog
#   docs/index.md   the reference page copied to the documentation site, with a title; every
#                   page under docs/ links the site by absolute URL (/docs/..., /addons/...,
#                   never to a .md file), and its own pages and images relatively, inside docs/
#   tests/          at least one *_test.cue, run with vela def test
#   examples        each yaml block under "## Example" or "## Examples" on a docs/definitions/ page is held word for
#                   word in a raw string (#"""..."""#) in tests/*_test.cue, so a test renders what the page shows;
#                   a mismatch names the string's field and the first line that differs (examples.py). An addon in
#                   hack/addon-check/untested-examples.txt is exempt until its examples are all tested
#   +usage          no text in angle brackets, which VelaUX renders as an HTML tag
#   crates          crates/<crate>/ is the addon's own crate, named for the addon or switched on by a scenario
#                   under metadata.cue's crates (crates: <crate>: lines: ...): _crate.cue sets
#                   crate and version, each line v<N>/ has a _version.cue setting that apiVersion,
#                   and each v<N>/definitions/<name>.cue is keyed <name>, with no crate identity of
#                   its own (crate, apiVersion, or the crate labels and annotation): the install
#                   stamps it, and Applications write <crate>/<line>/<name>
#   vela lint       vela addon package's lint of the addon (metadata.cue's scenarios, entries and
#                   upgrades among it) finds no error; its warnings are printed
#
#   hack/addon-check/check.sh             check every such addon
#   hack/addon-check/check.sh --offline   skip fetching icons and the chart repository
#   hack/addon-check/check.sh --no-icons  skip fetching icons only
#   hack/addon-check/check.sh -v          also name the addons that pass
#
# VELA names the vela binary (default: vela on PATH), 1.12.0 or later.
# Needs python3 with PyYAML, the vela CLI, and curl unless --offline.
# Exit codes: 0 every addon passes, 1 an addon is missing something, 2 usage or a missing tool.
set -euo pipefail

offline=0
icons=1
verbose=0
for arg in "$@"; do
	case "$arg" in
	--offline) offline=1 ;;
	--no-icons) icons=0 ;;
	-v) verbose=1 ;;
	-h | --help)
		sed -n '2,35p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown argument: $arg" >&2
		exit 2
		;;
	esac
done

if ! python3 -c 'import yaml' 2>/dev/null; then
	echo "python3 cannot import yaml: pip install pyyaml" >&2
	exit 2
fi
if [ "$offline" = 0 ] && ! command -v curl >/dev/null 2>&1; then
	echo "curl not found: install it, or pass --offline" >&2
	exit 2
fi

vela=${VELA:-vela}
if ! command -v "$vela" >/dev/null 2>&1; then
	echo "$vela not found: install the vela CLI (1.12.0 or later) or set VELA" >&2
	exit 2
fi
if ! "$vela" addon package --help 2>/dev/null | grep -q -- --skip-lint; then
	echo "$vela does not lint addons: it needs 1.12.0 or later" >&2
	exit 2
fi
lintdir=$(mktemp -d)
trap 'rm -rf "$lintdir"' EXIT
: >"$lintdir/.kubeconfig"

root=$(cd "$(dirname "$0")/../.." && pwd)
passed=0
failed=0

for dir in "$root"/addons/*/ "$root"/experimental/addons/*/; do
	addon=${dir%/}
	[ -f "$addon/resources/install.cue" ] || [ -d "$addon/crates" ] || continue
	name=${addon#"$root"/}
	# Packaging lints the addon first. It packages a copy, since it writes a Chart.yaml into the directory it packages,
	# with an empty kubeconfig, since it would otherwise read CUE packages from whatever cluster the context names.
	rm -rf "${lintdir:?}"/*
	cp -R "$addon" "$lintdir/"
	lintrc=0
	lint=$(cd "$lintdir" && KUBECONFIG="$lintdir/.kubeconfig" "$vela" addon package "$lintdir/$(basename "$addon")" 2>&1 >/dev/null) || lintrc=$?
	lint=$(echo "$lint" | grep -v '^ERR  No usable kubeconfig' || true)
	if [ "$lintrc" != 0 ]; then
		echo "$lint" | grep -v '^warning: ' | sed -E "s#^Error: fail to package [^:]*: (load the addon in [^:]*: )?##; s#^#FAIL $name: vela lint: #"
		lintfailed=1
	fi
	echo "$lint" | grep '^warning: ' | sed "s|^warning: |WARN $name: vela lint: |" || true
	problems=$(python3 - "$addon" "$offline" "$root/hack/addon-check/tags.txt" "$root/hack/addon-check/homes.yaml" "$icons" <<'EOF'
import glob, os, re, subprocess, sys, yaml

addon, offline, vocab_file, homes_file, icons = sys.argv[1], sys.argv[2] == "1", sys.argv[3], sys.argv[4], sys.argv[5] == "1"
vocab = {l.strip() for l in open(vocab_file) if l.strip() and not l.startswith("#")}
# homes.yaml names the home of a chart that has none, by addon name.
homes = (yaml.safe_load(open(homes_file)) or {}) if os.path.isfile(homes_file) else {}
own_home = homes.get(os.path.basename(addon))
out = []

try:
    meta = yaml.safe_load(open(os.path.join(addon, "metadata.yaml"))) or {}
    if not isinstance(meta, dict):
        raise ValueError("not a mapping")
except Exception as e:
    meta = {}
    out.append("metadata.yaml: %s" % e)
for key in ("name", "version", "description", "url"):
    if not meta.get(key):
        out.append("metadata.yaml: no %s" % key)
system = meta.get("system")
if not isinstance(system, dict) or not system.get("vela"):
    out.append("metadata.yaml: no system.vela floor")
tags = meta.get("tags") or []
if not isinstance(tags, list):
    out.append("metadata.yaml: tags is not a list")
    tags = []
for t in tags:
    if not isinstance(t, str):
        out.append("metadata.yaml: tag %r is not a string" % (t,))
    elif t not in vocab:
        out.append("metadata.yaml: tag %r is not in hack/addon-check/tags.txt" % t)
maturities = [t for t in tags if t in ("Graduated", "Incubating", "Sandbox", "Non-CNCF")]
if len(maturities) != 1:
    out.append("metadata.yaml: tags need exactly one of Graduated, Incubating, Sandbox, Non-CNCF")
if len(tags) - len(maturities) != 1:
    out.append("metadata.yaml: tags need exactly one landscape subcategory")

def fetch(url):
    r = subprocess.run(["curl", "-sSfL", "--max-time", "30", url], capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else None

template_file = os.path.join(addon, "template.cue")
template = open(template_file).read() if os.path.isfile(template_file) else None
if template is None:
    out.append("no template.cue")
repo = re.search(r'repoURL:\s*"([^"]+)"', template or "")
# key(name) matches a field named name, not one that ends in it (grafana_datasource, "loki_datasource").
def key(name):
    return r'(?<![\w"-])' + name + r':\s*'

# chart_source reads the chart from the first chart: field naming a source, _install.chart's or a helmchart
# component's: source: "<chart>" directly inside it, as chart: source: "<chart>" or within chart: {...}.
def chart_source(text):
    for m in re.finditer(key("chart"), text):
        rest = text[m.end():]
        if not rest.startswith("{"):
            found = re.match(key("source") + r'"([^"]+)"', rest)
        else:
            depth, top = 0, []
            for ch in rest:
                depth += ch in "{["
                depth -= ch in "}]"
                if depth == 0:
                    break
                top.append(ch if depth == 1 else " ")
            found = re.search(key("source") + r'"([^"]+)"', "".join(top))
        if found:
            return found
    return None

source = chart_source(template or "")
# An OCI repository has no index.yaml, and an addon that installs no chart has no chart: neither home is checked.
if not offline and meta.get("url") and repo and source and not repo.group(1).startswith("oci://"):
    index = fetch(repo.group(1).rstrip("/") + "/index.yaml") if repo and source else None
    if index is None:
        out.append("template.cue: cannot read the chart repository's index to compare url")
    else:
        entries = (yaml.safe_load(index) or {}).get("entries", {}).get(source.group(1)) or []
        # The entry for a version the addon pins, else the newest.
        pinned = set(re.findall(r'\bversion:\s*"([^"]+)"', template))
        entry = next((e for e in entries if e.get("version") in pinned), entries[0] if entries else {})
        home = entry.get("home") or ""
        name = os.path.basename(addon)
        if home and own_home:
            out.append("chart %s has its own home, %s: remove %s from hack/addon-check/homes.yaml" % (source.group(1), home, name))
        elif home and home.rstrip("/") != meta["url"].rstrip("/"):
            out.append("metadata.yaml: url %s is not the chart's home, %s" % (meta["url"], home))
        elif not home and not own_home:
            out.append("chart %s has no home to compare url with: name one for %s in hack/addon-check/homes.yaml" % (source.group(1), name))
        elif not home and own_home.rstrip("/") != meta["url"].rstrip("/"):
            out.append("metadata.yaml: url %s is not the chart's home, %s (hack/addon-check/homes.yaml)" % (meta["url"], own_home))

icon = meta.get("icon") or ""
if not icon.startswith("https://"):
    out.append("metadata.yaml: icon is not an https URL")
elif not offline and icons:
    r = subprocess.run(["curl", "-sSL", "-o", "/dev/null", "--max-time", "20", "-w", "%{http_code} %{content_type}", icon],
                       capture_output=True, text=True)
    status = r.stdout.strip()
    if r.returncode != 0 or not status.startswith("200 image/"):
        out.append("metadata.yaml: icon %s gave %s" % (icon, (status or r.stderr.strip()) or "nothing"))

if not os.path.isfile(os.path.join(addon, "README.md")):
    out.append("no README.md")
page = os.path.join(addon, "docs", "index.md")
if not os.path.isfile(page):
    out.append("no docs/index.md")
else:
    front = re.match(r"---\n(.*?)\n---\n", open(page).read(), flags=re.S)
    try:
        fm = yaml.safe_load(front.group(1)) if front else None
    except yaml.YAMLError:
        fm = None
    if not isinstance(fm, dict) or not str(fm.get("title") or "").strip():
        out.append("docs/index.md: no front matter title")
docs = os.path.join(addon, "docs")
for page in sorted(glob.glob(os.path.join(docs, "**", "*.md"), recursive=True)):
    rel = os.path.relpath(page, addon)
    # Links outside code: fenced blocks (backtick or tilde) and inline code are examples, not links.
    tick = chr(96)
    body = re.sub(r"^ {0,3}(" + tick * 3 + "|~~~).*?^ {0,3}\\1", "", open(page).read(), flags=re.S | re.M)
    body = re.sub(tick + "[^" + tick + "\n]*" + tick, "", body)
    for angled, bare in re.findall(r"\]\(\s*(?:<([^>\n]+)>|([^)\s]+))", body):
        target = angled or bare
        path = re.split(r"[?#]", target, 1)[0]
        if not path or re.match(r"[a-z][a-z0-9+.-]*:", path, flags=re.I) or path.startswith("//"):
            continue
        if path.startswith("/"):
            if path.endswith(".md"):
                out.append("%s: %s links a .md file on the site; drop the .md" % (rel, target))
            elif not re.match(r"/(docs|addons)(/|$)", path):
                out.append("%s: %s is not a site page; site links start /docs/ or /addons/" % (rel, target))
            continue
        resolved = os.path.normpath(os.path.join(os.path.dirname(page), path))
        if not (resolved + os.sep).startswith(docs + os.sep):
            out.append("%s: %s leaves docs/; link the site by absolute URL (/docs/..., /addons/...)" % (rel, target))
        elif not os.path.exists(resolved):
            out.append("%s: %s does not exist" % (rel, target))
# VelaUX renders +usage as HTML, so text in angle brackets reads as a tag and vanishes.
for cue in sorted(glob.glob(os.path.join(addon, "**", "*.cue"), recursive=True)):
    if os.sep + "tests" + os.sep in cue:
        continue
    for n, line in enumerate(open(cue), 1):
        usage = re.search(r"//\s*\+usage=(.*)", line)
        if usage and re.search(r"</?[A-Za-z][^>]*>", usage.group(1)):
            out.append("%s:%d: +usage has text in angle brackets, which VelaUX drops as an HTML tag" % (os.path.relpath(cue, addon), n))
# A crate's identity is its folders: the install stamps crate, line and the stored name on each definition.
def header(cue):
    return open(cue).read().split("\ntemplate:", 1)[0]
def identity(rel, text):
    for key in ("crate", "apiVersion"):
        if re.search(r"^\t\t%s:\s*\"" % key, text, flags=re.M):
            out.append("%s: declares %s; a crate's folders give its definitions their identity" % (rel, key))
    for key in ("definition.oam.dev/crate", "definition.oam.dev/crate-api-version", "definition.oam.dev/name", "definition.oam.dev/crate-full-name"):
        if '"%s"' % key in text:
            out.append("%s: sets %s, which the crate install stamps" % (rel, key))
for cue in sorted(glob.glob(os.path.join(addon, "definitions", "**", "*.cue"), recursive=True)):
    identity(os.path.relpath(cue, addon), header(cue))
# A crate of another name is one metadata.cue switches on by scenario, under crates: <crate>: lines.
meta_cue = os.path.join(addon, "metadata.cue")
meta_text = open(meta_cue).read() if os.path.isfile(meta_cue) else ""
def gated(crate):
    at = re.search(r"^crates:", meta_text, flags=re.M)
    return bool(at) and re.search(r'(^|[\s{,])"?%s"?\s*:\s*\{?\s*lines\s*:' % re.escape(crate), meta_text[at.end():]) is not None
for crate_dir in sorted(glob.glob(os.path.join(addon, "crates", "*", ""))):
    crate = os.path.basename(os.path.dirname(crate_dir))
    rel_crate = os.path.relpath(crate_dir, addon).rstrip("/")
    if crate != os.path.basename(addon) and not gated(crate):
        out.append("%s: an addon's crate is named for the addon, %s, or switched on by scenario under crates in metadata.cue" % (rel_crate, os.path.basename(addon)))
        continue
    spec = os.path.join(crate_dir, "_crate.cue")
    text = open(spec).read() if os.path.isfile(spec) else ""
    if not text:
        out.append("%s: no _crate.cue" % rel_crate)
    elif re.search(r'^crate:\s*"([^"]*)"', text, flags=re.M) is None or re.search(r'^crate:\s*"([^"]*)"', text, flags=re.M).group(1) != crate:
        out.append("%s/_crate.cue: crate is not %s" % (rel_crate, crate))
    elif not re.search(r'^version:\s*"\d+\.\d+\.\d+[^"]*"', text, flags=re.M):
        out.append("%s/_crate.cue: no semver version" % rel_crate)
    lines = sorted(d for d in os.listdir(crate_dir) if os.path.isdir(os.path.join(crate_dir, d)))
    if not lines:
        out.append("%s: no lines" % rel_crate)
    for line in lines:
        rel_line = "%s/%s" % (rel_crate, line)
        if not re.fullmatch(r"v\d+((alpha|beta)\d+)?", line):
            out.append("%s: a line is v<N>, v<N>alpha<N> or v<N>beta<N>" % rel_line)
            continue
        version = os.path.join(crate_dir, line, "_version.cue")
        vtext = open(version).read() if os.path.isfile(version) else ""
        got = re.search(r'^apiVersion:\s*"([^"]*)"', vtext, flags=re.M)
        if not got or got.group(1) != line:
            out.append("%s/_version.cue: apiVersion is not %s" % (rel_line, line))
        defs = sorted(glob.glob(os.path.join(crate_dir, line, "definitions", "*.cue")))
        if not defs:
            out.append("%s: no definitions/*.cue" % rel_line)
        for cue in defs:
            rel = os.path.relpath(cue, addon)
            head = header(cue)
            short = os.path.splitext(os.path.basename(cue))[0]
            keys = re.findall(r'^"?([A-Za-z0-9.-]+)"?:\s*\{', head, flags=re.M)
            if keys != [short]:
                out.append("%s: keyed %s; a line's definition is keyed by its file name, %s" % (rel, ", ".join(keys) or "nothing", short))
            identity(rel, head)
if not glob.glob(os.path.join(addon, "tests", "*_test.cue")):
    out.append("no tests/*_test.cue")

print("\n".join(out))
EOF
)
	examples=$(python3 -B "$root/hack/addon-check/examples.py" "$addon" "$root/hack/addon-check/untested-examples.txt" 2>&1) || true
	problems=$(printf '%s\n%s\n' "$problems" "$examples" | sed '/^$/d')
	if [ -z "$problems" ] && [ "${lintfailed:-0}" = 0 ]; then
		passed=$((passed + 1))
		[ "$verbose" = 1 ] && echo "ok   $name"
		continue
	fi
	failed=$((failed + 1))
	lintfailed=0
	[ -z "$problems" ] || echo "$problems" | sed "s|^|FAIL $name: |"
done

echo "addon-check: $passed passed, $failed failed"
[ "$failed" = 0 ]
