package main

// The controller exits on a timeout or response limit of 0 or less, or a timeout it cannot parse, and a forEach
// limit of 0 or less fails every forEach step, so refuse those here. The checks are kept out of parameter.cue,
// where KubeVela 1.11's CLI cannot turn them into the parameter schema.
_forEachMaxItems:      parameter.forEachMaxItems & >0
_httpMaxTimeout:       parameter.httpMaxTimeout & =~"^([0-9]*\\.?[0-9]+(ns|us|µs|ms|s|m|h))+$" & !~"^([0.]+(ns|us|µs|ms|s|m|h))+$"
_httpMaxResponseBytes: parameter.httpMaxResponseBytes & >0

workflow: {
	name: const.name
	type: "k8s-objects"
	properties: objects: [{
		apiVersion: "apps/v1"
		kind:       "Deployment"
		metadata: {
			labels: {
				"app.kubernetes.io/instance": const.name
				"app.kubernetes.io/name":     const.name
				"app.kubernetes.io/version":  parameter.version
				"controller.oam.dev/name":    const.name
			}
			name:        const.name
			"namespace": const.namespace
		}
		"spec": {
			"replicas": 1
			selector: {
				matchLabels: {
					"app.kubernetes.io/instance": const.name
					"app.kubernetes.io/name":     const.name
				}
			}
			template: {
				metadata: {
					annotations: {
						"prometheus.io/path":   "/metrics"
						"prometheus.io/port":   "8080"
						"prometheus.io/scrape": "true"
					}
					labels: {
						"app.kubernetes.io/instance": const.name
						"app.kubernetes.io/name":     const.name
					}
				}
				spec: {
					containers: [
						{
							"args": [
								"--metrics-bind-address=:8080",
								"--leader-elect",
								"--health-probe-bind-address=:9440",
								"--concurrent-reconciles=\(parameter.concurrentReconciles)",
								"--kube-api-qps=\(parameter.kubeQPS)",
								"--kube-api-burst=\(parameter.kubeBurst)",
								"--max-workflow-wait-backoff-time=\(parameter.maxWorkflowWaitBackoffTime)",
								"--max-workflow-failed-backoff-time=\(parameter.maxWorkflowFailedBackoffTime)",
								"--max-workflow-step-error-retry-times=\(parameter.maxWorkflowStepErrorRetryTimes)",
								"--max-for-each-items=\(_forEachMaxItems)",
								"--max-workflow-http-timeout=\(_httpMaxTimeout)",
								"--max-workflow-http-response-bytes=\(_httpMaxResponseBytes)",
								"--workflow-http-deny-config-template-name=\(const.httpDenyTemplate)",
								"--feature-gates=EnableSuspendOnFailure=false",
								"--feature-gates=EnableBackupWorkflowRecord=false",
								"--feature-gates=EnableCelExpressions=\(parameter.enableCelExpressions)",
							]
							"image":           "\(parameter.image):v\(parameter.version)"
							"imagePullPolicy": parameter.imagePullPolicy
							"name":            const.name
							"env": [{
								"name": "POD_NAMESPACE"
								"valueFrom": fieldRef: fieldPath: "metadata.namespace"
							}, if parameter.enableCueExpVariable {
								"name":  "CUE_EXPERIMENT"
								"value": "evalv3=0,keepvalidators=0"
							}]
							"resources": {
								"limits": {
									"cpu":    parameter.resources.limits.cpu
									"memory": parameter.resources.limits.memory
								}
								"requests": {
									"cpu":    parameter.resources.requests.cpu
									"memory": parameter.resources.requests.memory
								}
							}
						},
					]
					"securityContext": {}
					"serviceAccount":     const.name
					"serviceAccountName": const.name
				}
			}
		}
	}]
}
