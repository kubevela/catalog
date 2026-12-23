// Lets a kagent Agent's runtime reach outside origins (api.kagent.dev/v1alpha3
// EgressPolicy, checked against the kagent 1.1.0 CRD). Writes an EgressPolicy named
// <component>-egress and adds it to the Agent's egressPolicyRefs. A credential is
// injected at egress from a Secret; the agent never sees it. Uses the destinations'
// rules, so it needs kagent 1.1 or later; the authentication field it replaces is
// deprecated there.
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
		for d in parameter.destinations if d.secret != _|_ && d.origin =~ #"\*"# {_fail["a wildcard origin cannot take a secret"]},
		for d in parameter.destinations if d.header != _|_ if d.header =~ "(?i)^(host|connection|content-length|transfer-encoding|te|trailer|upgrade|keep-alive|proxy-authorization|proxy-authenticate|cookie)$" {_fail["header \(d.header) cannot carry an egress credential"]},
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
				rules: [{
					header: *d.header | "Authorization"
					if d.prefix != _|_ {prefix: d.prefix}
					secretKeyRef: d.secret
				}]
			}
		}]
	}

	patch: spec: {
		// +patchKey=name
		egressPolicyRefs: [{name: _name}]
	}

	parameter: close({
		destinations: [...close({
			// +usage=Scheme, lower-case DNS host and optional port, with no path, query or fragment, for example https://api.github.com. A leading *. matches one label.
			origin: string & =~#"^https?://(\*\.([a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?\.)+|([a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?\.)*)[a-z]([-a-z0-9]{0,61}[a-z0-9])?(:([1-9][0-9]{0,3}|[1-5][0-9]{4}|6[0-4][0-9]{3}|65[0-4][0-9]{2}|655[0-2][0-9]|6553[0-5]))?$"# & =~"^.{1,270}$"
			// +usage=Header the credential goes in. Defaults to Authorization when secret is set.
			header?: string & =~"^[!#$%&'*+.^_|~0-9A-Za-z-]+$" & =~"^.{1,256}$"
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
