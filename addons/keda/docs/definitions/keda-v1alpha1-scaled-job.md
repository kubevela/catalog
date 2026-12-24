## Examples

### A RabbitMQ queue

Runs a Job for each upload waiting in a RabbitMQ queue, up to 20 at once, reading the broker's address from a
`keda-credentials` Config called `rabbitmq` through the `rabbitmq` trigger-auth.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: thumbnails
  namespace: shop
spec:
  components:
    - name: rabbitmq
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: rabbitmq
          type: rabbitmq
    - name: thumbnails
      type: keda/v1alpha1/scaled-job
      properties:
        image: ghcr.io/example/thumbnails:1.4
        memory: 512Mi
        maxReplicas: 20
        triggers:
          - name: uploads
            type: rabbitmq
            queueName: uploads
            value: 1
            authentication:
              name: rabbitmq
```

### An SQS queue, with access keys

Runs a Job for each order import waiting in an SQS queue, up to 10 at once, reading access keys from a
`keda-credentials` Config called `aws`, created with
`vela config create aws --template=keda-credentials -n shop type=aws-access-key awsAccessKeyID=AKIA... awsSecretAccessKey=...`.
Pod identity is the better choice where the cluster has it.

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: imports
  namespace: shop
spec:
  components:
    - name: aws
      type: keda/v1alpha1/trigger-auth
      properties:
        credentials:
          secret: aws
          type: aws-access-key
    - name: imports
      type: keda/v1alpha1/scaled-job
      properties:
        image: ghcr.io/example/order-import:3.1
        maxReplicas: 10
        triggers:
          - name: imports
            type: aws-sqs-queue
            queueURL: https://sqs.eu-west-1.amazonaws.com/111122223333/imports
            awsRegion: eu-west-1
            queueLength: 1
            authentication:
              name: aws
```
