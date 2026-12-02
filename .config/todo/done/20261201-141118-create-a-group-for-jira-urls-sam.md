---
type: nailgun, clipboard
---

- [x] create a group for jira urls, same as github prs, for a set of project prefix, infer the Jira URLs. We'll want private config for the base url and the projects keys. We should also be able to enrich those URL from the Jira api
  - The clipboard picker has a Jira tab. A copied browse URL of the Jira site (`…/browse/KEY-1`), a board URL with a `selectedIssue`, or a bare key of one of the configured projects (e.g. `PLT-123`) becomes a Jira clip right away, its URL built from the site (`ClipJiraIssue`).
  - Its summary, status and assignee are then fetched in the background with the Jira REST API (`JiraClient.issue`, `GET /rest/api/3/issue/<key>`), reusing the `jira` keyring credentials of `nailgun sync jira`, so no new token is needed. The row shows the summary and `KEY · status · @assignee`; ⌘M pastes `[Summary (KEY)](url)`.
  - Config: `jiraClipboard: {url: https://<site>.atlassian.net, projects: [PLT, ...]}` in `~/.private/nailgun.yaml`, a top-level key since a private `clipboard` key would replace the public one. To add by hand, as agents do not edit `~/.private`.
