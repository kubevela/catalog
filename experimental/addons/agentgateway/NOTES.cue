info: """
	agentgateway is installed in the \(parameter.namespace) namespace.

	Its definitions are in the agentgateway crate. Use them as agentgateway/v1alpha1/<name>:
	gateway, mcp-route, mcp-backend, llm-backend, model, model-router and vela-mcp
	are components; tool-access, usage-limit, prompt-guard, sign-in, api-keys,
	caller-access and external-auth are the optional controls you add to them.

	If they are missing, the addon was enabled with `vela addon enable`, which does not
	install crates. Install it as a `type: addon` component instead; the README shows how.
	"""
notes: (info)
