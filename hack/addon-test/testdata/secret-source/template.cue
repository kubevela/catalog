package main

// A chart reading its admin's credentials from a Secret it is named, which External Secrets keeps when the secret
// source is external-secrets.
if parameter.secretSource == "external-secrets" {
	_secretSource: secrets: "widget-admin": {
		namespace: "widget-system"
		labels: "app.kubernetes.io/part-of": "widget"
		data: {
			username: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.usernameProperty}
			password: {key: parameter.adminCredentials.key, property: parameter.adminCredentials.passwordProperty}
		}
	}
}

// Two copies of credentials made in vela-system: the widget's admin, copied beside the chart, and its agent's, for a
// chart kept in vela-system itself.
_adminCopy: _secretCopy & {
	#name:      "widget"
	#namespace: "widget-system"
	#secret:    "widget-admin"
	#on:        parameter.secretSource == "config"
	#keys: ["username", "password"]
	#keep: parameter.keepAdmin
}
_agentCopy: _secretCopy & {
	#name:      "widget-agent"
	#namespace: "vela-system"
	#secret:    "widget-agent"
	#on:        parameter.secretSource == "config"
	#keys: ["token"]
	#app: "addon-widget"
	// The chart's Role sits beside the copy's access Role in vela-system, so it takes another name.
	#chartRole: "widget-agent-admin-copy-chart"
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: components: [{
		name: "widget"
		type: "k8s-objects"
		if len(_secretSource.componentNames) > 0 {dependsOn: _secretSource.componentNames}
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: "widget-values", namespace: "widget-system"}
			data: {
				adminUsername: parameter.adminUsername
				if parameter.secretSource == "external-secrets" {existingSecret: "widget-admin"}
			}
		}]
	}, for c in _secretSource.components {c},
		for c in [_adminCopy, _agentCopy] for x in c.components {x},
		if parameter.secretSource == "config" {
			name: "widget-copy-roles"
			type: "k8s-objects"
			properties: objects: [
				for o in _adminCopy.chartObjects {o & {metadata: namespace: "widget-system"}},
				for o in _agentCopy.chartObjects {o & {metadata: namespace: "vela-system"}},
			]
		},
	]
	spec: policies: [for c in [_adminCopy, _agentCopy] for p in c.policies {p}]
}
