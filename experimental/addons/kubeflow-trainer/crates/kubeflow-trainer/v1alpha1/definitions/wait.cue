import (
	"vela/builtin"
	"vela/kube"
)

wait: {
	type:        "workflow-step"
	alias:       "Wait for a TrainJob"
	description: "Waits until a Kubeflow Trainer TrainJob completes, and fails the step if it fails, so later steps run on a finished model."
}

template: {
	_ns: *parameter.namespace | context.namespace

	job: kube.#Read & {
		$params: {
			if parameter.cluster != _|_ {cluster: parameter.cluster}
			value: {
				apiVersion: "trainer.kubeflow.org/v1alpha1"
				kind:       "TrainJob"
				metadata: {name: parameter.job, namespace: _ns}
			}
		}
	}

	_found: job.$returns.err == _|_
	_s: *job.$returns.value.status | {}
	_true: {for c in *_s.conditions | [] if c.status == "True" {(c.type): *c.message | c.type}}
	_progress: [if _s.trainerStatus.progressPercentage != _|_ {"\(_s.trainerStatus.progressPercentage)% done"}, "running"][0]

	if _found if _true.Failed != _|_ {
		failed: builtin.#Fail & {$params: message: "TrainJob \(parameter.job) failed: \(_true.Failed)"}
	}

	_waiting: [
		if !_found {"Waiting for TrainJob \(parameter.job) in \(_ns)"},
		if _true.Complete != _|_ {""},
		if _true.Suspended != _|_ {"Waiting for TrainJob \(parameter.job) to complete: waiting in a queue"},
		"Waiting for TrainJob \(parameter.job) to complete: \(_progress)",
	][0]

	wait: builtin.#ConditionalWait & {
		$params: {
			continue: _waiting == ""
			if _waiting != "" {message: _waiting}
		}
	}

	parameter: {
		// +usage=The TrainJob to wait for: the name of the kubeflow-trainer/v1alpha1/job component that makes it
		// +ui:label=Job
		// +ui:placeholder=mnist
		job: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The TrainJob's namespace. Default: the Application's
		// +ui:advanced
		// +ui:label=Namespace
		namespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
		// +usage=The cluster the TrainJob runs on, for an Application that deploys it to another. Default: the hub
		// +ui:advanced
		// +ui:label=Cluster
		// +ui:optionsFrom=clusters
		cluster?: string
	}
}
