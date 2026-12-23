// Registers a component's own Service as a kagent RemoteMCPServer
// (api.kagent.dev/v1alpha3, checked against the kagent 1.1.0 CRD), so an MCP server
// deployed with KubeVela becomes a tool server for agents. The URL is the component's
// Service, which webservice names after the component.
"kagent-mcp-endpoint": {
	type:        "trait"
	description: "Registers the component's Service as a kagent RemoteMCPServer, so agents can call its MCP tools."
	labels: "definition.oam.dev/provides": "mcp-endpoint"
	attributes: {
		podDisruptive:      false
		// The URL is the Service webservice creates, named after the component. KubeVela's
		// admission webhook matches the workload, not the component type, so this names
		// webservice's workload; a "webservice" entry makes the webhook refuse every use.
		appliesToWorkloads: ["deployments.apps"]
		// Healthy once kagent accepted the server, which includes listing its tools.
		status: healthPolicy: #"""
			_server: *context.outputs."mcp-endpoint" | {}
			_conditions: *_server.status.conditions | []
			_status: *[for c in _conditions if c.type == "Accepted" {c.status}][0] | "Unknown"
			_observed: *_server.status.observedGeneration | -1
			_generation: *_server.metadata.generation | 0
			isHealth: _status == "True" && _observed == _generation
			"""#
	}
}

template: {
	_fail: {}
	_checks: [
		if parameter.allowedNamespaces != _|_ if (parameter.allowedNamespaces.from == "Selector") != (parameter.allowedNamespaces.selector != _|_) {_fail["allowedNamespaces takes a selector exactly when from is Selector"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(In|NotIn)$" && len(*e.values | []) == 0 {_fail["selector operator \(e.operator) needs values"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(Exists|DoesNotExist)$" && len(*e.values | []) > 0 {_fail["selector operator \(e.operator) takes no values"]},
	]

	outputs: "mcp-endpoint": {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "RemoteMCPServer"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			url:         "http://\(context.name).\(context.namespace).svc:\(parameter.port)\(parameter.path)"
			description: parameter.description
			protocol:    parameter.protocol
			timeout:     parameter.timeout
			if parameter.allowedNamespaces != _|_ {allowedNamespaces: parameter.allowedNamespaces}
		}
	}

	// The Kubernetes label selector the CRD's allowedNamespaces.selector takes.
	#LabelSelector: close({
		matchLabels?: [string]: string
		matchExpressions?: [...close({
			key:      string & !=""
			operator: "In" | "NotIn" | "Exists" | "DoesNotExist"
			// +usage=Required for In and NotIn; left out for Exists and DoesNotExist.
			values?: [...string]
		})]
	})

	parameter: close({
		// +usage=Service port the MCP server listens on.
		port: int & >0 & <65536
		// +usage=Path of the MCP endpoint.
		path: *"/mcp" | (string & =~"^/")
		// +usage=What the server's tools are for. kagent requires it.
		description: string & !=""
		// +usage=MCP transport.
		protocol: *"STREAMABLE_HTTP" | "SSE"
		// +usage=How long a tool call may take, as a duration.
		timeout: *"30s" | (string & =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$")
		// +usage=Namespaces whose Agents may use this server: Same (default), All, or Selector with a selector.
		allowedNamespaces?: close({
			from:      "All" | "Same" | "Selector"
			selector?: #LabelSelector
		})
	})
}
