## Example

A task any Stage of the `shop` Project can run, setting an image in a kustomize overlay named for the stage. A Stage runs it with `promotion: {type: task, task: {name: kustomize-promote, vars: [...]}}`, giving `repoURL` and `image`.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop-kargo
  namespace: shop
spec:
  components:
    - name: kustomize-promote
      type: kargo/v1alpha1/promotion-task
      properties:
        vars:
          - name: repoURL
          - name: image
        steps:
          - uses: git-clone
            config:
              repoURL: ${{ vars.repoURL }}
              checkout:
                - branch: main
                  path: ./src
          - uses: kustomize-set-image
            as: update
            config:
              path: ./src/overlays/${{ ctx.stage }}
              images:
                - image: ${{ vars.image }}
                  tag: ${{ imageFrom(vars.image).Tag }}
          - uses: git-commit
            config:
              path: ./src
              message: ${{ outputs.update.commitMessage }}
          - uses: git-push
            config:
              path: ./src
```
