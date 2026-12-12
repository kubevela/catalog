# Observability Definitions

This is a collection of definitions that could help you operate grafana, loki and prometheus.

## Installation

```shell
vela addon enable o11y-definitions
```

## References

[Grafana](https://grafana.com/) is an open source, feature rich metrics dashboard and graph editor for Graphite, Elasticsearch, OpenTSDB, Prometheus and InfluxDB.

## Grafana registration

The `grafana` config template registers a Grafana instance by writing a namespaced Secret, `v1/Secret`, that prism reads from its observability namespace. It carries the endpoint in the `o11y.oam.dev/grafana-endpoint` annotation and the credentials in `username`/`password` or `token`. Cluster-scoped output kinds are refused by the Config controller since KubeVela 1.12, so the template no longer emits the `Grafana` resource.

### Upgrade note

A registration created before this version exists as a Secret with no owner. The new Config refuses to take it over (`already exists and is not owned by this Config`), so delete the old `Grafana` resource (or its Secret) before re-enabling the addon, or adopt it by hand.
