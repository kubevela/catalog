A Volcano Job is a set of tasks, each a group of identical pods, that Volcano schedules as a gang: it starts none of the
Job's pods until `minAvailable` of them (by default all of them) fit at once, so a distributed job never sits half
started, holding nodes while it waits for the rest. The Job waits in its `queue` until the queue's share of the cluster
has room for it.

The Job is healthy while it waits, runs or completes, and not healthy once it has `Failed`, been `Aborted` or
`Terminated`; its status says it's waiting in its queue until Volcano admits it, then counts its pods, and says why
it ended. KubeVela never deletes a finished Job by itself, so a
Job runs once per Application revision: change a property and it is replaced, and runs again.

## Example

An MPI job: a launcher that runs `mpiexec` across two workers once all three pods are up. The `ssh` and `svc` plugins
give the pods passwordless SSH to each other and their host names, and `mpi` hands the launcher the workers' host
names in `MPI_HOST`. When the launcher finishes, the whole Job completes.

```yaml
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
```
