import "vela/test"

_job: {
	definition: "../crates/volcano/v1alpha1/definitions/job"
	context: {name: "train", namespace: "ml"}
}

_one: tasks: [{name: "worker", image: "busybox:1.36", cmd: ["sh", "-c", "echo done"]}]

"one task in the default queue, gang-scheduled by Volcano": test.#ComponentRender & _job & {
	parameter: _one
	expect: output: {
		apiVersion: "batch.volcano.sh/v1alpha1"
		kind:       "Job"
		metadata: name: "train"
		spec: {
			schedulerName: "volcano"
			queue:         "default"
			tasks: [{
				name:     "worker"
				replicas: 1
				template: spec: {
					restartPolicy: "OnFailure"
					containers: [{name: "worker", image: "busybox:1.36", command: ["sh", "-c", "echo done"]}] @exact()
				} @exact()
			}]
		} @exact()
	}
}

"an MPI job: a launcher and workers that start together, with the plugins they need": test.#ComponentRender & _job & {
	parameter: {
		queue:        "research"
		minAvailable: 3
		tasks: [{
			name:  "mpimaster"
			image: "volcanosh/example-mpi:0.0.3"
			cmd: ["mpiexec", "--allow-run-as-root", "--hostfile", "/etc/volcano/mpiworker.host", "-np", "2", "mpi_hello_world"]
			policies: [{event: "TaskCompleted", action: "CompleteJob"}]
		}, {
			name:     "mpiworker"
			replicas: 2
			image:    "volcanosh/example-mpi:0.0.3"
			cmd: ["/usr/sbin/sshd", "-D"]
			cpu:    "1"
			memory: "1Gi"
		}]
		plugins: {ssh: true, svc: true, mpi: {master: "mpimaster", worker: "mpiworker"}}
		policies: [{event: "PodEvicted", action: "RestartJob"}]
		maxRetry: 5
	}
	expect: output: spec: {
		queue:        "research"
		minAvailable: 3
		maxRetry:     5
		plugins: {ssh: [], svc: [], mpi: ["--master=mpimaster", "--worker=mpiworker", "--port=22"]} @exact()
		policies: [{event: "PodEvicted", action: "RestartJob"}]
		tasks: [{
			name:     "mpimaster"
			replicas: 1
			policies: [{event: "TaskCompleted", action: "CompleteJob"}]
			template: spec: containers: [{name: "mpimaster", resources?: _|_}]
		}, {
			name:     "mpiworker"
			replicas: 2
			template: spec: containers: [{
				name: "mpiworker"
				resources: {requests: {cpu: "1", memory: "1Gi"}, limits: {cpu: "1", memory: "1Gi"}} @exact()
			}]
		}]
	}
}

"a GPU task asks for nvidia.com/gpu, or the device resource named": test.#ComponentRender & _job & {
	parameter: tasks: [
		{name: "nvidia", image: "trainer:1.4", gpu: 2},
		{name: "amd", image: "trainer:1.4", gpu: 1, gpuResource: "amd.com/gpu"},
	]
	expect: output: spec: tasks: [
		{template: spec: containers: [{resources: limits: {"nvidia.com/gpu": 2} @exact()}]},
		{template: spec: containers: [{resources: limits: {"amd.com/gpu": 1} @exact()}]},
	]
}

"PyTorch and TensorFlow plugins point at their tasks, on their own ports": test.#ComponentRender & _job & {
	parameter: {
		tasks: [{name: "master", image: "t:1"}, {name: "worker", image: "t:1"}, {name: "ps", image: "t:1"}]
		plugins: {pytorch: {}, tensorflow: {port: 2223}, env: true}
	}
	expect: output: spec: plugins: {
		pytorch: ["--master=master", "--worker=worker", "--port=23456"]
		tensorflow: ["--ps=ps", "--worker=worker", "--port=2223"]
		env: []
	} @exact()
}

"a plugin switched off sends nothing": test.#ComponentRender & _job & {
	parameter: _one & {plugins: {ssh: false, svc: false}}
	expect: output: spec: plugins?: _|_
}

"env takes values and Secret references": test.#ComponentRender & _job & {
	parameter: tasks: [{
		name:  "worker"
		image: "t:1"
		env: [{name: "EPOCHS", value: "10"}, {name: "TOKEN", secretKeyRef: {name: "hub", key: "token"}}]
	}]
	expect: output: spec: tasks: [{template: spec: containers: [{env: [
		{name: "EPOCHS", value: "10"},
		{name: "TOKEN", valueFrom: secretKeyRef: {name: "hub", key: "token"}},
	]}]}]
}

"a task waits for the tasks it depends on, with its own retries and gang size": test.#ComponentRender & _job & {
	parameter: tasks: [
		{name: "prepare", image: "t:1"},
		{name: "train", image: "t:1", replicas: 4, minAvailable: 2, maxRetry: 2, dependsOn: ["prepare"], restartPolicy: "Never"},
	]
	expect: output: spec: tasks: [_, {
		minAvailable: 2
		maxRetry:     2
		dependsOn: name: ["prepare"]
		template: spec: restartPolicy: "Never"
	}]
}

"priority, network topology and another scheduler reach the Job": test.#ComponentRender & _job & {
	parameter: _one & {
		priorityClassName: "high"
		networkTopology: {mode: "soft", highestTierAllowed: 2}
		schedulerName: "batch"
	}
	expect: output: spec: {
		priorityClassName: "high"
		networkTopology: {mode: "soft", highestTierAllowed: 2}
		schedulerName: "batch"
	}
}

"a policy can match an exit code instead of an event": test.#ComponentRender & _job & {
	parameter: _one & {policies: [{exitCode: 137, action: "RestartTask"}]}
	expect: output: spec: policies: [{exitCode: 137, action: "RestartTask"}]
}

"refuses a Job with no tasks": test.#ComponentRender & _job & {
	parameter: tasks: []
	expect: error: =~"tasks"
}

"refuses a task named twice": test.#ComponentRender & _job & {
	parameter: tasks: [{name: "worker", image: "t:1"}, {name: "worker", image: "t:1"}]
	expect: error: =~"task worker is listed twice"
}

"refuses a gang bigger than the Job": test.#ComponentRender & _job & {
	parameter: _one & {minAvailable: 2}
	expect: error: =~"minAvailable 2 is more than the 1 pods the tasks run"
}

"refuses a task's gang bigger than the task": test.#ComponentRender & _job & {
	parameter: tasks: [{name: "worker", image: "t:1", replicas: 2, minAvailable: 3}]
	expect: error: =~"task worker's minAvailable 3 is more than its 2 replicas"
}

"refuses a dependency on a task that isn't there": test.#ComponentRender & _job & {
	parameter: tasks: [{name: "train", image: "t:1", dependsOn: ["prepare"]}]
	expect: error: =~"task train depends on prepare, which is not one of the tasks"
}

"refuses a plugin pointing at a task that isn't there": test.#ComponentRender & _job & {
	parameter: _one & {plugins: mpi: {}}
	expect: error: =~"the mpi plugin's master is master, which is not one of the tasks"
}

"refuses a policy with both an event and an exit code": test.#ComponentRender & _job & {
	parameter: _one & {policies: [{event: "PodFailed", exitCode: 1, action: "RestartJob"}]}
	expect: error: =~"a policy matches an event or an exit code, not both"
}

"refuses a policy with neither an event nor an exit code": test.#ComponentRender & _job & {
	parameter: _one & {policies: [{action: "RestartJob"}]}
	expect: error: =~"a policy matches an event or an exit code"
}

"refuses an action Volcano doesn't take": test.#ComponentRender & _job & {
	parameter: _one & {policies: [{event: "PodFailed", action: "Retry"}]}
	expect: error: =~"action"
}

"refuses an env entry with both a value and a Secret": test.#ComponentRender & _job & {
	parameter: tasks: [{name: "worker", image: "t:1", env: [{name: "A", value: "1", secretKeyRef: {name: "s", key: "k"}}]}]
	expect: error: =~"env A takes a value or a secretKeyRef, not both"
}

"refuses a task name Kubernetes can't use": test.#ComponentRender & _job & {
	parameter: tasks: [{name: "Worker_1", image: "t:1"}]
	expect: error: =~"name"
}

"healthy while Volcano runs it, counting its pods": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: {
		state: phase: "Running"
		running:   2
		pending:   1
		succeeded: 0
		minAvailable: 3
	}
	expect: {
		healthy: true
		message: "Running: 2 running, 1 pending, 0 succeeded, 0 failed"
		details: {phase: "Running", queue: "default", running: "2", pending: "1", succeeded: "0", failed: "0", retryCount: "0"}
	}
}

"healthy while it waits for the whole gang to fit": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: {state: phase: "Pending", pending: 1}
	expect: {healthy: true, message: "Pending: 0 running, 1 pending, 0 succeeded, 0 failed"}
}

// Volcano makes a job's pods only once its queue admits it, so until then every count is zero.
"healthy while it waits in its queue, saying so": test.#ComponentStatus & _job & {
	parameter: _one & {queue: "research"}
	observed: output: {spec: queue: "research", status: {state: phase: "Pending", minAvailable: 1}}
	expect: {healthy: true, message: "Waiting in queue research"}
}

"waiting in the default queue when the job names none": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: state: phase: "Pending"
	expect: message: "Waiting in queue default"
}

"healthy once complete": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: {state: phase: "Completed", succeeded: 1}
	expect: {healthy: true, message: "Completed: 0 running, 0 pending, 1 succeeded, 0 failed"}
}

"healthy before Volcano reports on it": test.#ComponentStatus & _job & {
	parameter: _one
	expect: {healthy: true, message: "Waiting for Volcano"}
}

"not healthy once failed, saying why": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: {state: {phase: "Failed", reason: "PodFailed", message: "task worker failed"}, failed: 1, retryCount: 3}
	expect: {healthy: false, message: "Failed: PodFailed: task worker failed", details: retryCount: "3"}
}

"not healthy once aborted": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: state: phase: "Aborted"
	expect: {healthy: false, message: "Aborted: 0 running, 0 pending, 0 succeeded, 0 failed"}
}

"not healthy once terminated": test.#ComponentStatus & _job & {
	parameter: _one
	observed: output: status: state: {phase: "Terminated", reason: "TaskFailed"}
	expect: {healthy: false, message: "Terminated: TaskFailed"}
}
