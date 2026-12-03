"prompt-guard": {
	type:        "trait"
	description: "Checks what goes to and comes back from an LLM provider. Refuses prompts that match a pattern or contain personal data, and masks personal data in replies."
	attributes: {
		podDisruptive: false
		appliesToWorkloads: ["*"]
		status: {
			healthPolicy: #"""
				attached: *false | bool
				if context.outputs["prompt-guard"].status != _|_ if context.outputs["prompt-guard"].status.ancestors != _|_ {
					for a in context.outputs["prompt-guard"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				isHealth: attached
				"""#
			customStatus: #"""
				attached: *false | bool
				if context.outputs["prompt-guard"].status != _|_ if context.outputs["prompt-guard"].status.ancestors != _|_ {
					for a in context.outputs["prompt-guard"].status.ancestors if a.conditions != _|_ {
						for c in a.conditions if c.type == "Attached" && c.status == "True" {
							attached: true
						}
					}
				}
				_guard: context.outputs["prompt-guard"].spec.backend.ai.promptGuard
				if attached && _guard.response == _|_ {
					message: "Prompts are checked before they reach the model"
				}
				if attached && _guard.response != _|_ && _guard.request != _|_ {
					message: "Prompts are checked before they reach the model. Replies are masked, except streamed ones"
				}
				if attached && _guard.response != _|_ && _guard.request == _|_ {
					message: "Replies are masked, except streamed ones"
				}
				if !attached {
					message: "The guard is not in force yet. Check that the backend it names exists and is on a gateway"
				}
				"""#
		}
	}
}

template: {
	outputs: "prompt-guard": {
		apiVersion: "agentgateway.dev/v1alpha1"
		kind:       "AgentgatewayPolicy"
		metadata: name: "\(context.name)-prompt-guard"
		spec: {
			targetRefs: [{
				group: "agentgateway.dev"
				kind:  "AgentgatewayBackend"
				name:  parameter.backend
			}]
			backend: ai: promptGuard: {
				if len(parameter.refuse) > 0 || len(parameter.refusePersonalData) > 0 {
					request: [{
						regex: {
							action: "Reject"
							if len(parameter.refuse) > 0 {
								matches: parameter.refuse
							}
							if len(parameter.refusePersonalData) > 0 {
								builtins: parameter.refusePersonalData
							}
						}
						response: message: parameter.message
					}]
				}
				if len(parameter.maskInReplies) > 0 {
					response: [{
						regex: {
							action:   "Mask"
							builtins: parameter.maskInReplies
						}
					}]
				}
			}
		}
	}

	#PersonalData: "CreditCard" | "Email" | "PhoneNumber" | "Ssn" | "CaSin"

	_errorSetAtLeastOneOfRefuseRefusePersonalDataAndMaskInReplies: true
	_errorSetAtLeastOneOfRefuseRefusePersonalDataAndMaskInReplies: len(parameter.refuse)+len(parameter.refusePersonalData)+len(parameter.maskInReplies) > 0

	parameter: {
		// +usage=Regular expressions. A prompt that matches any of them is refused
		refuse: *[] | [...string]
		// +usage=Kinds of personal data. A prompt that contains any of them is refused
		refusePersonalData: *[] | [...#PersonalData]
		// +usage=Kinds of personal data to mask in the provider's replies
		maskInReplies: *[] | [...#PersonalData]
		// +usage=What a refused caller is told
		message: *"The request was refused by the gateway's prompt guard" | string
		// +usage=Name of the AgentgatewayBackend to guard. The component's own name when not set, which is what llm-backend creates
		backend: *context.name | string
	}
}
