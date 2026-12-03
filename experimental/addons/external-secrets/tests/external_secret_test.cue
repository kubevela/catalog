import "vela/test"

_es: {
	definition: "external-secrets/v1alpha1/external-secret"
	context: {name: "shop-db", namespace: "shop"}
}

"syncs keys from a store into a Secret named for the component": test.#ComponentRender & _es & {
	parameter: {
		store: name: "vault"
		data: [
			{key: "username", remoteKey: "shop/db", property: "username"},
			{key: "password", remoteKey: "shop/db", property: "password"},
		]
	}
	expect: output: {
		apiVersion: "external-secrets.io/v1"
		kind:       "ExternalSecret"
		metadata: name: "shop-db"
		spec: {
			secretStoreRef: {name: "vault", kind: "SecretStore"} @exact()
			target: {name: "shop-db", creationPolicy: "Owner", deletionPolicy: "Retain"} @exact()
			refreshPolicy:   "Periodic"
			refreshInterval: "1h"
			data: [
				{secretKey: "username", remoteRef: {key: "shop/db", property: "username"} @exact()},
				{secretKey: "password", remoteRef: {key: "shop/db", property: "password"} @exact()},
			] @exact()
			dataFrom?:    _|_
			syncWindows?: _|_
		} @exact()
	}
}

"a version and decoding per key": test.#ComponentRender & _es & {
	parameter: {
		store: {name: "aws", kind: "ClusterSecretStore"}
		data: [{key: "tls.crt", remoteKey: "shop/cert", version: "AWSPREVIOUS", decoding: "Base64"}]
	}
	expect: output: spec: {
		secretStoreRef: {name: "aws", kind: "ClusterSecretStore"}
		data: [{secretKey: "tls.crt", remoteRef: {key: "shop/cert", version: "AWSPREVIOUS", decodingStrategy: "Base64"} @exact()}]
	}
}

"dataFrom extracts a JSON secret whole, and finds secrets by name and tags, rewriting keys": test.#ComponentRender & _es & {
	parameter: {
		store: name: "aws"
		dataFrom: [
			{extract: {remoteKey: "shop/config"}},
			{
				find: {name: "^shop-", tags: team: "shop"}
				rewrite: [{regexp: {source: "^shop-", target: ""}}]
			},
		]
	}
	expect: output: spec: {
		dataFrom: [
			{extract: {key: "shop/config"} @exact()},
			{
				find: {name: {regexp: "^shop-"}, tags: {team: "shop"}} @exact()
				rewrite: [{regexp: {source: "^shop-", target: ""}}]
			},
		] @exact()
		data?: _|_
	}
}

"OnChange syncs only when the ExternalSecret changes": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", refresh: "OnChange", data: [{key: "k", remoteKey: "r"}]}
	expect: output: spec: {refreshPolicy: "OnChange", refreshInterval?: _|_}
}

"CreatedOnce syncs once and never again": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", refresh: "CreatedOnce", data: [{key: "k", remoteKey: "r"}]}
	expect: output: spec: {refreshPolicy: "CreatedOnce", refreshInterval?: _|_}
}

"sync windows limit when a periodic refresh may run": test.#ComponentRender & _es & {
	parameter: {
		store: name: "vault"
		data: [{key: "k", remoteKey: "r"}]
		syncWindows: {kind: "allow", windows: [{schedule: "0 9 * * 1-5", duration: "8h"}]}
	}
	expect: output: spec: syncWindows: {kind: "allow", windows: [{schedule: "0 9 * * 1-5", duration: "8h"}]} @exact()
}

"the Secret's own name, type, labels and annotations, for a tool that reads a labelled Secret": test.#ComponentRender & _es & {
	parameter: {
		store: name: "vault"
		secretName: "kargo-repo"
		secretType: "Opaque"
		labels: "kargo.akuity.io/cred-type": "git"
		annotations: "example.com/owner": "shop"
		data: [{key: "password", remoteKey: "git/token"}]
		creationPolicy: "Orphan"
		deletionPolicy: "Retain"
		immutable:      true
	}
	expect: output: spec: target: {
		name:           "kargo-repo"
		creationPolicy: "Orphan"
		deletionPolicy: "Retain"
		immutable:      true
		template: {
			type: "Opaque"
			metadata: {
				labels: "kargo.akuity.io/cred-type": "git"
				annotations: "example.com/owner": "shop"
			} @exact()
			data?: _|_
		}
	} @exact()
}

"a template builds keys from what was fetched": test.#ComponentRender & _es & {
	parameter: {
		store: name: "vault"
		data: [{key: "password", remoteKey: "shop/db", property: "password"}]
		secretType: "kubernetes.io/basic-auth"
		template: {username: "shop", password: "{{ .password }}"}
	}
	expect: output: spec: target: template: {
		type: "kubernetes.io/basic-auth"
		data: {username: "shop", password: "{{ .password }}"} @exact()
	}
}

"namespaces make it a ClusterExternalSecret, which writes the Secret into each": test.#ComponentRender & _es & {
	parameter: {
		store: {name: "platform", kind: "ClusterSecretStore"}
		data: [{key: "api-key", remoteKey: "datadog/api-key"}]
		namespaces: {names: ["shop", "billing"], selector: team: "payments"}
	}
	expect: output: {
		apiVersion: "external-secrets.io/v1"
		kind:       "ClusterExternalSecret"
		metadata: name: "shop-db"
		spec: {
			externalSecretName: "shop-db"
			namespaces: ["shop", "billing"]
			namespaceSelectors: [{matchLabels: team: "payments"}]
			externalSecretSpec: {
				secretStoreRef: {name: "platform", kind: "ClusterSecretStore"}
				target: name: "shop-db"
				data: [{secretKey: "api-key", remoteRef: key: "datadog/api-key"}]
			}
		} @exact()
	}
}

"refuses an ExternalSecret with neither data nor dataFrom": test.#ComponentRender & _es & {
	parameter: store: name: "vault"
	expect: error: =~"needs data or dataFrom"
}

"refuses a dataFrom entry with both extract and find": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", dataFrom: [{extract: remoteKey: "a", find: name: "b"}]}
	expect: error: =~"parameter.dataFrom.0.(extract|find): field not allowed"
}

"refuses a dataFrom entry with neither extract nor find": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", dataFrom: [{rewrite: [{regexp: {source: "^a", target: ""}}]}]}
	expect: error: =~"dataFrom 0 needs extract, or find with name, tags or path"
}

"refuses a find with nothing to match on": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", dataFrom: [{find: decoding: "Auto"}]}
	expect: error: =~"dataFrom 0 needs extract, or find with name, tags or path"
}

"rewrites the keys an extract gives": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", dataFrom: [{extract: remoteKey: "shop/config", rewrite: [{regexp: {source: "^", target: "shop_"}}]}]}
	expect: output: spec: dataFrom: [{extract: {key: "shop/config"} @exact(), rewrite: [{regexp: {source: "^", target: "shop_"}}]}]
}

"refuses a namespaced store for a ClusterExternalSecret, which only a ClusterSecretStore serves everywhere": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}], namespaces: names: ["shop"]}
	expect: error: =~"namespaces needs a ClusterSecretStore"
}

"refuses a refresh interval with CreatedOnce": test.#ComponentRender & _es & {
	parameter: {store: name: "vault", refresh: "CreatedOnce", refreshInterval: "5m", data: [{key: "k", remoteKey: "r"}]}
	expect: error: =~"refreshInterval is for Periodic"
}

"healthy once the Secret is synced, naming it": test.#ComponentStatus & _es & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: output: status: {
		binding: name: "shop-db"
		refreshTime:           "2026-12-03T10:00:00Z"
		syncedResourceVersion: "1-abc"
		conditions: [{type: "Ready", status: "True", reason: "SecretSynced", message: "secret synced"}]
	}
	expect: {
		healthy: true
		message: "Synced to Secret shop-db"
		details: {secret: "shop-db", refreshed: "2026-12-03T10:00:00Z"}
	}
}

"not healthy when the sync fails, with ESO's message": test.#ComponentStatus & _es & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "SecretSyncedError", message: "could not get secret data from provider"}]
	expect: {healthy: false, message: "SecretSyncedError: could not get secret data from provider"}
}

"not healthy once its Secret was deleted": test.#ComponentStatus & _es & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "SecretDeleted", message: "secret deleted"}]
	expect: {healthy: false, message: "SecretDeleted: secret deleted"}
}

"waiting before ESO has synced": test.#ComponentStatus & _es & {
	parameter: {store: name: "vault", data: [{key: "k", remoteKey: "r"}]}
	observed: output: {}
	expect: {healthy: false, message: "Waiting for External Secrets to sync"}
}

"a ClusterExternalSecret is healthy when every namespace has its Secret": test.#ComponentStatus & _es & {
	parameter: {store: {name: "platform", kind: "ClusterSecretStore"}, data: [{key: "k", remoteKey: "r"}], namespaces: names: ["shop", "billing"]}
	observed: output: {
		kind: "ClusterExternalSecret"
		status: {
			provisionedNamespaces: ["shop", "billing"]
			conditions: [{type: "Ready", status: "True"}]
		}
	}
	expect: {healthy: true, message: "Synced to 2 namespaces", details: provisioned: "shop, billing"}
}

"a ClusterExternalSecret names the namespaces that failed": test.#ComponentStatus & _es & {
	parameter: {store: {name: "platform", kind: "ClusterSecretStore"}, data: [{key: "k", remoteKey: "r"}], namespaces: names: ["shop", "billing"]}
	observed: output: {
		kind: "ClusterExternalSecret"
		status: {
			provisionedNamespaces: ["shop"]
			failedNamespaces: [{namespace: "billing", reason: "external secret is not ready"}]
			conditions: [{type: "Ready", status: "False", message: "one or more namespaces failed"}]
		}
	}
	expect: {healthy: false, message: "Failed in billing: external secret is not ready", details: {provisioned: "shop", failed: "billing"}}
}
