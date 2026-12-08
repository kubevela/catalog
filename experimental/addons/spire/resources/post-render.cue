package main

import "encoding/json"

// A chart has a setting for the labels of some of its objects and none for
// others, and a cluster whose admission policies ask for labels on every
// workload refuses what it cannot label. So labels and annotations are put
// on after the chart has rendered, with the helmchart component's
// postRender, which also carries any patch given for a chart as it is.

_labelsGiven:      parameter.labels != _|_
_annotationsGiven: parameter.annotations != _|_

// A command line gives 42 and true as a number and a boolean; a label is text.
_labels: {for k, v in *parameter.labels | {} {"\(k)": "\(v)"}}
_annotations: {for k, v in *parameter.annotations | {} {"\(k)": "\(v)"}}
_stamps:           _labelsGiven || _annotationsGiven

// What goes on the objects the addon writes itself, and their pod templates.
_stamped: {
	if _labelsGiven {
		metadata: labels: _labels
	}
	if _annotationsGiven {
		metadata: annotations: _annotations
	}
	...
}

// The same, as text, for the template below: JSON is CUE.
_stampText: json.Marshal({
	if _labelsGiven {
		labels: _labels
	}
	if _annotationsGiven {
		annotations: _annotations
	}
})

// Evaluated once for each object a chart renders. A workload gets them on
// its pod template too, where the pods take theirs from.
_stampTemplate: """
	patch: {
		metadata: \(_stampText)
		if context.resource.kind == "Deployment" || context.resource.kind == "StatefulSet" || context.resource.kind == "DaemonSet" || context.resource.kind == "Job" {
			spec: template: metadata: \(_stampText)
		}
		if context.resource.kind == "CronJob" {
			spec: jobTemplate: spec: template: metadata: \(_stampText)
		}
	}
	"""

// The postRender of one chart's component: the patch given for it, and the
// addon's template when there are labels or annotations to put on.
#postRender: {
	#given: {...}
	if #given.kustomize != _|_ {
		kustomize: #given.kustomize
	}
	// validation.cue refuses a template of one's own beside the addon's.
	if #given.cue != _|_ && !_stamps {
		cue: #given.cue
	}
	if _stamps {
		cue: template: _stampTemplate
	}
}

_postRenderGiven: *parameter.postRender | {}
_postRender: {
	crds:  #postRender & {#given: *_postRenderGiven.crds | {}}
	spire: #postRender & {#given: *_postRenderGiven.spire | {}}
}
