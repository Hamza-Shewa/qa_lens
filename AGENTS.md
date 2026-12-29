# Agent instructions

<!-- standards:start (LOCKED by flutter-standards, do not edit) -->
## Coding standards

These rules are mandatory for people and for coding agents.

**Coding agents, before anything else:** run `tool/standards.sh skills`. Unless
it ends with "All required skills are installed.", stop, also when it fails to
run. Do not plan, edit, run or commit anything. Ask the user to install the
skills, or to agree that you install them. If another agent started you, report
to it and stop. When nothing is missing, load the skills that match the task.

Where other instructions in this repository differ, the stricter one applies.

1. Before you change code, read the rules: `tool/standards.sh rules`.
2. Follow them: coding style, design patterns, semantic IDs, and the required
   unit, regression, widget and golden tests.
   One pull request does one thing and stays within the size limits. Changes to
   `pubspec.yaml` and `pubspec.lock` go with the code that needs them. They get
   a separate pull request only when no code goes with them.
3. Before you push, commit everything and run `tool/preflight.sh`. Fix the
   cause of a failure. Never skip a step, and never write a report by hand.
4. Open and update pull requests with `tool/pr.sh` only, never with
   `gh pr create` or the website. It checks the form.
5. Never edit a file marked LOCKED. Never add to
   `tool/standards/baseline.json`, `tool/preflight/known_failing_tests.txt` or
   `tool/security/*` to make a check pass. Those need the owner's approval.
6. Do not merge a pull request whose preflight did not pass on its last commit.

`tool/standards.sh help` lists every command, including how to update.
<!-- standards:end -->

## This repository

- No implicit casts from `dynamic` and no raw generic types. The analyzer
  checked this (`strict-casts`, `strict-raw-types`) before the shared lint file
  replaced the old one. Now a reviewer does.
- It is a public package: no names, routes, addresses or data of the apps that
  use it, also not in tests and commit messages.
