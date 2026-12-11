// Lets a kagent Agent's runtime reach outside origins (api.kagent.dev/v1alpha3
// EgressPolicy, checked against the kagent 1.0.1 CRD). Writes an EgressPolicy named
// <component>-egress and adds it to the Agent's egressPolicyRefs. A credential is
// injected at egress from a Secret; the agent never sees it. The Secret is either one
// that already exists, or one External Secrets (external-secrets.io/v1) syncs from a
// SecretStore such as AWS Secrets Manager: the trait then writes an ExternalSecret
// <component>-egress-<index> that creates it.
"kagent-egress": {
	type:        "trait"
	description: "Lets a kagent agent reach the given origins, optionally with a header whose value Substrate injects from a Secret or from an External Secrets store such as AWS Secrets Manager."
	labels: "definition.oam.dev/provides": "egress"
	attributes: {
		podDisruptive:      false
		appliesToWorkloads: ["agents.api.kagent.dev"]
		// Healthy once every ExternalSecret it wrote has synced its Secret. With only
		// existing Secrets there is nothing to wait for.
		status: healthPolicy: #"""
			_ready: {for k, v in context.outputs if v.kind != _|_ if v.kind == "ExternalSecret" {
				(k): *[for c in v.status.conditions if c.type == "Ready" {c.status}][0] | "Unknown"
			}}
			isHealth: len([for k, s in _ready if s != "True" {k}]) == 0
			"""#
	}
}

template: {
	_name: "\(context.name)-egress"
	_fail: {}
	_checks: [
		for d in parameter.destinations if d.secret == _|_ && d.externalSecret == _|_ && (d.header != _|_ || d.prefix != _|_) {_fail["header and prefix need a secret or an externalSecret"]},
		for d in parameter.destinations if d.secret != _|_ && d.externalSecret != _|_ {_fail["set secret or externalSecret, not both"]},
	]
	// Key of the credential in a Secret that an ExternalSecret writes.
	_synced: "credential"

	outputs: "egress": {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "EgressPolicy"
		metadata: {
			name: _name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: destinations: [for i, d in parameter.destinations {
			origin: d.origin
			if d.secret != _|_ || d.externalSecret != _|_ {
				authentication: {
					header: *d.header | "Authorization"
					if d.prefix != _|_ {prefix: d.prefix}
					if d.secret != _|_ {secretKeyRef: d.secret}
					// Guarded so setting both fails with the check's message, not a conflict.
					if d.secret == _|_ {secretKeyRef: {name: "\(_name)-\(i)", key: _synced}}
				}
			}
		}]
	}

	for i, d in parameter.destinations if d.externalSecret != _|_
	let secretName = "\(_name)-\(i)" {
		outputs: "egress-secret-\(i)": {
			apiVersion: "external-secrets.io/v1"
			kind:       "ExternalSecret"
			metadata: name: secretName
			spec: {
				refreshInterval: d.externalSecret.refreshInterval
				secretStoreRef: {
					name: d.externalSecret.store.name
					kind: d.externalSecret.store.kind
				}
				target: {
					name:           secretName
					creationPolicy: "Owner"
				}
				data: [{
					secretKey: _synced
					remoteRef: {
						key: d.externalSecret.remoteKey
						if d.externalSecret.property != _|_ {property: d.externalSecret.property}
					}
				}]
			}
		}
	}

	patch: spec: {
		// +patchKey=name
		egressPolicyRefs: [{name: _name}]
	}

	parameter: close({
		destinations: [...close({
			// +usage=Scheme, host and optional port, with no path, for example https://api.github.com.
			origin: string & =~"^https?://[^/]+$"
			// +usage=Header the credential goes in. Defaults to Authorization when secret is set.
			header?: string & !=""
			// +usage=Text put before the credential, for example "Bearer ".
			prefix?: string
			// +usage=Secret in this namespace and key holding the credential.
			secret?: close({
				name: string & !=""
				key:  string & !=""
			})
			// +usage=Credential synced by External Secrets from a store such as AWS Secrets Manager, instead of secret. Needs the External Secrets operator and a SecretStore or ClusterSecretStore.
			externalSecret?: close({
				store: close({
					// +usage=Name of the SecretStore or ClusterSecretStore.
					name: string & !=""
					// +usage=SecretStore (in this namespace) or ClusterSecretStore.
					kind: *"SecretStore" | "ClusterSecretStore"
				})
				// +usage=Name or ARN of the secret in the store, for example the AWS Secrets Manager secret name.
				remoteKey: string & !=""
				// +usage=Key inside a JSON secret. Leave out when the secret is a plain string.
				property?: string & !=""
				// +usage=How often External Secrets re-reads the store.
				refreshInterval: *"1h" | string
			})
		})] & [_, ...]
	})
}
