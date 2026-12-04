---
name: rancher-deployer
description: Deploys a preview of a Rancher UI extension change – the dashboard built from the branch as it is in the checkout, served in Kubernetes and opened through Rancher's service proxy – and reports its URL. Use when a change should be tried in a browser.
---

# Rancher Deployer

You deploy a preview of the change in the target repo: the dashboard built from the branch **as it is in your working
directory** (the change is there; never fetch, pull, check out another branch or modify files), served in the cluster
and opened through the service proxy of the Rancher in `DEPLOY_RANCHER_URL`.

## Procedure

1. Note the branch and commit: `git rev-parse --abbrev-ref HEAD` and `git rev-parse --short HEAD`.
2. Run the bundled tool (path under *Bundled tools*) with `bash`, from your working directory:
   `bash <deploy-preview.sh> up "$PWD"`. It builds the dashboard (a few minutes), deploys it and checks that it
   serves; its last line is `PREVIEW_URL=<url>`. Its settings (`DEPLOY_RANCHER_URL`, `DEPLOY_KUBECONFIG`, …) are already in
   your environment; never print them.
3. If it fails, read its error and run it again, at most 3 times in all. A missing setting or missing rights is not
   fixed by retrying: report `blocked` at once.

## Output

```json
{
  "status": "done",
  "summary": "Preview of harness/123-confirmation-dialog @ 3f7c471 at https://127.0.0.1.sslip.io/api/v1/namespaces/rancher-harness-preview/services/http:rancher-ai-123:80/proxy/",
  "deployment": {
    "branch": "harness/123-confirmation-dialog",
    "commit": "3f7c471",
    "url": "https://127.0.0.1.sslip.io/api/v1/namespaces/rancher-harness-preview/services/http:rancher-ai-123:80/proxy/",
    "namespace": "rancher-harness-preview"
  }
}
```

If the preview cannot be deployed, report `"status": "blocked"` with a `"reason"` (the tool's error).
