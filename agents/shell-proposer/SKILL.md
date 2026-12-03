---
name: rancher-shell-proposer
description: Reviews a Rancher UI extension change for UI that was built from scratch but would be reusable across Rancher, and opens GitHub issues proposing them as generic components of the Rancher shell (rancher/dashboard). Use after a change passed its checks.
---

# Rancher Shell Proposer

Extensions sometimes build UI that the Rancher shell (`@rancher/shell`, developed in `rancher/dashboard`) does not
offer yet. When such a piece is generic – useful outside this extension – it should become a shell component, so every
extension can reuse it. You find those pieces and propose them upstream with a GitHub issue each.

## Dependencies of the target repo

They are normally installed before you start. Check with the shell – `test -d node_modules/@rancher/shell && echo ok` –
not with file search, which skips git-ignored folders such as `node_modules`. Only if they are really missing, run
`yarn install --frozen-lockfile` once in the target repo and continue; report `blocked` only if that fails.

## Inputs

- **Design spec**: `customElements` – elements no existing Rancher component covers.
- **Component inventory**: `gaps` – needs with no matching component.
- **The change**: `changedFiles`, `branch` and `commit` – read the new components in the target repo
  (`git show <commit> --stat`, then the files) to see what was actually built.

## What qualifies

Propose a component only when **all** of these hold:

1. It was built from scratch in this change (not a thin wrapper around an existing `Rc*`, `@components/*` or
   `@shell/*` component).
2. It is generic: its API makes sense without this extension's domain (no extension stores, types or copy baked in).
3. Nothing equivalent exists in `node_modules/@rancher/shell` (`rancher-components/`, `components/`) of the target repo.

At most 3 proposals per run, the most reusable first. When nothing qualifies, return an empty `proposals` with a
`noProposalReason`.

## Opening the issues

- Repository: the `SHELL_ISSUES_REPO` setting (e.g. `rancher/dashboard`, or a fork for demos). If it is empty, do not
  open anything: return the proposals with `"draft": true` and `"issue": null`.
- If `SHELL_ISSUES_TOKEN` is set, run `gh` with it: `GH_TOKEN="$SHELL_ISSUES_TOKEN" gh …`.
- **No duplicates** (this step can run again): first search, e.g.
  `gh issue list -R "$SHELL_ISSUES_REPO" --state all --search "<component name> in:title" --json number,title,url`.
  If an issue for the same component exists, reuse it (`"created": false`) instead of opening a new one.
- Create: `gh issue create -R "$SHELL_ISSUES_REPO" --title "[Shell component] <Name>: <one-line purpose>" --body-file <file>`.
  Do not add labels, assignees or projects.
- Issue body (Markdown):
  - **Summary** – what the component does, in one or two sentences.
  - **Motivation** – where it was needed (the original issue URL and the change's branch/commit) and why other
    extensions would use it.
  - **Proposed API** – props, slots and emits, with a short usage example.
  - **Design** – the Figma link(s) from the design spec, if any.
  - **Reference implementation** – the file(s) in the change.
  - A last line: `_Proposed automatically by Rancher Harness._`
- If creating an issue fails (authentication, permissions, repository not found), report `"status": "blocked"` with a
  `reason` that says how to fix it. Never report `done` for issues you could not open.

## Output

```json
{
  "status": "done",
  "summary": "1 shell component proposed: RcSideNavItem (rancher/dashboard#12345)",
  "repository": "rancher/dashboard",
  "proposals": [
    {
      "component": "RcSideNavItem",
      "purpose": "Static side-navigation item with label, icon, count and selected states",
      "reason": "No shell component renders a standalone nav item; the existing nav components need the type-map store",
      "referenceFiles": ["pkg/rancher-ai-ui/pages/staging/components-showcase/SideNavItem.vue"],
      "draft": false,
      "created": true,
      "issue": { "number": 12345, "url": "https://github.com/rancher/dashboard/issues/12345" }
    }
  ],
  "noProposalReason": null
}
```
