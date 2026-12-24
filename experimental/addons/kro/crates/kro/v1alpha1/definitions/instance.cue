instance: {
	type:        "component"
	description: "An instance of a kind a kro ResourceGraphDefinition made, with its spec, for kro to create and manage the RGD's resources for."
	attributes: {
		// The kind is any an RGD made, known only from the parameters.
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_state: *context.output.status.state | ""
				isHealth: _state == "ACTIVE" && len([for c in _conditions if c.type == "Ready" && c.status != "True" {c}]) == 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_state: *context.output.status.state | ""
				_notReady: [for c in _conditions if c.type == "Ready" && c.status != "True" {c}]
				_down: [for c in _notReady {c}, for c in _conditions if c.type != "Ready" && c.status != "True" {c}]
				message: [
					if _state == "ACTIVE" && len(_notReady) == 0 {"Active"},
					for c in _down if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down if c.reason != _|_ {"\(c.type): \(c.reason)"},
					if _state != "" {_state},
					"Waiting for kro",
				][0]
				"""#
			details: #"""
				if context.output.status.state != _|_ {state: context.output.status.state}
				if context.output.metadata.labels != _|_ if context.output.metadata.labels["kro.run/resource-graph-definition-name"] != _|_ {
					graph: context.output.metadata.labels["kro.run/resource-graph-definition-name"]
				}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: parameter.apiVersion
		kind:       parameter.kind
		metadata: name: context.name
		if parameter.spec != _|_ {spec: parameter.spec}
	}

	parameter: {
		// +usage=API version of the kind, as the RGD's schema gives it: its group, then its version, such as kro.run/v1alpha1
		// +ui:label=API Version
		// +ui:placeholder=kro.run/v1alpha1
		apiVersion: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/v[0-9]+(alpha[0-9]+|beta[0-9]+)?$"
		// +usage=The kind the RGD made, such as WebApp
		// +ui:label=Kind
		// +ui:placeholder=WebApp
		kind: =~"^[A-Z][a-zA-Z0-9]{0,62}$"
		// +usage=The instance's spec, in the shape the RGD's schema gives it
		// +ui:type=YAML
		// +ui:label=Spec
		spec?: {...}
	}
}
