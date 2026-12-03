#!/usr/bin/env bash
# Syncs the keda addon's trigger block into the crate definitions that take triggers.
#
# The block is hack/keda-scalers/triggers.cue (the typed triggers, the cron schedules and the checks), followed by
# what KEDA's scaler schema says of every scaler a trigger of type other can name: the settings it reads from
# metadata, from the workload's environment (<key>FromEnv) and only from a TriggerAuthentication, which it needs, and
# the values each takes. It goes between the markers below in each definition listed in DEFS, one tab in.
#
#   hack/keda-scalers/sync.sh                  sync from the schema of the KEDA version addons/keda pins
#   hack/keda-scalers/sync.sh --check          change nothing; exit 1 if a definition is out of step
#   hack/keda-scalers/sync.sh --schema <file>  read the schema from a file rather than KEDA's release
#
# The schema is scalers-schema-<version>.json from KEDA's GitHub release for the version parameter.cue defaults to,
# so a new pin brings the scalers of that release. Needs python3 and curl (unless --schema).
# Exit codes: 0 in step (or synced), 1 out of step under --check, 2 usage, a missing tool or a bad schema.
set -euo pipefail

check=0
schema=""
while [ $# -gt 0 ]; do
	case "$1" in
	--check) check=1 ;;
	--schema)
		[ $# -ge 2 ] || { echo "--schema needs a file" >&2; exit 2; }
		schema=$2
		shift
		;;
	-h | --help)
		sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "unknown argument: $1" >&2
		exit 2
		;;
	esac
	shift
done

root=$(cd "$(dirname "$0")/../.." && pwd)
src="$root/hack/keda-scalers"
addon="$root/addons/keda"
DEFS="crates/keda/v1alpha1/definitions/autoscaler.cue crates/keda/v1alpha1/definitions/scaled-job.cue"

version=$(sed -n 's/^[[:space:]]*version: \*"\([0-9][0-9.]*\)".*/\1/p' "$addon/parameter.cue" | head -1)
if [ -z "$version" ]; then
	echo "keda-scalers: no pinned version in addons/keda/parameter.cue" >&2
	exit 2
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [ -z "$schema" ]; then
	command -v curl >/dev/null 2>&1 || { echo "keda-scalers: curl not found; install it, or pass --schema" >&2; exit 2; }
	schema="$tmp/schema.json"
	url="https://github.com/kedacore/keda/releases/download/v$version/scalers-schema-$version.json"
	if ! curl -fsSL --retry 3 "$url" -o "$schema"; then
		echo "keda-scalers: could not fetch $url" >&2
		exit 2
	fi
fi

python3 -B - "$schema" "$src/triggers.cue" "$addon" "$check" "$version" $DEFS <<'PY'
import json, sys

schema_file, triggers_file, addon, check, version = sys.argv[1:6]
defs = sys.argv[6:]
check = check == "1"
BEGIN = "\t// --- keda triggers: synced from hack/keda-scalers by hack/keda-scalers/sync.sh, do not edit ---"
END = "\t// --- end keda triggers ---"
# Typed in #Trigger with settings type other can't give, so not offered there.
UNTYPED_ONLY = {"cpu", "memory"}

try:
    data = json.load(open(schema_file))
    scalers = data["scalers"]
except Exception as e:
    print("keda-scalers: %s is not KEDA's scaler schema: %s" % (schema_file, e), file=sys.stderr)
    sys.exit(2)

def q(s):
    return json.dumps(s)

def qlist(xs):
    return "[" + ", ".join(q(x) for x in xs) + "]"

out = []
names = []
for s in sorted(scalers, key=lambda s: s["type"]):
    t = s["type"]
    if t in UNTYPED_ONLY:
        continue
    names.append(t)
    params = {}
    for p in s["parameters"]:
        m = params.setdefault(p["name"], {"M": False, "A": False, "E": False, "opt": False, "default": False, "dep": False, "enum": None})
        m["M"] |= bool(p.get("metadataVariableReadable"))
        m["A"] |= bool(p.get("triggerAuthenticationVariableReadable"))
        m["E"] |= bool(p.get("envVariableReadable"))
        m["opt"] |= bool(p.get("optional"))
        m["default"] |= "default" in p
        m["dep"] |= bool(p.get("deprecated"))
        if p.get("allowedValue"):
            m["enum"] = p["allowedValue"]
    live = {k: v for k, v in params.items() if not v["dep"]}
    keys = sorted(k for k, v in live.items() if v["M"])
    env = sorted(k for k, v in live.items() if v["E"])
    auth = sorted(k for k, v in live.items() if not v["M"] and (v["A"] or v["E"]))
    need = [k for k, v in live.items() if v["M"] and not v["opt"] and not v["default"]]
    required = sorted(k for k in need if not live[k]["A"])
    unless = sorted(k for k in need if live[k]["A"])
    enums = {k: v["enum"] for k, v in sorted(live.items()) if v["M"] and v["enum"]}
    enum_s = "{" + ", ".join("%s: %s" % (q(k), qlist(v)) for k, v in enums.items()) + "}"
    out.append("\t%s: {keys: %s, env: %s, auth: %s, required: %s, requiredUnlessAuth: %s, enums: %s}" % (
        q(t), qlist(keys), qlist(env), qlist(auth), qlist(required), qlist(unless), enum_s))

body = open(triggers_file).read().rstrip("\n")
gen = "\n".join([
    body,
    "",
    "// #OtherScaler is every scaler in KEDA %s's scaler schema a trigger of type other can name." % version,
    "#OtherScaler: " + " | ".join(q(n) for n in names),
    "",
    "// _scalers is what KEDA %s's scaler schema says of each: the settings read from metadata (keys), from the" % version,
    "// workload's environment as <key>FromEnv (env), and only elsewhere (auth); those it needs, in metadata or, for",
    "// requiredUnlessAuth, through authentication; and the values a setting takes (enums).",
    "_scalers: {",
] + out + ["}"])
block = [BEGIN] + [("\t" + l) if l else "" for l in gen.split("\n")] + [END]

stale = 0
synced = 0
same = 0
for d in defs:
    path = "%s/%s" % (addon, d)
    try:
        lines = open(path).read().split("\n")
    except FileNotFoundError:
        print("keda-scalers: %s is missing" % path, file=sys.stderr)
        sys.exit(2)
    try:
        b = lines.index(BEGIN)
        e = lines.index(END)
    except ValueError:
        print("keda-scalers: %s has no keda triggers markers" % path, file=sys.stderr)
        sys.exit(2)
    new = lines[:b] + block + lines[e + 1:]
    if new == lines:
        same += 1
        continue
    if check:
        print("stale addons/keda/%s" % d)
        stale += 1
    else:
        open(path, "w").write("\n".join(new))
        print("synced addons/keda/%s" % d)
        synced += 1
print("keda-scalers: KEDA %s, %d scalers; %d synced, %d stale, %d in step" % (version, len(names), synced, stale, same))
sys.exit(1 if stale else 0)
PY
