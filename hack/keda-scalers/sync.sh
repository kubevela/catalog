#!/usr/bin/env bash
# Syncs the keda addon's trigger block into the crate definitions that take triggers.
#
# The block is hack/keda-scalers/triggers.cue (the hand-typed triggers, the cron schedules and the checks), with the
# typed vendor triggers generated from KEDA's scaler schema and the overlays in hack/keda-scalers/vendors/, followed by
# what the schema says of every scaler a trigger of type other can name: the settings it reads from metadata, from
# the workload's environment (<key>FromEnv) and only from a TriggerAuthentication, which it needs, and the values each
# takes. It goes between the markers below in each definition listed in DEFS, one tab in.
#
# A field more than one trigger type has (awsRegion, query, value) is drawn once in VelaUX, so its label and help come
# from hack/keda-scalers/shared.yaml, written to read right for every type sharing it. The sync gives the generated
# fields that text, and fails when a hand-typed field in triggers.cue differs from it, or two types share a field
# with different help and shared.yaml has no entry for it.
#
#   hack/keda-scalers/sync.sh                  sync from the schema of the KEDA version addons/keda pins
#   hack/keda-scalers/sync.sh --check          change nothing; exit 1 if a definition is out of step, an overlay
#                                              and the schema disagree, or a shared field's help differs
#   hack/keda-scalers/sync.sh --schema <file>  read the schema from a file rather than KEDA's release
#
# The schema is scalers-schema-<version>.json from KEDA's GitHub release for the version parameter.cue defaults to,
# so a new pin brings the scalers of that release. Needs python3 with PyYAML, and curl (unless --schema).
# Exit codes: 0 in step (or synced), 1 out of step, 2 usage, a missing tool or a bad schema.
#
# A vendor overlay (vendors/<vendor>.yaml) maps each scaler it types to:
#   label        the trigger type's name in the form
#   fields       one entry per setting KEDA reads from a trigger's metadata, keyed by KEDA's name; the sync fails on
#                one missing, or one the schema doesn't have:
#     label, usage, placeholder, advanced    the form's label, help, placeholder, and whether it waits under More;
#                                            label and usage only for a field shared.yaml doesn't have
#     name       the field's name in the trigger where KEDA's reads badly; rendered back as KEDA's
#     type       string (the default), int, number, bool, or list (KEDA's separated values)
#     min, pattern, enum, optionLabels       constraints beyond the schema's, and labels for enum values
#     default    replaces the schema's default; null leaves the field optional with none
#     required   true: needed in the trigger itself; false: optional, whatever the schema says
#     secret     true: refused in the trigger as a secret, with <key>FromEnv offered where KEDA reads env
#     env        false: no <key>FromEnv field, though KEDA reads one
#   rules        checks across fields, by field name: exactlyOne, together (all or none), sameLength (two lists)
# From the schema: which settings exist, which are needed (in the trigger, or where KEDA also reads them from a
# TriggerAuthentication or the environment, in one of those), defaults, enums, list separators, <key>FromEnv fields,
# and the settings refused in the trigger: those KEDA reads only from a TriggerAuthentication, and secrets.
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
		sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'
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

python3 -c 'import yaml' 2>/dev/null || { echo "keda-scalers: python3 cannot import yaml: pip install pyyaml" >&2; exit 2; }

python3 -B - "$schema" "$src/triggers.cue" "$addon" "$check" "$version" "$src/vendors" "$src/shared.yaml" $DEFS <<'PY'
import glob, json, os, re, sys
import yaml

schema_file, triggers_file, addon, check, version, vendors_dir, shared_file = sys.argv[1:8]
defs = sys.argv[8:]
check = check == "1"
BEGIN = "\t// --- keda triggers: synced from hack/keda-scalers by hack/keda-scalers/sync.sh, do not edit ---"
END = "\t// --- end keda triggers ---"
# Typed in #Trigger with settings type other can't give, so not offered there.
UNTYPED_ONLY = {"cpu", "memory"}

shared = yaml.safe_load(open(shared_file)) or {}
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

# --- typed vendor triggers, from the schema and the overlays ---
SECRET = re.compile(r"^(password|apiKey|appKey|token|bearerToken|connection|connectionString|accessKey|secretKey|clientSecret)$|(Password|Secret|Token)$")
OVERLAY_KEYS = {"label", "usage", "placeholder", "advanced", "name", "type", "min", "pattern", "enum", "optionLabels",
                "default", "required", "secret", "env"}
by_type = {s["type"]: s for s in scalers}
disagree = []

def merged(s):
    params = {}
    for p in s["parameters"]:
        m = params.setdefault(p["name"], {"M": False, "A": False, "E": False, "opt": False, "default": None, "dep": False, "enum": None, "sep": None})
        m["M"] |= bool(p.get("metadataVariableReadable"))
        m["A"] |= bool(p.get("triggerAuthenticationVariableReadable"))
        m["E"] |= bool(p.get("envVariableReadable"))
        m["opt"] |= bool(p.get("optional"))
        m["dep"] |= bool(p.get("deprecated"))
        if "default" in p:
            m["default"] = p["default"]
        if p.get("allowedValue"):
            m["enum"] = p["allowedValue"]
        if p.get("separator"):
            m["sep"] = p["separator"]
    return {k: v for k, v in params.items() if not v["dep"]}

def words(k):
    w = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", k)
    w = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1 \2", w)
    return w[0].upper() + w[1:]

def typed_default(t, d, where):
    try:
        if t == "int":
            return str(int(d))
        if t == "number":
            return str(float(d)) if "." in str(d) else str(int(d))
        if t == "bool":
            if str(d).lower() not in ("true", "false"):
                raise ValueError(d)
            return str(d).lower()
        if t == "list":
            raise ValueError("a list takes no default")
        return q(str(d))
    except ValueError as e:
        disagree.append("%s: default %r is not a %s (%s)" % (where, d, t, e))
        return None

vendor_files = sorted(glob.glob(os.path.join(vendors_dir, "*.yaml")))
labels, blocks, table, vendor_names = [], [], [], []
for vf in vendor_files:
    vname = os.path.basename(vf)
    overlay = yaml.safe_load(open(vf)) or {}
    for scaler, ov in overlay.items():
        where = "%s %s" % (vname, scaler)
        if scaler not in by_type:
            disagree.append("%s: KEDA %s has no scaler %s" % (where, version, scaler))
            continue
        params = merged(by_type[scaler])
        ofields = ov.get("fields") or {}
        for k in ofields:
            if k not in params:
                disagree.append("%s: KEDA %s's %s has no setting %s" % (where, version, scaler, k))
            bad = set(ofields[k] or {}) - OVERLAY_KEYS
            if bad:
                disagree.append("%s.%s: unknown overlay keys %s" % (where, k, ", ".join(sorted(bad))))
        vendor_names.append(scaler)
        labels.append("// +ui:optionLabel=%s:%s" % (scaler, ov["label"]))
        lines = ["if type == %s {" % q(scaler)]
        keys, join, refuse, needs = {}, {}, {}, []
        order = [k for k in ofields if k in params] + [k for k in params if k not in ofields]
        for k in order:
            m = params[k]
            o = ofields.get(k) or {}
            base = k[:-len("FromEnv")] if k.endswith("FromEnv") else None
            if base and base in params:
                continue  # offered as base's <key>FromEnv
            secret = o.get("secret", False) or (m["M"] and bool(SECRET.search(k)))
            env_ok = m["E"] and o.get("env", True) and not k.endswith("FromEnvFile") and not k.endswith("FromEnv")
            field = o.get("name", k)
            if not m["M"] or secret:
                if not m["M"] and not (m["A"] or m["E"]):
                    continue
                if secret:
                    msg = "%s is a secret: put it in a Secret and name a TriggerAuthentication reading it in authentication" % k
                    if env_ok:
                        msg += ", or read it from the workload's environment with %sFromEnv" % k
                else:
                    msg = "%s reads %s only from a TriggerAuthentication: put it in a Secret and name the TriggerAuthentication in authentication" % (scaler, k)
                    if env_ok:
                        msg += ", or read it from the workload's environment with %sFromEnv" % k
                refuse[k] = msg
            else:
                if k not in ofields:
                    disagree.append("%s: KEDA %s's %s reads %s, which the overlay doesn't type" % (where, version, scaler, k))
                    continue
                for need in ("label", "usage"):
                    if field in shared and need in o:
                        disagree.append("%s.%s: its %s is %s's in shared.yaml" % (where, k, need, field))
                    if field not in shared and need not in o:
                        disagree.append("%s.%s: no %s" % (where, k, need))
                o = dict(o, **shared.get(field, {}))
                t = o.get("type", "list" if m["sep"] else "string")
                if t == "list" and not m["sep"]:
                    disagree.append("%s.%s: list, but KEDA %s reads it as one value" % (where, k, version))
                enum = o.get("enum", m["enum"])
                d = o["default"] if "default" in o else m["default"]
                dflt = None if d is None else typed_default(t, d, "%s.%s" % (where, k))
                if enum and d is not None and str(d) not in enum:
                    disagree.append("%s.%s: default %s is not one of %s" % (where, k, d, enum))
                if "required" in o:
                    required, need_alt = bool(o["required"]), False
                else:
                    needed = not m["opt"] and m["default"] is None and "default" not in o
                    required = needed and not (m["A"] or m["E"])
                    need_alt = needed and (m["A"] or m["E"])
                if dflt is not None:
                    required = False
                if t == "int":
                    c = "int" + (" & >=%d" % o["min"] if "min" in o else "")
                elif t == "number":
                    c = "number" + (" & >=%s" % o["min"] if "min" in o else "")
                elif t == "bool":
                    c = "bool"
                elif t == "list":
                    c = "[...string]"
                elif enum:
                    c = " | ".join(q(e) for e in enum)
                elif "pattern" in o:
                    c = "=~" + q(o["pattern"])
                else:
                    c = "string & =~\".\"" if required else "string"
                if dflt is not None:
                    c = ("*%s | %s" % (dflt, c)) if not enum else " | ".join(("*" if e == str(d) else "") + q(e) for e in enum)
                if t == "list" and required:
                    c += " & [_, ...]"
                lines.append("\t// +usage=%s" % o.get("usage", ""))
                if o.get("advanced"):
                    lines.append("\t// +ui:advanced")
                lines.append("\t// +ui:label=%s" % o.get("label", words(k)))
                if "placeholder" in o:
                    lines.append("\t// +ui:placeholder=%s" % o["placeholder"])
                for v, lb in (o.get("optionLabels") or {}).items():
                    lines.append("\t// +ui:optionLabel=%s:%s" % (v, lb))
                lines.append("\t%s%s: %s" % (field, "" if (required or dflt is not None) else "?", c))
                keys[field] = k
                if m["sep"]:
                    join[field] = m["sep"]
                if required:
                    needs.append({"any": [field], "auth": False, "message": "%s needs %s" % (scaler, field)})
                if need_alt:
                    alts = [field] + (["%sFromEnv" % field] if env_ok else [])
                    where_ = ", ".join(x for x in ["in the trigger", ("as %sFromEnv" % field) if env_ok else "", "through authentication" if m["A"] else ""] if x)
                    where_ = re.sub(r", ([^,]*)$", r" or \1", where_)
                    needs.append({"any": alts, "auth": m["A"], "message": "%s needs %s, %s" % (scaler, field, where_)})
            if env_ok:
                ef = "%sFromEnv" % field
                lab = (o.get("label") or words(k))
                lines.append("\t// +usage=The workload's environment variable holding %s, which KEDA reads in its place" % ("the " + lab.lower() if m["M"] and not secret else k))
                lines.append("\t// +ui:advanced")
                lines.append("\t// +ui:label=%s From Env" % lab)
                lines.append("\t%s?: string & =~\".\"" % ef)
                keys[ef] = "%sFromEnv" % k
        if refuse:
            lines.append("\t// Refused with a message naming where each belongs.")
            lines.append("\t[=~%s]: _" % q("^(" + "|".join(sorted(refuse)) + ")$"))
        lines.append("}")
        blocks.extend(lines)
        rules = ov.get("rules") or {}
        rmsg = {
            "exactlyOne": lambda fs: "%s reads exactly one of %s" % (scaler, " or ".join(fs)),
            "together": lambda fs: "%s reads %s together, or none of them" % (scaler, ", ".join(fs[:-1]) + " and " + fs[-1]),
            "sameLength": lambda fs: "%s needs as many %s as %s" % (scaler, fs[0], fs[1]),
        }
        rout = {}
        for kind, groups in rules.items():
            if kind not in rmsg:
                disagree.append("%s: unknown rule %s" % (where, kind))
                continue
            for fs in groups:
                for f in fs:
                    if f not in keys:
                        disagree.append("%s: rule %s names %s, which isn't a field" % (where, kind, f))
                rout.setdefault(kind, []).append("{fields: %s, message: %s}" % (qlist(fs), q(rmsg[kind](fs))))
        table.append("\t%s: {" % q(scaler))
        table.append("\t\tkeys: {%s}" % ", ".join("%s: %s" % (f, q(k)) for f, k in keys.items()))
        table.append("\t\tjoin: {%s}" % ", ".join("%s: %s" % (f, q(v)) for f, v in join.items()))
        table.append("\t\trefuse: {%s}" % ", ".join("%s: %s" % (f, q(v)) for f, v in sorted(refuse.items())))
        table.append("\t\tneeds: [%s]" % ", ".join("{any: %s, auth: %s, message: %s}" % (qlist(n["any"]), str(n["auth"]).lower(), q(n["message"])) for n in needs))
        for kind in ("exactlyOne", "together", "sameLength"):
            table.append("\t\t%s: [%s]" % (kind, ", ".join(rout.get(kind, []))))
        table.append("\t}")

body = open(triggers_file).read().rstrip("\n")

def branch_fields(text, indent):
    """Each trigger type's fields in text, with their label and help: {field: {type: (label, usage)}}."""
    by = {}
    cur, com = None, []
    for l in text.split("\n"):
        m = re.match(r"^%sif type == \"([^\"]+)\" \{" % indent, l)
        if m:
            cur, com = m.group(1), []
            continue
        if cur and l == indent + "}":
            cur = None
            continue
        if not cur:
            continue
        t = l.strip()
        if t.startswith("//"):
            com.append(t)
            continue
        m = re.match(r"^(\w+)\??:", t)
        if m and l.startswith(indent + "\t") and not l.startswith(indent + "\t\t"):
            label = [c[len("// +ui:label="):] for c in com if c.startswith("// +ui:label=")]
            usage = [c[len("// +usage="):] for c in com if c.startswith("// +usage=")]
            by.setdefault(m.group(1), {})[cur] = (label[0] if label else "", usage[0] if usage else "")
        com = []
    return by

# A field two trigger types share is drawn once in VelaUX, so it takes shared.yaml's label and help in every type.
fields = branch_fields(body, "\t")
for f, by in branch_fields("\n".join(blocks), "").items():
    for t, v in by.items():
        fields.setdefault(f, {})[t] = v
for f, by in sorted(fields.items()):
    if f in shared:
        for t, (label, usage) in sorted(by.items()):
            if (label, usage) != (shared[f].get("label"), shared[f].get("usage")):
                disagree.append("triggers.cue: %s's %s has its own label or help; give it shared.yaml's" % (t, f))
    elif len(by) > 1 and len(set(by.values())) > 1:
        disagree.append("shared.yaml: %s is in %s, with different help; give it one there" % (f, ", ".join(sorted(by))))
for f in sorted(set(shared) - set(fields)):
    disagree.append("shared.yaml: no trigger type has %s" % f)

if disagree:
    for d in disagree:
        print("keda-scalers: %s" % d, file=sys.stderr)
    print("keda-scalers: triggers.cue, the overlays, shared.yaml and KEDA %s's scaler schema disagree" % version, file=sys.stderr)
    sys.exit(1)

MARKS = {
    "\t//keda:vendor-option-labels": ["\t" + l for l in labels],
    "\t//keda:vendor-fields": ["\t" + l if l else "" for l in blocks],
}
lines_in = body.split("\n")
for m in MARKS:
    if m not in lines_in:
        print("keda-scalers: triggers.cue has no %s line" % m.strip(), file=sys.stderr)
        sys.exit(2)
out_body = []
for l in lines_in:
    out_body.extend(MARKS.get(l, [l]))
body = "\n".join(out_body)
ENUM = '"cron" | "other"'
if body.count(ENUM) != 1:
    print("keda-scalers: triggers.cue's type enum has no %s to add the vendor triggers to" % ENUM, file=sys.stderr)
    sys.exit(2)
body = body.replace(ENUM, '"cron" | %s | "other"' % " | ".join(q(n) for n in vendor_names))
gen = "\n".join([
    body,
    "",
    "// _vendor is what KEDA %s's scaler schema and hack/keda-scalers/vendors/ say of each typed vendor trigger: its fields" % version,
    "// and the KEDA settings they render as (keys), lists and their separators (join), settings refused in the trigger",
    "// and why (refuse), settings needed in the trigger or elsewhere (needs), and fields that go together.",
    "_vendor: {",
] + table + [
    "}",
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
