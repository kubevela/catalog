"kaito-v1alpha1-tuning": {
	type:        "component"
	description: "A KAITO fine-tuning job: trains a LoRA or QLoRA adapter for a preset model from your data, and pushes it to an image or writes it to a volume."
	annotations: "definition.oam.dev/crate-full-name": "kaito-v1alpha1-tuning"
	labels: {
		"definition.oam.dev/crate":             "kaito"
		"definition.oam.dev/crate-api-version": "v1alpha1"
		"definition.oam.dev/name":              "tuning"
	}
	attributes: {
		crate:      "kaito"
		apiVersion: "v1alpha1"
		workload: type: "autodetects.core.oam.dev"
		status: {
			healthPolicy: #"""
				_conditions: *context.output.status.conditions | []
				isHealth: len([for c in _conditions if c.type == "WorkspaceSucceeded" && c.status == "True" {c}]) > 0
				"""#
			customStatus: #"""
				_conditions: *context.output.status.conditions | []
				_state: *context.output.status.state | ""
				_nodes: [for t in ["ResourceReady", "NodeClaimReady", "NodesReady"] for c in _conditions if c.type == t && c.status == "False" {c}]
				_failed: [for c in _conditions if c.type == "JobStarted" && c.reason == "WorkspaceTuningJobStatusFailed" {c}]
				_output: [
					if context.output.tuning.output.image != _|_ {"pushed to \(context.output.tuning.output.image)"},
					if context.output.tuning.output.volumeSource.persistentVolumeClaim != _|_ {
						"written to the volume claim \(context.output.tuning.output.volumeSource.persistentVolumeClaim.claimName)"
					},
					"done",
				][0]
				message: [
					for c in _conditions if c.type == "WorkspaceSucceeded" && c.status == "True" {"Tuned: \(_output)"},
					if _state == "Failed" || len(_failed) > 0 {
						"Tuning failed: \([for c in _failed {c.message}, for c in _conditions if c.type == "WorkspaceSucceeded" {c.message}, "see the tuning job's log"][0])"
					},
					for c in _nodes {[if c.message != _|_ if c.message != "" {"\(c.type): \(c.message)"}, "\(c.type): \(c.reason)"][0]},
					for c in _conditions if c.type == "JobStarted" && c.status == "False" && c.message != _|_ {"JobStarted: \(c.message)"},
					if _state == "Running" {"Tuning \(context.output.tuning.preset.name) with \(context.output.tuning.method): running"},
					"Waiting for KAITO",
				][0]
				"""#
			details: #"""
				import "strings"

				if context.output.status.state != _|_ {state: context.output.status.state}
				model:  context.output.tuning.preset.name
				method: context.output.tuning.method
				output: [
					if context.output.tuning.output.image != _|_ {context.output.tuning.output.image},
					if context.output.tuning.output.volumeSource.persistentVolumeClaim != _|_ {
						"volume claim \(context.output.tuning.output.volumeSource.persistentVolumeClaim.claimName)"
					},
					"",
				][0]
				if context.output.status.workerNodes != _|_ {nodes: strings.Join(context.output.status.workerNodes, ", ")}
				"""#
		}
	}
}

template: {
	_inputs: [for k in ["urls", "image", "volume"] if parameter.input[k] != _|_ {k}]
	_outputs: [for k in ["image", "volume"] if parameter.output[k] != _|_ {k}]

	errs: [
		if len(_inputs) != 1 {"input is exactly one of urls, image or volume: the training data"},
		if len(_outputs) != 1 {"output is exactly one of image or volume: where the adapter goes"},
		if len(context.name) > 52 {"KAITO limits a Workspace name to 52 characters: \(context.name) has \(len(context.name))"},
	]

	output: {
		apiVersion: "kaito.sh/v1beta1"
		kind:       "Workspace"
		metadata: name: context.name
		resource: {
			if parameter.instanceType != _|_ {instanceType: parameter.instanceType}
			if parameter.nodeSelector != _|_ {labelSelector: matchLabels: parameter.nodeSelector}
		}
		tuning: {
			preset: {
				name: parameter.model
				if parameter.accessSecret != _|_ {presetOptions: modelAccessSecret: parameter.accessSecret}
			}
			method: parameter.method
			input: {
				if parameter.input.urls != _|_ {urls: parameter.input.urls}
				if parameter.input.image != _|_ {
					image: parameter.input.image.name
					if parameter.input.image.pullSecrets != _|_ {imagePullSecrets: parameter.input.image.pullSecrets}
				}
				if parameter.input.volume != _|_ {volumeSource: persistentVolumeClaim: claimName: parameter.input.volume.claimName}
			}
			output: {
				if parameter.output.image != _|_ {
					image:           parameter.output.image.name
					imagePushSecret: parameter.output.image.pushSecret
				}
				if parameter.output.volume != _|_ {volumeSource: persistentVolumeClaim: claimName: parameter.output.volume.claimName}
			}
			if parameter.config != _|_ {config: parameter.config}
		}
	}

	parameter: {
		// +usage=The preset model to tune, one KAITO supports tuning, such as phi-3-mini-128k-instruct
		// +ui:label=Model
		// +ui:placeholder=phi-3-mini-128k-instruct
		// +immutable
		model: string
		// +usage=qlora trains on a quantised model, in less GPU memory; lora on the full-precision one
		// +ui:label=Method
		// +immutable
		method: *"qlora" | "lora"
		// +usage=Machine size of the GPU node, such as Standard_NC24ads_A100_v4. Needed when KAITO provisions the node
		// +ui:label=Instance Type
		// +ui:placeholder=Standard_NC24ads_A100_v4
		// +immutable
		instanceType?: string
		// +usage=Labels of the node to tune on
		// +ui:label=Node Selector
		// +immutable
		nodeSelector?: [string]: string
		// +usage=Secret holding a Hugging Face token under the key HF_TOKEN, for a gated model
		// +ui:label=Access Secret
		accessSecret?: string
		// +usage=The training data: one of urls, image or volume
		// +ui:label=Input
		input: {
			// +usage=URLs of the dataset files, such as Parquet or JSON files
			// +ui:label=URLs
			urls?: [...string]
			// +usage=An image holding the dataset
			// +ui:label=Image
			image?: {
				// +usage=The image's reference
				// +ui:label=Name
				// +ui:placeholder=registry.example.com/datasets/support:1.0.0
				name: string
				// +usage=Secrets holding the credentials to pull it
				// +ui:label=Pull Secrets
				pullSecrets?: [...string]
			}
			// +usage=A PersistentVolumeClaim holding the dataset
			// +ui:label=Volume
			volume?: {
				// +usage=Name of the claim, in the Application's namespace
				// +ui:label=Claim Name
				claimName: string
			}
		}
		// +usage=Where the trained adapter goes: one of image or volume. An image is what the kaito/v1alpha1/adapter trait reads
		// +ui:label=Output
		output: {
			// +usage=An image to push the adapter to
			// +ui:label=Image
			image?: {
				// +usage=The image's reference
				// +ui:label=Name
				// +ui:placeholder=registry.example.com/adapters/support-tone:0.1.0
				name: string
				// +usage=Secret holding the credentials to push it, a docker-registry Secret
				// +ui:label=Push Secret
				pushSecret: string
			}
			// +usage=A PersistentVolumeClaim to write the adapter to
			// +ui:label=Volume
			volume?: {
				// +usage=Name of the claim, in the Application's namespace
				// +ui:label=Claim Name
				claimName: string
			}
		}
		// +usage=ConfigMap of training settings, under the key training_config.yaml
		// +ui:advanced
		// +ui:label=Config
		config?: string
	}
}
