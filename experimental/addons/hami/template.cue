package main

_install: {
	name:      "hami"
	namespace: parameter.namespace
	chart: {
		source:  "hami"
		repoURL: "https://project-hami.github.io/HAMi"
		version: parameter.version
		// 2.11 moved the chart's values to the paths below.
		minVersion: "2.11.0"
		majors: [2]
	}
	// Each parameter becomes a default, so the same key in parameter.values wins.
	values: {
		schedulerName: *parameter.schedulerName | _
		scheduler: {
			// Above 1, the chart adds a PodDisruptionBudget itself.
			replicas: *parameter.replicas | _
			defaultSchedulerPolicy: {
				nodeSchedulerPolicy: *parameter.nodePolicy | _
				gpuSchedulerPolicy:  *parameter.gpuPolicy | _
			}
			if parameter.excludeNamespaces != _|_ if len(parameter.excludeNamespaces) > 0 {
				admissionWebhook: whitelistNamespaces: *parameter.excludeNamespaces | _
			}
			if parameter.nodeSelector != _|_ {
				nodeSelector: *parameter.nodeSelector | _
			}
			if parameter.tolerations != _|_ {
				tolerations: *parameter.tolerations | _
			}
			if parameter.resources != _|_ {
				kubeScheduler: resources: *parameter.resources | _
				extender: resources:      *parameter.resources | _
			}
		}
		devicePlugin: {
			enabled: *parameter.devicePlugin | _
			// A struct default merges with what replaces it, so the labels are chosen whole: values, then gpuNodeLabels, then the chart's.
			nvidiaNodeSelector: [
				if parameter.values.devicePlugin.nvidiaNodeSelector != _|_ {parameter.values.devicePlugin.nvidiaNodeSelector},
				if parameter.gpuNodeLabels != _|_ {parameter.gpuNodeLabels},
				{gpu: "on"},
			][0]
			if parameter.devicePluginTolerations != _|_ {
				tolerations: *parameter.devicePluginTolerations | _
			}
		}
		devices: nvidia: {
			deviceSplitCount:    *parameter.splitCount | _
			deviceMemoryScaling: *parameter.memoryScaling | _
			defaultMemory:       *parameter.defaultMemory | _
			defaultCores:        *parameter.defaultCores | _
			gpuCorePolicy:       *parameter.corePolicy | _
		}
		if parameter.monitoring {
			prometheus: enabled: *true | _
		}
		if parameter.imageRegistry != _|_ {
			global: imageRegistry: *parameter.imageRegistry | _
		}
		if parameter.imagePullSecrets != _|_ {
			global: imagePullSecrets: *parameter.imagePullSecrets | _
		}
	}
	// The chart has no CRDs.
	keepCRDs: false
}

output: {
	apiVersion: "core.oam.dev/v1beta1"
	kind:       "Application"
	spec: {
		components: [for c in _install.components {c}]
		policies: [for p in _install.policies {p}, {
			type: "topology"
			name: "deploy-hami"
			properties: {
				if parameter.clusters != _|_ {clusters: parameter.clusters}
				if parameter.clusters == _|_ {clusterLabelSelector: {}}
			}
		}]
	}
}
