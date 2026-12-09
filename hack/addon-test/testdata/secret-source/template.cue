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
	}, for c in _secretSource.components {c}]
}
