// The shared install's checks around its charts, as a workflow step of the addon's own: before them, that nothing else
// already manages their releases, and on a switch away from Flux or Argo CD, the handover from it; after them, that
// Flux or Argo CD has the charts up. It also makes the record the migrations' pre phase writes to, ahead of that phase.
// Synced into <addon>/definitions/<addon>-install-check.cue by hack/addon-install/sync.sh, named for the addon:
// edit hack/addon-install/check.cue. An addon ships it as a step definition, the one kind applied ahead of its
// Application.
import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
	"vela/builtin"
	"vela/kube"
	"vela/multicluster"
)

"chartless-guard-install-check": {
	type: "workflow-step"
	labels: "custom.definition.oam.dev/ui-hidden": "true"
	description: "Checks the chartless-guard addon's chart install: that nothing else manages its releases, then that Flux or Argo CD has it up."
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
					kind: Ref.kind
					name: Ref.name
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

		// Helm won't take a CRD that carries no Helm ownership into a release, and Argo CD applies a chart's CRDs without
		// it and leaves them when its Application goes. So on vela, the CRDs the addon's own Application applied, by
		// Argo CD's tracking annotation or label, or labelled for a release, get Helm's marks first. Argo CD drops its
		// annotation from what it keeps, so where only its managed fields are left, the Job renders the charts and
		// stamps those of them they render. Flux takes over what Argo CD applied as it is. A Job stamps them: patched
		// from a step, they would be recorded as the addon's and deleted with it.
		// With crdNames, the CRDs are read by name, the addon's own alone: a list reads every CRD in the cluster, each
		// schema in full, into the controller's memory.
		_crds: {
			if parameter.installWith == "vela" if parameter.crdNames == _|_ {
				list: kube.#List & {$params: resource: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition"}}
			}
			if parameter.installWith == "vela" if parameter.crdNames != _|_ {
				read: {for n in parameter.crdNames {
					"\(n)": kube.#Read & {$params: value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: n}}
				}}
			}
		}
		// _found are the CRDs once read, set only when every read has answered and none failed but for not found.
		_found: {
			if _crds.list != _|_ if _crds.list.$returns != _|_ if _crds.list.$returns.err == _|_ {
				items: [if _crds.list.$returns.values.items != _|_ for d in _crds.list.$returns.values.items {d}]
			}
			let Unread = [if _crds.read != _|_ for _, r in _crds.read
				let E = [if r.$returns != _|_ if r.$returns.err != _|_ {r.$returns.err}, if r.$returns != _|_ {""}, "unread"][0]
				if E != "" if E !~ "not found" {E}]
			if _crds.read != _|_ if len(Unread) == 0 {
				items: [for _, r in _crds.read if r.$returns.err == _|_ if r.$returns.value != _|_ {r.$returns.value}]
			}
		}
		_left: [if _found.items != _|_
			for d in _found.items
			let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
			let L = [if d.metadata.labels != _|_ {d.metadata.labels}, {}][0]
			if A["meta.helm.sh/release-name"] == _|_
			let Tracking = [if A["argocd.argoproj.io/tracking-id"] != _|_ {A["argocd.argoproj.io/tracking-id"]}, ""][0]
			let Instance = [if L["app.kubernetes.io/instance"] != _|_ {L["app.kubernetes.io/instance"]}, ""][0]
			for c in Charts if strings.HasPrefix(Tracking, "\(c.name):apiextensions.k8s.io/CustomResourceDefinition:") || Instance == c.name || Instance == c.release {
				name:    d.metadata.name
				release: c.release
			}]
		let Stamped = [for d in _left {d.name}]
		_managed: [if _found.items != _|_
			for d in _found.items
			let A = [if d.metadata.annotations != _|_ {d.metadata.annotations}, {}][0]
			if A["meta.helm.sh/release-name"] == _|_
			if !list.Contains(Stamped, d.metadata.name)
			let M = [if d.metadata.managedFields != _|_ for f in d.metadata.managedFields if f.manager != _|_ {f.manager}]
			if list.Contains(M, "argocd-controller") {d.metadata.name}]
		// The stamping runs on vela once the CRDs are read and nothing else owns the releases. Its Job's access, a
		// ClusterRole that may get and patch the CRDs it stamps by name, is there only while it runs: once it has
		// finished, or nothing is left to stamp, the access goes, and the step goes on once the role reads as gone.
		let Stamping = parameter.installWith == "vela" && _listed && len(_problems) == 0 && _found.items != _|_
		let Todo = len(_left)+len(_managed) > 0
		let Name = "chartless-guard-adopt-crds"
		let Pairs = strings.Join([for d in _left {"\(d.name)=\(d.release)"}], " ")
		let Candidates = strings.Join(_managed, " ")

		// helmchart reads an OCI chart as one reference, and any other through its repository's index.
		let Repo = [if parameter.repoURL != _|_ {parameter.repoURL}, ""][0]
		let Rendered = json.Marshal([for c in Charts {
			let R = [if c.repoURL != _|_ {c.repoURL}, Repo][0]
			release: c.release
			if R =~ "^oci://" {chart: "\(strings.TrimSuffix(R, "/"))/\(c.source)", repo: ""}
			if R !~ "^oci://" {chart: c.source, repo: R}
			version: [if c.version != _|_ {c.version}, ""][0]
			crds: [if c.crds != _|_ {c.crds}, true][0]
		}])
		let Inputs = {
			"charts.json": Rendered
			for i, c in Charts {"values-\(i).json": json.Marshal([if c.values != _|_ {c.values}, {}][0])}
		}

		// The step runs again while the Job stamps, finding fewer CRDs left each time, and a Job's pod template can't
		// change. So the Job is one per run of the step, for its charts, and what is left to stamp goes in as data.
		let Session = [if context.stepSessionID != _|_ {context.stepSessionID}, ""][0]
		let Job = "\(Name)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(Session+NS+json.Marshal(Inputs))), 0, 10))"
		let Account = {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: Name, namespace: "vela-system"}}
		let Role = {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRole"
			metadata: name: Name
			rules: [{
				apiGroups: ["apiextensions.k8s.io"]
				resources: ["customresourcedefinitions"]
				resourceNames: list.Concat([Stamped, _managed])
				verbs: ["get", "patch"]
			}]
		}
		let Binding = {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: Name
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: Name}
			subjects: [{kind: "ServiceAccount", name: Name, namespace: "vela-system"}]
		}

		// The Job as it stands, missing until this run of the step has made it.
		_stampJob: {
			if Stamping && Todo {
				read: kube.#Read & {$params: value: {apiVersion: "batch/v1", kind: "Job", metadata: {name: Job, namespace: "vela-system"}}}
			}
		}
		let J = [if _stampJob.read != _|_ if _stampJob.read.$returns != _|_ {_stampJob.read.$returns}, {}][0]
		let Status = [if J.err == _|_ if J.value != _|_ if J.value.status != _|_ {J.value.status}, {}][0]
		let Missing = [if J.err != _|_ if J.err =~ "not found" {true}, false][0]
		let Succeeded = [if Status.succeeded != _|_ if Status.succeeded > 0 {true}, false][0]
		let Failed = [if Status.conditions != _|_ for c in Status.conditions if c.type == "Failed" if c.status == "True" {
			[if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, "failed"][0]
		}]
		let Finished = Succeeded || len(Failed) > 0

		// While it runs, the Job's account and its access, its inputs, then the Job.
		_stamp: {
			if Stamping && Todo if Missing || (J.value != _|_ && !Finished) {
				account: kube.#Apply & {$params: value: Account}
				if _stamp.account.$returns != _|_ {
					role: kube.#Apply & {$params: value: Role}
				}
				if _stamp.role != _|_ if _stamp.role.$returns != _|_ {
					binding: kube.#Apply & {$params: value: Binding}
				}

				// The charts and their values reach the Job as files, never through the shell.
				if _stamp.binding != _|_ if _stamp.binding.$returns != _|_ {
					inputs: kube.#Apply & {$params: value: {
						apiVersion: "v1"
						kind:       "ConfigMap"
						metadata: {name: Job, namespace: "vela-system"}
						data: {
							pairs:      Pairs
							candidates: Candidates
							Inputs
						}
					}}
				}
				if _stamp.inputs != _|_ if _stamp.inputs.$returns != _|_ {
					job: kube.#Apply & {$params: value: {
						apiVersion: "batch/v1"
						kind:       "Job"
						metadata: {name: Job, namespace: "vela-system"}
						spec: {
							backoffLimit: 3
							template: spec: {
								serviceAccountName: Name
								restartPolicy:      "Never"
								securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
								containers: [{
									name: "stamp"
									// Pinned by digest: kubectl, helm, jq and yq.
									image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
									command: ["sh", "-c", """
										set -euo pipefail
										stamp() {
											kubectl label crd "$1" app.kubernetes.io/managed-by=Helm --overwrite
											kubectl annotate crd "$1" meta.helm.sh/release-name="$2" meta.helm.sh/release-namespace="$NAMESPACE" --overwrite
										}
										for pair in $(cat /inputs/pairs); do
											stamp "${pair%%=*}" "${pair#*=}"
										done
										candidates=$(cat /inputs/candidates)
										if [ -n "$candidates" ]; then
											charts=/inputs/charts.json
											i=0
											while [ "$i" -lt "$(jq length "$charts")" ]; do
												release=$(jq -r ".[$i].release" "$charts")
												set -- template "$release" "$(jq -r ".[$i].chart" "$charts")" --namespace "$NAMESPACE" --values "/inputs/values-$i.json"
												version=$(jq -r ".[$i].version" "$charts")
												repo=$(jq -r ".[$i].repo" "$charts")
												if [ -n "$version" ]; then set -- "$@" --version "$version"; fi
												if [ -n "$repo" ]; then set -- "$@" --repo "$repo"; fi
												if [ "$(jq -r ".[$i].crds" "$charts")" = true ]; then set -- "$@" --include-crds; fi
												helm "$@" | yq -N 'select(.kind == "CustomResourceDefinition") | .metadata.name' > /tmp/rendered
												for crd in $candidates; do
													if grep -qx "$crd" /tmp/rendered; then stamp "$crd" "$release"; fi
												done
												i=$((i + 1))
											done
										fi
										"""]
									env: [{name: "NAMESPACE", value: NS}, {name: "HOME", value: "/tmp"}]
									securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
									volumeMounts: [{name: "tmp", mountPath: "/tmp"}, {name: "inputs", mountPath: "/inputs", readOnly: true}]
								}]
								volumes: [{name: "tmp", emptyDir: {}}, {name: "inputs", configMap: name: Job}]
							}
						}
					}}
				}
			}
		}

		// Once it has finished, or nothing is left to stamp, its access goes.
		_stampAccess: {
			if Stamping if !Todo || Finished {
				role: kube.#Read & {$params: value: {apiVersion: Role.apiVersion, kind: "ClusterRole", metadata: Role.metadata}}
			}
		}
		let G = [if _stampAccess.role != _|_ if _stampAccess.role.$returns != _|_ {_stampAccess.role.$returns}, {}][0]
		let Revoked = [if G.err != _|_ if G.err =~ "not found" {true}, false][0]
		_stampRevoke: {
			if G.value != _|_ if G.err == _|_ {
				binding: kube.#Delete & {$params: value: {apiVersion: Binding.apiVersion, kind: "ClusterRoleBinding", metadata: Binding.metadata}}
				role: kube.#Delete & {$params: value: {apiVersion: Role.apiVersion, kind: "ClusterRole", metadata: Role.metadata}}
				account: kube.#Delete & {$params: value: Account}
			}
		}
		let Unrevoked = [for d in _stampRevoke if d.$returns != _|_ if d.$returns.err != _|_ if d.$returns.err !~ "not found" {d.$returns.err}]

		let StampState = [
			if !Stamping {{phase: "done", message: ""}},
			if len(Unrevoked) > 0 {{phase: "failed", message: "removing the stamp Job's access to the CRDs: \(Unrevoked[0])"}},
			if Todo && !Finished {{phase: "waiting", message: "stamping the CRDs Argo CD left for Helm to take into the releases: \(strings.Join(list.Concat([[for d in _left {"\(d.name) (\(d.release))"}], [for n in _managed {"\(n) (if a chart renders it)"}]]), ", "))"}},
			if !Revoked {{phase: "waiting", message: "removing the stamp Job's access to the CRDs"}},
			if len(Failed) > 0 {{phase: "failed", message: "stamping the CRDs Argo CD left for Helm failed, in Job vela-system/\(Job): \(Failed[0])"}},
			{phase: "done", message: ""},
		][0]
		if StampState.phase == "failed" {
			stampFailed: builtin.#Fail & {$params: message: StampState.message}
		}
		if StampState.phase != "failed" {
			stamp: builtin.#ConditionalWait & {$params: {
				continue: StampState.phase == "done"
				if StampState.phase == "waiting" {message: StampState.message}
			}}
		}
	}

	// ready waits until each chart's HelmRelease or Argo CD Application is up on every cluster the policies place the
	// addon on, and fails on one that can't get there. On argo it then clears the releases' Helm records.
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
		// On argo, once every chart is up, the releases' Helm records go: Argo CD renders the charts and keeps none, so
		// one the vela installer, Flux or a plain helm install left would show a release in helm list that nothing
		// upgrades or uninstalls.
		_forget: {
			if parameter.installWith == "argo" if _listedAll if len(_waiting) == 0 if len(_failed) == 0
			for cl in _clusters for c in Charts {
				"\(cl)/\(c.name)": kube.#Delete & {$params: {
					cluster: [if cl == "local" {""}, cl][0]
					value: {apiVersion: "v1", kind: "Secret", metadata: namespace: NS}
					filter: {namespace: NS, matchingLabels: {owner: "helm", name: c.release}}
				}}
			}
		}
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

	// remove deletes the objects named, on every cluster the policies place the addon on: a guard's Job and its access
	// once it has passed. Objects already gone are nothing to remove.
	if parameter.check == "remove" {
		_at: {
			if len(parameter.policies) > 0 {
				placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
			}
		}
		_placed: [if _at.placements != _|_ if _at.placements.$returns != _|_ for p in _at.placements.$returns.placements {p.cluster}]
		_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]
		_removed: {
			for cl in _clusters for o in parameter.objects {
				"\(cl)/\(o.kind)/\(o.name)": kube.#Delete & {$params: {
					// The hub reads as no cluster.
					cluster: [if cl == "local" {""}, cl][0]
					value: {
						apiVersion: o.apiVersion
						kind:       o.kind
						metadata: {
							name: o.name
							if o.namespace != _|_ {namespace: o.namespace}
						}
					}
				}}
			}
		}
		// kube.#Delete returns only on an error.
		_left: [for k, d in _removed if d.$returns != _|_ if d.$returns.err != _|_ if d.$returns.err !~ "not found" {"\(k): \(d.$returns.err)"}]
		if len(_left) > 0 {
			fail: builtin.#Fail & {$params: message: "removing \(_left[0])"}
		}
	}

	// handover, on a switch away from Flux or Argo CD, has the installer being left let go of the charts' releases on
	// every cluster the policies place the addon on, leaving what they installed running for the new one to take over in
	// place: Flux's HelmReleases are suspended, so deleting them uninstalls nothing; Argo CD's Applications stop syncing
	// and lose their finalizer, so deleting them prunes nothing. A Job does it, as patched from a step they would be
	// recorded as the addon's and kept with it. Its account may get and patch the addon's own HelmReleases or
	// Applications alone, by name, and only while it runs.
	//
	// On a switch to vela, what each Application applied then gets Helm's marks for its release, so the helmchart
	// component's Helm install adopts it. The Job marks it, with access to those objects alone, by name, so none of them
	// passes through the controller's memory: a chart's CRDs can run to megabytes, and its roles to dozens. Flux 2.5
	// and later take over what Argo CD applied themselves. Leaving vela needs no step: a garbage-collect rule has KubeVela's clean-up let the
	// helmchart components' objects go (install.cue).
	if parameter.check == "handover" {
		_at: {
			if len(parameter.policies) > 0 {
				placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
			}
		}
		_placed: [if _at.placements != _|_ if _at.placements.$returns != _|_ for p in _at.placements.$returns.placements {p.cluster}]
		_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]
		let Name = "chartless-guard-handover"
		let From = parameter.from
		let Names = [for c in Charts {c.name}]

		// Where the installer being left keeps its objects, one per chart, named for it.
		let Held = [
			if From == "flux" {{namespace: "vela-system", group: "helm.toolkit.fluxcd.io", resource: "helmreleases"}},
			{namespace: "argocd", group: "argoproj.io", resource: "applications"},
		][0]

		let Account = {apiVersion: "v1", kind: "ServiceAccount", metadata: {name: Name, namespace: "vela-system"}}
		let Marking = From == "argo" && parameter.installWith == "vela"

		// Flux takes over what Argo CD applied from 2.5 on, the first to adopt objects with no Helm ownership; its
		// HelmRelease CRD then has spec.install.disableTakeOwnership. An older one would fail the install, so a switch
		// from Argo CD to Flux reads every cluster's first, and nothing lets go until each has it.
		let ToFlux = From == "argo" && parameter.installWith == "flux"
		_flux: {
			for cl in _clusters if ToFlux {
				"\(cl)": kube.#Read & {$params: {
					cluster: [if cl == "local" {""}, cl][0]
					value: {apiVersion: "apiextensions.k8s.io/v1", kind: "CustomResourceDefinition", metadata: name: "helmreleases.helm.toolkit.fluxcd.io"}
				}}
			}
		}
		_fluxStates: [for cl in _clusters if ToFlux {
			let R = _flux["\(cl)"].$returns
			let Where = [if len(_clusters) > 1 || cl != "local" {" on cluster \(cl)"}, ""][0]
			let Who = [if Where == "" {"this cluster"}, "it"][0]
			let CRD = [if R != _|_ if R.err == _|_ if R.value != _|_ {R.value}, {}][0]
			let TakesOver = len([if CRD.spec != _|_ if CRD.spec.versions != _|_ for x in CRD.spec.versions if x.name == "v2"
				if x.schema.openAPIV3Schema.properties.spec.properties.install.properties.disableTakeOwnership != _|_ {x.name}]) > 0
			let Label = [if CRD.metadata != _|_ if CRD.metadata.labels != _|_ if CRD.metadata.labels["app.kubernetes.io/version"] != _|_ {CRD.metadata.labels["app.kubernetes.io/version"]}, ""][0]
			let Runs = [if Label != "" {"Flux \(Label)"}, "an older one: its HelmRelease CRD has no spec.install.disableTakeOwnership"][0]
			[
				if R == _|_ {{phase: "waiting", message: "reading Flux's HelmRelease CRD\(Where)"}},
				if R.err != _|_ {{phase: "failed", message: "switching from Argo CD to Flux needs Flux 2.5 or later\(Where), and reading its HelmRelease CRD failed: \(R.err)"}},
				if TakesOver {{phase: "ready", message: ""}},
				{phase: "failed", message: "switching from Argo CD to Flux needs Flux 2.5 or later\(Where), the first to take over what Argo CD applied, and \(Who) runs \(Runs). Argo CD still runs the charts: upgrade Flux and enable the addon again, or set installWith=argo to stay on Argo CD"},
			][0]
		}]
		let FluxReady = len([for s in _fluxStates if s.phase != "ready" {s}]) == 0
		_handover: {
			for cl in _clusters {
				let At = [if cl == "local" {""}, cl][0]
				"\(cl)": {
					// On a switch to vela, each Application, read before anything lets go: the Job's access names what
					// it applied.
					apps: {
						if Marking for c in Charts {
							"\(c.name)": kube.#Read & {$params: {cluster: At, value: {apiVersion: "argoproj.io/v1alpha1", kind: "Application", metadata: {name: c.name, namespace: "argocd"}}}}
						}
					}
					_unread: [for c, a in apps if a.$returns != _|_ if a.$returns.err != _|_ if a.$returns.err !~ "not found" {
						"reading Argo CD Application argocd/\(c) to mark what it applied for Helm: \(a.$returns.err)"
					}]
					let AppsRead = len([for a in apps if a.$returns == _|_ {a}]) == 0 && len(_unread) == 0

					// What each Application applied, but the namespace Argo CD made for it and its hooks, which are no
					// release's. The step reads names alone, in one pass: it runs again on every call it makes, and the
					// Job reads each Application itself for the rest.
					let Applied = [for c in Charts if apps[c.name] != _|_
						let A = [if apps[c.name].$returns != _|_ {apps[c.name].$returns}, {}][0]
						if A.err == _|_ if A.value != _|_ if A.value.status != _|_ if A.value.status.resources != _|_
						for r in A.value.status.resources
						if r.kind != "Namespace" if r.hook == _|_ || (r.hook & false) != _|_ {
						group: [if r.group != _|_ {r.group}, ""][0]
						version: r.version
						kind:    r.kind
						name:    r.name
						if r.namespace != _|_ {namespace: r.namespace}
					}]
					// Names by group, and by kind for roles and bindings.
					let RBAC = "rbac.authorization.k8s.io"
					let Grouped = Applied
					let Groups = {for r in Grouped if r.group != RBAC {"\(r.group)": r.group}}

					// Each binding it applied, read for its role: relabelling a binding needs bind on that role.
					bindings: {
						for r in Applied if r.group == RBAC if r.kind == "RoleBinding" || r.kind == "ClusterRoleBinding" {
							"\(r.kind) \([if r.namespace != _|_ {r.namespace}, ""][0]) \(r.name)": kube.#Read & {$params: {cluster: At, value: {
								apiVersion: "\(RBAC)/\(r.version)"
								kind:       r.kind
								metadata: {
									name: r.name
									if r.namespace != _|_ {namespace: r.namespace}
								}
							}}}
						}
					}
					_unboundRead: [for b in bindings if b.$returns != _|_ if b.$returns.err != _|_ if b.$returns.err !~ "not found" {
						let M = b.$params.value.metadata
						"reading \(b.$params.value.kind) \([if M.namespace != _|_ {"\(M.namespace)/"}, ""][0])\(M.name) to give the handover Job bind on its role: \(b.$returns.err)"
					}]
					let Binds = [for b in bindings if b.$returns != _|_ if b.$returns.err == _|_ if b.$returns.value != _|_ if b.$returns.value.roleRef != _|_ {b.$returns.value.roleRef}]
					let Stamping = len(Applied) > 0
					let Read = AppsRead && len([for b in bindings if b.$returns == _|_ {b}]) == 0 && len(_unboundRead) == 0

					// Its access: in the namespace the installer keeps its objects in, the addon's own HelmReleases or
					// Applications; on a switch to vela, cluster wide, what it marks, by name, for each group. Argo CD
					// reports kinds, not resources, so a rule names any resource of its group. Roles and bindings have
					// rules of their own resource: the API server refuses a change to a role from anyone without
					// escalate on it, and to a binding from anyone without bind on the role it names.
					let Kinds = [
						{kind: "Role", resource: "roles", verbs: ["get", "patch", "escalate"]},
						{kind: "ClusterRole", resource: "clusterroles", verbs: ["get", "patch", "escalate"]},
						{kind: "RoleBinding", resource: "rolebindings", verbs: ["get", "patch"]},
						{kind: "ClusterRoleBinding", resource: "clusterrolebindings", verbs: ["get", "patch"]},
					]
					let Roles = [{
						apiVersion: "rbac.authorization.k8s.io/v1"
						kind:       "Role"
						metadata: {name: Name, namespace: Held.namespace}
						rules: [{apiGroups: [Held.group], resources: [Held.resource], resourceNames: Names, verbs: ["get", "patch"]}]
					}, if Stamping {
						apiVersion: "rbac.authorization.k8s.io/v1"
						kind:       "ClusterRole"
						metadata: name: Name
						rules: [
							for _, g in Groups {
								apiGroups: [g]
								resources: ["*"]
								resourceNames: [for r in Grouped if r.group == g {r.name}]
								verbs: ["get", "patch"]
							},
							for k in Kinds
							let In = [for r in Grouped if r.group == RBAC if r.kind == k.kind {r.name}]
							if len(In) > 0 {apiGroups: [RBAC], resources: [k.resource], resourceNames: In, verbs: k.verbs},
							for k in Kinds
							let In = [for r in Binds if r.kind == k.kind {r.name}]
							if len(In) > 0 {apiGroups: [RBAC], resources: [k.resource], resourceNames: In, verbs: ["bind"]},
						]
					}]
					let Bindings = [for r in Roles {
						apiVersion: "rbac.authorization.k8s.io/v1"
						kind:       [if r.kind == "Role" {"RoleBinding"}, "ClusterRoleBinding"][0]
						metadata:   r.metadata
						roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: r.kind, name: Name}
						subjects: [{kind: "ServiceAccount", name: Name, namespace: "vela-system"}]
					}]

					// One Job per run of the step, as a Job's pod template can't change.
					let Session = [if context.stepSessionID != _|_ {context.stepSessionID}, ""][0]
					let Job = "\(Name)-\(strings.SliceRunes(hex.Encode(sha256.Sum256(Session+From+parameter.installWith+NS+json.Marshal(Names))), 0, 10))"

					// The Job as it stands, missing until this run of the step has made it.
					job: kube.#Read & {$params: {cluster: At, value: {apiVersion: "batch/v1", kind: "Job", metadata: {name: Job, namespace: "vela-system"}}}}
					let J = [if job.$returns != _|_ {job.$returns}, {}][0]
					let Status = [if J.err == _|_ if J.value != _|_ if J.value.status != _|_ {J.value.status}, {}][0]
					let Missing = [if J.err != _|_ if J.err =~ "not found" {true}, false][0]
					let Succeeded = [if Status.succeeded != _|_ if Status.succeeded > 0 {true}, false][0]
					let Failed = [if Status.conditions != _|_ for c in Status.conditions if c.type == "Failed" if c.status == "True" {
						[if c.message != _|_ {c.message}, if c.reason != _|_ {c.reason}, "failed"][0]
					}]
					_job:       Job
					_jobFailed: Failed
					let Finished = Succeeded || len(Failed) > 0
					_finished: Finished

					// While it runs, the Job's account and its access, what it marks, then the Job.
					setup: {
						if FluxReady if Read if Missing || (J.value != _|_ && !Finished) {
							account: kube.#Apply & {$params: {cluster: At, value: Account}}
							if setup.account.$returns != _|_ {
								roles: {for i, r in Roles {"\(i)": kube.#Apply & {$params: {cluster: At, value: r}}}}
							}
							if setup.roles != _|_ if len([for r in setup.roles if r.$returns == _|_ {r}]) == 0 {
								bindings: {for i, b in Bindings {"\(i)": kube.#Apply & {$params: {cluster: At, value: b}}}}
							}
							if setup.bindings != _|_ if len([for b in setup.bindings if b.$returns == _|_ {b}]) == 0 {
								run: kube.#Apply & {$params: {cluster: At, value: {
									apiVersion: "batch/v1"
									kind:       "Job"
									metadata: {name: Job, namespace: "vela-system"}
									spec: {
										backoffLimit: 3
										template: spec: {
											serviceAccountName: Name
											restartPolicy:      "Never"
											securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}
											containers: [{
												name: "handover"
												// Pinned by digest: kubectl and jq.
												image: "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
												command: ["sh", "-c", strings.Join([#Handover, if Stamping {#Mark}], "\n")]
												env: [
													{name: "FROM", value: From},
													{name: "NAMES", value: strings.Join(Names, " ")},
													{name: "HOME", value: "/tmp"},
													if Stamping {{name: "NAMESPACE", value: NS}},
													if Stamping {{name: "RELEASES", value: strings.Join([for c in Charts {"\(c.name)=\(c.release)"}], " ")}},
												]
												securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: drop: ["ALL"]}
												volumeMounts: [{name: "tmp", mountPath: "/tmp"}]
											}]
											volumes: [{name: "tmp", emptyDir: {}}]
										}
									}
								}}}
							}
						}
					}

					// Once it has finished, its access goes; the step goes on once every role reads as gone.
					granted: {
						if Finished for i, r in Roles {
							"\(i)": kube.#Read & {$params: {cluster: At, value: {apiVersion: r.apiVersion, kind: r.kind, metadata: r.metadata}}}
						}
					}
					let Gone = [for g in granted if g.$returns != _|_ if g.$returns.err != _|_ if g.$returns.err =~ "not found" {g}]
					let Left = [for g in granted if g.$returns != _|_ if g.$returns.err == _|_ if g.$returns.value != _|_ {g}]
					_revoked: len(Gone) == len(Roles)
					revoke: {
						if len(Left) > 0 {
							for i, b in Bindings {
								"binding-\(i)": kube.#Delete & {$params: {cluster: At, value: {apiVersion: b.apiVersion, kind: b.kind, metadata: b.metadata}}}
							}
							for i, r in Roles {
								"role-\(i)": kube.#Delete & {$params: {cluster: At, value: {apiVersion: r.apiVersion, kind: r.kind, metadata: r.metadata}}}
							}
							account: kube.#Delete & {$params: {cluster: At, value: Account}}
						}
					}
					_unrevoked: [for d in revoke if d.$returns != _|_ if d.$returns.err != _|_ if d.$returns.err !~ "not found" {d.$returns.err}]
				}
			}
		}
		_states: [for s in _fluxStates if s.phase != "ready" {s}, for cl in _clusters {
			let H = _handover["\(cl)"]
			let What = "handing the charts over from \(From)\([if len(_clusters) > 1 || cl != "local" {" on cluster \(cl)"}, ""][0])"
			[
				if len(H._unread) > 0 {{phase: "failed", message: H._unread[0]}},
				if len(H._unboundRead) > 0 {{phase: "failed", message: H._unboundRead[0]}},
				if len(H._unrevoked) > 0 {{phase: "failed", message: "removing the handover Job's access, in \(Held.namespace): \(H._unrevoked[0])"}},
				if !H._finished {{phase: "waiting", message: "\(What), leaving what they installed running"}},
				if !H._revoked {{phase: "waiting", message: "removing the handover Job's access, in \(Held.namespace)"}},
				if len(H._jobFailed) > 0 {{phase: "failed", message: "\(What) failed, in Job vela-system/\(H._job): \(H._jobFailed[0])"}},
				{phase: "ready", message: ""},
			][0]
		}]
		_failed: [for s in _states if s.phase == "failed" {s}]
		_waiting: [for s in _states if s.phase == "waiting" {s}]
		if len(_failed) > 0 {
			fail: builtin.#Fail & {$params: message: _failed[0].message}
		}
		if len(_failed) == 0 {
			wait: builtin.#ConditionalWait & {$params: {
				continue: len(_states) > 0 && len(_waiting) == 0
				if len(_waiting) > 0 {message: _waiting[0].message}
			}}
		}
	}

	// #Handover is the handover Job's script. Each chart's HelmRelease or Application may be missing, as on a cluster
	// the addon skipped; then there is nothing to let go.
	#Handover: """
		set -eu
		for name in $NAMES; do
			case "$FROM" in
			flux)
				hr=helmreleases.helm.toolkit.fluxcd.io
				kubectl -n vela-system get "$hr" "$name" >/dev/null 2>&1 || continue
				kubectl -n vela-system patch "$hr" "$name" --type=merge -p '{"spec":{"suspend":true}}'
				;;
			argo)
				app=applications.argoproj.io
				kubectl -n argocd get "$app" "$name" >/dev/null 2>&1 || continue
				kubectl -n argocd patch "$app" "$name" --type=merge -p '{"spec":{"syncPolicy":{"automated":null}}}'
				while [ "$(kubectl -n argocd get "$app" "$name" -o jsonpath='{.status.operationState.phase}')" = Running ]; do
					sleep 5
				done
				kubectl -n argocd patch "$app" "$name" --type=merge -p '{"metadata":{"finalizers":null}}'
				;;
			esac
		done
		"""

	// #Mark follows #Handover in the Job on a switch from Argo CD to vela: it gives what each Application in $RELEASES
	// (<application>=<release>) applied Helm's marks for its release, the component that takes it, and, where the
	// object has no last-applied record, one of "-", which the helmchart component reads as none of its own. It
	// leaves the namespace Argo CD made and its hooks, and an object gone since. It prints names alone, never an
	// object.
	#Mark: """
		app=applications.argoproj.io
		object=/tmp/object.json
		for pair in $RELEASES; do
			name=${pair%%=*}
			release=${pair#*=}
			kubectl -n argocd get "$app" "$name" -o json > /tmp/app.json 2>/dev/null || continue
			jq -c '.status.resources // [] | .[] | select(.kind != "Namespace" and (.hook // false) == false)
				| {apiVersion: (if (.group // "") == "" then .version else .group + "/" + .version end), kind: .kind,
					metadata: ({name: .name} + (if .namespace then {namespace: .namespace} else {} end))}' /tmp/app.json > /tmp/objects
			while read -r line; do
				printf '%s' "$line" > "$object"
				[ -n "$(kubectl get -f "$object" --ignore-not-found -o name)" ] || continue
				recorded=$(kubectl get -f "$object" -o go-template='{{with .metadata.annotations}}{{if index . "app.oam.dev/last-applied-configuration"}}yes{{end}}{{end}}')
				patch=$(jq -cn --arg release "$release" --arg namespace "$NAMESPACE" --arg component "$name" --arg recorded "$recorded" '{metadata: {
					labels: {"app.kubernetes.io/managed-by": "Helm", "app.oam.dev/component": $component},
					annotations: ({"meta.helm.sh/release-name": $release, "meta.helm.sh/release-namespace": $namespace}
						+ (if $recorded == "" then {"app.oam.dev/last-applied-configuration": "-"} else {} end))
				}}')
				kubectl patch -f "$object" --type=merge -p "$patch" -o name
			done < /tmp/objects
		done
		"""

	// record makes the migrations' record, an empty ConfigMap in vela-system, on every cluster the policies place the
	// addon on where it is missing. Applied by the Application, it is the Application's, as the record component is.
	if parameter.check == "record" {
		_at: {
			if len(parameter.policies) > 0 {
				placements: multicluster.#GetPlacementsFromTopologyPolicies & {$params: policies: parameter.policies}
			}
		}
		_placed: [if _at.placements != _|_ if _at.placements.$returns != _|_ for p in _at.placements.$returns.placements {p.cluster}]
		_clusters: [if len(parameter.policies) == 0 {"local"}, for i, c in _placed if !list.Contains(list.Slice(_placed, 0, i), c) {c}]
		let Record = {apiVersion: "v1", kind: "ConfigMap", metadata: {name: parameter.record, namespace: "vela-system"}}
		_records: {
			for cl in _clusters {
				"\(cl)": kube.#Read & {$params: {cluster: [if cl == "local" {""}, cl][0], value: Record}}
			}
		}
		_made: {
			for cl in _clusters {
				let R = _records["\(cl)"].$returns
				if R != _|_ if R.err != _|_ {
					"\(cl)": kube.#Apply & {$params: {cluster: [if cl == "local" {""}, cl][0], value: Record}}
				}
			}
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
		// +usage=owners, before the charts: refuse a release another installer manages. handover, on a switch of installer: have the one being left let go of the releases, leaving them running. ready, after the charts: wait until they are up. record, before the migrations' pre phase: make its record where it is missing. remove: delete the objects named, such as a guard's Job and its access once it has passed
		check: "owners" | "handover" | "ready" | "record" | "remove"
		// +usage=What installs the charts
		installWith: "vela" | "flux" | "argo"
		// +usage=What installed the charts until now, for handover: flux or argo. Leaving vela needs no handover step
		from?: "flux" | "argo"
		// +usage=The namespace the releases install into
		namespace: string
		// +usage=The charts: each one's HelmRelease or Argo CD Application name, chart and release
		charts: [...{
			name:    string
			source:  string
			release: string
			// version, values, crds and repoURL are what owners renders a chart with, as the install does.
			version?: string
			// repoURL is the chart's own repository, where it isn't the charts' one.
			repoURL?: string
			values?: {...}
			crds?: bool
		}]
		// +usage=The charts' repository, for owners to render them
		repoURL?: string
		// +usage=The CRDs the charts install, for owners to read by name in place of listing every CRD in the cluster
		crdNames?: [...string]
		// +usage=The topology policies that place the charts, for handover, ready and record; none reads the hub
		policies: *[] | [...string]
		// +usage=The migrations' record, a ConfigMap in vela-system, for record
		record?: string
		// +usage=The objects to delete on each cluster, for remove
		objects: *[] | [...{apiVersion: string, kind: string, name: string, namespace?: string}]
	}
}
