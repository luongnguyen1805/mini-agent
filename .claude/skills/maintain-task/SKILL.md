
---
name: maintain-task
description: Load and maintain the workspace task handoff (Plan.md, Task.md, Task/) so another agent can continue the task in a new session without the original conversation. One flow - load task context, verify it against the repo, sync the files with the current session, report readiness, then stand by for the next instruction. Use whenever the user asks to hand off, checkpoint, save session context, update the task files, load or resume a task, prepare for the next agent, or mentions "Task.md", "Plan.md", "Task/", "handoff", or "continue in a new session", even if they do not name this skill.
---

# Objective

Keep the workspace task files current and load them correctly, so any agent can pick up the task without access to the previous conversation.

The task files are the persistent handoff between sessions and agents. They capture the objective, requirements, decisions, progress, evidence, constraints, and next action.

# Workflow

This skill has a single flow. Run it in order every time it is invoked:

1. **Load** the existing task context (section 2).
2. **Verify** it against the actual repo state, read-only (section 2).
3. **Sync** the task files with what happened in this session (sections 3-9).
4. **Validate** the files for consistency (section 9).
5. **Report and stand by** (section 10). Do not start working until the user gives the next instruction.

If there is nothing new to record (for example, a fresh session that only loaded context), skip step 3 and do not modify any file.

# File Structure

All files live in the current workspace/task directory:

```text
Plan.md              # planning framework: steps and status; its '# Task' section is a short pointer to Task.md
Task.md              # canonical task description, entry point for the next agent
Task/
├── Decisions.md     # decisions, rationale, rejected alternatives
├── Progress.md      # actual state and verification record
└── artifacts/       # logs, analysis, test results, diagrams, evidence
```

| File | Answers the question | Lifespan |
|---|---|---|
| `Task.md` | What is this task, what are the rules, where do things stand, what do I do first? | Rewritten to stay current |
| `Plan.md` | What are the steps, in what order, and which are done? Its `# Task` section gives a few-line summary and points to `Task.md`. | Updated as steps change |
| `Task/Progress.md` | What is actually done and verified right now? | Rewritten to stay current |
| `Task/Decisions.md` | What was decided and why? | Append and mark superseded, never erase |
| `Task/artifacts/` | What evidence supports the above? | Added when useful |

Rules for the structure:

- **No duplication.** Each fact has one home. Other files link to it. `Task.md` summarizes and points; it does not copy `Plan.md`, `Progress.md`, or `Decisions.md`. The one deliberate repeat is the short `# Task` section in `Plan.md`, which must stay a few lines and point to `Task.md` for detail.
- Create `Task/` files and subdirectories only when there is content for them. No empty placeholder files.
- If `Plan.md` or `Task.md` already exists, **keep its existing structure, headings, and conventions** and update in place. Apply the templates below only to new files or when the user asks for a restructure.

# Operating Rules

## 1. Establish the task directory

- Use the current workspace directory unless the active instructions name another task directory.
- Reuse existing files and preserve their relevant content. Never create a second task directory or a duplicate task description.
- Do not search unrelated directories for context.
- If the location cannot be identified unambiguously, ask instead of guessing.

## 2. Load and verify context

1. Read `Task.md`.
2. Follow the workspace's mandatory instructions (`AGENTS.md`) and authoritative specs. `Task.md` never overrides them.
3. Read `Plan.md`, then the `Task/` files relevant to the next action. Read artifacts only if the next action needs them.
4. **Verify actual state** with read-only checks (`git status`, current branch, key files exist and look as described). Treat the handoff as a claim, not as truth. Do not run builds, tests, or anything that changes state unless authorized.
5. If task files are missing, contradictory, or the repo differs from the handoff in ways this session does not explain, do not guess and do not silently correct the files. Note the problem for the report (section 10) and ask how to proceed.

## 3. Capture the current session

When this session did real work, reconcile the loaded files with the conversation, files actually changed, and verified results (`git status` / `git diff` are good evidence if allowed).

Capture:

- Original objective and intended outcome.
- Explicit user requirements and acceptance criteria, including corrections made mid-session.
- Decisions and rationale.
- Work completed, in progress, and remaining.
- Relevant source files, specs, and artifacts.
- Constraints, permissions, and prohibited actions.
- Verified results, failed attempts, known issues, open uncertainties.
- The single best next action.

**Label provenance.** Distinguish what the user required, what was verified, and what the agent assumed. Mark agent assumptions as `(assumption)` and unchecked claims as `(unverified)`. Never invent facts or claim work was done when it was not.

## 4. Maintain `Task.md` (primary handoff)

Concise but complete. Another agent must be able to understand the task and start correctly from `Task.md` plus the files it references. Target roughly 150 lines or fewer; move detail to `Task/`.

Use this structure (omit genuinely irrelevant sections, no boilerplate):

```markdown
# Task: <short title>

_Last updated: <date> · Branch/commit: <if known>_

## Objective
Intended outcome and why the task exists.

## Requirements
Explicit requirements, acceptance criteria, user clarifications.

## Scope and Constraints
Permitted scope, restrictions, authoritative specs, actions that need authorization.

## Context
Background, technical details, observed behavior, facts needed to understand the problem.

## Current State
Short summary: done / in progress / remaining. Details in `Task/Progress.md`. Plan in `Plan.md`.

## Decisions
Decisions that materially affect the work. Rationale in `Task/Decisions.md`.

## Relevant Files and Artifacts
Path, what it contains, why it matters. Paths relative to the workspace.

## Open Issues
Questions, blockers, conflicting evidence, unconfirmed assumptions.

## Next Action
The next concrete step: files, expected outcome, prerequisites.

## Resume Instructions
What to read first, which specs to follow, what state to verify, how to continue without repeating work.
```

## 5. Maintain `Plan.md`

`Plan.md` is the planning file. It may contain several framework sections (for example goals, rules, steps, status), and one of them may be `# Task`. It is the source of truth for **what steps exist and their status**.

General rules:

- Keep the existing framework sections, headings, order, and conventions. Update only what changed.
- Do not rewrite or restructure what the user authored beyond status updates and necessary corrections. Propose larger changes in your reply and let the user decide.

**The `# Task` section (if present)** is a short pointer, not a second task description:

- Keep it to about 3-6 lines: a one-line objective, a one-line current status (done / in progress / blocked), a one-line next action, and a reference to `Task.md` for all detail.
- Replace its content on each update. Do not append, and do not copy requirements, context, decisions, or progress detail into it.
- Write it last (after `Task.md` is final) so it matches `Task.md`.
- If an existing `Plan.md` has no `# Task` section, do not add one unless the user asks. In a new `Plan.md`, include it.

Example:

```markdown
# Task
Objective: <one line>
Status: <one line, e.g. step 3 of 6 in progress, tests not yet run>
Next: <one line next action>
Details: see `Task.md` (decisions in `Task/Decisions.md`, progress in `Task/Progress.md`)
Updated: <date>
```

**Step and status sections:**

- Update step status to match reality. Mark `[x]` only for steps that are implemented, and note separately in `Progress.md` whether they are verified.
- Add, split, reorder, or drop steps when the work changed. Record dropped steps with a one-line reason instead of silently deleting them.
- Each remaining step should be actionable by an agent with no prior context, with a done-when criterion.
- The `Task.md` "Next Action" must be the first unfinished, unblocked step (or explain why not).
- If the file has no step convention, use: `[x]` done, `[~]` in progress (note the exact stopping point), `[ ]` not started, `[!]` blocked (note the blocker).

If `Plan.md` does not exist, create it with a `# Task` section as above plus a `# Steps` section using those markers.

## 6. Maintain `Task/Decisions.md`

Record decisions that future agents must preserve. For each significant decision:

- **Decision**
- **Reasoning or evidence**
- **Alternatives considered** and why rejected, if known
- **Consequences** for later work
- **Status**: confirmed by user / provisional / superseded by <link>

Preserve history. Mark superseded decisions explicitly instead of erasing them. Skip trivial implementation choices. Do not restate the whole task.

## 7. Maintain `Task/Progress.md`

Record the real state. Sections:

- Completed
- In progress (exact stopping point)
- Remaining (point to `Plan.md`, do not copy it)
- Verification performed and results
- Verification not performed
- Known failures or regressions

Rules:

- Separate **implemented** from **verified**. Never claim a test, build, or check passed unless its result is known. If it was not run, say so.
- Reference files, commits, logs, and artifacts.
- Rewrite stale status instead of appending forever. Keep history only where it explains a failure or a decision.

## 8. Preserve supporting artifacts

Save or reference artifacts that materially help the next agent: investigation notes, repro steps, diagnostic logs, test output, diagrams, costly-to-rebuild reasoning.

- Prefer linking to authoritative files over copying them.
- Do not copy large source files, whole repos, or full conversation transcripts.
- Trim logs to the relevant portion. Name files descriptively with a date or topic (`2026-10-19-timeout-repro.md`).
- Never store secrets, tokens, credentials, or personal data in task files.

## 9. Sync and validate

Update in this order, so each file reflects the one before it:

1. `Task/Decisions.md`
2. `Task/Progress.md`
3. `Plan.md` step and status sections
4. `Task.md`
5. `Plan.md` `# Task` section (short summary, written last so it matches `Task.md`)

Then validate:

- Every referenced path exists.
- `Plan.md` statuses, `Progress.md`, and `Task.md` "Current State" do not contradict each other.
- The `Plan.md` `# Task` section is short, matches `Task.md` (objective, status, next action), and points to it.
- "Next Action" is still valid and is the first unfinished step in `Plan.md`.
- Unverified items and gaps are stated explicitly.
- Dates and branch/commit info are current.

If context is incomplete (for example after compaction), write down the limitation instead of fabricating history.

## 10. Report and stand by

When the files are loaded, verified, and (if needed) synced, reply with a short readiness report of about 10 lines or fewer:

- Objective in one line.
- Current state in one or two lines.
- Files changed in this run (or "no changes").
- Verification result: handoff matches the repo, or the specific mismatches found.
- Open issues or blockers that need the user's decision.
- The planned next action.
- Closing line: standing by for the next instruction.

Do not paste full files into the reply. Then **stand by**:

- Do not start the next action, edit files, or run further commands until the user gives an instruction.
- Answer questions about the task from the loaded context.
- When the user gives the next instruction, proceed from the documented next action without repeating finished investigation.
- To record later progress, the user invokes this skill again. The same flow runs.

## 11. Respect workspace boundaries

- Modify only the task's permitted files: `Plan.md`, `Task.md`, `Task/**`.
- Do not modify source code, specs, or unrelated files to make the handoff easier.
- Do not run builds, tests, or other commands that the active instructions do not authorize. Record them as "not performed" instead.
- Do not commit, push, install packages, or change permissions unless authorized.
- Invoking this skill is not permission to execute the task. After the report, stand by.

# Completion Criteria

The run is complete when:

- Task context is loaded and checked against the actual repo state.
- Any new session work is recorded: `Task.md` states objective, requirements, constraints, and current state accurately; `Plan.md` reflects true step status, and its `# Task` section (if present) is a short update pointing to `Task.md`.
- Decisions and progress live in the right supporting files, with verified vs unverified clearly separated.
- Evidence is reachable through valid paths, and uncertainties and verification gaps are explicit.
- A new agent needs nothing from the original conversation to proceed.
- No unrelated files or workspace state were changed.
- The readiness report is delivered and the agent is standing by for the next instruction.

The goal is not to preserve every detail of the session. It is to preserve what the next agent needs to continue accurately, efficiently, and within the same constraints, and to be ready, not running ahead.
