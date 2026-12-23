"""Render and health tests for an addon's definitions. Each addon's tests/run_tests.py
calls main() with its own directory.

Render: <addon>/tests/render/<case>/app.yaml goes through `vela dry-run --offline` with
every definition in the addon's definitions/, the addon's tests/fixtures/definitions,
the definitions/ of the sibling addons passed as `also`, and the KubeVela built-ins the
cases use (webservice, for example). `vela dry-run --offline` knows no definition it is
not given, so every component, trait, policy and workflow-step type the cases name that
none of those directories defines is fetched from kubevela's vela-templates at the tag
of the installed vela CLI, and cached in ~/.cache/kubevela-definition-tests/<version>/:
the tests use the stock definitions, not copies. expected.yaml lists objects
the output has to contain (each expected key and value present; lists compared item by
item). A case with error.txt instead has to fail, and the error has to contain each of its
lines.

Health: <addon>/tests/health/<case>.yaml names a definition, gives context.output (and
context.outputs for traits), the expected isHealth and optionally the expected
customStatus message. Both are rendered with `vela def render` and evaluated with cue.

Run an addon's tests: uv run --no-project --with pyyaml python3 <addon>/tests/run_tests.py [filter]
"""

import atexit
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

import yaml

VELA_TEMPLATES = (
    "https://raw.githubusercontent.com/kubevela/kubevela/v{version}"
    "/vela-templates/definitions/internal/{kind}/{name}.cue"
)
ENV = {**os.environ, "KUBECONFIG": "/dev/null"}


def contains(actual, expected, path="$"):
    if isinstance(expected, dict):
        if not isinstance(actual, dict):
            return f"{path}: want a map, got {actual!r}"
        for key, value in expected.items():
            if key not in actual:
                return f"{path}.{key}: missing"
            problem = contains(actual[key], value, f"{path}.{key}")
            if problem:
                return problem
        return None
    if isinstance(expected, list):
        if not isinstance(actual, list) or len(actual) != len(expected):
            return f"{path}: want {expected!r}, got {actual!r}"
        for i, (a, e) in enumerate(zip(actual, expected)):
            problem = contains(a, e, f"{path}[{i}]")
            if problem:
                return problem
        return None
    if actual != expected:
        return f"{path}: want {expected!r}, got {actual!r}"
    return None


def absent(actual, keys):
    """keys: dotted paths that must not be present in the object. A numeric segment indexes a list."""
    for dotted in keys:
        node = actual
        found = True
        for part in dotted.split("."):
            if isinstance(node, dict) and part in node:
                node = node[part]
            elif isinstance(node, list) and part.isdigit() and int(part) < len(node):
                node = node[int(part)]
            else:
                found = False
                break
        if found:
            return f"{dotted}: should be absent, is {node!r}"
    return None


def find(objects, want):
    for obj in objects:
        if obj.get("kind") == want.get("kind") and obj.get("metadata", {}).get("name") == want.get("metadata", {}).get("name"):
            return obj
    return None


def definitions_dir(tmp, sources):
    """Every .cue file of the source directories, in one directory."""
    for src in sources:
        if not os.path.isdir(src):
            continue
        for name in os.listdir(src):
            if not name.endswith(".cue") or not os.path.isfile(os.path.join(src, name)):
                continue
            if os.path.exists(os.path.join(tmp, name)):
                raise ValueError(f"two definitions files named {name}")
            shutil.copy(os.path.join(src, name), tmp)
    return tmp


def vela_cli_version():
    out = subprocess.run(["vela", "version"], capture_output=True, text=True, env=ENV).stdout
    match = re.search(r"CLI Version:\s*v?(\S+)", out)
    if not match:
        raise SystemExit(f"cannot read the vela CLI version from `vela version`:\n{out}")
    return match.group(1)


DEFINITION_NAME = re.compile(r'^"?([a-z0-9][a-z0-9-]*)"?:\s*\{', re.MULTILINE)


def defined_names(sources):
    """Names of the definitions in the source directories (top-level keys, not template)."""
    names = set()
    for src in sources:
        for name in os.listdir(src) if os.path.isdir(src) else []:
            if name.endswith(".cue"):
                with open(os.path.join(src, name)) as f:
                    names.update(DEFINITION_NAME.findall(f.read()))
    return names - {"template"}


def used_types(render_root):
    """(kind, type) of every component, trait, policy and workflow step the cases name."""
    used = set()
    for case in os.listdir(render_root) if os.path.isdir(render_root) else []:
        path = os.path.join(render_root, case, "app.yaml")
        if not os.path.exists(path):
            continue
        with open(path) as f:
            spec = (yaml.safe_load(f) or {}).get("spec", {})
        for component in spec.get("components", []):
            used.add(("component", component["type"]))
            used.update(("trait", trait["type"]) for trait in component.get("traits", []))
        used.update(("policy", policy["type"]) for policy in spec.get("policies", []))
        used.update(("workflowstep", step["type"]) for step in spec.get("workflow", {}).get("steps", []))
    return used


def builtin_definitions(needed, into):
    """Copies the KubeVela built-in definitions in needed, (kind, name) pairs, as shipped
    with the installed vela CLI's version, into the directory into, and returns it. Fetched
    once into a shared cache; only the needed files are copied, so what one addon's run
    fetched does not leak into another's."""
    version = vela_cli_version()
    cache = os.path.join(os.path.expanduser("~"), ".cache", "kubevela-definition-tests", version)
    os.makedirs(cache, exist_ok=True)
    for kind, name in sorted(needed):
        path = os.path.join(cache, f"{name}.cue")
        if os.path.exists(path):
            continue
        url = VELA_TEMPLATES.format(version=version, kind=kind, name=name)
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                body = response.read()
        except urllib.error.HTTPError as e:
            raise SystemExit(f"{kind} {name} is not defined here, and not a KubeVela {version} built-in: {url}: {e}")
        except urllib.error.URLError as e:
            raise SystemExit(f"fetching built-in {kind} {name} (it is cached after the first run): {e}")
        with open(path, "wb") as f:
            f.write(body)
    for _, name in needed:
        shutil.copy(os.path.join(cache, f"{name}.cue"), into)
    return into


def run_render(case_dir, sources):
    with tempfile.TemporaryDirectory() as tmp:
        proc = subprocess.run(
            ["vela", "dry-run", "--offline", "-d", definitions_dir(tmp, sources), "-f", os.path.join(case_dir, "app.yaml")],
            capture_output=True, text=True, env=ENV,
        )
    error_file = os.path.join(case_dir, "error.txt")
    if os.path.exists(error_file):
        if proc.returncode == 0:
            return "rendered, but an error was expected"
        out = proc.stdout + proc.stderr
        for line in open(error_file).read().splitlines():
            if line.strip() and line.strip() not in out:
                return f"error does not mention {line.strip()!r}:\n{out[-600:]}"
        return None
    if proc.returncode != 0:
        return f"dry-run failed:\n{(proc.stdout + proc.stderr)[-2000:]}"
    objects = [d for d in yaml.safe_load_all(proc.stdout) if d]
    expected = yaml.safe_load(open(os.path.join(case_dir, "expected.yaml")))
    for want in expected.get("objects", []):
        mustnt = want.pop("_absent", [])
        got = find(objects, want)
        if got is None:
            names = [(o.get("kind"), o.get("metadata", {}).get("name")) for o in objects]
            return f"no {want.get('kind')}/{want.get('metadata', {}).get('name')} in {names}"
        problem = contains(got, want) or absent(got, mustnt)
        if problem:
            return f"{want['kind']}/{want['metadata']['name']}: {problem}"
    if "count" in expected and len(objects) != expected["count"]:
        return f"want {expected['count']} objects, got {len(objects)}"
    return None


def health_status(defs, definition):
    proc = subprocess.run(["vela", "def", "render", os.path.join(defs, definition)],
                          capture_output=True, text=True, env=ENV)
    if proc.returncode != 0 or "apiVersion:" not in proc.stdout:
        raise ValueError(f"vela def render {definition} failed: {(proc.stdout + proc.stderr)[-400:]}")
    # Log lines come first on stdout; the definition starts at apiVersion.
    text = proc.stdout[proc.stdout.index("apiVersion:"):]
    return yaml.safe_load(text)["spec"].get("status", {})


def evaluate(source, case, expression):
    """Evaluates one field of a healthPolicy or customStatus against the case's context."""
    context = {"output": case.get("output", {}), "outputs": case.get("outputs", {})}
    with tempfile.TemporaryDirectory() as tmp:
        with open(os.path.join(tmp, "status.cue"), "w") as f:
            f.write(source + "\ncontext: " + json.dumps(context) + "\n")
            f.write("parameter: " + json.dumps(case.get("parameter", {})) + "\n")
        proc = subprocess.run(["cue", "export", "-e", expression, os.path.join(tmp, "status.cue")],
                              capture_output=True, text=True)
    if proc.returncode != 0:
        raise ValueError(f"cue ({expression}): {proc.stderr.strip()}")
    return json.loads(proc.stdout)


def run_health(case_file, defs):
    case = yaml.safe_load(open(case_file))
    try:
        status = health_status(defs, case["definition"])
        got = evaluate(status.get("healthPolicy", ""), case, "isHealth")
        if got != case["want"]:
            return f"isHealth: want {case['want']}, got {got}"
        if "message" in case:
            message = evaluate(status.get("customStatus", ""), case, "message")
            if message != case["message"]:
                return f"message: want {case['message']!r}, got {message!r}"
    except ValueError as e:
        return str(e)
    return None


def main(addon_dir, also=()):
    """addon_dir: the addon under test. also: names of sibling addons whose definitions
    the render cases use as well."""
    here = os.path.join(addon_dir, "tests")
    defs = os.path.join(addon_dir, "definitions")
    sources = [defs, os.path.join(here, "fixtures", "definitions")]
    sources += [os.path.join(os.path.dirname(addon_dir), name, "definitions") for name in also]
    render_root = os.path.join(here, "render")
    defined = defined_names(sources)
    builtins = {(kind, name) for kind, name in used_types(render_root) if name not in defined}
    builtins_dir = tempfile.TemporaryDirectory()
    atexit.register(builtins_dir.cleanup)
    if builtins:
        sources.append(builtin_definitions(builtins, builtins_dir.name))
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    failures = 0
    total = 0
    for name in sorted(os.listdir(render_root)) if os.path.isdir(render_root) else []:
        if only not in f"render/{name}":
            continue
        total += 1
        problem = run_render(os.path.join(render_root, name), sources)
        print(("FAIL" if problem else "ok  "), f"render/{name}", f"\n     {problem}" if problem else "")
        failures += bool(problem)
    health_root = os.path.join(here, "health")
    for name in sorted(os.listdir(health_root)) if os.path.isdir(health_root) else []:
        if only not in f"health/{name}":
            continue
        total += 1
        problem = run_health(os.path.join(health_root, name), defs)
        print(("FAIL" if problem else "ok  "), f"health/{name}", f"\n     {problem}" if problem else "")
        failures += bool(problem)
    if total == 0:
        print(f"no tests selected (filter {only!r})" if only else "no tests found")
        sys.exit(1)
    print(f"{total - failures}/{total} passed")
    sys.exit(1 if failures else 0)

