---
placement: after
---

## A class only one team may use

Kueue takes any WorkloadPriorityClass a workload names, so without `namespaces` any team could name a high class and
preempt another's work. With it, an admission policy refuses the class's label on a workload in any other namespace,
on every kind Kueue queues, a CronJob's job template included:

```yaml
    - name: interactive
      type: kueue/v1alpha1/priority-class
      properties:
        value: 1000
        description: Interactive work, ahead of training
        namespaces: [research]
```

A Job in `ml` naming `interactive` is refused with `priority class interactive is for research, not this namespace`.
