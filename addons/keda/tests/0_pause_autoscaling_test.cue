// This file sorts first on purpose: vela def test's render cases leak the kinds they output into client-go's
// global scheme, and a step case patching one of those kinds afterwards (a ScaledObject here) fails in the apply's
// strategic merge.
import (
	"encoding/yaml"
	"vela/test"
)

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
		phase:   "succeeded"
		message: !~"No ScaledObject"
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

// The Application's dispatcher records what kube.#Patch applies as the object's last-applied configuration, and a
// resourceVersion recorded there fails the Application's next deploy. The step's patch replaces metadata with the
// object's own, without what the server sets; what it applies after the patch isn't visible here (the call returns
// the server's reply), so only a real cluster shows the deploy after.
"patches metadata as read, without the fields the server sets": test.#WorkflowStepExec & _pa & {
	parameter: name: "web"
	resources: [(_so & {_name: "web", _ann: "example.com/owner": "team-a"}).out]
	expect: {
		phase: "succeeded"
		calls: "vela/kube": "#Patch": [{$params: patch: metadata: {
			name:      "web"
			namespace: =~"."
			labels: {"app.oam.dev/name": "shop"} @exact()
			annotations: {"autoscaling.keda.sh/paused": "true", "example.com/owner": "team-a"} @exact()
		} @exact()}]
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

"refuses a name and a selector together": test.#WorkflowStepExec & _pa & {
	parameter: {name: "web", selector: "app.oam.dev/name": "billing"}
	resources: [(_so & {_name: "web"}).out, (_so & {_name: "invoices", _app: "billing"}).out]
	expect: {
		phase:   "failed"
		message: "Give name or selector, not both"
		resources: [
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations?: _|_}},
			{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "invoices", annotations?: _|_}},
		]
	}
}

"fails on a name that isn't there": test.#WorkflowStepExec & _pa & {
	parameter: name: "web"
	expect: {phase: "failed", message: =~"^No ScaledObject web in [-a-z0-9]+ to pause$"}
}

// The pause-autoscaling page's example.

_pausePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: shop
	  namespace: shop
	spec:
	  components:
	    - name: web
	      type: webservice
	      properties:
	        image: ghcr.io/example/shop-web:1.9
	      traits:
	        - type: keda/v1alpha1/autoscaler
	          properties:
	            triggers:
	              - name: cpu
	                type: cpu
	                value: 70
	  workflow:
	    steps:
	      - name: hold-scaling
	        type: keda/v1alpha1/pause-autoscaling
	      - name: deploy
	        type: deploy
	        properties:
	          policies: []
	      - name: resume-scaling
	        type: keda/v1alpha1/pause-autoscaling
	        properties:
	          resume: true
	"""#)

"the pause-autoscaling page's example pauses the Application's ScaledObject, and resumes it": test.#WorkflowStepExec & {
	definition: _pausePage.spec.workflow.steps[0].type
	crds: ["crds/keda.yaml"]
	context: appName: _pausePage.metadata.name
	resources: [(_so & {_name: _pausePage.spec.components[0].name}).out]
	expect: {
		phase: "succeeded"
		resources: [{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations: "autoscaling.keda.sh/paused": "true"}}]
	}
}

"the pause-autoscaling page's example resumes": test.#WorkflowStepExec & {
	definition: _pausePage.spec.workflow.steps[2].type
	crds: ["crds/keda.yaml"]
	context: appName: _pausePage.metadata.name
	parameter: _pausePage.spec.workflow.steps[2].properties
	resources: [(_so & {_name: "web", _ann: "autoscaling.keda.sh/paused": "true"}).out]
	expect: {
		phase: "succeeded"
		resources: [{apiVersion: "keda.sh/v1alpha1", kind: "ScaledObject", metadata: {name: "web", annotations: "autoscaling.keda.sh/paused": "false"}}]
	}
}
