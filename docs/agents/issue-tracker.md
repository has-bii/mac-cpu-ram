# Issue tracker: GitHub

Issues and specs live in GitHub Issues for `has-bii/mac-cpu-ram`. Use `gh` and pass `--repo has-bii/mac-cpu-ram` to issue commands so writes target this repo.

- Publish a spec or ticket: `gh issue create --title "..." --body "..."`. Use a heredoc for multiline bodies.
- Fetch a ticket: `gh issue view <number> --json number,title,body,labels,comments`.
- List issues: `gh issue list --state open`, adding label filters as needed.
- Comment: `gh issue comment <number> --body "..."`.
- Apply or remove labels: `gh issue edit <number> --add-label "..."` or `--remove-label "..."`.
- Close an issue: post the reason as a comment, then run `gh issue close <number>`.

Use native GitHub sub-issues and issue dependencies for parent and blocker links. If those features are unavailable, put `Part of #<parent>` or `Blocked by: #<number>, #<number>` at the top of the child issue. A ticket is unblocked only when all blockers are closed.

**PRs as a request surface: no.**

For `/wayfinder`, use an issue labeled `wayfinder:map` as the map and link tickets as sub-issues. The next ticket is the first open, unassigned child in map order with no open blockers. Claim it with `gh issue edit <number> --add-assignee @me`. To resolve it, comment with the answer, close it, and link the decision from the map.
