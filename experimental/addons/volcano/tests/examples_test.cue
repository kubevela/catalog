// Each case renders the YAML its docs/definitions/ page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"vela/test"
)

_jobPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: mpi-hello
	  namespace: research
	spec:
	  components:
	    - name: mpi-hello
	      type: volcano/v1alpha1/job
	      properties:
	        queue: research
	        plugins:
	          ssh: true
	          svc: true
	          mpi:
	            master: mpimaster
	            worker: mpiworker
	        policies:
	          - event: PodEvicted
	            action: RestartJob
	        tasks:
	          - name: mpimaster
	            image: volcanosh/example-mpi:0.0.3
	            cmd: ["/bin/sh", "-c", "mkdir -p /var/run/sshd; /usr/sbin/sshd; mpiexec --allow-run-as-root --host ${MPI_HOST} -np 2 mpi_hello_world"]
	            policies:
	              - event: TaskCompleted
	                action: CompleteJob
	          - name: mpiworker
	            replicas: 2
	            image: volcanosh/example-mpi:0.0.3
	            cmd: ["/bin/sh", "-c", "mkdir -p /var/run/sshd; /usr/sbin/sshd -D"]
	            cpu: "1"
	            memory: 1Gi
	"""#)

"the job page's MPI job renders, its launcher and workers gang-scheduled": test.#ComponentRender & {
	_c:         _jobPage.spec.components[0]
	definition: "../crates/volcano/v1alpha1/definitions/job"
	context: {name: _c.name, namespace: _jobPage.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		queue: "research"
		plugins: {ssh: [], svc: [], mpi: ["--master=mpimaster", "--worker=mpiworker", "--port=22"]} @exact()
		tasks: [{name: "mpimaster", replicas: 1}, {name: "mpiworker", replicas: 2}]
	}
}

_cronPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: nightly-train
	  namespace: research
	spec:
	  components:
	    - name: nightly-train
	      type: volcano/v1alpha1/cron-job
	      properties:
	        schedule: 0 2 * * *
	        timeZone: Europe/Dublin
	        concurrencyPolicy: Forbid
	        queue: research
	        plugins:
	          pytorch: {}
	        tasks:
	          - name: master
	            image: ghcr.io/example/trainer:2.3
	            args: ["--epochs", "10"]
	            gpu: 1
	          - name: worker
	            replicas: 3
	            image: ghcr.io/example/trainer:2.3
	            args: ["--epochs", "10"]
	            gpu: 1
	"""#)

"the cron-job page's nightly run renders": test.#ComponentRender & {
	_c:         _cronPage.spec.components[0]
	definition: "../crates/volcano/v1alpha1/definitions/cron-job"
	context: {name: _c.name, namespace: _cronPage.metadata.namespace}
	parameter: _c.properties
	expect: output: spec: {
		schedule:          "0 2 * * *"
		timeZone:          "Europe/Dublin"
		concurrencyPolicy: "Forbid"
		jobTemplate: spec: {
			plugins: pytorch: ["--master=master", "--worker=worker", "--port=23456"]
			tasks: [{name: "master"}, {name: "worker", replicas: 3, template: spec: containers: [{resources: limits: "nvidia.com/gpu": 1}]}]
		}
	}
}

_queuePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: batch-queues
	  namespace: platform
	spec:
	  components:
	    - name: research
	      type: volcano/v1alpha1/queue
	      properties:
	        weight: 2
	        capability:
	          cpu: "16"
	          memory: 64Gi
	          gpu: 4
	    - name: analytics
	      type: volcano/v1alpha1/queue
	      properties:
	        weight: 1
	        reclaimable: true
	"""#)

"the queue page's research queue renders": test.#ComponentRender & {
	_c:         _queuePage.spec.components[0]
	definition: "../crates/volcano/v1alpha1/definitions/queue"
	context: name: _c.name
	parameter: _c.properties
	expect: output: spec: {weight: 2, capability: {cpu: "16", memory: "64Gi", "nvidia.com/gpu": 4}}
}

"the queue page's analytics queue renders": test.#ComponentRender & {
	_c:         _queuePage.spec.components[1]
	definition: "../crates/volcano/v1alpha1/definitions/queue"
	context: name: _c.name
	parameter: _c.properties
	expect: output: spec: {weight: 1, reclaimable: true} @exact()
}

_schedulingPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: ranker
	  namespace: serving
	spec:
	  components:
	    - name: ranker
	      type: webservice
	      properties:
	        image: ghcr.io/example/ranker:1.2
	        ports:
	          - port: 8080
	            expose: true
	      traits:
	        - type: volcano/v1alpha1/scheduling
	          properties:
	            queue: serving
	            minAvailable: 2
	        - type: scaler
	          properties:
	            replicas: 2
	"""#)

"the scheduling page's model server renders, its two replicas a gang": test.#TraitRender & {
	_c:         _schedulingPage.spec.components[0]
	definition: "../crates/volcano/v1alpha1/definitions/scheduling"
	context: {name: _c.name, namespace: _schedulingPage.metadata.namespace}
	workload: {apiVersion: "apps/v1", kind: "Deployment", metadata: name: _c.name, spec: template: spec: containers: [{name: _c.name}]}
	parameter: _c.traits[0].properties
	expect: output: {
		metadata: annotations: "scheduling.volcano.sh/group-min-member": "2"
		spec: template: {
			metadata: annotations: "scheduling.volcano.sh/queue-name": "serving"
			spec: schedulerName: "volcano"
		}
	}
}
