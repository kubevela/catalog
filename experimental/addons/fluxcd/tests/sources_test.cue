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

_helmRepo: {
	definition: "../crates/fluxcd/v1alpha1/definitions/helm-repository"
	context: {name: "podinfo", namespace: "apps"}
}

_bucket: {
	definition: "../crates/fluxcd/v1alpha1/definitions/bucket"
	context: {name: "manifests", namespace: "apps"}
}

"a HelmRepository over https": test.#ComponentRender & _helmRepo & {
	parameter: url: "https://stefanprodan.github.io/podinfo"
	expect: output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "HelmRepository"
		metadata: name: "podinfo"
		spec: {
			url:              "https://stefanprodan.github.io/podinfo"
			interval:         "5m"
			type?:            _|_
			provider?:        _|_
			secretRef?:       _|_
			certSecretRef?:   _|_
			passCredentials?: _|_
			suspend?:         _|_
		}
	}
}

"a HelmRepository over https with credentials it passes to the chart's host": test.#ComponentRender & _helmRepo & {
	parameter: {url: "https://charts.example.com", secretRef: "chart-creds", certSecretRef: "chart-ca", passCredentials: true, interval: "1h"}
	expect: output: spec: {interval: "1h", secretRef: name: "chart-creds", certSecretRef: name: "chart-ca", passCredentials: true}
}

"an oci:// HelmRepository is of type oci, with a cloud identity": test.#ComponentRender & _helmRepo & {
	parameter: {url: "oci://ghcr.io/stefanprodan/charts", provider: "gcp"}
	expect: output: spec: {url: "oci://ghcr.io/stefanprodan/charts", type: "oci", provider: "gcp"}
}

"a HelmRepository refuses a cloud identity over https": test.#ComponentRender & _helmRepo & {
	parameter: {url: "https://charts.example.com", provider: "aws"}
	expect: error: =~"provider signs in to an OCI registry: give an oci:// url"
}

"a HelmRepository refuses passing credentials on from an OCI registry": test.#ComponentRender & _helmRepo & {
	parameter: {url: "oci://ghcr.io/a", passCredentials: true}
	expect: error: =~"passCredentials is for an https repository"
}

"a HelmRepository refuses a URL that isn't https or oci": test.#ComponentRender & _helmRepo & {
	parameter: url: "ghcr.io/a"
	expect: error:  =~#"invalid value "ghcr.io/a""#
}

"a HelmRepository over https is healthy once Ready, with its index revision": test.#ComponentStatus & _helmRepo & {
	parameter: url: "https://stefanprodan.github.io/podinfo"
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded", message: "stored artifact: revision 'sha256:abc'"}]
		artifact: {revision: "sha256:abc", lastUpdateTime: "2026-11-30T10:00:00Z"}
	}
	expect: {healthy: true, message: "Ready", details: {revision: "sha256:abc", updated: "2026-11-30T10:00:00Z"}}
}

"a HelmRepository over https says why it isn't Ready": test.#ComponentStatus & _helmRepo & {
	parameter: url: "https://charts.example.com"
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "IndexationFailed", message: "failed to fetch index: 404"}]
	expect: {healthy: false, message: "failed to fetch index: 404"}
}

"an oci:// HelmRepository is healthy as it stands, since Flux has nothing to fetch for it": test.#ComponentStatus & _helmRepo & {
	parameter: url: "oci://ghcr.io/stefanprodan/charts"
	observed: output: status: {}
	expect: {healthy: true, message: "Ready: an OCI registry is read when a HelmRelease pulls a chart from it", details: registry: "oci://ghcr.io/stefanprodan/charts"}
}

"a Bucket on S3-compatible storage": test.#ComponentRender & _bucket & {
	parameter: {bucketName: "manifests", endpoint: "minio.minio.svc:9000", insecure: true, secretRef: "minio-creds"}
	expect: output: {
		apiVersion: "source.toolkit.fluxcd.io/v1"
		kind:       "Bucket"
		metadata: name: "manifests"
		spec: {
			bucketName: "manifests"
			endpoint:   "minio.minio.svc:9000"
			interval:   "5m"
			insecure:   true
			secretRef: name: "minio-creds"
			provider?: _|_
			region?:   _|_
			prefix?:   _|_
			ignore?:   _|_
		}
	}
}

"a Bucket on a cloud provider, with a region, prefix and ignores": test.#ComponentRender & _bucket & {
	parameter: {bucketName: "acme-manifests", endpoint: "s3.amazonaws.com", provider: "aws", region: "eu-west-1", prefix: "prod/", ignore: "*.md\n"}
	expect: output: spec: {provider: "aws", region: "eu-west-1", prefix: "prod/", ignore: "*.md\n", insecure?: _|_, secretRef?: _|_}
}

"a Bucket refuses an endpoint with a scheme": test.#ComponentRender & _bucket & {
	parameter: {bucketName: "b", endpoint: "https://s3.amazonaws.com"}
	expect: error: =~#"invalid value "https://s3.amazonaws.com""#
}

"a Bucket is healthy once Ready, with its revision": test.#ComponentStatus & _bucket & {
	parameter: {bucketName: "b", endpoint: "s3.amazonaws.com"}
	observed: output: status: {
		conditions: [{type: "Ready", status: "True", reason: "Succeeded"}]
		artifact: {revision: "sha256:def", lastUpdateTime: "2026-11-30T10:00:00Z"}
	}
	expect: {healthy: true, message: "Ready", details: {revision: "sha256:def", updated: "2026-11-30T10:00:00Z"}}
}

"a Bucket says why it isn't Ready": test.#ComponentStatus & _bucket & {
	parameter: {bucketName: "b", endpoint: "s3.amazonaws.com"}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "BucketOperationFailed", message: "bucket 'b' not found"}]
	expect: {healthy: false, message: "bucket 'b' not found"}
}
