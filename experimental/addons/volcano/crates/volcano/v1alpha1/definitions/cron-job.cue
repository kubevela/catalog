import "list"

"cron-job": {
	type:        "component"
	description: "A Volcano CronJob: a Volcano Job run on a schedule, its tasks started together or not at all, in a queue."
	attributes: {
		workload: {
			definition: {
				apiVersion: "batch.volcano.sh/v1alpha1"
				kind:       "CronJob"
			}
			type: "cronjobs.batch.volcano.sh"
		}
		status: {
			// RFC 3339 times in UTC compare as text. A run is under way while active lists it.
			healthPolicy: #"""
				_s: *context.output.status | {}
				_active: len(*_s.active | []) > 0
				_scheduled: *_s.lastScheduleTime | ""
				_succeeded: *_s.lastSuccessfulTime | ""
				isHealth: _active || _scheduled == "" || _succeeded >= _scheduled
				"""#
			customStatus: #"""
				_s: *context.output.status | {}
				_active: *_s.active | []
				_scheduled: *_s.lastScheduleTime | ""
				_succeeded: *_s.lastSuccessfulTime | ""
				_suspended: *context.output.spec.suspend | false
				message: [
					if len(_active) > 0 {"Running \(_active[0].name)"},
					if _suspended if _succeeded != "" {"Suspended; the last run succeeded at \(_succeeded)"},
					if _suspended {"Suspended"},
					if _scheduled == "" {"Waiting for its first run, on \(context.output.spec.schedule)"},
					if _succeeded == "" {"The run at \(_scheduled) didn't succeed, nor has any before it"},
					if _succeeded < _scheduled {"The run at \(_scheduled) didn't succeed; the last that did was at \(_succeeded)"},
					"Last run succeeded at \(_succeeded)",
				][0]
				"""#
			details: #"""
				$s: *context.output.status | {}
				schedule: context.output.spec.schedule
				active:   "\(len(*$s.active | []))"
				if $s.lastScheduleTime != _|_ {lastScheduleTime: $s.lastScheduleTime}
				if $s.lastSuccessfulTime != _|_ {lastSuccessfulTime: $s.lastSuccessfulTime}
				"""#
		}
	}
}

template: {
	output: {
		apiVersion: "batch.volcano.sh/v1alpha1"
		kind:       "CronJob"
		metadata: name: context.name
		spec: {
			schedule: parameter.schedule
			if parameter.timeZone != _|_ {timeZone: parameter.timeZone}
			concurrencyPolicy: parameter.concurrencyPolicy
			suspend:           parameter.suspend
			if parameter.startingDeadlineSeconds != _|_ {startingDeadlineSeconds: parameter.startingDeadlineSeconds}
			successfulJobsHistoryLimit: parameter.successfulJobsHistoryLimit
			failedJobsHistoryLimit:     parameter.failedJobsHistoryLimit
			jobTemplate: spec: _spec
		}
	}

	errs: _problems

	// _spec is each run's Job spec, as job.cue writes it: keep the two in step.
	_spec: {
		schedulerName: parameter.schedulerName
		queue:         parameter.queue
		if parameter.minAvailable != _|_ {minAvailable: parameter.minAvailable}
		if parameter.maxRetry != _|_ {maxRetry: parameter.maxRetry}
		if parameter.priorityClassName != _|_ {priorityClassName: parameter.priorityClassName}
		if parameter.policies != _|_ {policies: [for x in parameter.policies {_policy & {_x: x}}]}
		if parameter.networkTopology != _|_ {networkTopology: parameter.networkTopology}
		let Plugins = {
			if parameter.plugins != _|_ {
				for n in ["ssh", "svc", "env"] if parameter.plugins[n] != _|_ if parameter.plugins[n] {(n): []}
				if parameter.plugins.pytorch != _|_ {pytorch: ["--master=\(parameter.plugins.pytorch.master)", "--worker=\(parameter.plugins.pytorch.worker)", "--port=\(parameter.plugins.pytorch.port)"]}
				if parameter.plugins.mpi != _|_ {mpi: ["--master=\(parameter.plugins.mpi.master)", "--worker=\(parameter.plugins.mpi.worker)", "--port=\(parameter.plugins.mpi.port)"]}
				if parameter.plugins.tensorflow != _|_ {tensorflow: ["--ps=\(parameter.plugins.tensorflow.ps)", "--worker=\(parameter.plugins.tensorflow.worker)", "--port=\(parameter.plugins.tensorflow.port)"]}
			}
		}
		if len(Plugins) > 0 {plugins: Plugins}
		tasks: [for t in parameter.tasks {
			name:     t.name
			replicas: t.replicas
			if t.minAvailable != _|_ {minAvailable: t.minAvailable}
			if t.maxRetry != _|_ {maxRetry: t.maxRetry}
			if t.dependsOn != _|_ {dependsOn: name: t.dependsOn}
			if t.policies != _|_ {policies: [for x in t.policies {_policy & {_x: x}}]}
			template: spec: {
				restartPolicy: t.restartPolicy
				containers: [{
					name:  t.name
					image: t.image
					if t.cmd != _|_ {command: t.cmd}
					if t.args != _|_ {args: t.args}
					if t.env != _|_ {
						env: [for e in t.env {
							name: e.name
							if e.value != _|_ {value: e.value}
							if e.secretKeyRef != _|_ {valueFrom: secretKeyRef: e.secretKeyRef}
						}]
					}
					let Sized = {
						if t.cpu != _|_ {cpu: t.cpu}
						if t.memory != _|_ {memory: t.memory}
					}
					if len(Sized) > 0 || t.gpu != _|_ {
						resources: {
							if len(Sized) > 0 {requests: Sized}
							limits: {
								Sized
								if t.gpu != _|_ {(t.gpuResource): t.gpu}
							}
						}
					}
				}]
			}
		}]
	}

	_policy: {
		_x: {...}
		if _x.event != _|_ {event: _x.event}
		if _x.exitCode != _|_ {exitCode: _x.exitCode}
		action: _x.action
		if _x.timeout != _|_ {timeout: _x.timeout}
	}

	// _problems are what Volcano would refuse, or never run, said in the parameters' terms.
	_problems: {
		let Names = [for t in parameter.tasks {t.name}]
		let Pods = list.Sum([for t in parameter.tasks {t.replicas}])
		let Policies = [
			if parameter.policies != _|_ for x in parameter.policies {x},
			for t in parameter.tasks if t.policies != _|_ for x in t.policies {x},
		]
		_list: [
			for i, n in Names if list.Contains(list.Slice(Names, 0, i), n) {"task \(n) is listed twice"},
			if parameter.minAvailable != _|_ if parameter.minAvailable > Pods {
				"minAvailable \(parameter.minAvailable) is more than the \(Pods) pods the tasks run"
			},
			for t in parameter.tasks if t.minAvailable != _|_ if t.minAvailable > t.replicas {
				"task \(t.name)'s minAvailable \(t.minAvailable) is more than its \(t.replicas) replicas"
			},
			for t in parameter.tasks if t.dependsOn != _|_ for d in t.dependsOn if !list.Contains(Names, d) || d == t.name {
				"task \(t.name) depends on \(d), which is not one of the tasks"
			},
			if parameter.plugins != _|_ for n, roles in {
				if parameter.plugins.pytorch != _|_ {pytorch: {master: parameter.plugins.pytorch.master, worker: parameter.plugins.pytorch.worker}}
				if parameter.plugins.mpi != _|_ {mpi: {master: parameter.plugins.mpi.master, worker: parameter.plugins.mpi.worker}}
				if parameter.plugins.tensorflow != _|_ {tensorflow: {ps: parameter.plugins.tensorflow.ps, worker: parameter.plugins.tensorflow.worker}}
			} for r, task in roles if !list.Contains(Names, task) {
				"the \(n) plugin's \(r) is \(task), which is not one of the tasks"
			},
			for x in Policies if x.event != _|_ if x.exitCode != _|_ {"a policy matches an event or an exit code, not both"},
			for x in Policies if x.event == _|_ if x.exitCode == _|_ {"a policy matches an event or an exit code: set one"},
			for t in parameter.tasks if t.env != _|_ for e in t.env if e.value != _|_ if e.secretKeyRef != _|_ {
				"env \(e.name) takes a value or a secretKeyRef, not both"
			},
		]
	}._list

	parameter: {
		// +usage=When to run: five cron fields (minute, hour, day of month, month, day of week), @daily and the like, or @every and a duration
		// +ui:type=Cron
		// +ui:placeholder=0 2 * * *
		schedule: =~"^(@(yearly|annually|monthly|weekly|daily|midnight|hourly)|@every\\s+\\S+|\\S+(\\s+\\S+){4})$"
		// +usage=Time zone the schedule is read in, such as Europe/Dublin. Default: the Volcano controllers'
		// +ui:label=Time Zone
		// +ui:placeholder=Europe/Dublin
		timeZone?: string
		// +usage=What to do when a run is due while the last is still going. Allow: run both. Forbid: skip the new one. Replace: stop the old one. Default: Allow
		// +ui:label=Concurrency Policy
		concurrencyPolicy: *"Allow" | "Forbid" | "Replace"
		// +usage=Stop new runs, leaving any under way
		suspend: *false | bool
		// +usage=How late, in seconds, a run may start after its time before it is skipped
		// +ui:advanced
		// +ui:label=Starting Deadline Seconds
		startingDeadlineSeconds?: int & >=0
		// +usage=Finished runs kept that succeeded. Default: 3
		// +ui:advanced
		// +ui:label=Successful Runs Kept
		successfulJobsHistoryLimit: *3 | int & >=0
		// +usage=Finished runs kept that failed. Default: 1
		// +ui:advanced
		// +ui:label=Failed Runs Kept
		failedJobsHistoryLimit: *1 | int & >=0
		// +usage=Queue to submit to, such as one made with the volcano/v1alpha1/queue component. Default: default, the queue Volcano makes itself
		// +ui:label=Queue
		// +ui:placeholder=default
		queue: *"default" | string
		// +usage=Tasks of the Job, each a group of identical pods
		// +ui:label=Tasks
		// +ui:rowKey=name
		// +ui:itemLabel=name
		tasks: [...#Task] & list.MinItems(1)
		// +usage=Pods that must fit at once before any of the Job starts: the gang. Default: every pod of every task
		// +ui:label=Min Available
		minAvailable?: int & >=1
		// +usage=What Volcano does to the whole Job when an event happens to one of its pods or tasks. A task's own policies come first
		// +ui:label=Policies
		policies?: [...#PolicyParam]
		// +usage=Volcano's job plugins, for frameworks whose pods must find each other
		// +ui:label=Plugins
		plugins?: {
			// +usage=Passwordless SSH between the Job's pods, as MPI needs
			// +ui:advanced
			// +ui:label=SSH
			ssh?: bool
			// +usage=A headless Service for the Job, and each pod's hostname and the hosts of every task in files under /etc/volcano
			// +ui:advanced
			// +ui:label=Service
			svc?: bool
			// +usage=VK_TASK_INDEX and VC_TASK_INDEX in each pod: its index in its task
			// +ui:advanced
			// +ui:label=Task Index
			env?: bool
			// +usage=The environment PyTorch's distributed training reads (MASTER_ADDR, MASTER_PORT, WORLD_SIZE, RANK), and a Service
			// +ui:label=PyTorch
			pytorch?: {
				// +usage=Task running the master. Default: master
				master: *"master" | string
				// +usage=Task running the workers. Default: worker
				worker: *"worker" | string
				// +usage=Port the master listens on. Default: 23456
				port: *23456 | int & >=1 & <=65535
			}
			// +usage=The MPI host file for the launcher, with SSH and the Service. Default ports and tasks are Volcano's
			// +ui:label=MPI
			mpi?: {
				// +usage=Task running the launcher (mpiexec). Default: master
				master: *"master" | string
				// +usage=Task running the workers. Default: worker
				worker: *"worker" | string
				// +usage=Port SSH listens on in the workers. Default: 22
				port: *22 | int & >=1 & <=65535
			}
			// +usage=TF_CONFIG in each pod, naming the parameter servers and workers
			// +ui:label=TensorFlow
			tensorflow?: {
				// +usage=Task running the parameter servers. Default: ps
				ps: *"ps" | string
				// +usage=Task running the workers. Default: worker
				worker: *"worker" | string
				// +usage=Port each listens on. Default: 2222
				port: *2222 | int & >=1 & <=65535
			}
		}
		// +usage=Times Volcano restarts the Job before it fails it. Default: 3
		// +ui:label=Max Retry
		maxRetry?: int & >=0
		// +usage=PriorityClass for the Job's pods, used to order and preempt within and across queues
		// +ui:label=Priority Class
		priorityClassName?: string
		// +usage=Place the Job's pods within one part of the network, as HyperNodes describe it
		// +ui:advanced
		// +ui:label=Network Topology
		networkTopology?: {
			// +usage=hard: only within the tier allowed, or not at all. soft: as close as it can
			mode: *"hard" | "soft"
			// +usage=Highest HyperNode tier the pods may spread across. Tier 1 is the closest
			// +ui:label=Highest Tier Allowed
			highestTierAllowed?: int & >=1
		}
		// +usage=Scheduler to run the Job with, if Volcano was installed under another name. Default: volcano
		// +ui:advanced
		// +ui:label=Scheduler Name
		schedulerName: *"volcano" | string
	}

	#Task: {
		// +usage=Name of the task, also its pods' container name and what the plugins and dependsOn name it by
		name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
		// +usage=Pods in the task. Default: 1
		replicas: *1 | int & >=1
		// +usage=Container image the task's pods run
		// +ui:placeholder=volcanosh/example-mpi:0.0.3
		image: string
		// +usage=Command the container runs, in place of the image's entrypoint
		// +ui:label=Command
		cmd?: [...string]
		// +usage=Arguments to the command
		args?: [...string]
		// +usage=Environment variables, each a value or a key of a Secret in the Job's namespace
		env?: [...{
			// +usage=Variable name
			name: string
			// +usage=Its value
			value?: string
			// +usage=A key of a Secret in the Job's namespace to read the value from
			// +ui:label=Secret Key
			secretKeyRef?: {
				// +usage=Secret name
				name: string
				// +usage=Key in the Secret
				key: string
			}
		}]
		// +usage=CPU for each pod, requested and its limit, in cores (0.5) or millicores (500m)
		// +ui:label=CPU
		// +ui:type=CPU
		cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
		// +usage=Memory for each pod, requested and its limit, in bytes or with a suffix such as Mi or Gi
		// +ui:label=Memory
		// +ui:type=Memory
		memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		// +usage=GPUs for each pod
		// +ui:label=GPUs
		gpu?: int & >=1
		// +usage=Device resource the GPUs are counted as. Default: nvidia.com/gpu
		// +ui:advanced
		// +ui:label=GPU Resource
		gpuResource: *"nvidia.com/gpu" | string
		// +usage=Pods of this task that must fit at once, within the Job's gang. Default: all of them
		// +ui:label=Min Available
		minAvailable?: int & >=1
		// +usage=Times Volcano restarts the task before it fails it
		// +ui:label=Max Retry
		maxRetry?: int & >=0
		// +usage=Tasks that must be running or done before this one starts
		// +ui:label=Depends On
		dependsOn?: [...string]
		// +usage=What Volcano does when an event happens to one of this task's pods, ahead of the Job's own policies
		policies?: [...#PolicyParam]
		// +usage=What the kubelet does when a container exits: OnFailure restarts it in place, Never leaves it to the policies. Default: OnFailure
		// +ui:label=Restart Policy
		restartPolicy: *"OnFailure" | "Never"
	}

	#PolicyParam: {
		// +usage=Event that triggers the action, such as PodFailed or TaskCompleted. * matches every event
		event?: "*" | "PodPending" | "PodRunning" | "PodFailed" | "PodEvicted" | "Unknown" | "TaskCompleted" | "TaskFailed"
		// +usage=Container exit code that triggers the action, in place of an event
		// +ui:label=Exit Code
		exitCode?: int
		// +usage=What Volcano does
		action: "AbortJob" | "RestartJob" | "RestartTask" | "RestartPod" | "TerminateJob" | "CompleteJob" | "ResumeJob"
		// +usage=How long after the event to act, as a duration such as 10m
		// +ui:type=Duration
		timeout?: =~"^([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$"
	}
}
