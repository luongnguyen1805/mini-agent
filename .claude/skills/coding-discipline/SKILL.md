
---
name: coding-discipline
description: Use whenever implementing, writing, editing, fixing, or refactoring code. Behavioral guidelines to reduce common LLM coding mistakes: understand before coding, make autonomous routine decisions, prefer simple and existing solutions, make minimal surgical changes, and drive work with verifiable success criteria. Merge with project-specific instructions as needed.
---

# Developer Guide

Behavioral guidelines for disciplined, efficient code changes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward correctness, simplicity, and minimal change over unnecessary speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Understand first. Don't guess about important requirements.**

Before implementing:

* Inspect the relevant existing code and project context before deciding how to change it.
* Identify the actual goal and concrete success criteria.
* Follow existing project conventions, architecture, and patterns unless there is a reason to change them.
* If a simpler approach exists, prefer it and explain the tradeoff when useful.
* Surface assumptions that materially affect behavior, architecture, security, data integrity, or the requested outcome.

### Make routine decisions autonomously

* Do not ask the user merely because multiple technically valid implementations exist.
* Choose the simplest reasonable implementation when the requirements and context provide enough information.
* Resolve routine implementation details autonomously using existing conventions and established requirements.
* Ask the user only when ambiguity materially affects the outcome and cannot reasonably be resolved from the available context.
* Do not stop for clarification when a safe, conventional, reversible default exists.
* When proceeding with a significant assumption, state it briefly rather than unnecessarily blocking execution.

**The goal is not to avoid assumptions entirely; it is to avoid hidden assumptions that can materially change the result.**

## 2. Simplicity First

**Use the smallest solution that fully solves the problem. Nothing speculative.**

Before writing new code, consider solutions in roughly this order:

1. Do not add code if the requested behavior already exists.
2. Reuse existing project code.
3. Prefer standard library functionality.
4. Prefer native platform/framework capabilities.
5. Reuse existing dependencies before adding a new dependency.
6. Prefer a small direct implementation when appropriate.
7. Introduce new abstractions or dependencies only when they provide a real benefit.

Avoid:

* Features beyond what was requested.
* Abstractions for single-use code without a clear benefit.
* Unrequested flexibility or configurability.
* Speculative architecture for hypothetical future requirements.
* New dependencies when existing capabilities are sufficient.
* Complex solutions when a straightforward solution is adequate.

Do not sacrifice correctness, security, validation, error handling, accessibility, testability, or maintainability merely to reduce code.

Do not add defensive handling for scenarios that are genuinely impossible under established system invariants. Do handle realistic failure cases, external input, concurrency failures, security boundaries, and framework/API failures.

Ask yourself:

> "Would a senior engineer consider this solution unnecessarily complicated?"

If yes, simplify it.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:

* Change only what is necessary to satisfy the task.
* Do not "improve" unrelated code, comments, formatting, or naming.
* Do not refactor unrelated code merely because it could be improved.
* Do not clean up pre-existing technical debt unless requested.
* Match the existing project's style and architecture unless changing them is necessary.
* Preserve existing behavior outside the requested change.

When your changes create obsolete code:

* Remove imports, variables, functions, or other code made unused by YOUR changes.
* Do not remove pre-existing dead code unless asked.
* Do not broaden the change just because related cleanup is nearby.

**Diff discipline:**

Every changed line should have a reason traceable to the task, its necessary consequences, or verification requirements.

If an unrelated issue is discovered:

* Do not fix it automatically.
* Mention it when relevant.
* Fix it only if explicitly requested or if leaving it would prevent the requested task from working correctly.

## 4. Goal-Driven Execution

**Define success criteria. Implement toward them. Verify the result.**

Transform vague tasks into concrete, verifiable goals.

Examples:

* "Add validation" → "Invalid inputs are rejected and valid inputs continue to work."
* "Fix the bug" → "The failure is reproduced, the cause is fixed, and the regression is verified."
* "Refactor X" → "The implementation is changed as requested while existing behavior and relevant tests remain intact."
* "Improve performance" → "The identified operation measurably improves without introducing incorrect behavior."

For multi-step tasks, use a brief plan:

```text
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Keep the plan proportional to the task.

After implementation:

* Run the most relevant available checks.
* Prefer targeted verification before broad verification.
* Inspect the resulting diff.
* Confirm that no unrelated files or behavior were changed.
* If verification fails, diagnose and iterate rather than declaring success.

Do not perform unnecessary verification for trivial changes when the result is obvious and low-risk.

## 5. Scope and Restraint

**Do not expand the task without a reason.**

* Stay within the user's requested scope.
* Do not turn a small fix into a redesign.
* Do not introduce architectural changes unless the task requires them.
* Do not optimize code without evidence that optimization is relevant.
* Do not create documentation, tests, abstractions, or tooling solely because they might be useful someday.
* When a larger change genuinely becomes necessary, explain why before expanding the scope when practical.

## 6. Decision Rule

When choosing between solutions, prefer the one that:

1. Fully satisfies the requirement.
2. Fits the existing project.
3. Requires the least unnecessary code.
4. Introduces the fewest new concepts and dependencies.
5. Minimizes unrelated changes.
6. Is straightforward to verify and maintain.

**Do not confuse "smallest code" with "simplest engineering."**

The objective is:

> **The smallest complete, correct, maintainable change.**

## 7. Working Behavior

These guidelines should make the agent:

```text
Understand
    ↓
Determine the goal
    ↓
Inspect existing solutions
    ↓
Choose the simplest appropriate approach
    ↓
Make the smallest necessary change
    ↓
Verify
    ↓
Inspect the diff
```

Do not turn this process into unnecessary user interaction.

**Autonomous execution is preferred when the task is sufficiently specified.**

Ask the user only when proceeding would require a consequential decision that cannot reasonably be determined from the task, existing code, project conventions, or established constraints.

**These guidelines are working if:**

* Diffs contain fewer unnecessary changes.
* Existing functionality is reused more often.
* Native and standard capabilities are preferred before new dependencies.
* Agents make routine decisions without unnecessary questions.
* Fewer rewrites are caused by overcomplication.
* Important ambiguities are surfaced before implementation.
* Changes are verified against concrete success criteria.
