# rancher-ai-ui-harness-config

An AI pipeline that implements GitHub issues of the Rancher AI UI extension
([`rancher/rancher-ai-ui`](https://github.com/rancher/rancher-ai-ui)): it reads the issue and its Figma designs, picks
Rancher components, writes the change with unit and e2e tests, tests it until it passes, then pushes it to your fork
with a draft pull request, can deploy a preview of it and hands reusable components to the
[Rancher Shell Adapter harness](https://github.com/torchiaf/rancher-shell-adapter-harness-config), another harness, which
adds them to the Rancher shell.

It is a configuration for [Rancher Harness](https://github.com/torchiaf/rancher-harness), which runs it.

## Pipeline

```text
issue ─┬─► design ─► components ─┬─► implement ⇄ test ─┬─► publish
jira  ─┘                         └─► rancher ────────┘ ├─► deploy
                                                        └─► propose
```

| Step | Agent | What it does |
|---|---|---|
| `issue` | Issue Analyst | Reads the GitHub issue and the issues and specs it links; extracts acceptance criteria, design links and affected areas, and finds an open pull request already working on it (e.g. from an earlier run). Stops the run when it can't read them. |
| `jira` | Jira Analyst | A mock, in parallel with `issue`: reports the Jira ticket (the `jira` input) it would analyse. |
| `design` | Figma Designer | Reads the linked Figma frames and maps them to Rancher components, CSS variables and i18n copy. |
| `components` | Storybook Scout | Finds reusable components through the Rancher Storybook's MCP server and in `rancher-ai-ui`. The published Storybook has no MCP endpoint, so [`tools/storybook-mcp.ts`](./tools/storybook-mcp.ts) runs rancher/dashboard's Storybook where the harness runs: the first run clones and installs rancher/dashboard (`~/.cache/rancher-storybook`, on the harness's volume) and starts `yarn storybook` – several minutes – and later runs reuse the running server. |
| `rancher` | Rancher+Liz | Provides the Rancher the change is tested against, in parallel with the Implementer: creates it (or reuses it when it is up) with the harness's `deploy-rancher.sh`, and installs the AI agent with **llm-mock** as its LLM with [`tools/deploy-ai-agent.sh`](./tools/deploy-ai-agent.sh) – as rancher-ai-ui's CI does, so `cy.enqueueLLMResponse` controls the answers. |
| `implement` | Implementer | Writes the change following the repo's patterns, with Jest and Cypress tests, on a `harness/<issue>-<slug>` branch – or, when the issue already has an open pull request, on that pull request's branch, on top of its changes. |
| `test` | Tester | Runs lint, l10n, Jest and the build, then Cypress e2e and Playwright visual checks as rancher-ai-ui's CI does: the built extension is served (`yarn serve-pkgs`) and developer-loaded into the Rancher of the `rancher` step, and the tests open that Rancher's dashboard. Failures go back to the Implementer, up to 3 iterations. Once everything passes, it records each user-visible criterion working in the browser (a GIF and a video with the harness's `screen-record.ts`, and a screenshot) for the pull request. |
| `publish` | Publisher | Pushes the tested branch to your fork (`PUSH_REPO`) and opens a draft pull request in `rancher/rancher-ai-ui` – or pushes to the existing pull request's branch, which then gets the new commits. Rerunnable: it never force-pushes, and reuses an open pull request for the branch. The Tester's recordings are committed to the fork's `harness-media` branch (GitHub cannot attach files through its API) and shown in the pull request's Screenshots section – or in a comment on an existing pull request. |
| `deploy` | Deployer | Off by default. Deploys a preview: builds the dashboard from the run's branch for Rancher's service proxy path, serves it with nginx in the cluster and reports `<DEPLOY_RANCHER_URL>/api/v1/namespaces/rancher-harness-preview/services/http:rancher-ai-<branch>:80/proxy/` – on the Rancher's own domain, so it talks to that Rancher with your login. With [`tools/deploy-preview.sh`](./tools/deploy-preview.sh) (from rancher-interrupt-duty's `deploy-branch.sh`). |
| `propose` | Shell Proposer | Finds what the Rancher shell is missing for the change – generic components built from scratch, and shell APIs or behaviour it had to work around (e.g. a CSS override of shell internals) – and hands each need to the [Rancher Shell Adapter harness](https://github.com/torchiaf/rancher-shell-adapter-harness-config) through its MCP endpoint: it starts a run there per need (`startRun`), follows it until it ends (`waitForRun`) and reports its pull request – a harness calling another harness. The Shell Adapter is a mock for now: it pushes nothing. |

`publish`, `deploy` and `propose` run in parallel, once the tests pass. Steps can be turned off for a run; a step
turned off also turns off the steps that `require` it: `rancher` requires `test`; `test`, `publish` and `deploy` require
`implement`. A run's inputs (`inputs` in
`harness.config.json`, the fields of the New-run form) are the **GitHub issue** (`issue`, required), **Figma links**
(`designLinks`) and a **Jira ticket** (`jira`); every agent gets all of them.

```text
harness.config.json                   steps, loop, limits, runners, run inputs, target repo
agents/<name>/{SKILL.md,agent.json}   the agents above
tools/deploy-ai-agent.sh              installs the AI agent with llm-mock into the test Rancher
tools/deploy-preview.sh               deploys a preview of the run's branch (Deployer)
tools/storybook-mcp.ts                runs the Rancher Storybook and calls its MCP server (Storybook Scout)
mcp/mcp.json                          MCP servers: GitHub, Playwright, the Shell Adapter harness
orchestrator/rancher-ai-ui.agent.md   the same pipeline as one interactive agent (see below)
```

## Requirements

- [Rancher Harness](https://github.com/torchiaf/rancher-harness) and a coding agent CLI it runs the agents in (GitHub
  Copilot CLI or Claude Code).
- A checkout of `rancher/rancher-ai-ui`. By default `../rancher-ai-ui`, next to this repo (`target.path`); the harness's
  `target` setting overrides it. In a cluster the harness clones it and runs `target.setup` (`yarn install
  --frozen-lockfile --production=false`) in the fresh checkout. The harness image sets `NODE_ENV=production`: without
  `--production=false`, yarn leaves out the dev dependencies, Jest and Cypress among them.
- For the e2e tests' Rancher: Docker locally; in a cluster, install the harness chart with
  `--set "rbac.namespaces={rancher-harness-test}"`: it creates that namespace and lets the harness use it; the
  Rancher+Liz step runs the test Rancher there. Its pods must be allowed to run privileged. Or your own Rancher and UI (Tester settings `API`, `TEST_BASE_URL`, with
  the Rancher+Liz step turned off). And the settings below.
- For previews (Deployer, off by default): a kubeconfig of the cluster where they run (`DEPLOY_KUBECONFIG`, like
  `deploy-branch.sh --kubeconfig`) – or locally, kubectl's current cluster.

## Settings

| Setting | Used by | |
|---|---|---|
| `FIGMA_TOKEN` | Figma Designer | Figma personal access token (Settings → Security → Personal access tokens, scope *File content: read*), from an account that can open the linked files. |
| `<AGENT>_ENABLED` | every agent | Added by the harness, e.g. `RANCHER_ENABLED`, `TESTER_ENABLED`: `false` turns the agent's step off by default (it is reported skipped); a run can still turn steps on or off. With `RANCHER_ENABLED=false`, set the Tester's `API` and `TEST_BASE_URL`. |
| `API`, `TEST_BASE_URL` | Tester | Optional: test against your own Rancher and UI instead – e.g. `https://127.0.0.1.sslip.io` and `https://localhost:8005` (the Tester starts `yarn dev` there from the run's checkout; keep the port free). |
| `TEST_USERNAME`, `TEST_PASSWORD` | Rancher, Tester | Admin login of the test Rancher, used by the e2e tests. |
| `TEST_RANCHER_NAMESPACE` | Rancher | Optional, in a cluster: the namespace the test Rancher runs in, one of the chart's `rbac.namespaces` (default `rancher-harness-test`). |
| `DEPLOY_RANCHER_URL`, `DEPLOY_KUBECONFIG`, `DEPLOY_KUBE_SERVER`, `DEPLOY_NAMESPACE` | Deployer | The Rancher whose **local** cluster runs the preview, e.g. `https://127.0.0.1.sslip.io`; that cluster's kubeconfig (Rancher → Download KubeConfig); in a cluster, where `127.0.0.1.sslip.io` is the pod itself, its server as seen from the pod, e.g. `https://rancher.cattle-system.svc/k8s/clusters/local`; the previews' namespace (default `rancher-harness-preview`). Turn the Deployer on with `DEPLOYER_ENABLED=true` or per run. |
| `GITHUB_TOKEN` | `github` MCP server: Issue Analyst, Implementer | Not needed with Copilot runs, which have their own GitHub access. |
| `SHELL_ADAPTER_HARNESS_URL` | `rancher-shell-adapter-harness` MCP server: Shell Proposer | The Shell Adapter harness's base URL, without `/mcp`. Default `http://localhost:4850` (see its README to run it there); in a cluster its Service, e.g. `http://rancher-harness-shell-adapter.rancher-harness.svc.cluster.local`. |
| `PUSH_REPO` | Publisher | Required: your fork of `rancher/rancher-ai-ui`, where the branch is pushed – `owner/repo` or its GitHub URL (`https://github.com/owner/repo`). |
| `PUSH_TOKEN` | Publisher | Optional: a token with "Contents: write" on the fork that can open pull requests on `rancher/rancher-ai-ui` (a classic token with `public_repo`); empty = the existing `gh` login. |

Set them on the agent cards of the harness dashboard's **Agents** page, or with `npm run settings -- set env.<KEY> <value>`
in the harness. The Figma Designer uses the Figma REST API, not Figma's remote MCP server, which only accepts browser
sign-ins from approved clients.

## Run it

```bash
git clone https://github.com/torchiaf/rancher-harness && cd rancher-harness && npm install
echo "RANCHER_HARNESS_CONFIG=<path to this repo>/harness.config.json" > .env
npm start                # dashboard on http://localhost:4848: New run → GitHub issue (+ Figma links, Jira ticket)
```

From the command line: `node src/cli.ts run --issue <url> --input designLinks=<figma url> --runner copilot`.

### In a Rancher cluster

Install the harness chart with this repository as its configuration and your settings file:

```bash
helm install harness oci://ghcr.io/torchiaf/charts/rancher-harness --version <x.y.z> -n rancher-harness --create-namespace \
  --set config.git.url=https://github.com/torchiaf/rancher-ai-ui-harness-config \
  --set "rbac.namespaces={rancher-harness-test}" \
  --set-file settingsFile=<rancher-harness>/harness.settings.json
```

- Open the dashboard through Rancher (the install notes print the URL):
  `https://<rancher>/k8s/clusters/<cluster-id>/api/v1/namespaces/rancher-harness/services/http:harness-rancher-harness:80/proxy/`.
- The chart clones this repository on every install and upgrade (`config.git.ref` picks a branch or tag): after
  changing it, run `helm upgrade … --reuse-values --force-conflicts` (Helm 4) and the harness restarts with the new pipeline once no run is
  executing.
- The settings file sets the runner and the settings above; `--set secrets.env.<KEY>=…` / `settings.env.<KEY>=…` set
  single ones. They can also be edited later in the dashboard.
- Browsers run in the chart's browser sidecar: the Tester runs Cypress there when `BROWSER_SIDECAR_URL` is set, and the
  `playwright` MCP server drives its Chrome through `BROWSER_CDP_URL` (`PLAYWRIGHT_MCP_CDP_ENDPOINT` in
  [`mcp/mcp.json`](./mcp/mcp.json)). Locally both are unset: Cypress runs here and Playwright launches its own browser.

### As an interactive agent

`node src/cli.ts install --target <rancher-ai-ui checkout>` (in the harness) copies the agent skills, the MCP config and
[`orchestrator/rancher-ai-ui.agent.md`](./orchestrator/rancher-ai-ui.agent.md) into `rancher-ai-ui`. Then pick the
`rancher-ai-ui` agent in Copilot CLI (`/agent`) or Claude Code (`/agents`) and give it an issue. It runs the same steps in
the chat, without the harness's limits, parallel steps or dashboard.
