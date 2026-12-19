import "vela/test"

"installs each chart as its own helmchart component, in order, sharing the repository and version": test.#AddonRender & {
	addon: ".."
	expect: components: {
		"demo-crds": {
			type: "helmchart"
			properties: {
				chart: {source: "demo-crds-minimal", repoURL: "https://charts.example.com", version: "1.2.0"}
				release: {name: "demo-crds", namespace: "demo"}
				values: {}
			}
			dependsOn?: _|_
			inputs?:    _|_
		}
		demo: {
			type: "helmchart"
			dependsOn: ["demo-crds"]
			properties: {
				chart: {source: "demo", repoURL: "https://charts.example.com", version: "1.2.0"}
				release: {name: "demo", namespace: "demo"}
				values: replicaCount: 1
				healthStatus: [{resource: {kind: "Deployment", name: "demo-controller"}, condition: type: "Available"}]
			}
			inputs?: _|_
		}
	}
}

"keeps the CRDs of every chart when the vela installer uninstalls": test.#AddonRender & {
	addon: ".."
	expect: application: spec: {
		policies: [{
			name: "demo-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		}] @contains()
	}
}

"a chart added by a parameter joins the install and the keep rule": test.#AddonRender & {
	addon: ".."
	parameter: extra: true
	expect: {
		components: "demo-extra": {
			dependsOn: ["demo"]
			properties: {
				chart: source:   "demo-extra"
				release: name:   "demo-extra"
				values: enabled: true
			}
		}
		application: spec: {
			policies: [{
				name: "demo-keep-crds"
				properties: rules: [{selector: componentNames: ["demo-crds", "demo", "demo-extra"]}]
			}] @contains()
		}
	}
}

"a chart waiting for another is uninstalled before it, so its objects go while the controllers they need still run": test.#AddonRender & {
	addon: ".."
	parameter: extra: true
	expect: application: spec: policies: [{
		name: "demo-keep-crds"
		type: "garbage-collect"
		properties: order: "dependency"
	}] @contains()
}

"the uninstall keeps that order with keepCRDs false": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, keepCRDs: false}
	expect: application: spec: policies: [{
		name: "demo-gc-order"
		type: "garbage-collect"
		properties: {order: "dependency"} @exact()
	}] @contains()
}

"keepCRDs false drops the vela keep rule": test.#AddonRender & {
	addon: ".."
	parameter: keepCRDs: false
	expect: application: spec: {
		policies: [{name: "demo-keep-crds"}] @contains() @not()
	}
}

"values are keyed by chart, and win over what the addon sets": test.#AddonRender & {
	addon: ".."
	parameter: values: demo: {replicaCount: 3, extra: "x"}
	expect: components: {
		demo: properties: values: {replicaCount: 3, extra: "x"}
		"demo-crds": properties: values: {}
	}
}

"refuses a values key that is not a chart": test.#AddonRender & {
	addon: ".."
	parameter: values: replicaCount: 3
	expect: error: =~"values is keyed by chart on this addon: replicaCount is not one of demo-crds, demo"
}

"refuses releaseName, since there is no one release to name": test.#AddonRender & {
	addon: ".."
	parameter: releaseName: "mine"
	expect: error:          =~#"releaseName names one release, and this addon installs 2 charts \(demo-crds, demo\): leave it unset"#
}

"installs with Flux as a component per chart, the repository with the first, each waiting for the one before and keeping its CRDs": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: "demo-crds": {
		type:       "k8s-objects"
		dependsOn?: _|_
		properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "demo", namespace: "vela-system"}
			spec: url: "https://charts.example.com"
		}, {
			kind: "HelmRelease"
			metadata: {name: "demo-crds", namespace: "vela-system"}
			spec: {
				releaseName:     "demo-crds"
				targetNamespace: "demo"
				chart: spec: {chart: "demo-crds", version: "1.2.0", sourceRef: name: "demo"}
				dependsOn?: _|_
				values: {}
				postRenderers: [{kustomize: patches: [{
					target: kind: "CustomResourceDefinition"
					patch: =~"helm.sh/resource-policy: keep"
				}]}]
			}
		}] @exact()
	}
	expect: components: demo: {
		type: "k8s-objects"
		dependsOn: ["demo-crds"] @exact()
		properties: objects: [{
			kind: "HelmRelease"
			metadata: {name: "demo", namespace: "vela-system"}
			spec: {
				releaseName: "demo"
				chart: spec: {chart: "demo", sourceRef: name: "demo"}
				dependsOn: [{name: "demo-crds", namespace: "vela-system"}]
				values: replicaCount: 1
				postRenderers: [{kustomize: patches: [{
					target: kind: "CustomResourceDefinition"
					patch: =~"helm.sh/resource-policy: keep"
				}]}]
			}
		}] @exact()
	}
}

"keepCRDs false leaves every Flux chart without the keep post-renderer": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", keepCRDs: false}
	expect: components: {
		"demo-crds": properties: objects: [_, {
			metadata: name:       "demo-crds"
			spec: postRenderers?: _|_
		}]
		demo: properties: objects: [{
			metadata: name:       "demo"
			spec: postRenderers?: _|_
		}]
	}
}

"installs with Argo CD as an Application per chart, each with the finalizer, the next retrying until they exist": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", values: demo: replicaCount: 2}
	expect: components: "demo-crds": {
		type:       "k8s-objects"
		dependsOn?: _|_
		properties: objects: [{
			kind: "Application"
			metadata: {
				name:      "demo-crds"
				namespace: "argocd"
				finalizers: ["resources-finalizer.argocd.argoproj.io"]
			}
			spec: {
				source: {chart: "demo-crds", targetRevision: "1.2.0", helm: {releaseName: "demo-crds", values: "{}\n"}}
				syncPolicy: retry?: _|_
			}
		}] @exact()
	}
	expect: components: demo: {
		type: "k8s-objects"
		dependsOn: ["demo-crds"] @exact()
		properties: objects: [{
			kind: "Application"
			metadata: {
				name: "demo"
				finalizers: ["resources-finalizer.argocd.argoproj.io"]
			}
			spec: {
				source: {chart: "demo", helm: {releaseName: "demo", values: "replicaCount: 2\n"}}
				syncPolicy: retry: {limit: -1, backoff: {duration: "10s", factor: 2, maxDuration: "3m"}}
			}
		}] @exact()
	}
}

// A sync leaves the ignored fields as the controller wrote them, rather than applying the chart's over them.
"on Argo CD, a chart's ignoreDifferences go on its Application alone, which a sync then respects": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: "demo-crds": properties: objects: [{
		metadata: name: "demo-crds"
		spec: ignoreDifferences?: _|_
		spec: syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true"] @exact()
	}]
	expect: components: demo: properties: objects: [{
		metadata: name: "demo"
		spec: ignoreDifferences: [{
			group: "admissionregistration.k8s.io"
			kind:  "ValidatingWebhookConfiguration"
			jqPathExpressions: [".webhooks[]?.clientConfig.caBundle"]
		}]
		spec: syncPolicy: syncOptions: ["CreateNamespace=true", "ServerSideApply=true", "RespectIgnoreDifferences=true"] @exact()
	}]
}

"refuses ignoreDifferences on chart when the addon lists charts": test.#AddonRender & {
	addon: ".."
	parameter: fault: "ignore"
	expect: error:    =~"set ignoreDifferences on each chart in charts, not on chart"
}

// Argo CD deletes everything an Application applied when it goes but CRDs, so a CRDs chart with other objects in it
// leaves none of them behind to block a later install.
"on Argo CD a CRDs chart keeps the finalizer, with keepCRDs or without": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", keepCRDs: false}
	expect: components: "demo-crds": properties: objects: [{
		metadata: {name: "demo-crds", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
	}]
}

"one version range reaches every chart": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", version: "^1.2"}
	expect: components: {
		"demo-crds": properties: objects: [_, {spec: chart: spec: version: "^1.2"}]
		demo: properties: objects: [{spec: chart: spec: version: "^1.2"}]
	}
}

"the shared version checks still run once": test.#AddonRender & {
	addon: ".."
	parameter: version: "2.0.0"
	expect: error:      =~"version 2.0.0 is major 2: this addon has definitions for major 1"
}

"chartInstall false installs no chart": test.#AddonRender & {
	addon: ".."
	parameter: chartInstall: false
	expect: components: {
		"demo-crds"?: _|_
		demo?:        _|_
	}
}

"chartInstall false on flux or argo installs no chart and runs no install steps": test.#AddonRender & {
	addon:              ".."
	previousParameters: installWith: "argo"
	parameter: {chartInstall: false, installWith: "argo"}
	expect: {
		components: {
			"demo-crds"?: _|_
			demo?:        _|_
		}
		application: spec: workflow?: _|_
	}
}

"the migrations resolve a range against the addon's main chart": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	expect: application: spec: {
		components: [{
			name: =~"^migrate-pre-"
			properties: cmd: [_, _, _, _, _, "-target", "1.2.0", "-repo", "https://charts.example.com", "-chart", "demo", _, _, _, _, _, _]
		}] @contains()
	}
}

"the install deploy step deploys every chart, and the addon's own components beside them": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	expect: application: spec: {
		policies: [{
			name: "demo-install"
			properties: selector: ["demo-crds", "demo", "demo-class", "demo-migrate"]
		}] @contains()
	}
}

"refuses an after that names no earlier chart": test.#AddonRender & {
	addon: ".."
	parameter: fault: "after"
	expect: error:    =~"chart demo-early waits for demo-late, which is not an earlier chart"
}

"refuses a chart listed twice": test.#AddonRender & {
	addon: ".."
	parameter: fault: "duplicate"
	expect: error:    =~"chart demo is listed twice"
}

"refuses a chart.source that is none of the charts": test.#AddonRender & {
	addon: ".."
	parameter: fault: "source"
	expect: error:    =~"chart.source nowhere must be one of the charts' sources"
}

"refuses a crdNames entry that is not a CRD's name": test.#AddonRender & {
	addon: ".."
	parameter: fault: "crdName"
	expect: error:    =~"crdNames: Demos is not a CRD's name, <plural>.<group> in lower case"
}

"refuses _install.values beside charts": test.#AddonRender & {
	addon: ".."
	parameter: fault: "values"
	expect: error:    =~"set each chart's values on its entry in charts, not in _install.values"
}

"the vela installer gets each OCI chart as one reference, its own source joined onto the repository": test.#AddonRender & {
	addon: ".."
	parameter: chart: repoURL: "oci://registry.example.com/charts/"
	expect: components: {
		"demo-crds": properties: chart: {source: "oci://registry.example.com/charts/demo-crds-minimal", version: "1.2.0", repoURL?: _|_}
		demo: properties: chart: {source: "oci://registry.example.com/charts/demo", version: "1.2.0", repoURL?: _|_}
	}
}

"Flux keeps an OCI repository and the chart names apart": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", chart: repoURL: "oci://registry.example.com/charts"}
	expect: components: {
		"demo-crds": properties: objects: [{
			spec: {url: "oci://registry.example.com/charts", type: "oci"}
		}, {spec: chart: spec: chart: "demo-crds"}]
		demo: properties: objects: [{spec: chart: spec: chart: "demo"}]
	}
}

"Argo CD reads each OCI chart as one reference, at the chart's root": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", chart: repoURL: "oci://registry.example.com/charts/"}
	expect: components: {
		"demo-crds": properties: objects: [{
			spec: source: {repoURL: "oci://registry.example.com/charts/demo-crds", path: ".", chart?: _|_, targetRevision: "1.2.0"}
		}]
		demo: properties: objects: [{spec: source: {repoURL: "oci://registry.example.com/charts/demo", path: ".", chart?: _|_, targetRevision: "1.2.0"}}]
	}
}

"Argo CD keeps an HTTP repository and the chart name apart": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "argo"
	expect: components: "demo-crds": properties: objects: [{
		spec: source: {repoURL: "https://charts.example.com", chart: "demo-crds", path?: _|_}
	}]
}

"skipCRDs installs that chart without its crds/ with the vela installer, and only that chart": test.#AddonRender & {
	addon: ".."
	parameter: extra: true
	expect: components: {
		"demo-extra": properties: options: includeCRDs: false
		demo: properties: options?:        _|_
		"demo-crds": properties: options?: _|_
	}
}

"skipCRDs has Flux skip that chart's CRDs on install and upgrade": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", extra: true}
	expect: components: {
		"demo-crds": properties: objects: [_, {
			metadata: name: "demo-crds"
			spec: {install: crds: "CreateReplace", upgrade: crds: "CreateReplace"}
		}]
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: {install: crds: "Skip", upgrade: crds: "Skip"}
		}]
	}
}

"skipCRDs has Argo CD skip that chart's CRDs": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", extra: true}
	expect: components: {
		"demo-crds": properties: objects: [{
			metadata: name: "demo-crds"
			spec: source: helm: skipCrds?: _|_
		}]
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: source: helm: skipCrds: true
		}]
	}
}

// Both names are pinned: a change to the Job's spec moves both, and they must still differ.
"the pre Job's name hashes its spec, the migrations and the version": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	expect: application: spec: policies: [{name: "demo-migrate-pre", properties: selector: [_, _, "migrate-pre-cae79be618"]}] @contains()
}

"a changed migration renames the pre Job, so an upgrade at the same version runs it": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	parameter: fault: "entry"
	expect: application: spec: policies: [{name: "demo-migrate-pre", properties: selector: [_, _, "migrate-pre-b94b4a7d27"]}] @contains()
}

"switching from argo to vela hands each chart's release over, on the clusters the topology places them on": test.#AddonRender & {
	addon: ".."
	previousParameters: installWith: "argo"
	expect: application: spec: workflow: steps: [_, {
		name: "install-handover"
		properties: {check: "handover", from: "argo", installWith: "vela", charts: [{name: "demo-crds", release: "demo-crds"}, {name: "demo", release: "demo"}], policies: ["deploy-demo"]}
	}, ...]
}

// Leaving vela, the clean-up deletes the new installer's own HelmRepository and HelmReleases by name, and lets go of
// everything else the helmchart components applied, a chart's own HelmReleases included.
"switching from vela to flux deletes only the installer's own objects in the components named for the charts": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: application: spec: policies: [{
		name: "demo-gc-order"
		properties: order: "dependency"
		properties: rules: [
			{@exact(), selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["HelmRepository"], resourceNames: ["demo"]} @exact(), strategy: "onAppUpdate", propagation: "cascading"},
			{@exact(), selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["HelmRelease"], resourceNames: ["demo-crds", "demo"]} @exact(), strategy: "onAppUpdate", propagation: "cascading"},
			// The vela installer's record of each release, which nothing else reads and would block its next install.
			{@exact(), selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["ConfigMap"], resourceNames: ["demo-crds-helm-release", "demo-helm-release"]} @exact(), strategy: "onAppUpdate", propagation: "cascading"},
			{@exact(), selector: {componentNames: ["demo-crds", "demo"]} @exact(), strategy: "onAppUpdate", propagation: "orphan"},
		] @exact()
	}] @contains()
}

"a chart on its own release line installs at its own version, on the vela installer": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, extraVersion: "0.4.0"}
	expect: components: {
		"demo-extra": properties: chart: {source: "demo-extra", version: "0.4.0"}
		demo: properties: chart: version: "1.2.0"
	}
}

"a chart's own version reaches its HelmRelease alone, with Flux": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", extra: true, extraVersion: "0.4.0"}
	expect: components: {
		"demo-crds": properties: objects: [_, {spec: chart: spec: version: "1.2.0"}]
		demo: properties: objects: [{spec: chart: spec: version: "1.2.0"}]
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: chart: spec: version: "0.4.0"
		}]
	}
}

"a chart's own version reaches its Argo CD Application alone": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", extra: true, extraVersion: "0.4.0"}
	expect: components: {
		"demo-crds": properties: objects: [{spec: source: targetRevision: "1.2.0"}]
		demo: properties: objects: [{spec: source: targetRevision: "1.2.0"}]
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: source: targetRevision: "0.4.0"
		}]
	}
}

// The record's release is missing until the pre phase passes, and KubeVela fails a step on a healthy component's missing
// output, after ten tries: so a step makes the record, and the pre phase, waiting on its Job, leaves it out.
"on an upgrade from an earlier version, the pre phase waits on its Job alone, the record made a step before": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.1.0"
	expect: application: spec: {
		components: [{
			name: =~"^migrate-pre-[0-9a-f]{10}$"
			dependsOn: ["demo-migrate-access", "demo-migrations"] @exact()
		}] @contains()
		policies: [{name: "demo-migrate-pre", properties: selector: ["demo-migrate-access", "demo-migrations", =~"^migrate-pre-"] @exact()}] @contains()
		workflow: steps: [{name: "migrate-record", type: "two-charts-install-check", properties: {check: "record", installWith: "vela", namespace: "demo", charts: [], record: "demo-migrate", policies: ["deploy-demo"]} @exact()}] @contains()
	}
}

"with the release seeded, the pre phase applies the record before its Job, as it always has": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	parameter: migration: attach: ["mine"]
	expect: application: spec: {
		components: [{
			name: =~"^migrate-pre-[0-9a-f]{10}$"
			dependsOn: ["demo-migrate-access", "demo-migrations", "demo-migrate"] @exact()
		}, {name: "demo-migrate", properties: objects: [{data: release: "demo"}]}] @contains()
		policies: [{name: "demo-migrate-pre", properties: selector: ["demo-migrate-access", "demo-migrations", "demo-migrate", =~"^migrate-pre-"] @exact()}] @contains()
		workflow: steps: [{name: "migrate-record"}] @contains() @not()
	}
}

"a chart from a repository of its own installs from it on the vela installer, the others from the addon's": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, extraRepo: "https://extra.example.com/charts"}
	expect: components: {
		"demo-extra": properties: chart: {source: "demo-extra", repoURL: "https://extra.example.com/charts", version: "0.3.1"}
		demo: properties: chart: repoURL:        "https://charts.example.com"
		"demo-crds": properties: chart: repoURL: "https://charts.example.com"
	}
}

"a chart from an OCI repository of its own is one reference on the vela installer, beside HTTP ones": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, extraRepo: "oci://registry.example.com/extra/"}
	expect: components: {
		"demo-extra": properties: chart: {source: "oci://registry.example.com/extra/demo-extra", version: "0.3.1", repoURL?: _|_}
		demo: properties: chart: {source: "demo", repoURL: "https://charts.example.com"}
	}
}

"the chart.repoURL mirror moves the addon's repository alone, not a chart's own": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, extraRepo: "https://extra.example.com/charts", chart: repoURL: "https://mirror.example.com"}
	expect: components: {
		"demo-extra": properties: chart: repoURL: "https://extra.example.com/charts"
		demo: properties: chart: repoURL:         "https://mirror.example.com"
	}
}

"Flux gets a HelmRepository per repository, each in the component of the first chart from it, and each HelmRelease the one it comes from": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", extra: true, extraRepo: "oci://registry.example.com/extra"}
	expect: components: {
		"demo-crds": properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "demo", namespace: "vela-system"}
			spec: {url: "https://charts.example.com", type?: _|_}
		}, {
			metadata: name: "demo-crds"
			spec: chart: spec: sourceRef: {kind: "HelmRepository", name: "demo", namespace: "vela-system"}
		}] @exact()
		demo: properties: objects: [{
			metadata: name: "demo"
			spec: chart: spec: sourceRef: name: "demo"
		}] @exact()
		"demo-extra": properties: objects: [{
			kind: "HelmRepository"
			metadata: {name: "demo-extra", namespace: "vela-system"}
			spec: {url: "oci://registry.example.com/extra", interval: "1h", type: "oci"}
		}, {
			metadata: name: "demo-extra"
			spec: chart: spec: {chart: "demo-extra", version: "0.3.1", sourceRef: name: "demo-extra"}
		}] @exact()
	}
}

"Flux keeps one HelmRepository when a chart names the addon's own repository": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", extra: true, extraRepo: "https://charts.example.com"}
	expect: components: {
		"demo-crds": properties: objects: [{kind: "HelmRepository", metadata: name: "demo"}, {kind: "HelmRelease"}] @exact()
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: chart: spec: sourceRef: name: "demo"
		}] @exact()
	}
}

"Argo CD installs a chart from its own repository": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", extra: true, extraRepo: "https://extra.example.com/charts"}
	expect: components: {
		"demo-crds": properties: objects: [{spec: source: repoURL: "https://charts.example.com"}]
		demo: properties: objects: [{spec: source: repoURL: "https://charts.example.com"}]
		"demo-extra": properties: objects: [{
			metadata: name: "demo-extra"
			spec: source: {repoURL: "https://extra.example.com/charts", chart: "demo-extra", targetRevision: "0.3.1"}
		}]
	}
}

"Argo CD reads a chart's own OCI repository as one reference": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "argo", extra: true, extraRepo: "oci://registry.example.com/extra/"}
	expect: components: "demo-extra": properties: objects: [{
		spec: source: {repoURL: "oci://registry.example.com/extra/demo-extra", path: ".", chart?: _|_}
	}]
}

"the owners step gets a chart's own repository on that chart alone": test.#AddonRender & {
	addon: ".."
	parameter: {extra: true, extraRepo: "https://extra.example.com/charts"}
	expect: application: spec: workflow: steps: [{
		name: "install-owners"
		properties: {
			repoURL: "https://charts.example.com"
			charts: [{name: "demo-crds", repoURL?: _|_}, {name: "demo", repoURL?: _|_}, {name: "demo-extra", repoURL: "https://extra.example.com/charts"}]
		}
	}, ...]
}

"leaving vela for flux deletes every HelmRepository the addon made, by name": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: {installWith: "flux", extra: true, extraRepo: "https://extra.example.com/charts"}
	expect: application: spec: policies: [{
		name: "demo-gc-order"
		properties: rules: [
			{selector: {resourceTypes: ["HelmRepository"], resourceNames: ["demo", "demo-extra"] @exact()}},
			...,
		]
	}] @contains()
}


for w in ["flux", "argo"] {
	"on \(w), a chart waiting for another is uninstalled before it, as on the vela installer": test.#AddonRender & {
		addon: ".."
		parameter: {installWith: w, extra: true}
		expect: {
			components: {
				"demo-crds": dependsOn?: _|_
				demo: dependsOn: ["demo-crds"] @exact()
				"demo-extra": dependsOn: ["demo"] @exact()
			}
			application: spec: policies: [{
				name: "demo-gc-order"
				type: "garbage-collect"
				properties: {order: "dependency"} @exact()
			}] @contains()
		}
	}
}

for w in ["flux", "argo"] {
	"on \(w), every chart is a component of its own, named for the chart, in the charts' order": test.#AddonRender & {
		addon: ".."
		parameter: {installWith: w, extra: true}
		expect: application: spec: components: [{name: "demo-crds"}, {name: "demo"}, {name: "demo-extra"}, ...]
	}
}

"a chart reads values from a Secret in vela-system, and waits for a component of the addon's, on the vela installer": test.#AddonRender & {
	addon: ".."
	parameter: fromSecret: true
	expect: components: demo: {
		dependsOn: ["demo-crds", "demo-class"] @exact()
		properties: valuesFrom: [{kind: "Secret", name: "demo-values", namespace: "vela-system", key: "values.yaml"}]
	}
}

"Flux reads a chart's values from a Secret beside its HelmRelease, and its component waits for the addon's": test.#AddonRender & {
	addon: ".."
	parameter: {fromSecret: true, installWith: "flux"}
	expect: components: demo: {
		dependsOn: ["demo-crds", "demo-class"] @exact()
		properties: objects: [{
			metadata: name: "demo"
			spec: valuesFrom: [{kind: "Secret", name: "demo-values", valuesKey: "values.yaml"}]
		}]
	}
}

"Argo CD waits for the component, and reads no Secret: the addon writes those values itself": test.#AddonRender & {
	addon: ".."
	parameter: {fromSecret: true, installWith: "argo"}
	expect: components: demo: {
		dependsOn: ["demo-crds", "demo-class"] @exact()
		properties: objects: [{metadata: name: "demo", spec: source: helm: valuesFrom?: _|_}]
	}
}

"a chart reads no Secret unless it says so": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: components: demo: properties: objects: [{spec: valuesFrom?: _|_}]
}

// A vela install's keep rule records the charts' CRDs in the root ResourceTracker, which outlives the switch and which
// KubeVela re-applies from on every reconcile. Off vela, Flux or Argo CD own those CRDs.
"off vela, KubeVela leaves the CRDs a vela install recorded to the installer that now owns them": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "vela"
	parameter: installWith:          "flux"
	expect: application: spec: policies: [{
		name: "demo-installed-crds"
		type: "read-only"
		properties: {rules: [{selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["CustomResourceDefinition"]} @exact()}] @exact()} @exact()
	}] @contains()
}

"on argo too, and on every later upgrade, as the root tracker keeps the record": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "argo"
	parameter: installWith:          "argo"
	expect: application: spec: policies: [{name: "demo-installed-crds", type: "read-only"}] @contains()
}

"on vela the charts' CRDs stay KubeVela's to apply": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{type: "read-only"}] @contains() @not()
}

"with chartInstall false nothing is left to own the CRDs, and nothing is held": test.#AddonRender & {
	addon: ".."
	parameter: {installWith: "flux", chartInstall: false}
	expect: application: spec: policies: [{type: "read-only"}] @contains() @not()
}

// The helmchart component's record of each release, <release>-helm-release, can outlive the Application that made it
// (a disable after a switch away, or a keep rule of the addon's), and KubeVela refuses to apply over an object no
// Application owns. Nothing but the vela installer reads it, so every vela install takes its own over.
"every vela install takes over the record of each release it makes, by name": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{
		name: "demo-take-over"
		type: "take-over"
		properties: {rules: [{selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["ConfigMap"], resourceNames: ["demo-crds-helm-release", "demo-helm-release"]} @exact()}] @exact()} @exact()
	}] @contains()
}

"a switch to vela takes over the release's objects as well": test.#AddonRender & {
	addon:           ".."
	previousVersion: "1.0.0"
	previousParameters: installWith: "argo"
	expect: application: spec: policies: [{
		name: "demo-take-over"
		properties: {rules: [
			{selector: {componentNames: ["demo-crds", "demo"], resourceTypes: ["ConfigMap"], resourceNames: ["demo-crds-helm-release", "demo-helm-release"]} @exact()},
			{selector: {componentNames: ["demo-crds", "demo"]} @exact()},
		] @exact()} @exact()
	}] @contains()
}

"off vela nothing is taken over": test.#AddonRender & {
	addon: ".."
	parameter: installWith: "flux"
	expect: application: spec: policies: [{type: "take-over"}] @contains() @not()
}

// A keep rule holds what it matches in the root ResourceTracker, which KubeVela re-applies from. The helmchart component
// records each release's Helm Secrets there as empty copies, so once Helm, or a switch to Argo CD, removes a revision's
// Secret, KubeVela makes it again with no release in it and no owner label Helm lists by, and Helm's next install of the
// release fails on "release: already exists".
for f in ["keepChart", "keepSecrets", "keepRecord"] {
	"refuses a keep rule of the addon's that would hold a chart's Helm release Secrets (\(f))": test.#AddonRender & {
		addon: ".."
		parameter: fault: f
		expect: error:    =~"garbage-collect policy demo-keep keeps the Helm release Secrets of chart demo"
	}
}

"a keep rule of the addon's that leaves the release Secrets out is no obstacle, nor one on another component": test.#AddonRender & {
	addon: ".."
	expect: application: spec: policies: [{name: "demo-keep"}] @contains()
}

"off vela no chart makes Helm release Secrets for a keep rule to hold": test.#AddonRender & {
	addon: ".."
	parameter: {fault: "keepChart", installWith: "flux"}
	expect: application: spec: policies: [{name: "demo-keep"}] @contains()
}
