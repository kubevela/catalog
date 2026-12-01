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
			\(Hop)
			curl -fsSL "$BASE/install.yaml" -o /tmp/install.yaml
			yq 'select(.kind == "CustomResourceDefinition" and (.metadata.name | test("[.]gateway[.]networking[.](x-)?k8s[.]io$"))) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/install.yaml >/tmp/gateway-api-crds.yaml
			kubectl apply --server-side --force-conflicts --field-manager=envoy-gateway-addon -f /tmp/gateway-api-crds.yaml
			;;
		*) echo "The cluster's Gateway API CRDs are not this addon's: left as they are" ;;
		esac
		"""
	let Hop = [if _hop {"""
		for crd in grpcroutes referencegrants; do
			stored=$(kubectl get crd "$crd.gateway.networking.k8s.io" --ignore-not-found -o jsonpath='{.status.storedVersions}')
			case "$stored" in *v1alpha2*) ;; *) continue ;; esac
			[ -f /tmp/hop.yaml ] || curl -fsSL "$HOP_URL/v1.1.0/experimental-install.yaml" -o /tmp/hop.yaml
			CRD="$crd.gateway.networking.k8s.io" yq 'select(.kind == "CustomResourceDefinition" and .metadata.name == strenv(CRD)) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/hop.yaml >/tmp/hop-crd.yaml
			kubectl apply --server-side --force-conflicts --field-manager=envoy-gateway-addon -f /tmp/hop-crd.yaml
			kubectl wait --for condition=Established --timeout=60s "crd/$crd.gateway.networking.k8s.io"
			storage=$(yq '.spec.versions[] | select(.storage) | .name' /tmp/hop-crd.yaml)
			if [ -n "$(kubectl get "$crd.gateway.networking.k8s.io" -A -o name)" ]; then
				kubectl get "$crd.gateway.networking.k8s.io" -A -o json | kubectl replace -f -
			fi
			kubectl patch crd "$crd.gateway.networking.k8s.io" --subresource=status --type=merge -p '{"status":{"storedVersions":["'"$storage"'"]}}'
			echo "Stored every $crd at $storage"
		done
		"""}, ":"][0]
	let Spec = {
		type: "task"
		dependsOn: [Access]
		properties: {
			// Pinned by digest: kubectl, curl and yq.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [{name: "HOME", value: "/tmp"}, {name: "BASE", value: Base}, if _hop {name: "HOP_URL", value: strings.TrimSuffix(parameter.gatewayAPIURL, "/")}]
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
			rules: [{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]}, if _hop {
				apiGroups: ["apiextensions.k8s.io"]
				resources: ["customresourcedefinitions/status"]
				resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"]
				verbs: ["get", "patch"]
			}, if _hop {
				// kubectl wait watches the CRD it waits on.
				apiGroups: ["apiextensions.k8s.io"]
				resources: ["customresourcedefinitions"]
				resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"]
				verbs: ["watch"]
			}, if _hop {
				apiGroups: ["gateway.networking.k8s.io"]
				resources: ["grpcroutes", "referencegrants"]
				verbs: ["get", "list", "update"]
			}]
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

_migrate: {
	topology: "deploy-envoy-gateway"
	// The migrations take over what v0.1.0 applied as raw manifests, with no chart.
	from: major: 0
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from envoy-gateway v0.1.0, which applied Envoy Gateway's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, recreating the controller, or disable v0.1.0 first and enable this version fresh": true & false
	}
	if _migrate.fromEarlier if parameter.chartInstall if parameter.namespace != "envoy-gateway-system" {
		_refuseNamespace: "envoy-gateway v0.1.0 installed into envoy-gateway-system, and an upgrade takes it over there: leave namespace unset": true & false
	}
	let GatewayAPI = [for n in ["gatewayclasses", "gateways", "grpcroutes", "httproutes", "referencegrants", "tcproutes", "tlsroutes", "udproutes"] {"\(n).gateway.networking.k8s.io"}]
	// The objects the migrations stamp, recreate and delete, by name.
	access: [
		{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ["envoy-gateway-config"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["envoy-gateway"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["envoy-gateway-metrics-service", "gateway-api-admission-server"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["envoy-gateway"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["certgen", "gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["envoy-gateway", "gateway-api-admission-server"], verbs: ["get", "delete"]},
		{apiGroups: ["batch"], resources: ["jobs"], resourceNames: ["gateway-api-admission", "gateway-api-admission-patch"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: ["envoy-gateway-system"], verbs: ["get"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: ["gateway-system"], verbs: ["get", "delete"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: GatewayAPI, verbs: ["get", "patch"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["envoy-gateway-role", "gateway-api-admission", "metrics-reader", "proxy-role"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["envoy-gateway-rolebinding", "gateway-api-admission", "proxy-rolebinding"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["certgen", "infra-manager", "leader-election-role", "gateway-api-admission"], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings"], resourceNames: ["certgen", "infra-manager", "leader-election-rolebinding", "gateway-api-admission"], verbs: ["get", "delete"]},
	]
}

// v0.1.0's Gateway API CRDs stored GRPCRoutes and ReferenceGrants at v1alpha2, which today's CRDs no longer serve, so
// the API server refuses them until each object is stored again through Gateway API v1.1.0, which serves both.
_hop: _migrate.fromEarlier && parameter.chartInstall && parameter.migration.enabled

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
			for c in _migrate.components {c},
		]
		if _migrate.run {
			// The shared deploy step selects only the chart's components, so this one adds the CRDs Job they wait on and
			// the GatewayClass.
			workflow: steps: [for s in _migrate.steps {[if s.name == "deploy" {
				name: "deploy"
				type: "deploy"
				properties: policies: [_migrate.topology, "envoy-gateway-deploy"]
			}, s][0]}]
		}
		policies: [for p in _install.policies {p}, if parameter.chartInstall for p in _crds.policies {p}, for p in _migrate.policies {p}, if _migrate.run {
			name: "envoy-gateway-deploy"
			type: "override"
			properties: selector: [for c in _install.components {c.name}, "envoy-gateway-migrate", for c in _crds.components {c.name}, _gatewayClass.name]
		}, {
			// v0.1.0 applied everything as this component. The chart takes over what it renders under the same names; the
			// rest, the Gateway API CRDs and envoy-gateway-system included, must outlive the old revision. Orphan, not
			// strategy never: a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "envoy-gateway-keep-0x"
			properties: rules: [{
				selector: componentNames: ["envoy-gateway-resources"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-envoy-gateway"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
