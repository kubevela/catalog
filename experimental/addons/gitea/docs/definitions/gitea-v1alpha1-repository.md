The step reads the repository first. If it exists, that is the end of it: its settings, its content and its
visibility are left as they are, whatever the step's properties say, and `seedFrom` is ignored. If it doesn't, the step
checks the owner, makes the organisation when `createOwner` allows (never a user), then makes the repository, either
empty or as a one-off copy of `seedFrom`. So a retry, a restart of the workflow or a second Application naming the same
repository changes nothing that is already there, and the step never deletes anything.

It authenticates with a `gitea-access` Config in the Application's namespace, named in `access`. The token goes to Gitea
from the Config's Secret as the `Authorization` header and never appears in the step, its outputs or its errors; see
[Workflow steps](/addons/catalog/gitea/guide#workflow-steps) for the token's scopes.

`seedFrom` is cloned by Gitea, not by KubeVela, so Gitea must reach it. It is a copy, not a mirror: Gitea never pulls
from it again. The step's outputs `cloneURL` and `htmlURL` are the repository's URLs as Gitea gives them, built from
its `ROOT_URL`.

## Example

Makes `kargo/kargo-demo`, public, from Kargo's demo repository, the first time the workflow runs, and passes its clone
URL on to later steps.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: kargo-demo-git
  namespace: kargo-demo
spec:
  components: []
  workflow:
    steps:
      - name: repository
        type: gitea/v1alpha1/repository
        properties:
          access: gitea
          owner: kargo
          name: kargo-demo
          private: false
          seedFrom: https://github.com/akuity/kargo-demo.git
        outputs:
          - name: clone-url
            valueFrom: cloneURL
```
