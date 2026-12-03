// The shared install's checks around its charts, as a workflow step of the addon's own: before them, that nothing else
// already manages their releases; after them, that Flux or Argo CD has the charts up.
// Synced into <addon>/definitions/<addon>-install-check.cue by hack/addon-install/sync.sh, named for the addon:
// edit hack/addon-install/check.cue. An addon ships it as a step definition, the one kind applied ahead of its
// Application.
import (
	"encoding/json"
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"cert-manager-install-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Checks the cert-manager addon's chart install: that nothing else manages its releases, then that Flux or Argo CD has it up."
}
template: {
	let NS = parameter.namespace
	let Charts = parameter.charts
	// Own marks what this Application applied, as against what anyone else did.
	let Own = context.name

	// owners refuses a release another Argo CD Application or Flux HelmRelease manages, on the hub. Two installers
	// on one release fight over it, and deleting the other one the usual way deletes the tool.
	if parameter.check == "owners" {
		_apps: kube.#List & {$params: resource: {apiVersion: "argoproj.io/v1alpha1", kind: "Application"}}
		// Flux 2.3 and later serve HelmRelease v2.
		_releases: kube.#List & {$params: resource: {apiVersion: "helm.toolkit.fluxcd.io/v2", kind: "HelmRelease"}}
		// $returns is filled only once a list has run; before then, nothing is known. A list fails where the kind
		// isn't served: no Argo CD, or no Flux, has no owner to find.
		_listed: _apps.$returns != _|_ && _releases.$returns != _|_
		_items: {
			apps: [if _apps.$returns != _|_ if _apps.$returns.err == _|_ if _apps.$returns.values.items != _|_ for a in _apps.$returns.values.items {a}]
			releases: [if _releases.$returns != _|_ if _releases.$returns.err == _|_ if _releases.$returns.values.items != _|_ for r in _releases.$returns.values.items {r}]
		}
		let Mine = {
			_o: {...}
			out: [if _o.metadata.labels != _|_ if _o.metadata.labels["app.oam.dev/name"] != _|_ {_o.metadata.labels["app.oam.dev/name"] == Own}, false][0]
		}

		// An Application on this cluster's API server, into the namespace, from the chart or naming the release; with no
		// releaseName, Argo CD names the release after the Application.
		_argo: [for a in _items.apps if !(Mine & {_o: a}).out
			let D = [if a.spec.destination != _|_ {a.spec.destination}, {}][0]
			let Namespace = [if D.namespace != _|_ {D.namespace}, ""][0]
			let Server = [if D.server != _|_ {D.server}, ""][0]
			let Cluster = [if D.name != _|_ {D.name}, ""][0]
			if Namespace == NS
			if Server == "https://kubernetes.default.svc" || Cluster == "in-cluster" || (Server == "" && Cluster == "")
			let Sources = [if a.spec.source != _|_ {a.spec.source}, if a.spec.sources != _|_ for s in a.spec.sources {s}]
			for s in Sources if s.chart != _|_ || s.helm != _|_
			let Chart = [if s.chart != _|_ {s.chart}, ""][0]
			let Release = [if s.helm != _|_ if s.helm.releaseName != _|_ {s.helm.releaseName}, a.metadata.name][0]
			for c in Charts if Chart == c.source || Release == c.release {
				name:      a.metadata.name
				namespace: a.metadata.namespace
				release:   c.release
			}]

		// A HelmRelease installing on this cluster whose release and storage namespace are one of the charts'. Flux names
		// the release <targetNamespace>-<name> unless releaseName is set, and keeps it in storageNamespace, else the
		// targetNamespace, else its own.
		_flux: [for r in _items.releases if !(Mine & {_o: r}).out if r.spec.kubeConfig == _|_
			let T = [if r.spec.targetNamespace != _|_ {r.spec.targetNamespace}, ""][0]
			let Release = [if r.spec.releaseName != _|_ {r.spec.releaseName}, if T != "" {"\(T)-\(r.metadata.name)"}, r.metadata.name][0]
			let Storage = [if r.spec.storageNamespace != _|_ {r.spec.storageNamespace}, if T != "" {T}, r.metadata.namespace][0]
			for c in Charts if Release == c.release && Storage == NS {
				name:      r.metadata.name
				namespace: r.metadata.namespace
				release:   c.release
				let Ref = [if r.spec.chart != _|_ if r.spec.chart.spec != _|_ if r.spec.chart.spec.sourceRef != _|_ {r.spec.chart.spec.sourceRef}, if r.spec.chartRef != _|_ {r.spec.chartRef}, {}][0]
				source: [if Ref.kind != _|_ if Ref.name != _|_ {
					kind:      Ref.kind
					name:      Ref.name
					namespace: [if Ref.namespace != _|_ {Ref.namespace}, r.metadata.namespace][0]
				}]
			}]

		let Vela = [if parameter.installWith == "vela" {" With installWith=vela, first label and annotate what it applied for Helm, as the addon's docs show under Already running the tool."}, ""][0]
		_problems: [
			for a in _argo {
				"release \(a.release) in \(NS) is already managed by Argo CD Application \(a.namespace)/\(a.name), and two installers would fight over it. Let it go first, which leaves it running: once Argo CD has no sync running on it, remove its finalizer (kubectl -n \(a.namespace) patch applications.argoproj.io \(a.name) --type=json -p '[{\"op\":\"remove\",\"path\":\"/metadata/finalizers\"}]'), then delete it (kubectl -n \(a.namespace) delete applications.argoproj.io \(a.name)), and enable the addon again. In that order: deleted with its finalizer, Argo CD deletes everything it installed; deleted mid-sync, the chart's hooks it was running keep Argo CD's hook finalizer and block the addon's install.\(Vela)"
			},
			for r in _flux {
				// HelmRepository, OCIRepository, GitRepository and Bucket, as kubectl names their resources.
				let Source = [for s in r.source {
					let K = strings.ToLower(s.kind)
					"; kubectl -n \(s.namespace) delete \([if strings.HasSuffix(K, "y") {strings.TrimSuffix(K, "y") + "ies"}, K + "s"][0]).source.toolkit.fluxcd.io \(s.name)"
				}, ""][0]
				"release \(r.release) in \(NS) is already managed by Flux HelmRelease \(r.namespace)/\(r.name), and two installers would fight over it. Let it go first, which leaves it running: suspend it (kubectl -n \(r.namespace) patch helmreleases.helm.toolkit.fluxcd.io \(r.name) --type=merge -p '{\"spec\":{\"suspend\":true}}'), then delete it and its source (kubectl -n \(r.namespace) delete helmreleases.helm.toolkit.fluxcd.io \(r.name)\(Source)), and enable the addon again. In that order: deleted while it isn't suspended, Flux uninstalls the release."
			},
		]
		if _listed && len(_problems) > 0 {
			refuse: builtin.#Fail & {$params: message: _problems[0]}
		}
	}

	// ready waits until each chart's HelmRelease or Argo CD Application is up on every cluster the policies place the
	// addon on, and fails on one that can't get there.
	if parameter.check == "ready" {
		_at: {
			if len(parameter.policies) > 0 {
				placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
			}
		}
		_placed: [if _at.placements != _|_ if _at.placements.$returns != _|_ for p in _at.placements.$returns.placements {p.cluster}]
		_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]
		let Kind = [if parameter.installWith == "flux" {"HelmRelease"}, "Application"][0]
		let Where = [if parameter.installWith == "flux" {"vela-system"}, "argocd"][0]
		_objects: {
			for cl in _clusters for c in Charts {
				"\(cl)/\(c.name)": kube.#Read & {$params: {
					// The hub reads as no cluster.
					cluster: [if cl == "local" {""}, cl][0]
					value: {
						apiVersion: [if parameter.installWith == "flux" {"helm.toolkit.fluxcd.io/v2"}, "argoproj.io/v1alpha1"][0]
						kind: Kind
						metadata: {name: c.name, namespace: Where}
					}
				}}
			}
		}
		// A HelmRelease waits on its HelmChart, which alone says when a version or chart can't be found: Flux stalls the
		// HelmChart, and leaves the HelmRelease waiting for its source.
		_helmCharts: {
			for cl in _clusters for c in Charts if parameter.installWith == "flux" {
				let R = _objects["\(cl)/\(c.name)"].$returns
				if R != _|_ if R.err == _|_ if R.value.status != _|_ if R.value.status.helmChart != _|_ {
					let P = strings.SplitN(R.value.status.helmChart, "/", 2)
					"\(cl)/\(c.name)": kube.#Read & {$params: {
						cluster: [if cl == "local" {""}, cl][0]
						value: {apiVersion: "source.toolkit.fluxcd.io/v1", kind: "HelmChart", metadata: {namespace: P[0], name: P[1]}}
					}}
				}
			}
		}
		_states: [for cl in _clusters for c in Charts {
			let R = _objects["\(cl)/\(c.name)"].$returns
			let HC = [if _helmCharts["\(cl)/\(c.name)"] != _|_ if _helmCharts["\(cl)/\(c.name)"].$returns != _|_ if _helmCharts["\(cl)/\(c.name)"].$returns.err == _|_ {_helmCharts["\(cl)/\(c.name)"].$returns.value}, {}][0]
			let At = [if len(_clusters) > 1 || cl != "local" {" on cluster \(cl)"}, ""][0]
			let What = "\(Kind) \(Where)/\(c.name)\(At)"
			[
				if R == _|_ {{phase: "waiting", message: "reading \(What)"}},
				if R.err != _|_ {{phase: "waiting", message: "\(What): \(R.err)"}},
				if parameter.installWith == "flux" {(#Flux & {_v: R.value, _chart: HC, _what: What}).state},
				(#Argo & {_v: R.value, _what: What}).state,
			][0]
		}]
		_failed: [for s in _states if s.phase == "failed" {s}]
		_waiting: [for s in _states if s.phase == "waiting" {s}]
		_listedAll: len(_states) > 0
		if len(_failed) > 0 {
			fail: builtin.#Fail & {$params: message: _failed[0].message}
		}
		if len(_failed) == 0 {
			wait: builtin.#ConditionalWait & {$params: {
				continue: _listedAll && len(_waiting) == 0
				if len(_waiting) > 0 {message: _waiting[0].message}
			}}
		}
	}

	// #Flux reads a HelmRelease: ready on Ready=True for its current generation, failed once Flux stops retrying it or
	// its HelmChart (Stalled=True), or reports a failure for its current generation.
	#Flux: {
		_v: {...}
		// _chart is the HelmChart it installs from, where Flux has made one.
		_chart: {...}
		_what: string
		// A HelmChart speaks for the release only once it carries the release's chart and version, as helm-controller
		// updates it after a change, and fetched for its own generation.
		let Want = [if _v.spec.chart != _|_ if _v.spec.chart.spec != _|_ {_v.spec.chart.spec}, {}][0]
		let Have = [if _chart.spec != _|_ {_chart.spec}, {}][0]
		let ChartFor = [if Want.chart != _|_ {Want.chart}, ""][0] == [if Have.chart != _|_ {Have.chart}, "-"][0] && [if Want.version != _|_ {Want.version}, "*"][0] == [if Have.version != _|_ {Have.version}, "*"][0]
		let ChartFetched = [if _chart.status != _|_ if _chart.status.observedGeneration != _|_ {_chart.status.observedGeneration}, -1][0] == [if _chart.metadata.generation != _|_ {_chart.metadata.generation}, 0][0]
		let ChartConditions = [if ChartFor && ChartFetched if _chart.status.conditions != _|_ {_chart.status.conditions}, []][0]
		let ChartStalled = [for c in ChartConditions if c.type == "Stalled" if c.status == "True" {c}]
		let Conditions = [if _v.status != _|_ if _v.status.conditions != _|_ {_v.status.conditions}, []][0]
		let Ready = [for c in Conditions if c.type == "Ready" {c}, {status: "Unknown", reason: "", message: "not reconciled yet"}][0]
		let Stalled = [for c in Conditions if c.type == "Stalled" if c.status == "True" {c}]
		let Observed = [if _v.status != _|_ if _v.status.observedGeneration != _|_ {_v.status.observedGeneration}, -1][0]
		let Current = Observed == [if _v.metadata.generation != _|_ {_v.metadata.generation}, 0][0]
		let Message = [if Ready.message != _|_ {Ready.message}, ""][0]
		state: [
			if len(Stalled) > 0 {{phase: "failed", message: "\(_what) stalled: \([if Stalled[0].message != _|_ {Stalled[0].message}, Message][0])"}},
			if Current && Ready.status == "True" {{phase: "ready", message: ""}},
			if Current && Ready.status == "False" && list.Contains(#FluxFailures, Ready.reason) {{phase: "failed", message: "\(_what): \(Message)"}},
			if len(ChartStalled) > 0 {{phase: "failed", message: "\(_what): its HelmChart \(_chart.metadata.namespace)/\(_chart.metadata.name) stalled: \([if ChartStalled[0].message != _|_ {ChartStalled[0].message}, ChartStalled[0].reason][0])"}},
			{phase: "waiting", message: "\(_what): \(Message)"},
		][0]
	}
	// #FluxFailures are the Ready=False reasons helm-controller gives a release it has given up on for this generation.
	#FluxFailures: ["InstallFailed", "UpgradeFailed", "RollbackFailed", "UninstallFailed", "TestFailed"]

	// #Argo reads an Argo CD Application: ready once Healthy and Synced, failed when its last sync failed or Argo CD
	// can't render the chart (a version or repository it can't find), each for the source the spec has now.
	#Argo: {
		_v: {...}
		_what: string
		let S = [if _v.status != _|_ {_v.status}, {}][0]
		let Health = [if S.health != _|_ if S.health.status != _|_ {S.health.status}, "Unknown"][0]
		let HealthMessage = [if S.health != _|_ if S.health.message != _|_ {": \(S.health.message)"}, ""][0]
		let Sync = [if S.sync != _|_ if S.sync.status != _|_ {S.sync.status}, "Unknown"][0]
		// Argo CD judges the source it last compared, which lags a change to the Application: its health, sync and
		// errors speak for the spec only once that source is the spec's, and a sync's only once it synced that source.
		let Source = json.Marshal([if _v.spec.sources != _|_ {_v.spec.sources}, if _v.spec.source != _|_ {_v.spec.source}, {}][0])
		let Compared = [if S.sync != _|_ if S.sync.comparedTo != _|_ {S.sync.comparedTo}, {}][0]
		let Current = Source == json.Marshal([if Compared.sources != _|_ {Compared.sources}, if Compared.source != _|_ {Compared.source}, null][0])
		let Op = [if S.operationState != _|_ {S.operationState}, {}][0]
		let Synced = [if Op.syncResult != _|_ {Op.syncResult}, {}][0]
		let OpCurrent = Source == json.Marshal([if Synced.sources != _|_ {Synced.sources}, if Synced.source != _|_ {Synced.source}, null][0])
		let Errors = [if S.conditions != _|_ for c in S.conditions if c.type =~ "Error$" {c}]
		// Argo CD's repo-server refusing connections, as it does while it starts, is no answer about the chart.
		let Unreachable = len(Errors) > 0 && [if Errors[0].message != _|_ {Errors[0].message}, ""][0] =~ "code = Unavailable|connection refused"
		state: [
			if Current && Health == "Healthy" && Sync == "Synced" {{phase: "ready", message: ""}},
			if OpCurrent if Op.phase != _|_ if Op.phase == "Failed" || Op.phase == "Error" {
				{phase: "failed", message: "\(_what) sync \(strings.ToLower(Op.phase)): \([if Op.message != _|_ {Op.message}, ""][0])"}
			},
			if Current && Unreachable {{phase: "waiting", message: "\(_what): Argo CD's repo-server isn't answering yet: \(Errors[0].message)"}},
			if Current && len(Errors) > 0 {{phase: "failed", message: "\(_what): \(Errors[0].type): \(Errors[0].message)"}},
			if !Current {{phase: "waiting", message: "\(_what): Argo CD hasn't compared its current source yet"}},
			{phase: "waiting", message: "\(_what) is \(Health) and \(Sync)\(HealthMessage)"},
		][0]
	}

	parameter: {
		// +usage=owners, before the charts: refuse a release another installer manages. ready, after them: wait until they are up
		check: "owners" | "ready"
		// +usage=What installs the charts
		installWith: "vela" | "flux" | "argo"
		// +usage=The namespace the releases install into
		namespace: string
		// +usage=The charts: each one's HelmRelease or Argo CD Application name, chart and release
		charts: [...{name: string, source: string, release: string}]
		// +usage=The topology policies that place the charts, for ready; none reads the hub
		policies: *[] | [...string]
	}
}
