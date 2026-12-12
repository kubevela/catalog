# Observability Definitions

This is a collection of definitions that could help you operate grafana, loki and prometheus.

## Installation

```shell
vela addon enable o11y-definitions
```

## References

[Grafana](https://grafana.com/) is an open source, feature rich metrics dashboard and graph editor for Graphite, Elasticsearch, OpenTSDB, Prometheus and InfluxDB.

## Grafana registration

The `grafana` config template registers a Grafana instance by writing a namespaced `v1/Secret` named `grafana.<config name>`, so the default `grafana-vela` Config creates `grafana.grafana-vela`. Prism reads registrations from its observability namespace, `o11y-system` unless it runs with `--observability-namespace`, and only picks up Secrets with that `grafana.` prefix: it takes the instance name from the rest of the name, the endpoint from the `o11y.oam.dev/grafana-endpoint` annotation, and the credentials from `username`/`password` or `token`. The grafana addon's create-config step therefore pins the Config to `o11y-system`. Cluster-scoped output kinds are refused by the Config controller since KubeVela 1.12, so the template no longer emits the `Grafana` resource.

### Upgrade note

A registration created before this version is a `Grafana` resource, which prism stores as the Secret `grafana.<config name>` in its observability namespace with no owner reference. The new Config writes that same Secret and will not take over an object it does not own (`object Secret o11y-system/grafana.grafana-vela already exists and is not owned by this Config`). Delete the old `Grafana` resource before re-enabling the addon, which removes its Secret, or delete the Secret itself.
