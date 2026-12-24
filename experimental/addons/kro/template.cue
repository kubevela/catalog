package main

import (
	"strconv"
	"strings"
)

// The OCI chart tags carry no v, while kro's git tags and each Chart.yaml do: the chart installs by tag.
_version: strings.TrimPrefix(parameter.version, "v")

// The CRD files at each kro minor this addon knows, under helm/crds/ at the release's git tag.
_crdFiles: "0.10": ["internal.kro.run_graphrevisions.yaml", "kro.run_graphs.yaml", "kro.run_resourcegraphdefinitions.yaml"]
// _mm is the version's major and minor, where it has them.
_mm: [if _version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(_version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_newer: _mm[0] > 0 || _mm[1] > 10
// A minor the addon doesn't list takes 0.10's files, so the URLs build while the version is refused.
_files: [if _crdFiles["\(_mm[0]).\(_mm[1])"] != _|_ {_crdFiles["\(_mm[0]).\(_mm[1])"]}, _crdFiles["0.10"]][0]

_install: {
	name:      "kro"
	namespace: "kro-system"
	chart: {
		source:  "kro"
		repoURL: "oci://registry.k8s.io/kro/charts"
		version: _version
		// The oldest release whose CRD files, internal.kro.run_graphrevisions.yaml and kro.run_graphs.yaml among them,
		// the addon lists, and whose chart takes the values the parameters set.
		minVersion: "0.10.0"
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	// kro publishes no CRD-only manifest, so the Job applies the files the chart ships, from the release's git tag.
	crdJob: urls: [for f in _files {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(_version)/helm/crds/\(f)"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		deployment: {
			replicaCount: *parameter.replicas | _
			if parameter.resources != _|_ {resources: *parameter.resources | _}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
		}
		rbac: mode: *parameter.controllerAccess | _
		config: {
			allowCRDDeletion: *parameter.deleteInstanceCRDs | _
			logLevel:         *parameter.logLevel | _
			if parameter.featureGates != _|_ {featureGates: *parameter.featureGates | _}
		}
		if parameter.monitoring {
			metrics: {service: create: *true | _, serviceMonitor: enabled: *true | _}
		}
		if parameter.imageRegistry != _|_ {
			image: repository: *"\(strings.TrimSuffix(parameter.imageRegistry, "/"))/kro/kro" | _
		}
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
	}
}

// A minor the addon doesn't list may ship other CRD files, or charts that take other values.
if parameter.chartInstall if _newer {
	_refuseNewer: "kro \(parameter.version) is newer than this addon knows: it applies the CRDs of kro 0.10 only. Upgrade the addon for a later kro": true & false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-kro"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
