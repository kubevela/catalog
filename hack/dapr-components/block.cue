import (
	"list"
	"strings"
)

@NAME@: {
	type:        "component"
	alias:       "@ALIAS@"
	description: "@DESCRIPTION@"
	attributes: {
		workload: {
			definition: {
				apiVersion: "dapr.io/v1alpha1"
				kind:       "Component"
			}
			type: "components.dapr.io"
		}
		status: {
			// A Component carries no status: Dapr reports one it can't load in the sidecars that use it.
			healthPolicy: "isHealth: context.output != _|_"
			customStatus: #"""
				import "strings"

				_s: *context.output.spec | {}
				_scopes: *context.output.scopes | []
				_what: "\(*_s.type | "") \(*_s.version | "")"
				message: [
					if len(_scopes) > 0 {"\(_what), for \(strings.Join(_scopes, ", ")). Sidecars load it when they start"},
					"\(_what), for every app in the namespace. Sidecars load it when they start",
				][0]
				"""#
			details: #"""
				import "strings"

				$s: *context.output.spec | {}
				type:    *$s.type | ""
				version: *$s.version | ""
				if context.output.scopes != _|_ {
					scopes: strings.Join(context.output.scopes, ",")
				}
				if context.output.auth != _|_ {
					secretStore: context.output.auth.secretStore
				}
				"""#
		}
	}
}

template: {
	_values: *parameter.metadata | {}
	_refs: *parameter.secretRefs | {}

	output: {
		apiVersion: "dapr.io/v1alpha1"
		kind:       "Component"
		metadata: name: context.name
		spec: {
			type:    "@PREFIX@.\(parameter.type)"
			version: parameter._version
			metadata: list.Concat([
				[for k in list.SortStrings([for n, _ in _values {n}])
					let V = _values[k] {
						name: k
						if (V & {...}) != _|_ {secretKeyRef: {name: V.name, key: V.key}}
						if (V & {...}) == _|_ {value: "\(V)"}
					}],
				[for k in list.SortStrings([for n, _ in _refs {n}]) {
					name: k
					secretKeyRef: {name: _refs[k].name, key: _refs[k].key}
				}],
			])
			if parameter.initTimeout != _|_ {initTimeout: parameter.initTimeout}
			if parameter.ignoreErrors {ignoreErrors: true}
		}
		if parameter.secretStore != _|_ {auth: secretStore: parameter.secretStore}
		if parameter.scopes != _|_ {scopes: parameter.scopes}
	}

	_twice: [for k, _ in _refs if _values[k] != _|_ {k}]
	errs: [
		if parameter.version != _|_ if !list.Contains(_versions[parameter.type], parameter.version) {
			"@PREFIX@.\(parameter.type) has no version \(parameter.version): it has \(strings.Join(_versions[parameter.type], ", "))"
		},
		if len(_twice) > 0 {
			"\(strings.Join(_twice, ", ")) is given in both metadata and secretRefs: give it once"
		},
	]

	// #SecretRef names a secret by reference: a Kubernetes Secret in the Component's namespace, or a secret in the
	// secret store secretStore names. Its value never passes through the Application.
	#SecretRef: {
		// +usage=The Secret's name, or the secret's name in the secret store
		// +ui:label=Secret
		name: =~"^[a-zA-Z0-9]([-._a-zA-Z0-9/]*[a-zA-Z0-9])?$"
		// +usage=The key within it
		// +ui:label=Key
		key: string & !=""
	}

	parameter: {
		// @PARAMETERS@
		// +usage=Metadata read from a secret rather than written in: each a Secret's name and key, or a secret store's with secretStore. Any field may come from one, beside the sensitive fields metadata already takes this way
		// +ui:advanced
		// +ui:label=Secret References
		secretRefs?: [string]: #SecretRef
		// +usage=The secret store that secret references name secrets in, a secret store Component in the namespace. Default: the namespace's Kubernetes Secrets
		// +ui:advanced
		// +ui:label=Secret Store
		// +ui:placeholder=vault
		secretStore?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=App ids that may load the component. Default: every app in the namespace
		// +ui:label=Scopes
		scopes?: [...=~"^[a-zA-Z0-9]([-._a-zA-Z0-9]*[a-zA-Z0-9])?$"]
		// +usage=How long a sidecar waits for the component to initialise before giving up, as a duration such as 30s. Default: Dapr's, 5s
		// +ui:advanced
		// +ui:label=Init Timeout
		// +ui:type=Duration
		initTimeout?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
		// +usage=Let a sidecar start even if the component fails to load
		// +ui:advanced
		// +ui:label=Ignore Errors
		ignoreErrors: *false | bool
	}

	// @VERSIONS@
}
