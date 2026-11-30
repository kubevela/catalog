package main

import "regexp"

// The oldest chart of each major the addon supports; majors refuses any other. The version's major, its first number,
// also picks the line of definitions: metadata.cue's crossplane-1 and crossplane-2 scenarios read it the same way, 1 for
// crossplane/v1alpha1 and 2 or later for crossplane/v2alpha1, so a new major that keeps the v2alpha1 contract only needs
// adding here.
_majors: {
	"1": minVersion: "1.20.0"
	"2": minVersion: "2.0.0"
}
_major: [if parameter.version =~ "^[^0-9]*[0-9]" {regexp.FindSubmatch("^[^0-9]*([0-9]+)", parameter.version)[1]}, ""][0]

_install: {
	name:      "crossplane"
	namespace: parameter.namespace
	chart: {
		source:     "crossplane"
		repoURL:    "https://charts.crossplane.io/stable"
		version: parameter.version
		majors: [1, 2]
		if _majors[_major] != _|_ {
			minVersion: _majors[_major].minVersion
		}
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		replicas: *parameter.replicas | _
		if parameter.monitoring {
			metrics: enabled: *true | _
		}
		if parameter.args != _|_ {
			args: *parameter.args | _
		}
		if parameter.resources != _|_ {
			resourcesCrossplane: *parameter.resources | _
		}
		if parameter.nodeSelector != _|_ {
			nodeSelector: *parameter.nodeSelector | _
			rbacManager: nodeSelector: *parameter.nodeSelector | _
		}
		if parameter.tolerations != _|_ {
			tolerations: *parameter.tolerations | _
			rbacManager: tolerations: *parameter.tolerations | _
		}
		if parameter.affinity != _|_ {
			affinity: *parameter.affinity | _
			rbacManager: affinity: *parameter.affinity | _
		}
		if parameter.priorityClassName != _|_ {
			priorityClassName: *parameter.priorityClassName | _
		}
		if parameter.imageRegistry != _|_ {
			image: repository: *"\(parameter.imageRegistry)/crossplane/crossplane" | _
		}
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: *parameter.imagePullSecrets | _
		}
		if parameter.packageCacheSize != _|_ {
			packageCache: sizeLimit: *parameter.packageCacheSize | _
		}
		if parameter.registryCaBundle != _|_ {
			registryCaBundleConfig: *parameter.registryCaBundle | _
		}
	}
}

_migrate: {
	topology: "deploy-crossplane"
	// The migrations are for an upgrade from 0.0.1, which installed the chart through the fluxcd addon.
	from: major: 0
	takeover: {
		version:     "0.0.1"
		helmRelease: "vela-system/crossplane"
		release:     "vela-system-crossplane"
	}
	// The 0.0.1 addon's HelmRelease.
	access: [{
		apiGroups: ["helm.toolkit.fluxcd.io"]
		resources: ["helmreleases"]
		resourceNames: ["crossplane"]
		verbs: ["get", "patch"]
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		// Crossplane is the hub's control plane: it runs where KubeVela does.
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			type: "topology"
			name: "deploy-crossplane"
			properties: clusters: ["local"]
		}]
	}
}
