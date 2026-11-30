# Writing requirements and decisions

For Light, Full and spec-gap changes, and for refactors that replace an approach. Templates are in `assets/`.

## Writing requirements

- One requirement is one statement observable from outside: condition, behavior, result. "Improve", "optimize" and "make robust" are not requirements; restate them as something a test can fail.
- No implementation detail in a spec or delta; that belongs in `design.md`.
- IDs: requirement `R-<capability>-NN`, criterion `R-<capability>-NN.a`, `.b`. Take the next free number; never reuse one.
- Every requirement has at least one criterion written WHEN / THEN, with a status: `[verified]`, `[untested: <reason>]` or `[drift: YYYY-MM-DD <reason>]`.
- Unknowns are written `[TODO-CLARIFY: <question>]` and asked. The spec is never rewritten to match code; a disagreement is a bug or a proposed change.

## Decisions

Write `docs/decisions/ADR-NNNN-<slug>.md` from `assets/adr.md` and add its row to `docs/decisions/INDEX.md` when the design picks between alternatives a later session could choose differently, or when an implemented approach is replaced. For a replacement, add `- Do not <approach>: <reason>. (ADR-NNNN)` to the index's "Do not" list and set the overturned ADR's status to `superseded by ADR-NNNN`; `sdd-check.sh` checks both.

Check every design against the "Do not" list first. If the best design contradicts a line, propose a superseding decision and wait for approval.
