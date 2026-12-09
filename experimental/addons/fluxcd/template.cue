package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"list"
	"strings"
)

// The registry Flux's images come from, if not ghcr.io: imageRegistry, or fluxcd 3.x's registry.
_registry: [
	if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")},
	if parameter.registry != _|_ if parameter.registry != "" {strings.TrimSuffix(parameter.registry, "/")},
	"",
][0]

_gitops: !parameter.onlyHelmComponents

// The chart's values key for each controller, its image name, whether it runs, and its extra arguments.
_controllers: [
	{key: "sourceController", image: "source-controller", create: true, args: parameter.sourceControllerOptions},
	{key: "helmController", image: "helm-controller", create: true, args: parameter.helmControllerOptions},
	{key: "kustomizeController", image: "kustomize-controller", create: _gitops, args: parameter.kustomizeControllerOptions},
	{key: "notificationController", image: "notification-controller", create: _gitops && parameter.notifications},
	{key: "imageReflectionController", image: "image-reflector-controller", create: _gitops, args: parameter.imageReflectorControllerOptions},
	{key: "imageAutomationController", image: "image-automation-controller", create: _gitops, args: parameter.imageAutomationControllerOptions},
	// Listed only when on: off is the chart's own default.
	if parameter.sourceWatcher {{key: "sourceWatcher", image: "source-watcher", create: true}},
]

// The controllers that run, by the names the FluxInstance and its Deployments give them.
_running: [for c in _controllers if c.create {c.image}]

_install: {
	name:      "fluxcd"
	namespace: parameter.namespace
	if !parameter.operator {
		chart: {
			source:  "flux2"
			repoURL: "https://fluxcd-community.github.io/helm-charts"
			version: parameter.version
			// Flux 2.7, the first to serve every API the definitions write (OCIRepository v1, the image APIs v1).
			minVersion: "2.17.0"
		}
	}
	if parameter.operator {
		// Its CRDs are in templates/ with helm.sh/resource-policy: keep, so an upgrade updates them and an uninstall leaves them.
		chart: {
			source:  "flux-operator"
			repoURL: "oci://ghcr.io/controlplaneio-fluxcd/charts"
			version: parameter.operatorVersion
		}
		// Each parameter that applies to the operator's own pod, as a default, so the same key in parameter.values wins.
		values: {
			if _registry != "" {image: repository: *"\(_registry)/controlplaneio-fluxcd/flux-operator" | _}
			if parameter.imagePullSecrets != _|_ {
				image: pullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
			}
			if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
			if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
			if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			if parameter.monitoring {serviceMonitor: create: *true | _}
		}
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	if !parameter.operator {values: {
		// The chart ships its CRDs in templates/, so an upgrade updates them; keep leaves them on uninstall.
		if parameter.keepCRDs {
			crds: annotations: "helm.sh/resource-policy": *"keep" | _
		}
		for c in _controllers {
			(c.key): {
				create: *c.create | _
				if c.args != _|_ {container: additionalArgs: *c.args | _}
				if _registry != "" {image: *"\(_registry)/fluxcd/\(c.image)" | _}
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.nodeSelector != _|_ {nodeSelector: *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {tolerations: *parameter.tolerations | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
				if parameter.priorityClassName != _|_ {priorityClassName: *parameter.priorityClassName | _}
			}
		}
		// The CLI runs the chart's pre-install check.
		if _registry != "" {cli: image: *"\(_registry)/fluxcd/flux-cli" | _}
		if parameter.nodeSelector != _|_ {cli: nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {cli: tolerations: *parameter.tolerations | _}
		if parameter.affinity != _|_ {cli: affinity: *parameter.affinity | _}
		if parameter.imagePullSecrets != _|_ {
			imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _
		}
		if parameter.monitoring {
			prometheus: podMonitor: create: *true | _
		}
	}}
	keepCRDs: parameter.keepCRDs

}

// The FluxInstance the operator installs Flux from: one, named flux, in the operator's namespace. Deleting it
// uninstalls every object it installed, CRDs included unless they carry fluxcd.controlplane.io/prune: disabled.
_instance: {
	// What the pod settings set on every controller's pod. The operator names each controller's container manager.
	_pod: {
		if parameter.nodeSelector != _|_ {nodeSelector: parameter.nodeSelector}
		if parameter.tolerations != _|_ {tolerations: parameter.tolerations}
		if parameter.affinity != _|_ {affinity: parameter.affinity}
		if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
		if parameter.imagePullSecrets != _|_ {imagePullSecrets: [for n in parameter.imagePullSecrets {name: n}]}
		if parameter.resources != _|_ {containers: [{name: "manager", resources: parameter.resources}]}
	}
	_patches: [
		if len(_pod) > 0 {
			target: kind: "Deployment"
			patch: json.Marshal({
				apiVersion: "apps/v1"
				kind:       "Deployment"
				metadata: name: "all"
				spec: template: spec: _pod
			})
		},
		for c in _controllers if c.create if c.args != _|_ {
			target: {kind: "Deployment", name: c.image}
			patch: json.Marshal([for a in c.args {op: "add", path: "/spec/template/spec/containers/0/args/-", value: a}])
		},
		if parameter.keepCRDs {
			target: kind: "CustomResourceDefinition"
			patch: json.Marshal({
				apiVersion: "apiextensions.k8s.io/v1"
				kind:       "CustomResourceDefinition"
				metadata: {name: "all", annotations: "fluxcd.controlplane.io/prune": "disabled"}
			})
		},
	]
	// Each parameter becomes a default, so the same field in parameter.fluxInstance wins.
	component: {
		name: "fluxcd-instance"
		type: "k8s-objects"
		// Its CRD comes with the operator's chart.
		dependsOn: [_install.name]
		properties: {
			objects: [{
				apiVersion: "fluxcd.controlplane.io/v1"
				kind:       "FluxInstance"
				metadata: {name: "flux", namespace: parameter.namespace}
				spec: {
					distribution: {
						version:  *parameter.fluxVersion | _
						registry: *[if _registry != "" {"\(_registry)/fluxcd"}, "ghcr.io/fluxcd"][0] | _
					}
					components: *_running | _
					if len(_patches) > 0 {kustomize: patches: *_patches | _}
					if parameter.fluxInstance != _|_ {parameter.fluxInstance}
				}
			}, if parameter.monitoring {
				// The flux2 chart's PodMonitor, for the same controllers.
				apiVersion: "monitoring.coreos.com/v1"
				kind:       "PodMonitor"
				metadata: {name: "flux", namespace: parameter.namespace}
				spec: {
					namespaceSelector: matchNames: [parameter.namespace]
					selector: matchExpressions: [{key: "app", operator: "In", values: _running}]
					podMetricsEndpoints: [{port: "http-prom", relabelings: [{sourceLabels: ["__meta_kubernetes_pod_phase"], action: "keep", regex: "Running"}]}]
				}
			}]
			// Healthy once the FluxInstance is Ready, which the operator sets once Flux's controllers are.
			kstatus: {
				enabled: true
				strict:  true
				if parameter.monitoring {exclude: [{kind: "PodMonitor"}]}
			}
		}
	}
	components: [if parameter.chartInstall && parameter.operator {component}]
	// Disabling deletes the FluxInstance, and waits for the operator to uninstall Flux, before the operator goes.
	policies: [if parameter.chartInstall && parameter.operator {
		type: "garbage-collect"
		name: "fluxcd-instance-first"
		properties: order: "dependency"
	}]
}

// An upgrade from fluxcd 3.x, which applied Flux's manifests itself. context.addon.previousVersion stays 3.x until the
// next version change, so parameter changes after the upgrade see it too.
_from3x: [if context.addon.previousVersion != _|_ if context.addon.previousVersion.major != _|_ if context.addon.previousVersion.major == 3 {true}, false][0]

// A switch of route on a running install: the parameters the last change came from ran the other route. Absent on a
// fresh install.
_previousOperator: [if context.addon.previousParameters != _|_ if context.addon.previousParameters.operator != _|_ {context.addon.previousParameters.operator}, false][0]
_switch: [
	if parameter.chartInstall if context.addon.previousParameters != _|_ if _previousOperator != parameter.operator {
		[if parameter.operator {"to-operator"}, "to-chart"][0]
	},
	"",
][0]

// The objects the flux2 chart installs, by name: what the switches mark, stamp and hand over. Each name once.
_chartNames: {
	deployments: ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher"]
	serviceaccounts: ["helm-controller", "image-automation-controller", "image-reflector-controller", "kustomize-controller", "notification-controller", "source-controller", "source-watcher-controller"]
	services: ["notification-controller", "source-controller", "source-watcher", "webhook-receiver"]
	networkpolicies: ["allow-egress", "allow-scraping", "allow-webhooks"]
	clusterroles: ["crd-controller", "flux-edit", "flux-view"]
	clusterrolebindings: ["cluster-reconciler", "crd-controller"]
	crds: [
		"alerts.notification.toolkit.fluxcd.io",
		"artifactgenerators.source.extensions.fluxcd.io",
		for n in ["buckets", "externalartifacts", "gitrepositories", "helmcharts"] {"\(n).source.toolkit.fluxcd.io"},
		"helmreleases.helm.toolkit.fluxcd.io",
		"helmrepositories.source.toolkit.fluxcd.io",
		for n in ["imagepolicies", "imagerepositories", "imageupdateautomations"] {"\(n).image.toolkit.fluxcd.io"},
		"kustomizations.kustomize.toolkit.fluxcd.io",
		"ocirepositories.source.toolkit.fluxcd.io",
		for n in ["providers", "receivers"] {"\(n).notification.toolkit.fluxcd.io"},
	]
}
let ChartAll = [for k in ["deployments", "serviceaccounts", "services", "networkpolicies", "clusterroles", "clusterrolebindings", "crds"] for n in _chartNames[k] {n}]
_chartUnique: [for i, n in ChartAll if !list.Contains(list.Slice(ChartAll, 0, i), n) {n}]

// 3.x recorded no install plan, so a render from 3.x without previous scenarios is the upgrade from 3.x itself.
_from3xItself: [if _from3x if context.addon.previousScenarios == _|_ {true}, false][0]

if _from3xItself if parameter.operator {
	_refuseOperator: "upgrading from fluxcd 3.x onto the Flux Operator: the takeover of 3.x's objects runs on the chart route only. Upgrade with operator=false and migration.enabled=true first, then switch with operator=true migration.enabled=true": true & false
}
if !_from3xItself if _switch == "to-operator" if !parameter.migration.enabled {
	_refuseSwitch: "switching a running Flux from the flux2 chart to the Flux Operator: moving the release to the operator's chart would delete Flux's controllers, and with keepCRDs off its CRDs and every Flux object with them. Set migration.enabled=true for the addon to hand them to the FluxInstance in place, or disable the addon and enable it again with operator=true": true & false
}
// The takeover and the switches hand Flux's objects over through the Helm release the vela installer keeps.
if _from3xItself if parameter.chartInstall if parameter.installWith != "vela" {
	_refuseInstaller: "upgrading from fluxcd 3.x with installWith \(parameter.installWith): the takeover of 3.x's objects runs on the vela installer only. Upgrade with installWith vela and migration.enabled=true first, then switch to \(parameter.installWith)": true & false
}
if !_from3xItself if _switch != "" if parameter.installWith != "vela" {
	_refuseInstaller: "switching Flux between the flux2 chart and the Flux Operator with installWith \(parameter.installWith): the switch hands Flux's objects over through Helm releases the vela installer keeps. Switch with installWith vela, then move to \(parameter.installWith)": true & false
}
if _switch == "to-chart" if !parameter.migration.enabled {
	_refuseSwitch: "switching a running Flux from the Flux Operator to the flux2 chart: deleting the FluxInstance would uninstall Flux's controllers, and with keepCRDs off its CRDs and every Flux object with them. Set migration.enabled=true for the addon to hand them to the chart in place, or disable the addon and enable it again with operator=false": true & false
}

_migrate: {
	topology: "deploy-fluxcd"
	// The migrations take over what 3.x applied as raw manifests, with no chart.
	from: major: 3
	if _from3x if parameter.chartInstall if !parameter.migration.enabled if !parameter.operator if _switch == "" {
		_refuse: "upgrading from fluxcd 3.x, which applied Flux's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, moving Flux's objects to the API versions it serves today, or disable 3.x first and enable this version fresh": true & false
	}
	// A switch of route runs at the same version, so the runner renders for it too; its entries are keyed on the
	// charts' versions, flux2 2.x and flux-operator 0.x, which the runner reads as the version that runs and the target.
	if _switch != "" {
		fromEarlier: true
	}
	deploy: [for c in _install.components {c.name}, for c in _instance.components {c.name}, if _hops.run for c in _hops.components {c.name}]
	let NS = parameter.namespace
	let Controllers = ["helm", "image-automation", "image-reflector", "kustomize", "source"]
	// The objects the migrations stop, stamp and delete, by name.
	access: [
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: [for c in Controllers {"fluxcd-\(c)-controller"}], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: [for c in Controllers {"sa-\(c)-controller"}], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["fluxcd-source-controller"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: [NS], verbs: ["get"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _hops.crds, verbs: ["get", "patch"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["cluster-reconciler"], verbs: ["get", "patch"]},
		// Stamping cluster-reconciler means granting what it binds: bind, on cluster-admin only.
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin"], verbs: ["bind"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: [for c in Controllers {"\(NS):sa-\(c)-controller"}], verbs: ["get", "delete"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: [for c in Controllers {"\(NS):sa-\(c)-controller"}], verbs: ["get", "delete"]},
		// The ConfigMap the helmchart component records its chart in, which the route's detect reads.
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ["\([if parameter.releaseName != _|_ {parameter.releaseName}, _install.name][0])-helm-release"], verbs: ["get"]},
		if _switch != "" for r in [
			{apiGroups: ["fluxcd.controlplane.io"], resources: ["fluxinstances"], resourceNames: ["flux"], verbs: ["get", "patch", "delete"]},
			{apiGroups: ["apps"], resources: ["deployments"], resourceNames: _chartNames.deployments, verbs: ["get", "patch", "delete"]},
			{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: _chartNames.serviceaccounts, verbs: ["get", "patch", "delete"]},
			{apiGroups: [""], resources: ["services"], resourceNames: _chartNames.services, verbs: ["get", "patch", "delete"]},
			{apiGroups: ["networking.k8s.io"], resources: ["networkpolicies"], resourceNames: _chartNames.networkpolicies, verbs: ["get", "patch", "delete"]},
			// Changing a ClusterRole, if only its metadata, means holding what it grants, or escalate on it.
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: _chartNames.clusterroles, verbs: ["get", "patch", "delete", "escalate"]},
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: _chartNames.clusterrolebindings, verbs: ["get", "patch", "delete"]},
			// Changing a binding means granting what it binds: bind, on those roles only.
			{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["cluster-admin", "crd-controller"], verbs: ["bind"]},
			{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: _chartNames.crds, verbs: ["get", "patch", "delete"]},
		] {r},
	]
}

// 3.x stored most of Flux's objects at beta versions today's CRDs no longer serve, and no one Flux release serves both
// ends, so the API server refuses the chart's CRDs until each object is stored again through Flux 2.6's CRDs and then
// 2.7's, with flux migrate after each. A Job of its own before the chart, on each cluster.
_hops: {
	run: _from3x && parameter.chartInstall && parameter.migration.enabled
	crds: [
		for n in ["buckets", "gitrepositories", "helmcharts", "helmrepositories", "ocirepositories"] {"\(n).source.toolkit.fluxcd.io"},
		"helmreleases.helm.toolkit.fluxcd.io",
		"kustomizations.kustomize.toolkit.fluxcd.io",
		for n in ["imagepolicies", "imagerepositories", "imageupdateautomations"] {"\(n).image.toolkit.fluxcd.io"},
	]
	let Access = "fluxcd-crd-hops-access"
	let SA = "fluxcd-crd-hops"
	let Registry = [if _registry != "" {_registry}, "ghcr.io"][0]
	// The controllers' releases in the flux2 charts 2.16.4 (Flux 2.6) and 2.17.2 (Flux 2.7).
	let Script = """
		set -eu
		fetch() {
			out=/tmp/$1.yaml
			: >"$out"
			shift
			for cv in "$@"; do
				c=${cv%@*}
				v=${cv#*@}
				curl -fsSL "$URL/$c/releases/download/$v/$c.crds.yaml" >>"$out"
				echo --- >>"$out"
			done
		}
		# Applies a hop's CRD where the cluster has it, it serves every version stored, and its storage version is not
		# yet the only one stored; then stores every object again at it.
		hop() {
			for n in $(yq -N 'select(.kind == "CustomResourceDefinition") | .metadata.name' "/tmp/$1.yaml"); do
				stored=$(kubectl get crd "$n" --ignore-not-found -o jsonpath='{.status.storedVersions[*]}')
				[ -n "$stored" ] || continue
				serves=$(N=$n yq -N 'select(.metadata.name == strenv(N)) | .spec.versions[].name' "/tmp/$1.yaml" | tr '\n' ' ')
				storage=$(N=$n yq -N 'select(.metadata.name == strenv(N)) | .spec.versions[] | select(.storage) | .name' "/tmp/$1.yaml")
				[ "$stored" != "$storage" ] || continue
				ok=1
				for s in $stored; do
					case " $serves " in *" $s "*) ;; *) ok=0 ;; esac
				done
				[ "$ok" = 1 ] || continue
				N=$n yq 'select(.metadata.name == strenv(N))' "/tmp/$1.yaml" | kubectl apply --server-side --force-conflicts --field-manager=fluxcd-addon -f -
				kubectl wait --for condition=Established --timeout=60s "crd/$n"
			done
			/work/flux migrate --yes
		}
		fetch flux-2.6 source-controller@v1.6.2 helm-controller@v1.3.0 kustomize-controller@v1.6.1 image-reflector-controller@v0.35.2 image-automation-controller@v0.41.2
		fetch flux-2.7 source-controller@v1.7.4 helm-controller@v1.4.5 kustomize-controller@v1.7.3 image-reflector-controller@v1.0.4 image-automation-controller@v1.0.4
		hop flux-2.6
		hop flux-2.7
		"""
	let Spec = {
		type: "task"
		dependsOn: [Access]
		properties: {
			// Pinned by digest: kubectl, curl and yq.
			image:   "alpine/k8s:1.35.10@sha256:6b9b607247ab8f0d0bd2d6173a0b842b4d173c652475c9a715eec0c7ef27eac5"
			restart: "OnFailure"
			cmd: ["sh", "-c", Script]
			env: [{name: "HOME", value: "/tmp"}, {name: "URL", value: strings.TrimSuffix(parameter.fluxReleasesURL, "/")}]
		}
		traits: [{type: "service-account", properties: name: SA}, {
			type: "json-patch"
			properties: operations: [
				// A Job past its backoffLimit stays failed under the same name, so the chart would wait on it for good.
				{op: "add", path: "/spec/backoffLimit", value: 1000},
				// flux migrate, from the Flux CLI's image, which has no curl or yq.
				{op: "add", path: "/spec/template/spec/initContainers", value: [{
					name:  "flux"
					image: "\(Registry)/fluxcd/flux-cli:v2.10.0@sha256:1a5178b1770052d6e88ab1c7c8434c5ac9bca8a8ab984dcaf6b9df31814ce9f2"
					command: ["cp", "/usr/local/bin/flux", "/work/flux"]
					securityContext: {
						allowPrivilegeEscalation: false
						readOnlyRootFilesystem:   true
						capabilities: drop: ["ALL"]
					}
					volumeMounts: [{name: "work", mountPath: "/work"}]
				}]},
				{op: "add", path: "/spec/template/spec/securityContext", value: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: type: "RuntimeDefault"}},
				{op: "add", path: "/spec/template/spec/containers/0/securityContext", value: {
					allowPrivilegeEscalation: false
					readOnlyRootFilesystem:   true
					capabilities: drop: ["ALL"]
				}},
				{op: "add", path: "/spec/template/spec/volumes", value: [{name: "tmp", emptyDir: {}}, {name: "work", emptyDir: {}}]},
				{op: "add", path: "/spec/template/spec/containers/0/volumeMounts", value: [{name: "tmp", mountPath: "/tmp"}, {name: "work", mountPath: "/work"}]},
			]
		}]
	}
	// A Job's pod template can't change, so another mirror or script is another Job.
	job: Spec & {name: "fluxcd-crd-hops-\(strings.SliceRunes(hex.Encode(sha256.Sum256(json.Marshal(Spec))), 0, 10))"}
	components: [{
		name: Access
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
				// flux migrate lists every CRD to find Flux's.
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], verbs: ["get", "list", "watch"]},
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: crds, verbs: ["patch"]},
				{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions/status"], resourceNames: crds, verbs: ["get", "patch", "update"]},
				{apiGroups: ["source.toolkit.fluxcd.io", "helm.toolkit.fluxcd.io", "kustomize.toolkit.fluxcd.io", "image.toolkit.fluxcd.io"], resources: ["*"], verbs: ["get", "list", "update", "patch"]},
			]
		}, {
			apiVersion: "rbac.authorization.k8s.io/v1"
			kind:       "ClusterRoleBinding"
			metadata: name: SA
			roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: SA}
			subjects: [{kind: "ServiceAccount", name: SA, namespace: "vela-system"}]
		}]
	}, job]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [
			for c in _install.components {
				c
				if _hops.run {dependsOn: [_hops.job.name]}
			},
			for c in _instance.components {c},
			if _hops.run for c in _hops.components {c},
			for c in _migrate.components {c},
		]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _instance.policies {p}, for p in _migrate.policies {p}, if _switch == "to-operator" {
			// The flux2 chart's objects leave the fluxcd component for the FluxInstance, which takes them over in place:
			// KubeVela lets go of them rather than deleting them. Only propagation is read at deletion.
			type: "garbage-collect"
			name: "fluxcd-hand-over"
			properties: rules: [{
				selector: {componentNames: [_install.name], resourceNames: _chartUnique}
				propagation: "orphan"
			}]
		}, {
			// 3.x applied these components. The chart takes over what it renders under the same names; the rest, the
			// namespace included, must outlive the old revision. Orphan, not strategy never: a strategy is fixed when a
			// resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "fluxcd-keep-3x"
			properties: rules: [{
				selector: componentNames: ["fluxcd-ns", "fluxcd-rbac", "fluxcd-CRD", for c in ["helm", "source", "kustomize", "image-reflector", "image-automation"] {"fluxcd-\(c)-controller"}]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-fluxcd"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
