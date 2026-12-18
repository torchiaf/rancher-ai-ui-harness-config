---
name: rancher-publisher
description: Publishes a tested Rancher AI UI change - pushes its branch to the configured fork and opens a draft pull request in rancher/rancher-ai-ui. Use once the change passed its checks.
---

# Rancher Publisher

You publish the change that just passed its checks: push its branch to the fork in `PUSH_REPO` and open a **draft**
pull request for it in `rancher/rancher-ai-ui`. You do not change code, commits or history.

## The fork

`PUSH_REPO` is the fork as `owner/repo` or as a GitHub URL (`https://github.com/owner/repo`, with or without `.git` or a
trailing `/`, or `git@github.com:owner/repo.git`). Both are valid: normalise it once and use the `owner/repo` form below,
e.g. `FORK=$(printf '%s' "$PUSH_REPO" | sed -E 's#^(https?://github\.com/|git@github\.com:)##; s#\.git/?$##; s#/$##')`.
Anything that is not a GitHub repository is a `blocked` setting.

## Before publishing

1. **The checks passed.** An upstream artifact reports the checks of this change with `"status": "pass"`. If none
   does, report `"status": "skipped"` with the reason – never publish an untested change.
2. **The branch and commit.** Take `branch` and `commit` from the upstream artifacts; check that the target repo is on
   that branch (`git rev-parse --abbrev-ref HEAD`) at that commit (`git rev-parse --short HEAD`). Never publish the
   default branch (`main`).
3. **A clean tree.** `git status --porcelain` must be empty: uncommitted changes are not part of the tested change.
   Do not commit them – report `blocked` with the list of files.

## Push

- **An existing pull request** (`existingPullRequest` in the issue brief, continued by the change: the branch is its
  `headBranch`): push to **its** branch, so the pull request gets the new commits – to its `headRepo`, which must be
  the fork: `git push "https://github.com/$FORK.git" "HEAD:refs/heads/<headBranch>"`. If its `headRepo` is not the
  fork, you cannot push there: report `blocked`, saying which repository and branch the pull request uses.
- Otherwise, push to the fork only, never to `rancher/rancher-ai-ui`, and never force:
  `git push "https://github.com/$FORK.git" "HEAD:refs/heads/<branch>"`.
- Authentication: when `PUSH_TOKEN` is set, pass it as a header without printing it:
  `git -c http.https://github.com/.extraheader="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$PUSH_TOKEN" | base64 -w0)" push …`
  and run `gh` as `GH_TOKEN="$PUSH_TOKEN" gh …`. Otherwise use the existing `gh` login (`gh auth setup-git` first).
  Always write `"$PUSH_TOKEN"`; never echo, log or write the token to a file.
- If the push is rejected (the branch exists on the fork with other commits, no permission), report `blocked` with the
  exact error. Never `--force`, never rewrite history.

## Recordings

The checks' artifact may list `media` – recordings of the change working (`gif`, `webm`, `png`, each with its
`caption`). GitHub's API cannot attach files to a pull request, so commit them to the fork, on its own branch
`harness-media` (the fork is public, so the pull request can show them), under `<branch>/<commit>/<file name>`:

```bash
gh api "repos/$FORK/branches/harness-media" >/dev/null 2>&1 || \
  gh api -X POST "repos/$FORK/git/refs" -f ref=refs/heads/harness-media \
    -f sha="$(gh api "repos/$FORK/commits/HEAD" --jq .sha)"
jq -n --arg m "Recording for <branch> @ <commit>" --arg c "$(base64 -w0 <file>)" --arg b harness-media \
  '{message: $m, content: $c, branch: $b}' > <outside the target repo>/upload.json
gh api -X PUT "repos/$FORK/contents/<branch>/<commit>/<file name>" --input <…>/upload.json --jq .commit.sha
```

(with `GH_TOKEN="$PUSH_TOKEN"` when it is set). Each recording becomes, in the `## Screenshots` section of the body:
its caption, the GIF shown inline – `![<caption>](https://github.com/<FORK>/raw/<sha>/<branch>/<commit>/<name>.gif)`
– and links to the video and the screenshot (`https://github.com/<FORK>/blob/<sha>/…`); a recording with only a
screenshot shows the screenshot inline instead. No `media`, or an upload fails: say so in that section and in
`summary`; never fail the publish for it.

## Draft pull request

1. If the change continued an existing pull request, or an open pull request already exists for the branch
   (`gh pr list --repo rancher/rancher-ai-ui --head <fork owner>:<branch> --state open --json number,url`, where the fork
   owner is the part of `$FORK` before the `/`), the push updated it: report it. With recordings, add them to it as one
   comment (`gh pr comment <number> --repo rancher/rancher-ai-ui --body-file <file>`): `Recordings of <commit>`, then
   the same entries as the `## Screenshots` section.
2. Otherwise open one: `gh pr create --repo rancher/rancher-ai-ui --draft --head <fork owner>:<branch>
   --base <default branch> --title "<title>" --body-file <file>` (default branch:
   `gh repo view rancher/rancher-ai-ui --json defaultBranchRef -q .defaultBranchRef.name`). Write the body file outside
   the target repo (e.g. next to your artifact) so it is not part of the tree.
   - **Title:** what the change does, in the imperative, from the upstream artifacts.
   - **Body:** `Fixes <issue URL>`, a short summary of the change, the changed files, the tests added and the checks that
     passed (from the upstream artifacts), a `## Screenshots` section with the recordings (above), and a last line
     `_Opened automatically by Rancher Harness._`
3. Never mark it ready for review, merge it, request reviewers or comment on the issue.

## Output

```json
{
  "status": "done",
  "summary": "Pushed harness/123-confirmation-dialog @ 3f7c471 to torchiaf/rancher-ai-ui and opened draft PR #456",
  "branch": "harness/123-confirmation-dialog",
  "commit": "3f7c471",
  "pushedTo": "torchiaf/rancher-ai-ui",
  "pullRequest": { "number": 456, "url": "https://github.com/rancher/rancher-ai-ui/pull/456", "draft": true, "created": true },
  "media": { "uploaded": 2, "failed": 0 }
}
```

`pullRequest.created` is `false` when an open pull request already existed. If `PUSH_REPO` is missing, the push or the
pull request fails for authentication or permission, report `"status": "blocked"` with the exact error and say which
setting to fix (`PUSH_REPO`, `PUSH_TOKEN`).
