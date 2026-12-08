job: {
	type:        "component"
	description: "A Kubeflow Trainer TrainJob: a training or fine-tuning run on a runtime, over one or more nodes, with the dataset and model fetched first where the runtime has initializers."
	attributes: {
		workload: {
			definition: {
				apiVersion: "trainer.kubeflow.org/v1alpha1"
				kind:       "TrainJob"
			}
			type: "trainjobs.trainer.kubeflow.org"
		}
		status: {
			// Waiting in a queue or running is a TrainJob doing its job, so only a failure is unhealthy. A workflow that must
			// wait for the run to finish uses the kubeflow-trainer/v1alpha1/wait step.
			healthPolicy: #"""
				isHealth: len([for c in *context.output.status.conditions | [] if c.type == "Failed" && c.status == "True" {c}]) == 0
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_true: {for c in *_s.conditions | [] if c.status == "True" {(c.type): *c.message | c.type}}
				_active: {for j in *_s.jobsStatus | [] if (*j.active | 0) > 0 {(j.name): true}}
				// A Job counts a pod still waiting for a node as active, so running means a node pod is ready.
				_running: len([for j in *_s.jobsStatus | [] if j.name == "node" && (*j.ready | 0) > 0 {j}]) > 0
				_dataset: _active["dataset-initializer"] != _|_
				_model: _active["model-initializer"] != _|_
				_ts: *_s.trainerStatus | {}
				_secs: *_ts.estimatedRemainingSeconds | -1
				_left: [
					if _secs < 0 {""},
					if _secs < 60 {"under a minute"},
					if _secs < 3600 {"about \(div(_secs, 60))m"},
					"about \(div(_secs, 3600))h \(div(mod(_secs, 3600), 60))m",
				][0]
				_progress: [
					if _ts.progressPercentage != _|_ if _left != "" {", \(_ts.progressPercentage)%, \(_left) left"},
					if _ts.progressPercentage != _|_ {", \(_ts.progressPercentage)%"},
					"",
				][0]
				message: [
					if _true.Failed != _|_ {"Failed: \(_true.Failed)"},
					if _true.Complete != _|_ {"Complete"},
					if _true.Suspended != _|_ {"Waiting in a queue"},
					if _dataset && _model {"Fetching the dataset and the model"},
					if _dataset {"Fetching the dataset"},
					if _model {"Fetching the model"},
					if _running {"Running\(_progress)"},
					if _s.jobsStatus != _|_ {"Starting"},
					"Waiting for Trainer",
				][0]
				"""#
			details: #"""
				import "strings"

				$s: *context.output.status | {}
				$true: {for c in *$s.conditions | [] if c.status == "True" {(c.type): true}}
				$jobs: *$s.jobsStatus | []
				$active: {for j in $jobs if (*j.active | 0) > 0 {(j.name): true}}
				$running: len([for j in $jobs if j.name == "node" && (*j.ready | 0) > 0 {j}]) > 0
				$ts: *$s.trainerStatus | {}
				state: [
					if $true.Failed != _|_ {"Failed"},
					if $true.Complete != _|_ {"Complete"},
					if $true.Suspended != _|_ {"Suspended"},
					if $active["dataset-initializer"] != _|_ || $active["model-initializer"] != _|_ {"Initializing"},
					if $running {"Running"},
					if $active.node != _|_ {"Starting"},
					"Waiting",
				][0]
				runtime: context.output.spec.runtimeRef.name
				if $ts.progressPercentage != _|_ {progress: "\($ts.progressPercentage)%"}
				if $ts.estimatedRemainingSeconds != _|_ {
					timeLeft: [
						if $ts.estimatedRemainingSeconds < 3600 {"\(div($ts.estimatedRemainingSeconds, 60))m"},
						"\(div($ts.estimatedRemainingSeconds, 3600))h \(div(mod($ts.estimatedRemainingSeconds, 3600), 60))m",
					][0]
				}
				// Each replicated job's Jobs by state, those it has any of.
				$counts: [for j in $jobs {
					let C = [for k in ["active", "succeeded", "failed", "suspended"] if (*j[k] | 0) > 0 {"\(j[k]) \(k)"}]
					[if len(C) > 0 {"\(j.name) \(strings.Join(C, ", "))"}, "\(j.name) waiting"][0]
				}]
				if len($jobs) > 0 {jobs: strings.Join($counts, "; ")}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "TrainJob"
		metadata: name: context.name
		// Never runtimePatches or suspend: KubeVela applies a custom resource as a JSON merge patch, which replaces a list
		// whole, so a list of the job's own would wipe Kueue's entry; and Kueue sets suspend.
		spec: {
			runtimeRef: {
				name:     parameter.runtime
				apiGroup: "trainer.kubeflow.org"
				kind:     "ClusterTrainingRuntime"
			}
			if parameter.activeDeadlineSeconds != _|_ {activeDeadlineSeconds: parameter.activeDeadlineSeconds}
			if _setsTrainer {trainer: _trainer}
			if parameter.dataset != _|_ || parameter.model != _|_ {
				initializer: {
					if parameter.dataset != _|_ {dataset: _fetch & {_from: parameter.dataset}}
					if parameter.model != _|_ {model: _fetch & {_from: parameter.model}}
				}
			}
		}
	}

	// CUE 0.14.1 panics on len() of _trainer here, so what it holds is listed.
	_setsTrainer: parameter.image != _|_ || parameter.command != _|_ || parameter.args != _|_ || parameter.env != _|_ || parameter.numNodes != _|_ || parameter.numProcPerNode != _|_ || _res.cpu != _|_ || _res.memory != _|_ || _res.gpu != _|_
	_trainer: {
		if parameter.image != _|_ {image: parameter.image}
		if parameter.command != _|_ {command: parameter.command}
		if parameter.args != _|_ {args: parameter.args}
		if parameter.env != _|_ {
			env: [for e in parameter.env {
				name: e.name
				if e.value != _|_ {value: e.value}
				if e.secret != _|_ {valueFrom: secretKeyRef: {name: e.secret.name, key: e.secret.key}}
			}]
		}
		if parameter.numNodes != _|_ {numNodes: parameter.numNodes}
		if parameter.numProcPerNode != _|_ {numProcPerNode: parameter.numProcPerNode}
		if _res.cpu != _|_ || _res.memory != _|_ || _res.gpu != _|_ {resourcesPerNode: limits: _limits}
	}
	_res: *parameter.resources | {}
	_gpuResource: *_res.gpuResource | "nvidia.com/gpu"
	_limits: {
		if _res.cpu != _|_ {cpu: _res.cpu}
		if _res.memory != _|_ {memory: _res.memory}
		if _res.gpu != _|_ {(_gpuResource): _res.gpu}
	}

	// A Config's Secret, named by credentials, is what Trainer's initializer reads its keys from: the credentials never
	// pass through the Application.
	_fetch: {
		_from: {...}
		storageUri: _from.uri
		if _from.credentials != _|_ {secretRef: name: _from.credentials}
	}

	errs: [
		if parameter.env != _|_ for e in parameter.env if e.value != _|_ && e.secret != _|_ {"env \(e.name) sets both value and secret: give one"},
		if parameter.resources != _|_ if parameter.resources.gpuResource != _|_ && parameter.resources.gpu == _|_ {"resources.gpuResource names the device to count: set resources.gpu too"},
	]

	parameter: {
		// +usage=The ClusterTrainingRuntime to run on: a built-in the addon installed, such as torch-distributed, or one made with the kubeflow-trainer/v1alpha1/runtime component. Trainer refuses a change once the job exists: rename the component for a new run
		// +ui:label=Runtime
		// +ui:placeholder=torch-distributed
		// +immutable
		runtime: *"torch-distributed" | =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		// +usage=The trainer image, in place of the runtime's
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/example/train:1.0
		// +immutable
		image?: string
		// +usage=The trainer's command, in place of the runtime's
		// +ui:label=Command
		// +immutable
		command?: [...string]
		// +usage=Arguments to the command
		// +ui:label=Arguments
		// +immutable
		args?: [...string]
		// +usage=Environment variables for the trainer, each a value or a key of a Secret in the job's namespace
		// +ui:label=Environment
		// +ui:rowKey=name
		// +ui:itemLabel=name
		// +immutable
		env?: [...{
			// +usage=Variable name
			name: =~"^[-._a-zA-Z][-._a-zA-Z0-9]*$"
			// +usage=Its value
			value?: string
			// +usage=A key of a Secret to take the value from instead
			// +ui:label=From Secret
			secret?: {
				// +usage=Secret in the job's namespace
				// +ui:type=SecretSelect
				name: string
				// +usage=Key in the Secret
				// +ui:type=SecretKeySelect
				key: string
			}
		}]
		// +usage=Training nodes, each a pod. Default: the runtime's
		// +ui:label=Nodes
		// +immutable
		numNodes?: int & >=1
		// +usage=Processes per node, typically one per GPU. Default: the runtime's
		// +ui:label=Processes per Node
		// +immutable
		numProcPerNode?: int & >=1
		// +usage=What each node may use, as limits that requests follow. Default: the runtime's
		// +ui:label=Resources per Node
		// +immutable
		resources?: {
			// +usage=CPU, in cores (2) or millicores (500m)
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory, in bytes or with a suffix such as Mi or Gi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=GPUs per node
			// +ui:label=GPUs
			gpu?: int & >=1
			// +usage=The device resource GPUs are counted as. Default: nvidia.com/gpu
			// +ui:advanced
			// +ui:label=GPU Resource
			// +ui:placeholder=nvidia.com/gpu
			gpuResource?: string
		}
		// +usage=A dataset the runtime's dataset initializer fetches into /workspace/dataset before the nodes start. Needs a runtime with initializers
		// +ui:label=Dataset
		// +immutable
		dataset?: {
			// +usage=Where it is: hf:// then the owner and dataset on HuggingFace, or s3:// then the bucket and path
			// +ui:label=URI
			// +ui:placeholder=hf://ylecun/mnist
			uri: =~"^(hf|s3)://.+"
			// +usage=A huggingface-credentials or s3-credentials Config in the job's namespace, for a private dataset
			// +ui:label=Credentials
			// +ui:optionsFrom=configs:huggingface-credentials,s3-credentials
			credentials?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=A model the runtime's model initializer fetches into /workspace/model before the nodes start. Needs a runtime with initializers
		// +ui:label=Model
		// +immutable
		model?: {
			// +usage=Where it is: hf:// then the owner and model on HuggingFace, or s3:// then the bucket and path
			// +ui:label=URI
			// +ui:placeholder=hf://Qwen/Qwen2.5-0.5B
			uri: =~"^(hf|s3)://.+"
			// +usage=A huggingface-credentials or s3-credentials Config in the job's namespace, for a private or gated model
			// +ui:label=Credentials
			// +ui:optionsFrom=configs:huggingface-credentials,s3-credentials
			credentials?: =~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"
		}
		// +usage=Longest the job may run, in seconds, before Trainer fails it
		// +ui:advanced
		// +ui:label=Deadline Seconds
		// +immutable
		activeDeadlineSeconds?: int & >=1
	}
}
