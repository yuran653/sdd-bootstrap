# Architecture

How {{PROJECT_NAME}} is divided and which parts may depend on which. Read this before adding a module or a dependency between modules.

## Modules

| Module | Path | Responsibility | May depend on |
|---|---|---|---|
| [TODO-CLARIFY: initial modules] | | | |

## Dependency rules

- A module depends only on the modules listed in its "May depend on" column. Anything else is a violation, including a transitive shortcut.
- Dependencies point one way. No cycles.
- External resources (network, filesystem, clock, randomness, database, model) are passed in from the outside, not created inside core logic.
- Entry points (UI, CLI, API) call the core and display results. Logic lives in the core.

## Enforcement

`scripts/sdd-check.sh` fails when a module's files name the path of a module outside its "May depend on" list, as `src/billing` or `src.billing`. Write module paths in backticks and dependencies as module names, comma-separated, or `-` for none. A deliberate exception carries `sdd:allow-dep` on the same line.

The check cannot see relative imports (`../billing`). For full coverage add a stack tool: [TODO-CLARIFY: dependency-boundary tool, e.g. `import-linter` for Python, `dependency-cruiser` for JS/TS, `ArchUnit` for JVM].

## Changing this file

Adding a module, or changing a "May depend on" entry, is a design decision: record it in `docs/decisions/` in the same change.
