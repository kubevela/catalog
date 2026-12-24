import "vela/test"

_cron: {
	definition: "../crates/volcano/v1alpha1/definitions/cron-job"
	context: {name: "nightly", namespace: "ml"}
}

_nightly: {
	schedule: "0 2 * * *"
	tasks: [{name: "train", image: "trainer:1.4", replicas: 2}]
}

"a Volcano CronJob runs the Job on its schedule, with Volcano's defaults": test.#ComponentRender & _cron & {
	parameter: _nightly
	expect: output: {
		apiVersion: "batch.volcano.sh/v1alpha1"
		kind:       "CronJob"
		metadata: name: "nightly"
		spec: {
			schedule:                   "0 2 * * *"
			concurrencyPolicy:          "Allow"
			suspend:                    false
			successfulJobsHistoryLimit: 3
			failedJobsHistoryLimit:     1
			jobTemplate: spec: {
				schedulerName: "volcano"
				queue:         "default"
				tasks: [{name: "train", replicas: 2, template: spec: containers: [{name: "train", image: "trainer:1.4"}]}]
			} @exact()
		} @exact()
	}
}

"a time zone, a deadline and the run policy reach the CronJob": test.#ComponentRender & _cron & {
	parameter: _nightly & {
		timeZone:                "Europe/Dublin"
		concurrencyPolicy:       "Forbid"
		startingDeadlineSeconds: 300
		successfulJobsHistoryLimit: 1
		failedJobsHistoryLimit:     3
		queue:                      "nightly"
		plugins: svc:               true
	}
	expect: output: spec: {
		timeZone:                   "Europe/Dublin"
		concurrencyPolicy:          "Forbid"
		startingDeadlineSeconds:    300
		successfulJobsHistoryLimit: 1
		failedJobsHistoryLimit:     3
		jobTemplate: spec: {queue: "nightly", plugins: svc: []}
	}
}

"suspend stops new runs": test.#ComponentRender & _cron & {
	parameter: _nightly & {suspend: true}
	expect: output: spec: suspend: true
}

"refuses a schedule that isn't cron": test.#ComponentRender & _cron & {
	parameter: {schedule: "nightly", tasks: _nightly.tasks}
	expect: error: =~"schedule"
}

"refuses the Job's own refusals too": test.#ComponentRender & _cron & {
	parameter: _nightly & {minAvailable: 3}
	expect: error: =~"minAvailable 3 is more than the 2 pods the tasks run"
}

"healthy and waiting before its first run": test.#ComponentStatus & _cron & {
	parameter: _nightly
	expect: {healthy: true, message: "Waiting for its first run, on 0 2 * * *", details: schedule: "0 2 * * *"}
}

"healthy while a run is under way": test.#ComponentStatus & _cron & {
	parameter: _nightly
	observed: output: status: {
		active: [{name: "nightly-29400000", namespace: "ml"}]
		lastScheduleTime:   "2026-12-03T02:00:00Z"
		lastSuccessfulTime: "2026-12-02T02:04:10Z"
	}
	expect: {
		healthy: true
		message: "Running nightly-29400000"
		details: {active: "1", lastScheduleTime: "2026-12-03T02:00:00Z", lastSuccessfulTime: "2026-12-02T02:04:10Z"}
	}
}

"healthy once the last run succeeded": test.#ComponentStatus & _cron & {
	parameter: _nightly
	observed: output: status: {
		lastScheduleTime:   "2026-12-03T02:00:00Z"
		lastSuccessfulTime: "2026-12-03T02:04:10Z"
	}
	expect: {healthy: true, message: "Last run succeeded at 2026-12-03T02:04:10Z"}
}

"not healthy when the last run didn't succeed": test.#ComponentStatus & _cron & {
	parameter: _nightly
	observed: output: status: {
		lastScheduleTime:   "2026-12-03T02:00:00Z"
		lastSuccessfulTime: "2026-12-02T02:04:10Z"
	}
	expect: {healthy: false, message: "The run at 2026-12-03T02:00:00Z didn't succeed; the last that did was at 2026-12-02T02:04:10Z"}
}

"not healthy when no run has succeeded yet": test.#ComponentStatus & _cron & {
	parameter: _nightly
	observed: output: status: lastScheduleTime: "2026-12-03T02:00:00Z"
	expect: {healthy: false, message: "The run at 2026-12-03T02:00:00Z didn't succeed, nor has any before it"}
}

"says when it's suspended": test.#ComponentStatus & _cron & {
	parameter: _nightly & {suspend: true}
	observed: output: status: {
		lastScheduleTime:   "2026-12-03T02:00:00Z"
		lastSuccessfulTime: "2026-12-03T02:04:10Z"
	}
	expect: {healthy: true, message: "Suspended; the last run succeeded at 2026-12-03T02:04:10Z"}
}
