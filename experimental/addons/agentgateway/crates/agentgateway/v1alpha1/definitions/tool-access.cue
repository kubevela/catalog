import (
	"encoding/json"
)

"tool-access": {
	type:        "trait"
	description: "Limits which MCP tools clients can see and call on the component's MCP endpoint. Tools that are not allowed are hidden."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["tool-access"].status != _|_ if context.outputs["tool-access"].status.ancestors != _|_ {
					for a in context.outputs["tool-access"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["tool-access"].status != _|_ if context.outputs["tool-access"].status.ancestors != _|_ {
					for a in context.outputs["tool-access"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				rules: len(context.outputs["tool-access"].spec.backend.mcp.authorization.policy.matchExpressions)
				if attached {
					message: "\(rules) rule(s) in force; tools that match none are hidden"
				}
				if !attached {
					message: "The rule is not in force yet. Check that the backend it names exists and is routed to a gateway"
				}
				"""#
		}
	}
}

template: {
	outputs: "tool-access": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-tool-access"
		spec: {
			targetRefs: [{
				group: "agentgateway.dev"
				kind:  "AgentgatewayBackend"
				name:  parameter.backend
			}]
			backend: mcp: authorization: {
				action: "Allow"
				policy: matchExpressions: [
					for t in parameter.allow {
						"mcp.tool.name == \(json.Marshal(t))"
					},
					for e in parameter.expressions {
						e
					},
				]
			}
		}
	}

	// At least one rule: an empty list would hide every tool.
	_errorSetAtLeastOneOfAllowAndExpressions: true
	_errorSetAtLeastOneOfAllowAndExpressions: len(parameter.allow)+len(parameter.expressions) > 0

	parameter: {
		// +usage=Names of the tools clients may see and call, as the MCP server names them. With several servers behind one endpoint a name allows that tool on every server, without the server prefix clients see
		allow: *[] | [...string]
		// +usage=CEL expressions for finer rules, such as mcp.tool.target == "docs" && mcp.tool.name == "search" for one tool on one server. A tool is allowed when any expression, or any name in allow, matches
		expressions: *[] | [...string]
		// +usage=Name of the AgentgatewayBackend to protect. The component's own name when not set, which is what mcp-backend and mcp-route create
		backend: *context.name | string
	}
}
