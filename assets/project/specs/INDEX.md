# Specs

One row per capability. Each spec at `specs/<capability>/spec.md` states what that capability does now.

A capability is a coherent slice of behavior that a user or caller can name, such as `auth` or `export`. It is not a class, an endpoint, a task or a ticket. A new piece of work usually changes an existing capability; it gets a new row only when no existing capability covers the behavior.

Specs change only when a change is archived, or a bug fix updates a criterion's status (see `.agents/skills/sdd-change/SKILL.md`). Do not edit them otherwise.

- **Code paths:** backticked files, directories or globs that implement the capability, comma-separated (`` `src/auth/`, `src/api/login.py` ``). `sh scripts/sdd-check.sh --affected <path>` uses them to find the owning capability, and the check reports paths that no longer exist.
- **Spec:** `specs/<capability>/spec.md`, or `not yet written` for an existing capability that has no spec yet. Its spec is written the first time its behavior changes.

| Capability | Spec | Code paths | Summary |
|---|---|---|---|
