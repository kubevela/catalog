// This file sorts first on purpose: vela def test's render cases leak the kinds they output into client-go's
// global scheme, and a step case patching one of those kinds afterwards (a ScaledObject here) fails in the apply's
// strategic merge.
import "vela/test"

_pa: {
	definition: "keda/v1alpha1/pause-autoscaling"
	crds: ["crds/keda.yaml"]
	context: appName: "shop"
}

_so: {
	_name: string
	_app:  *"shop" | string
	_ann: {...}
	out: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "ScaledObject"
		metadata: {
			name: _name
			labels: "app.oam.dev/name": _app
			if len(_ann) > 0 {annotations: _ann}
		}
		spec: scaleTargetRef: name: _name
	}
}

"pauses every ScaledObject the Application made": test.#WorkflowStepExec & _pa & {
	resources: [(_so & {_name: "web"}).out, (_so & {_name: "worker"}).out, (_so & {_name: "other", _app: "billing"}).out]
	expect: {
		phase: "succeeded"
		resources: [
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations: "autoscaling.keda.sh/paused": "true"}},
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "worker", annotations: "autoscaling.keda.sh/paused": "true"}},
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "other", annotations?: _|_}},
		]
	}
}

"pauses one by name": test.#WorkflowStepExec & _pa & {
	parameter: name: "web"
	resources: [(_so & {_name: "web"}).out, (_so & {_name: "worker"}).out]
	expect: {
		phase: "succeeded"
		resources: [
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations: "autoscaling.keda.sh/paused": "true"}},
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "worker", annotations?: _|_}},
		]
	}
}

"resume sets the pause false, keeping the object's other annotations": test.#WorkflowStepExec & _pa & {
	parameter: resume: true
	resources: [(_so & {_name: "web", _ann: {"autoscaling.keda.sh/paused": "true", "example.com/owner": "team-a"}}).out]
	expect: {
		phase: "succeeded"
		resources: [{
			apiVersion: "keda.sh/v1alpha1"
			kind:       "ScaledObject"
			metadata: {name: "web", annotations: {"autoscaling.keda.sh/paused": "false", "example.com/owner": "team-a"}}
		}]
	}
}

"picks by a selector of its own": test.#WorkflowStepExec & _pa & {
	parameter: selector: "app.oam.dev/name": "billing"
	resources: [(_so & {_name: "web"}).out, (_so & {_name: "invoices", _app: "billing"}).out]
	expect: resources: [
		{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "invoices", annotations: "autoscaling.keda.sh/paused": "true"}},
		{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations?: _|_}},
	]
}

"pauses a ScaledJob": test.#WorkflowStepExec & _pa & {
	parameter: {kind: "ScaledJob", name: "thumbnails"}
	resources: [{apiVersion: "keda.sh/v1alpha1", kind: "ScaledJob", metadata: name: "thumbnails", spec: {}}]
	expect: {
		phase: "succeeded"
		resources: [{apiVersion: "keda.sh/v1alpha1", kind: "ScaledJob", metadata: {name: "thumbnails", annotations: "autoscaling.keda.sh/paused": "true"}}]
	}
}

"succeeds, saying so, when there is nothing to pause": test.#WorkflowStepExec & _pa & {
	expect: {phase: "succeeded", message: =~"^No ScaledObject in [-a-z0-9]+ to pause$"}
}

"fails on a name that isn't there": test.#WorkflowStepExec & _pa & {
	parameter: name: "web"
	expect: {phase: "failed", message: =~"^No ScaledObject web in [-a-z0-9]+ to pause$"}
}
