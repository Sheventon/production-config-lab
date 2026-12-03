#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
bind_lab
name=scheduled-demo-orders

case "${1:-}" in
  start)
    kube -n demo create configmap "$name" --from-file="orders.js=$ROOT/load-tests/demo-orders.js" \
      --dry-run=client -o yaml | kube -n demo apply -f -
    cat <<YAML | kube -n demo apply -f -
apiVersion: batch/v1
kind: CronJob
metadata:
  name: $name
spec:
  schedule: "* * * * *"
  suspend: false
  concurrencyPolicy: Forbid
  startingDeadlineSeconds: 20
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 2
  jobTemplate:
    metadata:
      labels:
        app.kubernetes.io/component: scheduled-orders
    spec:
      backoffLimit: 0
      activeDeadlineSeconds: 40
      template:
        spec:
          automountServiceAccountToken: false
          restartPolicy: Never
          containers:
            - name: orders
              image: $K6_IMAGE
              args: [run, /scripts/orders.js]
              env:
                - {name: BASE_URL, value: "http://production-config-demo.demo.svc.cluster.local:8080"}
              resources:
                requests: {cpu: 10m, memory: 32Mi}
                limits: {cpu: 100m, memory: 96Mi}
              volumeMounts:
                - {name: script, mountPath: /scripts, readOnly: true}
          volumes:
            - name: script
              configMap:
                name: $name
YAML
    ;;
  pause)
    [[ -n "$(kube -n demo get cronjob "$name" --ignore-not-found -o name)" ]] || exit 0
    kube -n demo patch cronjob "$name" --type=merge -p '{"spec":{"suspend":true}}' >/dev/null
    scheduled_orders_drained() {
      kube -n demo get jobs -l app.kubernetes.io/component=scheduled-orders -o json |
        jq -e 'all(.items[]; any(.status.conditions[]?;
          .status=="True" and (.type=="Complete" or .type=="Failed")))' >/dev/null
    }
    wait_until 50 'scheduled order jobs to finish' scheduled_orders_drained
    ;;
  *) fail 'Use start or pause';;
esac
