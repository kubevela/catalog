import "vela/test"

_llm: {
	definition: "prompt-guard"
	context: name: "openai"
	workload: {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayBackend"
		metadata: name: "openai"
	}
}

"patterns and personal data are refused, with a message": test.#TraitRender & _llm & {
	parameter: {
		refuse: ["(?i)project-atlas"]
		refusePersonalData: ["CreditCard", "Ssn"]
	}
	expect: outputs: "prompt-guard": {
		kind: "AgentgatewayPolicy"
		metadata: name: "openai-prompt-guard"
		spec: {
			targetRefs: [{group: "agentgateway.dev", kind: "AgentgatewayBackend", name: "openai"}]
			backend: ai: promptGuard: {
				request: [{
					regex: {action: "Reject", matches: ["(?i)project-atlas"], builtins: ["CreditCard", "Ssn"]}
					response: message: "The request was refused by the gateway's prompt guard"
				}]
				response?: _|_
			}
		}
	}
}

"masking replies needs no request rule": test.#TraitRender & _llm & {
	parameter: maskInReplies: ["Email"]
	expect: outputs: "prompt-guard": spec: backend: ai: promptGuard: {
		request?: _|_
		response: [{regex: {action: "Mask", builtins: ["Email"]}}]
	}
}

"an unknown kind of personal data is refused when the trait renders": test.#TraitRender & _llm & {
	parameter: refusePersonalData: ["Passport"]
	expect: error: _
}
