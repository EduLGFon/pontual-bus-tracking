# Pontual - Principles

Project-specific product principles. Global principles:
`~/.config/opencode/AGENTS.md`.

1. Blazing fast; budgets in `ARCHITECTURE.md` 10.1 and `docs/ui/UI_SPEC.md`.
2. UX first; optimization second.
3. Extreme battery frugality; no background location, wake locks, or polling
   loops (D117 exception: keep-screen-on via `FLAG_KEEP_SCREEN_ON` only).
4. Optimistic updates where applicable, reconciled in background.
