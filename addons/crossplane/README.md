# Crossplane

Installs [Crossplane](https://crossplane.io), either major version, with definitions to match. The chart installs with
the built-in `helmchart` component on the hub cluster, or through Flux or Argo CD.

```shell
vela addon enable crossplane                    # Crossplane 2.5.0
vela addon enable crossplane version=1.20.15    # Crossplane 1.20.15
vela addon enable crossplane 'version=^2'       # the newest Crossplane 2
```

| Definition | Type | Crossplane |
| --- | --- | --- |
| `crossplane-provider` | Component | 1 and 2 |
| `crossplane-function` | Component | 1 and 2 |
| `crossplane-runtime-config` | Trait, on a provider or function | 1 and 2 |
| `crossplane-xrd` | Component | 1 and 2, in each one's shape |
| `crossplane-composition` | Component | 1 and 2, pipeline mode |
| `crossplane-activation-policy` | Component | 2 only |

Needs KubeVela 1.12 or later. On 1.11, enable the previous version: `vela addon enable crossplane --version 0.0.1`.
Moving from 0.0.1 takes Crossplane to 1.20 by its own path first; see the
[addon docs](docs/index.md#from-the-001-experimental-addon).

`version` is an exact chart version, or a range within one major (`^2`, `~2.5.0`, `>=2.3 <3`), at or above `1.20.0` or
`2.0.0`. A range upgrades Crossplane whenever a newer chart in it is published, so the default is exact. Its major, the
first number, picks the definitions. Those that differ by major live in `conditional/`, each with its `// +if` line,
and `hack/addon-optional/sync.sh` renders them into `resources/conditional.cue`.

`crossplane-xrd` keeps one name on both majors, so an Application keeps its component type across an upgrade. On
Crossplane 2, `scope` is required, since an XRD's scope cannot change: `LegacyCluster`, the 1.x shape that Crossplane 2
still serves, for every XRD made on Crossplane 1 and for any with `claimNames`. Crossplane 1 takes `scope: LegacyCluster`
too, as its default, and writes nothing, so it can be set before the upgrade.

## Moving from Crossplane 1 to 2

Follow Crossplane's [upgrade guide](https://docs.crossplane.io/latest/guides/upgrade-to-crossplane-v2/) and add
`scope: LegacyCluster` to every `crossplane-xrd` component first, then:

```shell
vela addon upgrade crossplane version=2.5.0
```

The release upgrades in place and claims keep working. Downgrading is not supported: the addon's `upgrade-path` check
refuses it, as it does a skip of more than one minor version, before anything changes. Checks and migrations are
declared in `migrations/`, and `hack/addon-migrate/sync.sh` generates them into `resources/migrate/`; moving from 0.0.1
takes `migration.enabled=true` (see the [addon docs](docs/index.md#from-the-001-experimental-addon)).

## Tests

```shell
vela def test addons/crossplane/tests
```
