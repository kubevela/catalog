// Installs an addon's Helm chart with KubeVela, Flux or Argo CD.
// Synced into addons/<addon>/resources/install.cue by hack/addon-install/sync.sh: edit hack/addon-install/install.cue.
//
// The addon's template sets _install.name, .namespace, .chart and .values, or .charts in place of .values for more
// than one chart, and _install.crdJob where a Job applies the CRDs. It lists _install.components and _install.policies
// in its Application's (by comprehension: addons compile without the CUE upgrade that allows list +). Installing a
// chart, this sets the Application's workflow to _install.steps: the addon's own deploy steps go in
// _install.deploySteps, and those that need the charts up in _install.ready.after, never in its workflow.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"encoding/yaml"
	"list"
	"regexp"
	"strconv"
	"strings"
)

_install: {
	// name is the component's and the Helm release's; with charts, the Flux or Argo CD component's and the
	// HelmRepository's.
	name:      string
	namespace: string
	chart: {
		// source is the chart; with charts, the one the migrations resolve a version range against.
		source:  string
		repoURL: string
		// version is the addon's version parameter: an exact chart version, or a range within one major
		// (^2, ~2.5.0, 2.x, >=2.3 <3), which every installer resolves to the newest chart in it.
		version: string
		// minVersion is the oldest chart the addon's values and definitions work with, if any.
		minVersion?: string
		// majors are the ones the addon has definitions for, when it ships a set per major.
		majors?: [...int]
	}
	// values are the addon's own, as defaults the user's values can override. Empty with charts.
	values: {...}
	// charts, when set, are the charts to install from chart.repoURL at chart.version (or their own), in order, in place of
	// chart.source alone. The user's values are then keyed by chart name, and releaseName is refused for more than one.
	charts?: [...#Chart]
	#Chart: {
		// name is the chart's release, and its component, HelmRelease or Argo CD Application.
		name: string
		// source is the chart in the repository.
		source: *name | string
		// version is the chart's own version, for a chart released on a line of its own; chart.version otherwise.
		version?: string
		values: {...}
		// after names the earlier charts this one waits for.
		after: *[] | [...string]
		// crds marks a chart of CRDs alone, whose Argo CD Application keepCRDs leaves without the deleting finalizer.
		crds: *false | bool
		// skipCRDs installs the chart without its crds/ folder, on every installer, for CRDs the addon applies itself.
		skipCRDs: *false | bool
		// health is the vela installer's helmchart healthStatus, so a chart waiting for this one waits for it.
		health?: [...{...}]
	}

	// releaseFrom names a component output holding the release, for the vela installer to read when the user named
	// none: the migrations' record sets it.
	releaseFrom?: string
	// chartsAfter names components of the addon's own that every chart waits for, on every installer: a chart with
	// after waits for them through the charts it names. Disabling the addon deletes them after the charts.
	chartsAfter: *[] | [...string]
	// keepCRDs leaves the chart's CRDs, and every custom resource in them, when the vela installer or Flux uninstalls.
	keepCRDs: *true | bool

	// crdJob, when set, applies the CRDs from the project's manifests in a Job on each cluster, ahead of every chart,
	// on every installer, and the charts install without their crds/. Helm never upgrades crds/, and a large set passes
	// the 1 MiB Secret Helm keeps a release in. The Job is named for its spec, so another version, mirror or script
	// runs it again. Disabling the addon leaves the CRDs, and every custom resource in them.
	crdJob?: {
		// urls are the CRD manifests for chart.version, which must then be exact. All are downloaded before any applies.
		urls: [string, ...string]
		// fieldManager owns the fields the Job applies.
		fieldManager: *"\(N)-addon" | string
		// script is shell run after the CRDs apply, with FIELD_MANAGER set, kubectl, curl and yq on the path, and only
		// /tmp writable.
		script?: string
		// env are more environment variables for script.
		env: *[] | [...{name: string, value: string}]
		// rules are the RBAC rules script needs beyond applying CustomResourceDefinitions.
		rules: *[] | [...{...}]
	}

	// Aliases: inside a component, name and namespace are the component's own fields.
	let N = name

	// The release keeps the component's name unless the user names an existing one to take over.
	let R = [if parameter.releaseName != _|_ {parameter.releaseName}, N][0]
	let NS = namespace

	_with: parameter.installWith
	_chart: {
		source: chart.source
		repoURL: [if parameter.chart.repoURL != _|_ {parameter.chart.repoURL}, chart.repoURL][0]
		version: chart.version
	}
	_values: values
	if parameter.values != _|_ if charts == _|_ {
		_values: parameter.values
	}

	// _charts are the charts to install, in order, each with the values and release it gets.
	_charts: [
		if charts == _|_ {name: N, source: chart.source, version: _chart.version, values: _values, after: [], crds: false, skipCRDs: crdJob != _|_, release: R},
		if charts != _|_ for c in charts {
			name:   c.name
			source: c.source
			version: [if c.version != _|_ {c.version}, _chart.version][0]
			values: c.values
			if parameter.values != _|_ if parameter.values[c.name] != _|_ {
				values: parameter.values[c.name]
			}
			after:    c.after
			crds:     c.crds
			skipCRDs: c.skipCRDs || crdJob != _|_
			if c.health != _|_ {health: c.health}
			release: [if len(charts) == 1 if parameter.releaseName != _|_ {parameter.releaseName}, c.name][0]
		},
	]
	let Names = [for c in _charts {c.name}]

	// Each comparator of a version or range, as Helm's semver reads it: an operator, then a version whose missing or
	// x parts count as 0. A pre-release counts as its release.
	let V = chart.version
	let Term = "^(=|\\^|~|>=|<=|>|<)?v?([0-9]+)(?:\\.([0-9]+|[xX*]))?(?:\\.([0-9]+|[xX*]))?(-[0-9A-Za-z.-]+)?(\\+[0-9A-Za-z.-]+)?$"
	let Num = "^[0-9]+$"
	_terms: strings.Fields(regexp.ReplaceAll("(>=|<=|>|<|=|\\^|~)\\s+", strings.Replace(V, ",", " ", -1), "${1}"))
	_bounds: [for t in _terms if t =~ Term {
		let m = regexp.FindSubmatch(Term, t)
		op: m[1]
		v: [strconv.Atoi(m[2]), for x in m[3:5] {[if x =~ Num {strconv.Atoi(x)}, 0][0]}]
		exact: m[3] =~ Num && m[4] =~ Num && op =~ "^=?$"
		// wild is a bound whose x or missing minor reaches every minor of its major, such as ^0, ~0 or 0.x.
		wild: !(m[3] =~ Num) && op =~ "^(=|\\^|~|<=)?$"
	}]
	_parsed: len(_terms) > 0 && len(_bounds) == len(_terms)
	_exact: [if len(_bounds) == 1 if _bounds[0].exact {true}, false][0]
	_lowers: [for b in _bounds if b.op =~ "^(=|\\^|~|>=|>)?$" {b}]
	_uppers: [for b in _bounds if b.op =~ "^(=|\\^|~|<=|<)?$" {b}]
	// _major is the version's: the first number in it.
	_major: int
	if _parsed {
		_major: _bounds[0].v[0]
	}

	// On 0.x each minor can break, as a major can from 1.0.0: a range stays within one 0.x minor, Minor.
	let Minor = [if _parsed {_bounds[0].v[1]}, 0][0]
	let Min = [if chart.minVersion != _|_ if chart.minVersion =~ Term {
		[for x in regexp.FindSubmatch(Term, chart.minVersion)[2:5] {[if x =~ Num {strconv.Atoi(x)}, 0][0]}]
	}, []][0]

	_versionProblems: [
		if !_parsed {"version \(V) is not a chart version or a range such as ^2, ~2.5.0 or >=2.3 <3"},
		if _parsed if len(_lowers) == 0 {"version \(V) has no lower bound: start it with >=, or use ^ or ~"},
		if _parsed if len(_uppers) == 0 if _major > 0 {"version \(V) has no upper bound, so it would move to the next major: bound it, such as ^\(_major)"},
		if _parsed if len(_uppers) == 0 if _major == 0 {"version \(V) has no upper bound, so it would move to the next 0.x minor: bound it, such as ~0.\(Minor).0"},
		if _parsed if chart.majors != _|_ if !list.Contains(chart.majors, _major) {
			"version \(V) is major \(_major): this addon has definitions for major \(strings.Join([for m in chart.majors {"\(m)"}], " and "))"
		},
		// A bound below the next major's first release, such as the <3 of >=2.3 <3, stays within this one.
		for b in _bounds if _parsed if b.v[0] != _major if !(b.op == "<" && b.v[0] == _major+1 && b.v[1] == 0 && b.v[2] == 0) {
			"version \(V) spans more than one major: keep it within one, such as ^\(_major)"
		},
		// Likewise on 0.x a bound below the next minor's first release, such as the <0.11 of >=0.10.2 <0.11.
		for b in _bounds if _parsed if _major == 0
		if !(b.v[0] == 0 && b.v[1] == Minor && !b.wild) if !(b.op == "<" && b.v[0] == 0 && b.v[1] == Minor+1 && b.v[2] == 0) {
			"version \(V) spans more than one 0.x minor: keep it within one, such as ~0.\(Minor).0"
		},
		for b in _lowers if parameter.chartInstall if _parsed if len(Min) == 3
		if b.v[0] < Min[0] || (b.v[0] == Min[0] && (b.v[1] < Min[1] || (b.v[1] == Min[1] && b.v[2] < Min[2]))) {
			[if _exact {"version \(V) is older than \(chart.minVersion), the oldest this addon supports"},
				"version \(V) starts below \(chart.minVersion), the oldest this addon supports"][0]
		},
		if parameter.chartInstall && crdJob != _|_ && _parsed && !_exact {
			"version \(V) is a range, and the CRDs Job applies one release's CRDs: give an exact version"
		},
		if parameter.chartInstall && _with == "vela" && _parsed && !_exact && _chart.repoURL =~ "^oci://" {
			"version \(V) is a range, and the vela installer pulls an OCI chart by its exact version: give one"
		},
	]
	if len(_versionProblems) > 0 {
		_refuseVersion: "\(_versionProblems[0])": true & false
	}

	_chartProblems: [
		if charts != _|_ for i, c in charts if list.Contains([for x in list.Slice(charts, 0, i) {x.name}], c.name) {
			"chart \(c.name) is listed twice"
		},
		if charts != _|_ for i, c in charts for a in c.after if !list.Contains([for x in list.Slice(charts, 0, i) {x.name}], a) {
			"chart \(c.name) waits for \(a), which is not an earlier chart"
		},
		if charts != _|_ if !list.Contains([for c in charts {c.source}], chart.source) {
			"chart.source \(chart.source) must be one of the charts' sources, for the migrations to resolve a version range against"
		},
		if charts != _|_ if len(values) > 0 {
			"set each chart's values on its entry in charts, not in _install.values"
		},
		if charts != _|_ if len(charts) > 1 if parameter.releaseName != _|_ {
			"releaseName names one release, and this addon installs \(len(charts)) charts (\(strings.Join(Names, ", "))): leave it unset"
		},
		if charts != _|_ if parameter.values != _|_ for k, _ in parameter.values if !list.Contains(Names, k) {
			"values is keyed by chart on this addon: \(k) is not one of \(strings.Join(Names, ", "))"
		},
	]
	if len(_chartProblems) > 0 {
		_refuseCharts: "\(_chartProblems[0])": true & false
	}

	// Addon templates take no errs, so a refusal is a conflict whose path is the message.
	if !parameter.chartInstall && parameter.installWith != "vela" {
		_refuse: "installWith has no effect with chartInstall false, which installs no chart: set one": true & false
	}

	// Argo CD applies a chart's objects without Helm's ownership marks, so the vela installer's Helm install can't take
	// them over. Each level of the context is optional, hence the nesting.
	let Was = [if context.addon.previousParameters != _|_ if context.addon.previousParameters.installWith != _|_ {context.addon.previousParameters.installWith}, ""][0]
	if parameter.chartInstall && _with == "vela" && Was == "argo" {
		let Apps = [for c in _charts {"argocd/\(c.name)"}]
		let Hand = [
			if len(_charts) == 1 {
				"remove the finalizer from Argo CD Application \(Apps[0]), label every object in its status.resources app.kubernetes.io/managed-by=Helm and annotate it meta.helm.sh/release-name=\(_charts[0].release) and meta.helm.sh/release-namespace=\(NS)"
			},
			"remove the finalizer from Argo CD Application \(strings.Join([for c in _charts {"argocd/\(c.name) for release \(c.release)"}], ", ")), label every object in each one's status.resources app.kubernetes.io/managed-by=Helm and annotate it meta.helm.sh/release-name with its release and meta.helm.sh/release-namespace=\(NS)",
		][0]
		_refuseSwitch: "switching installWith from argo to vela: Helm won't take over what Argo CD applied, which carries no Helm ownership. Either disable the addon and enable it again with installWith=vela, which reinstalls the chart and keeps its CRDs and custom resources, or move it in place by hand: \(Hand), upgrade the addon with chartInstall=false installWith=vela, then with chartInstall=true": true & false
	}

	// _crds is the CRDs Job, its access and its clean-up, when crdJob is set.
	_crds: {
		let SA = "\(N)-crds"
		access: "\(N)-crds-access"
		if crdJob != _|_ {
			let Script = strings.Join([
				"""
					set -eu
					mkdir -p /tmp/crds
					n=0
					for url in $CRDS; do
						n=$((n + 1))
						curl -fsSL "$url" -o "/tmp/crds/$n.yaml"
					done
					kubectl apply --server-side --force-conflicts --field-manager="$FIELD_MANAGER" -f /tmp/crds/
					""",
				if crdJob.script != _|_ {crdJob.script},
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
						{name: "CRDS", value: strings.Join(crdJob.urls, " ")},
						{name: "FIELD_MANAGER", value: crdJob.fieldManager},
						for e in crdJob.env {e},
					]
				}
				traits: [{type: "service-account", properties: name: SA}, {
					type: "json-patch"
					properties: operations: [
						// A Job past its backoffLimit stays failed under the same name, so the chart would wait on it for good.
						{op: "add", path: "/spec/backoffLimit", value: 1000},
						{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
						{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
							allowPrivilegeEscalation: false
							readOnlyRootFilesystem:   true
							capabilities: drop: ["ALL"]
						}},
						{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}]},
						{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}]},
					]
				}]
			}

			// A Job's pod template can't change, so another version, mirror or script is another Job.
			job: Spec & {name: "\(N)-crds-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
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
						for r in crdJob.rules {r},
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

		// first names what every chart waits for.
		first: [if crdJob != _|_ {_crds.job.name}]
	}

	// The workflow: a check that nothing else manages the releases, where this install is new to them; the steps that
	// apply the Application; then, on flux and argo, a wait until Flux or Argo CD has the charts up, which their
	// HelmReleases and Applications, healthy once applied, don't give; then the addon's steps in ready.after. Both checks are the step definition the addon
	// ships from hack/addon-install/check.cue, the one kind applied ahead of the Application.
	//
	// deploySteps, when the addon or its migrations set them, replace the default: a deploy step per topology policy
	// with every override policy, as KubeVela writes for an addon with no workflow, limited to the addon's own
	// components by an override. KubeVela adds the components a crate needs, and their steps, to a workflow the addon
	// writes.
	deploySteps?: [...{...}]
	// topologies place the charts: the wait reads their HelmReleases or Applications on those clusters.
	topologies: *Topologies | [...string]
	let Check = "\(context.metadata.name)-install-check"
	let Own = "\(context.metadata.name)-components"
	let Checked = [for c in _charts {name: c.name, source: c.source, release: c.release}]
	let Previous = [if context.addon.previousParameters != _|_ {context.addon.previousParameters}, {}][0]
	// A first install of the charts: a fresh enable, or charts switched on after definitions alone.
	let First = (context.addon.previousParameters == _|_ && context.addon.previousVersion == _|_) || [if Previous.chartInstall != _|_ {Previous.chartInstall}, true][0] == false
	let Switched = context.addon.previousParameters != _|_ && [if Previous.installWith != _|_ {Previous.installWith}, "vela"][0] != _with
	let Overrides = [for p in output.spec.policies if p.type == "override" {p.name}]
	let Topologies = [for p in output.spec.policies if p.type == "topology" {p.name}]
	_deploySteps: [
		if deploySteps != _|_ for s in deploySteps {s},
		if deploySteps == _|_ for t in Topologies {name: "deploy-\(t)", type: "deploy", properties: policies: [for o in Overrides {o}, t]},
		if deploySteps == _|_ if len(Topologies) == 0 {name: "deploy", type: "deploy", properties: policies: Overrides},
	]
	// ready places the wait for the charts on flux and argo, and the addon's steps that need them up.
	ready: {
		// wait puts install-ready after the deploy steps. An addon whose deploy steps leave a cluster out at run time sets
		// it false and places waitOn after each deploy itself, under the deploy's if.
		wait: *true | bool
		// waitOn is install-ready for the charts on the clusters the topology policies in policies place them on: one step
		// on flux and argo, none on vela or with chartInstall false. (_install.ready.waitOn & {name: ..., policies: [...]}).steps
		// places it.
		waitOn: {
			name: *"install-ready" | string
			policies: [...string]
			let Name = name
			let Policies = policies
			steps: [if parameter.chartInstall && _with != "vela" {
				name: Name
				type: Check
				// Flux gives an install or upgrade 5 minutes, and installs the charts in order.
				timeout: "\(5*(len(_charts)+1))m"
				properties: {check: "ready", installWith: _with, namespace: NS, charts: Checked, policies: Policies}
			}]
		}
		// after are the addon's own steps that need the charts up: after install-ready on flux and argo, after the deploy
		// steps on vela, whose helmchart components wait for their charts. A step there waiting for the addon's own
		// objects holds the addon's health until they are up.
		after: *[] | [...{...}]
	}
	steps: [
		if parameter.chartInstall && (First || Switched) {
			name: "install-owners"
			type: Check
			properties: {check: "owners", installWith: _with, namespace: NS, repoURL: _chart.repoURL, charts: [for c in _charts {name: c.name, source: c.source, release: c.release, version: c.version, values: c.values, crds: !c.skipCRDs}]}
		},
		for s in _deploySteps {s},
		if ready.wait for s in (ready.waitOn & {policies: topologies}).steps {s},
		for s in ready.after {s},
	]
	_ownComponents: {
		name: Own
		type: "override"
		properties: selector: [for c in output.spec.components {c.name}]
	}

	// Waits is what the Flux or Argo CD component waits for.
	let Waits = [for n in _crds.first {n}, for n in chartsAfter {n}]

	// Every installer names the release the same, in the target namespace. Switching installer is still a reinstall: the
	// old installer uninstalls the release, and the new one installs it again. The CRDs, and every custom resource, stay.
	components: [
		for c in _charts if parameter.chartInstall && _with == "vela" {
			name: c.name
			type: "helmchart"
			let D = [for n in _crds.first {n}, if len(c.after) == 0 for n in chartsAfter {n}, for a in c.after {a}]
			if len(D) > 0 {dependsOn: D}
			properties: {
				// helmchart reads an OCI chart as one reference in source, and fetches any repoURL as an index.yaml.
				if _chart.repoURL =~ "^oci://" {
					chart: {source: "\(strings.TrimSuffix(_chart.repoURL, "/"))/\(c.source)", version: c.version}
				}
				if _chart.repoURL !~ "^oci://" {
					chart: {source: c.source, repoURL: _chart.repoURL, version: c.version}
				}
				release: {name: c.release, namespace: NS}
				values: c.values
				if c.health != _|_ {healthStatus: c.health}
				if c.skipCRDs {options: includeCRDs: false}
			}
			// The record names one release, so it renames a single chart's alone.
			if releaseFrom != _|_ if parameter.releaseName == _|_ if len(_charts) == 1 {
				inputs: [{from: releaseFrom, parameterKey: "release.name"}]
			}
		},
		if parameter.chartInstall && _with == "flux" {
			name: N
			type: "k8s-objects"
			if len(Waits) > 0 {dependsOn: Waits}
			properties: objects: [{
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
				metadata: {name: N, namespace: "vela-system"}
				spec: {
					url:      _chart.repoURL
					interval: "1h"
					if _chart.repoURL =~ "^oci://" {type: "oci"}
				}
			}, for c in _charts {
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
				metadata: {name: c.name, namespace: "vela-system"}
				spec: {
					interval:         "10m"
					releaseName:      c.release
					targetNamespace:  NS
					storageNamespace: NS
					chart: spec: {
						chart:   c.source
						version: c.version
						sourceRef: {kind: "HelmRepository", name: N, namespace: "vela-system"}
					}
					// Flux installs a release once those it depends on are Ready.
					if len(c.after) > 0 {dependsOn: [for a in c.after {name: a, namespace: "vela-system"}]}
					install: {createNamespace: true, crds: [if c.skipCRDs {"Skip"}, "CreateReplace"][0]}
					upgrade: crds: [if c.skipCRDs {"Skip"}, "CreateReplace"][0]
					values: c.values
					// Helm leaves a resource carrying this policy at uninstall, and deletes a chart's templates/ CRDs
					// otherwise (it never deletes crds/). The patch touches CustomResourceDefinitions alone.
					if keepCRDs {
						postRenderers: [{kustomize: patches: [{
							target: kind: "CustomResourceDefinition"
							patch: """
								apiVersion: apiextensions.k8s.io/v1
								kind: CustomResourceDefinition
								metadata:
								  name: any
								  annotations:
								    helm.sh/resource-policy: keep
								"""
						}]}]
					}
				}
			}]
		},
		if parameter.chartInstall && _with == "argo" {
			name: N
			type: "k8s-objects"
			if len(Waits) > 0 {dependsOn: Waits}
			properties: objects: [for c in _charts {
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Application"
				metadata: {
					name:      c.name
					namespace: "argocd"
					// Without it, deleting the Application leaves everything it applied running. Argo CD
					// deletes the chart's CRDs too, unless they carry helm.sh/resource-policy: keep, so a
					// CRDs chart kept goes without.
					finalizers: [if !(c.crds && keepCRDs) {"resources-finalizer.argocd.argoproj.io"}]
				}
				spec: {
					project: "default"
					source: {
						// Argo CD reads an oci:// repoURL as the chart itself, and ignores chart.
						if _chart.repoURL =~ "^oci://" {
							repoURL: "\(strings.TrimSuffix(_chart.repoURL, "/"))/\(c.source)"
							path:    "."
						}
						if _chart.repoURL !~ "^oci://" {
							repoURL: _chart.repoURL
							chart:   c.source
						}
						targetRevision: c.version
						helm: {
							releaseName: c.release
							values:      yaml.Marshal(c.values)
							if c.skipCRDs {skipCrds: true}
						}
					}
					destination: {server: "https://kubernetes.default.svc", namespace: NS}
					syncPolicy: {
						automated: {prune: true, selfHeal: true}
						syncOptions: ["CreateNamespace=true", "ServerSideApply=true"]
						// Argo CD orders no Applications, and retries a failed sync only when told to: this one
						// fails until those it waits for have applied.
						if len(c.after) > 0 {
							retry: {limit: -1, backoff: {duration: "10s", factor: 2, maxDuration: "3m"}}
						}
					}
				}
			}]
		},
		if parameter.chartInstall && crdJob != _|_ for c in _crds.components {c},
	]
	// A chart that waits for another may hold objects only the other's controller can finalize (an operator's own
	// custom resources), so the vela installer uninstalls the charts in the reverse of their order. Every installer
	// deletes the components in chartsAfter after the charts.
	let Ordered = len([for c in _charts if len(c.after) > 0 {c}]) > 0 || len(chartsAfter) > 0
	// KubeVela deletes what it applied when the addon is disabled, CRDs included, and every
	// custom resource with them, unless this policy keeps them.
	policies: [
		if parameter.chartInstall && _with == "vela" && (keepCRDs || Ordered) {
			name: [if keepCRDs {"\(N)-keep-crds"}, "\(N)-gc-order"][0]
			type: "garbage-collect"
			properties: {
				if Ordered {order: "dependency"}
				if keepCRDs {
					rules: [{
						selector: {componentNames: Names, resourceTypes: ["CustomResourceDefinition"]}
						strategy: "never"
					}]
				}
			}
		},
		if parameter.chartInstall && _with != "vela" && len(chartsAfter) > 0 {
			name: "\(N)-gc-order"
			type: "garbage-collect"
			properties: order: "dependency"
		},
		if parameter.chartInstall && crdJob != _|_ for p in _crds.policies {p},
		if parameter.chartInstall && deploySteps == _|_ {_ownComponents},
	]
}

if parameter.chartInstall if len(_install.steps) > 0 {
	output: spec: workflow: steps: _install.steps
}
