import "vela/test"

_adapters: [
	{name: "support-tone", image: "registry.example.com/adapters/support-tone:0.1.0"},
	{name: "legal", image: "registry.example.com/adapters/legal:0.2.0", pullSecrets: ["registry"]},
]

_onModel: {
	definition: "../definitions/kaito-v1alpha1-adapter"
	context: {name: "phi4-mini", namespace: "ai"}
	workload: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		metadata: name:         "phi4-mini"
		resource: instanceType: "Standard_NC24ads_A100_v4"
		inference: preset: name: "phi-4-mini-instruct"
	}
}

_onSet: {
	definition: "../definitions/kaito-v1alpha1-adapter"
	context: {name: "phi4-pool", namespace: "ai"}
	workload: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "InferenceSet"
		metadata: name: "phi4-pool"
		spec: {
			replicas: 2
			template: inference: preset: name: "phi-4-mini-instruct"
		}
	}
}

"adds LoRA adapters to a served model": test.#TraitRender & _onModel & {
	parameter: adapters: _adapters
	expect: output: inference: {
		preset: name: "phi-4-mini-instruct"
		adapters: [{
			source: {name: "support-tone", image: "registry.example.com/adapters/support-tone:0.1.0", imagePullSecrets?: _|_}
			strength?: _|_
		}, {
			source: {name: "legal", image: "registry.example.com/adapters/legal:0.2.0", imagePullSecrets: ["registry"]}
			strength?: _|_
		}]
	}
}

"adds them to each replica of a model set": test.#TraitRender & _onSet & {
	parameter: adapters: _adapters
	expect: output: spec: {
		replicas: 2
		template: inference: adapters: [{source: name: "support-tone"}, {source: name: "legal"}]
	}
}

"refuses a tuning job": test.#TraitRender & {
	definition: "../definitions/kaito-v1alpha1-adapter"
	context: name: "phi3-support"
	workload: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		tuning: preset: name: "phi-3-mini-128k-instruct"
	}
	parameter: adapters: _adapters
	expect: error:       =~"kaito/v1alpha1/adapter applies to a served model, not a tuning job"
}

"refuses a model given by image": test.#TraitRender & {
	definition: "../definitions/kaito-v1alpha1-adapter"
	context: name: "llama"
	workload: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		inference: template: spec: containers: [{name: "llama", image: "ghcr.io/kaito-project/aikit/llama3.2:1b"}]
	}
	parameter: adapters: _adapters
	expect: error:       =~"adapters need a preset model, not one given by image"
}

"refuses an image model in a model set": test.#TraitRender & _onSet & {
	workload: spec: template: inference: template: spec: containers: [{name: "llama", image: "ghcr.io/kaito-project/aikit/llama3.2:1b"}]
	parameter: adapters: _adapters
	expect: error:       =~"adapters need a preset model, not one given by image"
}

"a strength on a model served with Transformers": test.#TraitRender & _onModel & {
	workload: metadata: annotations: "kaito.sh/runtime": "transformers"
	parameter: adapters: [{name: "a", image: "registry.example.com/a:1", strength: "0.8"}]
	expect: output: inference: adapters: [{source: name: "a", strength: "0.8"}]
}

"refuses a strength on a model served with vLLM": test.#TraitRender & _onModel & {
	parameter: adapters: [{name: "a", image: "registry.example.com/a:1", strength: "0.8"}]
	expect: error: =~"strength needs runtime transformers on the model: vLLM refuses it"
}

"refuses a strength on a model set served with vLLM": test.#TraitRender & _onSet & {
	parameter: adapters: [{name: "a", image: "registry.example.com/a:1", strength: "0.8"}]
	expect: error: =~"strength needs runtime transformers on the model: vLLM refuses it"
}

"a strength on a model set served with Transformers": test.#TraitRender & _onSet & {
	workload: spec: template: metadata: annotations: "kaito.sh/runtime": "transformers"
	parameter: adapters: [{name: "a", image: "registry.example.com/a:1", strength: "0.8"}]
	expect: output: spec: template: inference: adapters: [{strength: "0.8"}]
}

"refuses a strength that is not a number": test.#TraitRender & _onModel & {
	workload: metadata: annotations: "kaito.sh/runtime": "transformers"
	parameter: adapters: [{name: "a", image: "registry.example.com/a:1", strength: "high"}]
	expect: error: =~#"invalid value "high""#
}

"refuses no adapters": test.#TraitRender & _onModel & {
	parameter: adapters: []
	expect: error: =~"give at least one adapter"
}

// A trait's status is read with the component it is attached to.
_served: {
	definition: "../definitions/kaito-v1alpha1-model"
	context: {name: "phi4-mini", namespace: "ai"}
	parameter: model: "phi-4-mini-instruct"
}

"names the adapters it adds": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kaito-v1alpha1-adapter", parameter: adapters: _adapters}]
	expect: traits: "kaito-v1alpha1-adapter": {message: "2 adapters: support-tone, legal", details: adapters: "support-tone, legal"}
}

"names a single adapter": test.#ComponentStatus & _served & {
	traits: [{definition: "../definitions/kaito-v1alpha1-adapter", parameter: adapters: [_adapters[0]]}]
	expect: traits: "kaito-v1alpha1-adapter": message: "1 adapter: support-tone"
}

"the model's own render carries the adapters": test.#ComponentRender & _served & {
	traits: [{definition: "../definitions/kaito-v1alpha1-adapter", parameter: adapters: [_adapters[0]]}]
	expect: output: inference: {preset: name: "phi-4-mini-instruct", adapters: [{source: name: "support-tone"}]}
}

"refuses a component that is not a kaito model or model set": test.#TraitRender & {
	definition: "../definitions/kaito-v1alpha1-adapter"
	context: name: "web"
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: "web", spec: {}}
	parameter: adapters: _adapters
	expect: error:       =~"kaito/v1alpha1/adapter serves adapters on a kaito/v1alpha1/model or kaito/v1alpha1/model-set component, and this one renders a Deployment"
}
