import "vela/test"

_imageRepo: {
	definition: "../crates/fluxcd/v1alpha1/definitions/image-repository"
	context: {name: "podinfo", namespace: "apps"}
}

"an ImageRepository scanning a public image": test.#ComponentRender & _imageRepo & {
	parameter: image: "ghcr.io/stefanprodan/podinfo"
	expect: output: {
		apiVersion: "image.toolkit.fluxcd.io/v1"
		kind:       "ImageRepository"
		metadata: name: "podinfo"
		spec: {
			image:    "ghcr.io/stefanprodan/podinfo"
			interval: "5m"
			provider?:      _|_
			secretRef?:     _|_
			certSecretRef?: _|_
			exclusionList?: _|_
			suspend?:       _|_
		}
	}
}

"an ImageRepository with credentials, a cloud identity and tags left out": test.#ComponentRender & _imageRepo & {
	parameter: {image: "123456789012.dkr.ecr.eu-west-1.amazonaws.com/podinfo", provider: "aws", exclusionList: ["^.*\\.sig$", "-rc"], interval: "1h"}
	expect: output: spec: {provider: "aws", exclusionList: ["^.*\\.sig$", "-rc"], interval: "1h"}
}

"an ImageRepository with a pull Secret and a CA": test.#ComponentRender & _imageRepo & {
	parameter: {image: "registry.example.com/team/app", secretRef: "regcred", certSecretRef: "registry-ca"}
	expect: output: spec: {secretRef: name: "regcred", certSecretRef: name: "registry-ca"}
}

"an ImageRepository refuses an image with a tag": test.#ComponentRender & _imageRepo & {
	parameter: image: "ghcr.io/stefanprodan/podinfo:6.9.2"
	expect: error: =~#"invalid value "ghcr.io/stefanprodan/podinfo:6.9.2""#
}

"an ImageRepository refuses a URL": test.#ComponentRender & _imageRepo & {
	parameter: image: "https://ghcr.io/stefanprodan/podinfo"
	expect: error: =~#"invalid value "https://ghcr.io/stefanprodan/podinfo""#
}


"an ImageRepository is healthy once Ready, with what it scanned": test.#ComponentStatus & _imageRepo & {
	parameter: image: "ghcr.io/stefanprodan/podinfo"
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "successful scan: found 42 tags"}]
		canonicalImageName: "ghcr.io/stefanprodan/podinfo"
		lastScanResult: {tagCount: 42, scanTime: "2026-11-30T10:00:00Z", latestTags: ["6.9.2", "6.9.1"]}
	}
	expect: {healthy: true, message: "Ready", details: {image: "ghcr.io/stefanprodan/podinfo", tags: "42", scanned: "2026-11-30T10:00:00Z"}}
}

"an ImageRepository says why it isn't Ready, Stalled first": test.#ComponentStatus & _imageRepo & {
	parameter: image: "ghcr.io/a/b"
	observed: output: status: conditions: [
		{type: "Ready", status: "False", reason: "ReadOperationFailed", message: "GET https://ghcr.io/v2/a/b/tags/list: UNAUTHORIZED"},
		{type: "Stalled", status: "True", reason: "InvalidExclusionPattern", message: "invalid regex"},
	]
	expect: {healthy: false, message: "Stalled: invalid regex"}
}

"an ImageRepository waits for Flux before it reports": test.#ComponentStatus & _imageRepo & {
	parameter: image: "ghcr.io/a/b"
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Flux"}
}
