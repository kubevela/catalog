package main

import "strings"

_argo: parameter.installWith == "argo"

_install: {
	name:      "envoy-gateway"
	namespace: parameter.namespace
	chart: {
		// Both charts are published together, at the same version, from one registry.
		source:  "gateway-helm"
		repoURL: "oci://docker.io/envoyproxy"
		version: parameter.version
		// The first release with gateway-crds-helm, the CRDs as a chart of their own, which Argo CD installs.
		minVersion: "1.4.0"
	}
	// Disabling never deletes the CRDs, and so every Gateway and route: Helm never deletes a chart's crds/, and the
	// Argo CD Application for the CRDs chart goes without the deleting finalizer.
	keepCRDs: true
	charts: [if _argo {
		// gateway-crds-helm holds the CRDs as templates, which Argo CD applies server-side. A Helm release of them
		// passes the 1 MiB Secret Helm stores it in, so the vela installer and Flux install gateway-helm's crds/.
		name:   "envoy-gateway-crds"
		source: "gateway-crds-helm"
		crds:   true
		values: crds: {gatewayAPI: {enabled: *true | _, channel: *"experimental" | _}, envoyGateway: enabled: *true | _}
	}, {
		name:   "envoy-gateway"
		source: "gateway-helm"
		after: [if _argo {"envoy-gateway-crds"}]
		health: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			crds: enabled: *!_argo | _
			deployment: {
				replicas: *parameter.replicas | _
				if parameter.resources != _|_ {envoyGateway: resources: *parameter.resources | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
				if parameter.nodeSelector != _|_ {pod: nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {pod: tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {pod: affinity: *parameter.affinity | _}
			}
			if parameter.highAvailability {
				podDisruptionBudget: minAvailable: *1 | _
			}
			if parameter.imageRegistry != _|_ {
				global: imageRegistry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _
			}
			if parameter.imagePullSecrets != _|_ {
				global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
		}
	}]

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuse: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}
}

// The GatewayClass Gateways name to be run by this Envoy Gateway, once the controller (or its installer) is in place.
_gatewayClass: {
	name: "envoy-gateway-class"
	type: "k8s-objects"
	dependsOn: ["envoy-gateway"]
	properties: objects: [{
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "GatewayClass"
		metadata: name:       parameter.gatewayClass
		spec: controllerName: "gateway.envoyproxy.io/gatewayclass-controller"
	}]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, if parameter.chartInstall {_gatewayClass}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-envoy-gateway"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
