// A kagent RemoteMCPServer (api.kagent.dev/v1alpha3, checked against the kagent 1.0.1
// CRD): an MCP server reachable by URL, whose tools Agents can call. An Agent in another
// namespace can use it only when allowedNamespaces admits that namespace.
"kagent-mcp-server": {
	type:        "component"
	description: "A kagent RemoteMCPServer: an MCP server reachable by URL, whose tools agents can call."
	labels: "definition.oam.dev/provides": "mcp-server"
	attributes: {
		workload: type: "autodetects.core.oam.dev"
		// Healthy once kagent accepted the server, which includes listing its tools.
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				_status: *[for c in _conditions if c.type == "Accepted" {c.status}][0] | "Unknown"
				_message: *[for c in _conditions if c.type == "Accepted" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				isHealth: _status == "True" && _observed == _generation
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_status: *[for c in _conditions if c.type == "Accepted" {c.status}][0] | "Unknown"
				_message: *[for c in _conditions if c.type == "Accepted" && c.message != _|_ {c.message}][0] | ""
				_observed: *context.output.status.observedGeneration | -1
				_generation: *context.output.metadata.generation | 0
				_tools: len(*context.output.status.discoveredTools | [])
				if _message == "" {message: "Accepted=\(_status) tools=\(_tools)"}
				if _message != "" {message: "Accepted=\(_status) tools=\(_tools) \(_message)"}
				"""#
		}
	}
}

template: {
	_fail:        {}
	_passthrough: *parameter.tokenPassthrough | false
	_headers:     *parameter.headersFrom | []
	_checks: [
		if parameter.tls != _|_ if parameter.url =~ "^http://" {_fail["tls cannot be set for an http:// url"]},
		// The CRD counts tokenPassthrough when it is set, whatever its value.
		if parameter.tokenPassthrough != _|_ && parameter.actorJwt != _|_ {_fail["tokenPassthrough and actorJwt are alternatives; set one"]},
		if len(_headers) > 64 {_fail["at most 64 headersFrom entries"]},
		if _passthrough || parameter.actorJwt != _|_ for hdr in _headers if hdr.name =~ "(?i)^authorization$" {_fail["an Authorization header cannot be combined with tokenPassthrough or actorJwt"]},
		for hdr in _headers if len([for f in ["value", "secret", "configMap"] if hdr[f] != _|_ {f}]) != 1 {_fail["a header takes exactly one of value, secret and configMap"]},
		for hdr in _headers if hdr.secret != _|_ && hdr.name !~ "^[!#$%&'*+.^_`|~0-9A-Za-z-]+$" {_fail["a Secret-backed header needs a valid HTTP header name"]},
		for hdr in _headers if hdr.secret != _|_ && hdr.name =~ "(?i)^(host|connection|content-length|transfer-encoding|te|trailer|upgrade|keep-alive|proxy-authorization|proxy-authenticate|cookie)$" {_fail["header \(hdr.name) cannot carry a Secret value"]},
		if parameter.allowedNamespaces != _|_ if (parameter.allowedNamespaces.from == "Selector") != (parameter.allowedNamespaces.selector != _|_) {_fail["allowedNamespaces takes a selector exactly when from is Selector"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(In|NotIn)$" && len(*e.values | []) == 0 {_fail["selector operator \(e.operator) needs values"]},
		if parameter.allowedNamespaces != _|_ if parameter.allowedNamespaces.selector != _|_ if parameter.allowedNamespaces.selector.matchExpressions != _|_ for e in parameter.allowedNamespaces.selector.matchExpressions if e.operator =~ "^(Exists|DoesNotExist)$" && len(*e.values | []) > 0 {_fail["selector operator \(e.operator) takes no values"]},
	]

	output: {
		apiVersion: "api.kagent.dev/v1alpha3"
		kind:       "RemoteMCPServer"
		metadata: {
			name: context.name
			if len(_checks) > 0 {annotations: _checks[0]}
		}
		spec: {
			url:         parameter.url
			description: parameter.description
			protocol:    parameter.protocol
			timeout:     parameter.timeout
			if parameter.sseReadTimeout != _|_ {sseReadTimeout: parameter.sseReadTimeout}
			if parameter.terminateOnClose != _|_ {terminateOnClose: parameter.terminateOnClose}
			if parameter.tokenPassthrough != _|_ {tokenPassthrough: parameter.tokenPassthrough}
			if parameter.actorJwt != _|_ {actorJwt: parameter.actorJwt}
			if parameter.tls != _|_ {tls: parameter.tls}
			if parameter.allowedNamespaces != _|_ {allowedNamespaces: parameter.allowedNamespaces}
			if parameter.headersFrom != _|_ {
				headersFrom: [for hdr in parameter.headersFrom {
					name: hdr.name
					if hdr.value != _|_ {value: hdr.value}
					if hdr.secret != _|_ {valueFrom: {type: "Secret", name: hdr.secret.name, key: hdr.secret.key}}
					if hdr.configMap != _|_ {valueFrom: {type: "ConfigMap", name: hdr.configMap.name, key: hdr.configMap.key}}
				}]
			}
		}
	}

	#Key: close({
		name: string & !=""
		key:  string & !=""
	})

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
		// +usage=URL of the MCP endpoint. A scheme-less URL is treated as https.
		url: string & !=""
		// +usage=What the server's tools are for. kagent requires it.
		description: string & !=""
		// +usage=MCP transport.
		protocol: *"STREAMABLE_HTTP" | "SSE"
		// +usage=How long a tool call may take, as a duration.
		timeout: *"30s" | (string & =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$")
		// +usage=How long to wait for an SSE event, as a duration.
		sseReadTimeout?: string & =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$"
		// +usage=Close the MCP session when the agent's call ends.
		terminateOnClose?: bool
		// +usage=Forward the caller's token to the server. The server has to verify it; kagent does not.
		tokenPassthrough?: bool
		// +usage=Send a kagent-issued JWT for the acting user.
		actorJwt?: close({
			audiences:          [...(string & !="")] & [_, ...]
			expirationSeconds?: int & >0
		})
		// +usage=HTTP headers sent with every call, each a value, or a key of a Secret or ConfigMap in this namespace.
		headersFrom?: [...close({
			name:       string & !=""
			value?:     string
			secret?:    #Key
			configMap?: #Key
		})]
		tls?: close({
			// +usage=Skip TLS verification of the server. For tests only.
			disableVerify: bool
		})
		// +usage=Namespaces whose Agents may use this server: Same (default), All, or Selector with a selector.
		allowedNamespaces?: close({
			from:      "All" | "Same" | "Selector"
			selector?: #LabelSelector
		})
	})
}
