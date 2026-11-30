package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

_install: {
	name:      "envoy-gateway"
	namespace: parameter.namespace
	chart: {
		source:  "gateway-helm"
		repoURL: "oci://docker.io/envoyproxy"
		version: parameter.version
		// The first release to publish its CRDs as envoy-gateway-crds.yaml, which the CRDs Job applies.
		minVersion: "1.4.0"
	}
	// The chart installs no CRDs, so there are none for an installer to delete.
	keepCRDs: true
	charts: [{
		name:   "envoy-gateway"
		source: "gateway-helm"
		// The CRDs Job applies them on every installer: Helm never upgrades crds/, and a Helm release of the CRDs
		// chart passes the 1 MiB Secret Helm stores it in.
		skipCRDs: true
		health: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			crds: enabled: *false | _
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

// The CRDs come from one release's files, so a range has none to read.
if parameter.chartInstall if parameter.version !~ "^v?[0-9]+\\.[0-9]+\\.[0-9]+$" {
	_refuseRange: "version \(parameter.version) is a range, and the CRDs come from one Envoy Gateway release: give an exact version": true & false
}

// Applies Envoy Gateway's CRDs from its release before the chart, on each cluster, as a Job named for what it applies,
// so it runs again only for another version. The Gateway API CRDs come from the same release's install.yaml, where the
// cluster has none or they are the ones this Job applied: a cluster provider's (k3s's, a cloud's) are left alone.
// Disabling the addon leaves the CRDs, and every Gateway and route with them.
_crds: {
	let Access = "envoy-gateway-crds-access"
	let SA = "envoy-gateway-crds"
	let Base = "\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(strings.TrimPrefix(parameter.version, "v"))"
	let Script = """
		set -eu
		curl -fsSL "$BASE/envoy-gateway-crds.yaml" -o /tmp/envoy-gateway-crds.yaml
		kubectl apply --server-side --force-conflicts --field-manager=envoy-gateway-addon -f /tmp/envoy-gateway-crds.yaml
		owner=$(kubectl get crd gateways.gateway.networking.k8s.io --ignore-not-found -o jsonpath='{.metadata.name}|{.metadata.labels.addons\\.oam\\.dev/gateway-api}')
		case "$owner" in
		"" | *"|envoy-gateway")
			curl -fsSL "$BASE/install.yaml" -o /tmp/install.yaml
			yq 'select(.kind == "CustomResourceDefinition" and (.metadata.name | test("[.]gateway[.]networking[.](x-)?k8s[.]io$"))) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/install.yaml >/tmp/gateway-api-crds.yaml
			kubectl apply --server-side --force-conflicts --field-manager=envoy-gateway-addon -f /tmp/gateway-api-crds.yaml
			;;
		*) echo "The cluster's Gateway API CRDs are not this addon's: left as they are" ;;
		esac
		"""
	let Spec = {
		type: "task"
		dependsOn: [Access]
		properties: {
			// Pinned by digest: kubectl, curl and yq.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [{name: "HOME", value: "/tmp"}, {name: "BASE", value: Base}]
		}
		traits: [{type: "service-account", properties: name: SA}, {
			type: "json-patch"
			properties: operations: [
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
			]
		}]
	}
	// A Job's pod template can't change, so another version, mirror or script is another Job.
	job: Spec & {name: "envoy-gateway-crds-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	components: [{
		name: Access
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: SA, namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: SA
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: SA
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
		}]
	}, job]
	policies: [{
		// Deleting a Job orphans its pods unless told otherwise. By type, not name: the Job being replaced is an earlier
		// version's, under a name this one no longer has.
		name: "envoy-gateway-crds-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]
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
		components: [
			for c in _install.components {c & {dependsOn: [_crds.job.name]}},
			if parameter.chartInstall for c in _crds.components {c},
			if parameter.chartInstall {_gatewayClass},
		]
		policies: [for p in _install.policies {p}, if parameter.chartInstall for p in _crds.policies {p}, {
			type: "topology"
			name: "deploy-envoy-gateway"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
