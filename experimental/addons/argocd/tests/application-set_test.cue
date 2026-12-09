import "vela/test"

_appset: {
	definition: "../crates/argocd/v1alpha1/definitions/application-set"
	context: {name: "apps", namespace: "team-a"}
}

_dirs: git: {repoURL: "https://github.com/argoproj/argocd-example-apps", directories: [{path: "apps/*"}]}

_tmpl: {
	name:    "{{.path.basename}}"
	repoURL: "https://github.com/argoproj/argocd-example-apps"
	path:    "{{.path.path}}"
	destination: namespace: "{{.path.basename}}"
}

"one Application per Git directory, the Go template passed through as written": test.#ComponentRender & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	expect: output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "ApplicationSet"
		metadata: {name: "apps", namespace: "argocd"}
		spec: {
			goTemplate: true
			goTemplateOptions: ["missingkey=error"]
			generators: [{git: {
				repoURL:  "https://github.com/argoproj/argocd-example-apps"
				revision: "HEAD"
				directories: [{path: "apps/*", exclude: false}]
				files?: _|_
			}}]
			template: {
				metadata: {name: "{{.path.basename}}", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
				spec: {
					project: "default"
					source: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "{{.path.path}}", targetRevision: "HEAD", chart?: _|_, helm?: _|_}
					destination: {namespace: "{{.path.basename}}", server: "https://kubernetes.default.svc", name?: _|_}
					syncPolicy: {automated: {prune: true, selfHeal: true}, syncOptions: ["CreateNamespace=true"]}
				}
			}
			syncPolicy?: _|_
		}
	}
}

"a list, without Go templates": test.#ComponentRender & _appset & {
	parameter: {
		generators: [{list: elements: [{cluster: "edge", url: "https://10.0.0.1:6443"}]}]
		goTemplate: false
		template: {
			name:    "guestbook-{{cluster}}"
			repoURL: "https://github.com/argoproj/argocd-example-apps"
			path:    "guestbook"
			destination: {namespace: "guestbook", server: "{{url}}"}
		}
	}
	expect: output: spec: {
		goTemplate:         false
		goTemplateOptions?: _|_
		generators: [{list: elements: [{cluster: "edge", url: "https://10.0.0.1:6443"}]}]
		template: {
			metadata: name: "guestbook-{{cluster}}"
			spec: destination: {namespace: "guestbook", server: "{{url}}"}
		}
	}
}

"every labelled cluster crossed with Git files, a chart per pair, preserved on deletion": test.#ComponentRender & _appset & {
	parameter: {
		generators: [{matrix: generators: [
			{clusters: matchLabels: env: "prod"},
			{git: {repoURL: "https://github.com/my-org/config", revision: "main", files: [{path: "apps/*.json"}]}},
		]}]
		template: {
			name:           "{{.app}}-{{.name}}"
			repoURL:        "oci://ghcr.io/stefanprodan/charts"
			chart:          "podinfo"
			targetRevision: "6.9.2"
			helm: values: replicaCount: 2
			destination: {namespace: "{{.app}}", name: "{{.name}}"}
			project:  "team-a"
			autoSync: false
			cascade:  false
		}
		preserveResourcesOnDeletion: true
		applicationsSync:            "create-update"
	}
	expect: output: spec: {
		generators: [{matrix: generators: [
			{clusters: selector: matchLabels: env: "prod"},
			{git: {repoURL: "https://github.com/my-org/config", revision: "main", files: [{path: "apps/*.json", exclude: false}], directories?: _|_}},
		]}]
		template: {
			metadata: {name: "{{.app}}-{{.name}}", finalizers?: _|_}
			spec: {
				project: "team-a"
				source: {repoURL: "oci://ghcr.io/stefanprodan/charts/podinfo", path: ".", targetRevision: "6.9.2", helm: values: "replicaCount: 2\n"}
				destination: {namespace: "{{.app}}", name: "{{.name}}", server?: _|_}
				syncPolicy: {automated?: _|_, syncOptions: ["CreateNamespace=true"]}
			}
		}
		syncPolicy: {preserveResourcesOnDeletion: true, applicationsSync: "create-update"}
	}
}

"every cluster when no labels are given": test.#ComponentRender & _appset & {
	parameter: {
		generators: [{clusters: {}}]
		template: {name: "{{.name}}", repoURL: _tmpl.repoURL, path: "guestbook", destination: server: "{{.server}}"}
	}
	expect: output: spec: generators: [{clusters: {selector?: _|_}}]
}

"refuses a generator of two kinds": test.#ComponentRender & _appset & {
	parameter: {generators: [_dirs & {clusters: {}}], template: _tmpl}
	expect: error: =~"generator 1: give one of list, git, clusters or matrix"
}

"refuses an empty generator": test.#ComponentRender & _appset & {
	parameter: {generators: [{}], template: _tmpl}
	expect: error: =~"generator 1: give one of list, git, clusters or matrix"
}

"refuses a matrix of three": test.#ComponentRender & _appset & {
	parameter: {generators: [{matrix: generators: [_dirs, {clusters: {}}, {list: elements: [{a: "b"}]}]}], template: _tmpl}
	expect: error: =~"generator 1: a matrix takes exactly two generators"
}

"refuses a matrix inside a matrix": test.#ComponentRender & _appset & {
	parameter: {generators: [{matrix: generators: [_dirs, {matrix: generators: [_dirs, _dirs]}]}], template: _tmpl}
	expect: error: =~"matrix: field not allowed"
}

"refuses git with neither directories nor files": test.#ComponentRender & _appset & {
	parameter: {generators: [{git: repoURL: "https://github.com/my-org/config"}], template: _tmpl}
	expect: error: =~"generator 1: git takes directories or files"
}

"refuses git with both directories and files": test.#ComponentRender & _appset & {
	parameter: {generators: [{git: {repoURL: "https://github.com/my-org/config", directories: [{path: "a"}], files: [{path: "b.json"}]}}], template: _tmpl}
	expect: error: =~"generator 1: git takes directories or files, not both"
}

"refuses git in a matrix with neither directories nor files": test.#ComponentRender & _appset & {
	parameter: {generators: [{matrix: generators: [{clusters: {}}, {git: repoURL: "https://github.com/my-org/config"}]}], template: _tmpl}
	expect: error: =~"generator 1, matrix generator 2: git takes directories or files"
}

"refuses no generators": test.#ComponentRender & _appset & {
	parameter: {generators: [], template: _tmpl}
	expect: error: =~"generators"
}

"refuses a template with a chart and a path": test.#ComponentRender & _appset & {
	parameter: {generators: [_dirs], template: _tmpl & {chart: "podinfo"}}
	expect: error: =~"template: give a chart or a path, not both"
}

"refuses a template with a cluster name and a server": test.#ComponentRender & _appset & {
	parameter: {generators: [_dirs], template: {name: "{{.name}}", repoURL: _tmpl.repoURL, path: "guestbook", destination: {name: "{{.name}}", server: "{{.server}}"}}}
	expect: error: =~"template: give the destination cluster's name or its server, not both"
}

"refuses an unknown applicationsSync": test.#ComponentRender & _appset & {
	parameter: {generators: [_dirs], template: _tmpl, applicationsSync: "delete-only"}
	expect: error: =~"delete-only"
}

"healthy once its Applications are generated": test.#ComponentStatus & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	observed: output: status: {
		conditions: [
			{type: "ErrorOccurred", status: "False", reason: "ApplicationSetUpToDate", message: "All applications have been generated successfully"},
			{type: "ParametersGenerated", status: "True", reason: "ParametersGenerated", message: "Successfully generated parameters for all Applications"},
			{type: "ResourcesUpToDate", status: "True", reason: "ApplicationSetUpToDate", message: "All applications have been generated successfully"},
		]
		resources: [
			{name: "guestbook", health: status: "Healthy"},
			{name: "helm-guestbook", health: status: "Progressing"},
		]
		health: status: "Healthy"
	}
	expect: {healthy: true, message: "2 Applications generated", details: {applications: "2", health: "Healthy", notHealthy: "1"}}
}

"an error says why": test.#ComponentStatus & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	observed: output: status: conditions: [
		{type: "ErrorOccurred", status: "True", reason: "ApplicationGenerationFromParamsError", message: "repository not found"},
		{type: "ParametersGenerated", status: "False", reason: "ErrorOccurred", message: "repository not found"},
		{type: "ResourcesUpToDate", status: "False", reason: "ErrorOccurred", message: "repository not found"},
	]
	expect: {healthy: false, message: "ErrorOccurred: repository not found", details: {applications: "0", notHealthy?: _|_}}
}

"a progressive rollout is not yet healthy": test.#ComponentStatus & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	observed: output: status: conditions: [
		{type: "ResourcesUpToDate", status: "True", reason: "ApplicationSetUpToDate", message: "All applications have been generated successfully"},
		{type: "RolloutProgressing", status: "True", reason: "ApplicationSetModified", message: "ApplicationSet Rollout has started"},
	]
	expect: {healthy: false, message: "RolloutProgressing: ApplicationSet Rollout has started"}
}

"waiting for Argo CD before it reports": test.#ComponentStatus & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Argo CD", details: applications: "0"}
}

"a Degraded Application recorded by a progressive sync is not healthy": test.#ComponentStatus & _appset & {
	parameter: {generators: [_dirs], template: _tmpl}
	observed: output: status: {
		conditions: [
			{type: "ResourcesUpToDate", status: "True", reason: "ApplicationSetUpToDate", message: "All applications have been generated successfully"},
		]
		resources: [
			{name: "guestbook", health: status: "Healthy"},
			{name: "helm-guestbook", health: status: "Degraded"},
		]
	}
	expect: {healthy: false, details: {applications: "2", notHealthy: "1"}}
}

"refuses an empty list element": test.#ComponentRender & _appset & {
	parameter: {generators: [{list: elements: [{cluster: "edge"}, {}]}], template: _tmpl}
	expect: error: =~"generator 1: list element 2 is empty"
}
