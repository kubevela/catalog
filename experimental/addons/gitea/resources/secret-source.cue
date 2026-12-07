package main

// The shared secret source: each Secret an addon reads, kept by an ExternalSecret from the store in
// parameter.secretStore when parameter.secretSource is external-secrets. Synced from hack/addon-secret-source/, do not
// edit.
//
// An addon sets secrets, under if parameter.secretSource == "external-secrets", one entry per Secret its chart is
// pointed at, each key of the Secret mapped to a remote reference from its own parameters. It adds components to its
// Application, makes the chart's component depend on componentNames, and declares the external-secrets addon as a
// dependency in a scenario on parameter.secretSource.
_secretSource: {
	secrets: [Name=string]: {
		namespace: string
		// data maps each key of the Secret to where its value lives in the store.
		data: [string]: #RemoteRef
		type: *"Opaque" | string
		labels?: [string]: string
	}

	// #RemoteRef is where one value lives: the store's key, and the property within it for a structured secret.
	#RemoteRef: {
		key:       =~"."
		property?: =~"."
		version?:  =~"."
	}

	_on: parameter.secretSource == "external-secrets"
	componentNames: [if _on for n, _ in secrets {"\(n)-secret-source"}]
	components: [if _on for n, s in secrets {
		name: "\(n)-secret-source"
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "external-secrets.io/v1"
			kind:       "ExternalSecret"
			metadata: {name: n, namespace: s.namespace}
			spec: {
				secretStoreRef: {name: parameter.secretStore.name, kind: parameter.secretStore.kind}
				refreshInterval: parameter.secretStore.refreshInterval
				target: {
					name: n
					// The Secret goes with the addon: disabling it deletes both.
					creationPolicy: "Owner"
					template: {
						type: s.type
						if s.labels != _|_ {metadata: labels: s.labels}
					}
				}
				data: [for k, r in s.data {secretKey: k, remoteRef: r}]
			}
		}]
	}]
}
