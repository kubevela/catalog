import "vela/test"

// An upgrade from v0.1.0 that takes over its objects, as the docs give it.
_from0x: {
	addon:           ".."
	previousVersion: "v0.1.0"
	parameter: migration: enabled: true
}

"a fresh install runs no migrations and no storage hop": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"envoy-gateway-migrate-access"?: _|_
			"envoy-gateway-migrations"?:     _|_
		}
		application: spec: {
			components: [{name: =~"^envoy-gateway-migrate"}] @contains() @not()
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
			components: [{name: =~"^envoy-gateway-crds-", properties: env: [{name: "HOP_URL"}] @contains()}] @contains() @not()
		}
	}
}

"an upgrade within 1.x runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	expect: {
		components: "envoy-gateway-migrations"?: _|_
		application: spec: {
			workflow: {
				steps: [{name: =~"^migrate-"}] @contains() @not()
			}
			components: [{name: =~"^envoy-gateway-crds-", properties: env: [{name: "HOP_URL"}] @contains()}] @contains() @not()
		}
	}
}

"an upgrade from v0.1.0 without migration.enabled is refused, naming it and why": test.#AddonRender & {
	addon:           ".."
	previousVersion: "v0.1.0"
	expect: error: =~"upgrading from envoy-gateway v0.1.0, which applied Envoy Gateway's manifests itself: the chart can't install over them.*Set migration.enabled=true"
}

"an upgrade from v0.1.0 into another namespace is refused": _from0x & test.#AddonRender & {
	parameter: namespace: "gateways"
	expect: error: =~"envoy-gateway v0.1.0 installed into envoy-gateway-system"
}

"an upgrade from v0.1.0 with no chart to install is not refused and runs no migrations": test.#AddonRender & {
	addon:           ".."
	previousVersion: "v0.1.0"
	parameter: chartInstall: false
	expect: {
		components: "envoy-gateway-migrations"?: _|_
		application: spec: workflow: {
			steps: [{name: =~"^migrate-"}] @contains() @not()
		}
	}
}

"an upgrade from v0.1.0 drops the admission webhook and takes over before the chart, and cleans up after it": _from0x & test.#AddonRender & {
	expect: {
		components: "envoy-gateway-migrations": properties: objects: [{
			kind: "ConfigMap"
			data: {
				"detect-0x":       =~"kind: detect"
				"installed-by-0x": =~"kind: guard"
				"admission-0x":    =~"kind: migration"
				"takeover-0x":     =~"\\nafter: admission-0x\\n"
				"recreate-0x":     =~"\\nafter: takeover-0x\\n"
				"clean-up-0x":     =~"\\nphase: post\\n"
			}
		}]
		application: spec: workflow: {
			steps: [
				{name: "migrate-pre", properties: policies: ["deploy-envoy-gateway", "envoy-gateway-migrate-pre"]},
				{name: "deploy", properties: policies: ["deploy-envoy-gateway", "envoy-gateway-install"]},
				{name: "migrate-post", properties: policies: ["deploy-envoy-gateway", "envoy-gateway-migrate-post"]},
			] @contains()
		}
	}
}

// The chart waits on the CRDs Job, so the deploy step must apply it.
"the deploy step of an upgrade from v0.1.0 runs the CRDs Job and the GatewayClass too": _from0x & test.#AddonRender & {
	expect: application: spec: policies: [{
		name: "envoy-gateway-install"
		type: "override"
		properties: selector: ["envoy-gateway", "envoy-gateway-crds-access", =~"^envoy-gateway-crds-[0-9a-f]{10}$", "envoy-gateway-class", "envoy-gateway-migrate"]
	}] @contains()
}

"an upgrade from v0.1.0 moves GRPCRoutes and ReferenceGrants through Gateway API v1.1.0 in the CRDs Job": _from0x & test.#AddonRender & {
	expect: {
		application: spec: components: [{
			name: =~"^envoy-gateway-crds-[0-9a-f]{10}$"
			properties: {
				cmd: ["sh", "-c", =~"(?s)v1[.]1[.]0/experimental-install[.]yaml.*storedVersions"]
				env: [{name: "HOP_URL", value: "https://github.com/kubernetes-sigs/gateway-api/releases/download"}] @contains()
			}
		}] @contains()
		components: "envoy-gateway-crds-access": properties: objects: [{
			kind: "ClusterRole"
			rules: [
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions/status"], resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"], verbs: ["get", "patch"]},
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["grpcroutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io"], verbs: ["watch"]},
				{apiGroups: ["gateway.networking.k8s.io"], resources: ["grpcroutes", "referencegrants"], verbs: ["get", "list", "update"]},
			] @contains()
		}] @contains()
	}
}

"gatewayAPIURL points the storage hop at a mirror": _from0x & test.#AddonRender & {
	parameter: gatewayAPIURL: "https://mirror.example/gateway-api/"
	expect: application: spec: components: [{
		name: =~"^envoy-gateway-crds-"
		properties: env: [{name: "HOP_URL", value: "https://mirror.example/gateway-api"}] @contains()
	}] @contains()
}

"the takeover's access names the objects it stamps, recreates and deletes": _from0x & test.#AddonRender & {
	expect: components: "envoy-gateway-migrate-access": properties: objects: [{
		kind: "ClusterRole"
		rules: [
			{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: ["gateway-api-admission"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["configmaps"], resourceNames: ["envoy-gateway-config"], verbs: ["get", "patch"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["envoy-gateway", "gateway-api-admission-server"], verbs: ["get", "delete"]},
			{apiGroups: [""], resources: ["namespaces"], resourceNames: ["gateway-system"], verbs: ["get", "delete"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["gatewayclasses.gateway.networking.k8s.io", "gateways.gateway.networking.k8s.io", "grpcroutes.gateway.networking.k8s.io", "httproutes.gateway.networking.k8s.io", "referencegrants.gateway.networking.k8s.io", "tcproutes.gateway.networking.k8s.io", "tlsroutes.gateway.networking.k8s.io", "udproutes.gateway.networking.k8s.io"], verbs: ["get", "patch"]},
		] @contains()
	}] @contains()
}

"v0.1.0's component is orphaned, never deleted, whichever version runs": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		type: "garbage-collect"
		name: "envoy-gateway-keep-0x"
		properties: rules: [{
			selector: componentNames: ["envoy-gateway-resources"]
			propagation: "orphan"
		}]
	}] @contains()
}

"the CRDs Job retries until it succeeds, rather than failing under a name it keeps": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: =~"^envoy-gateway-crds-[0-9a-f]{10}$"
		traits: [{type: "json-patch", properties: operations: [{op: "add", path: "/spec/backoffLimit", value: 1000}] @contains()}] @contains()
	}] @contains()
}
