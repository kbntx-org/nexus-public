---
title: Rebuild the cluster
---

Bring the cluster back from nothing. ArgoCD deploys everything once it runs; these are the manual
steps around it.

## Before you start

- WARP, `mise install`, and the stack prerequisites from [Kubernetes](how-to.md).
- Vault's unseal keys and storage credentials, and the ArgoCD GitHub App's credentials, all kept out
  of band.

## Steps

1.  **Restore from backups**: in `vault/server/values.yaml`, and in any other database's chart you
    want back, set `recovery.sourcePath` to the current `backup.destinationPath`, point
    `backup.destinationPath` at a new path, and push.

2.  **Create the bastion and the VMs**: `tofu apply` in `platform/core/incus/bastion/`, then in
    `platform/core/kubernetes/provision/`, and
    [get the kubeconfig](how-to.md#get-the-kubeconfig-and-talosconfig).

3.  **Install the Prometheus CRDs, Cilium and ArgoCD**, the last two without what needs other CRDs.
    Keep the release names: ArgoCD adopts them.

    ```sh
    helm dependency build platform/core/monitoring
    helm template monitoring platform/core/monitoring \
      --show-only 'charts/prometheus-operator-crds/charts/crds/templates/*.yaml' \
      | kubectl apply --server-side -f -

    helm dependency build platform/core/cilium
    helm install cilium platform/core/cilium -n kube-system \
      --set ingress.enabled=false --set certificate.enabled=false --set incusApi.enabled=false \
      --set cilium.hubble.metrics.serviceMonitor.enabled=false
    kubectl wait --for=create crd/ciliumnetworkpolicies.cilium.io --timeout=10m

    helm dependency build platform/core/argocd
    helm install argocd platform/core/argocd -n argocd --create-namespace \
      --set ingress.enabled=false --set certificate.enabled=false \
      --set externalSecrets.enabled=false
    ```

4.  **Create the secrets Vault can't provide**:

    ```sh
    kubectl create secret generic github-app-creds -n argocd \
      --from-literal=type=git --from-literal=url=https://github.com/kbntx-org \
      --from-literal=githubAppID=<app-id> \
      --from-literal=githubAppInstallationID=<installation-id> \
      --from-file=githubAppPrivateKey=<private-key.pem>
    kubectl label secret github-app-creds -n argocd argocd.argoproj.io/secret-type=repo-creds

    kubectl create namespace vault
    kubectl create secret generic vault-secret -n vault \
      --from-literal=databaseUri='<vault-postgres-cnpg-rw-url>' \
      --from-literal=backupAccessKeyId=<r2-access-key-id> \
      --from-literal=backupSecretAccessKey=<r2-secret-access-key>
    kubectl create secret generic vault-postgres-credentials -n vault \
      --type=kubernetes.io/basic-auth \
      --from-literal=username=postgres --from-literal=password=<superuser-password>
    ```

5.  **Create the root Application without auto-sync, and sync only `foundation`** (see
    [ArgoCD design](../argocd/design.md#how-its-set-up)):

    ```sh
    yq 'del(.spec.syncPolicy)' platform/services/app-of-apps/application.yaml | kubectl apply -f -
    kubectl patch application app-of-apps -n argocd --type merge -p '{"operation":
      {"initiatedBy":{"username":"rebuild"},"sync":{"resources":[
        {"group":"argoproj.io","kind":"AppProject","name":"platform"},
        {"group":"argoproj.io","kind":"ApplicationSet","name":"foundation"}]}}}'
    ```

6.  **Unseal Vault** once its pod runs, once per key:

    ```sh
    kubectl exec -it -n vault deploy/vault -- \
      sh -c 'VAULT_ADDR=http://127.0.0.1:8200 vault operator unseal'
    ```

7.  **Turn on the root's auto-sync**, which creates every other app:

    ```sh
    kubectl apply -f platform/services/app-of-apps/application.yaml
    ```

8.  **Sync what stays failed.** A sync that timed out isn't retried on the same commit (see
    [ArgoCD design](../argocd/design.md#decisions-and-gotchas)):

    ```sh
    kubectl patch application <app> -n argocd --type merge \
      -p '{"operation":{"initiatedBy":{"username":"rebuild"},"sync":{}}}'
    ```

9.  **Stop restoring**: set each `recovery.sourcePath` back to `''` and push.

Done when every Application is `Synced` and `Healthy`.

## References

- <a href="https://github.com/kbntx-org/nexus/blob/main/platform/services/app-of-apps/values.yaml" target="_blank" rel="noopener"><code>app-of-apps/values.yaml</code></a>
  — the `ApplicationSet`s and their retry policy
