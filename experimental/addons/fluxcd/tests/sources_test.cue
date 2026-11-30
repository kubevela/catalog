import "vela/test"

_git: {
	definition: "../crates/fluxcd/v1alpha1/definitions/git-repository"
	context: {name: "platform", namespace: "flux-system"}
}

_oci: {
	definition: "../crates/fluxcd/v1alpha1/definitions/oci-repository"
	context: {name: "podinfo-chart", namespace: "apps"}
}

"a GitRepository on a branch": test.#ComponentRender & _git & {
	parameter: url: "ssh://git@github.com/acme/platform"
	expect: output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "GitRepository"
		metadata: name: "platform"
		spec: {url: "ssh://git@github.com/acme/platform", interval: "5m", ref: {branch: "main"} @exact(), secretRef?: _|_, ignore?: _|_}
	}
}

"a GitRepository takes the most precise ref, credentials and ignores": test.#ComponentRender & _git & {
	parameter: {url: "https://github.com/acme/platform", tag: "v1.2.0", semver: "^1", secretRef: "git-creds", ignore: "/docs\n"}
	expect: output: spec: {ref: {semver: "^1"} @exact(), secretRef: name: "git-creds", ignore: "/docs\n"}
}

"a GitRepository is healthy once Ready, with its revision": test.#ComponentStatus & _git & {
	parameter: url: "https://github.com/acme/platform"
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "stored artifact for revision 'main@sha1:abc'"}]
		artifact: {revision: "main@sha1:abc", lastUpdateTime: "2026-11-30T10:00:00Z"}
	}
	expect: {healthy: true, message: "Ready", details: {revision: "main@sha1:abc", updated: "2026-11-30T10:00:00Z"}}
}

"a GitRepository says why it isn't Ready": test.#ComponentStatus & _git & {
	parameter: url: "https://github.com/acme/platform"
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "GitOperationFailed", message: "authentication required"}]
	expect: {healthy: false, message: "authentication required"}
}

"an OCIRepository of manifests": test.#ComponentRender & _oci & {
	parameter: url: "oci://ghcr.io/stefanprodan/manifests/podinfo"
	expect: output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "OCIRepository"
		spec: {url: "oci://ghcr.io/stefanprodan/manifests/podinfo", interval: "5m", ref: {tag: "latest"} @exact(), layerSelector?: _|_, provider?: _|_}
	}
}

"an OCIRepository holding a Helm chart selects the chart's layer": test.#ComponentRender & _oci & {
	parameter: {url: "oci://ghcr.io/stefanprodan/charts/podinfo", semver: "^6", helmChart: true, provider: "aws"}
	expect: output: spec: {
		ref: {semver: "^6"} @exact()
		layerSelector: {mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip", operation: "copy"}
		provider: "aws"
	}
}

"an OCIRepository's digest wins": test.#ComponentRender & _oci & {
	parameter: {url: "oci://ghcr.io/a/b", tag: "v1", digest: "sha256:0000000000000000000000000000000000000000000000000000000000000000"}
	expect: output: spec: ref: {digest: "sha256:0000000000000000000000000000000000000000000000000000000000000000"} @exact()
}

"an OCIRepository refuses a URL that isn't oci://": test.#ComponentRender & _oci & {
	parameter: url: "https://ghcr.io/a/b"
	expect: error: =~#"invalid value "https://ghcr.io/a/b""#
}

"an OCIRepository is healthy once Ready": test.#ComponentStatus & _oci & {
	parameter: url: "oci://ghcr.io/a/b"
	observed: output: status: {conditions: [{type: "Ready", status: "True"}], artifact: revision: "latest@sha256:abc"}
	expect: {healthy: true, message: "Ready", details: revision: "latest@sha256:abc"}
}
