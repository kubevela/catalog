package main

import "strings"

// The registry Flux's images come from, if not ghcr.io: imageRegistry, or fluxcd 3.x's registry.
_registry: [
	if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")},
	if parameter.registry != _|_ if parameter.registry != "" {strings.TrimSuffix(parameter.registry, "/")},
	"",
][0]

_gitops: !parameter.onlyHelmComponents

// The chart's values key for each controller, its image name, whether it runs, and its extra arguments.
_controllers: [
	{key: "sourceController", image: "source-controller", create: true, args: parameter.sourceControllerOptions},
	{key: "helmController", image: "helm-controller", create: true, args: parameter.helmControllerOptions},
	{key: "kustomizeController", image: "kustomize-controller", create: _gitops, args: parameter.kustomizeControllerOptions},
	{key: "notificationController", image: "notification-controller", create: _gitops && parameter.notifications},
	{key: "imageReflectionController", image: "image-reflector-controller", create: _gitops, args: parameter.imageReflectorControllerOptions},
	{key: "imageAutomationController", image: "image-automation-controller", create: _gitops, args: parameter.imageAutomationControllerOptions},
]

_install: {
	name:      "fluxcd"
	namespace: parameter.namespace
	chart: {
		source:  "flux2"
		repoURL: "https://fluxcd-community.github.io/helm-charts"
		version: parameter.version
		// Flux 2.7, the first to serve every API the definitions write (OCIRepository v1, the image APIs v1).
		minVersion: "2.17.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart ships its CRDs in templates/, so an upgrade updates them; keep leaves them on uninstall.
		if parameter.keepCRDs {
			crds: annotations: "helm.sh/resource-policy": *"keep" | _
		}
		for c in _controllers {
			(c.key): {
				create: *c.create | _
				if c.args != _|_ {container: additionalArgs: *c.args | _}
				if _registry != "" {image: *"\(_registry)/fluxcd/\(c.image)" | _}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			}
		}
		// The CLI runs the chart's pre-install check.
		if _registry != "" {cli: image: *"\(_registry)/fluxcd/flux-cli" | _}
		if parameter.nodeSelector != _|_ {cli: nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {cli: tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {cli: affinity: *parameter.affinity | _}
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
		if parameter.monitoring {
			prometheus: podMonitor: create: *true | _
		}
	}
	keepCRDs: parameter.keepCRDs

	// Flux can't install itself, and Argo CD installing Flux is the argocd addon's business, not this one's.
	if parameter.installWith != "vela" {
		_refuse: "the fluxcd addon installs Flux with the vela installer only, not \(parameter.installWith): set installWith vela": true & false
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-fluxcd"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
