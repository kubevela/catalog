import (
	"encoding/json"
	"strings"
)

"caller-access": {
	type:        "trait"
	description: "Limits who may call an endpoint: by groups or subject in the caller's token, by API key group, or by any rule you write. Callers that match no rule are refused. A rule on an endpoint adds to a rule on its gateway: a caller must pass both. Needs sign-in or api-keys on the gateway or endpoint so there is an identity to check."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["caller-access"].status != _|_ if context.outputs["caller-access"].status.ancestors != _|_ {
					for a in context.outputs["caller-access"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["caller-access"].status != _|_ if context.outputs["caller-access"].status.ancestors != _|_ {
					for a in context.outputs["caller-access"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				if attached {
					message: "Only callers that match a rule may call; this adds to any rule on the gateway"
				}
				if !attached {
					message: "The rule is not in force yet. Check that the route it names exists and is on a gateway"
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

	outputs: "caller-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-caller-access"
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
			// One Require rule: agentgateway demands every Require rule from every
			// place a policy is attached, so a rule here narrows a gateway's rule and
			// can never widen it. Values are written as JSON strings so that a quote
			// in a value cannot change the rule.
			traffic: authorization: {
				action: "Require"
				policy: matchExpressions: [strings.Join(_rules, " || ")]
			}
		}
	}

	_rules: [
		for g in parameter.groups {
			"(\(json.Marshal(g)) in jwt[\(json.Marshal(parameter.groupsClaim))])"
		},
		for s in parameter.subjects {
			"(jwt.sub == \(json.Marshal(s)))"
		},
		for c in parameter.clients {
			"(jwt[\(json.Marshal(parameter.clientClaim))] == \(json.Marshal(c)))"
		},
		for w in parameter.workloads {
			"(source.spiffeId == \(json.Marshal(w)))"
		},
		for g in parameter.keyGroups {
			"(apiKey.group == \(json.Marshal(g)))"
		},
		for e in parameter.expressions {
			"(\(e))"
		},
	]
	// At least one rule: an empty list would leave the endpoint open.
	_errorSetAtLeastOneOfGroupsSubjectsClientsWorkloadsKeyGroupsAndExpressions: true
	_errorSetAtLeastOneOfGroupsSubjectsClientsWorkloadsKeyGroupsAndExpressions: len(_rules) > 0

	_badWorkloads: [for w in parameter.workloads if !strings.HasPrefix(w, "spiffe://") {w}]
	_errorEachWorkloadMustBeASpiffeID: true
	_errorEachWorkloadMustBeASpiffeID: len(_badWorkloads) == 0

	parameter: {
		// +usage=Groups allowed to call, read from the list in the token's groups claim. Used with sign-in
		groups: *[] | [...string]
		// +usage=Name of the token claim that lists the caller's groups
		groupsClaim: *"groups" | string
		// +usage=Token subjects (the sub claim) allowed to call, for naming single users or agents. Used with sign-in
		subjects: *[] | [...string]
		// +usage=Client IDs allowed to call, for agents and services that sign in as themselves (the client credentials flow). Their tokens have no groups. Used with sign-in
		clients: *[] | [...string]
		// +usage=Name of the token claim that holds the client ID. azp for Auth0, Entra and Keycloak; cid for Okta
		clientClaim: *"azp" | string
		// +usage=SPIFFE IDs allowed to call, such as spiffe://acme.org/ns/support/sa/support-bot, for workloads that connect to the gateway's SPIFFE listener with a certificate from SPIRE
		workloads: *[] | [...string]
		// +usage=API key groups allowed to call, read from the group in the key's metadata. Used with api-keys
		keyGroups: *[] | [...string]
		// +usage=CEL expressions for anything else, such as request.headers["x-team"] == "a". A caller is allowed when any expression, group, subject or key group matches. Set at least one rule in total
		expressions: *[] | [...string]
		// +usage=Name of one HTTPRoute to protect. Not needed on an endpoint component (mcp-route, mcp-backend, llm-backend), whose own route is covered when neither route nor gateway is set
		route?: string
		// +usage=Name of a Gateway to protect as a whole, models included. Not needed on a gateway component, which is covered when neither is set
		gateway?: string
	}
}
