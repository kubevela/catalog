import "encoding/yaml"

"kustomize-strategy-merge": {
	attributes: {
		podDisruptive: false
	}
	description: "A list of strategic merge to kustomize config"
	labels: {
		"ui-hidden": "true"
	}
	type: "trait"
}

template: {
	// Kustomization v1 takes each patch as a string; a strategic merge patch targets the object it names.
	// Keyed by the patch text, so the kustomize traits on one component add to each other's patches.
	patch: spec: {
		// +patchKey=patch
		patches: [for p in parameter.patchesStrategicMerge {patch: yaml.Marshal(p)}]
	}

	parameter: {
		// +usage=a list of strategicmerge, defined as inline yaml objects.
		patchesStrategicMerge: [...#nestedmap]
	}

	#nestedmap: {
		...
	}
}
