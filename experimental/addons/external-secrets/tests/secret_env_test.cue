import "vela/test"

_deploy: {
	apiVersion: "apps/v1"
	kind:       "Deployment"
	metadata: name: "shop"
	spec: template: spec: containers: [
		{name: "shop", image: "shop:1", envFrom: [{configMapRef: name: "shop-config"}]},
		{name: "proxy", image: "envoy:1"},
	]
}

_env: {
	definition: "external-secrets/v1alpha1/secret-env"
	context: {name: "shop", namespace: "shop"}
	workload: *_deploy | {...}
}

"an ExternalSecret for the workload, read into every container's environment": test.#TraitRender & _env & {
	parameter: {
		store: name: "vault"
		data: [{key: "DB_PASSWORD", remoteKey: "shop/db", property: "password"}]
	}
	expect: {
		outputs: "secret-env": {
			apiVersion: "external-secrets.io/v1"
			kind:       "ExternalSecret"
			metadata: name: "shop-secret-env"
			spec: {
				secretStoreRef: {name: "vault", kind: "SecretStore"}
				target: {name: "shop-secret-env", creationPolicy: "Owner", deletionPolicy: "Retain"} @exact()
				refreshPolicy:   "Periodic"
				refreshInterval: "1h"
				data: [{secretKey: "DB_PASSWORD", remoteRef: {key: "shop/db", property: "password"}}]
			}
		}
		context: output: spec: template: spec: containers: [
			{name: "shop", envFrom: [{configMapRef: name: "shop-config"}, {secretRef: name: "shop-secret-env"}] @exact()},
			{name: "proxy", envFrom: [{secretRef: name: "shop-secret-env"}] @exact()},
		]
	}
}

"only the containers named": test.#TraitRender & _env & {
	parameter: {
		store: {name: "platform", kind: "ClusterSecretStore"}
		dataFrom: [{remoteKey: "shop/env"}]
		containers: ["shop"]
	}
	expect: {
		outputs: "secret-env": spec: dataFrom: [{extract: key: "shop/env"}]
		context: output: spec: template: spec: containers: [
			{name: "shop", envFrom: [_, {secretRef: name: "shop-secret-env"}]},
			{name: "proxy", envFrom?: _|_},
		]
	}
}

"mounted as files instead, read only": test.#TraitRender & _env & {
	parameter: {
		store: name: "vault"
		data: [{key: "tls.crt", remoteKey: "shop/tls", property: "crt"}]
		mount: "volume"
		path:  "/etc/shop/tls"
		secretName: "shop-tls"
	}
	expect: {
		outputs: "secret-env": spec: target: name: "shop-tls"
		context: output: spec: template: spec: {
			volumes: [{name: "secret-env", secret: secretName: "shop-tls"}]
			containers: [
				{name: "shop", volumeMounts: [{name: "secret-env", mountPath: "/etc/shop/tls", readOnly: true}], envFrom: [{configMapRef: name: "shop-config"}] @exact()},
				{name: "proxy", volumeMounts: [{name: "secret-env", mountPath: "/etc/shop/tls", readOnly: true}]},
			]
		}
	}
}

"a CronJob's pods get it too": test.#TraitRender & _env & {
	workload: {
		apiVersion: "batch/v1"
		kind:       "CronJob"
		metadata: name: "shop"
		spec: jobTemplate: spec: template: spec: containers: [{name: "report", image: "report:1"}]
	}
	parameter: {store: name: "vault", data: [{key: "TOKEN", remoteKey: "shop/token"}]}
	expect: context: output: spec: jobTemplate: spec: template: spec: containers: [{name: "report", envFrom: [{secretRef: name: "shop-secret-env"}]}]
}

"refuses volume without a path": test.#TraitRender & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}], mount: "volume"}
	expect: error: =~"mount volume needs a path"
}

"refuses a path without volume": test.#TraitRender & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}], path: "/etc/shop"}
	expect: error: =~"path is for mount volume: env reads every key into the environment"
}

"refuses a container the workload doesn't have": test.#TraitRender & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}], containers: ["sidecar"]}
	expect: error: =~"no container sidecar in the workload: it has shop, proxy"
}

"refuses an ExternalSecret with no keys": test.#TraitRender & _env & {
	parameter: store: name: "vault"
	expect: error: =~"secret-env needs data or dataFrom"
}

"healthy once its Secret is synced": test.#TraitStatus & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: outputs: "secret-env": status: conditions: [{type: "Ready", status: "True", reason: "SecretSynced"}]
	expect: {healthy: true, message: "Synced to Secret shop-secret-env", details: secret: "shop-secret-env"}
}

"not healthy until then, saying the pods wait for it": test.#TraitStatus & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: outputs: "secret-env": status: conditions: [{type: "Ready", status: "False", reason: "SecretSyncedError", message: "could not get secret data from provider"}]
	expect: {healthy: false, message: "SecretSyncedError: could not get secret data from provider. The workload's pods wait for Secret shop-secret-env"}
}

"waiting before ESO has synced": test.#TraitStatus & _env & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: outputs: "secret-env": {}
	expect: {healthy: false, message: "Waiting for External Secrets to sync Secret shop-secret-env, which the workload's pods wait for"}
}
