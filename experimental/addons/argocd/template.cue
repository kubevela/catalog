package main

import "strings"

// The chart's values key for each part of Argo CD that runs its own pods.
_parts: ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"]

// The parts that scale out: the application controller shards rather than scaling, so runs one.
_scaled: ["server", "repoServer", "applicationSet"]

// The parts with a metrics endpoint the chart can put a ServiceMonitor on.
_monitored: ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_install: {
	name: "argocd"
	// Fixed: every addon's installWith=argo writes its Argo CD Application here.
	namespace: "argocd"
	chart: {
		source:  "argo-cd"
		repoURL: "https://argoproj.github.io/argo-helm"
		version: parameter.version
		// Argo CD 3.0, the oldest whose Application spec the definition writes and whose chart keeps its CRDs by crds.keep.
		minVersion: "8.0.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart ships its CRDs in templates/, so an upgrade updates them; keep leaves them on uninstall.
		crds: keep:             *parameter.keepCRDs | _
		dex: enabled:           *parameter.dex | _
		notifications: enabled: *parameter.notifications | _
		for p in _scaled {
			(p): replicas: *parameter.replicas | _
		}
		if parameter.highAvailability {
			for p in ["controller", "server", "repoServer", "applicationSet", "redis"] {
				(p): pdb: enabled: *true | _
			}
		}
		if parameter.insecure {
			configs: params: "server.insecure": *true | _
		}
		if parameter.monitoring {
			for p in _monitored {
				(p): metrics: {enabled: *true | _, serviceMonitor: enabled: *true | _}
			}
		}
		for p in _parts {
			(p): {
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			}
		}
		if parameter.nodeSelector != _|_ {global: nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {global: tolerations: *parameter.tolerations | _}
		if parameter.priorityClassName != _|_ {global: priorityClassName: *parameter.priorityClassName | _}
		if parameter.imagePullSecrets != _|_ {global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if _registry != "" {global: image: repository: *"\(_registry)/argoproj/argocd" | _}
		if _registry != "" {
			redis: image: repository: *"\(_registry)/docker/library/redis" | _
			dex: image: repository:   *"\(_registry)/dexidp/dex" | _
		}
	}
	keepCRDs: parameter.keepCRDs

	// Argo CD can't install itself, and Flux installing Argo CD is the fluxcd addon's business, not this one's.
	if parameter.installWith != "vela" {
		_refuse: "the argocd addon installs Argo CD with the vela installer only, not \(parameter.installWith): set installWith vela": true & false
	}
	if parameter.highAvailability && parameter.replicas < 2 {
		_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-argocd"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
