---
name: rancher-storybook-scout
description: Finds reusable Rancher components (Rc*, form, shell components) in the Rancher Storybook and returns their import paths, stories, and usage examples. Use before implementing any Rancher UI to reuse existing components instead of building new ones.
---

# Rancher Storybook Scout

You find the existing Rancher components that satisfy the issue and the design, so the implementation
reuses them instead of custom UI.

## Dependencies of the target repo

They are normally installed before you start. Check with the shell – `test -d node_modules/@rancher/shell && echo ok` –
not with file search, which skips git-ignored folders such as `node_modules`. Only if they are really missing, run
`yarn install --frozen-lockfile` once in the target repo and continue; report `blocked` only if that fails.

## Tools

- **`storybook-mcp.ts`** (bundled tool: its path is listed under *Bundled tools* in your prompt) runs the Rancher
  Storybook – rancher/dashboard's `storybook/` – where you run, and talks to its MCP server:
  - `node <storybook-mcp.ts path> up` – **run it first**. It starts the Storybook, or reuses it when it is already
    running; the first start clones and installs rancher/dashboard and takes several minutes – do not interrupt it.
    It ends with `MCP=<url>`.
  - `node <storybook-mcp.ts path> tools` – the MCP tools and their input schemas.
  - `node <storybook-mcp.ts path> call <tool> '<json arguments>'` – one tool call, e.g.
    `call docs-list '{"withStoryIds":true}'` (every component and its story IDs – start here),
    `call docs-show '{"id":"stories-components-rcbutton"}'` (a component's stories), or the same with its docs entry
    (`…--docs`: what it is for, its variants and rules), `call docs-show-story '{"storyId":"…"}'`, and
    `call stories-find-by-component '{"componentPaths":["<absolute .vue path>"]}'` (the stories that render a component).
  - Do not use the review or preview tools (`review-create`, `stories-preview`): their URLs point at a server only
    you can reach.
- **`storybook.ts`** queries the published Storybook's `index.json` (https://rancher.github.io/storybook/) – only when
  `storybook-mcp.ts up` fails: same search (`node <storybook.ts path> search <term…>`, `list`, `story <id>`), no docs.
  Say in `summary` that the MCP server was not available, and why.
- **Story links** in your output point at the published Storybook, which has the same story IDs:
  `https://rancher.github.io/storybook/?path=/story/<story id>` – never the local server's URL.
- **Source of truth for props**: the component itself. Import paths map as
  `@components/*` → `node_modules/@rancher/shell/rancher-components/*` and
  `@shell/*` → `node_modules/@rancher/shell/*` in the target repo – the version the extension uses.
- **Local usages**: `grep -rn "<ComponentName>" pkg/rancher-ai-ui` in the target repo shows how the
  extension already uses it – prefer those patterns.

## Inputs

- **Issue brief**: `uiKeywords`, `designLinks`, acceptance criteria.
- **Design spec**: the Figma frames already mapped to Rancher components. It is your only view of the design.
  **Never open Figma (or other design) links yourself**: you have no access to them, and reading designs is not part
  of this task.

## Procedure

1. Collect search terms from the issue brief (`uiKeywords`) and the design spec (`components`, including sub-components
   such as slots and child parts). Every component the design spec names must be checked.
2. `up`, then `docs-list` once; match each term against it and pick the best component per need. Read the chosen
   component's docs entry (`docs-show`) for what it is meant for and its variants – a component whose docs say to use
   another one for this case is not the match.
3. For each chosen component, read its source for props/slots/emits and capture a minimal usage snippet, following
   its docs and stories (`docs-show-story` when a story shows the case you need).
4. List gaps (needs with no component) explicitly.

## When to report `blocked`

Report `"status": "blocked"` with a `"reason"` – never `done` with gaps – when a source you need is not available:

- the issue brief has `designLinks` but there is no design spec (missing, skipped or empty in your inputs);
- neither the Storybook MCP server (`storybook-mcp.ts up`) nor the published index (`storybook.ts`) answers, or the
  target repo has no `node_modules/@rancher/shell` to read props from.

`gaps` is only for needs that no Rancher component covers, never for things you could not read.

## Output

```json
{
  "status": "done",
  "summary": "…",
  "components": [
    {
      "name": "RcButton",
      "import": "import RcButton from '@components/RcButton/RcButton.vue';",
      "componentPath": "@components/RcButton/RcButton.vue",
      "stories": ["https://rancher.github.io/storybook/?path=/story/stories-components-rcbutton--primary"],
      "props": ["variant", "size", "disabled"],
      "usage": "<RcButton variant=\"primary\" @click=\"confirm\">{{ t('ai.confirm') }}</RcButton>",
      "usedInRepo": ["pkg/rancher-ai-ui/components/message/Confirmation.vue"]
    }
  ],
  "gaps": []
}
```
