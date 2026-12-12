// Runs an addon's migrations around its chart, on each cluster it deploys to: guards and migrations before the
// chart (migrate-pre), and migrations after it (migrate-post), each phase a Job of hack/addon-migrate/runner over
// the <addon>-migrations ConfigMap, generated from the addon's migrations/.
// Synced into addons/<addon>/resources/migrate/shared.cue by hack/addon-migrate/sync.sh: edit hack/addon-migrate/shared.cue.
//
// A Job does the work, since what a workflow step writes joins the Application's revision, and an addon can't ship
// a step definition of its own (the CLI applies its definitions after its Application). The addon's template sets
// _migrate.topology, _migrate.access and _migrate.from, lists _migrate.components and _migrate.policies in its
// Application's, and sets its workflow to _migrate.steps when _migrate.run.
//
// The runner renders only when context.addon.previousVersion is one of _migrate.from's, or the user attaches
// migrations. previousVersion is where the last version change came from, so a parameter change after the upgrade
// renders it again, and the next version change does not.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"strings"
)

// The vela installer reads the release from the record, where a takeover may have named another.
if _migrate.record {
	_install: releaseFrom: "\(_install.name)-release"
}

// The phases are the shared install's deploy steps when the runner runs.
if _migrate.run {
	_install: deploySteps: _migrate._steps
}

_migrate: {
	// topology is the addon's topology policy, which every phase deploys with.
	topology: string
	// access are the cluster-wide RBAC rules the addon's entries need, each with resourceNames.
	access: [...{...}]
	// entries are the <addon>-migrations ConfigMap's data, generated into resources/migrate/migrations.cue.
	entries: [string]: string
	// from is the earlier versions of the addon its migrations upgrade from, as {major, minor, patch} constraints on
	// context.addon.previousVersion, such as {major: 2}.
	from: {major: int, minor: int, patch: int}
	// takeover names what an earlier version installed through the fluxcd addon: its version (as the docs name it),
	// its HelmRelease (<namespace>/<name>) and the Helm release that made. An upgrade from one is refused unless the
	// addon takes the release over (migration.enabled) or the user did and names it (releaseName).
	takeover?: {version: string, helmRelease: string, release: string}
	// deploy names the components the deploy step applies between the phases: _install's (the charts, and the CRDs Job
	// with its access), and any the addon deploys beside them, such as a GatewayClass. A component left out isn't
	// applied on an upgrade that runs migrations.
	deploy: *[for c in _install.components {c.name}] | [...string]
	// image runs the migrations.
	image: *"ghcr.io/kubevela/addon-migrate:latest" | string
	if parameter.migration.image != _|_ {
		image: parameter.migration.image
	}

	// fromEarlier is whether this render upgrades from one of from's versions.
	fromEarlier: *false | bool
	// upgrading is whether it upgrades from any earlier version.
	upgrading: *false | bool
	if context.addon.previousVersion != _|_ {
		upgrading: true
		if context.addon.previousVersion.major != _|_ {
			let P = context.addon.previousVersion
			if (P.major & from.major) != _|_ if (P.minor & from.minor) != _|_ if (P.patch & from.patch) != _|_ {
				fromEarlier: true
			}
		}
	}
	// run renders the runner: on an upgrade from one of from's versions, and whenever the user attaches migrations.
	run: parameter.chartInstall && (fromEarlier || parameter.migration.attach != _|_)
	// record renders the record on every upgrade, with or without the runner: a release a takeover wrote there stays
	// the one the chart upgrades.
	record: parameter.chartInstall && (run || upgrading)
	// seeded writes the addon's release into the record, kept by an apply-once rule, wherever no takeover can run. A
	// takeover patches the record by unification, which a seeded release would conflict with, so on an upgrade from
	// one of from's versions the record starts empty and the pre phase's Job writes the release.
	seeded: record && !fromEarlier

	if takeover != _|_ if fromEarlier if parameter.chartInstall if !parameter.migration.enabled if parameter.releaseName == _|_ {
		_refuse: "upgrading from \(_install.name) \(takeover.version): its HelmRelease \(takeover.helmRelease) still manages the release \(takeover.release), and the chart would clash with it. Set migration.enabled=true for the addon to take it over, or suspend the HelmRelease yourself and set releaseName=\(takeover.release)": true & false
	}

	let A = _install.name
	let R = "\(A)-migrate"
	let Access = "\(A)-migrate-access"
	let Entries = "\(A)-migrations"
	let Image = image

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
			"-defaults", json.Marshal({release: Release}),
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
		// A Job's pod template can't change, so any change to the Job, the addon's migrations or its version is a new Job.
		name: "\(A)-migrate-\(phase)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({s: spec, e: entries, v: context.metadata.version}))), 0, 10))"
		let N = name
		component: spec & {
			"name": N
			if phase == "pre" {dependsOn: [Access, Entries, if seeded {R}]}
		}
	}
	_pre: #Job & {phase: "pre"}
	_post: #Job & {phase: "post"}

	let Release = [if parameter.releaseName != _|_ {parameter.releaseName}, A][0]

	_record: {
		// The runner records what ran here. Owned by the Application, so the runner needs no create and disabling
		// deletes it.
		name: R
		type: "k8s-objects"
		properties: objects: [{
			apiVersion: "v1"
			kind:       "ConfigMap"
			metadata: {name: R, namespace: "vela-system"}
			if seeded {data: release: Release}
		}]
		outputs: [{name: "\(A)-release", valueFrom: "output.data.release"}]
	}

	components: [if record {_record}, if run for c in _runner {c}]
	_runner: [{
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
	}, _pre.component, _post.component]

	policies: [if run for p in _runnerPolicies {p}, if record for p in _recordPolicies {p}]
	_runnerPolicies: [{
		name: "\(A)-migrate-pre"
		type: "override"
		properties: selector: [Access, Entries, if seeded {R}, _pre.name]
	}, {
		name: "\(A)-install"
		type: "override"
		properties: selector: [for n in deploy {n}, R]
	}, {
		name: "\(A)-migrate-post"
		type: "override"
		properties: selector: [_post.name]
	}]
	_recordPolicies: [if seeded {
		name: "\(A)-migrate-record"
		type: "apply-once"
		properties: {
			enable: true
			rules: [{selector: componentNames: [R], strategy: {path: ["data.release"], affect: "always"}}]
		}
	}, {
		// Deleting a Job orphans its pods unless told otherwise. By type, not name: the Job being replaced is an earlier
		// revision's, under a name this one no longer has.
		name: "\(A)-migrate-clean-up"
		type: "garbage-collect"
		properties: rules: [{selector: {componentTypes: ["task"], resourceTypes: ["Job"]}, propagation: "cascading"}]
	}]

	// steps are the Application's workflow when run: the shared install's, with these phases as its deploy steps.
	//
	// The record's output is the release the vela installer reads, and KubeVela fails a step in which a healthy
	// component's output is missing once it has tried ten times. Unseeded, the record has no release until the pre
	// phase passes, so the record is made by a step before it and the pre phase leaves it out: a refusing pre phase
	// then waits on its Job, which keeps retrying. The deploy step applies the record, by then with its release.
	steps: [if run for s in _install.steps {s}]
	_steps: [if !seeded {
		name: "migrate-record"
		type: "\(context.metadata.name)-install-check"
		properties: {check: "record", installWith: parameter.installWith, namespace: _install.namespace, charts: [], record: R, policies: [topology]}
	}, {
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
