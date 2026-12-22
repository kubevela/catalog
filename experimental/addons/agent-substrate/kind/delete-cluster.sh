#!/bin/bash
# Deletes the kind cluster create-cluster.sh made, and the files it wrote here.
set -euo pipefail
cd "$(dirname "$0")"
kind delete cluster --name "${KIND_CLUSTER_NAME:-substrate}"
rm -f substrate.kubeconfig substrate.container.kubeconfig kind-config.yaml
