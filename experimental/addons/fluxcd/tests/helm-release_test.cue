import "vela/test"

_release: {
	definition: "../crates/fluxcd/v1alpha1/definitions/helm-release"
	context: {name: "podinfo", namespace: "apps"}
}

"a chart from a Helm repository, with a source of its own": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", version: "6.9.2", repoURL: "https://stefanprodan.github.io/podinfo"}
	expect: {
		output: {
			apiVersion: "helm.toolkit.fluxcd.io/v2"
			kind:       "HelmRelease"
			metadata: name: "podinfo"
			spec: {
				interval: "10m"
				chart: spec: {
					chart:   "podinfo"
					version: "6.9.2"
					sourceRef: {kind: "HelmRepository", name: "podinfo", namespace?: _|_}
					interval: "10m"
				}
				chartRef?: _|_
				install: {crds: "CreateReplace", remediation: retries: 3, createNamespace?: _|_}
				upgrade: {crds: "CreateReplace", remediation: retries: 3}
				values?:          _|_
				targetNamespace?: _|_
				suspend?:         _|_
			}
		}
		outputs: source: {
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "HelmRepository"
			metadata: name: "podinfo"
			spec: {url: "https://stefanprodan.github.io/podinfo", interval: "10m", secretRef?: _|_, type?: _|_}
		} @exact()
	}
}

"no version takes the newest chart": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo"}
	expect: output: spec: chart: spec: version: "*"
}

"a chart in an OCI registry becomes an OCIRepository of the chart's layer, named by chartRef": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", version: "6.9.2", repoURL: "oci://ghcr.io/stefanprodan/charts"}
	expect: {
		output: spec: {
			chartRef: {kind: "OCIRepository", name: "podinfo"}
			chart?: _|_
		}
		outputs: source: {
			apiVersion: "source.toolkit.fluxcd.io/v1"
			kind:       "OCIRepository"
			spec: {
				url: "oci://ghcr.io/stefanprodan/charts/podinfo"
				ref: {tag: "6.9.2"} @exact()
				layerSelector: {mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip", operation: "copy"}
			}
		}
	}
}

"an OCI chart's range follows by semver": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", version: "^6", repoURL: "oci://ghcr.io/stefanprodan/charts"}
	expect: outputs: source: spec: ref: {semver: "^6"} @exact()
}

"an OCI chart with no version follows every tag": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", repoURL: "oci://ghcr.io/stefanprodan/charts"}
	expect: outputs: source: spec: ref: {semver: "*"} @exact()
}

"credentials go on the source it adds": test.#ComponentRender & _release & {
	parameter: {chart: "app", repoURL: "https://charts.example.com", secretRef: "charts-creds"}
	expect: outputs: source: spec: secretRef: name: "charts-creds"
}

"a source you already have is named, and nothing else is made": test.#ComponentRender & _release & {
	parameter: {chart: "./charts/podinfo", sourceRef: {kind: "GitRepository", name: "platform", namespace: "flux-system"}}
	expect: {
		output: spec: chart: spec: {chart: "./charts/podinfo", sourceRef: {kind: "GitRepository", name: "platform", namespace: "flux-system"}}
		outputs: {} @exact()
	}
}

"an OCIRepository you already have is named by chartRef": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", sourceRef: {kind: "OCIRepository", name: "podinfo-chart"}}
	expect: {
		output: spec: {chartRef: {kind: "OCIRepository", name: "podinfo-chart"}, chart?: _|_}
		outputs: {} @exact()
	}
}

"values, values from, a target namespace and the rest pass through": test.#ComponentRender & _release & {
	parameter: {
		chart:   "podinfo"
		repoURL: "https://stefanprodan.github.io/podinfo"
		values: {replicaCount: 2, ingress: enabled: true}
		valuesFrom: [{kind: "Secret", name: "podinfo-values", valuesKey: "prod.yaml"}]
		targetNamespace: "web"
		createNamespace: true
		releaseName:     "podinfo-web"
		crds:            "Skip"
		retries:         5
		timeout:         "15m"
		dependsOn: ["redis"]
		suspend: true
	}
	expect: output: spec: {
		values: {replicaCount: 2, ingress: enabled: true}
		valuesFrom: [{kind: "Secret", name: "podinfo-values", valuesKey: "prod.yaml"}]
		targetNamespace:  "web"
		storageNamespace: "web"
		releaseName:      "podinfo-web"
		install: {crds: "Skip", createNamespace: true, remediation: retries: 5}
		upgrade: {crds: "Skip", remediation: retries: 5}
		timeout: "15m"
		dependsOn: [{name: "redis"}]
		suspend: true
	}
}

"refuses both a repoURL and a sourceRef": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo", sourceRef: name: "platform"}
	expect: error: =~"give the chart's repoURL or a sourceRef, not both"
}

"refuses neither": test.#ComponentRender & _release & {
	parameter: chart: "podinfo"
	expect: error: =~"give the chart's repoURL, or a sourceRef to a Flux source you already have"
}

"refuses credentials for a source it doesn't make": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", sourceRef: name: "platform", secretRef: "creds"}
	expect: error: =~"secretRef is for the repoURL's source"
}

"refuses a repoURL that is not https or oci": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", repoURL: "git@github.com:stefanprodan/podinfo"}
	expect: error: =~#"invalid value "git@github.com:stefanprodan/podinfo""#
}

"refuses an interval Flux can't read": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo", interval: "hourly"}
	expect: error: =~#"invalid value "hourly""#
}

"healthy once the release is Ready, with what Helm installed": test.#ComponentStatus & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo"}
	observed: {
		output: status: {
			conditions: [{type: "Ready", status: "True", reason: "InstallSucceeded", message: "Helm install succeeded for release apps/podinfo.v1 with chart podinfo@6.9.2"}]
			history: [{chartName: "podinfo", chartVersion: "6.9.2", appVersion: "6.9.2"}]
			storageNamespace:      "apps"
			lastAttemptedRevision: "6.9.2"
		}
		outputs: source: status: conditions: [{type: "Ready", status: "True"}]
	}
	expect: {
		healthy: true
		message: "Ready"
		details: {chart: "podinfo", version: "6.9.2", appVersion: "6.9.2", releaseNamespace: "apps", lastAttemptedRevision: "6.9.2"}
	}
}

"not healthy while its source fails, saying why": test.#ComponentStatus & _release & {
	parameter: {chart: "podinfo", repoURL: "https://charts.example.com"}
	observed: {
		output: status: conditions: [{type: "Ready", status: "False", reason: "SourceNotReady"}]
		outputs: source: status: conditions: [{type: "Ready", status: "False", reason: "Failed", message: "failed to fetch Helm repository index: 404"}]
	}
	expect: {healthy: false, message: "Source: failed to fetch Helm repository index: 404"}
}

"not healthy while Helm fails, with Flux's message": test.#ComponentStatus & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo"}
	observed: output: status: conditions: [{type: "Ready", status: "False", reason: "InstallFailed", message: "Helm install failed: timed out"}]
	expect: {healthy: false, message: "Helm install failed: timed out"}
}

"waiting for Flux before it reports": test.#ComponentStatus & _release & {
	parameter: {chart: "podinfo", repoURL: "https://stefanprodan.github.io/podinfo"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Flux"}
}

"a chart in an ExternalArtifact from an ArtifactGenerator is named whole, by chartRef": test.#ComponentRender & _release & {
	parameter: {chart: "podinfo", sourceRef: {kind: "ExternalArtifact", name: "podinfo-prod", namespace: "flux-system"}}
	expect: {
		output: spec: {
			chartRef: {kind: "ExternalArtifact", name: "podinfo-prod", namespace: "flux-system"} @exact()
			chart?: _|_
		}
		outputs: {} @exact()
	}
}
