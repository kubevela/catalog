// Installs an addon's Helm chart with KubeVela, Flux or Argo CD.
// Synced into addons/<addon>/resources/install.cue by hack/addon-install/sync.sh: edit hack/addon-install/install.cue.
//
// The addon's template sets _install.name, .namespace, .chart and .values, or .charts in place of .values for more
// than one chart, and _install.crdJob where a Job applies the CRDs (resources/crd-job.cue, synced beside this file).
// It lists _install.components and _install.policies in its Application's (by comprehension: addons compile without
// the CUE upgrade that allows list +). Installing a chart, this sets the Application's workflow to _install.steps:
// the addon's own deploy steps go in _install.deploySteps, and those that need the charts up in _install.ready.after,
// never in its workflow.
package main

import (
	"encoding/yaml"
	"list"
	"regexp"
	"strconv"
	"strings"
)

_install: {
	// name is the component's and the Helm release's; with charts, the Flux HelmRepository's.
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
		// ignoreDifferences is the chart's, without charts: see #Chart.
		ignoreDifferences?: [...{...}]
	}
	// values are the addon's own, as defaults the user's values can override. Empty with charts.
	values: {...}
	// charts, when set, are the charts to install from chart.repoURL at chart.version (or their own repository and
	// version), in order, in place of chart.source alone. The user's values are then keyed by chart name, and releaseName is refused for more than one.
	charts?: [...#Chart]
	#Chart: {
		// name is the chart's release, and its component, HelmRelease or Argo CD Application.
		name: string
		// source is the chart in the repository.
		source: *name | string
		// repoURL is the chart's own repository, for a chart published somewhere other than chart.repoURL. The
		// chart.repoURL parameter, a mirror, never moves it.
		repoURL?: string
		// version is the chart's own version, for a chart released on a line of its own; chart.version otherwise.
		version?: string
		values: {...}
		// after names the earlier charts this one waits for.
		after: *[] | [...string]
		// crds marks a chart of CRDs alone. No installer treats it apart: Helm never deletes crds/, Flux and the vela
		// installer keep templates/ CRDs with keepCRDs, and Argo CD never deletes a CRD when its Application goes.
		crds: *false | bool
		// skipCRDs installs the chart without its crds/ folder, on every installer, for CRDs the addon applies itself.
		skipCRDs: *false | bool
		// health is the vela installer's helmchart healthStatus, so a chart waiting for this one waits for it.
		health?: [...{...}]
		// valuesFrom names Secrets in vela-system whose values.yaml key the vela and Flux installers merge under
		// values:, which win over them. Argo CD reads none, so the addon writes those values into its Application
		// itself.
		valuesFrom: *[] | [...string]
		// waitFor names the addon's own components the chart is installed after, on every installer.
		waitFor: *[] | [...string]
		// ignoreDifferences are the fields Argo CD leaves out of its diff and its syncs, as its Application's
		// spec.ignoreDifferences takes them, with RespectIgnoreDifferences: those a controller writes into what the chart
		// applied, such as a webhook's caBundle, which would otherwise hold the Application OutOfSync and have each sync
		// put the chart's back.
		ignoreDifferences?: [...{...}]
	}

	// releaseFrom names a component output holding the release, for the vela installer to read when the user named
	// none: the migrations' record sets it.
	releaseFrom?: string
	// chartsAfter names components of the addon's own that every chart waits for, on every installer: a chart with
	// after waits for them through the charts it names. Disabling the addon deletes them after the charts.
	chartsAfter: *[] | [...string]
	// keepCRDs leaves the chart's CRDs, and every custom resource in them, when the vela installer or Flux uninstalls.
	// Argo CD leaves them either way.
	keepCRDs: *true | bool
	// crdNames are the CRDs the charts install, every one of them, for the owners check to read by name on vela. With
	// none, it lists every CRD in the cluster, each schema in full, into KubeVela's controller.
	crdNames?: [...string]

	// crdJob, when set, applies the CRDs from the project's manifests in a Job on each cluster (#CRDJob, in
	// resources/crd-job.cue), ahead of every chart, on every installer, and the charts install without their crds/.
	// Helm never upgrades crds/, and a large set passes the 1 MiB Secret Helm keeps a release in.
	crdJob?: {
		// urls are the CRD manifests for chart.version, which must then be exact. All are downloaded before any applies.
		urls?: [string, ...string]
		// fieldManager owns the fields the Job applies.
		fieldManager: *"\(N)-addon" | string
		// script is shell run after the CRDs apply, or alone without urls, with FIELD_MANAGER set, kubectl, curl and yq
		// on the path, and only /tmp writable.
		script?: string
		// env are more environment variables for script.
		env: *[] | [...{name: string, value: string}]
		// rules are the RBAC rules script needs beyond applying CustomResourceDefinitions.
		rules: *[] | [...{...}]
	}

	// Aliases: inside a component, name and namespace are the component's own fields.
	let N = name
	let CRDNames = crdNames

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
		if charts == _|_ {
			name: N, source: chart.source, repoURL: _chart.repoURL, version: _chart.version, values: _values, after: [], crds: false, skipCRDs: crdJob != _|_, valuesFrom: [], waitFor: [], release: R
			if chart.ignoreDifferences != _|_ {ignoreDifferences: chart.ignoreDifferences}
		},
		if charts != _|_ for c in charts {
			name:   c.name
			source: c.source
			repoURL: [if c.repoURL != _|_ {c.repoURL}, _chart.repoURL][0]
			version: [if c.version != _|_ {c.version}, _chart.version][0]
			values: c.values
			if parameter.values != _|_ if parameter.values[c.name] != _|_ {
				values: parameter.values[c.name]
			}
			after:    c.after
			crds:     c.crds
			skipCRDs: c.skipCRDs || crdJob != _|_
			if c.health != _|_ {health: c.health}
			if c.ignoreDifferences != _|_ {ignoreDifferences: c.ignoreDifferences}
			valuesFrom: c.valuesFrom
			waitFor:    c.waitFor
			release: [if len(charts) == 1 if parameter.releaseName != _|_ {parameter.releaseName}, c.name][0]
		},
	]
	let Names = [for c in _charts {c.name}]

	// _repos are the charts' repositories, chart.repoURL's first, each once: Flux's HelmRepositories, the first named
	// N and each other for the first chart from it.
	_repos: [{name: N, url: _chart.repoURL}, for i, c in _charts
		if c.repoURL != _chart.repoURL
		if !list.Contains([for x in list.Slice(_charts, 0, i) {x.repoURL}], c.repoURL) {name: c.name, url: c.repoURL}]
	let RepoName = {for r in _repos {(r.url): r.name}}
	// RepoHolder names the chart whose Flux component applies each HelmRepository: the first chart from it, else the
	// first chart.
	let RepoHolder = {for r in _repos {(r.name): [for c in _charts if c.repoURL == r.url {c.name}, for c in _charts {c.name}][0]}}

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
		if charts != _|_ if chart.ignoreDifferences != _|_ {
			"set ignoreDifferences on each chart in charts, not on chart"
		},
		if charts != _|_ if len(charts) > 1 if parameter.releaseName != _|_ {
			"releaseName names one release, and this addon installs \(len(charts)) charts (\(strings.Join(Names, ", "))): leave it unset"
		},
		if charts != _|_ if parameter.values != _|_ for k, _ in parameter.values if !list.Contains(Names, k) {
			"values is keyed by chart on this addon: \(k) is not one of \(strings.Join(Names, ", "))"
		},
		if crdNames != _|_ for n in crdNames if n !~ "^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)+$" {
			"crdNames: \(n) is not a CRD's name, <plural>.<group> in lower case"
		},
	]
	if len(_chartProblems) > 0 {
		_refuseCharts: "\(_chartProblems[0])": true & false
	}

	// A keep rule holds what it matches in the root ResourceTracker, which KubeVela re-applies from on every reconcile.
	// The helmchart component tracks its release's Helm Secrets as empty copies, so a kept one that Helm prunes, or
	// that a switch to Argo CD clears, comes back with no release in it and without the owner label Helm lists by, and
	// Helm's next install of the release fails on "release: already exists". Its Secrets are Helm's alone: no addon
	// rule may keep them.
	_keepProblems: [
		if parameter.chartInstall && _with == "vela"
		for p in output.spec.policies if p.type == "garbage-collect" if p.properties != _|_ if p.properties.rules != _|_
		for r in p.properties.rules if r.strategy != _|_ if r.strategy == "never"
		let Types = [if r.selector != _|_ if r.selector.componentTypes != _|_ {r.selector.componentTypes}, ["helmchart"]][0]
		let Kinds = [if r.selector != _|_ if r.selector.resourceTypes != _|_ {r.selector.resourceTypes}, ["Secret"]][0]
		let Kept = [if r.selector != _|_ if r.selector.resourceNames != _|_ {r.selector.resourceNames}, ["sh.helm.release.v1."]][0]
		let Components = [if r.selector != _|_ if r.selector.componentNames != _|_ {r.selector.componentNames}, Names][0]
		if list.Contains(Types, "helmchart") if list.Contains(Kinds, "Secret")
		if len([for n in Kept if strings.HasPrefix(n, "sh.helm.release.v1.") {n}]) > 0
		for c in _charts if list.Contains(Components, c.name) {
			"garbage-collect policy \(p.name) keeps the Helm release Secrets of chart \(c.name) (sh.helm.release.v1.\(c.release).v*): KubeVela then makes again, empty, any that Helm or a switch of installer removes, and Helm can no longer install the release. Name the kinds the rule keeps in resourceTypes, without Secret"
		},
	]
	if len(_keepProblems) > 0 {
		_refuseKeep: "\(_keepProblems[0])": true & false
	}

	// _crds is the CRDs Job, its access and its clean-up, when crdJob is set, from resources/crd-job.cue.
	_crds: {
		if crdJob != _|_ {
			let J = #CRDJob & crdJob & {name: N}
			job:        J.job
			components: J.components
			policies:   J.policies
		}

		// first names what every chart waits for.
		first: [if crdJob != _|_ {_crds.job.name}]
	}

	// The workflow: a check that nothing else manages the releases, where this install is new to them; on a switch away
	// from flux or argo, the handover from it; the steps that apply the Application; then, on flux and argo, a
	// wait until Flux or Argo CD has the charts up, which their HelmReleases and Applications, healthy once applied,
	// don't give; then the addon's steps in ready.after. The checks are the step definition the addon ships from
	// hack/addon-install/check.cue, the one kind applied ahead of the Application.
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
	let From = [if Previous.installWith != _|_ {Previous.installWith}, "vela"][0]
	let Switched = context.addon.previousParameters != _|_ && From != _with
	let LetGo = parameter.chartInstall && Switched && !First && From == "vela"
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
			properties: {
				check:       "owners"
				installWith: _with
				namespace:   NS
				repoURL:     _chart.repoURL
				charts: [for c in _charts {
					name: c.name, source: c.source, release: c.release, version: c.version, values: c.values, crds: !c.skipCRDs
					if c.repoURL != _chart.repoURL {repoURL: c.repoURL}
				}]
				if crdNames != _|_ {crdNames: CRDNames}
			}
		},
		// A switch away from Flux or Argo CD on running charts: it lets go of them first, leaving them running. Leaving
		// vela, KubeVela's clean-up lets them go (LetGo).
		if parameter.chartInstall && Switched && !First && From != "vela" {
			name: "install-handover"
			type: Check
			properties: {check: "handover", from: From, installWith: _with, namespace: NS, charts: Checked, policies: topologies}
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

	// _installerObjects are the kinds and names of what the Flux or Argo CD components apply.
	_installerObjects: [
		if _with == "flux" {kind: "HelmRepository", names: [for r in _repos {r.name}]},
		if _with == "flux" {kind: "HelmRelease", names: Names},
		if _with == "argo" {kind: "Application", names: Names},
	]

	// Deps are what each chart's component waits for, on every installer: the CRDs Job, the charts it names in after,
	// and chartsAfter through them, and its own waitFor. KubeVela's dependency-ordered clean-up deletes them in the
	// reverse order.
	let Deps = {for c in _charts {(c.name): [for n in _crds.first {n}, if len(c.after) == 0 for n in chartsAfter {n}, for a in c.after {a}, for w in c.waitFor {w}]}}

	// Each chart is a component of its own, named for the chart, on every installer. Every installer names the release
	// the same, in the target namespace, so a switch of installer hands the running release over in place
	// (install-handover).
	components: [
		for c in _charts if parameter.chartInstall && _with == "vela" {
			name: c.name
			type: "helmchart"
			if len(Deps[c.name]) > 0 {dependsOn: Deps[c.name]}
			properties: {
				// helmchart reads an OCI chart as one reference in source, and fetches any repoURL as an index.yaml.
				if c.repoURL =~ "^oci://" {
					chart: {source: "\(strings.TrimSuffix(c.repoURL, "/"))/\(c.source)", version: c.version}
				}
				if c.repoURL !~ "^oci://" {
					chart: {source: c.source, repoURL: c.repoURL, version: c.version}
				}
				release: {name: c.release, namespace: NS}
				values: c.values
				if len(c.valuesFrom) > 0 {valuesFrom: [for n in c.valuesFrom {kind: "Secret", name: n, namespace: "vela-system", key: "values.yaml"}]}
				if c.health != _|_ {healthStatus: c.health}
				if c.skipCRDs {options: includeCRDs: false}
			}
			// The record names one release, so it renames a single chart's alone.
			if releaseFrom != _|_ if parameter.releaseName == _|_ if len(_charts) == 1 {
				inputs: [{from: releaseFrom, parameterKey: "release.name"}]
			}
		},
		for c in _charts if parameter.chartInstall && _with == "flux" {
			name: c.name
			type: "k8s-objects"
			if len(Deps[c.name]) > 0 {dependsOn: Deps[c.name]}
			properties: objects: [for r in _repos if RepoHolder[r.name] == c.name {
				apiVersion: "source.toolkit.fluxcd.io/v1"
				kind:       "HelmRepository"
				metadata: {name: r.name, namespace: "vela-system"}
				spec: {
					url:      r.url
					interval: "1h"
					if r.url =~ "^oci://" {type: "oci"}
				}
			}, {
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
				metadata: {name: c.name, namespace: "vela-system"}
				spec: {
					interval: "10m"
					// A switch away suspends it (install-handover); a switch back that finds it here resumes it.
					suspend:          false
					releaseName:      c.release
					targetNamespace:  NS
					storageNamespace: NS
					chart: spec: {
						chart:   c.source
						version: c.version
						sourceRef: {kind: "HelmRepository", name: RepoName[c.repoURL], namespace: "vela-system"}
					}
					// Flux installs a release once those it depends on are Ready.
					if len(c.after) > 0 {dependsOn: [for a in c.after {name: a, namespace: "vela-system"}]}
					install: {createNamespace: true, crds: [if c.skipCRDs {"Skip"}, "CreateReplace"][0]}
					upgrade: crds: [if c.skipCRDs {"Skip"}, "CreateReplace"][0]
					values: c.values
					if len(c.valuesFrom) > 0 {valuesFrom: [for n in c.valuesFrom {kind: "Secret", name: n, valuesKey: "values.yaml"}]}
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
		for c in _charts if parameter.chartInstall && _with == "argo" {
			name: c.name
			type: "k8s-objects"
			if len(Deps[c.name]) > 0 {dependsOn: Deps[c.name]}
			properties: objects: [{
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Application"
				metadata: {
					name:      c.name
					namespace: "argocd"
					// Without it, deleting the Application leaves everything it applied running. With it, Argo CD
					// deletes all of it but the CRDs, which it never deletes.
					finalizers: ["resources-finalizer.argocd.argoproj.io"]
				}
				spec: {
					project: "default"
					source: {
						// Argo CD reads an oci:// repoURL as the chart itself, and ignores chart.
						if c.repoURL =~ "^oci://" {
							repoURL: "\(strings.TrimSuffix(c.repoURL, "/"))/\(c.source)"
							path:    "."
						}
						if c.repoURL !~ "^oci://" {
							repoURL: c.repoURL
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
					if c.ignoreDifferences != _|_ {ignoreDifferences: c.ignoreDifferences}
					syncPolicy: {
						automated: {prune: true, selfHeal: true}
						// A sync leaves the fields ignoreDifferences names as the controller wrote them.
						syncOptions: ["CreateNamespace=true", "ServerSideApply=true", if c.ignoreDifferences != _|_ {"RespectIgnoreDifferences=true"}]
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
	// custom resources), so every installer uninstalls the charts in the reverse of their order: a HelmRelease or an
	// Argo CD Application stays, Terminating, until Flux or Argo CD has removed what it installed. Every installer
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
		if parameter.chartInstall && _with != "vela" && (Ordered || LetGo) {
			name: [if Ordered {"\(N)-gc-order"}, "\(N)-let-go"][0]
			type: "garbage-collect"
			properties: {
				if Ordered {order: "dependency"}

				// Leaving vela, the clean-up takes KubeVela's marks off the helmchart components' objects and leaves them
				// running for the new installer, a chart's own HelmReleases and Applications among them. The rules ahead
				// of it keep the new installer's own objects deleted as usual, should the addon be disabled before its
				// next upgrade: their components have the charts' names, so they are named.
				if LetGo {
					rules: [for k in _installerObjects {
						selector: {componentNames: Names, resourceTypes: [k.kind], resourceNames: k.names}
						strategy:    "onAppUpdate"
						propagation: "cascading"
					}, {
						// The helmchart component's own record of each release, <release>-helm-release, goes: no other
						// installer reads it, and a later install on vela would refuse it as an object no Application
						// manages.
						selector: {componentNames: Names, resourceTypes: ["ConfigMap"], resourceNames: [for c in _charts {"\(c.release)-helm-release"}]}
						strategy:    "onAppUpdate"
						propagation: "cascading"
					}, {
						selector: componentNames: Names
						strategy:    "onAppUpdate"
						propagation: "orphan"
					}]
				}
			}
		},
		// The vela installer's keep rule records the charts' CRDs in the root ResourceTracker, which outlives a switch,
		// and KubeVela re-applies what that tracker records on every reconcile. Off vela the CRDs are Flux's or Argo
		// CD's, which drop KubeVela's marks, so KubeVela only reads them; its refusal to apply over them otherwise fails
		// every reconcile, and the Application's status changes with each, until no update to it can land.
		if parameter.chartInstall && _with != "vela" {
			name: "\(N)-installed-crds"
			type: "read-only"
			properties: rules: [{selector: {componentNames: Names, resourceTypes: ["CustomResourceDefinition"]}}]
		},
		// KubeVela applies over an object no Application owns only when told to. Each helmchart component's record of its
		// release, <release>-helm-release, is read by nothing else, so a vela install takes it over wherever it was left.
		// The handover leaves the release's objects owned by no Application too: on a switch to vela, the helmchart
		// components take them over.
		if parameter.chartInstall && _with == "vela" {
			name: "\(N)-take-over"
			type: "take-over"
			properties: rules: [
				{selector: {componentNames: Names, resourceTypes: ["ConfigMap"], resourceNames: [for c in _charts {"\(c.release)-helm-release"}]}},
				if Switched && !First {selector: componentNames: Names},
			]
		},
		if parameter.chartInstall && crdJob != _|_ for p in _crds.policies {p},
		if parameter.chartInstall && deploySteps == _|_ {_ownComponents},
	]
}

if parameter.chartInstall if len(_install.steps) > 0 {
	output: spec: workflow: steps: _install.steps
}
