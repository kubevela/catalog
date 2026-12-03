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
	outputs: "caller-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-caller-access"
		spec: {
			targetRefs: [{
				group: "gateway.networking.k8s.io"
				if parameter.gateway == _|_ {
					kind: "HTTPRoute"
					name: parameter.route
				}
				if parameter.gateway != _|_ {
					kind: "Gateway"
					name: parameter.gateway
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
		for g in parameter.keyGroups {
			"(apiKey.group == \(json.Marshal(g)))"
		},
		for e in parameter.expressions {
			"(\(e))"
		},
	]
	// At least one rule: an empty list would leave the endpoint open.
	_errorSetAtLeastOneOfGroupsSubjectsKeyGroupsAndExpressions: true
	_errorSetAtLeastOneOfGroupsSubjectsKeyGroupsAndExpressions: len(_rules) > 0

	parameter: {
		// +usage=Groups allowed to call, read from the list in the token's groups claim. Used with sign-in
		groups: *[] | [...string]
		// +usage=Name of the token claim that lists the caller's groups
		groupsClaim: *"groups" | string
		// +usage=Token subjects (the sub claim) allowed to call, for naming single users or agents. Used with sign-in
		subjects: *[] | [...string]
		// +usage=API key groups allowed to call, read from the group in the key's metadata. Used with api-keys
		keyGroups: *[] | [...string]
		// +usage=CEL expressions for anything else, such as request.headers["x-team"] == "a". A caller is allowed when any expression, group, subject or key group matches. Set at least one rule in total
		expressions: *[] | [...string]
		// +usage=Name of the HTTPRoute to protect. The component's own name when not set, which is what mcp-route, mcp-backend and llm-backend create
		route: *context.name | string
		// +usage=Name of a Gateway to protect as a whole instead of one route. Use it for models served by model and model-router, which have no route of their own
		gateway?: string
	}
}
