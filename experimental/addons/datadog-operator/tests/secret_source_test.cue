import "vela/test"

_es: {
	secretSource: "external-secrets"
	secretStore: name: "platform"
	apiKey: key: "datadog/api-key"
	appKey: key: "datadog/app-key"
}

_keysES: {
	apiVersion: "external-secrets.io/v1"
	kind:       "ExternalSecret"
	metadata: {name: "datadog-secret", namespace: "datadog"}
	spec: {
		secretStoreRef: {name: "platform", kind: "ClusterSecretStore"} @exact()
		refreshInterval: "1h"
		target: {name: "datadog-secret", creationPolicy: "Owner", template: type: "Opaque"}
		data: [
			{secretKey: "api-key", remoteRef: {key: "datadog/api-key"} @exact()},
			{secretKey: "app-key", remoteRef: {key: "datadog/app-key"} @exact()},
		] @exact()
	}
}

"config reads the Secret people make, with no credentials component or external-secrets addon": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"datadog-operator": dependsOn?: _|_
			"datadog-namespace"?:   _|_
			"datadog-credentials"?: _|_
		}
		application: spec: policies: [{type: "take-over"}] @contains() @not()
		plan: scenarios: "external-secrets": false
	}
}

"external-secrets keeps credentialsSecret from the store, after the datadog namespace, before the operator": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: {
		components: {
			"datadog-namespace": {
				type:       "k8s-objects"
				dependsOn?: _|_
				properties: objects: [{apiVersion: "v1", kind: "Namespace", metadata: name: "datadog"}] @exact()
			}
			"datadog-credentials": {
				type: "k8s-objects"
				dependsOn: ["datadog-namespace"] @exact()
				properties: objects: [_keysES] @exact()
			}
			"datadog-operator": {
				dependsOn: ["datadog-credentials"] @exact()
				properties: values: {apiKeyExistingSecret: "datadog-secret", appKeyExistingSecret: "datadog-secret"}
			}
			"datadog-agent": {
				dependsOn: ["datadog-operator"]
				properties: objects: [{spec: global: credentials: {
					apiSecret: {secretName: "datadog-secret", keyName: "api-key"}
					appSecret: {secretName: "datadog-secret", keyName: "app-key"}
				}}]
			}
		}
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"the namespace is taken over if it exists, and kept on disable": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: application: spec: policies: [
		{
			type: "take-over"
			name: "datadog-namespace-take-over"
			properties: rules: [{selector: {componentNames: ["datadog-namespace"], resourceTypes: ["Namespace"]} @exact()}] @exact()
		},
		{
			type: "garbage-collect"
			name: "datadog-namespace-keep"
			properties: rules: [{selector: {componentNames: ["datadog-namespace"], resourceTypes: ["Namespace"]}, strategy: "never"}] @exact()
		},
		{type: "garbage-collect", name: "datadog-operator-delete-order", properties: order: "dependency"},
	] @contains()
}

"another credentialsSecret names the Secret External Secrets keeps": test.#AddonRender & {
	addon: ".."
	parameter: _es & {credentialsSecret: "dd-keys"}
	expect: components: {
		"datadog-credentials": properties: objects: [{metadata: name: "dd-keys", spec: target: name: "dd-keys"}]
		"datadog-operator": properties: values: {apiKeyExistingSecret: "dd-keys", appKeyExistingSecret: "dd-keys"}
	}
}

"a property picks the key out of a structured secret": test.#AddonRender & {
	addon: ".."
	parameter: {
		secretSource: "external-secrets"
		secretStore: name: "platform"
		apiKey: {key: "datadog", property: "api"}
		appKey: {key: "datadog", property: "app"}
	}
	expect: components: "datadog-credentials": properties: objects: [{spec: data: [
		{secretKey: "api-key", remoteRef: {key: "datadog", property: "api"} @exact()},
		{secretKey: "app-key", remoteRef: {key: "datadog", property: "app"} @exact()},
	] @exact()}]
}

"flux: the HelmRelease waits for the credentials": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "flux"}
	expect: components: {
		"datadog-operator": {
			dependsOn: ["datadog-credentials"]
			properties: objects: [_, {kind: "HelmRelease"}]
		}
		"datadog-credentials": type: "k8s-objects"
	}
}

"argo: the Argo CD Application waits for the credentials": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "argo"}
	expect: components: "datadog-operator": {
		dependsOn: ["datadog-credentials"]
		properties: objects: [{kind: "Application"}]
	}
}

"chartInstall false makes no credentials": test.#AddonRender & {
	addon: ".."
	parameter: _es & {chartInstall: false}
	expect: components: {
		"datadog-namespace"?:   _|_
		"datadog-credentials"?: _|_
	}
}

"refuses external-secrets without the application key": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform", apiKey: key: "datadog/api-key"}
	expect: error: =~"app-key.*key: cannot convert incomplete"
}

"refuses external-secrets without a store": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", apiKey: key: "a", appKey: key: "b"}
	expect: error: =~"secretStore"
}
