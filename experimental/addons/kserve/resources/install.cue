// Installs an addon's Helm chart with KubeVela, Flux or Argo CD.
// Synced into addons/<addon>/resources/install.cue by hack/addon-install/sync.sh: edit hack/addon-install/install.cue.
//
// The addon's template sets _install.name, .namespace, .chart and .values, or .charts in place of .values for more
// than one chart, and lists _install.components and _install.policies in its Application's (by comprehension:
// addons compile without the CUE upgrade that allows list +).
package main

import (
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
	// charts, when set, are the charts to install from chart.repoURL at chart.version, in order, in place of
	// chart.source alone. The user's values are then keyed by chart name, and releaseName is refused for more than one.
	charts?: [...#Chart]
	#Chart: {
		// name is the chart's release, and its component, HelmRelease or Argo CD Application.
		name: string
		// source is the chart in the repository.
		source: *name | string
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
	// keepCRDs leaves the chart's CRDs, and every custom resource in them, when the vela installer or Flux uninstalls.
	keepCRDs: *true | bool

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
		if charts == _|_ {name: N, source: chart.source, values: _values, after: [], crds: false, skipCRDs: false, release: R},
		if charts != _|_ for c in charts {
			name:   c.name
			source: c.source
			values: c.values
			if parameter.values != _|_ if parameter.values[c.name] != _|_ {
				values: parameter.values[c.name]
			}
			after:    c.after
			crds:     c.crds
			skipCRDs: c.skipCRDs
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

	// Every installer keeps the release in the target namespace under the same name, so switching installer adopts it.
	components: [
		for c in _charts if parameter.chartInstall && _with == "vela" {
			name: c.name
			type: "helmchart"
			if len(c.after) > 0 {dependsOn: c.after}
			properties: {
				// helmchart reads an OCI chart as one reference in source, and fetches any repoURL as an index.yaml.
				if _chart.repoURL =~ "^oci://" {
					chart: {source: "\(strings.TrimSuffix(_chart.repoURL, "/"))/\(c.source)", version: _chart.version}
				}
				if _chart.repoURL !~ "^oci://" {
					chart: {source: c.source, repoURL: _chart.repoURL, version: _chart.version}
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
						version: _chart.version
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
						targetRevision: _chart.version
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
	]
	// KubeVela deletes what it applied when the addon is disabled, CRDs included, and every
	// custom resource with them, unless this policy keeps them.
	policies: [
		if parameter.chartInstall && _with == "vela" && keepCRDs {
			name: "\(N)-keep-crds"
			type: "garbage-collect"
			properties: rules: [{
				selector: {componentNames: Names, resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		},
		// KubeVela patches with a last-applied annotation holding the whole object, which a CRD over the API
		// server's 256 KiB annotation limit can't carry (kubevela#7782). Replacing writes no annotation; the
		// helmchart's Helm install has created the CRDs by then, and the ownership annotations it injects stay.
		if parameter.chartInstall && _with == "vela" {
			name: "\(N)-replace-crds"
			type: "resource-update"
			properties: rules: [{
				selector: {componentNames: Names, resourceTypes: ["CustomResourceDefinition"]}
				strategy: op: "replace"
			}]
		},
	]
}
