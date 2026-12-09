import "encoding/yaml"

"kustomize-json-patch": {
	attributes: {
		podDisruptive: false
	}
	description: "A list of JSON6902 patch to selected target"
	labels: {
		"ui-hidden": "true"
	}
	type: "trait"
}

template: {
	// Kustomization v1 takes each patch as a string, with its target beside it.
	// Keyed by the patch text, so the kustomize traits on one component add to each other's patches.
	patch: spec: {
		// +patchKey=patch
		patches: [for p in parameter.patchesJson {
			target: p.target
			patch:  yaml.Marshal(p.patch)
		}]
	}

	parameter: {
		// +usage=A list of JSON6902 patch.
		patchesJson: [...#jsonPatchItem]
	}

	// +usage=Contains a JSON6902 patch
	#jsonPatchItem: {
		target: #selector
		patch: [...{
			// +usage=operation to perform
			op: string | "add" | "remove" | "replace" | "move" | "copy" | "test"
			// +usage=operate path e.g. /foo/bar
			path: string
			// +usage=specify source path when op is copy/move
			from?: string
			// +usage=specify opraation value when op is test/add/replace
			value?: string
		}]
	}

	// +usage=Selector specifies a set of resources
	#selector: {
		group?:              string
		version?:            string
		kind?:               string
		namespace?:          string
		name?:               string
		annotationSelector?: string
		labelSelector?:      string
	}

}
