"ai-route": {
	type:        "component"
	description: "One OpenAI-compatible endpoint on a Gateway: each model clients ask for, by name, sent to the backends that serve it, with weights to split the traffic, priorities to fall back in order, and the token use of each request recorded."
	attributes: {
		workload: {
			definition: {
				apiVersion: "aigateway.envoyproxy.io/v1beta1"
				kind:       "AIGatewayRoute"
			}
			type: "aigatewayroutes.aigateway.envoyproxy.io"
		}
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "Accepted" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_n: len(parameter.models)
				message: [
					for c in _conditions if c.type == "NotAccepted" {c.message},
					for c in _conditions if c.type == "Accepted" && c.status == "True" {"Accepted: \(_n) model\([if _n != 1 {"s"}, ""][0]) on Gateway \(parameter.gateway)"},
					"Waiting for Agent Router",
				][0]
				"""#
			details: #"""
				import "strings"

				gateway: parameter.gateway
				models: strings.Join([for m in parameter.models {m.name}], ",")
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "aigateway.envoyproxy.io/v1beta1"
		kind:       "AIGatewayRoute"
		metadata: name: context.name
		spec: {
			parentRefs: [{
				name:  parameter.gateway
				kind:  "Gateway"
				group: "gateway.networking.k8s.io"
				if parameter.gatewayNamespace != _|_ {namespace: parameter.gatewayNamespace}
				if parameter.listener != _|_ {sectionName: parameter.listener}
			}]
			if parameter.hostnames != _|_ {hostnames: parameter.hostnames}

			// Agent Router reads the model from the request body into this header, so a rule per model matches on it.
			rules: [for m in parameter.models {
				matches: [{headers: [{type: "Exact", name: "x-ai-eg-model", value: m.name}]}]
				backendRefs: [for b in m.backends {
					name: b.name
					if b.kind == "InferencePool" {
						group: "inference.networking.k8s.io"
						kind:  "InferencePool"
					}
					if b.kind == "backend" {
						weight:   b.weight
						priority: b.priority
						if b.model != _|_ {modelNameOverride: b.model}
					}
				}]
				if m.timeout != _|_ {timeouts: request: m.timeout}
			}]
			if parameter.tokenCosts != _|_ if len(parameter.tokenCosts) > 0 {
				llmRequestCosts: [for c in parameter.tokenCosts {
					metadataKey: c.key
					type:        c.type
					if c.cel != _|_ {cel: c.cel}
				}]
			}
		}
	}

	errs: [
		if len(parameter.models) > 15 {"\(len(parameter.models)) models: a route holds 15 at most, so split them across routes"},
		for m in parameter.models for b in m.backends if b.kind == "InferencePool" if len(m.backends) > 1 {
			"model \(m.name) sends to InferencePool \(b.name), which must be its only backend"
		},
		if parameter.tokenCosts != _|_ for c in parameter.tokenCosts if c.type == "CEL" && c.cel == _|_ {"token cost \(c.key) is CEL: give it cel"},
		if parameter.tokenCosts != _|_ for c in parameter.tokenCosts if c.type != "CEL" && c.cel != _|_ {"token cost \(c.key) is \(c.type), which takes no cel"},
	]

	parameter: {
		// +usage=Gateway that serves the endpoint, such as an envoy-gateway/v1alpha1/gateway component's
		// +ui:label=Gateway
		// +ui:placeholder=ai
		gateway: string
		// +usage=Namespace of the Gateway. Default: the component's
		// +ui:label=Gateway Namespace
		gatewayNamespace?: string
		// +usage=Listener of the Gateway to attach to, by name. Default: every listener that allows it
		// +ui:advanced
		// +ui:label=Listener
		listener?: string
		// +usage=Host names the endpoint answers for, such as ai.example.com. Default: the listener's
		// +ui:advanced
		// +ui:label=Hostnames
		hostnames?: [...string]
		// +usage=The models clients ask for, at most 15, each sent to the backends that serve it
		// +ui:label=Models
		// +ui:rowKey=name
		// +ui:itemLabel=name
		models: [...{
			// +usage=Model name, as clients send it in the request body's model
			// +ui:label=Name
			// +ui:placeholder=gpt-4o-mini
			name: =~"."
			// +usage=Where the model's requests go
			// +ui:label=Backends
			// +ui:rowKey=name
			// +ui:itemLabel=name
			backends: [...{
				// +usage=An agent-router/v1alpha1/backend component's name, or an InferencePool's
				// +ui:label=Name
				name: =~"."
				// +usage=backend, an agent-router/v1alpha1/backend component in this namespace, or InferencePool, a pool of self-hosted model servers, which must be the model's only backend
				// +ui:label=Kind
				// +ui:optionLabel=backend:Backend
				kind: *"backend" | "InferencePool"
				// +usage=Share of the model's requests among backends of the same priority. Default: 1
				// +ui:label=Weight
				weight: *1 | int & >=0
				// +usage=Fallback order: 0 first, then 1 when no backend at 0 is healthy, and so on. Default: 0
				// +ui:label=Priority
				priority: *0 | int & >=0
				// +usage=Model name to send this backend, where it calls the model something else. Default: the name the client sent
				// +ui:label=Model
				model?: string
			}] & [_, ...]
			// +usage=How long a request may take, response included, as a duration such as 60s. Default: Envoy Gateway's
			// +ui:advanced
			// +ui:label=Timeout
			// +ui:type=Duration
			timeout?: =~"^([0-9]+(\\.[0-9]+)?(ms|s|m|h))+$"
		}] & [_, ...]
		// +usage=Token use to record for each request, each under a key of its own in the request's metadata, which access logs, rate limits and Agent Router's quotas read
		// +ui:advanced
		// +ui:label=Token Costs
		// +ui:rowKey=key
		// +ui:itemLabel=key
		tokenCosts?: [...{
			// +usage=Metadata key to record it under, such as llm_total_token
			// +ui:label=Key
			key: =~"."
			// +usage=What to count: InputToken, OutputToken, TotalToken, CachedInputToken, CacheCreationInputToken, ReasoningToken, or CEL, an expression over them. Default: TotalToken
			// +ui:label=Type
			type: *"TotalToken" | "InputToken" | "OutputToken" | "CachedInputToken" | "CacheCreationInputToken" | "ReasoningToken" | "CEL"
			// +usage=With type CEL, the expression, over model, backend, route_name and the counts input_tokens, cached_input_tokens, cache_creation_input_tokens, output_tokens, reasoning_tokens and total_tokens, which are unsigned, such as input_tokens + output_tokens * 4u
			// +ui:label=CEL
			cel?: string
		}]
	}
}
