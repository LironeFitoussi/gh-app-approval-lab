# Lab notes: approving a deployment on behalf of a user with a GitHub App

Date: 2026-12-01. Status: tests A and B done, test C pending.

## Question

Can a GitHub App approve a pending deployment **on behalf of a user**, so that GitHub records
the user (not the app) as the reviewer? And does the environment's **Prevent self-review**
setting still block the user who triggered the run when the call goes through the app?

API under test:

```
POST /repos/{owner}/{repo}/actions/runs/{run_id}/pending_deployments
Authorization: Bearer <user access token of the GitHub App>   # ghu_...
{"environment_ids": [<id>], "state": "approved", "comment": "..."}
```

Pass criteria:

1. The run page shows the user who approved as the reviewer.
2. Prevent self-review blocks the token of the user who triggered the run.

## Results so far

| # | Criterion | Result | Evidence |
|---|-----------|--------|----------|
| 1 | Run page shows the approving user | **Pass** | Test B, [11](evidence/11-run2-approved-via-app-detail.png) |
| 2 | Prevent self-review blocks the requester's token | **Pass** | Test A (blocked) vs. test B (allowed), same user and token |
| - | Works for a reviewer who does not own the app | Pending | Test C |

## Setup

### Accounts

| Account | Role |
|---------|------|
| `LironeFitoussi` | Repo owner, app owner, required reviewer |
| `Banana47576` | Second account: collaborator, required reviewer |

Both accounts are required reviewers, so the requester is also a reviewer. That way a
block can only come from Prevent self-review, not from "not a reviewer".

### Repository

Public repo `LironeFitoussi/gh-app-approval-lab`. On GitHub Free, Pro and Team plans, required
reviewers (and so Prevent self-review) are only available on public repositories
([docs](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)).

### GitHub App `lirone-approval-lab`

Registered on the personal account, installed **only** on this repo.

| Setting | Value | Why |
|---------|-------|-----|
| Repository permission: Actions | Read-only | `GET .../pending_deployments`, `GET .../approvals` |
| Repository permission: Deployments | Read and write | `POST .../pending_deployments` |
| Metadata | Read-only | Mandatory |
| Expire user authorization tokens | On | Access token 8 h, refresh token 6 months |
| Enable Device Flow | On | Get user tokens from a terminal, no web server |
| Callback URL / wildcard matching | Empty / off | Not used by device flow; wildcard matching is a known risk |
| Webhook | Inactive | Not needed for these tests |
| Where can it be installed | Only on this account | |

Permission sources: [permissions required for GitHub Apps](https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps)
(`POST pending_deployments` → Deployments: write; `GET pending_deployments` and
`GET approvals` → Actions: read; all list both user and installation tokens).

No client secret and no private key were generated. Device flow needs only the client ID.

### Environment `gated`

Saved state, read back with `GET /repos/{owner}/{repo}/environments/gated`:

```json
{
  "can_admins_bypass": false,
  "rules": [{ "type": "required_reviewers", "prevent_self_review": true,
              "reviewers": ["LironeFitoussi", "Banana47576"] }],
  "deployment_branch_policy": "selected branches: main"
}
```

[01](evidence/01-env-gated-rules-before-second-reviewer.png) shows the form before the second
reviewer was added. The API read-back above is the final state.

Admin bypass is off because the repo owner is an admin and would otherwise be able to skip the rules.

### Workflow

[`.github/workflows/gated-run.yml`](../.github/workflows/gated-run.yml): `workflow_dispatch`,
`permissions: {}`, job `plan`, then job `apply` with `environment: gated`. The `apply` job
stops in `Waiting` until a reviewer approves.

### Scripts

- [`scripts/device-flow.sh <name>`](../scripts/device-flow.sh): gets a user access token
  with the device flow and writes it to `<name>.token` (mode 600, git-ignored). It never prints the token.
- [`scripts/approve.sh <name> [approved|rejected]`](../scripts/approve.sh): with that token, calls
  `GET /user`, `GET .../pending_deployments`, then `POST .../pending_deployments`. The token
  goes to curl through a header file, so it never shows in output or `ps`.

## Tests

### Test A: the requester tries to approve their own run (run 1)

Run [`46602141956`](https://github.com/LironeFitoussi/gh-app-approval-lab/actions/runs/46602141956),
triggered by `LironeFitoussi` ([02](evidence/02-run1-waiting-requester-view.png)).

```
$ ./scripts/approve.sh lirone
== 1. Who does this token belong to?
{ "login": "LironeFitoussi" }
== 2. What GitHub says before we try (GET pending_deployments)
[ { "environment": "gated", "current_user_can_approve": false } ]
== 3. POST pending_deployments  state=approved
HTTP 422
{
  "message": "Validation Failed",
  "errors": "No pending deployment requests to approve or reject",
  "documentation_url": "https://docs.github.com/rest/actions/workflow-runs#review-pending-deployments-for-a-workflow-run",
  "status": "422"
}
```

After the call the run was still `waiting`, with 0 approvals.

In the UI, the requester gets "View pending deployments" with no approve button, and
"Review needed from Banana47576" ([03](evidence/03-run1-requester-ui-view-only-no-approve.png)).

Run 1 was then approved **in the UI** by `Banana47576`
([05](evidence/05-run1-banana-review-banner.png), [06](evidence/06-run1-banana-ui-review-dialog.png),
[07](evidence/07-run1-apply-started-after-ui-approval.png)). Review history: `Banana47576`,
`approved`, empty comment. This is the baseline for a plain UI approval.

### Test B: the same user and token approve someone else's run (run 2)

Run [`46603415802`](https://github.com/LironeFitoussi/gh-app-approval-lab/actions/runs/46603415802),
triggered by `Banana47576` ([08](evidence/08-run2-triggered-by-banana.png),
[09](evidence/09-run2-waiting.png)).

```
$ RUN_ID=46603415802 ./scripts/approve.sh lirone
== 1. Who does this token belong to?
{ "login": "LironeFitoussi" }
== 2. What GitHub says before we try (GET pending_deployments)
[ { "environment": "gated", "current_user_can_approve": true } ]
== 3. POST pending_deployments  state=approved
HTTP 200
[ { "id": 8189760813, "environment": "gated",
    "creator": "Banana47576", "performed_via_github_app": "github-actions" } ]
```

Review history (`GET .../approvals`):

```json
{ "state": "approved", "user": "LironeFitoussi", "environments": ["gated"],
  "comment": "lab test via GitHub App user token (lirone)" }
```

The run page shows **LironeFitoussi approved** with the comment, and the `apply` job ran
([10](evidence/10-run2-approved-via-app-full.png), [11](evidence/11-run2-approved-via-app-detail.png)).

### A vs. B

| | Test A | Test B |
|---|---|---|
| User / token | `LironeFitoussi` / `lirone.token` | `LironeFitoussi` / `lirone.token` |
| In required reviewers | yes | yes |
| Run triggered by | **`LironeFitoussi`** | **`Banana47576`** |
| `current_user_can_approve` | `false` | `true` |
| `POST pending_deployments` | **422** | **200** |

Only the triggering user changed, and the result flipped. The block in test A is Prevent self-review.

## Findings

1. **A GitHub App user access token (`ghu_`) approves as the user.** `GET /approvals` and the
   run page both name the user. The app's name does not appear anywhere on the run page.
2. **An app approval looks the same as a UI approval.** Only the comment tells them apart. A
   system that needs to know where an approval came from must say so in the comment and keep
   its own audit record.
3. **Prevent self-review applies to API calls made through the app.** The error is generic:
   `422 "No pending deployment requests to approve or reject"`, not "self-review". GitHub
   seems to filter the pending list down to what this user may approve. Check
   `current_user_can_approve` first to give the user a clear message.
4. **The POST response is not the approval.** It returns the deployment objects:
   `creator` is the user who triggered the run, and `performed_via_github_app` is
   `github-actions`. To know who approved, read `GET .../approvals`.
5. **Two repository permissions are enough:** Actions read and Deployments write.
6. **Device flow needs only the client ID.** No client secret or private key is needed to get a
   user token. Tokens expire after 8 h; the refresh token lasts 6 months.
7. **A reviewer must be an explicit collaborator.** Public read access is not enough to be
   picked as a required reviewer.
8. **Read settings back from the API, not from the screen.** An unsaved checkbox
   (admin bypass) looked off in the UI but was still `true` until "Save protection rules".

## Next

- **Test C:** `LironeFitoussi` triggers run 3; repeat test A; then `Banana47576` approves with
  their own token (`banana.token`). Shows the approach works for a reviewer who does not own the app.
- Delete the app's user authorizations and the tokens when the lab is done.
