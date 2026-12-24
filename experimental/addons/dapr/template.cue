package main

import (
	"strconv"
	"strings"
)

// The CRD files at each Dapr minor this addon knows, under charts/dapr/crds/ at the release's git tag.
_crdFiles: {
	"1.17": ["components.yaml", "configuration.yaml", "httpendpoints.yaml", "resiliency.yaml", "subscription.yaml"]
	"1.18": ["components.yaml", "configuration.yaml", "httpendpoints.yaml", "mcpservers.yaml", "resiliency.yaml", "subscription.yaml", "workflowaccesspolicy.yaml"]
	"1.19": _crdFiles["1.18"]
}
// _mm is the version's major and minor, where it has them.
_mm: [if parameter.version =~ "^[0-9]+\\.[0-9]+\\." {[for x in strings.Split(parameter.version, ".")[0:2] {strconv.Atoi(x)}]}, [0, 0]][0]
_newer: _mm[0] > 1 || (_mm[0] == 1 && _mm[1] > 19)
// A minor the addon doesn't list takes 1.19's files, so the URLs build while the version is refused.
_files: [if _crdFiles["\(_mm[0]).\(_mm[1])"] != _|_ {_crdFiles["\(_mm[0]).\(_mm[1])"]}, _crdFiles["1.19"]][0]

// The control plane services, each a subchart taking its own log level and resources.
_services: ["dapr_operator", "dapr_placement", "dapr_scheduler", "dapr_sentry", "dapr_sidecar_injector"]

_install: {
	name:      "dapr"
	namespace: parameter.namespace
	chart: {
		source:  "dapr"
		repoURL: "https://dapr.github.io/helm-charts"
		version: parameter.version
		// The oldest of the three minors Dapr supports.
		minVersion: "1.17.0"
		majors: [1]
	}
	// The chart's crds/ never install: the CRDs Job applies them on every installer.
	keepCRDs: true
	// Dapr's upgrade guide applies the CRDs from the release's tag, as the Job does.
	crdJob: urls: [for f in _files {"\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(parameter.version)/charts/dapr/crds/\(f)"}]
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		global: {
			ha: enabled:         *parameter.highAvailability | _
			mtls: enabled:       *parameter.mtls | _
			prometheus: enabled: *parameter.monitoring | _
			logAsJson: *parameter.jsonLogs | _
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.imageRegistry != _|_ {registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
			if parameter.imagePullSecrets != _|_ {imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		}
		for s in _services {
			(s): {
				logLevel: *parameter.logLevel | _
				if parameter.resources != _|_ {resources: *parameter.resources | _}
			}
		}
		dapr_scheduler: cluster: {
			inMemoryStorage: *(parameter.schedulerStorage == "in-memory") | _
			if parameter.schedulerStorage == "persistent" {
				if parameter.schedulerStorageSize != _|_ {storageSize: *parameter.schedulerStorageSize | _}
				if parameter.schedulerStorageClass != _|_ {storageClassName: *parameter.schedulerStorageClass | _}
			}
		}
	}
}

// A minor the addon doesn't list may ship other CRD files, or charts that take other values.
if parameter.chartInstall if _newer {
	_refuseNewer: "Dapr \(parameter.version) is newer than this addon knows: it applies the CRDs of Dapr 1.17 to 1.19 only. Upgrade the addon for a later Dapr": true & false
}

_migrate: {
	topology: "deploy-dapr"
	// 1.0.0 installed Dapr 1.6 through the fluxcd addon. Thirteen minors on, and Dapr upgrades one minor at a time, so
	// an upgrade from it is a reinstall: a guard refuses it while 1.0.0's HelmRelease is there.
	from: major: 1
	// 1.0.0's HelmRelease, in vela-system with the addon's Application.
	access: [{
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["dapr"]
		verbs: ["get"]
	}]
	if _migrate.fromEarlier if !parameter.chartInstall {
		_refuse: "upgrading from dapr 1.0.0 with chartInstall=false would remove 1.0.0's HelmRelease, and Flux would uninstall Dapr with it. Disable 1.0.0 first, then enable this version": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-dapr"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
