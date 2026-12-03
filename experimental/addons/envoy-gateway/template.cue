package main

import "strings"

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
	// The CRDs Job applies Envoy Gateway's CRDs from its release on every installer: Helm never upgrades crds/, and a
	// Helm release of the CRDs chart passes the 1 MiB Secret Helm stores it in. The Gateway API CRDs come from the same
	// release's install.yaml, where the cluster has none or they are the ones this Job applied: a cluster provider's
	// (k3s's, a cloud's) are left alone. Disabling the addon leaves the CRDs, and every Gateway and route with them.
	crdJob: {
		let Base = "\(strings.TrimSuffix(parameter.crdsURL, "/"))/v\(strings.TrimPrefix(parameter.version, "v"))"
		urls: ["\(Base)/envoy-gateway-crds.yaml"]
		script: """
			owner=$(kubectl get crd gateways.gateway.networking.k8s.io --ignore-not-found -o jsonpath='{.metadata.name}|{.metadata.labels.addons\\.oam\\.dev/gateway-api}')
			case "$owner" in
			"" | *"|envoy-gateway")
				\(_hopScript)
				curl -fsSL "$BASE/install.yaml" -o /tmp/install.yaml
				yq 'select(.kind == "CustomResourceDefinition" and (.metadata.name | test("[.]gateway[.]networking[.](x-)?k8s[.]io$"))) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/install.yaml >/tmp/gateway-api-crds.yaml
				kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/gateway-api-crds.yaml
				;;
			*) echo "The cluster's Gateway API CRDs are not this addon's: left as they are" ;;
			esac
			"""
		env: [{name: "BASE", value: Base}, if _hop {name: "HOP_URL", value: strings.TrimSuffix(parameter.gatewayAPIURL, "/")}]
		rules: [if _hop {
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
	}
	charts: [{
		name:   "envoy-gateway"
		source: "gateway-helm"
		health: [{resource: {kind: "Deployment", name: "envoy-gateway"}, condition: type: "Available"}]
		// Each parameter becomes a default, so the same key in parameter.values wins.
		values: {
			crds: enabled: *false | _
			// certgen's ServiceAccount, Role, ClusterRole and bindings are Helm hooks, which no installer's uninstall deletes,
			// so Helm deletes them once the install or upgrade hooks succeed, and makes them again for the next.
			certgen: rbac: annotations: "helm.sh/hook-delete-policy": *"before-hook-creation,hook-succeeded" | _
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

// v0.1.0's Gateway API CRDs stored GRPCRoutes and ReferenceGrants at v1alpha2, which today's CRDs no longer serve, so
// the API server refuses them until each object is stored again through Gateway API v1.1.0, which serves both.
_hop: _migrate.fromEarlier && parameter.chartInstall && parameter.migration.enabled
_hopScript: [if _hop {"""
	for crd in grpcroutes referencegrants; do
		stored=$(kubectl get crd "$crd.gateway.networking.k8s.io" --ignore-not-found -o jsonpath='{.status.storedVersions}')
		case "$stored" in *v1alpha2*) ;; *) continue ;; esac
		[ -f /tmp/hop.yaml ] || curl -fsSL "$HOP_URL/v1.1.0/experimental-install.yaml" -o /tmp/hop.yaml
		CRD="$crd.gateway.networking.k8s.io" yq 'select(.kind == "CustomResourceDefinition" and .metadata.name == strenv(CRD)) | .metadata.labels."addons.oam.dev/gateway-api" = "envoy-gateway"' /tmp/hop.yaml >/tmp/hop-crd.yaml
		kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/hop-crd.yaml
		kubectl wait --for condition=Established --timeout=60s "crd/$crd.gateway.networking.k8s.io"
		storage=$(yq '.spec.versions[] | select(.storage) | .name' /tmp/hop-crd.yaml)
		if [ -n "$(kubectl get "$crd.gateway.networking.k8s.io" -A -o name)" ]; then
			kubectl get "$crd.gateway.networking.k8s.io" -A -o json | kubectl replace -f -
		fi
		kubectl patch crd "$crd.gateway.networking.k8s.io" --subresource=status --type=merge -p '{"status":{"storedVersions":["'"$storage"'"]}}'
		echo "Stored every $crd at $storage"
	done
	"""}, ":"][0]

_migrate: {
	topology: "deploy-envoy-gateway"
	// The GatewayClass waits on the chart, so the deploy step applies it too.
	deploy: [for c in _install.components {c.name}, if parameter.chartInstall {_gatewayClass.name}]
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
			for c in _install.components {c},
			if parameter.chartInstall {_gatewayClass},
			for c in _migrate.components {c},
		]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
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
