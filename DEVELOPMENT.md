# Scarab — Development Methodology

## How to Build Scarab the Right Way

This document captures evidence-based guidance on building a complex Flutter application using agentic AI coding, synthesized from research on TDD, spec-driven development, the Anthropic C compiler project, and Flutter-specific best practices.

---

## 1. TDD + Agentic Coding = The Sweet Spot

The consensus across every source is clear: **TDD is the strongest form of prompt engineering for AI-assisted development.**

- **Tests are specs** — a test like `'should show 3 patient lists after login'` is more precise than any natural language prompt. The more precise the instruction, the better the AI output.
- **Small steps prevent context pollution** — LLMs degrade when working from broken code. TDD's red-green cycle keeps the codebase green at all times, so the agent never compounds errors.
- **Automatic verification** — the tedious part (write test → run → fail → write code → run → pass) is exactly what agents are fast at. The human designs behavior; the agent implements it.
- **Regression protection for free** — as the project grows, the test suite becomes a safety net that prevents agents from breaking existing features.

From Codemanship: *"The key to being effective with AI coding assistants is being effective without them."* TDD isn't a workaround — it's a methodology that happens to align perfectly with how LLMs work under real constraints.

### The Red-Green-Refactor Cycle with AI Agents

1. **Red**: Write a failing test that specifies desired behavior with concrete examples
2. **Green**: Generate minimal code to make the failing test pass
3. **Run tests**: Verify no breakage
4. **Review the diff**: Small, manageable scope
5. **Refactor one issue** (if needed)
6. **Test again**
7. **Commit on green, revert on red**
8. **Repeat**

### Key Principles

- Begin with high-value behaviors, not edge cases
- Use descriptive test names — clarity improves AI output quality
- Keep test scopes tight: one behavior per prompt
- Request AI refactoring while maintaining passing tests
- Implement pre-commit hooks to validate tests before merging
- Tests must run extremely fast — continuous micro-testing requires rapid execution
- Keep modules focused: single responsibility principle is critical; models struggle with 1,000-line classes with 25 dependencies

---

## 2. Lessons from the C Compiler (16 Claude Agents)

The Anthropic C compiler project produced 100K lines of Rust in ~2 weeks for $20K. Key takeaways:

### Test harness first, always
The single most important investment was building comprehensive test suites *before* development. "Claude will solve whatever problem you define. If verification is flawed, it solves the wrong problem."

### Design feedback for the agent, not for you
- Minimal console output, detailed log files, pre-computed summaries
- Error messages on single lines that agents can grep
- Print minimal info to console; log details to files the agent can search
- Include `--fast` options that sample a subset of test cases deterministically

### Decompose into parallel-friendly tasks
- Independent modules can be built concurrently
- When tasks become monolithic, use "oracles" (reference implementations) to isolate failures
- Early phases (many independent failing tests) = trivially parallelizable
- Late phases (monolithic tasks) = agents collide; need decomposition strategy

### Specialize agents by role
- One agent on code quality
- One on tests
- One on documentation
- One on design critique
- Prevents redundant work

### Fresh context per task
Each task starts clean. Good documentation (CLAUDE.md, PLAN.md, specs) lets agents self-orient without accumulated context drift.

### Tests passing ≠ done
Human review remains essential. "The thought of programmers deploying software they've never personally verified is a real concern."

### Sustainability Loop
while true:
  take lock on a task
  work on the task
  merge upstream changes
  push results
  release lock
  spawn fresh agent

---

## 3. Spec-Driven Development (SDD)

Specs are the new prompts. SDD is "a development paradigm that uses well-crafted software requirement specifications as prompts, aided by AI coding agents, to generate executable code."

### Document Structure

- **SPEC.md** — High-level vision, features, constraints, architecture decisions, Given/When/Then scenarios
- **PLAN.md** — Living task breakdown, updated as work progresses
- **CLAUDE.md** — Project context, conventions, boundaries (always/never/ask-first)
- **Feature specs** — Per-feature markdown files when features get complex

### Writing Effective Specs

Six core areas every spec should cover:
1. **Commands** — Full executable commands with flags (`flutter test`, `dart analyze`)
2. **Testing** — Framework details, test locations, coverage expectations
3. **Project Structure** — Source code, test, and documentation directories
4. **Code Style** — One real code example beats three paragraphs of description
5. **Git Workflow** — Branch naming, commit formats, PR requirements
6. **Boundaries** — Hard stops ("never commit secrets"), warnings ("ask first"), safe actions ("always do")

### Key Principles

- **Break one large task into small, measurable components** — performance degrades significantly when too many requirements compete for attention
- **Use domain-oriented ubiquitous language** rather than technology-specific jargon
- **Use Given/When/Then scenario format** from BDD
- **Achieve clarity and determinism** to reduce hallucinations
- **Define explicit behavior**: input/output mappings, preconditions, postconditions, invariants
- **Minimize vagueness** — "most agent failures happen because specs are too vague"
- **Treat specs as living artifacts** — version-controlled alongside code

### Three-Tier Boundary System

- **Always do** — Actions the agent takes without asking (run tests before commits)
- **Ask first** — High-impact changes requiring human approval (database schema modifications)
- **Never do** — Hard stops (commit secrets, edit vendor directories)

### The Curse of Instructions

Performance degrades significantly when too many requirements compete for attention. Solutions:
- Divide large specs into components (Backend Spec, Frontend Spec, etc.)
- Focus the AI on one sub-problem at a time
- Run parallel agents for non-overlapping work
- Refresh context for each major task

---

## 4. Flutter-Specific Guidance (Code with Andrea)

### Pre-Development Setup

1. **Write detailed requirements FIRST** — functional + non-functional, in markdown
2. **Run `/init` to generate CLAUDE.md** — persistent project context across sessions
3. **Create a master plan document (PLAN.md)** — reference it in CLAUDE.md

### Structured Planning & Execution

1. **Use Plan Mode for complex tasks** — break down requirements into actionable steps
2. **Execute step-by-step** — complete one task, review the code thoroughly, commit changes, then proceed
3. **Maintain a working state** — enables easy rollbacks

### Effective Prompting

- **Use `@` references** — point to specific files rather than relying on the agent to guess
- **Provide visual guidance** — include screenshots of desired UI designs
- **Be ruthlessly critical** — "Generating code is cheap; maintaining bad code is expensive"
- If output is overly complex or doesn't match your patterns, discard and provide more specific guidance

### Context & Token Management

- **Use `/compact` for long sessions** — shrinks chat history while retaining key information
- **Use the most powerful available model** — Opus significantly better than Sonnet for planning and complex problem-solving

### Testing & Verification

- **Generate tests alongside code** — the agent can run tests, identify failures, and help debug
- **Test at each step** — ensure the app remains functional after completing each task

### Custom Commands

Add files to `.claude/commands` for repetitive tasks (e.g., update-plan-commit that updates PLAN.md, stages changes, and creates commit messages automatically).

### Production Readiness

- **Balance AI-generated & proven code** — reuse battle-tested boilerplate for standard infrastructure
- **Hybrid tool strategy** — Claude Code for planning/complex features/generation; IDE for quick inline edits

---

## 5. The Recommended Process for Scarab

### Phase 0: Specification
- Write SPEC.md (vision, architecture, constraints)
- Write feature specs (per-feature, Given/When/Then)
- Update CLAUDE.md with project conventions
- Create PLAN.md with ordered task breakdown

### Phase 1: Per-Feature TDD Loop
- Pick next feature from PLAN.md
- Write failing tests (red)
- Implement code to pass tests (green)
- Review diff, refactor if needed
- Commit on green
- Update PLAN.md
- Repeat

### Phase 2: Integration & Review
- Run full test suite
- Human review of generated code
- Fix any architectural issues
- Commit

### The Critical Insight

**The spec and test suite are the product.** The code is a byproduct that can be regenerated. If the specs are clear and the tests are comprehensive, any agent can produce correct implementation. If they're vague, no amount of agent capability will save you.

---

## References

### TDD + Agentic Coding
- [TDD Workflow — Agentic Coding Handbook](https://tweag.github.io/agentic-coding-handbook/WORKFLOW_TDD/)
- [Why TDD Works with AI Programming — Codemanship](https://codemanship.wordpress.com/2026/01/09/why-does-test-driven-development-work-so-well-in-ai-assisted-programming/)
- [Red/Green TDD — Simon Willison](https://simonwillison.net/guides/agentic-engineering-patterns/red-green-tdd/)
- [AI Agents Meet TDD — Latent Space](https://www.latent.space/p/anita-tdd)
- [Claude Code and TDD — The New Stack](https://thenewstack.io/claude-code-and-the-art-of-test-driven-development/)

### Spec-Driven Development
- [How to Write a Good Spec for AI Agents — Addy Osmani](https://addyosmani.com/blog/good-spec/)
- [Spec-Driven Development — Thoughtworks](https://www.thoughtworks.com/en-us/insights/blog/agile-engineering-practices/spec-driven-development-unpacking-2025-new-engineering-practices)
- [Addy Osmani's LLM Coding Workflow](https://medium.com/@addyosmani/my-llm-coding-workflow-going-into-2026-52fe1681325e)

### Complex AI Agent Projects
- [Building a C Compiler with Parallel Claudes — Anthropic](https://www.anthropic.com/engineering/building-c-compiler)
- [16 Claude Agents Built a C Compiler — InfoQ](https://www.infoq.com/news/2026/02/claude-built-c-compiler/)

### Flutter + AI
- [Build Flutter Apps Faster with Claude Code — Code with Andrea](https://codewithandrea.com/videos/build-flutter-apps-faster-claude-code-opus4/)

### EHR Design (Evidence-Based)
1. Dino MJ, et al. Understanding Healthcare Providers' EHR Interface Preferences via Conjoint Analysis. Int J Med Inform. 2023;174:105060.
2. Murphy DR, et al. An Exploration of Barriers, Facilitators, and Suggestions for Improving EHR Inbox-Related Usability. JAMA Netw Open. 2019;2(10):e1912638.
3. Hodge CM, Narus SP. Electronic Problem Lists: A Thematic Analysis. JAMIA. 2018;25(5):603-613.
4. Klappe ES, et al. Correctly Structured Problem Lists Lead to Better Clinical Decision-Making. Int J Med Inform. 2023;180:105264.
5. Pollack AH, Pratt W. Association of Health Record Visualizations With Physicians' Cognitive Load. JAMA Netw Open. 2020;3(1):e1919301.
6. Hanauer DA, et al. Semantically-Based Query Recommendation for EHR Search Engine. J Biomed Inform. 2017;67:1-10.
7. Ruppel H, et al. Assessment of EHR Search Patterns in a Large Integrated Health Care System. JAMA Netw Open. 2020;3(3):e200512.
8. Kenny A, et al. Mobile Health Electronic Data Capture in Fully-Disconnected Settings. BMC Med Inform Decis Mak. 2020;20(1):39.
9. Were MC, et al. mUzima Mobile EHR System: Development and Implementation at Scale. J Med Internet Res. 2021;23(12):e26381.
10. O'Donnell HC, Suresh S. Electronic Documentation in Pediatrics. Pediatrics. 2020;146(1).
11. Kuhn T, et al. Clinical Documentation in the 21st Century. Ann Intern Med. 2015;162(4):301-3.
12. Millard PS, et al. Open-Source Point-of-Care EMR for Resource-Limited Settings. BMJ Open. 2012;2(4):e000690.
