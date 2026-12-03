"usage-limit": {
	type:        "trait"
	description: "Caps how much a model endpoint can be used: LLM tokens or requests per second, minute or hour, for everyone together or for each caller. Requests over the cap are refused until the period ends."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["usage-limit"].status != _|_ if context.outputs["usage-limit"].status.ancestors != _|_ {
					for a in context.outputs["usage-limit"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["usage-limit"].status != _|_ if context.outputs["usage-limit"].status.ancestors != _|_ {
					for a in context.outputs["usage-limit"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				limits: len(context.outputs["usage-limit"].spec.traffic.rateLimit.local)
				if attached {
					message: "\(limits) limit(s) in force"
				}
				if !attached {
					message: "The limit is not in force yet. Check that the endpoint it names exists and is on a gateway"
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

	outputs: "usage-limit": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-usage-limit"
		spec: {
			targetRefs: [{
				group: "gateway.networking.k8s.io"
				if _toGateway {
					kind: "Gateway"
					name: _gatewayName
				}
				if !_toGateway {
					kind: "HTTPRoute"
					name: _routeName
				}
			}]
			if _toGateway if parameter.enforce {
				// The gateway's limit wins over a limit on a route.
				strategy: inheritance: "Override"
			}
			traffic: rateLimit: local: [
				if parameter.tokens != _|_ {
					{
						tokens: parameter.tokens
						unit:   parameter.per
						if parameter.perCaller != _|_ {
							key: parameter.perCaller
						}
					}
				},
				if parameter.requests != _|_ {
					{
						requests: parameter.requests
						unit:     parameter.per
						if parameter.burst != _|_ {
							burst: parameter.burst
						}
						if parameter.perCaller != _|_ {
							key: parameter.perCaller
						}
					}
				},
			]
		}
	}

	// At least one cap.
	_caps: [if parameter.tokens != _|_ {1}, if parameter.requests != _|_ {1}]
	_errorSetTokensOrRequests: true
	_errorSetTokensOrRequests: len(_caps) > 0

	_errorBurstNeedsRequests: true
	_errorBurstNeedsRequests: parameter.burst == _|_ || parameter.requests != _|_

	parameter: {
		// +usage=LLM tokens allowed in each period. Set this, requests, or both
		tokens?: int
		// +usage=Requests allowed in each period. Set this, tokens, or both
		requests?: int
		// +usage=The period the caps apply to
		per: *"Minutes" | "Seconds" | "Hours"
		// +usage=Extra requests allowed in a short burst above the requests cap
		burst?: int
		// +usage=CEL expression that names the caller, such as jwt.sub or request.headers["x-team"]. Each caller then gets the caps separately. Everyone shares them when not set
		perCaller?: string
		// +usage=Name of one HTTPRoute to limit. Not needed on an endpoint component (mcp-route, mcp-backend, llm-backend), whose own route is covered when neither route nor gateway is set
		route?: string
		// +usage=Name of a Gateway to limit as a whole, models included. Not needed on a gateway component, which is covered when neither is set
		gateway?: string
		// +usage=On a gateway, stop endpoints from replacing the limit with their own. Set it to false to make it only a default
		enforce: *true | bool
	}
}
