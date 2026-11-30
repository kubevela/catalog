"kaito-v1alpha1-adapter": {
	type:        "trait"
	description: "Serves LoRA adapters, such as one trained by kaito/v1alpha1/tuning, on top of a kaito/v1alpha1/model or kaito/v1alpha1/model-set preset."
	annotations: "definition.oam.dev/crate-full-name": "kaito-v1alpha1-adapter"
	labels: {
		"definition.oam.dev/crate":             "kaito"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "adapter"
	}
	attributes: {
		crate:      "kaito"
		apiVersion: "v1alpha1"
		// The type kaito/v1alpha1/model and kaito/v1alpha1/model-set declare (see kaito-v1alpha1-model.cue); the template refuses any other workload.
		appliesToWorkloads: ["autodetects.core.oam.dev"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the model it patches, so the model's health is on its component.
		status: {
			customStatus: #"""
				import "strings"

				message: "\(len(parameter.adapters)) \([if len(parameter.adapters) == 1 {"adapter"}, "adapters"][0]): \(strings.Join([for a in parameter.adapters {a.name}], ", "))"
				"""#
			details: #"""
				import "strings"

				adapters: strings.Join([for a in parameter.adapters {a.name}], ", ")
				"""#
		}
	}
}

template: {
	_adapters: [for a in parameter.adapters {
		source: {
			name:  a.name
			image: a.image
			if a.pullSecrets != _|_ {imagePullSecrets: a.pullSecrets}
		}
		if a.strength != _|_ {strength: a.strength}
	}]

	// A model set carries its replicas' annotations on its template.
	_annotations: [
		if context.output.kind == "InferenceSet" {*context.output.spec.template.metadata.annotations | {}},
		*context.output.metadata.annotations | {},
	][0]
	_runtime: *_annotations["kaito.sh/runtime"] | "vllm"

	errs: [
		if context.output.apiVersion != "kaito.sh/v1beta1" || (context.output.kind != "Workspace" && context.output.kind != "InferenceSet") {
			"kaito/v1alpha1/adapter serves adapters on a kaito/v1alpha1/model or kaito/v1alpha1/model-set component, and this one renders a \(context.output.kind)"
		},
		if len(parameter.adapters) == 0 {"give at least one adapter"},
		if context.output.tuning != _|_ {"kaito/v1alpha1/adapter applies to a served model, not a tuning job"},
		if context.output.inference.template != _|_ || context.output.spec.template.inference.template != _|_ {
			"adapters need a preset model, not one given by image"
		},
		if _runtime != "transformers" if len([for a in parameter.adapters if a.strength != _|_ {a}]) > 0 {
			"strength needs runtime transformers on the model: vLLM refuses it"
		},
	]

	patch: {
		if context.output.kind == "Workspace" if context.output.tuning == _|_ {
			inference: adapters: _adapters
		}
		if context.output.kind == "InferenceSet" {
			spec: template: inference: adapters: _adapters
		}
	}

	parameter: {
		// +usage=LoRA adapters to load beside the model, each from an image
		// +ui:label=Adapters
		// +ui:rowKey=name
		// +ui:itemLabel=name
		adapters: [...{
			// +usage=Name of the adapter, unique within the model
			// +ui:label=Name
			name: string
			// +usage=Image holding the adapter, such as the one kaito/v1alpha1/tuning pushed
			// +ui:label=Image
			// +ui:placeholder=registry.example.com/adapters/support-tone:0.1.0
			image: string
			// +usage=Secrets holding the credentials to pull the image
			// +ui:label=Pull Secrets
			pullSecrets?: [...string]
			// +usage=How strongly the adapter applies, from 0 to 1, such as 0.8. Only on a model with runtime transformers, since vLLM refuses it. Default: 1
			// +ui:label=Strength
			// +ui:placeholder=0.8
			strength?: string & =~"^(0(\\.[0-9]+)?|1(\\.0+)?)$"
		}]
	}
}
