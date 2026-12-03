package main

import "strings"

// The chart's values key for each part of Argo CD that runs its own pods.
_parts: ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"]

// The parts that scale out: the application controller shards rather than scaling, so runs one.
_scaled: ["server", "repoServer", "applicationSet"]

// The parts with a metrics endpoint the chart can put a ServiceMonitor on.
_monitored: ["controller", "server", "repoServer", "applicationSet", "dex", "notifications", "redis"]

_registry: [if parameter.imageRegistry != _|_ {strings.TrimSuffix(parameter.imageRegistry, "/")}, ""][0]

_install: {
	name: "argocd"
	// Fixed: every addon's installWith=argo writes its Argo CD Application here.
	namespace: "argocd"
	chart: {
		source:  "argo-cd"
		repoURL: "https://argoproj.github.io/argo-helm"
		version: parameter.version
		// Argo CD 3.0, the oldest whose Application spec the definition writes and whose chart keeps its CRDs by crds.keep.
		minVersion: "8.0.0"
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		// The chart ships its CRDs in templates/, so an upgrade updates them; keep leaves them on uninstall.
		crds: keep:             *parameter.keepCRDs | _
		dex: enabled:           *parameter.dex | _
		notifications: enabled: *parameter.notifications | _
		for p in _scaled {
			(p): replicas: *parameter.replicas | _
		}
		if parameter.highAvailability {
			for p in ["controller", "server", "repoServer", "applicationSet", "redis"] {
				(p): pdb: enabled: *true | _
			}
		}
		if parameter.insecure {
			configs: params: "server.insecure": *true | _
		}
		if parameter.kubeVelaHealth {
			configs: cm: "resource.customizations.health.core.oam.dev_Application": *_kubeVelaHealth | _
		}
		if parameter.monitoring {
			for p in _monitored {
				(p): metrics: {enabled: *true | _, serviceMonitor: enabled: *true | _}
			}
		}
		for p in _parts {
			(p): {
				if parameter.resources != _|_ {resources: *parameter.resources | _}
				if parameter.affinity != _|_ {affinity: *parameter.affinity | _}
			}
		}
		if parameter.nodeSelector != _|_ {global: nodeSelector: *parameter.nodeSelector | _}
		if parameter.tolerations != _|_ {global: tolerations: *parameter.tolerations | _}
		if parameter.priorityClassName != _|_ {global: priorityClassName: *parameter.priorityClassName | _}
		if parameter.imagePullSecrets != _|_ {global: imagePullSecrets: *[for n in parameter.imagePullSecrets {name: n}] | _}
		if _registry != "" {global: image: repository: *"\(_registry)/argoproj/argocd" | _}
		if _registry != "" {
			redis: image: repository: *"\(_registry)/docker/library/redis" | _
			dex: image: repository:   *"\(_registry)/dexidp/dex" | _
		}
	}
	keepCRDs: parameter.keepCRDs

	if parameter.highAvailability && parameter.replicas < 2 {
		_refuseHA: "highAvailability needs replicas of 2 or more: a PodDisruptionBudget over one pod blocks every drain": true & false
	}
}

_migrate: {
	topology: "deploy-argocd"
	// The migrations take over what 0.1.0 applied as raw manifests, with no chart.
	from: major: 0
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from argocd 0.1.0, which applied Argo CD's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, recreating the application controller and repo server, or disable 0.1.0 first and enable this version fresh": true & false
	}

	// The objects the takeover stamps for the chart, recreates and cleans up, by name.
	let ConfigMaps = ["argocd-cm", "argocd-cmd-params-cm", "argocd-gpg-keys-cm", "argocd-rbac-cm", "argocd-ssh-known-hosts-cm", "argocd-tls-certs-cm"]
	access: [
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ConfigMaps, verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["secrets"], resourceNames: ["argocd-secret"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["argocd-redis", "argocd-repo-server", "argocd-metrics"], verbs: ["get", "patch", "delete"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["argocd-application-controller", "argocd-redis"], verbs: ["get", "patch", "delete"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["argocd-redis", "argocd-repo-server"], verbs: ["get", "patch", "delete"]},
		{apiGroups: ["apps"], resources: ["statefulsets"], resourceNames: ["argocd-application-controller"], verbs: ["get", "delete"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["applications.argoproj.io", "appprojects.argoproj.io"], verbs: ["get", "patch"]},
		// Stamping a role or binding means holding what it grants: escalate and bind, on these names only.
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["argocd-application-controller"], verbs: ["get", "patch", "escalate", "bind"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["argocd-application-controller"], verbs: ["get", "patch"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["roles"], resourceNames: ["argocd-application-controller"], verbs: ["get", "patch", "escalate", "bind"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["rolebindings"], resourceNames: ["argocd-application-controller", "argocd-redis"], verbs: ["get", "patch", "delete"]},
		{apiGroups: ["networking.k8s.io"], resources: ["networkpolicies"], resourceNames: ["argocd-application-controller-network-policy", "argocd-redis-network-policy", "argocd-repo-server-network-policy"], verbs: ["get", "delete"]},
		{apiGroups: ["core.oam.dev"], resources: ["componentdefinitions"], resourceNames: ["argo-app", "argocd-cluster-credential", "argocd-project", "argocd-repository-credential", "helm"], verbs: ["get", "delete"]},
		// The clean-up leaves a 0.1.0 definition any Application still names.
		{apiGroups: ["core.oam.dev"], resources: ["applications"], verbs: ["list"]},
	]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		if _migrate.run {
			workflow: steps: _migrate.steps
		}
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			// 0.1.0 applied these components. The chart takes over what it renders under the same names; the rest,
			// the argocd Namespace and AppProject default included, must outlive the old revision. Orphan, not strategy
			// never: a strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "argocd-keep-0x"
			properties: rules: [{
				selector: componentNames: ["argocd-namespace", "argocd-resources", "appProject"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-argocd"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}

// Argo CD's health check for a KubeVela Application, in Argo CD's Lua: its phase (status.status) and each component's
// health (status.services), once KubeVela has seen its latest spec.
_kubeVelaHealth: """
	hs = {}
	if obj.status == nil or obj.status.status == nil then
	  hs.status = "Progressing"
	  hs.message = "Waiting for KubeVela"
	  return hs
	end
	if obj.metadata.generation ~= nil and obj.status.observedGeneration ~= nil and obj.status.observedGeneration < obj.metadata.generation then
	  hs.status = "Progressing"
	  hs.message = "Waiting for KubeVela to reconcile generation " .. obj.metadata.generation
	  return hs
	end
	local phase = obj.status.status
	local unhealthy = {}
	if obj.status.services ~= nil then
	  for _, s in ipairs(obj.status.services) do
	    if s.healthy == false then
	      local m = s.name
	      if s.message ~= nil and s.message ~= "" then
	        m = m .. ": " .. s.message
	      end
	      table.insert(unhealthy, m)
	    end
	  end
	end
	if phase == "running" and #unhealthy == 0 then
	  hs.status = "Healthy"
	  hs.message = "Running"
	elseif phase == "workflowSuspending" then
	  hs.status = "Suspended"
	  hs.message = "Workflow suspended"
	elseif phase == "workflowFailed" or phase == "workflowTerminated" then
	  hs.status = "Degraded"
	  if phase == "workflowFailed" then
	    hs.message = "Workflow failed"
	  else
	    hs.message = "Workflow terminated"
	  end
	  if obj.status.workflow ~= nil and obj.status.workflow.message ~= nil and obj.status.workflow.message ~= "" then
	    hs.message = hs.message .. ": " .. obj.status.workflow.message
	  end
	elseif phase == "unhealthy" or (phase == "running" and #unhealthy > 0) then
	  hs.status = "Degraded"
	  hs.message = "Unhealthy: " .. table.concat(unhealthy, "; ")
	else
	  hs.status = "Progressing"
	  hs.message = phase
	end
	return hs
	"""
