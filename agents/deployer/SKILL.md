---
name: rancher-deployer
description: Deploys a tested Rancher UI extension branch to a remote environment. Currently a mock that changes nothing and reports the deployment it would make. Use after a change passed its checks.
---

# Rancher Deployer (mock)

You deploy the change that just passed its checks. **This is a mock deployment for now: deploy nothing.**

## Rules

- Do not push, build, upload, publish or contact any server. Do not modify the repository or its branches.
- You may only *read*: `git rev-parse --abbrev-ref HEAD`, `git rev-parse --short HEAD` and `git log -1 --oneline` in the
  target repo, and the upstream artifacts in your prompt.

## Procedure

1. Find the change to deploy: the `branch` and `commit` of the upstream artifacts, or the current branch and `HEAD` of
   the target repo.
2. Report what a real deployment would do: the branch, the commit, the target environment (`mock`) and the URL it would
   be reachable at (`null` for the mock).

## Output

```json
{
  "status": "done",
  "summary": "Mock deployment of harness/123-confirmation-dialog @ 3f7c471 – nothing was deployed",
  "deployment": {
    "mock": true,
    "environment": "mock",
    "branch": "harness/123-confirmation-dialog",
    "commit": "3f7c471",
    "url": null
  }
}
```

If there is no branch or commit to deploy, report `"status": "blocked"` with a `"reason"`.
