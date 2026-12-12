// Applies an addon's CRDs in a Job on each cluster.
// Synced into addons/<addon>/resources/crd-job.cue by hack/addon-install/sync.sh: edit hack/addon-install/crd-job.cue.
//
// The shared chart install uses it for _install.crdJob. An addon with no chart uses it alone: it sets
// _crdJob: #CRDJob & {name: ..., urls or script} and lists _crdJob.components and _crdJob.policies in its Application's.
// The Job is named for its spec, so another version, mirror or script runs it again. Disabling the addon leaves the
// CRDs, and every custom resource in them.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

#CRDJob: {
	// name prefixes the Job, its ServiceAccount, its access component and its clean-up policy.
	name: string
	// urls are the CRD manifests to apply. All are downloaded before any applies.
	urls?: [string, ...string]
	// fieldManager owns the fields the Job applies.
	fieldManager: *"\(name)-addon" | string
	// script is shell run after the urls apply, or alone without them, with FIELD_MANAGER set, kubectl, curl and yq on
	// the path, and only /tmp writable.
	script?: string
	// env are more environment variables for script.
	env: *[] | [...{name: string, value: string}]
	// rules are the RBAC rules script needs beyond applying CustomResourceDefinitions.
	rules: *[] | [...{...}]

	let N = name
	let Env = env
	let Rules = rules
	let SA = "\(N)-crds"
	access: "\(N)-crds-access"

	// Addon templates take no errs, so a refusal is a conflict whose path is the message. The name, unknown until an
	// addon uses #CRDJob, keeps it from refusing the definition itself.
	if name != "" if urls == _|_ if script == _|_ {
		_refuse: "the CRDs Job needs urls to apply, or a script that applies them": true & false
	}

	let Ops = [
		// A Job past its backoffLimit stays failed under the same name, so what waits on it would wait for good.
		{op: "add", path: "/spec/backoffLimit", value: 1000},
		{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
		{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
			allowPrivilegeEscalation: false
			readOnlyRootFilesystem:   true
			capabilities: drop: ["ALL"]
		}},
		{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
		{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
		// Kubernetes orphans a batch/v1 Job's pods when it is deleted with no propagation given, as an Application's own
		// deletion can, and an orphaned pod restarts for good once its ServiceAccount has gone. With this finalizer the
		// Job takes its pods with it.
		{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
	]
	let Script = strings.Join([
		if urls == _|_ {"set -eu"},
		if urls != _|_ {
			"""
				set -eu
				mkdir -p /tmp/crds
				n=0
				for url in $CRDS; do
					n=$((n + 1))
					curl -fsSL "$url" -o "/tmp/crds/$n.yaml"
				done
				kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/crds/
				"""
		},
		if script != _|_ {script},
	], "\n")
	let Spec = {
		type: "task"
		dependsOn: [access]
		properties: {
			// Pinned by digest: kubectl, curl and yq.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [
				{name: "HOME", value: "/tmp"},
				if urls != _|_ {{name: "CRDS", value: strings.Join(urls, " ")}},
				{name: "FIELD_MANAGER", value: fieldManager},
				for e in Env {e},
			]
		}
		traits: [{type: "service-account", properties: name: SA}, {
			type: "json-patch"
			properties: operations: Ops
		}]
	}

	// A Job's pod template can't change, so another version, mirror or script is another Job.
	let Hash = strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10)
	let Component = "\(N)-crds-\(Hash)"
	// The task definition names the Job <app>-<component>, the app being addon-<addon>, and the Job controller labels
	// its pods with that name, which takes 63 characters at most. A longer one is the component's name alone, its
	// prefix cut to fit.
	let Over = len("addon-\(context.metadata.name)-\(Component)") > 63
	let Short = [if len(N) > 47 {"\(strings.SliceRunes(N, 0, 47))-crds-\(Hash)"}, Component][0]
	job: [if Over {
		for k, v in Spec if k != "traits" {(k): v}
		name: Component
		traits: [Spec.traits[0], {
			type: "json-patch"
			properties: operations: [for o in Ops {o}, {op: "replace", path: "/metadata/name", value: Short}]
		}]
	}, Spec & {name: Component}][0]
	components: [{
		name: access
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: SA, namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: SA
			rules: [
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "create", "patch", "update"]},
				for r in Rules {r},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: SA
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
		}]
	}, job]
	policies: [{
		// Deleting a Job orphans its pods unless told otherwise. By type, not name: the Job being replaced is an
		// earlier version's, under a name this one no longer has.
		name: "\(N)-crds-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]
}
