// Runs an addon's migrations around its chart, on each cluster it deploys to: guards and migrations before the
// chart (migrate-pre), and migrations after it (migrate-post), each phase a Job of hack/addon-migrate/runner over
// the <addon>-migrations ConfigMap, generated from the addon's migrations/. Guards of the guard and verify phases
// run on every install, ahead of everything and after the deploy, each in a Job of their own.
// Synced into addons/<addon>/resources/migrate/shared.cue by hack/addon-migrate/sync.sh: edit hack/addon-migrate/shared.cue.
//
// A Job does the work, since what a workflow step writes joins the Application's revision, and an addon can't ship
// a step definition of its own (the CLI applies its definitions after its Application). The addon's template sets
// _migrate.topology, _migrate.access and _migrate.from, lists _migrate.components and _migrate.policies in its
// Application's, and sets its workflow to _migrate.steps when _migrate.run.
//
// An addon with no chart (no _install) sets _migrate.chartless and names itself in _migrate.install. Its guards run as
// any addon's do; it has no release to migrate, so the runner never renders for it.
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

// An addon with no chart has no _install of its own: what reads it below is then never evaluated.
_install: {...}

// The vela installer reads the release from the record, where a takeover may have named another.
if _migrate.record {
	_install: releaseFrom: "\(_install.name)-release"
}

// The phases are the shared install's deploy steps when the runner runs.
if _migrate.run {
	_install: deploySteps: _migrate._steps
}

_migrate: {
	// chartless is set by an addon with no chart, which then sets install itself.
	chartless: *false | bool
	// install is what the guard and the runner read of the addon's install: the shared chart install's, or for an addon
	// with no chart, its own.
	install: {
		// name names the addon's objects: the release for a chart, the addon itself for one without.
		name: string
		// namespace is where the addon installs the tool, passed to every entry as context.namespace.
		namespace: string
		// installWith is what installs the tool: vela, flux or argo.
		installWith: *"vela" | "flux" | "argo"
		// on is whether the addon installs the tool at all, as against its definitions alone: chartInstall for a chart.
		on: bool
	}
	if !chartless {
		install: {
			name:        _install.name
			namespace:   _install.namespace
			installWith: parameter.installWith
			on:          parameter.chartInstall
		}
	}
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
	takeover?: {
		version:     string
		helmRelease: string
		release:     string
		// mapAPIs are the APIs the release's stored manifest may name that the cluster no longer serves, each with the
		// one to name instead, for the kinds given. Helm can't upgrade a release whose manifest it can't map, so on an
		// upgrade from one of from's versions a Job of the pre phase rewrites them, as helm-mapkubeapis does.
		mapAPIs: *[] | [...{from: string, to: string, kinds: [string, ...string]}]
	}
	// deploy names the components the deploy step applies between the phases: _install's (the charts, and the CRDs Job
	// with its access), and any the addon deploys beside them, such as a GatewayClass. A component left out isn't
	// applied on an upgrade that runs migrations.
	deploy: [...string]
	if !chartless {
		deploy: *[for c in _install.components {c.name}] | _
	}
	// image runs the migrations.
	image: *"ghcr.io/kubevela/addon-migrate:latest" | string
	if parameter.migration.image != _|_ {
		image: parameter.migration.image
	}

	// guard runs the addon's guard-phase guards (phase: guard) on every install, upgrade and parameter change, on each
	// cluster it deploys to, ahead of everything else it changes: access are the read-only rules they need, granted
	// cluster-wide only while they run; context is more context for them. An addon that sets its own deploy steps puts
	// guardSteps first when the runner doesn't run (when it does, the phases start with them).
	guard?: #Check
	guarding: install.on && guard != _|_
	// verify runs the addon's verify-phase guards (phase: verify) the same way, after the deploy: a check of what the
	// install made, such as nodes a DaemonSet it started has marked. The addon puts verifySteps after its deploy steps,
	// or in _install.ready.after when it installs a chart.
	verify?: #Check
	verifying: install.on && verify != _|_
	#Check: {
		access: [...{
			apiGroups: [...string]
			resources: [...string]
			resourceNames?: [...string]
			verbs: [...("get" | "list" | "watch")]
		}]
		context: {...}
	}
	// before are more steps for the phases to follow, after the guard's.
	before: *[] | [...{...}]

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
	// run renders the runner: on an upgrade from one of from's versions, and whenever the user attaches migrations. An
	// addon with no chart has no release for it to migrate.
	run: !chartless && install.on && (fromEarlier || parameter.migration.attach != _|_)
	// record renders the record on every upgrade, with or without the runner: a release a takeover wrote there stays
	// the one the chart upgrades.
	record: !chartless && install.on && (run || upgrading)
	// seeded writes the addon's release into the record, kept by an apply-once rule, wherever no takeover can run. A
	// takeover patches the record by unification, which a seeded release would conflict with, so on an upgrade from
	// one of from's versions the record starts empty and the pre phase's Job writes the release.
	seeded: record && !fromEarlier

	if takeover != _|_ for m in takeover.mapAPIs if m.from == m.to {
		_refuseMap: "takeover.mapAPIs maps \(m.from) to itself": true & false
	}

	if takeover != _|_ if fromEarlier if install.on if !parameter.migration.enabled if parameter.releaseName == _|_ {
		_refuse: "upgrading from \(install.name) \(takeover.version): its HelmRelease \(takeover.helmRelease) still manages the release \(takeover.release), and the chart would clash with it. Set migration.enabled=true for the addon to take it over, or suspend the HelmRelease yourself and set releaseName=\(takeover.release)": true & false
	}

	let A = install.name
	let R = "\(A)-migrate"
	let Access = "\(A)-migrate-access"
	let Entries = "\(A)-migrations"
	let Image = image

	_params: {for k, v in parameter.migration if k != "image" {(k): v}}
	_context: {
		namespace:   install.namespace
		installWith: install.installWith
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
		// KubeVela names it addon-<addon>-<component>, and its pods carry that as a label, 63 bytes at most: the
		// Application's name says which addon, so the component's doesn't.
		name: "migrate-\(phase)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({s: spec, e: entries, v: context.metadata.version}))), 0, 10))"
		let N = name
		component: spec & {
			"name": N
			if phase == "pre" {dependsOn: [Access, Entries, if seeded {R}]}
		}
	}
	_pre: #Job & {phase: "pre"}
	_post: #Job & {phase: "post"}

	// Each phase's Job, its account and access, from _migrate.guard or _migrate.verify; removed by its clean-up step
	// once it has passed.
	_checks: [P=string]: {
		let Name = "\(A)-\(P)"
		let CheckAccess = "\(A)-\(P)-access"
		let Of = _migrate[P]
		let Spec = {
			type: "task"
			dependsOn: [CheckAccess, Entries]
			properties: {
				"image": Image
				restart: "OnFailure"
				cmd: ["/migrate", "-addon", A, "-phase", P, "-context", json.Marshal({
					namespace:   install.namespace
					installWith: install.installWith
					Of.context
				})]
			}
			traits: [{type: "service-account", properties: name: Name}, {
				type: "json-patch"
				properties: operations: [
					// A refusal keeps retrying, so the install carries on by itself once what it named is moved.
					{op: "add", path: "/spec/backoffLimit", value: 1000},
					{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, seccompProfile: type: "RuntimeDefault"}},
					{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
						allowPrivilegeEscalation: false
						readOnlyRootFilesystem:   true
						capabilities: drop: ["ALL"]
					}},
					// Deleted with no propagation given, a batch/v1 Job leaves its pods; with this it takes them along.
					{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
				]
			}]
		}
		job: Spec & {name: "\(P)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal({s: Spec, e: entries, v: context.metadata.version}))), 0, 10))"}
		access: {
			name: CheckAccess
			type: "k8s-objects"
			properties: objects: [
				{apiVersion: "v1", kind: "ServiceAccount", metadata: {name: Name, namespace: "vela-system"}},
				{
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "Role"
					metadata: {name: Name, namespace: "vela-system"}
					rules: [{apiGroups: [""], resources: ["configmaps"], resourceNames: [Entries], verbs: ["get"]}]
				},
				{
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "RoleBinding"
					metadata: {name: Name, namespace: "vela-system"}
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "Role", name: Name}
					subjects: [{kind: "ServiceAccount", name: Name, namespace: "vela-system"}]
				},
				{
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRole"
					metadata: name: Name
					rules: Of.access
				},
				{
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRoleBinding"
					metadata: name: Name
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: Name}
					subjects: [{kind: "ServiceAccount", name: Name, namespace: "vela-system"}]
				},
			]
		}
		// What the clean-up deletes: the Job and every grant, leaving the entries, which grant nothing.
		removed: [
			{apiVersion: "batch/v1", kind: "Job", name: "addon-\(context.metadata.name)-\(job.name)", namespace: "vela-system"},
			for o in access.properties.objects {
				apiVersion: o.apiVersion
				kind:       o.kind
				name:       o.metadata.name
				if o.metadata.namespace != _|_ {namespace: o.metadata.namespace}
			},
		]
		steps: [{
			name: P
			type: "deploy"
			properties: policies: [topology, Name]
		}, {
			name: "\(P)-clean-up"
			type: "\(context.metadata.name)-install-check"
			properties: {check: "remove", installWith: install.installWith, namespace: install.namespace, charts: [], objects: removed, policies: [topology]}
		}]
		policy: {name: Name, type: "override", properties: selector: [CheckAccess, Entries, job.name]}
		once: {selector: componentNames: [CheckAccess, job.name], strategy: {path: ["*"], affect: "always"}}
	}
	_checks: {
		if guarding {guard: {}}
		if verifying {verify: {}}
	}
	guardSteps: [if guarding for s in _checks.guard.steps {s}]
	verifySteps: [if verifying for s in _checks.verify.steps {s}]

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

	components: [
		if record {_record},
		if run || guarding || verifying {_entries},
		if run for c in _runner {c},
		if mapping for c in _map.components {c},
		for _, c in _checks for o in [c.access, c.job] {o},
	]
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
	}, _pre.component, _post.component]
	_entries: {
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
	}

	// mapping runs the map Job: on an upgrade from one of from's versions that takes over a release with mapAPIs.
	mapping: run && fromEarlier && takeover != _|_ && len([if takeover != _|_ for m in takeover.mapAPIs {m}]) > 0
	_map: {
		if mapping {
			let HR = strings.SplitN(takeover.helmRelease, "/", 2)
			let SA = "\(A)-map-apis"
			let MapAccess = "\(A)-map-apis-access"
			// One yq update per mapping, each kind it names at the API it names.
			let Map = strings.Join([for m in takeover.mapAPIs {
				let Kinds = strings.Join([for k in m.kinds {".kind == \"\(k)\""}], " or ")
				"(select(.apiVersion == \"\(m.from)\" and (\(Kinds))) | .apiVersion) = \"\(m.to)\""
			}], " | ")
			let Spec = {
				type: "task"
				dependsOn: [MapAccess]
				properties: {
					// Pinned by digest: kubectl, jq, yq, gzip and base64.
					image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
					restart: "OnFailure"
					cmd: ["sh", "-c", #MapScript]
					env: [
						{name: "HOME", value: "/tmp"},
						{name: "HELM_RELEASE", value: takeover.helmRelease},
						{name: "RELEASE", value: takeover.release},
						{name: "MAP", value: Map},
					]
				}
				traits: [{type: "service-account", properties: name: SA}, {
					type: "json-patch"
					properties: operations: [
						{op: "add", path: "/spec/backoffLimit", value: 1000},
						{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
						{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
							allowPrivilegeEscalation: false
							readOnlyRootFilesystem:   true
							capabilities: drop: ["ALL"]
						}},
						{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
						{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
						// Deleted with no propagation given, a batch/v1 Job leaves its pods; with this it takes them along.
						{op: "add", path: "/metadata/finalizers", value: ["foregroundDeletion"]},
					]
				}]
			}
			components: [{
				name: MapAccess
				type: "k8s-objects"
				properties: objects: [{
					apiVersion: "v1"
					kind:       "ServiceAccount"
					metadata: {name: SA, namespace: "vela-system"}
				}, {
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRole"
					metadata: name: SA
					rules: [{
						apiGroups: ["helm.toolkit.fluxcd.io"]
						resources: ["helmreleases"]
						resourceNames: [HR[1]]
						verbs: ["get"]
					}, {
						// RBAC can't narrow to a name pattern, so the first #MapRevisions revisions, by name.
						apiGroups: [""]
						resources: ["secrets"]
						resourceNames: [for i, _ in #MapRevisions {"sh.helm.release.v1.\(takeover.release).v\(i+1)"}]
						verbs: ["get", "patch"]
					}]
				}, {
					apiVersion: "rbac.authorization.k8s.io/v1"
					kind:       "ClusterRoleBinding"
					metadata: name: SA
					roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: SA}
					subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
				}]
			},
				// A Job's pod template can't change, so another mapping or release is another Job.
				Spec & {name: "\(A)-map-apis-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}]
		}
	}

	policies: [
		if run for p in _runnerPolicies {p},
		if record for p in _recordPolicies {p},
		for _, c in _checks {c.policy},
		if len(_onceRules) > 0 {
			// One apply-once policy, as KubeVela reads the first. Applied once, a check isn't put back between installs
			// once its clean-up has removed it.
			name: [if seeded {"\(A)-migrate-record"}, if guarding {"\(A)-guard-once"}, "\(A)-verify-once"][0]
			type: "apply-once"
			properties: {enable: true, rules: _onceRules}
		},
	]
	_onceRules: [
		if seeded {{selector: componentNames: [R], strategy: {path: ["data.release"], affect: "always"}}},
		for _, c in _checks {c.once},
	]
	_runnerPolicies: [{
		name: "\(A)-migrate-pre"
		type: "override"
		properties: selector: [Access, Entries, if seeded {R}, _pre.name, if mapping for c in _map.components {c.name}]
	}, {
		name: "\(A)-install"
		type: "override"
		properties: selector: [for n in deploy {n}, R]
	}, {
		name: "\(A)-migrate-post"
		type: "override"
		properties: selector: [_post.name]
	}]
	_recordPolicies: [{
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
	// #MapRevisions bounds the release revisions the map Job may read: one entry each.
	#MapRevisions: [for a in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] for b in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] {a*10 + b}]
	// #MapScript rewrites the release's latest revision: the HelmRelease gives it, and any later one the HelmRelease
	// hasn't recorded is found by name. Helm's record is a gzipped release, base64 twice over, in the Secret's data.
	#MapScript: #"""
		set -eu
		hr_ns=${HELM_RELEASE%/*}
		hr=${HELM_RELEASE#*/}
		kubectl -n "$hr_ns" get helmreleases.helm.toolkit.fluxcd.io "$hr" --ignore-not-found -o json >/tmp/hr.json
		if [ ! -s /tmp/hr.json ]; then
			echo "No HelmRelease $HELM_RELEASE: nothing to map"
			exit 0
		fi
		ns=$(jq -r '.spec.storageNamespace // .metadata.namespace' /tmp/hr.json)
		rev=$(jq -r '.status.lastReleaseRevision // .status.history[0].version // empty' /tmp/hr.json)
		if [ -z "$rev" ]; then
			echo "HelmRelease $HELM_RELEASE has installed no revision: nothing to map"
			exit 0
		fi
		while [ "$rev" -lt 100 ] && [ -n "$(kubectl -n "$ns" get secret "sh.helm.release.v1.$RELEASE.v$((rev + 1))" --ignore-not-found -o name)" ]; do
			rev=$((rev + 1))
		done
		if [ "$rev" -gt 100 ]; then
			echo "Helm release $ns/$RELEASE is at revision $rev, past the 100 this Job may read. Map its APIs yourself (the helm-mapkubeapis plugin does it), then the Job carries on"
			exit 1
		fi
		secret="sh.helm.release.v1.$RELEASE.v$rev"
		kubectl -n "$ns" get secret "$secret" -o jsonpath='{.data.release}' | base64 -d | base64 -d | gunzip >/tmp/release.json
		# yq rewrites the manifest's layout, so both sides go through it before they are compared.
		jq -r .manifest /tmp/release.json | yq '.' >/tmp/manifest.yaml
		cp /tmp/manifest.yaml /tmp/mapped.yaml
		yq -i "$MAP" /tmp/mapped.yaml
		if cmp -s /tmp/manifest.yaml /tmp/mapped.yaml; then
			echo "Helm release $ns/$RELEASE revision $rev names no API to map"
			exit 0
		fi
		jq --rawfile m /tmp/mapped.yaml '.manifest = $m' /tmp/release.json | gzip -c | base64 | tr -d '\n' | base64 | tr -d '\n' >/tmp/release.b64
		printf '{"data":{"release":"%s"}}' "$(cat /tmp/release.b64)" >/tmp/patch.json
		kubectl -n "$ns" patch secret "$secret" --type=merge --patch-file=/tmp/patch.json >/dev/null
		echo "Helm release $ns/$RELEASE revision $rev: its APIs mapped"
		"""#

	steps: [if run for s in _install.steps {s}]
	_steps: [for s in guardSteps {s}, for s in before {s}, if !seeded {
		name: "migrate-record"
		type: "\(context.metadata.name)-install-check"
		properties: {check: "record", installWith: install.installWith, namespace: install.namespace, charts: [], record: R, policies: [topology]}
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
