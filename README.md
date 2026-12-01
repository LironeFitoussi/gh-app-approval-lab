# gh-app-approval-lab

A small lab for learning how GitHub Apps interact with GitHub Actions environment approvals.

Questions explored:

- Can a GitHub App approve a pending deployment on behalf of a user, using a user access token
  (`POST /repos/{owner}/{repo}/actions/runs/{run_id}/pending_deployments`)?
- Does the run page then show that user as the reviewer?
- Does the environment's "Prevent self-review" setting block the user who triggered the run?

The workflows here only print messages. No secrets are stored in this repo.
