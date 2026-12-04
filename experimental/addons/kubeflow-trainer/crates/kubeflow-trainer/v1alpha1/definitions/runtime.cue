runtime: {
	type:        "component"
	description: "A Kubeflow Trainer ClusterTrainingRuntime: the framework, image and node count TrainJobs that name it start from, with initializers to fetch a dataset and model first, and gang scheduling by Volcano."
	attributes: {
		workload: {
			definition: {
				apiVersion: "trainer.kubeflow.org/v1alpha1"
				kind:       "ClusterTrainingRuntime"
			}
			type: "clustertrainingruntimes.trainer.kubeflow.org"
		}
		// A runtime has no status: it is ready once it exists.
		status: {
			customStatus: #"""
				import "strings"

				_spec: context.output.spec
				_fw: [for f in ["torch", "jax", "xgboost"] if _spec.mlPolicy[f] != _|_ {f}, "unknown"][0]
				_n: *_spec.mlPolicy.numNodes | 1
				_nodes: [if _n == 1 {"1 node"}, "\(_n) nodes"][0]
				_queue: *_spec.template.metadata.annotations["scheduling.volcano.sh/queue-name"] | ""
				_gang: [
					if _spec.podGroupPolicy.volcano != _|_ if _queue != "" {", gang-scheduled by Volcano in queue \(_queue)"},
					if _spec.podGroupPolicy.volcano != _|_ {", gang-scheduled by Volcano"},
					"",
				][0]
				_inits: [for j in _spec.template.spec.replicatedJobs if j.name == "dataset-initializer" || j.name == "model-initializer" {strings.TrimSuffix(j.name, "-initializer")}]
				_fetch: [
					if len(_inits) == 2 {", fetching the dataset and the model first"},
					if len(_inits) == 1 {", fetching the \(_inits[0]) first"},
					"",
				][0]
				message: "\(_fw), \(_nodes)\(_gang)\(_fetch)"
				"""#
			details: #"""
				import "strings"

				$spec: context.output.spec
				$inits: [for j in $spec.template.spec.replicatedJobs if j.name == "dataset-initializer" || j.name == "model-initializer" {strings.TrimSuffix(j.name, "-initializer")}]
				framework: [for f in ["torch", "jax", "xgboost"] if $spec.mlPolicy[f] != _|_ {f}, "unknown"][0]
				numNodes: "\(*$spec.mlPolicy.numNodes | 1)"
				gangScheduling: [if $spec.podGroupPolicy.volcano != _|_ {"volcano"}, "none"][0]
				initializers: [if len($inits) > 0 {strings.Join($inits, ", ")}, "none"][0]
				"""#
		}
	}
}

template: {
	// The images Trainer's own runtimes of each framework use.
	_images: {
		torch:   "pytorch/pytorch:2.15.0-cuda13.4-cudnn9-runtime"
		jax:     "nvcr.io/nvidia/jax:25.10-py3"
		xgboost: "ghcr.io/kubeflow/trainer/xgboost-runtime:v2.4.0"
	}
	_init: *parameter.initializers | {}
	_dataset: *_init.dataset | false
	_model: *_init.model | false
	_initializing: _dataset || _model
	_workspace: [{name: "initializer", mountPath: "/workspace"}]

	// Placement every replicated job's pods take. Trainer only names the PodGroup on the pods, so a gang must ask for
	// Volcano's scheduler itself.
	_placement: {
		if parameter.gangScheduling == "volcano" {schedulerName: "volcano"}
		if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
	}

	// An initializer Trainer recognises by its job's step label and its container's name, which it gives the URI and
	// credentials a TrainJob names.
	_initializer: {
		_step: string
		name:  _step
		template: {
			metadata: labels: "trainer.kubeflow.org/trainjob-ancestor-step": _step
			spec: template: spec: _placement & {
				containers: [{
					name:         _step
					image:        "ghcr.io/kubeflow/trainer/\(_step):\(*_init.imageTag | "v2.4.0")"
					volumeMounts: _workspace
				}]
			}
		}
	}

	output: {
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "ClusterTrainingRuntime"
		metadata: {
			name: context.name
			labels: "trainer.kubeflow.org/framework": parameter.framework
		}
		spec: {
			mlPolicy: {
				numNodes: parameter.numNodes
				(parameter.framework): {}
			}
			if parameter.gangScheduling == "volcano" {
				podGroupPolicy: volcano: {
					if parameter.volcano.networkTopology != _|_ {networkTopology: parameter.volcano.networkTopology}
				}
			}
			template: {
				// Trainer reads the queue from the runtime's annotations.
				if parameter.gangScheduling == "volcano" if parameter.volcano.queue != _|_ {
					metadata: annotations: "scheduling.volcano.sh/queue-name": parameter.volcano.queue
				}
				spec: {
					if _initializing {
						volumeClaimPolicies: [{templates: [{
							metadata: name: "initializer"
							spec: {
								accessModes: ["ReadWriteOnce"]
								resources: requests: storage: *_init.workspaceSize | "10Gi"
								if _init.storageClassName != _|_ {storageClassName: _init.storageClassName}
							}
						}]}]
					}
					replicatedJobs: [
						if _dataset {_initializer & {_step: "dataset-initializer"}},
						if _model {_initializer & {_step: "model-initializer"}},
						{
							name: "node"
							if _initializing {
								dependsOn: [
									if _dataset {{name: "dataset-initializer", status: "Complete"}},
									if _model {{name: "model-initializer", status: "Complete"}},
								]
							}
							template: {
								metadata: labels: "trainer.kubeflow.org/trainjob-ancestor-step": "trainer"
								spec: template: spec: _placement & {
									containers: [{
										name:  "node"
										image: *parameter.image | _images[parameter.framework]
										if parameter.command != _|_ {command: parameter.command}
										if _initializing {volumeMounts: _workspace}
									}]
								}
							}
						},
					]
				}
			}
		}
	}

	errs: [
		if parameter.initializers != _|_ if !_initializing {"initializers fetch nothing: set dataset, model or both"},
		if parameter.volcano != _|_ if parameter.gangScheduling != "volcano" {"volcano sets Volcano's options: set gangScheduling to volcano too"},
	]

	parameter: {
		// +usage=The framework the nodes run: torch (torchrun), jax or xgboost, each on one replicated job of nodes. DeepSpeed and MLX, which launch over MPI, come from the built-in runtimes
		// +ui:label=Framework
		// +ui:optionLabel=torch:PyTorch
		// +ui:optionLabel=jax:JAX
		// +ui:optionLabel=xgboost:XGBoost
		framework: *"torch" | "jax" | "xgboost"
		// +usage=The trainer image. Default: the built-in runtime's for the framework, a CUDA image for torch and jax
		// +ui:label=Image
		// +ui:placeholder=ghcr.io/example/train:1.0
		image?: string
		// +usage=The trainer's command, which a TrainJob can replace
		// +ui:label=Command
		command?: [...string]
		// +usage=Training nodes a TrainJob gets unless it says otherwise
		// +ui:label=Nodes
		numNodes: *1 | int & >=1
		// +usage=Initializers that fetch a TrainJob's dataset, model or both onto a volume the nodes mount at /workspace, before they start. Each TrainJob says where from
		// +ui:label=Initializers
		initializers?: {
			// +usage=Fetch the TrainJob's dataset into /workspace/dataset
			// +ui:label=Dataset
			dataset?: bool
			// +usage=Fetch the TrainJob's model into /workspace/model
			// +ui:label=Model
			model?: bool
			// +usage=Size of each TrainJob's workspace volume. Default: 10Gi
			// +ui:label=Workspace Size
			// +ui:type=Memory
			workspaceSize?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
			// +usage=StorageClass of the workspace volume. Default: the cluster's default
			// +ui:advanced
			// +ui:label=Storage Class
			storageClassName?: string
			// +usage=Tag of Trainer's initializer images. Default: v2.4.0, the addon's Trainer
			// +ui:advanced
			// +ui:label=Image Tag
			// +ui:placeholder=v2.4.0
			imageTag?: string
		}
		// +usage=Start a TrainJob's pods all together or not at all. volcano: the pods go to Volcano's scheduler, which holds them until every one fits, through a PodGroup Trainer makes. Needs Volcano, which the addon's gangScheduling parameter installs
		// +ui:label=Gang Scheduling
		// +ui:optionLabel=none:None
		// +ui:optionLabel=volcano:Volcano
		// +ui:requiresAddon=volcano
		gangScheduling: *"none" | "volcano"
		// +usage=Volcano's options, with gangScheduling volcano
		// +ui:label=Volcano
		// +ui:requiresAddon=volcano
		// +ui:showWhen=gangScheduling == "volcano"
		volcano?: {
			// +usage=The Volcano queue TrainJobs go in. Default: Volcano's default queue
			// +ui:label=Queue
			// +ui:placeholder=default
			queue?: string
			// +usage=Keep a TrainJob's pods close on the network
			// +ui:label=Network Topology
			networkTopology?: {
				// +usage=hard: only within the tier allowed; soft: as close as can be
				// +ui:label=Mode
				mode: *"hard" | "soft"
				// +usage=The highest network tier the pods may span
				// +ui:label=Highest Tier Allowed
				highestTierAllowed?: int & >=1
			}
		}
		// +usage=Run the pods only on nodes with these labels
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Node Selector
		nodeSelector?: [string]: string
		// +usage=Taints the pods tolerate, so they can run on nodes kept for training
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Tolerations
		tolerations?: [...{
			// +usage=Taint key; leave empty with operator Exists to tolerate every taint
			key?: string
			// +usage=Equal matches the taint's value; Exists matches any value
			operator: *"Equal" | "Exists"
			// +usage=Taint value, with operator Equal
			value?: string
			// +usage=Taint effect to tolerate; leave empty for every effect
			effect?: "NoSchedule" | "PreferNoSchedule" | "NoExecute"
			// +usage=With effect NoExecute, how long the pod stays on a node after the taint appears
			// +ui:label=Toleration Seconds
			tolerationSeconds?: int
		}]
		// +usage=PriorityClass for the pods, which Volcano's PodGroup takes too
		// +ui:advanced
		// +ui:section=Pods
		// +ui:label=Priority Class
		priorityClassName?: string
	}
}
