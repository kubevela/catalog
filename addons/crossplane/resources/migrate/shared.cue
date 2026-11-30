// Runs an addon's migrations around its chart, on each cluster it deploys to: guards and migrations before the
// chart (migrate-pre), and migrations after it (migrate-post), each phase a Job of hack/addon-migrate/runner over
// the <addon>-migrations ConfigMap, generated from the addon's migrations/.
// Synced into addons/<addon>/resources/migrate/shared.cue by hack/addon-migrate/sync.sh: edit hack/addon-migrate/shared.cue.
//
// A Job does the work, since what a workflow step writes joins the Application's revision, and an addon can't ship
// a step definition of its own (the CLI applies its definitions after its Application). The addon's template sets
// _migrate.topology and _migrate.access, and lists _migrate.components, _migrate.policies and _migrate.steps in its
// Application's.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The vela installer reads the release from the record, where a takeover may have named another.
_install: releaseFrom: "\(_install.name)-release"

_migrate: {
	// topology is the addon's topology policy, which every phase deploys with.
	topology: string
	// access are the cluster-wide RBAC rules the addon's entries need, each with resourceNames.
	access: [...{...}]
	// entries are the <addon>-migrations ConfigMap's data, generated into resources/migrate/migrations.cue.
	entries: [string]: string
	// image runs the migrations.
	image: *"ghcr.io/kubevela/addon-migrate:latest" | string
	if parameter.migration.image != _|_ {
		image: parameter.migration.image
	}

	let A = _install.name
	let R = "\(A)-migrate"
	let Access = "\(A)-migrate-access"
	let Entries = "\(A)-migrations"
	let Release = "\(A)-migrate-release"
	let Image = image

	_record: {
		apiVersion: "v1"
		kind:       "ConfigMap"
		metadata: {name: R, namespace: "vela-system"}
	}
	_params: {for k, v in parameter.migration if k != "image" {(k): v}}
	_context: {
		namespace:   _install.namespace
		installWith: parameter.installWith
		record: {name: R, namespace: "vela-system"}
		if parameter.releaseName != _|_ {releaseName: parameter.releaseName}
	}
	#Job: {
		phase: "pre" | "post"
		args: [
			"-addon", A, "-phase", phase, "-target", _install.chart.version,
			"-repo", _install._chart.repoURL, "-chart", _install.chart.source,
			"-params", json.Marshal(_params), "-context", json.Marshal(_context),
			"-defaults", json.Marshal({release: [if parameter.releaseName != _|_ {parameter.releaseName}, A][0]}),
		]
		spec: {
			type: "task"
			properties: {
				"image": Image
				// A retry restarts the container in its pod, so a long refusal leaves no trail of failed pods.
				restart: "OnFailure"
				cmd: ["/migrate", for a in args {a}]
			}
			traits: [{type: "service-account", properties: "name": R}, {
				type: "json-patch"
				properties: operations: [
					// A refusal keeps retrying, with Kubernetes' backoff (at most six minutes), so the upgrade carries
					// on by itself once what it named is fixed.
					{op: "add", path: "/spec/backoffLimit", value: 1000},
					{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}},
					{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
						allowPrivilegeEscalation: false
						readOnlyRootFilesystem:   true
						capabilities: drop: ["ALL"]
					}},
				]
			}]
		}
		// A Job's pod template can't change, so any change to the Job, or a new addon version, is a new Job.
		name: "\(A)-migrate-\(phase)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({s: spec, v: context.metadata.version}))), 0, 10))"
		let N = name
		component: spec & {
			"name": N
			if phase == "pre" {dependsOn: [Access, Entries, R]}
		}
	}
	_pre: #Job & {phase: "pre"}
	_post: #Job & {phase: "post"}

	components: [{
		name: Access
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ServiceAccount"
			metadata: {name: R, namespace: "vela-system"}
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "Role"
			metadata: {name: R, namespace: "vela-system"}
			rules: [{
				apiGroups: [""]
				resources: ["configmaps"]
				resourceNames: [Entries, if parameter.migration.attach != _|_ for n in parameter.migration.attach {n}]
				verbs: ["get"]
			}, {
				apiGroups: [""]
				resources: ["configmaps"]
				resourceNames: [R]
				verbs: ["get", "patch"]
			}]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "RoleBinding"
			metadata: {name: R, namespace: "vela-system"}
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: R}
			subjects: [{kind: "ServiceAccount", name: R, namespace: "vela-system"}]
		}, for o in [
			// Cluster-wide, since a namespace an entry reads may not exist yet on a first install.
			if len(access) > 0 {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRole"
				metadata: name: R
				rules: access
			},
			if len(access) > 0 {
				apiVersion: "rbac.authorization.k8s.io/v1"
				kind:       "ClusterRoleBinding"
				metadata: name: R
				roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: R}
				subjects: [{kind: "ServiceAccount", name: R, namespace: "vela-system"}]
			},
		] {o}]
	}, {
		name: Entries
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {
				name:      Entries
				namespace: "vela-system"
				labels: "addons.oam.dev/migrations-for":         A
				annotations: "addons.oam.dev/migrations-format": "v1"
			}
			data: entries
		}]
	}, {
		// The runner records what ran here. Owned by the Application, so the runner needs no create and disabling
		// deletes it.
		name: R
		type: "k8s-objects"
		properties: objects: [_record]
	}, {
		// The record read back, read-only, in the install step only: its release is there once the pre phase has
		// passed, and a deploy step fails outright on an output it can't find, where an unhealthy Job only waits.
		name: Release
		type: "k8s-objects"
		properties: objects: [_record]
		outputs: [{name: _install.releaseFrom, valueFrom: "output.data.release"}]
	}, _pre.component, _post.component]

	policies: [{
		name: "\(A)-migrate-pre"
		type: "override"
		properties: selector: [Access, Entries, R, _pre.name]
	}, {
		name: "\(A)-install"
		type: "override"
		properties: selector: [for c in _install.components {c.name}, Release]
	}, {
		name: "\(A)-migrate-release"
		type: "read-only"
		properties: rules: [{selector: componentNames: [Release]}]
	}, {
		name: "\(A)-migrate-post"
		type: "override"
		properties: selector: [_post.name]
	}, {
		// Deleting a Job orphans its pods unless told otherwise. By type, not name: the Job being replaced is an earlier
		// revision's, under a name this one no longer has.
		name: "\(A)-migrate-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]

	steps: [{
		name: "migrate-pre"
		type: "deploy"
		properties: policies: [topology, "\(A)-migrate-pre"]
	}, {
		name: "deploy"
		type: "deploy"
		properties: policies: [topology, "\(A)-install"]
	}, {
		name: "migrate-post"
		type: "deploy"
		properties: policies: [topology, "\(A)-migrate-post"]
	}]
}
