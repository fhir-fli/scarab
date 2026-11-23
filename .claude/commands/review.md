# Code Review

You are reviewing code as a fresh pair of eyes — a staff engineer who did NOT write this code.

## Process

1. Run `dart analyze` and `flutter test` to confirm the build is clean
2. Read CLAUDE.md for project conventions
3. Read PLAN.md to understand what step was just completed
4. Review all uncommitted changes (`git diff` and `git diff --cached`)
5. If no uncommitted changes, review the most recent commit (`git show HEAD`)

## Review Checklist

For each changed file, check:

- [ ] **Correctness**: Does it do what the decided design and Grey's signed requirements say? Are edge cases handled?
- [ ] **FHIR patterns**: Correct use of `valueString`, enum constructors, null-safe `entry ?? []`, etc. (see CLAUDE.md)
- [ ] **Riverpod patterns**: No `StateProvider`, proper `Notifier` subclasses, `@protected state` not leaked
- [ ] **Test coverage**: Every new behavior has a test. Tests are descriptive and test one thing.
- [ ] **No over-engineering**: No unnecessary abstractions, no features beyond what was specified
- [ ] **No regressions**: Existing tests still pass, no removed functionality without reason

## Output

Provide a structured review:
1. **Summary**: One sentence on what changed
2. **Issues**: Numbered list of problems (if any), with file:line references
3. **Suggestions**: Optional improvements (clearly marked as non-blocking)
4. **Verdict**: LGTM / Needs changes
