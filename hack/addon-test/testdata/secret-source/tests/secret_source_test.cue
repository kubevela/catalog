import "vela/test"

_es: {
	secretSource: "external-secrets"
	secretStore: name: "platform"
	adminCredentials: key: "widget/admin"
}

"config renders no ExternalSecret and needs no external-secrets addon": test.#AddonRender & {
	addon: ".."
	expect: {
		components: {
			widget: {
				dependsOn?: _|_
				properties: objects: [{data: {adminUsername: "admin", existingSecret?: _|_}}]
			}
			"widget-admin-secret-source"?: _|_
		}
		plan: {
			scenarios: "external-secrets": false
			dependencies?: _|_
		}
	}
}

"external-secrets keeps the chart's Secret from the store, before the chart": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: {
		components: {
			widget: {
				dependsOn: ["widget-admin-secret-source"] @exact()
				properties: objects: [{data: existingSecret: "widget-admin"}]
			}
			"widget-admin-secret-source": {
				type: "k8s-objects"
				properties: objects: [{
					apiVersion: "external-secrets.io/v1"
					kind:       "ExternalSecret"
					metadata: {name: "widget-admin", namespace: "widget-system"}
					spec: {
						secretStoreRef: {name: "platform", kind: "ClusterSecretStore"} @exact()
						refreshInterval: "1h"
						target: {
							name:           "widget-admin"
							creationPolicy: "Owner"
							template: {type: "Opaque", metadata: labels: {"app.kubernetes.io/part-of": "widget"} @exact()}
						}
						data: [
							{secretKey: "username", remoteRef: {key: "widget/admin", property: "username"} @exact()},
							{secretKey: "password", remoteRef: {key: "widget/admin", property: "password"} @exact()},
						] @exact()
					}
				}] @exact()
			}
		}
		plan: {
			scenarios: "external-secrets": true
			dependencies: [{name: "external-secrets", version: ">=1.0.0"}] @contains()
		}
	}
}

"a SecretStore in the namespace, read every 15 minutes, with properties of its own": test.#AddonRender & {
	addon: ".."
	parameter: _es & {
		secretStore: {kind: "SecretStore", refreshInterval: "15m"}
		adminCredentials: {usernameProperty: "user", passwordProperty: "pass"}
	}
	expect: components: "widget-admin-secret-source": properties: objects: [{spec: {
		secretStoreRef: {name: "platform", kind: "SecretStore"}
		refreshInterval: "15m"
		data: [{remoteRef: property: "user"}, {remoteRef: property: "pass"}]
	}}]
}

"refuses external-secrets without a store": test.#AddonRender & {
	addon: ".."
	parameter: {secretSource: "external-secrets", adminCredentials: key: "widget/admin"}
	expect: error: =~"secretStore"
}

"refuses a refresh interval that isn't a duration": test.#AddonRender & {
	addon: ".."
	parameter: _es & {secretStore: refreshInterval: "hourly"}
	expect: error: =~"refreshInterval"
}

"a copy names the addon's own Application in its restart hint": test.#AddonRender & {
	addon: ".."
	expect: application: spec: components: [{
		name: "widget-admin-copy-674fb8187e"
		properties: cmd: [_, _, =~"run vela workflow restart addon-widget -n vela-system"]
	}, {
		name: =~"^widget-agent-admin-copy-[0-9a-f]{10}$"
		properties: cmd: [_, _, =~"run vela workflow restart addon-widget -n vela-system"]
	}] @contains()
}

"a copy that names neither #app nor #chartRole renders as it always has": test.#AddonRender & {
	addon: ".."
	expect: components: {
		// The name hashes the Job's whole spec, its script included.
		"widget-admin-copy-674fb8187e": {
			dependsOn: ["widget-admin-copy-access"] @exact()
			properties: env: [
				{name: "HOME", value: "/tmp"},
				{name: "SECRET", value: "widget-admin"},
				{name: "NAMESPACE", value: "widget-system"},
				{name: "ROLE", value: "widget-admin-copy"},
				{name: "KEYS", value: "username password"},
			] @exact()
		}
		"widget-admin-copy-access": properties: objects: [
			{kind: "ServiceAccount", metadata: {name: "widget-admin-copy", namespace: "vela-system"}},
			{kind: "Role", metadata: {name: "widget-admin-copy", namespace: "vela-system"}},
			{kind: "RoleBinding", metadata: {name: "widget-admin-copy", namespace: "vela-system"}, roleRef: name: "widget-admin-copy"},
		] @exact()
		"widget-copy-roles": properties: objects: [
			{
				kind: "Role"
				metadata: {name: "widget-admin-copy", namespace: "widget-system"} @exact()
				rules: [
					{resourceNames: ["widget-admin"], verbs: ["get", "update", "patch"]},
					{verbs: ["create"]},
					{resources: ["roles"], resourceNames: ["widget-admin-copy"], verbs: ["get"]},
				] @exact()
			},
			{kind: "RoleBinding", metadata: name: "widget-admin-copy", roleRef: name: "widget-admin-copy", subjects: [{name: "widget-admin-copy", namespace: "vela-system"}]},
			_,
			_,
		] @exact()
	}
}

"a copy in vela-system names the chart's Role apart from its access Role, and owns the Secret by it": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"widget-agent-admin-copy-access": properties: objects: [
			{kind: "ServiceAccount", metadata: {name: "widget-agent-admin-copy", namespace: "vela-system"}},
			{kind: "Role", metadata: {name: "widget-agent-admin-copy", namespace: "vela-system"}},
			{kind: "RoleBinding", metadata: {name: "widget-agent-admin-copy", namespace: "vela-system"}, roleRef: name: "widget-agent-admin-copy"},
		] @exact()
		"widget-copy-roles": properties: objects: [_, _, {
			kind: "Role"
			metadata: {name: "widget-agent-admin-copy-chart", namespace: "vela-system"} @exact()
			rules: [
				{resourceNames: ["widget-agent"], verbs: ["get", "update", "patch"]},
				{verbs: ["create"]},
				{resources: ["roles"], resourceNames: ["widget-agent-admin-copy-chart"], verbs: ["get"]},
			] @exact()
		}, {
			kind: "RoleBinding"
			metadata: {name: "widget-agent-admin-copy-chart", namespace: "vela-system"} @exact()
			roleRef: name: "widget-agent-admin-copy-chart"
			subjects: [{kind: "ServiceAccount", name: "widget-agent-admin-copy", namespace: "vela-system"}] @exact()
		}] @exact()
	}
	expect: application: spec: components: [{
		name: =~"^widget-agent-admin-copy-[0-9a-f]{10}$"
		dependsOn: ["widget-agent-admin-copy-access"] @exact()
		properties: env: [_, _, {name: "NAMESPACE", value: "vela-system"}, {name: "ROLE", value: "widget-agent-admin-copy-chart"}, _] @exact()
		traits: [{type: "service-account", properties: name: "widget-agent-admin-copy"}, _]
	}] @contains()
}

"external-secrets makes no copy": test.#AddonRender & {
	addon: ".."
	parameter: _es
	expect: components: {
		"widget-admin-copy-access"?:     _|_
		"widget-agent-admin-copy-access"?: _|_
		"widget-copy-roles"?:            _|_
	}
}

"a kept copy has no owner, so it outlives the addon, and carries the keep label": test.#AddonRender & {
	addon: ".."
	parameter: keepAdmin: true
	expect: application: spec: components: [{
		name: =~"^widget-admin-copy-[0-9a-f]{10}$" & !="widget-admin-copy-674fb8187e"
		properties: {
			cmd: [_, _, =~#"\{"addons\.oam\.dev/copied-from":"%s","addons\.oam\.dev/keep":"true"\}\},"data":%s\}' \\\n\t\t"\$1" "\$NAMESPACE" "\$2" "\$3" \|"#]
			cmd: [_, _, !~"ownerReferences"]
			env: [_, _, _, _, {name: "KEYS", value: "username password"}] @exact()
		}
	}] @contains()
}

"an unkept copy is owned by the chart's Role": test.#AddonRender & {
	addon: ".."
	expect: components: "widget-admin-copy-674fb8187e": properties: cmd: [_, _, =~#""ownerReferences":\[\{"apiVersion":"rbac\.authorization\.k8s\.io/v1","kind":"Role","name":"%s","uid":"%s"\}\]"#]
}

"a kept Secret, once copied or generated, is never written again, and the Job says how to back it up": test.#AddonRender & {
	addon: ".."
	parameter: keepAdmin: true
	expect: application: spec: components: [{
		name: =~"^widget-admin-copy-[0-9a-f]{10}$"
		properties: cmd: [_, _, =~#"\n\tnone\) ;;\n\tvela-system \| generated\)\n\t\techo "\$NAMESPACE/\$SECRET is kept, so it is never replaced\. Back it up as \$SECRET in vela-system, with the same data: it is copied back only if this one is lost"\n\t\texit 0\n"#]
		properties: cmd: [_, _, !~"make \\$SECRET in vela-system and run vela workflow restart"]
	}] @contains()
}
