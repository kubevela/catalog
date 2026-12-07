// Lets a kagent Agent's runtime reach outside origins (api.kagent.dev/v1alpha3
// EgressPolicy, checked against the kagent 1.0.1 CRD). Writes an EgressPolicy named
// <component>-egress and adds it to the Agent's egressPolicyRefs. A credential is
// injected at egress from a Secret; the agent never sees it.
"kagent-egress": {
	type:        "trait"
	description: "Lets a kagent agent reach the given origins, optionally with a header whose value Substrate injects from a Secret."
	labels: "definition.oam.dev/provides": "egress"
	attributes: {
		podDisruptive:      false
		appliesToWorkloads: ["agents.api.kagent.dev"]
	}
}

template: {
	_name: "\(context.name)-egress"
	_fail: {}
	_checks: [
		for d in parameter.destinations if d.secret == _|_ && (d.header != _|_ || d.prefix != _|_) {_fail["header and prefix need a secret"]},
	]

	outputs: "egress": {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "EgressPolicy"
		metadata: {
			name: _name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: destinations: [for d in parameter.destinations {
			origin: d.origin
			if d.secret != _|_ {
				authentication: {
					header: *d.header | "Authorization"
					if d.prefix != _|_ {prefix: d.prefix}
					secretKeyRef: d.secret
				}
			}
		}]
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
		})] & [_, ...]
	})
}
