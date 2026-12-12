"api-keys": {
	type:        "trait"
	description: "Makes callers present an API key. Keys live in Kubernetes Secrets, one entry per caller, and can carry details such as a group that access rules and limits can use. A simple way to identify agents without an identity provider."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["api-keys"].status != _|_ if context.outputs["api-keys"].status.ancestors != _|_ {
					for a in context.outputs["api-keys"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["api-keys"].status != _|_ if context.outputs["api-keys"].status.ancestors != _|_ {
					for a in context.outputs["api-keys"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				_keys: context.outputs["api-keys"].spec.traffic.apiKeyAuthentication
				if attached && _keys.mode == "Strict" {
					message: "Callers must present an API key"
				}
				if attached && _keys.mode != "Strict" {
					message: "API keys are checked when present; callers without one are let through"
				}
				if !attached {
					message: "API keys are not checked yet. Check that the gateway or route it names exists"
				}
				"""#
		}
	}
}

template: {
	// What the trait covers. gateway or route says so outright. Otherwise it is
	// the component the trait is on: the whole gateway on a gateway component,
	// and that component's own endpoint on anything else.
	_onGateway:   context.output.kind == "Gateway"
	_gatewayName: *context.name | string
	if parameter.gateway != _|_ {
		_gatewayName: parameter.gateway
	}
	_routeName: *context.name | string
	if parameter.route != _|_ {
		_routeName: parameter.route
	}
	_toGateway: parameter.gateway != _|_ || (parameter.route == _|_ && _onGateway)
	_named: [if parameter.gateway != _|_ {1}, if parameter.route != _|_ {1}]
	_errorSetOnlyOneOfGatewayAndRoute: true
	_errorSetOnlyOneOfGatewayAndRoute: len(_named) < 2
	_errorListenerGoesWithAGatewayNotARoute: true
	_errorListenerGoesWithAGatewayNotARoute: parameter.listener == _|_ || _toGateway

	outputs: "api-keys": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-api-keys"
		spec: {
			targetRefs: [{
				group: "gateway.networking.k8s.io"
				if _toGateway {
					kind: "Gateway"
					name: _gatewayName
					if parameter.listener != _|_ {
						sectionName: parameter.listener
					}
				}
				if !_toGateway {
					kind: "HTTPRoute"
					name: _routeName
				}
			}]
			if _toGateway if parameter.enforce {
				// The gateway's policy wins over the same kind of policy on a route.
				strategy: inheritance: "Override"
			}
			traffic: apiKeyAuthentication: {
				mode: parameter.mode
				if parameter.secret != _|_ {
					secretRef: name: parameter.secret
				}
				if parameter.secretLabels != _|_ {
					secretSelector: matchLabels: parameter.secretLabels
				}
				if parameter.header != _|_ {
					location: header: name: parameter.header
				}
			}
		}
	}

	// Exactly one source of keys.
	_sources: [if parameter.secret != _|_ {1}, if parameter.secretLabels != _|_ {1}]
	_errorSetExactlyOneOfSecretAndSecretLabels: true
	_errorSetExactlyOneOfSecretAndSecretLabels: len(_sources) == 1

	parameter: {
		// +usage=Name of one Secret in the application's namespace that holds the keys. Each entry is one caller: the entry's name identifies the caller and its value is the key, or JSON with key and metadata. Set this or secretLabels
		secret?: string
		// +usage=Labels that select several Secrets holding keys, for example one Secret per team. Set this or secret
		secretLabels?: [string]: string
		// +usage=Header the key is read from, as its whole value. The Authorization header with a Bearer prefix when not set
		header?: string
		// +usage=Strict refuses requests without a valid key. Optional lets requests without a key through but refuses bad keys. Permissive never refuses
		mode: *"Strict" | "Optional" | "Permissive"
		// +usage=On a gateway, stop endpoints from replacing this with their own. Set it to false to make this only a default that an endpoint may override. Has no effect with route
		enforce: *true | bool
		// +usage=Name of a Gateway to protect as a whole. Not needed on a gateway component, which is covered when neither gateway nor route is set
		gateway?: string
		// +usage=Name of one HTTPRoute to protect. Not needed on an endpoint component (mcp-route, mcp-backend, llm-backend), whose own route is covered when neither gateway nor route is set
		route?: string
		// +usage=Name of one listener of the gateway to cover, instead of all of them. The main listener is http, or https with tlsSecret; the SPIFFE listener is spiffe. On a gateway with a SPIFFE listener, set it to the main listener so that workloads with a certificate need no token or key
		listener?: string
	}
}
