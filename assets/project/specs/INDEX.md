# Specs

One row per capability: a slice of behavior a user or caller can name, such as `auth` or `export`. Not a class, an endpoint, a task or a ticket. New work usually extends an existing row.

Search with `sh scripts/sdd-check.sh --index <word>...` instead of reading this file. Specs change only through `.agents/skills/sdd-change/SKILL.md` or `/compact-spec`.

- **Spec:** `specs/<capability>/spec.md`, or `not yet written` until that capability first changes.
- **Code paths:** backticked files, directories or globs, comma-separated (`` `src/auth/`, `src/api/login.py` ``).

| Capability | Spec | Code paths | Summary |
|---|---|---|---|
