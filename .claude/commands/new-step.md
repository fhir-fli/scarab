# Start New Step

Begin a new implementation step with proper context loading.

## Process

1. Read PLAN.md to identify the next incomplete step
2. Read the decided design: the Tinkering prototype, its DESIGN-LOG entry, and Grey's signed requirements (REBUILD-PLAN.md gates G1-G3)
3. Read CLAUDE.md for conventions and patterns
4. Run `flutter test` to confirm baseline is green
5. Present:
   - **Step name and number**
   - **What needs to be built** (from PLAN.md tasks)
   - **The decision it rests on** (prototype, log entry, Grey's words)
   - **Files likely to be touched**
   - **Proposed test plan** (what tests to write first)
6. Wait for user approval before writing any code

Do NOT write any code yet. This command is for planning only.
