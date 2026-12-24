"agent-profile": {
	type:        "component"
	description: "A DatadogAgentProfile: different agent settings for the nodes it matches, such as more resources or a GPU feature on one node pool. Lives in the DatadogAgent's namespace, datadog."
	attributes: {
		workload: {
			definition: {
				apiVersion: "datadoghq.com/v1alpha1"
				kind:       "DatadogAgentProfile"
			}
			type: "datadogagentprofiles.datadoghq.com"
		}
		status: {
			healthPolicy: #"""
				_s: *context.output.status | {}
				isHealth: (*_s.valid | "") == "True" && (*_s.applied | "") == "True"
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_conditions: *_s.conditions | []
				// An ...Error condition reports a problem when True; every other condition when not True.
				_down: [for c in _conditions if (c.type =~ "Error$" && c.status == "True") || (c.type !~ "Error$" && c.status != "True") {c}]
				_valid: *_s.valid | ""
				_applied: *_s.applied | ""
				message: [
					for c in _down if c.message != "" {"\(c.type): \(c.message)"},
					for c in _down {"\(c.type): \(c.reason)"},
					if _valid == "True" && _applied == "True" {"Applied"},
					if _valid == "True" {"Valid, not applied to a node yet"},
					"Waiting for the Datadog Operator: its profile controller is on with the addon's apiResources.agentProfiles",
				][0]
				"""#
			details: #"""
				if context.output.status.createStrategy.status != _|_ {createStrategy: context.output.status.createStrategy.status}
				if context.output.status.createStrategy.nodesLabeled != _|_ {nodesLabeled: "\(context.output.status.createStrategy.nodesLabeled)"}
				if context.output.status.createStrategy.podsReady != _|_ {podsReady: "\(context.output.status.createStrategy.podsReady)"}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "datadoghq.com/v1alpha1"
		kind:       "DatadogAgentProfile"
		metadata: name: context.name
		spec: {
			profileAffinity: profileNodeAffinity: parameter.nodes
			if parameter.config != _|_ {config: parameter.config}
		}
	}

	parameter: {
		// +usage=Node label rules a node must meet, all of them, for the profile to apply to it
		// +ui:label=Nodes
		// +ui:itemLabel=key
		nodes: [#Rule, ...#Rule]
		// +usage=The agent settings for those nodes, as the DatadogAgent's spec takes them: features, and override.nodeAgent, such as its containers' resources
		// +ui:type=YAML
		// +ui:label=Config
		config?: {...}
	}

	#Rule: {
		// +usage=Node label
		// +ui:label=Key
		key: string
		// +usage=How the label is matched
		// +ui:label=Operator
		operator: "In" | "NotIn" | "Exists" | "DoesNotExist" | "Gt" | "Lt"
		// +usage=Values for In and NotIn, or one number for Gt and Lt
		// +ui:label=Values
		values?: [...string]
	}
}
