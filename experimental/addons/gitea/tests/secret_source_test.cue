import "vela/test"

_es: {
	secretSource: "external-secrets"
	secretStore: name: "platform"
	adminCredentials: key: "gitea/admin"
}

_externalDB: {
	database: "external"
	externalDatabase: {host: "postgres.db.svc:5432", user: "gitea", passwordSecret: {name: "gitea-db", key: "pw"}}
}

_adminES: {
	apiVersion: "external-secrets.io/v1"
	kind:       "ExternalSecret"
	metadata: {name: "gitea-admin", namespace: "gitea"}
	spec: {
		secretStoreRef: {name: "platform", kind: "ClusterSecretStore"} @exact()
		refreshInterval: "1h"
		target: {name: "gitea-admin", creationPolicy: "Owner", template: type: "Opaque"}
		data: [
			{secretKey: "username", remoteRef: {key: "gitea/admin", property: "username"} @exact()},
			{secretKey: "password", remoteRef: {key: "gitea/admin", property: "password"} @exact()},
		] @exact()
	}
}

"config copies the admin Config and needs no external-secrets addon": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			"gitea-admin-copy-access": type: "k8s-objects"
			"gitea-admin-secret-source"?: _|_
		}
		plan: scenarios: "external-secrets": false
	}
}

"external-secrets keeps the admin Secret from the store, in with the chart, with no copy Job": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: {
		components: {
			gitea: properties: values: {
				gitea: admin: existingSecret: "gitea-admin"
				extraDeploy: [_adminES] @exact()
			}
			"gitea-admin-copy-access"?:   _|_
			"gitea-admin-secret-source"?: _|_
		}
		application: spec: components: [{type: "task"}] @contains() @not()
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"another adminSecret names the Secret External Secrets keeps": test.#AddonRender & {
	addon: ".."
	parameter: _es & {adminSecret: "gitea-admin-2"}
	expect: components: gitea: properties: values: {
		gitea: admin: existingSecret: "gitea-admin-2"
		extraDeploy: [{metadata: name: "gitea-admin-2", spec: target: name: "gitea-admin-2"}] @exact()
	}
}

"a SecretStore, read every 15 minutes, with properties of its own": test.#AddonRender & {
	addon: ".."
	parameter: _es & {
		secretStore: {kind: "SecretStore", refreshInterval: "15m"}
		adminCredentials: {usernameProperty: "user", passwordProperty: "pass"}
	}
	expect: components: gitea: properties: values: extraDeploy: [{spec: {
		secretStoreRef: {name: "platform", kind: "SecretStore"}
		refreshInterval: "15m"
		data: [{remoteRef: property: "user"}, {remoteRef: property: "pass"}]
	}}]
}

"the database password comes from the store when its remote reference is set": test.#AddonRender & {
	addon: ".."
	parameter: _es & _externalDB & {externalDatabase: passwordRemoteRef: {key: "gitea/database", property: "password"}}
	expect: components: gitea: properties: values: extraDeploy: [_adminES, {
		metadata: {name: "gitea-db", namespace: "gitea"}
		spec: {
			target: name: "gitea-db"
			data: [{secretKey: "pw", remoteRef: {key: "gitea/database", property: "password"} @exact()}] @exact()
		}
	}] @exact()
}

"without a remote reference Gitea reads the database password Secret as it is": test.#AddonRender & {
	addon: ".."
	parameter: _es & _externalDB
	expect: components: gitea: properties: values: extraDeploy: [_adminES] @exact()
}

"flux carries the ExternalSecret in the HelmRelease's values": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "flux"}
	expect: {
		components: gitea: properties: objects: [_, {kind: "HelmRelease", spec: values: extraDeploy: [_adminES] @exact()}]
		components: "gitea-admin-copy-access"?: _|_
	}
}

"argo carries the ExternalSecret in the Application's values": test.#AddonRender & {
	addon: ".."
	parameter: _es & {installWith: "argo"}
	expect: components: gitea: properties: objects: [{
		kind: "Application"
		spec: source: helm: values: =~"kind: ExternalSecret"
	}]
}

"chartInstall false makes no ExternalSecret": test.#AddonRender & {
	addon: ".."
	parameter: _es & {chartInstall: false}
	expect: application: spec: components: [{type: "helmchart"}] @contains() @not()
}

"refuses external-secrets without the admin credentials' key": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", secretStore: name: "platform"}
	expect: error: =~"username.key"
}

"refuses external-secrets without a store": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", adminCredentials: key: "gitea/admin"}
	expect: error: =~"secretStore"
}

"refuses a database password remote reference without a key": test.#AddonRender & {
	addon: ".."
	parameter: _es & _externalDB & {externalDatabase: passwordRemoteRef: property: "password"}
	expect: error: =~"key"
}

"refuses a database password remote reference with config credentials": test.#AddonRender & {
	addon: ".."
	parameter: _externalDB & {externalDatabase: passwordRemoteRef: key: "gitea/database"}
	expect: error: =~"passwordRemoteRef is for secretSource external-secrets"
}
