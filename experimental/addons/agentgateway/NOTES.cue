info: """
	agentgateway is installed in the \(parameter.namespace) namespace.

	Its definitions are in the agentgateway crate. Use them as agentgateway/v1alpha1/<name>:
	gateway, mcp-route, mcp-backend, tool-access, llm-backend, usage-limit,
	prompt-guard and vela-mcp.

	If they are missing, the addon was enabled with `vela addon enable`, which does not
	install crates. Install it as a `type: addon` component instead; the README shows how.
	"""
notes: (info)
