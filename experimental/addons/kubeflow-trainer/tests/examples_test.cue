// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_jobDDP: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: mnist
	  namespace: ml
	spec:
	  components:
	    - name: mnist
	      type: kubeflow-trainer/v1alpha1/job
	      properties:
	        image: ghcr.io/example/mnist:1.0
	        command: ["torchrun", "/app/train.py"]
	        args: ["--epochs", "10"]
	        numNodes: 2
	        resources:
	          cpu: "4"
	          memory: 16Gi
	          gpu: 1
	        env:
	          - name: WANDB_API_KEY
	            secret:
	              name: wandb
	              key: api-key
	"""#)

"the job page's DDP run renders: two GPU nodes, an env var from a Secret by reference": test.#ComponentRender & {
	_c:         _jobDDP.spec.components[0]
	definition: "kubeflow-trainer/v1alpha1/job"
	context: {name: _c.name, namespace: _jobDDP.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		runtimeRef: name: "torch-distributed"
		trainer: {
			numNodes: 2
			resourcesPerNode: limits: {cpu: "4", memory: "16Gi", "nvidia.com/gpu": 1} @exact()
			env: [{name: "WANDB_API_KEY", valueFrom: secretKeyRef: {name: "wandb", key: "api-key"}}]
		}
	}
}

_jobFinetune: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: qwen-support-bot
	  namespace: ml
	spec:
	  components:
	    - name: qwen-support-bot
	      type: kubeflow-trainer/v1alpha1/job
	      properties:
	        runtime: torch-with-data
	        command: ["torchrun", "/app/finetune.py", "--model", "/workspace/model", "--data", "/workspace/dataset"]
	        numNodes: 4
	        resources:
	          gpu: 2
	        dataset:
	          uri: s3://datasets/support-tickets
	          credentials: datasets-s3
	        model:
	          uri: hf://Qwen/Qwen2.5-0.5B
	        activeDeadlineSeconds: 86400
	"""#)

"the job page's fine-tune renders: its dataset's credentials by Secret name, the public model without": test.#ComponentRender & {
	_c:         _jobFinetune.spec.components[0]
	definition: "kubeflow-trainer/v1alpha1/job"
	context: {name: _c.name, namespace: _jobFinetune.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		runtimeRef: name: "torch-with-data"
		activeDeadlineSeconds: 86400
		initializer: {
			dataset: {storageUri: "s3://datasets/support-tickets", secretRef: name: "datasets-s3"} @exact()
			model: {storageUri: "hf://Qwen/Qwen2.5-0.5B"} @exact()
		}
	}
}

_runtimeData: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: training-runtimes
	  namespace: platform
	spec:
	  components:
	    - name: torch-with-data
	      type: kubeflow-trainer/v1alpha1/runtime
	      properties:
	        framework: torch
	        image: ghcr.io/example/torch-train:2.6
	        initializers:
	          dataset: true
	          model: true
	          workspaceSize: 50Gi
	        nodeSelector:
	          gpu: "on"
	        tolerations:
	          - key: nvidia.com/gpu
	            operator: Exists
	            effect: NoSchedule
	"""#)

"the runtime page's data runtime renders: both initializers, a 50Gi workspace, placement on every pod": test.#ComponentRender & {
	_c:         _runtimeData.spec.components[0]
	definition: "kubeflow-trainer/v1alpha1/runtime"
	context: {name: _c.name, namespace: _runtimeData.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: template: spec: {
		volumeClaimPolicies: [{templates: [{spec: resources: requests: storage: "50Gi"}]}]
		replicatedJobs: [
			{name: "dataset-initializer", template: spec: template: spec: nodeSelector: gpu: "on"},
			{name: "model-initializer", template: spec: template: spec: nodeSelector: gpu: "on"},
			{name: "node", template: spec: template: spec: {
				nodeSelector: gpu: "on"
				containers: [{image: "ghcr.io/example/torch-train:2.6"}]
			}},
		]
	}
}

_runtimeGang: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: research-runtimes
	  namespace: platform
	spec:
	  components:
	    - name: torch-gang
	      type: kubeflow-trainer/v1alpha1/runtime
	      properties:
	        framework: torch
	        image: ghcr.io/example/torch-train:2.6
	        numNodes: 4
	        gangScheduling: volcano
	        volcano:
	          queue: research
	"""#)

"the runtime page's gang runtime renders: a Volcano PodGroup policy, its queue, Volcano's scheduler": test.#ComponentRender & {
	_c:         _runtimeGang.spec.components[0]
	definition: "kubeflow-trainer/v1alpha1/runtime"
	context: {name: _c.name, namespace: _runtimeGang.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		mlPolicy: numNodes: 4
		podGroupPolicy: volcano: {}
		template: {
			metadata: annotations: "scheduling.volcano.sh/queue-name": "research"
			spec: replicatedJobs: [{template: spec: template: spec: schedulerName: "volcano"}]
		}
	}
}

_waitPipeline: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: mnist-pipeline
	  namespace: ml
	spec:
	  components:
	    - name: mnist
	      type: kubeflow-trainer/v1alpha1/job
	      properties:
	        image: ghcr.io/example/mnist:1.0
	        command: ["torchrun", "/app/train.py", "--out", "s3://models/mnist"]
	        numNodes: 2
	    - name: mnist-server
	      type: webservice
	      properties:
	        image: ghcr.io/example/mnist-server:1.0
	        ports:
	          - port: 8080
	  workflow:
	    steps:
	      - name: train
	        type: apply-component
	        properties:
	          component: mnist
	      - name: wait-for-training
	        type: kubeflow-trainer/v1alpha1/wait
	        timeout: 6h
	        properties:
	          job: mnist
	      - name: serve
	        type: apply-component
	        properties:
	          component: mnist-server
	"""#)

"the wait page's job renders": test.#ComponentRender & {
	_c:         _waitPipeline.spec.components[0]
	definition: "kubeflow-trainer/v1alpha1/job"
	context: {name: _c.name, namespace: _waitPipeline.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: trainer: numNodes: 2
}

"the wait page's step lets the workflow on once the job completes": test.#WorkflowStepExec & {
	definition: "kubeflow-trainer/v1alpha1/wait"
	crds: ["crds/trainer.yaml"]
	context: namespace: _waitPipeline.metadata.namespace
	parameter: _waitPipeline.spec.workflow.steps[1].properties
	resources: [{
		apiVersion: "trainer.kubeflow.org/v1alpha1"
		kind:       "TrainJob"
		metadata: {name: "mnist", namespace: "ml"}
		spec: runtimeRef: name: "torch-distributed"
		status: conditions: [{type: "Complete", status: "True", reason: "JobsCompleted", message: "TrainJob is completed", lastTransitionTime: "2026-12-04T10:00:00Z"}]
	}]
	expect: phase: "succeeded"
}
