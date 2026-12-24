import "vela/test"

_app: {
	definition: "../crates/argocd/v1alpha1/definitions/application"
	context: {name: "guestbook", namespace: "apps"}
}

"a path in Git, synced automatically into the component's namespace": test.#ComponentRender & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook"}
	expect: output: {
		apiVersion: "argoproj.io/v1alpha1"
		kind:       "Application"
		metadata: {name: "guestbook", namespace: "argocd", finalizers: ["resources-finalizer.argocd.argoproj.io"]}
		spec: {
			project: "default"
			source: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook", targetRevision: "HEAD", chart?: _|_, helm?: _|_}
			destination: {namespace: "apps", server: "https://kubernetes.default.svc", name?: _|_}
			syncPolicy: {automated: {prune: true, selfHeal: true}, syncOptions: ["CreateNamespace=true"]}
		}
	}
}

"a chart from a Helm repository, with values as a YAML string": test.#ComponentRender & _app & {
	parameter: {
		repoURL:        "https://stefanprodan.github.io/podinfo"
		chart:          "podinfo"
		targetRevision: "6.9.2"
		helm: {releaseName: "web", values: replicaCount: 2, valueFiles: ["values-prod.yaml"]}
	}
	expect: output: spec: source: {
		repoURL:        "https://stefanprodan.github.io/podinfo"
		chart:          "podinfo"
		targetRevision: "6.9.2"
		path?:          _|_
		helm: {releaseName: "web", values: "replicaCount: 2\n", valueFiles: ["values-prod.yaml"]}
	}
}

"a chart from an OCI registry is named whole, at path .": test.#ComponentRender & _app & {
	parameter: {repoURL: "oci://ghcr.io/stefanprodan/charts", chart: "podinfo", targetRevision: "6.9.2"}
	expect: output: spec: source: {repoURL: "oci://ghcr.io/stefanprodan/charts/podinfo", path: ".", chart?: _|_}
}

"manual sync, another cluster by name, server-side apply, no cascade": test.#ComponentRender & _app & {
	parameter: {
		repoURL: "https://github.com/argoproj/argocd-example-apps"
		path:    "guestbook"
		destination: {namespace: "web", name: "edge"}
		autoSync:        false
		createNamespace: false
		serverSideApply: true
		cascade:         false
		project:         "team-a"
		argoNamespace:   "argo"
	}
	expect: output: {
		metadata: {namespace: "argo", finalizers?: _|_}
		spec: {
			project: "team-a"
			destination: {namespace: "web", name: "edge", server?: _|_}
			syncPolicy: {automated?: _|_, syncOptions: ["ServerSideApply=true"]}
		}
	}
}

"refuses a chart and a path": test.#ComponentRender & _app & {
	parameter: {repoURL: "https://example.com", chart: "a", path: "b"}
	expect: error: =~"give a chart or a path, not both"
}

"refuses neither": test.#ComponentRender & _app & {
	parameter: repoURL: "https://example.com"
	expect: error: =~"give a chart, from a Helm repository or OCI registry, or a path in a Git repository"
}

"refuses a path in an OCI registry": test.#ComponentRender & _app & {
	parameter: {repoURL: "oci://ghcr.io/a", path: "b"}
	expect: error: =~"an oci:// repoURL takes a chart"
}

"refuses a cluster name and a server": test.#ComponentRender & _app & {
	parameter: {repoURL: "https://example.com", path: "b", destination: {name: "edge", server: "https://10.0.0.1:6443"}}
	expect: error: =~"give the destination cluster's name or its server, not both"
}

"healthy once Synced and Healthy, with the revision": test.#ComponentStatus & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook"}
	observed: output: status: {
		sync: {status: "Synced", revision: "abc123"}
		health: status: "Healthy"
		operationState: {phase: "Succeeded", message: "successfully synced (all tasks run)"}
	}
	expect: {healthy: true, message: "Synced, Healthy", details: {sync: "Synced", health: "Healthy", revision: "abc123", lastSync: "Succeeded"}}
}

"not healthy while out of sync": test.#ComponentStatus & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook"}
	observed: output: status: {sync: status: "OutOfSync", health: status: "Healthy"}
	expect: {healthy: false, message: "OutOfSync, Healthy"}
}

"a failed sync says why": test.#ComponentStatus & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook"}
	observed: output: status: {
		sync: status: "OutOfSync"
		health: status: "Missing"
		operationState: {phase: "Failed", message: "one or more objects failed to apply"}
	}
	expect: {healthy: false, message: "Sync Failed: one or more objects failed to apply"}
}

"an Application condition comes first": test.#ComponentStatus & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "missing"}
	observed: output: status: {
		sync: status: "Unknown"
		health: status: "Healthy"
		conditions: [{type: "ComparisonError", message: "app path does not exist"}]
	}
	expect: {healthy: false, message: "ComparisonError: app path does not exist"}
}

"waiting for Argo CD before it reports": test.#ComponentStatus & _app & {
	parameter: {repoURL: "https://github.com/argoproj/argocd-example-apps", path: "guestbook"}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for Argo CD"}
}
