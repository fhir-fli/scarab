# Phase Gate Check

Verify the current step is complete before moving to the next.

## Process

1. Read PLAN.md to identify the current step
2. Run `flutter test` — all tests must pass
3. Run `dart analyze` — must be 0 warnings
4. Check that every checkbox in the current step is marked `[x]`
5. Check for any deferred items — are they explicitly documented?
6. Verify test count matches what PLAN.md claims

## Gate Criteria

- [ ] All tests pass
- [ ] Zero analysis warnings
- [ ] All step tasks checked off in PLAN.md
- [ ] Deferred work is explicitly listed with rationale
- [ ] No TODO/FIXME comments in new code without a corresponding deferred note

## Output

If the gate passes:
- Report test count and confirm the step is complete
- Show what the next step is (from PLAN.md)
- Remind the user: "Start the next step in a fresh session (`/clear` first)"

If the gate fails:
- List exactly what needs to be fixed before proceeding
