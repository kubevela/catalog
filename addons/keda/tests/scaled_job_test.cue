import "vela/test"

_sj: {
	definition: "keda/v1alpha1/scaled-job"
	context: {name: "thumbnails", namespace: "shop", appName: "shop"}
}

_queue: {name: "uploads", type: "rabbitmq", host: "amqp://rabbitmq.queues.svc:5672/", queueName: "uploads", value: 1, authentication: name: "rabbitmq"}

"a ScaledJob starting a Job per message, none while the queue is empty": test.#ComponentRender & _sj & {
	parameter: {image: "ghcr.io/example/thumbnails:1.4", triggers: [_queue]}
	expect: output: {
		apiVersion: "keda.sh/v1alpha1"
		kind:       "ScaledJob"
		metadata: {name: "thumbnails", annotations?: {} @exact()}
		spec: {
			jobTargetRef: {
				parallelism:  1
				backoffLimit: 6
				template: {
					metadata: labels: {"app.oam.dev/name": "shop", "app.oam.dev/component": "thumbnails"}
					spec: {
						restartPolicy: "Never"
						containers: [{name: "thumbnails", image: "ghcr.io/example/thumbnails:1.4", command?: _|_, resources?: _|_, env?: _|_}]
					} @exact()
				}
			} @exact()
			minReplicaCount:            0
			maxReplicaCount:            100
			pollingInterval:            30
			successfulJobsHistoryLimit: 100
			failedJobsHistoryLimit:     100
			envSourceContainerName:     "thumbnails"
			scalingStrategy: {strategy: "default"} @exact()
			triggers: [{
				name: "uploads"
				type: "rabbitmq"
				authenticationRef: {name: "rabbitmq", kind: "TriggerAuthentication"}
				metadata: {host: "amqp://rabbitmq.queues.svc:5672/", queueName: "uploads", mode: "QueueLength", value: "1", protocol: "auto"}
			}]
		} @exact()
	}
}

"the container's command, environment and resources": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/thumbnails:1.4"
		cmd: ["/bin/thumbnails"]
		args: ["--once"]
		env: [{name: "QUEUE", value: "uploads"}]
		cpu:                   "500m"
		memory:                "512Mi"
		serviceAccountName:    "thumbnails"
		imagePullSecrets: ["ghcr"]
		restartPolicy:         "OnFailure"
		backoffLimit:          2
		activeDeadlineSeconds: 600
		triggers: [_queue]
	}
	expect: output: spec: jobTargetRef: {
		backoffLimit:          2
		activeDeadlineSeconds: 600
		template: spec: {
			restartPolicy:      "OnFailure"
			serviceAccountName: "thumbnails"
			imagePullSecrets: [{name: "ghcr"}]
			containers: [{
				command: ["/bin/thumbnails"]
				args: ["--once"]
				env: [{name: "QUEUE", value: "uploads"}]
				resources: {requests: {cpu: "500m", memory: "512Mi"}, limits: memory: "512Mi"} @exact()
			}]
		}
	}
}

"env takes a value, a Secret's key or a ConfigMap's key": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/thumbnails:1.4"
		env: [
			{name: "QUEUE", value: "uploads"},
			{name: "EMPTY"},
			{name: "TOKEN", valueFrom: secretKeyRef: {name: "thumbnails", key: "token"}},
			{name: "BUCKET", valueFrom: configMapKeyRef: {name: "thumbnails", key: "bucket"}},
		]
		triggers: [_queue]
	}
	expect: output: spec: jobTargetRef: template: spec: containers: [{
		env: [
			{name: "QUEUE", value: "uploads", valueFrom?: _|_},
			{name: "EMPTY", value?: _|_, valueFrom?: _|_},
			{name: "TOKEN", value?: _|_, valueFrom: {secretKeyRef: {name: "thumbnails", key: "token"}, configMapKeyRef?: _|_}},
			{name: "BUCKET", value?: _|_, valueFrom: {configMapKeyRef: {name: "thumbnails", key: "bucket"}, secretKeyRef?: _|_}},
		]
	}]
}

"refuses env with both a value and valueFrom": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/thumbnails:1.4"
		env: [{name: "TOKEN", value: "x", valueFrom: secretKeyRef: {name: "thumbnails", key: "token"}}]
		triggers: [_queue]
	}
	expect: error: =~"env"
}

"refuses env reading a Secret and a ConfigMap at once": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/thumbnails:1.4"
		env: [{name: "TOKEN", valueFrom: {secretKeyRef: {name: "a", key: "b"}, configMapKeyRef: {name: "c", key: "d"}}}]
		triggers: [_queue]
	}
	expect: error: =~"env"
}

"a trigger of type other reads a setting from the Job's environment": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/runner:2"
		env: [{name: "GH_OWNER", value: "example"}]
		triggers: [{name: "builds", type: "other", scaler: "github-runner", metadata: {ownerFromEnv: "GH_OWNER", runnerScope: "org"}, authentication: name: "github"}]
	}
	expect: output: spec: {
		envSourceContainerName: "thumbnails"
		triggers: [{type: "github-runner", metadata: {ownerFromEnv: "GH_OWNER", runnerScope: "org"} @exact()}]
	}
}

"scaling strategy custom, with several triggers summed": test.#ComponentRender & _sj & {
	parameter: {
		image: "ghcr.io/example/thumbnails:1.4"
		scalingStrategy: {strategy: "custom", queueLengthDeduction: 1, runningJobPercentage: "0.5", combine: "sum"}
		triggers: [_queue, {name: "backlog", type: "redis", address: "redis:6379", listName: "backlog"}]
	}
	expect: output: spec: scalingStrategy: {strategy: "custom", customScalingQueueLengthDeduction: 1, customScalingRunningJobPercentage: "0.5", multipleScalersCalculation: "sum"} @exact()
}

"refuses the custom settings with another strategy": test.#ComponentRender & _sj & {
	parameter: {image: "x", scalingStrategy: {strategy: "eager", queueLengthDeduction: 1}, triggers: [_queue]}
	expect: error: =~"queueLengthDeduction and runningJobPercentage need strategy custom"
}

"gradual rollout lets running Jobs finish": test.#ComponentRender & _sj & {
	parameter: {image: "x", rollout: "gradual", triggers: [_queue]}
	expect: output: spec: rollout: strategy: "gradual"
}

"paused starts no new Jobs": test.#ComponentRender & _sj & {
	parameter: {image: "x", paused: true, triggers: [_queue]}
	expect: output: metadata: annotations: {"autoscaling.keda.sh/paused": "true"} @exact()
}

"refuses cpu, which KEDA doesn't scale Jobs on": test.#ComponentRender & _sj & {
	parameter: {image: "x", triggers: [{name: "cpu", type: "cpu", value: 70}]}
	expect: error: =~"trigger cpu: KEDA scales Jobs on work waiting, not on cpu"
}

"refuses a ScaledJob with no trigger": test.#ComponentRender & _sj & {
	parameter: {image: "x", triggers: []}
	expect: error: =~"scaled-job needs at least one trigger"
}

"refuses a secret in an other trigger's metadata": test.#ComponentRender & _sj & {
	parameter: {image: "x", triggers: [{name: "db", type: "other", scaler: "postgresql", metadata: {query: "select count(*) from jobs", password: "x"}}]}
	expect: error: =~"trigger db: postgresql reads password only from a TriggerAuthentication"
}

"healthy and active": test.#ComponentStatus & _sj & {
	parameter: {image: "x", triggers: [_queue]}
	observed: output: status: {conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "True"}], lastActiveTime: "2026-12-03T10:00:00Z"}
	expect: {healthy: true, message: "Active: starting Jobs for the work waiting", details: {active: "true", lastActive: "2026-12-03T10:00:00Z"}}
}

"healthy and idle": test.#ComponentStatus & _sj & {
	parameter: {image: "x", triggers: [_queue]}
	observed: output: status: conditions: [{type: "Ready", status: "True"}, {type: "Active", status: "False"}]
	expect: {healthy: true, message: "Idle"}
}

"not healthy, saying why": test.#ComponentStatus & _sj & {
	parameter: {image: "x", triggers: [_queue]}
	observed: output: status: conditions: [{type: "Ready", status: "False", message: "ScaledJob doesn't have correct triggers specification"}]
	expect: {healthy: false, message: "Not ready: ScaledJob doesn't have correct triggers specification"}
}

"waiting before KEDA reports": test.#ComponentStatus & _sj & {
	parameter: {image: "x", triggers: [_queue]}
	observed: output: status: {}
	expect: {healthy: false, message: "Waiting for KEDA"}
}
