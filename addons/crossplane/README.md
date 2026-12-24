# Crossplane

Installs [Crossplane](https://crossplane.io), either major version, with definitions to match. The chart installs with
the built-in `helmchart` component on the hub cluster, or through Flux or Argo CD.

```shell
vela addon enable crossplane                    # Crossplane 2.5.0
vela addon enable crossplane version=1.20.15    # Crossplane 1.20.15
vela addon enable crossplane 'version=^2'       # the newest Crossplane 2
```

| Definition | Type | Line |
| --- | --- | --- |
| `crossplane/<line>/provider` | Component | `v1alpha1` and `v2alpha1` |
| `crossplane/<line>/function` | Component | `v1alpha1` and `v2alpha1` |
| `crossplane/<line>/runtime-config` | Trait, on a provider or function | `v1alpha1` and `v2alpha1` |
| `crossplane/<line>/xrd` | Component | `v1alpha1` and `v2alpha1`, in each one's shape |
| `crossplane/<line>/composition` | Component | `v1alpha1` and `v2alpha1`, pipeline mode |
| `crossplane/v2alpha1/activation-policy` | Component | `v2alpha1` only |

The definitions are two API lines of the `crossplane` crate: `v1alpha1` is installed for Crossplane 1, and `v2alpha1`
for Crossplane 2 or later. An Application names them in full, as `type: crossplane/v2alpha1/provider`; a bare `provider`
is refused. A line versions the definitions' contract, not Crossplane's: there are two because Crossplane 2 broke the
first, and a later breaking change to the definitions is a new line whatever Crossplane's version.

Needs KubeVela 1.12 or later. On 1.11, enable the previous version: `vela addon enable crossplane --version 0.0.1`.
Moving from 0.0.1 takes Crossplane to 1.20 by its own path first; see the
[addon docs](docs/index.md#from-the-001-experimental-addon).

`version` is an exact chart version, or a range within one major (`^2`, `~2.5.0`, `>=2.3 <3`), at or above `1.20.0` or
`2.0.0`. A range upgrades Crossplane whenever a newer chart in it is published, so the default is exact. Its major, the
first number, picks the line. Each line is whole, in `crates/crossplane/<line>/definitions/`, one file per definition
named by its short name, and `metadata.cue` selects the line by its `crossplane-1` and `crossplane-2` scenarios.

`crossplane/v2alpha1/xrd` requires `scope`, since an XRD's scope cannot change: `LegacyCluster`, the 1.x shape that
Crossplane 2 still serves, for every XRD made on Crossplane 1 and for any with `claimNames`. `crossplane/v1alpha1/xrd` takes
`scope: LegacyCluster` too, as its default, and writes nothing, so it can be set before the upgrade.

## Moving from Crossplane 1 to 2

Follow Crossplane's [upgrade guide](https://docs.crossplane.io/latest/guides/upgrade-to-crossplane-v2/) and add
`scope: LegacyCluster` to every `crossplane/v1alpha1/xrd` component first, then:

```shell
vela addon upgrade crossplane version=2.5.0
```

The release upgrades in place and claims keep working. The addon swaps the `v1alpha1` line for `v2alpha1`: a
`v1alpha1` definition an Application still uses stays, marked deprecated, so that Application keeps working, and a new
one is refused. Change each Application's types from `crossplane/v1alpha1/<name>` to `crossplane/v2alpha1/<name>` (see
the [addon docs](docs/index.md#moving-from-crossplane-1-to-2)). `upgrades:` in `metadata.cue` refuses a downgrade, a
skip of more than one minor version, and Crossplane 2 from anything but 1.20, before anything changes. Checks and migrations are
declared in `migrations/`, and `hack/addon-migrate/sync.sh` generates them into `resources/migrate/`. They run only on an
upgrade from 0.0.1 (`_migrate.from` in `template.cue`) or with migrations of your own attached, and moving from 0.0.1
takes `migration.enabled=true` (see the [addon docs](docs/index.md#from-the-001-experimental-addon)).

## Tests

```shell
vela def test addons/crossplane/tests
```
