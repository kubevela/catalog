package main

// An addon with no chart that applies its CRDs with the shared CRDs Job alone: by a script of its own, by URL, or both.
_crdJob: #CRDJob & {
	name: *"gadget" | string
	if parameter.prefix != _|_ {name: parameter.prefix}
	if parameter.byURL {
		urls: ["https://gadgets.example.com/releases/v\(parameter.version)/crds.yaml"]
	}
	if parameter.fieldManager != _|_ {fieldManager: parameter.fieldManager}
	if parameter.script {
		script: """
			curl -fsSL "https://gadgets.example.com/releases/v$VERSION/install.yaml" | yq 'select(.kind == "CustomResourceDefinition")' >/tmp/crds.yaml
			kubectl apply --server-side --field-manager="$FIELD_MANAGER" -f /tmp/crds.yaml
			"""
		env: [{name: "VERSION", value: parameter.version}]
		rules: [{apiGroups: ["gadgets.example.com"], resources: ["gadgets"], verbs: ["list"]}]
	}
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [if !parameter.none for c in _crdJob.components {c}]
		policies: [if !parameter.none for p in _crdJob.policies {p}]
	}
}
