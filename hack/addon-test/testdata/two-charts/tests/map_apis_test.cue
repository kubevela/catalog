import "vela/test"

// An upgrade taking over a release whose stored manifest names APIs the cluster no longer serves, which Helm can't
// upgrade until they are mapped to ones it does.
_mapping: {
	addon:           ".."
	previousVersion: *"0.9.0" | string
	parameter: {mapAPIs: true, migration: enabled: true, ...}
}

"a takeover with mapAPIs maps the release's stored manifests in a Job of the pre phase": _mapping & test.#AddonRender & {
	expect: application: spec: {
		components: [{
			name: =~"^demo-map-apis-[0-9a-f]{10}$"
			type: "task"
			dependsOn: ["demo-map-apis-access"]
			properties: {
				image:   =~"^alpine/k8s:[0-9.]+@sha256:[0-9a-f]{64}$"
				restart: "OnFailure"
				cmd: ["sh", "-c", =~"(?s)lastReleaseRevision.*sh\\.helm\\.release\\.v1\\.\\$RELEASE\\.v.*yq -i \"\\$MAP\""]
				env: [
					{name: "HOME", value: "/tmp"},
					{name: "HELM_RELEASE", value: "vela-system/demo"},
					{name: "RELEASE", value: "demo"},
					{name: "MAP", value: #"(select(.apiVersion == "policy/v1beta1" and (.kind == "PodDisruptionBudget")) | .apiVersion) = "policy/v1" | (select(.apiVersion == "autoscaling/v2beta2" and (.kind == "HorizontalPodAutoscaler" or .kind == "VerticalPodAutoscaler")) | .apiVersion) = "autoscaling/v2""#},
				] @exact()
			}
			traits: [{type: "service-account", properties: name: "demo-map-apis"}, {
				type: "json-patch"
				properties: operations: [
					{path: "/spec/backoffLimit", value: 1000},
					{path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
					{path: "/spec/template/spec/containers/0/securityContext", value: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}},
					{path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
					{path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
					{path: "/metadata/finalizers", value: ["foregroundDeletion"]},
				] @exact()
			}] @exact()
		}] @contains()
		policies: [{name: "demo-migrate-pre", properties: selector: [_, _, =~"^demo-migrate-pre-", "demo-map-apis-access", =~"^demo-map-apis-[0-9a-f]{10}$"] @exact()}] @contains()
	}
}

// RBAC can't narrow to a name pattern, so the Job may read and patch the release's first 100 revisions by name.
"the map Job may read the HelmRelease and the release's Secrets alone, by name": _mapping & test.#AddonRender & {
	expect: components: "demo-map-apis-access": properties: objects: [{
		kind: "ServiceAccount"
		metadata: {name: "demo-map-apis", namespace: "vela-system"}
	}, {
		kind: "ClusterRole"
		metadata: name: "demo-map-apis"
		rules: [{
			apiGroups: ["helm.toolkit.fluxcd.io"]
			resources: ["helmreleases"]
			resourceNames: ["demo"]
			verbs: ["get"]
		}, {
			apiGroups: [""]
			resources: ["secrets"]
			resourceNames: [for i, _ in [for a in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] for b in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] {a}] {"sh.helm.release.v1.demo.v\(i+1)"}]
			verbs: ["get", "patch"]
		}] @exact()
	}, {
		kind: "ClusterRoleBinding"
		metadata: name: "demo-map-apis"
		roleRef: name: "demo-map-apis"
		subjects: [{kind: "ServiceAccount", name: "demo-map-apis", namespace: "vela-system"}]
	}] @exact()
}

"the map Job's script finds the release where Flux keeps it, and reads only the Secrets it names": _mapping & test.#AddonRender & {
	expect: application: spec: components: [{
		name: =~"^demo-map-apis-[0-9a-f]{10}$"
		properties: cmd: [_, _, =~#"\.spec\.storageNamespace // \.metadata\.namespace"# & !~"get secrets? -l|get secrets?\\b[^\\n]*-A"]
	}] @contains()
}

"a takeover maps nothing when it names no APIs": test.#AddonRender & {
	addon:           ".."
	previousVersion: "0.9.0"
	expect: {
		components: "demo-map-apis-access"?: _|_
		application: spec: components: [{name: =~"^demo-map-apis"}] @contains() @not()
	}
}

"an upgrade from a version it doesn't migrate maps nothing": _mapping & test.#AddonRender & {
	previousVersion: "1.0.0"
	expect: components: "demo-map-apis-access"?: _|_
}

"with chartInstall false, nothing is taken over, so nothing is mapped": _mapping & test.#AddonRender & {
	parameter: chartInstall: false
	expect: components: "demo-map-apis-access"?: _|_
}

"refuses a mapping to the API it maps from": _mapping & test.#AddonRender & {
	parameter: fault: "map"
	expect: error:    =~"takeover.mapAPIs maps policy/v1 to itself"
}
