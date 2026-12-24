"push-secret": {
	type:        "component"
	alias:       "Push Secret"
	description: "Pushes a Kubernetes Secret, or what a generator makes, out to one or more stores: a PushSecret. For a password the cluster generates that another system must read, or a certificate other clusters fetch."
	attributes: {
		workload: definition: {apiVersion: "external-secrets.io/v1alpha1", kind: "PushSecret"}
		workload: type: "pushsecrets.external-secrets.io"
		status: {
			healthPolicy: #"""
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				isHealth: len([for c in _ready if c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				import "strings"
				_ready: [for c in *context.output.status.conditions | [] if c.type == "Ready" {c}]
				message: [
					for c in _ready if c.status == "True" {"Pushed to \(strings.Join([for s in context.output.spec.secretStoreRefs {*s.name | "selected stores"}], ", "))"},
					for c in _ready if c.message != _|_ if c.message != "" {"\(*c.reason | "NotReady"): \(c.message)"},
					"Waiting for External Secrets to push",
				][0]
				"""#
			details: #"""
				stores: "\(len(context.output.spec.secretStoreRefs))"
				if context.output.spec.selector.secret.name != _|_ {secret: context.output.spec.selector.secret.name}
				if context.output.spec.selector.generatorRef.name != _|_ {generator: context.output.spec.selector.generatorRef.name}
				"""#
		}
	}
}

template: {
	errs: [
		if len([for k in ["secret", "generator"] if parameter[k] != _|_ {k}]) != 1 {
			"push-secret pushes exactly one of secret or generator"
		},
		if len(parameter.stores) == 0 {"stores needs at least one store to push to"},
	]

	output: {
		apiVersion: "external-secrets.io/v1alpha1"
		kind:       "PushSecret"
		metadata: name: context.name
		spec: {
			secretStoreRefs: [for s in parameter.stores {name: s.name, kind: s.kind}]
			selector: {
				if parameter.secret != _|_ {secret: name: parameter.secret}
				if parameter.generator != _|_ {
					generatorRef: {apiVersion: "generators.external-secrets.io/v1alpha1", kind: parameter.generator.kind, name: parameter.generator.name}
				}
			}
			data: [for d in parameter.data {
				match: {
					if d.key != _|_ {secretKey: d.key}
					remoteRef: {
						remoteKey: d.remoteKey
						if d.property != _|_ {property: d.property}
					}
				}
			}]
			updatePolicy:    parameter.updatePolicy
			deletionPolicy:  parameter.deletionPolicy
			refreshInterval: parameter.refreshInterval
		}
	}

	parameter: {
		// +usage=The stores to push to
		// +ui:label=Stores
		// +ui:rowKey=name
		// +ui:itemLabel=name
		stores: [...{
			// +usage=The store's name: the store component's
			// +ui:label=Name
			// +ui:type=ComponentSelect
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
			// +usage=SecretStore or ClusterSecretStore
			// +ui:label=Kind
			kind: *"SecretStore" | "ClusterSecretStore"
		}]
		// +usage=The Secret to push, in the Application's namespace. Set this or generator
		// +ui:label=Secret
		// +ui:type=SecretSelect
		// +ui:showWhen=generator == null
		secret?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		// +usage=A generator whose output to push, such as a password component's Password. Set this or secret
		// +ui:label=Generator
		generator?: {
			// +usage=The generator's kind
			// +ui:label=Kind
			kind: *"Password" | "SSHKey" | "UUID" | "Fake"
			// +usage=The generator's name: a password component's own name
			// +ui:label=Name
			// +ui:type=ComponentSelect
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$"
		}
		// +usage=What to push, each a key of the Secret and where it goes
		// +ui:label=Data
		// +ui:itemLabel=remoteKey
		data: [...{
			// +usage=The key in the Secret. Leave it out to push the whole Secret as one JSON value
			// +ui:label=Key
			key?: =~"^[-._a-zA-Z0-9]+$"
			// +usage=Its name or path in the store, such as shop/db
			// +ui:label=Remote Key
			remoteKey: string & !=""
			// +usage=One field of a JSON secret in the store to write it to, where the store has fields
			// +ui:label=Property
			property?: string
		}]
		// +usage=Replace: overwrite what the store has. IfNotExists: push only where the store has nothing yet
		// +ui:label=Update Policy
		updatePolicy: *"Replace" | "IfNotExists"
		// +usage=None: leave what was pushed when the component goes. Delete: delete it from the store too
		// +ui:label=Deletion Policy
		deletionPolicy: *"None" | "Delete"
		// +usage=How often to push again, as a duration such as 1h
		// +ui:advanced
		// +ui:label=Refresh Interval
		// +ui:type=Duration
		refreshInterval: *"1h" | =~"^([0-9]+(\\.[0-9]+)?(ns|us|ms|s|m|h))+$"
	}
}
