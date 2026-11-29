# Branching and commit conventions

This covers the third mandatory requirement from the brief: *"configure branching
strategy and commit practices in the repository"*. Two things enforce it:

* a **written convention** - this file, which lives in the repository;
* **branch policies** on `main`, which Azure DevOps enforces mechanically — set
  them up with `scripts/create-branch-policies.sh`, or by clicking, as described
  in the readme.md **step 11, "Protect `main` with branch policies"**
  (section 4 below explains which half belongs where).

Everything below is a plain-text convention until the policies are switched on.

---

## 1. Branch layout

```
main        ──●──────────●───────────●────  always releasable; production
               \        /            /
feature/*       ●──●───●            ●──●    short-lived work
```

| Branch | Rules |
| --- | --- |
| `main` | Protected. Never pushed to directly. Every commit on it is deployable, and every qualifying change triggers the CI/CD pipeline in `azure-pipelines.yml`. |
| `feature/<area>-<summary>` | Created from an up-to-date `main`. Lives hours to a couple of days, not weeks. Deleted when its pull request merges. |
| `fix/<summary>` | Same as a feature branch, used for defects. |
| `hotfix/<summary>` | Branch from the commit currently in production, merge back to `main` through a pull request. Rare in this project. |
| `release/*` | **Deliberately not used.** Azure Container Registry keeps every versioned image, so roll-back is "deploy the previous tag", not "keep an old branch alive". If you ever need a long-lived support branch, create it then - not before. |

`feature/*` and `fix/*` trigger the pull-request pipeline
(`azure-pipelines-pr.yml`) as soon as you open a pull request into `main`.
Nothing else about the branching strategy affects the pipeline: it triggers on
`main` and validates pull requests, nothing more.

### Day-to-day commands

```bash
git switch main
git pull                                     # start from an up-to-date main
git switch -c feature/hero-search            # create your branch
# ...work...
git add src/app/heroes/heroes.component.ts
git commit -m "feat(heroes): add search box to the heroes list"
git push -u origin feature/hero-search       # then open the PR in the browser
```

Then in Azure DevOps: **Repos -> Pull requests -> New pull request**, source
`feature/hero-search`, target `main`, and **link the work item** (the pull-request
sidebar has a "Work items" box).

---

## 2. Commit message convention

We use [Conventional Commits](https://www.conventionalcommits.org/). The format:

```
<type>(<optional scope>): <short imperative summary>

Optional body: what changed and, more importantly, WHY.
Wrap at ~72 characters.

Refs: AB#123            <- the Azure Boards work item id, if there is one
```

Example:

```
feat(heroes): add a search box to the heroes list

Users with many heroes could not find one by name. Filters the existing
client-side list; no API change.

Refs: AB#123
```

### Allowed types

| Type | Meaning | Effect on version |
| --- | --- | --- |
| `feat` | new user-visible capability | minor bump |
| `fix` | bug fix | patch bump |
| `docs` | documentation only | none |
| `style` | formatting, no behaviour change | none |
| `refactor` | no behaviour change, no new feature | none |
| `perf` | makes something faster | patch bump |
| `test` | adds or fixes tests | none |
| `build` | build tooling, npm scripts, Docker | none |
| `ci` | pipeline files themselves | none |
| `chore` | housekeeping | none |
| `revert` | undoes a previous commit | patch bump |

A **breaking change** gets `!` after the type (`feat!: ...`) or a `BREAKING CHANGE:`
footer. Say so loudly - that is how a reviewer spots a risky change in a list.

Why bother with a machine-readable prefix? Three concrete payoffs: `git log`
becomes skimmable, `git revert`/`git bisect` are easier to aim, and the history
can generate a release note list (`git log --oneline main ^last-release`) without
anyone writing one by hand.

### Commit size

One commit per logical change. If your message needs the word "and" to describe
it, split it (`git add -p` is the tool for that). Small commits make a bisect
fast and a review pleasant.

---

## 3. Pull request rules

Every change to `main` arrives through a pull request. The pull request:

1. must show a green `PR Validation / Build & Test` check - the branch policy
   does this automatically, you do not watch it manually;
2. must have at least **one reviewer** approve it (a second for pipeline or
   infrastructure changes, by team agreement rather than by tool);
3. must have all review comments resolved;
4. must **link a work item**, so "why does this code exist" has an answer;
5. merges with a **squash merge**, so `main` history is one commit per pull
   request. The pull request title becomes the commit message, so title it in
   the convention above (Azure DevOps copies it for you).

Rebase before merging if `main` moved while you were working:

```bash
git fetch origin
git rebase origin/main            # resolve conflicts on YOUR branch, not on main
git push --force-with-lease
```

`--force-with-lease` refuses the push if someone else committed to your branch
meanwhile - prefer it to plain `--force`.

---

## 4. Where permissions and policies live

Two different things, often confused:

* **Repository permissions** (Repos -> your repo -> Security) answer *"may this
  person push at all?"*. Give the team **Contributors** on the repository; reserve
  **Administrators** for whoever manages service connections. Reviewers get
  **Contributors** too - they need it to push fixes to their own review comments.
* **Branch policies** (Repos -> your repo -> Branches -> `main` -> ... ) answer
  *"what has to be true before a commit lands on `main`?"*. That is where the build
  validation, reviewer count, comment resolution, work-item linking and
  squash-merge rules are set.

Concretely, in the Azure DevOps web UI the settings are:

```
Repos  >  <your repo>  >  Branches  >  main  >  ...  >  Branch policies
```

Set these policies on `main`:

| Policy | Value | Why |
| --- | --- | --- |
| Build validation | `PR Validation` pipeline, required, 5-minute polling interval | code that does not build or pass unit tests cannot merge. This is the enforcement half of "trigger on code changes". |
| Require a specified number of reviewers | 1, and check new commits after approval | no solo merges; a new push invalidates a stale approval |
| Automatically reviewers suggested voters | yes | the assigned reviewer's vote actually blocks |
| Require comment resolution | yes | no "I'll fix that later" slipping through |
| Require linked work items | yes | traceability from code to requirement |
| Limit merge strategy | Squash merge only, rebase disabled | linear `main` history, no merge noise |
| Reset all votes / require re-approval | yes | an approved change that then changes is not the change that was approved |

Two more, worth knowing about but optional here: `Restrict fork pushes`, and
`Path filters` if you later split ownership inside the repository.

> `scripts/create-branch-policies.sh` sets the ones available through the
> `azure-devops` CLI extension. Whatever it cannot set, it prints instead, so you
> finish the job in the browser.

---

## 5. Naming cheat-sheet

If you only remember one line from this file:

```
branch:  feature/<area>-<short-summary>      e.g. feature/hero-search
commit:  <type>(<scope>): <imperative summary, <=72 chars>
pr:      title = the commit message; link the work item; squash-merge
```
