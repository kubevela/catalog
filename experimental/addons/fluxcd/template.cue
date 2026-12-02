package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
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

_install: {
	name:      "fluxcd"
	namespace: parameter.namespace
	chart: {
		source:  "flux2"
		repoURL: "https://fluxcd-community.github.io/helm-charts"
		version: parameter.version
		// Flux 2.7, the first to serve every API the definitions write (OCIRepository v1, the image APIs v1).
		minVersion: "2.17.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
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
	}
	keepCRDs: parameter.keepCRDs

	// Flux can't install itself, and Argo CD installing Flux is the argocd addon's business, not this one's.
	if parameter.installWith != "vela" {
		_refuse: "the fluxcd addon installs Flux with the vela installer only, not \(parameter.installWith): set installWith vela": true & false
	}
}

_migrate: {
	topology: "deploy-fluxcd"
	// The migrations take over what 3.x applied as raw manifests, with no chart.
	from: major: 3
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from fluxcd 3.x, which applied Flux's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, moving Flux's objects to the API versions it serves today, or disable 3.x first and enable this version fresh": true & false
	}
	deploy: [for c in _install.components {c.name}, if _hops.run for c in _hops.components {c.name}]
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
	]
}

// 3.x stored most of Flux's objects at beta versions today's CRDs no longer serve, and no one Flux release serves both
// ends, so the API server refuses the chart's CRDs until each object is stored again through Flux 2.6's CRDs and then
// 2.7's, with flux migrate after each. A Job of its own before the chart, on each cluster.
_hops: {
	run: _migrate.fromEarlier && parameter.chartInstall && parameter.migration.enabled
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
			if _hops.run for c in _hops.components {c},
			for c in _migrate.components {c},
		]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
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
