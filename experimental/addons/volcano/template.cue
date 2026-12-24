package main

import "strings"

_install: {
	name:      "volcano"
	namespace: parameter.namespace
	chart: {
		source:  "volcano"
		repoURL: "https://volcano-sh.github.io/helm-charts"
		version: parameter.version
		// The oldest of the three minors Volcano patches, each supporting Kubernetes 1.24 and later.
		minVersion: "1.14.0"
		majors: [1]
	}
	// The chart renders its CRDs as templates, so Helm upgrades them. Eleven of the twelve carry Helm's keep policy;
	// the shared install keeps them all on the vela installer and Flux.
	keepCRDs: true
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		custom: {
			scheduler_replicas:            *parameter.replicas | _
			controller_replicas:           *parameter.replicas | _
			admission_replicas:            *parameter.replicas | _
			hypernode_controller_replicas: *parameter.replicas | _
			if parameter.replicas > 1 {
				leader_elect_enable: *true | _
			}
			scheduler_name:            *parameter.schedulerName | _
			hypernode_controller_mode: *parameter.hyperNodes | _
			if parameter.colocation {
				colocation_enable: *true | _
			}
			// Per component rather than the chart's default_*, which the colocation agent, a DaemonSet on every node, reads too.
			for c in ["scheduler", "controller", "admission", "hypernode_controller"] {
				if parameter.resources != _|_ {"\(c)_resources": *parameter.resources | _}
				if parameter.nodeSelector != _|_ {"\(c)_ns": *parameter.nodeSelector | _}
				if parameter.tolerations != _|_ {"\(c)_tolerations": *parameter.tolerations | _}
				if parameter.affinity != _|_ {"\(c)_affinity": *parameter.affinity | _}
			}
		}
		if parameter.imageRegistry != _|_ || parameter.imagePullSecret != _|_ {
			basic: {
				if parameter.imageRegistry != _|_ {image_registry: *strings.TrimSuffix(parameter.imageRegistry, "/") | _}
				if parameter.imagePullSecret != _|_ {image_pull_secret: *parameter.imagePullSecret | _}
			}
		}
	}
}

_migrate: {
	topology: "deploy-volcano"
	// 1.0.0 applied Volcano's manifests itself, with no chart. Volcano's own chart versions are 1.x too, so the
	// entries name the addon's 1.0 alone.
	from: {major: 1, minor: 0}
	if _migrate.fromEarlier if parameter.chartInstall if !parameter.migration.enabled {
		_refuse: "upgrading from volcano 1.0.0, which applied Volcano's manifests itself: the chart can't install over them. Set migration.enabled=true for the addon to take them over in place, keeping every Volcano Job and Queue, or disable 1.0.0 first and enable this version fresh": true & false
	}
	if _migrate.fromEarlier if parameter.chartInstall if parameter.namespace != "volcano-system" {
		_refuseNamespace: "volcano 1.0.0 ran Volcano in volcano-system, and an upgrade takes it over there: leave namespace unset": true & false
	}
	if _migrate.fromEarlier if parameter.chartInstall if parameter.releaseName != _|_ {
		_refuseRelease: "the chart names Volcano's objects after the release, and 1.0.0's are named for volcano: leave releaseName unset": true & false
	}
	let Webhooks = "volcano-admission-service"
	// The objects the migrations read, stamp and delete, by name.
	access: [
		{apiGroups: ["admissionregistration.k8s.io"], resources: ["mutatingwebhookconfigurations"], resourceNames: [for n in ["jobs", "podgroups", "pods", "queues"] {"\(Webhooks)-\(n)-mutate"}], verbs: ["get", "delete"]},
		{apiGroups: ["admissionregistration.k8s.io"], resources: ["validatingwebhookconfigurations"], resourceNames: [for n in ["jobs", "pods", "queues"] {"\(Webhooks)-\(n)-validate"}], verbs: ["get", "delete"]},
		{apiGroups: ["apiextensions.k8s.io"], resources: ["customresourcedefinitions"], resourceNames: ["commands.bus.volcano.sh", "jobs.batch.volcano.sh", "numatopologies.nodeinfo.volcano.sh", "podgroups.scheduling.volcano.sh", "queues.scheduling.volcano.sh"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["configmaps"], resourceNames: ["volcano-admission-configmap", "volcano-scheduler-configmap"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["serviceaccounts"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch"]},
		{apiGroups: [""], resources: ["services"], resourceNames: ["volcano-admission-service", "volcano-scheduler-service"], verbs: ["get", "patch"]},
		{apiGroups: ["apps"], resources: ["deployments"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch"]},
		// Stamping a role or its binding means holding what the role grants, or escalate and bind on it.
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterroles"], resourceNames: ["volcano-admission", "volcano-controllers", "volcano-scheduler"], verbs: ["get", "patch", "escalate", "bind"]},
		{apiGroups: ["rbac.authorization.k8s.io"], resources: ["clusterrolebindings"], resourceNames: ["volcano-admission-role", "volcano-controllers-role", "volcano-scheduler-role"], verbs: ["get", "patch"]},
		{apiGroups: ["batch"], resources: ["jobs"], resourceNames: ["volcano-admission-init"], verbs: ["get", "delete"]},
		{apiGroups: [""], resources: ["namespaces"], resourceNames: ["volcano-monitoring"], verbs: ["get", "delete"]},
	]
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}, for c in _migrate.components {c}]
		policies: [for p in _install.policies {p}, for p in _migrate.policies {p}, {
			// 1.0.0 applied Volcano as these two components. The chart takes over what it renders under the same names; the
			// rest, the CRDs and volcano-system among them, must outlive the old revision. Orphan, not strategy never: a
			// strategy is fixed when a resource is dispatched, so only propagation is read at deletion.
			type: "garbage-collect"
			name: "volcano-keep-1x"
			properties: rules: [{
				selector: componentNames: ["volcano-resources", "ns-volcano-system"]
				propagation: "orphan"
			}]
		}, {
			type: "topology"
			name: "deploy-volcano"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
