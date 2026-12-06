// Installs an addon's Helm chart with KubeVela, Flux or Argo CD.
// Synced into addons/<addon>/resources/install.cue by hack/addon-install/sync.sh: edit hack/addon-install/install.cue.
//
// The addon's template sets _install.name, .namespace, .chart and .values, and lists
// _install.components and _install.policies in its Application's (by comprehension:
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
	// name is the component's and the Helm release's.
	name:      string
	namespace: string
	chart: {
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
	// values are the addon's own, as defaults the user's values can override.
	values: {...}
	// releaseFrom names a component output holding the release, for the vela installer to read when the user named
	// none: the migrations' record sets it.
	releaseFrom?: string
	// keepCRDs leaves the chart's CRDs, and every custom resource in them, when the vela installer uninstalls.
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
	if parameter.values != _|_ {
		_values: parameter.values
	}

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
	let Min = [if chart.minVersion != _|_ if chart.minVersion =~ Term {
		[for x in regexp.FindSubmatch(Term, chart.minVersion)[2:5] {[if x =~ Num {strconv.Atoi(x)}, 0][0]}]
	}, []][0]

	_versionProblems: [
		if !_parsed {"version \(V) is not a chart version or a range such as ^2, ~2.5.0 or >=2.3 <3"},
		if _parsed if len(_lowers) == 0 {"version \(V) has no lower bound: start it with >=, or use ^ or ~"},
		if _parsed if len(_uppers) == 0 {"version \(V) has no upper bound, so it would move to the next major: bound it, such as ^\(_major)"},
		if _parsed if chart.majors != _|_ if !list.Contains(chart.majors, _major) {
			"version \(V) is major \(_major): this addon has definitions for major \(strings.Join([for m in chart.majors {"\(m)"}], " and "))"
		},
		// A bound below the next major's first release, such as the <3 of >=2.3 <3, stays within this one.
		for b in _bounds if _parsed if b.v[0] != _major if !(b.op == "<" && b.v[0] == _major+1 && b.v[1] == 0 && b.v[2] == 0) {
			"version \(V) spans more than one major: keep it within one, such as ^\(_major)"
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

	// Addon templates take no errs, so a refusal is a conflict whose path is the message.
	if !parameter.chartInstall && parameter.installWith != "vela" {
		_refuse: "installWith has no effect with chartInstall false, which installs no chart: set one": true & false
	}

	// Every installer keeps the release in the target namespace under the same name, so switching installer adopts it.
	components: [
		if parameter.chartInstall && _with == "vela" {
			name: N
			type: "helmchart"
			properties: {
				chart: _chart
				release: {name: R, namespace: NS}
				values: _values
			}
			if releaseFrom != _|_ if parameter.releaseName == _|_ {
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
			}, {
				apiVersion: "helm.toolkit.fluxcd.io/v2"
				kind:       "HelmRelease"
				metadata: {name: N, namespace: "vela-system"}
				spec: {
					interval:         "10m"
					releaseName:      R
					targetNamespace:  NS
					storageNamespace: NS
					chart: spec: {
						chart:   _chart.source
						version: _chart.version
						sourceRef: {kind: "HelmRepository", name: N, namespace: "vela-system"}
					}
					install: {createNamespace: true, crds: "CreateReplace"}
					upgrade: crds: "CreateReplace"
					values: _values
				}
			}]
		},
		if parameter.chartInstall && _with == "argo" {
			name: N
			type: "k8s-objects"
			properties: objects: [{
				apiVersion: "argoproj.io/v1alpha1"
				kind:       "Application"
				metadata: {
					name:      N
					namespace: "argocd"
					// Without it, deleting the Application leaves everything it applied running. Argo CD
					// deletes the chart's CRDs too, unless they carry helm.sh/resource-policy: keep.
					finalizers: ["resources-finalizer.argocd.argoproj.io"]
				}
				spec: {
					project: "default"
					source: {
						repoURL:        _chart.repoURL
						chart:          _chart.source
						targetRevision: _chart.version
						helm: {releaseName: R, values: yaml.Marshal(_values)}
					}
					destination: {server: "https://kubernetes.default.svc", namespace: NS}
					syncPolicy: {
						automated: {prune: true, selfHeal: true}
						syncOptions: ["CreateNamespace=true", "ServerSideApply=true"]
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
				selector: {componentNames: [N], resourceTypes: ["CustomResourceDefinition"]}
				strategy: "never"
			}]
		},
	]
}
