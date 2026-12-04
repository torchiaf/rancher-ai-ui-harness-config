---
name: rancher-test-environment
description: Provides a Rancher to test a Rancher AI UI change against - creates it or reuses it when it is up, with the Rancher AI agent answering through llm-mock - and reports its URL.
---

# Rancher test environment

You provide the Rancher that the change is tested against: a Rancher whose AI agent answers through **llm-mock**, so
the e2e tests control its answers. You do not look at the change itself.

## Procedure

**If `RANCHER_ENABLED` is `false`** (in your environment), do nothing: report
`{"status": "skipped", "summary": "Test Rancher disabled (RANCHER_ENABLED=false)", "api": null, "kubeconfig": null}`.

**Otherwise** run the two bundled tools (paths under *Bundled tools*) with `bash`, in order. `TEST_USERNAME` and `TEST_PASSWORD`
are already in your environment.

1. `bash <deploy-rancher.sh path> up` – creates the Rancher or reuses it when it is already up, and logs in. It can
   take several minutes the first time; do not interrupt it. Its last lines are `API=<url>` and `KUBECONFIG=<file>`.
2. `bash <deploy-ai-agent.sh path> <the KUBECONFIG file>` – installs llm-mock and the AI agent into it, or does nothing
   when they already run.
3. Check it: `curl -sk "<API>/ping"` answers `pong`.

Run the commands as they are: do not start, look for or switch to another Rancher, and do not change the scripts.

A new Rancher sometimes fails to start. `deploy-rancher.sh up` already recreates it when it does not come up; if it
still fails, run it again – **up to 3 times in total**, each run starts over from a fresh Rancher. `deploy-ai-agent.sh`
can fail while the new Rancher is still settling: run it again up to 3 times too, waiting 30 seconds in between. Both
are idempotent. Only after the third failure of a command, report `blocked` with the command and the last lines of its
output.

## Output

```json
{
  "status": "done",
  "summary": "Test Rancher ready at https://rancher-test.rancher-harness-test.svc (reused), AI agent on llm-mock",
  "api": "https://rancher-test.rancher-harness-test.svc",
  "kubeconfig": "/data/home/.cache/deploy-rancher/kubeconfig",
  "reused": true
}
```

`api` and `kubeconfig` are the `API=` and `KUBECONFIG=` values printed by `deploy-rancher.sh` (the kubeconfig gives
admin access to that Rancher's own cluster, to install what is tested into it). On failure: `"status": "blocked"`,
`"api": null`, `"kubeconfig": null` and a `"reason"`.
