Global defaults: ~/.config/opencode/AGENTS.md

## Identity

- Crowd-sourced bus tracker for Sao Mateus, ES, Brazil: riders share position
  while riding; backend merges riders on the same bus into one vehicle and
  elects a leader; live map plus static timetables.
- Stack: Flutter (Android + Web/PWA) app in `app/`; Deno/TypeScript API in
  `server/`; PostgreSQL; optional React Native/Expo client in `rn/`; static data
  in `data/`; Deno tooling/simulator in `tools/`. Package managers:
  `flutter pub`, Deno, `dbmate`, Bun for `rn/`. Runtime versions in
  `ARCHITECTURE.md`. Budgets in `ARCHITECTURE.md` 10.1 and `docs/ui/UI_SPEC.md`;
  do not regress knowingly.

## Commands

- Flutter app (`app/`): `flutter analyze`; `flutter test`;
  `flutter test --platform chrome`; `flutter run -d chrome --web-port 5000`;
  release
  `flutter build appbundle --release --target-platform android-arm64 --dart-define-from-file=../env/phone.json --obfuscate --split-debug-info=...`;
  web `flutter build web --release`.
- Server (`server/`): `deno fmt --check`; `deno lint`; `deno check src/main.ts`;
  `deno task dev`; `deno task test` (needs `TEST_DATABASE_URL` on a throwaway
  DB); migrations via dbmate `up`.
- Tools (`tools/`): `deno task data-validate`; `deno task data-build`;
  `deno task sim -- --base <api> --line <id> ...`. Repo root:
  `deno task check-workflows` (and `--offline`).
- RN (`rn/`): `bun install`; `bunx expo start`; `bunx expo lint`;
  `bunx tsc --noEmit`; `bunx expo-doctor`.
- Database local: Docker `postgres:18.6-alpine`, DB `pontual_test`, port 5433,
  `DATABASE_URL=...sslmode=disable`; apply migrations with dbmate. Container
  deploy: `docker compose -f server/deploy/compose.yaml up -d --build`; health
  via `docker compose ... exec -T api deno eval ...`; tunnel ready check.

## Map

- `app/`, `server/`, `tools/`, `rn/`, `data/`, `docs/`, `ARCHITECTURE.md`,
  `DECISIONS.md`, `TODO.md`, `PRINCIPLES.md`.
- `rn/AGENTS.md` holds Expo/RN overrides; root points to it for Expo work.

## Invariants

- Architecture boundaries: app `features -> data -> core`,
  `features/data -> domain`, `domain` imports nothing from Flutter/networking;
  server `domain/` pure and synchronous, handlers thin, authorization in the
  API.
- `TripController` is the only place that starts/stops the foreground service
  and sends pings.
- Location exists only in API process memory and is dropped when the trip ends;
  never persisted, no ping history.
- Clients never reach PostgreSQL; the API holds only the credential on a
  least-privilege role.
- Every state-changing endpoint requires an opaque device token (256-bit from
  platform CSPRNG, only SHA-256 hash stored, sliding expiry, revocation by
  deletion). No passwords in this project.
- No `ACCESS_BACKGROUND_LOCATION`, boot receivers, battery-optimization
  exemptions, or wake locks on Android (D117 exception: keep-screen-on via
  `FLAG_KEEP_SCREEN_ON` only, no `WAKE_LOCK`).
- No analytics, crash reporting, advertising, telemetry, or local database.
- No operator trademarks or implied affiliation with Viacao Sao Gabriel or the
  municipality; no OSM bulk prefetch or scraping of sources that forbid it.
- LGPD/Brazil-only scope; data minimization per `ARCHITECTURE.md` 13.2;
  retention/deletion per 13.4; no production personal data in dev/test, use
  synthetic data.
- Client constants mirroring server config are fallbacks only; server
  instruction wins.
- Line ids are stable and never reused; removing a line means
  `is_active: false`.
- No admin API in alpha; admin actions are reviewed SQL migrations or documented
  runbook steps.
- Server exposes only endpoints in `ARCHITECTURE.md` 6.5; Deno runs minimal
  permissions.
- TLS only; no cleartext on Android.
- Do not regress budgets in `ARCHITECTURE.md` 10.1 knowingly.

## Do not touch

- Generated files only.
- `ARCHITECTURE.md`, `README.md` and `docs/` stay editable: keep them in sync
  with the code in the same change that affects them. Link to them instead
  of duplicating their content.

## Verify

- Changes touching server, DB migrations, stream, or auth: `deno test` in
  `server/` including security cases, plus the `no_location_at_rest` check.
- Changes touching dependencies, permissions, location, networking, or map code:
  merged Android manifest audit, size check, budget check vs `ARCHITECTURE.md`
  10.1.
- Before release: secret scan (gitleaks) and the full security list in
  `ARCHITECTURE.md` 12.6.
- Run the project commands in Commands before declaring done.

## Overrides

- User-visible strings in pt-BR; code, comments, commits, and docs in English.
- LGPD/Brazil scope; Flutter/Deno/dbmate commands as above.
- Expo/RN work follows `rn/AGENTS.md` (CNG, no `react-native-maps`/Mapbox/Google
  Maps).
- Where this file and `ARCHITECTURE.md` conflict, the stricter rule on security,
  privacy, or data integrity wins.
