# Edit rules: what happens to each change of shipped code

> 🇧🇷 [Versão em português](rules.pt-BR.md)

Varia changes code by addition: a version users run is never edited, the
change goes into a new version behind a flag. This page lists every kind of
edit of shipped code, what `varia check` says about it, what `varia fix` (the
auto variant) does with it, and what you can choose. The numbers are stable,
so a pull request can say "rule 19".

## Terms

| Term | Meaning |
|---|---|
| **Shipped** | A variant whose status is not `dev`, or that a protected environment pins (`protected_environments` of `varia.yaml`, `prd` by default). Users run it. |
| **Newest** | The shipped variant of a feature with the highest id. |
| **Chain** | Variants that extend other variants: `v1 ← v2 ← v3`. A method v3 does not override runs v2's, or v1's. |
| **Branch variant** | A `dev` variant made in this branch, not at the base. |
| **Base** | Where the branch left `base_branch` of `varia.yaml` (`main`). Edits are what changed since then. |
| **Reach** | The shipped versions that run an edited member: the one edited, plus every version that inherits it or calls it with `super`. |

## Your options

Each case below says which of these fit.

| Option | How |
|---|---|
| **A. Automatic** | `varia fix` moves the edit into a new variant, or into the branch variant. |
| **B. Hotfix** | Keep the edit where it is, as a fix of what users run: a `// varia: hotfix <why>` comment above the edited member, or `--hotfix feature@v1.member` (`feature@v1` for the whole variant). `check` accepts it and shows what it reaches. |
| **C. Manual** | `varia variant feature --from v1`, then make the change in the copy. |
| **D. Undo** | `git restore` the file. |
| **E. Preview** | `--dry-run` on `fix`, `variant`, `fork` and the others shows the plan without writing. |

## Hotfix or new version

An edit of the newest version is a new version: `varia fix` moves it, unless
you mark it as a hotfix.

An edit of an **older** version is different when newer versions run that
code too. With `v1 ← v2`, where v2 does not override `total()`, editing
`total()` in v1 changes v1 and v2. That is one of two things, and only you
know which:

- **a fix for all of them** (hotfix): the edit stays in v1 and reaches v1 and
  v2;
- **a new version of that method**: the edit moves into a new v3 on top of v2,
  and users keep the old `total()` until v3 rolls out.

`varia fix` does not guess. It asks, and you answer in whichever way suits the
moment:

| Where | How you answer |
|---|---|
| In the code | `// varia: hotfix PAY-12 wrong rounding` or `// varia: new` on the line above the member. It works everywhere: terminal, hook, CI, editor. |
| Terminal | `varia fix` asks for each such edit: `[n] new version  [h] hotfix  [s] skip`. |
| Command line | `varia fix --new checkout@v1.total` or `--hotfix checkout@v1.total`. |
| VS Code | **Auto Variant** shows a quick pick for each edit; **Varia: Mark Edit of Shipped Code** writes the comment. |
| AI agents | `varia_fix` returns the edit in `questions`; the agent asks you and calls again with `new` or `hotfix`. |

A `// varia: new` comment is consumed: it does not move into the new variant.
A `// varia: hotfix` comment stays, as the record of the fix in the code and
in `git blame`. A comment counts only in the change that adds it: the next
edit of the same member is a new question.

### What `super` changes

A method that calls `super` runs code of the version below it. Moving it
changes what `super` means, so `varia fix` checks every `super.x` call of an
edit before moving it:

- **The newest overrides the member and calls `super.member()`** (v2 has
  `int total() => super.total() + 1;` and you edit v1's `total()`): the edit
  runs inside v2 too, but a new variant cannot change only the part v2
  inherits. Options: make the change in v2 (`varia fix` then moves it, rule
  18), or B.
- **The edit calls `super` of something the new variant would resolve to other
  code** (you edit v2's `total()`, which calls `super.total()`, so on top of v2
  that call would reach v2's old `total()`): when v2 is the newest, the new
  variant becomes a copy of v2's file (its `super` stays v1). Otherwise
  `varia fix` stops: C.

## The moments

`varia fix` runs at three moments; `varia check` is the gate.

| Moment | Command | Compares with | What it does |
|---|---|---|---|
| **While you work** | `varia fix` | the base | Moves edits, asks on the terminal, never stages. Run it as often as you like. |
| **Commit** | `varia fix --commit` (the hook of `varia init --hooks`) | the base | Only staged files. Stages what it moved and stops the commit so you review it; commit again and it passes. A staged file with changes not staged is refused. |
| **Pull request** | `varia fix --pr` | the latest `origin/<base_branch>` (fetched) | Renumbers variants whose id another branch merged first (rule 33), then moves edits. |
| **CI** | `varia check` (`--pr` fetches first) | the base | Fails on any rule below that says "fails". Writes nothing. |

The order of commands while working is in the guide:
[Command order while you work](../README.md#command-order-while-you-work).

## The cases

### What counts as an edit

| # | Change in a shipped variant | Result | Options |
|---|---|---|---|
| 1 | Formatting or comments only (`dart format`, a doc comment) | Not an edit. | |
| 2 | `owner`, `ticket`, `created`, `expires` in `@Variant` | Allowed. | |
| 3 | `status` forward: `dev` → `rollout` → `live` → `deprecated` | Allowed. Back to `dev` fails: release builds would drop it. | |
| 4 | The `id` or the `flag` | Fails: pins and remote config depend on them. | Create another variant (A, C). |
| 5 | The file moved or renamed, the class the same | Allowed. Imports elsewhere that follow the move are not edits. Moved and changed fails. | |
| 6 | The variant deleted | Only when deprecated, not the default, not pinned and not imported (`varia cleanup` says when). Otherwise fails. | |
| 7 | Generated files (`varia.g.dart`, the manifest) | Ignored. | |

### Where the edit is

| # | Edited | Result | Options |
|---|---|---|---|
| 8 | The branch variant | Free. | |
| 9 | A `dev` variant already at the base (another pull request, not shipped) | Free. | |
| 10 | The contract (`@Feature`) | A new member with a body: allowed. A new abstract member, a changed or removed member, or a new class declaration: fails, since every shipped variant implements it. | Give the member a body; B with `--hotfix feature@contract`. |
| 11 | Another file in the variant's `vN/` folder | Protected like the class. `varia fix` copies the file into the new variant (as `varia fork`). | A, B, C, D |
| 12 | Shared code outside variants (services, models) | Free, unless it matches `protected_paths`; then fails, and `varia fix` explains instead of moving it. | New code in a new file; B with `--hotfix path:<file>`; D |
| 13 | A `deprecated` variant | Fails. It gets no new version. | B, D |

### What kind of change (versions without a chain)

| # | Change | Result |
|---|---|---|
| 14 | The body of a public method, getter or setter | The new variant extends the edited one and overrides just that member. |
| 15 | A new method | Added to the new variant the same way. |
| 16 | A method removed | Inheritance cannot remove: the new variant is a copy of the file without it. |
| 17 | A field, the constructor, a private or static member, or code outside the class | The new variant is a copy of the whole file with the change. |

### Which version was edited

| # | Edited | Result | Options |
|---|---|---|---|
| 18 | The newest | A new variant from it (rules 14 to 17). | A, B, C, D |
| 19 | An older version, and the newest inherits the member | `varia fix` asks: hotfix or new version. New: the new variant extends the **newest** and overrides the member. | A with `new`, B, D |
| 20 | An older version, but the newest overrides the member on its own | The edit never reaches the newest: likely a fix of the older one. `varia fix` asks, and only hotfix fits. | B, C, D |
| 21 | An older version without a chain (the newest is a full copy) | Same as 20. When the newest has the same code for that member, `new` makes the change on top of the newest. | B, A with `new` when the code is the same, C, D |
| 22 | A version in the middle of the chain | Rules 19 and 20. | |
| 23 | A change beyond methods (rule 17) in a version others extend | Stops: a copy would lose what the versions above it change. | Make the change in the newest; `varia flatten` first; B |
| 24 | There is a `dev` v4 from another pull request, and you edit v3 | The new variant comes from the newest shipped (v3) and takes the next free id (v5). | |
| 25 | The default is not the newest (v2 live default, v3 in rollout), and you edit v2 | Rules 19 and 20, on top of the newest shipped (v3). | |

### Several commits in one branch

| # | Situation | Result |
|---|---|---|
| 26 | The first commit that edits shipped code | Creates the branch variant and turns its flag on in the dev environment. |
| 27 | Later commits that edit shipped code again | Go into the same branch variant, never a new one. |
| 28 | The branch has two `dev` variants of the feature (v4, v5) | The edits go to the newest of them (v5). |
| 29 | The branch variant already changed that member, and you edit it again in the shipped one | Stops: edit it in the branch variant. |

### Several edits in one pull request

| # | Situation | Result |
|---|---|---|
| 30 | Different members edited in different versions of one feature | All in one new variant, each member by rules 18 to 21. |
| 31 | The same member edited in two versions | Stops: keep the edit in one of them. |
| 32 | Several features | One new variant per feature. What can move moves; the rest is listed, and the command fails. |

### Team and merge

| # | Situation | Result |
|---|---|---|
| 33 | Two pull requests make v4 of the same feature | `check` compares new variants with the tip of `base_branch` and fails on the second; `varia fix --pr` renumbers it to the next free id (`varia rename`). |
| 34 | A chain of 3 or more variants | `check` suggests `varia flatten`. |

### How the new variant is made

| # | Rule |
|---|---|
| 35 | It follows the layout of the variant it extends: its own `vN/` folder, or a file beside it. |
| 36 | Its id is the next after every id at the base, in the branch, on `base_branch` now, and every id deleted from the feature's folder (git history). An id, and its flag, is never reused. |
| 37 | `created` is today, the ticket comes from the branch name, the owner from the edited variant. Its flag is turned on in the dev environment. |
| 38 | In the commit moment it stages the result and stops the commit for review. |
