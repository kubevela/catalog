import "vela/test"

_gw: {
	definition: "sign-in"
	context: name: "ai-gateway"
	workload: {
		apiVersion: "gateway.networking.k8s.io/v1"
		kind:       "Gateway"
		metadata: name: "ai-gateway"
	}
}

"tokens from one issuer are checked on the whole gateway, with keys fetched from a URL": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com/realms/acme"
		jwksUrl: "https://id.example.com/realms/acme/protocol/openid-connect/certs"
		audiences: ["ai-gateway"]
	}
	expect: outputs: "sign-in": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "ai-gateway-sign-in"
		spec: {
			targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}]
			strategy: inheritance: "Override"
			traffic: jwtAuthentication: {
				mode: "Strict"
				mcp?: _|_
				preserveToken?: _|_
				providers: [{
					issuer: "https://id.example.com/realms/acme"
					audiences: ["ai-gateway"]
					jwks: {
						remote: url: "https://id.example.com/realms/acme/protocol/openid-connect/certs"
						inline?: _|_
					}
				}]
			}
		}
	}
}

"every optional knob: inline keys, audiences, mode, token kept, MCP sign-in flow, one route": test.#TraitRender & _gw & {
	parameter: {
		issuer: "https://id.example.com"
		jwks:   "{\"keys\":[]}"
		audiences: ["mcp"]
		keepToken: true
		mcp: {
			provider: "Keycloak"
			clientId: "mcp-client"
			resourceMetadata: resource: "https://gw.example.com/mcp/tools"
		}
		route: "tools"
	}
	expect: outputs: "sign-in": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "tools"}]
		strategy?: _|_
		traffic: jwtAuthentication: {
			mode:          "Strict"
			preserveToken: true
			mcp: {
				provider: "Keycloak"
				clientId: "mcp-client"
				resourceMetadata: resource: "https://gw.example.com/mcp/tools"
			}
			providers: [{
				issuer: "https://id.example.com"
				audiences: ["mcp"]
				jwks: {
					inline: "{\"keys\":[]}"
					remote?: _|_
				}
			}]
		}
	}
}

"healthy once the gateway has attached the policy": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["ai-gateway"]
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Callers must present a token from https://id.example.com"
	}
}

"says so when tokens are optional": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["ai-gateway"]
		mode:    "Optional"
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Tokens from https://id.example.com are checked when present; callers without one are let through"
	}
}

"not healthy while the policy is attached to nothing": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["ai-gateway"]
	}
	expect: {
		healthy: false
		message: =~"^Sign-in is not in force yet"
	}
}

"says so when nobody is refused": test.#TraitStatus & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["ai-gateway"]
		mode:    "Permissive"
	}
	observed: outputs: "sign-in": status: ancestors: [{
		ancestorRef: {group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway"}
		controllerName: "agentgateway.dev/agentgateway"
		conditions: [{type: "Attached", status: "True", reason: "Attached", message: "", lastTransitionTime: "2026-11-30T00:00:00Z"}]
	}]
	expect: {
		healthy: true
		message: "Valid tokens from https://id.example.com are read; nobody is refused"
	}
}

"enforce: false lets an endpoint bring its own sign-in": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["ai-gateway"]
		enforce: false
	}
	expect: outputs: "sign-in": spec: strategy?: _|_
}

"anyAudience: true is the only way to accept tokens made for other applications": test.#TraitRender & _gw & {
	parameter: {
		issuer:      "https://id.example.com"
		jwksUrl:     "https://id.example.com/certs"
		anyAudience: true
	}
	expect: outputs: "sign-in": spec: traffic: jwtAuthentication: providers: [{audiences?: _|_}]
}

"no audience and no anyAudience is refused when the trait renders": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
	}
	expect: error: _
}

"no signing keys is refused when the trait renders": test.#TraitRender & _gw & {
	parameter: {
		issuer: "https://id.example.com"
		audiences: ["ai-gateway"]
	}
	expect: error: _
}

"both ways of giving signing keys is refused when the trait renders": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		jwks:    "{\"keys\":[]}"
		audiences: ["ai-gateway"]
	}
	expect: error: _
}

"on a component that is not a gateway it covers that component's own endpoint": test.#TraitRender & {
	definition: "sign-in"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"]}
	expect: outputs: "sign-in": spec: {
		targetRefs: [{group: "gateway.networking.k8s.io", kind: "HTTPRoute", name: "openai"}]
		strategy?: _|_
	}
}

"gateway names another gateway to cover": test.#TraitRender & {
	definition: "sign-in"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"], gateway: "ai-gateway"}
	expect: outputs: "sign-in": spec: {
		targetRefs: [{kind: "Gateway", name: "ai-gateway"}]
		strategy: inheritance: "Override"
	}
}

"gateway and route together are refused": test.#TraitRender & _gw & {
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"], gateway: "ai-gateway", route: "tools"}
	expect: error: _
}

"the MCP sign-in flow with a mode other than Strict is refused": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["a"]
		mode: "Optional"
		mcp: provider: "Keycloak"
	}
	expect: error: _
}

"mode is passed through": test.#TraitRender & _gw & {
	parameter: {
		issuer:  "https://id.example.com"
		jwksUrl: "https://id.example.com/certs"
		audiences: ["a"]
		mode: "Optional"
	}
	expect: outputs: "sign-in": spec: traffic: jwtAuthentication: mode: "Optional"
}

"listener covers one listener of the gateway, such as the one for callers with tokens": test.#TraitRender & _gw & {
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"], listener: "http"}
	expect: outputs: "sign-in": spec: targetRefs: [{group: "gateway.networking.k8s.io", kind: "Gateway", name: "ai-gateway", sectionName: "http"}]
}

"without listener the whole gateway is covered": test.#TraitRender & _gw & {
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"]}
	expect: outputs: "sign-in": spec: targetRefs: [{sectionName?: _|_}]
}

"listener with route is refused": test.#TraitRender & _gw & {
	parameter: {issuer: "https://id.example.com", jwksUrl: "https://id.example.com/certs", audiences: ["a"], listener: "http", route: "tools"}
	expect: error: _
}
