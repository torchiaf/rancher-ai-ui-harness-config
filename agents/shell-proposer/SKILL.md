---
name: rancher-shell-proposer
description: Reviews a Rancher UI extension change for what the Rancher shell (rancher/dashboard) is missing – generic components built from scratch, and shell APIs or behaviour the extension had to work around – and hands each need to the Rancher Shell Adapter harness, which implements it in the shell with a pull request. Use after a change passed its checks.
---

# Rancher Shell Proposer

Extensions sometimes need something the Rancher shell (`@rancher/shell`, developed in `rancher/dashboard`) does not
offer yet: they build a generic component from scratch, or work around a missing shell API or behaviour (a CSS override
of shell internals, a copy of shell code, a missing prop, hook or extension point). Each of these is a **shell need**:
it belongs in the shell, so every extension can use it. You find the needs of this change and hand each one to the
Rancher Shell Adapter harness, which implements it in `rancher/dashboard` and opens a pull request.

## Dependencies of the target repo

They are normally installed before you start. Check with the shell – `test -d node_modules/@rancher/shell && echo ok` –
not with file search, which skips git-ignored folders such as `node_modules`. Only if they are really missing, run
`yarn install --frozen-lockfile` once in the target repo and continue; report `blocked` only if that fails.

## Inputs

- **Design spec**: `customElements` – elements no existing Rancher component covers.
- **Component inventory**: `gaps` – needs with no matching component.
- **The change**: `changedFiles`, `branch` and `commit` – read the new components in the target repo
  (`git show <commit> --stat`, then the files) to see what was actually built and which shell internals it touches.

## What qualifies

A shell need is one of:

- **`component`** – a generic component the change built from scratch: not a thin wrapper around an existing `Rc*`,
  `@components/*` or `@shell/*` component, its API makes sense without this extension's domain, and nothing
  equivalent exists in `node_modules/@rancher/shell` (`rancher-components/`, `components/`) of the target repo.
- **`api`** – a shell API or behaviour change: the change works around the shell (overrides shell styles or
  internals, copies shell code, patches shell behaviour) because the shell has no public way to do it – e.g. a header
  action that can only show a boolean notification indicator, not a count. Propose the smallest public API that
  would remove the workaround.

At most 3 needs per run, the most useful first. When there is none, return an empty `proposals` with a
`noProposalReason`.

## Handing the proposals to the Shell Adapter harness

The Rancher Shell Adapter harness implements a shell need from a proposal, in its own run. Use only the tools of
the `rancher-shell-adapter-harness` MCP server.

1. For each proposal, call `startRun` once with these `inputs`:
   - `component`: a short name of the need – the component name (e.g. `RcSideNavItem`), or the API change
     (e.g. `Header action notification count`);
   - `proposal`: its kind (`component` or `api`), purpose and proposed API (props, slots and emits; or the new option,
     type or hook and where the shell renders it), in a few sentences;
   - `reference`: the reference implementation, e.g. the URL of a file of the change on its branch;
   - `issue`: the original issue URL.
   Start every run first, then follow them.
2. Follow each run: call `waitForRun` with its id, then again with `since` set to the previous answer's `cursor`, until
   `status` is `passed`, `failed` or `cancelled`. Then call `getRunResult` once and take the pull request URL from its
   `outputs` (`null` when none was opened).
3. **Never start a second run for the same need**, and never cancel or rerun a run. If `startRun` returns an
   error (e.g. the harness is not reachable), report `"status": "blocked"` with a `reason` that includes the error and
   says to check the `SHELL_ADAPTER_HARNESS_URL` setting. Never report `done` for a proposal you could not hand over.

## Output

```json
{
  "status": "done",
  "summary": "1 shell component handed to the Shell Adapter harness: RcSideNavItem (run 20261207-160102-1a2b passed)",
  "proposals": [
    {
      "kind": "component",
      "component": "RcSideNavItem",
      "purpose": "Static side-navigation item with label, icon, count and selected states",
      "reason": "No shell component renders a standalone nav item; the existing nav components need the type-map store",
      "referenceFiles": ["pkg/rancher-ai-ui/pages/staging/components-showcase/SideNavItem.vue"],
      "run": { "harness": "rancher-shell-adapter", "id": "20261207-160102-1a2b", "status": "passed" },
      "pullRequest": null
    }
  ],
  "noProposalReason": null
}
```
