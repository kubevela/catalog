# addon-docs

Generates each addon's pages for the [KubeVela docs site](https://kubevela.io/addons/catalog/) from the catalog
itself: its overview from `metadata.yaml`, its parameters from `parameter.cue`, a page per definition, its guides from
`docs/` (or its README), and a versions page, for every published version back to the oldest KubeVela release the
docs cover. CI runs it after each publish and pushes the result to the `docs-site` branch, which the site fetches when
it builds.

It is a Go module of its own because it reads definitions with KubeVela's own parsers; the catalog's other tooling
doesn't need KubeVela. It builds on KubeVela's newest release (no alphas, betas or release candidates):
`pin-kubevela.sh` finds it from kubevela/kubevela's tags and rewrites `go.mod` with it and its replace block. It never
moves the pin back, so a pin to the pre-release that first carries what the generator needs (1.12's `metadata.cue`
parser) holds until a later release is out. The publish job runs it before every generation; run it here to move the
checked-in pin, which the tests use, and `pin-kubevela.sh --check` to see whether it is behind.

## Run it

```shell
cd hack/addon-docs
go run . -out /tmp/addon-docs                 # every addon with release tags
go run . -out /tmp/addon-docs cert-manager    # one addon
```

To see the result on the site, build kubevela.github.io with `ADDON_CATALOG_DIR=/tmp/addon-docs yarn build`.

## What to change where

| To change | Edit |
| --- | --- |
| An addon's pages | The addon's own files: `metadata.yaml`, `+usage` comments in `parameter.cue` and its definitions, `docs/*.md` |
| One definition's page | `docs/definitions/<definition>.md`, added after its parameters (`placement: before` in its front matter puts it above them) |
| An addon's category or logo | `overrides.yaml`, until `metadata.yaml` carries them |
| The KubeVela releases covered, or when the newest stops being "Next" | `config.yaml`, on each KubeVela minor release |
| What the pages look like | `render.go`; then `UPDATE_GOLDEN=1 go test ./...` and review the goldens' diff |

A definition installed only for some parameters lives in `conditional/` and says when on a line of its own,
`// +if parameter.major == 2`. A `// +if-label=Crossplane 2` line beside it names the condition for the pill, and
`// +if-text=version >= 2.0.0, < 3.0.0` states it on the page in place of the expression. One name in several files
(`crossplane-xrd-v1.cue`, `crossplane-xrd-v2.cue`) gets one page, named for the definition, with a section each. The
three lines go together: a `conditional/` file needs all three, and a `definitions/` file, which the addon always
installs, none; anything else fails the addon, as does a file left in the old `variants/`. Pull requests that touch an
addon run the same rule first, without generating anything:
`make check-addon-markers` (`go run . -check`).

A definition's own metadata shows too, the same labels and annotations VelaUX reads: `labels: {"deprecated": "true"}`
marks it deprecated, `labels: {"ui-hidden": "true"}` notes VelaUX doesn't offer it, `definition.oam.dev/alias` gives
another name and `definition.oam.dev/example-url` (https only) links an example. The check refuses a `deprecated` or
`ui-hidden` that isn't `"true"` or `"false"`, and an `example-url` that isn't https. Its pages show the label (or, without one, the condition, `major=2`) as a pill
and state the condition as written; a name under more than one condition gets one page with a section each.

A crate-backed definition (KEP-2.20) in `definitions/` is keyed by its short name and sets `crate` and `apiVersion` in
its attributes; KubeVela stores it as `<crate>-<apiVersion>-<name>`. Its page and its row in the overview name it as
Applications must, `kueue/v1alpha1/queued`, and say so; the page and its `docs/definitions/<crate>-<apiVersion>-<name>.md`
keep the stored name. One keyed by its full name, or setting only one of the two attributes, doesn't load.

An addon for KubeVela 1.12.0 or later keeps its crate's lines in `crates/<crate>/<apiVersion>/definitions/<name>.cue`,
each keyed by its short name, and says what installs when in `metadata.cue`. Both are read with KubeVela's own
loaders (`pkg/addon`'s `LoadLocalInstallPackage` and `ParseConditions`), so the pages show what `vela addon enable`
plans from: the crate's name comes from its `_crate.cue`, and a line's definitions are the ones KubeVela renders for
it. Each definition takes the label of the scenario `metadata.cue` installs it in, through its `definitions` entry or
its crate line, as its pill. The overview gains a "What it installs" section: an "Always" line, then a section per
visible scenario with its example parameters, what it installs and what it needs (other addons and their version
ranges, Kubernetes and KubeVela versions, vela-core feature gates, and the `system` block of each line it installs); a
hidden scenario is a line under the visible scenario whose condition is one of its `&&` terms, or under "Always" when
none is. `upgrades` becomes an "Upgrading" section: the moves refused by default, then the allow, deny and breaking
rules. Conditions are shown as written, never evaluated. `deprecated` is read under `definition.oam.dev/` as well as
`custom.definition.oam.dev/`. `-check` also runs KubeVela's lint of `metadata.cue` (`LintAddon`, as `vela def test`
and `vela addon package` do), and fails on its errors.

An addon's pages land on its newest verified release (`addons/`), the one `vela addon enable` installs from the
default registry, or on its newest release when it is only in `experimental/addons/`. A newer experimental release
gets its own pages, marked experimental, and the landing overview points at them; versions.json marks each version's
registry so the picker can say so.

Each crate API line, from `crates/` or from crate-backed definitions in `definitions/`, gets a page of its own,
`api/<crate>-<line>.md`, read like an API reference: its stability (from the line's name, as Kubernetes reads an API
version), when the addon installs it (the scenario `metadata.cue` selects it in, and its own `enabled`), what it
needs (that scenario's requirements and dependencies, the line's `system` block, and any hidden scenario narrowing it),
its members, and what happens when a line is left out. The overview lists the lines and each member's page links its
line. A `definitions` entry may name a member as `<crate>/<line>/<name>` or `<crate>/*/<name>`.

An addon with `migrations/` (the steps `hack/addon-migrate` runs on an upgrade) or a `docs/upgrading.md` gets an
Upgrading page: `docs/upgrading.md`, the place for "Upgrading from 3.x" prose, then "What an upgrade runs", generated
from each `migrations/<name>.yaml`: the checks (detect and guard), then the migrations before the chart and after it,
in the order the runner plans them, each with the versions it runs from and its description.

An addon's `docs/_intro.md` joins its overview; `docs/index.md` is its guide; any other `docs/*.md` is a page of its
own; a docs page can't share a name with a generated one (`parameters.md`, `versions.md`). Links in `docs/` should be
absolute site paths (`/docs/...`, `/addons/...`); they're published as written.

## Tests

`go test ./...` renders cert-manager and Crossplane from `testdata/` and compares them with their goldens, and checks
which KubeVela releases each addon version is for.
