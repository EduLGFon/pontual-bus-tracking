# ARCHITECTURE.md

> Implementation plan and design contract for **Pontual**, a collaborative, crowd-sourced bus-tracking app for **São Mateus, ES, Brazil**.
> **Version 2.0 - 2026-10-26.** App at **0.3.0**: core alpha built and running; intelligence/learning subsystem, passenger reports ("Sinalizações"), and place search added. Derived from `relatorio-tecnico-bus-tracking-sao-mateus.md` plus the verification work and design changes in §2. Backend: **Deno/TypeScript API on the owner's VPS with PostgreSQL**. This file is the build contract: another model (and a human reviewer) must be able to build from it alone.

## Table of contents

0. How to use this document (read first)
1. Product definition and alpha scope
2. Corrections and deviations from the report
3. Verified facts, constraints and assumptions
4. Requirements (functional, non-functional, security, privacy)
5. Architecture
6. Backend specification (Deno/TypeScript API + PostgreSQL)
7. Static data (lines, schedules, routes)
8. Client specification (Flutter)
9. UI specification (every screen)
10. Performance, battery and data engineering rules
11. Unstable-connection rules
12. Security specification
13. LGPD (Brazilian data-protection law) specification
14. Coding, architecture and commenting rules
15. Testing and QA strategy
16. Build plan (spikes, milestones, atomic tasks)
17. CI/CD, environments and release
18. Operations and runbooks
19. Risks and owner decisions
20. Appendices (strings, DoD checklists, policy outline)

---

## 0. How to use this document (read first)

### 0.1 Precedence

If two statements conflict, the higher one wins. Record the conflict and resolution in `DECISIONS.md`.

1. §12 (Security) and §13 (LGPD) - non-negotiable.
2. The budgets and rules in §4 and §10 (CPU, RAM, data, battery, resilience).
3. The rest of this plan.
4. The original report.

### 0.2 Conventions

- **MUST / SHOULD / MAY** follow RFC 2119.
- Scope tags: **[A]** required for alpha. **[A\*]** alpha "should" (cut first if time slips). **[L]** later (do not build now; do not block on it).
- **VERIFY** = a fact that may have changed or that this plan could not fully confirm. Check against official docs when you reach that task, and write the result in `DECISIONS.md`. Never assume.
- IDs: `RFxx` / `RNFxx` keep the report's numbering; new ones continue the sequence. `SECxx` security, `PRVxx` privacy, `Dxx` deviation, `Sx` spike, `Txx` task, `KLx` known limitation.

### 0.3 Rules for the implementing model

1. **One change per task** (§16). Small commits. Do not start the next task until the current acceptance criteria pass.
2. **Spikes first** (§16 Phase A).
3. **Do not invent facts.** If a package API, platform feature or legal rule is not certain, mark it VERIFY, test it, record it.
4. When ambiguous, pick the **simplest option that satisfies every MUST rule**, write a short ADR in `DECISIONS.md`, and continue. Ask the owner only about items in §19.2.
5. **Never run "upgrade everything"** (§14.7).
6. **Never** commit secrets, put server secrets in any client or repo, log coordinates, or run abuse/load tests against production.
7. Language: code, comments, commit messages, docs = English. **User-visible strings = pt-BR.** Legal documents = pt-BR.
8. If a task needs something this plan forbids (e.g. a new SDK), stop and write an ADR; do not add it silently.
9. Each task lists a recommended **Model/Effort (M/E)**. Raise it for security-critical server code, ping/election logic and consent.

### 0.4 Working title and identifiers

- Product working title: **Pontual** (rename freely; avoid "São Gabriel", "SGBus", "Mobilibus" or any operator trademark in the name, icon or store listing).
- Android `applicationId`: decide before the first store upload (cannot change afterwards). Proposal: `app.pontual`. See §19.2.
- Repo name: `pontual`.

---

## 1. Product definition and alpha scope

### 1.1 What it is

A free, independent, **non-official** app where riders of São Mateus' city buses share the bus's position while they ride. The backend merges the riders on the same bus into one **vehicle**, elects one rider's phone as **leader** (the one that reports often) to save everybody's battery, and shows other users a live map of vehicles per line, plus static timetables.

### 1.2 Principles (in priority order)

1. **Privacy and security first.** The server never exposes individual users; it stores the minimum; it erases location when the trip ends.
2. **Cheap for the phone**: CPU, RAM, mobile data, battery (the owner's top requirement).
3. **Works on bad networks** (3G/4G in a moving bus, tunnels, dead zones).
4. **Simplicity.** Fewest moving parts that satisfy 1-3. R$0 recurring infra.
5. Features.

### 1.3 Non-goals for alpha

Push notifications, favourites, trip history, delay statistics/ML ETA, admin panel, GTFS-Realtime export, accounts/login, payments, ads, analytics SDKs, iOS native app, intermunicipal lines, point-to-point route planning.

### 1.4 Adoption phases

| Phase | Audience | Lines | Target |
| ----- | -------- | ----- | ------ |
| 0 | Owner | 1 line | works end-to-end alone |
| 1 | Classmates (Ufes/CEUNES) | 2-3 high-flow lines to campus | >=1 active reporter per line most of the day |
| 2 | Students | student-relevant urban lines | organic use |
| 3 | City residents | all 21 urban lines | Play Console account paid (one-time US$25), local outreach |
| 4 | Future | municipal/intermunicipal, official data | partnership |

**This plan builds Phase 0 -> Phase 1 ("alpha").** Everything else is kept possible but not built.

### 1.5 Alpha scope

**In:**

- Android app (Flutter), Portuguese (pt-BR) only.
- Web/PWA build (same codebase) so iOS users can at least **watch** the map [A]; web **sharing** (foreground only) [A\*].
- All active lines seeded manually (24 today, including the internal test line), every active line flagged `pilot` and therefore live-capable and accepting trip sharing [A]; inactive lines remain timetable only.
- Anonymous device tokens (no sign-up), per-trip location sharing with explicit consent.
- Vehicle merging, leader election, live map, static timetables, offline-tolerant behaviour.
- Passenger reports ("Sinalizações"): waiting, full, broken, blocked, with a server timestamp and a short TTL; a coarse ~150 m area for waiting/blocked, never an exact coordinate, and no free text (D82/D83).
- Privacy center: policy, terms, "delete my data".
- Place search on the line list (added in 0.3.x).
- Intelligence/learning subsystem: per-vehicle pace, recent arrivals, live hero, home shortcuts, "Saindo agora" feed, predicted path, history/delay card, local alerts (added in 0.3.x).

**Out:** see §1.3.

### 1.6 Alpha exit criteria ("alpha-stable")

All must hold before inviting classmates beyond the owner's own devices:

1. Pilot lines seeded with source attribution and a visible "unofficial timetable" notice.
2. >= 5 real bus trips recorded in field tests, including >= 2 phones on the same bus; leader hand-over occurred with **no visible gap > 20 s** on the map.
3. p95 latency from leader fix to map update on a viewer <= **10 s** (target <= 15 s per RNF04).
4. All security tests in §12.6 pass; no open P0/P1 finding.
5. 8-hour simulator soak on the local/staging server with no errors and no resource alarms (CPU, RAM, connections).
6. Measured budgets in §10.1 are met on the reference devices (or each miss is documented with a fix plan).
7. Privacy policy + terms published and linked in-app; "delete my data" works end-to-end; consent flow verified.
8. App survives: screen off 30 min, airplane-mode toggle, app swiped from recents, GPS toggled off, permission revoked mid-trip (behaviours in §8.6).

### 1.7 Glossary

- **Trip** (also called session in older text): one rider's trip on one line; an in-memory object on the server, dropped at the end.
- **Vehicle**: the server's estimate of one physical bus (one or more trips attached).
- **Leader**: the trip whose phone reports at high frequency for a vehicle. **Follower**: others, low frequency (redundancy). **Waiting** (`W`): trip not yet attached to a moving vehicle.
- **Fix**: one GPS reading sent to the server.
- **Tick**: the server's periodic housekeeping job (every ~5 s).
- **Tile**: map image square.

---

## 2. Corrections and deviations from the report (with reasons)

The report is a good base. Verification and a deeper design pass found points that must change. In **v1.1** the owner also decided to run the backend as a **TypeScript (Deno) API on the owner's own VPS with PostgreSQL**, instead of Supabase. Each deviation is binding; log new ones in `DECISIONS.md` using the same `Dxx` style. Deviations D01-D83 are recorded in `DECISIONS.md`; the table below lists the binding ones that affect architecture.

| ID | Report said | This plan does | Why (short) |
| --- | --- | --- | --- |
| D01 | Use `smart_location` plugin | Use `geolocator` directly; implement filtering, scheduling, retry ourselves | `smart_location` is a tiny wrapper (v0.0.4); `smart_location_plus` requests background location - do not use |
| D02 | Store `location_pings` history | **No ping history and no location at rest**; latest fix only in API memory, dropped at trip end | Strongest data minimisation; no write load |
| D03 | Clients publish via Realtime Broadcast | Clients talk only to our Deno/TS API (HTTPS JSON writes; HTTPS + WebSocket reads) | One enforcement point; stream cannot be spoofed |
| D04 | Windowed `ST_ClusterDBSCAN` over last 30 s | **Attach-at-ping** online clustering against vehicle state with dead-reckoned positions; tick only for election/expiry/broadcast; pure TS engine | Followers report every ~90 s; DBSCAN on raw positions splits one bus; dead-reckoning gives stable vehicle IDs |
| D05 | Vehicle position = cluster centroid | Vehicle position = **newest accepted fix** from any attached trip | Centroid of fixes of different ages is biased backwards |
| D06 | Roles changed by server; client implied to learn it | Role and next interval returned **in the `ping` response** (`{"r":"L","n":15}`); leader hand-over is **two-phase** | No extra connection on the reporter; no gap at hand-over |
| D07 | `schedules` table in Postgres | Timetables are **static, versioned JSON on the CDN, bundled in the app**; server loads the same built data from disk; PostgreSQL does not store lines/timetables | Zero DB load, cacheable, works offline |
| D08 | Client sends `recorded_at` | **Server time only** | Client clocks are wrong or spoofable |
| D09 | RNF03 "poucas dezenas de KB" per trip | Revised measurable budget (§10.1, D94): every reporting role <= ~0.45 MB/h at 5 s, viewer WS <= ~0.05 MB per 10 min | HTTP headers dominate; real data is tiny |
| D10 | Legal basis "legitimate interest" | **Consent (LGPD art. 7, I)** for location sharing, prominent in-app disclosure at "start trip", recorded server-side by consent version. Legitimate interest only for plain map viewing | Sharing is opt-in per trip; matches Play prominent-disclosure rule |
| D11 | (Implicit) background location | **No `ACCESS_BACKGROUND_LOCATION`.** Foreground service (type `location`) started from the visible app. **Swiping the app away ends the trip.** | Avoids Play background-location review; more privacy-preserving |
| D12 | OSM tiles as the map | **OSM raster tiles with `flutter_map` built-in cache (>= 8.2.0), behind a `TileSource` abstraction**, with an exit plan before Phase 2 | Public OSM tile server is for light use and forbids bulk download |
| D13 | Realtime binary payload | **Compact JSON** (short keys, 5-decimal coords) over WebSocket. Binary only if a spike proves a real gain | JSON arrays of numbers are ~45 bytes per vehicle |
| D14 | One backend project | **Owner's VPS with PostgreSQL** (replaces Supabase v1.0). Environments: local (Docker Postgres), optional staging, prod. VPS region is an owner decision (§19.2); **Brazil strongly preferred** | Owner already has the infrastructure; no recurring cost |
| D15 | Realtime channels implicitly public | **Read-only WebSocket stream** served by our API. Clients can only subscribe to a line; cannot send data on it | Prevents spoofed broadcasts; no viewer registration |
| D16 | Sessions are anonymous users of a third-party auth service | **Anonymous device tokens issued by our API**: 256-bit random opaque token, only SHA-256 hash stored, 30-day sliding expiry, revocable, created only when the user first shares a trip | Smaller requests, instant revocation, nothing created for viewers |
| D17 | Edge Function runs the 15-s loop | **In-process tick loop (every ~5 s)** inside the API | No cold starts, no invocation quota |
| D18 | (new) | **Hot state (trips, vehicles) is in memory**, single API instance. Restart drops live state; clients resume automatically (`resume`) | Privacy (location never on disk), speed, simplicity |
| D19 | (new) | **Cloudflare proxy and container-only Cloudflare Tunnel in front of the API; no host-published port; Deno binds inside the container; firewall denies inbound except SSH** | Hides origin IP, absorbs floods, free TLS |
| D20 | (new) | **Future analytics path (history, ETA, ML) only on de-identified, aggregated data**, fed from an internal event bus. Raw per-trip tracks are never stored. Needs consent-text version bump, RIPD update and legal review first. **[L]** | Keeps the owner's roadmap open without breaking privacy (§5.5) |
| D21 | (new) | Server libraries: **Hono** (HTTP + WebSocket), **postgres.js** (`postgres`), one **schema-validation library** (Valibot or Zod), **dbmate** for SQL migrations | Small, well-known, Deno-friendly stack; no ORM |

### Known limitations accepted for alpha

- **KL1 - Promotion latency.** A follower learns it became leader only at its next ping (<= ~5 s with the D94 cadence). Mitigations: two-phase hand-over (no gap on planned rotation); vehicle shows "last seen N s ago".
- **KL2 - Lone rider = exact bus position = that rider's position.** Unavoidable for a crowdsourced bus tracker; disclosed in the consent text (§9, S06).
- **KL3 - Bunching.** Two buses of the same line closer than the tolerance (~80-150 m) can merge into one vehicle.
- **KL4 - Web/iOS** reports only with the screen on and the page open.
- **KL5 - Cold start.** No riders means no live data; timetables fill the gap.
- **KL6 - Restart drops live state.** After an API restart or deploy, vehicles reappear when clients resume (within one ping interval, usually < 30 s). Deploy off-peak.
- **KL7 - Single instance.** One VPS and one API process is a single point of failure. Accepted for alpha; mitigated by auto-restart, monitoring and quick rollback.

---

## 3. Verified facts, constraints and assumptions

### 3.1 Verified during planning (2026-09-30)

- **Android developer verification.** Enforcement begins **30 Sep 2026** in Brazil, Indonesia, Singapore and Thailand: apps must be registered to a verified developer to be installed or updated on certified Android devices, including sideloaded APKs. Limited-distribution accounts (<= 20 devices, no ID or fee for students/hobbyists) and an "advanced flow"/ADB route for unregistered apps exist. Global expansion is planned for 2027. VERIFY details at `developer.android.com/developer-verification` before every distribution decision.
- **flutter_map >= 8.2.0** has built-in tile caching on non-web platforms (default soft limit **1 GB, far too large; cap it**, §8.9). Web has no built-in cache (browser HTTP cache is used).
- `smart_location` is not what the report describes (see D01).
- From v1.1 no third-party backend-as-a-service is used. Free-tier limits of such services no longer apply; capacity is bounded by the owner's VPS (§6.11).

### 3.2 Still VERIFY (done inside spikes S1 to S4)

- `geolocator`: Android foreground-service behaviour with screen off / swipe-away; `Position.isMocked` availability; notification action button support.
- Server stack on Deno: stable Deno version and permission flags; Hono (JSR) with `Deno.upgradeWebSocket`; `postgres` (postgres.js) with TLS and pooling; dbmate on the target OS.
- Cloudflare: WebSocket support and idle timeout on the owner's plan; whether the free plan caches snapshot endpoints via a cache rule; the container-only locally managed tunnel ingress and credentials rotation procedure.
- Bytes per ping request/response and keep-alive reuse at 15 s vs 90 s cadence through Cloudflare.
- Flutter Web: `--wasm` build support and size; service-worker behaviour in current stable Flutter; Screen Wake Lock on iOS standalone PWAs.
- Play Console: foreground-service permission declaration; closed-testing requirements for new personal accounts (tester counts and days change over time).

### 3.3 Assumptions (owner to confirm, §19.2)

- The owner has **one Linux VPS (Debian or Ubuntu LTS) with root access and PostgreSQL** (same host or private network), and controls a domain whose DNS can be on Cloudflare. Specs unknown; the alpha needs little (a few hundred MB of RAM for Deno plus state).
- Single operator (Viacao Sao Gabriel); no official open data; timetables transcribed manually from public sources (§7.5).
- Pilot users have Android phones with Google Play Services and 2-4 GB RAM; some are low-end.
- Sao Mateus is in UTC-3 (America/Sao_Paulo). Store UTC; display local time.
- The owner is a Flutter/Dart/Deno user (Riverpod + go_router in other projects). Reuse those habits: **Riverpod (no codegen), go_router, Deno/TypeScript for the server and tooling**.

---

## 4. Requirements

Status tags: **[A]** alpha-must, **[A\*]** alpha-should, **[L]** later.

### 4.1 Functional requirements (RF)

| ID | Requirement | Tag | Notes |
| --- | --- | --- | --- |
| RF01 | User picks the line they are riding from the list of urban lines. | A | Every active line is live-capable; inactive lines show timetable only. |
| RF02 | Starting a **trip session** happens when the user taps "Estou no ônibus" and confirms. | A | Requires consent (§13) + permissions. |
| RF03 | User can end the trip manually ("Desci"). | A | Also from the Android notification. |
| RF04 | Trip ends automatically: no ping for 10 min, hard cap 4 h, permission revoked, app swiped away. Stationary trips are never ended for standing still (traffic jams, construction stops); movement gates only decide publishing, not survival. | A | Server enforces; client also ends early where it can. |
| RF05 | App sends periodic fixes: lat, lng, speed, heading, accuracy, battery (5 % steps), charging flag. | A | **No client timestamp** (D08). |
| RF06 | Backend attaches trips of the same line that are close and coherent to one **vehicle**. | A | Attach-at-ping (D04). |
| RF07 | Backend elects a leader per vehicle: prefers charging, then highest battery (>= 15 % unless alone), tie -> least time led. | A | |
| RF08 | Every reporting role sends every ~5 s while moving (owner directive, D94); offline-saver and paused modes keep the slow ~45 s cadence. | A | Server tells the client the next interval in each response. |
| RF09 | Leadership re-evaluated every ~5 min and immediately if the leader is dead (>45 s silent). Two-phase hand-over. | A | |
| RF10 | User sees vehicles (not individual users) of the selected line on a map and in a list. | A | |
| RF11 | User can view timetables of any line without any live data. | A | Static JSON. |
| RF12 | Server discards implausible fixes: outside city bounding box, accuracy > 60 m, speed > 25 m/s (~90 km/h), implied speed between fixes > 30 m/s with > 200 m jump, and (when route geometry exists) > 300 m from the route (not published). | A | Strikes -> session ended after 5. |
| RF13 | No persistent identity tied to location: anonymous device token; no trip history; location only in memory and erased at trip end. | A | See §13. |
| RF14 | **Consent** screen (prominent disclosure) before the first trip and whenever the consent version changes; consent version recorded server-side. | A | |
| RF15 | **Delete my data**: ends the active trip, deletes the server-side device record (cascades consents), discards the local token and clears local storage. | A | LGPD art. 18. |
| RF16 | "Você ainda está no ônibus?" prompt when the device is slow for 15 min; no answer in 5 min -> trip ends. Forgotten stationary trips still die; traffic jams and construction stops survive unattended. | A\* | |
| RF17 | **Kill switch / maintenance / forced update**: static `config.json` (CDN) and server flag; app shows a blocking or banner state. | A | Ops safety. |
| RF18 | Live-lines indicator on the home list (which lines have vehicles now). | A | One cheap, edge-cacheable endpoint `GET /v1/live`. |
| RF19 | Route polyline drawn on the line map (learned from trips; hand-recorded polylines where available). | A\* | Encoded polyline, lazy loaded. |
| RF20 | Global shared stops / next-bus-at-stop ETA. Every line map draws all learned stops merged across lines and directions; tapping a stop opens a sheet listing each serving line with fixed terminal departure times, live predicted arrivals when a vehicle is live, and a weekday-specific historical passage list (`hist`) when at least 2 samples exist. | A | D124, D143, D145. Fixed times are terminal departures, not exact stop passage; per-stop ETA follows learning coverage; dots are 14 dp with a 22 dp ring and tap by nearest stop within 24 dp at zoom 15+. |
| RF21 | Community timetable corrections form. | L | Report §12.3. |
| RF22 | Notifications, favourites, history, delay stats. | L | Out of scope (report §4). |
| RF23 | Passenger reports ("Sinalizações"): waiting near the current location, bus full, bus broken, access blocked, with a server timestamp, short TTL and no free text. App sends a coarse ~150 m area cell, never a coordinate; no stop picker. Reads ride on the line snapshot; writes use one authenticated endpoint. | A | D82, D83. Available to any viewer; no votes in alpha. In-memory only. |
| RF24 | Place search on the home/line list. | A | Added in 0.3.x. |

### 4.2 Non-functional requirements (RNF)

Budgets are **targets to validate** on the reference devices (§10.1, §15.5). If a target is unreachable, document why and the nearest achievable value; never silently relax.

| ID | Requirement | Tag |
| --- | --- | --- |
| RNF01 | No new recurring cost: the owner's existing VPS and PostgreSQL plus free tiers (Cloudflare, GitHub). One-time Play fee (US$25) is a separate "legal" cost. | A |
| RNF02 | Battery: leader phone's extra drain <= ~4 %/h over idle baseline; follower <= ~4 %/h (owner directive: every role samples at 5 s); viewing map <= a typical map app. | A |
| RNF03 | Data (revised, D09, D45, D94): every reporting role <= ~0.45 MB/h at 5 s cadence; viewer stream <= ~0.05 MB/10 min; first map view <= ~1.5 MB (tiles), repeat views <= ~0.1 MB (cache). | A |
| RNF04 | Fix -> viewer map update: target < 15 s, alpha target p95 <= 10 s. | A |
| RNF05 | Usable on unstable 3G/4G: no blocking spinners on cached data, bounded timeouts, backoff, latest-wins semantics (§11). | A |
| RNF06 | Data minimisation and short retention (§13.4). | A |
| RNF07 | Works with few users per line (single rider = valid vehicle once moving). | A |
| RNF08 | Server availability: container auto-restart, external uptime check, fast rollback; the app shows a friendly "server unavailable" state and resumes trips by itself after a restart (KL6). | A |
| RNF09 | Android keeps tracking with screen off / app in background **while the foreground service runs**. | A |
| RNF10 | iOS/Web states clearly that tracking needs the screen on and page open. | A |
| RNF11 | Runs well on entry-level phones (2 GB RAM, Android 8-10 era CPUs) and low-end iPhones via PWA. | A |
| RNF12 | Resists simple GPS spoofing: client `isMocked` rejection + server plausibility, bounding box, route check, strikes, quotas. | A |
| RNF13 | **Cold start**: first Flutter frame <= 2 s mid-range / <= 3.5 s low-end; no network call blocks first paint. | A |
| RNF14 | **Size**: Android download (arm64, AAB) <= 15 MB; Web first load <= 3 MB transferred (compressed). | A |
| RNF15 | **Memory**: <= ~150 MB PSS with map visible; <= ~80 MB during a trip with screen off. | A |
| RNF16 | **CPU**: trip tracking with screen off averages < 2 % CPU; map pan >= 55 fps on a low-end device for >= 90 % frames. | A |
| RNF17 | **Accessibility**: TalkBack-usable, 48 dp targets, contrast >= 4.5:1, text scale to 200 %, no information by colour alone. | A |
| RNF18 | **Observability without PII**: server-side aggregate counters and Play vitals only; no analytics SDKs; no coordinates in any log. | A |
| RNF19 | **Reproducible infra**: the host is rebuilt from `docs/runbooks/vps-hardening.md` and `server/deploy/`; the database from `server/db/migrations`; static data from `data/`; durable data is tiny and backed up (encrypted). | A |
| RNF20 | **Graceful capacity**: when caps are near (`max_active_trips`, WebSocket caps, VPS load), degrade (refuse new trips, longer intervals, polling fallback) instead of failing. | A |

### 4.3 Security requirements (SEC) - details in §12

| ID | Requirement |
| --- | --- |
| SEC01 | Clients never connect to PostgreSQL. They use only the whitelisted HTTPS endpoints and the read-only WebSocket stream of our API. |
| SEC02 | Authorisation derives only from the bearer token. There are no client-supplied trip, session or user ids anywhere; one active trip per device. Anything not owned looks exactly like something that does not exist. |
| SEC03 | No server secret in any client or repo. Clients hold only an opaque device token. Server secrets (`DATABASE_URL`, etc.) live only in a root-owned env file or secret store on the VPS. |
| SEC04 | Server input is schema-validated (strict, unknown keys rejected, finite numbers). SQL only through parameterised queries, no dynamic SQL, least-privilege DB role, minimal Deno permissions. |
| SEC05 | The stream is read-only for clients; no client publish path exists; connection caps and message rate limits apply. |
| SEC06 | TLS everywhere; no cleartext on Android; the origin accepts web traffic only from Cloudflare; strict security headers on the web build and the API. |
| SEC07 | Input validated twice (client for UX, server for truth). |
| SEC08 | Per-device and per-IP rate limits, per-device quotas, global capacity cap, blocklist, kill switch. |
| SEC09 | Supply chain: pinned dependencies, lockfiles committed, minimal allow-list of packages, 2FA on GitHub, Cloudflare, Google and the VPS provider accounts. |
| SEC10 | Automated security tests (HTTP-level authorisation and abuse tests plus the simulator) run in CI before every release. |
| SEC11 | Host hardening: key-only SSH, default-deny firewall, automatic security updates, non-root service user, hardened container with no published ports, database not exposed, encrypted off-site backups (§12.8). |

### 4.4 Privacy requirements (PRV) - details in §13

| ID | Requirement |
| --- | --- |
| PRV01 | Collect only: pseudonymous device id (and the hash of its token), consent version and time, and, **in process memory only**, the latest fix of an active trip (line, lat, lng, speed, heading, accuracy), battery bucket and charging flag. Learning keeps only cross-trip aggregate centroids and histograms, with no device or trip ids. |
| PRV02 | Never collect: name, e-mail, phone, contacts, device identifiers (IMEI/Android ID/advertising ID), installed apps, photos, microphone. Do not store IP addresses ourselves (in-memory rate-limit buckets only). |
| PRV03 | Individual location never reaches disk or the database. The learning aggregates keep only cross-trip centroids and aggregate histograms (`learned_stops`, `learning_route_cells`, `learning_passage_bins`) and counts. Raw fixes are dropped from memory when the trip ends (user, timeout <= 10 min, max duration, abuse); vehicles are hidden after 120 s without a fix and removed when no member is alive; device records are deleted after 30 days of inactivity. |
| PRV04 | Other users only see **vehicles**, never trips, battery or device ids. |
| PRV05 | In-app privacy policy and terms (pt-BR), "delete my data", consent version tracking, a contact channel for data-subject requests. |
| PRV06 | No third-party SDKs that collect data (no Firebase/Crashlytics/Ads/Analytics). |
| PRV07 | Host region: Brazil preferred (owner decision, §19.2); disclose every third party that sees IPs (Cloudflare, OSM tile servers, the VPS provider as hosting processor). |
---

## 5. Architecture

### 5.1 Overview

```mermaid
flowchart LR
  subgraph Client["Flutter client (Android / Web-PWA)"]
    UI["UI + Riverpod"] --> TC["TripController"]
    TC --> LS["LocationService"]
    TC --> PC["PingClient"]
    UI --> VR["VehicleRepository"]
    UI --> SD["StaticDataRepository"]
  end
  PC -->|"HTTPS JSON, Bearer token"| CF["Cloudflare proxy"]
  VR -->|"WSS stream, read-only"| CF
  VR -->|"HTTPS snapshot, ETag"| CF
  CF --> TUN["Cloudflare Tunnel (container, outbound-only)"]
  TUN --> API["Deno API in container (no host port)"]
  API --> ENG["Domain engine, in-memory state"]
  ENG -->|"events"| HUB["WebSocket hub"]
  API --> DB[("PostgreSQL, internal data network")]
  SD -->|"HTTPS GET static JSON"| CDN["GitHub Pages"]
  MON["External uptime check"] -->|"GET /v1/health"| CF
```

### 5.2 Components and responsibilities

| Component | Does | Must NOT |
| --- | --- | --- |
| **Flutter app** | UI, consent, location sampling, ping client, map, static data cache | hold server secrets, trust its own validation, log coordinates |
| **GitHub Pages** | hosts the Web build, static JSON (`manifest.json`, `config.json`, `lines.<hash>.json`, `routes/*.json`), legal pages | store user data |
| **Cloudflare proxy** | TLS, DDoS absorption, caching of public snapshot endpoints, hides origin IP | be the only defence (origin still validates everything) |
| **Cloudflare Tunnel (container)** | outbound-only tunnel to the internal `api:8080` service; no host port, no inbound listener | log IPs or bodies |
| **Deno API** | validation, authentication, authorisation, rate limits, domain engine, WebSocket hub, jobs | run as root, accept DB access from clients, write coordinates anywhere |
| **PostgreSQL** | pseudonymous durable data only: devices (token hash), consents, blocklist, runtime config | store coordinates, be reachable from the internet |
| **GitHub Actions** | CI, static deploy, release builds | hold production server credentials beyond a restricted deploy key (or deploy manually in alpha) |
| **External uptime monitor** | pings `/v1/health` | receive any user data |

### 5.3 Data flows

- **A. Register (first time the user chooses to share a trip):** App has no token -> `POST /v1/devices` -> `{token, exp}` stored in app-private storage. App sends `POST /v1/consents {version}` (after S06 consent).
- **B. Start trip:** App requests OS permissions, then `POST /v1/trip` with line and first fix. API validates (kill switch, blocklist, consent version, quotas, capacity, bbox, line active), ends any stale trip of that device, creates an in-memory trip, returns `{"r":"W","n":20}`. App starts the foreground service and the fix stream.
- **C. Ping (every fix):** `POST /v1/trip/ping {seq, lat, lng, spd, hdg, acc, bat, chg, role}` -> auth, rate limit, schema validation -> engine `applyPing` -> `{"r":"L","n":15}`. App schedules next fix after n seconds, switches sampling mode if role changed.
- **D. Tick (every ~5 s, inside the API):** expire/end trips and erase their fixes -> election -> remove dead vehicles -> build per-line snapshots -> push to the WebSocket hub only for lines that changed.
- **E. View:** open line screen -> `GET /v1/lines/{id}/vehicles` (instant state, ETag) -> open `wss://.../v1/stream` and `{"op":"sub","line":7}` -> apply messages -> on reconnect or 45 s silence with vehicles present, refetch the snapshot -> on leave/background, close the socket. Viewers never register.
- **F. End trip:** `DELETE /v1/trip` (best effort); the server also ends by timeout. Fix erased from memory immediately.
- **G. Delete my data:** `DELETE /v1/me` ends the trip, deletes the device row (cascades consents), evicts caches.

### 5.4 Trust boundaries

- **Untrusted:** every client, every parameter, headers (except those set by Cloudflare, trusted only because the API is unpublished and only the tunnel shares the internal edge network), the network.
- **Trusted:** the API process, the database (authorisation lives in the API, not in the DB), repo-controlled static data.
- A compromised client can at best (a) report fake positions for its own trip within bounds, (b) be rate-limited or ended. It cannot read others' trips (none are exposed), cannot reach the database, and cannot publish to the stream.
- A compromised API process is the serious case: it holds the app DB credentials. Mitigations: least-privilege DB role, no coordinates at rest, minimal Deno permissions, container sandbox, host hardening (§12.8).

### 5.5 Extensibility seams (for caching, history, predictions, ML)

The owner wants to grow into caching, historical behaviour, predictions and machine learning. The design keeps these doors open **without** weakening privacy:

- The engine emits **internal events** (`TripStarted`, `FixAccepted`, `VehicleUpdated`, `VehicleRemoved`, `TripEnded`) on an in-process event bus. Today the only subscriber is the WebSocket hub. Events carry **no device id**; they carry vehicle id, line id and coarse data.
- **Caching:** public snapshot endpoints are already cache-friendly (ETag, short `max-age`). A `StateStore` interface (in-memory implementation now) can later get a Redis implementation if a second API instance is ever needed.
- **History, ETA, ML:** build a separate consumer module that receives events and stores **de-identified aggregates** only (e.g. median speed per route segment per hour of week, headway statistics). Rules (D20, D120): no raw per-trip tracks; no device or trip identifiers; end trimming is optional (`learning_trim_ends_s`, default 0, so learned geometry covers the whole shared trip including the boarding and alighting fixes); minimum group sizes before publishing any aggregate; new consent-text version and RIPD update before the first byte is stored; lawyer review. Route segments require route geometry and stops (RF20, later).
- Prediction models run on the aggregates, never on raw location. Model serving can be a separate process behind the same API.

---

## 6. Backend specification (Deno/TypeScript API + PostgreSQL)

### 6.1 Stack and rules

| Concern | Choice | Notes |
| --- | --- | --- |
| Runtime | **Deno** (latest stable at T06, pinned in `deno.json` and the container image) | TypeScript with `strict`. Minimal permission flags (§6.9). |
| HTTP + WebSocket | **Hono** (JSR) on `Deno.serve`; WebSocket via `Deno.upgradeWebSocket` (VERIFY) | If Hono proves a poor fit, a bare `Deno.serve` plus a ~100-line router is the fallback. ADR either way. |
| Database driver | **postgres.js** (`postgres`) with parameterised tagged templates | No ORM. TLS required for all TCP database connections (hostssl). |
| Validation | **One** schema library (Valibot or Zod) | Every request body, query and WebSocket message is parsed into typed values at the boundary. |
| Migrations | **dbmate** plain SQL files (VERIFY), forward-only | Fallback: a tiny Deno runner with checksums. |
| Tests | `deno test` | Engine is pure and unit-tested; HTTP tests run the server in-process against a test PostgreSQL. |
| Process manager | **Docker Compose** (hardened container) | Auto-restart via `restart: unless-stopped`, Docker logs (no PII). The container is non-root, read-only, capability-free, with no host-published port. Compose also runs the pinned PostgreSQL container, TLS, and a one-shot migration (D101, D102). |
| Reverse proxy | **none on the host** (Cloudflare Tunnel terminates TLS at the edge and forwards to `api:8080` on the internal `edge` network) | Origin is unpublished; no host listener. |

### 6.2 Repository layout (`server/`)

```
server/
  deno.json, deno.lock
  src/{main.ts, config/, http/, ws/, domain/, state/, db/, security/, jobs/, data/, observability/}
  db/migrations/, test/, deploy/
```
`domain/` is pure (no I/O, no clock); `http/` handlers stay thin; `state/` holds the in-memory store, clock and event bus.

Rules: `domain/` imports nothing outside `domain/` and has **no I/O and no clock** (time is a parameter). Handlers contain no business rules; they parse, authenticate, call the engine or a repository, and format the response.

### 6.3 Runtime configuration

**Environment (validated at boot; process refuses to start on invalid/missing):**
`APP_ENV` (`local|staging|prod`), `HOST` (default `127.0.0.1`), `PORT`, `DATABASE_URL` (secret), `ALLOWED_ORIGINS` (comma list, exact origins), `TRUST_CLOUDFLARE` (`true` only when the API is unpublished and only the tunnel reaches it), `DATA_DIR` (built static data), `LOG_LEVEL`, `METRICS_PORT` (localhost only). Secrets live in root-owned `0600` env files plus a locally managed Cloudflare Tunnel config (world-readable `0644`/`0444` or owner uid 65532 with owner-read) and credentials JSON (owned by uid 65532 mode `0400`), never in the repo.

**Runtime tunables** live in table `app_config` (JSON values), reloaded every 30 s. Defaults are compiled in; the DB only overrides.

| key | default | meaning |
| --- | --- | --- |
| `service_enabled` | `true` | kill switch |
| `consent_version` | `2` (bumped from 1) | current consent text version |
| `bbox` | `{"lat_min":-19.05,"lat_max":-18.40,"lng_min":-40.25,"lng_max":-39.55}` | accepted area (approximate; VERIFY against real routes) |
| `max_active_trips` | `300` | global capacity cap |
| `max_starts_per_hour` / `max_resumes_per_10min` | `6` / `6` | per device |
| `min_ping_interval_s` | `4` | per trip |
| `accuracy_max_m` | `60` | reject worse fixes |
| `speed_max_mps` | `25` | ~90 km/h (RF12) |
| `teleport_speed_mps` / `teleport_min_m` | `30` / `200` | implied-speed check |
| `strikes_to_end` | `5` | abuse threshold |
| `route_max_dist_m` | `300` | off-route threshold (only if route exists) |
| `attach_base_tol_m` / `attach_speed_factor` / `attach_tol_max_m` | `80` / `0.5` / `400` | attach tolerance: `min(max, base + factor * speed * age)` |
| `coherence_fails_to_detach` | `2` | |
| `moving_speed_mps` / `moving_ticks_to_publish` | `3` / `1` | a new vehicle is created on the first moving ping (D60) |
| `leader_interval_moving_s` / `leader_interval_still_s` | `5` / `5` | |
| `follower_interval_s` / `follower_jitter_s` | `5` / `0` | D94: every role sends every 5 s |
| `waiting_interval_s` | `5` | shares the leader-moving rate so cold start is one interval (D60) |
| `leader_dead_after_s` | `45` | |
| `member_alive_s` | `300` | |
| `publish_ttl_s` | `120` | vehicle hidden if no fix for this long |
| `reelect_every_s` | `300` | |
| `leader_min_battery` | `15` | unless alone |
| `trip_timeout_s` / `trip_max_s` | `600` / `14400` | |
| `tick_period_s` | `5` | |
| `device_ttl_days` | `30` | sliding token expiry and purge |
| `register_per_ip_per_hour` / `register_global_per_hour` | `60` / `600` | registration limits (CGNAT-aware) |
| `ws_max_connections` / `ws_max_per_ip` | `1000` / `20` | stream caps |
| `reports_enabled` | `true` | passenger report kill switch (D82/D83) |
| `reports_max_per_line` / `reports_max_total` | `8` / `2000` | report caps; a new report over the cap returns `429 quota` |
| `reports_ttl_{waiting,full,broken,blocked}_s` | `600` / `900` / `1800` / `1800` | freshness window from the latest report |
| `reports_max_age_{waiting,full,broken,blocked}_s` | `1800` / `2700` / `7200` / `7200` | hard cap from the first report, even with refreshes |

### 6.4 Database (PostgreSQL) - durable, pseudonymous data only

**No table stores per-trip quantities: no coordinate, speed, heading, battery or trip column.** The learning aggregates keep only cross-trip centroids and aggregate histograms (`learned_stops`, `learning_route_cells`, `learning_passage_bins`) and counts. A CI test scans the migrations and fails if a location-like column name appears outside those aggregate tables (`no_location_at_rest`).

```sql
-- 0001_init.sql (sketch)
create table devices (
  id           uuid primary key default gen_random_uuid(),
  token_hash   bytea not null unique check (octet_length(token_hash) = 32),   -- SHA-256 of the opaque token
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  expires_at   timestamptz not null
);
create index devices_expires_idx on devices (expires_at);

create table consents (
  device_id   uuid not null references devices(id) on delete cascade,
  version     smallint not null,
  accepted_at timestamptz not null default now(),
  primary key (device_id, version)
);

create table blocked_devices (
  device_id  uuid primary key references devices(id) on delete cascade,
  reason     text,
  blocked_at timestamptz not null default now()
);

create table app_config (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
```

**Roles (least privilege):**

- `pontual_migrator`: owns the schema; used only by migrations (never by the running API).
- `pontual_app`: `SELECT, INSERT, UPDATE, DELETE` on the four tables above only; no `CREATE`, no superuser, no access to other databases. This is the only credential in `DATABASE_URL`.
- PostgreSQL listens on `localhost` or a private interface only; `pg_hba.conf` uses `scram-sha-256`; the port is closed in the firewall. `log_statement` stays `none`.
- Authorisation is **not** in the database: it is enforced in the API, and every query touching a device is scoped by the authenticated device id.

### 6.5 HTTP API (normative)

Rules for all endpoints: JSON only (`Content-Type: application/json`); body size limits (ping <= 1 KB, others <= 1 KB); `Cache-Control: no-store` unless stated; no cookies; CORS only for `ALLOWED_ORIGINS` (browsers) and none needed for the mobile app; every body is validated against a strict schema (unknown keys rejected); numbers must be finite; errors never include internals.

**Auth:** `Authorization: Bearer <token>` where the token is opaque (`bm1_` + 43 base64url chars). Reads (`GET`) are **public** by design (vehicle positions are public). **There are no trip or session ids in any URL or body:** a device has at most one active trip and the token identifies it (removes the whole class of object-id attacks and keeps ids out of proxy logs).

| Endpoint | Auth | Request | Success response | Rate limit key / limit |
| --- | --- | --- | --- | --- |
| `GET /v1/health` | no | none | `200 {"ok":true}` (DB reachability cached 10 s) | IP / generous |
| `POST /v1/devices` | no (Turnstile token on web when enabled) | `{}` | `201 {"token":"bm1_...","exp":<epoch_s>,"id":"<uuid>"}` | IP `register_per_ip_per_hour`, global cap |
| `POST /v1/consents` | yes | `{"version":1}` | `200 {"ok":true}` (`version` must equal the current one) | device 10/h |
| `POST /v1/trip` | yes | `{"line":7,"lat":-18.72345,"lng":-39.85678,"acc":12,"bat":75,"chg":false,"resume":false,"synthetic":false}` | `201 {"r":"W","n":20}` | device `max_starts_per_hour`; `resume` has its own budget; optional `synthetic` only suppresses learning for that trip |
| `POST /v1/trip/ping` | yes | `{"seq":42,"lat":..,"lng":..,"spd":8.3,"hdg":270,"acc":12,"bat":75,"chg":false,"role":"L"}` | `200 {"r":"L","n":15}` plus optional `"e"` and `"a":1` | device: `min_ping_interval_s` strikes + 30/min bucket |
| `DELETE /v1/trip` | yes | none | `204` (idempotent) | device 30/min |
| `GET /v1/lines/{id}/vehicles` | no | none | `200 {"t":<epoch_s>,"v":[[id,lat,lng,hdg,kmh,n,age_s],...],"r":[...]}` with `ETag`; `304` on match; `Cache-Control: public, max-age=5` | IP 120/min |
| `GET /v1/live` | no | none | `200 [[line_id,count],...]` (only lines with a published vehicle); `Cache-Control: public, max-age=10` | IP 60/min |
| `GET /v1/stops` | no | none | `200 {"v":1,"stops":[{"id","lat","lng","r","n","lines":[{"l","d","s"}]}]}`; `Cache-Control: public, max-age=300` | IP 60/min |
| `GET /v1/stops/{id}/arrivals` | no | none | `200 {"id","now","items":[{"line","code","vehicle","eta_s","conf","n","m"}],"hist":[{"line","code","dir","min","day","n","conf"}]}`; `Cache-Control: public, max-age=10` | IP 120/min |
| `GET /v1/stream` (WebSocket) | no | see §6.8 | stream of snapshots | IP `ws_max_per_ip`, global `ws_max_connections` |
| `DELETE /v1/me` | yes | none | `204` | device 5/h |
| `POST /v1/reports` | yes | `{"op":"report" or "retract","kind":"waiting" or "full" or "broken" or "blocked","line":7,"area":"g52902_98514"?}` | `200/201 {"t":<epoch_s>,"r":[...]}` (refreshed line reports) | device 12/min, IP 60/min; `429 quota` per line/global cap |

Public stop reads serve learned aggregates. `GET /v1/stops` merges active learned stops across all lines and directions within 50 m; the group coordinates are a passes-weighted centroid (members with zero passes are weighted as one for the centroid) and `r`/`n` are group maxima. The canonical group id is the lexicographically smallest member stop id: deterministic while membership is unchanged, not guaranteed across membership changes. A 60 s in-process cache avoids repeating the database read and clustering on every request. `GET /v1/stops/{id}/arrivals` resolves that merged id and prices only lines whose served learned direction has a member at the stop; the opposite direction is a different physical approach and is skipped. Each item is one live vehicle, and `m` is the predictor method (`learned`, `fallback_distance`, `fallback`, or `passed`). Clients hide `passed` and the 0-second `fallback` sentinel. The response also carries an additive `hist` array of weekday-specific historical passage clusters `{line, code, dir, min, day, n, conf}` where `min` is Sao Paulo wall-clock minutes since midnight and `day` is 0 today / 1 tomorrow; `hist` needs at least 2 samples per cluster and is empty otherwise. Fixed terminal departures remain terminal departures, not stop passage times.

**Error codes** (body `{"e":"<code>"}`):

| HTTP | `e` | Meaning |
| --- | --- | --- |
| 400 | `bad_request` | validation failed (generic text only) |
| 401 | `auth` | missing, unknown or expired token |
| 403 | `blocked` / `consent` | device blocked / consent missing or outdated |
| 404 | `gone` | the device has no active trip (also returned for anything not owned) |
| 404 | `line` | unknown or inactive line |
| 404 | `not_found` | unknown merged stop, or a public learning/stop resource while learning is disabled |
| 413 / 415 | `too_large` / `media` | body size / content type |
| 422 | `area` | start fix outside the accepted area |
| 429 | `rate` / `quota` | rate limit / start quota (with `Retry-After`) |
| 503 | `capacity` / `maint` | global cap reached / kill switch (with `Retry-After`) |

`ping` outcomes that end the trip are **HTTP 200** with `"e"`: `timeout`, `abuse` (the trip no longer exists afterwards). The `idle` code is recognized by clients but no longer emitted.

**Report row (additive, D82/D83):**

```json
{"kind":"broken","area":null,"count":2,"created_age_s":120,"updated_age_s":10,"expires_in_s":1700}
```

No report id, no device id, no coordinates and no free text. `area` is a coarse ~150 m grid cell, not a position. `count` is the number of distinct devices that reported the target, capped at 5, not a vote count. An empty `r` array is always present when reports are enabled; when the kill switch is off the array is empty so clients clear stale chips. `waiting` and `blocked` require `area`; `broken` and `full` forbid it. The client computes the cell on-device. The server validates the id and its bbox and never accepts a coordinate or vehicle id from the client.

### 6.6 Domain engine (pure TypeScript)

**State (in memory, owned by `state/`):**

```ts
interface Trip { // one per device, keyed by deviceId; never serialised, never logged
  deviceId: string;
  lineId: number;
  vehicleId: number | null;
  startedAtMs: number;
  lastSeenAtMs: number | null;
  seq: number;
  lat: number;
  lng: number;
  speedMps: number;
  heading: number | null;
  accuracyM: number;
  batteryPct: number;
  charging: boolean;
  role: "L" | "F" | "W";
  movingTicks: number;
  stillTicks: number;
  coherenceFail: number;
  strikes: number;
  ledS: number;
  offRoute: boolean;
}
interface Vehicle {
  id: number;
  lineId: number;
  lat: number;
  lng: number;
  heading: number | null;
  speedMps: number;
  fixAtMs: number;
  leaderDeviceId: string | null;
  nextLeaderDeviceId: string | null;
  lastElectAtMs: number;
  updatedAtMs: number;
}
interface Report { // one active target per line; never serialised raw, never persisted
  kind: "waiting" | "full" | "broken" | "blocked";
  lineId: number;
  areaId: string | null; // coarse ~150 m cell; waiting/blocked only
  createdAtMs: number;
  updatedAtMs: number;
  expiresAtMs: number;
  reporters: Set<string>; // PRIVACY: distinct device ids, memory only
}
```

**Concurrency:** engine functions are **synchronous** and never `await`. JavaScript's single thread then guarantees that each ping or tick is atomic with respect to all others, so no locks are needed. Anything async (device lookup, consent check) happens before or after the call, never inside it.

**Helpers:** `distM` (haversine), `predict(lat,lng,speed,heading,dtS)` dead reckoning (equirectangular, fine at city scale):

```
lat2 = lat + (v*dt*cos(h)) / 111320
lng2 = lng + (v*dt*sin(h)) / (111320*cos(lat))     // h in radians clockwise from north; if heading is null keep lat/lng and widen tolerance by v*dt
```

`distToPolylineM(point, polyline)` for the optional route check (routes are small, <= ~1000 points; a linear scan is enough). No PostGIS needed.

**`startTrip(deviceId, line, fix, now)`**: preconditions already checked by the handler (kill switch, blocklist, consent). Engine checks: line exists and is active (from loaded data), fix inside bbox and plausible, global `max_active_trips`, per-device starts/hour (or resume budget). Ends any existing trip of the device (erasing its fix), creates a trip with role `W`, returns `{r:"W", n:waiting_interval_s}` or an error code.

**`applyPing(deviceId, fix, now)`** (normative order):

1. **Trip lookup:** none for this device -> `gone`.
2. **Sequence:** `seq <= trip.seq` -> duplicate/out of order: return current instruction unchanged.
3. **Rate limit:** `now - lastSeenAt < min_ping_interval_s` -> ignore fix (no strike), return current instruction. (Web position streams run faster than the instructed interval; striking here ended legitimate trips in seconds (D29).)
4. **Validate:** finite numbers; lat/lng in bbox; `acc <= accuracy_max_m`; `0 <= spd <= speed_max_mps`; heading null or 0..359; battery 0..100. Invalid -> `strikes += 1`, ignore fix, return instruction. `strikes >= strikes_to_end` -> end trip (`abuse`).
5. **Teleport:** implied speed vs stored fix `> teleport_speed_mps` and distance `> teleport_min_m` -> strike, ignore.
6. **Route check** (only if the line has a route): distance to route `> route_max_dist_m` -> `offRoute = true`: store fix, **do not attach or publish**, no strike (detours exist).
7. **Store** fix on trip: `seq`, `lastSeenAt = now`, battery, charging; update `movingTicks` (moving if `spd >= moving_speed_mps`) and `stillTicks` (still if `spd < 0.5`).
8. **Attach:**
   - Not attached: find nearest vehicle of same line whose predicted position (dead-reckoned from last fix by `age = now - fixAt`, capped at 60 s) is within `tol(age) = min(attach_tol_max_m, attach_base_tol_m + attach_speed_factor * speed * age)`. Found -> attach (rider may board while bus stopped).
   - Else if `movingTicks >= moving_ticks_to_publish` -> **create** vehicle at this fix and attach (this trip becomes leader).
   - Else stay **Waiting** (`W`): user may have pressed "start" at the stop; never publish a stopped lone trip as a bus.
   - Attached: coherence check vs predicted vehicle position; failure -> `coherenceFail += 1`, success -> reset; `>= coherence_fails_to_detach` -> detach (becomes Waiting; may re-attach or create next fix). A detached slow trip (walking) never creates a vehicle (needs `movingTicks`).
9. **Update vehicle** if this fix is newer than `fixAt`: position, speed, heading, `fixAt = now`, `updatedAt = now`, emit `VehicleUpdated`.
10. **Role and interval:**
    - Waiting -> `{"r":"W","n":waiting_interval_s}`.
    - `vehicle.leaderDeviceId === me` -> `L`; interval `leader_interval_moving_s`, or `leader_interval_still_s` if `stillTicks >= 2`.
    - `vehicle.nextLeaderDeviceId === me` -> respond `L`; **if** `fix.role === "L"` then `leaderDeviceId = me; nextLeaderDeviceId = null` (**phase 2**).
    - else `F`; interval `follower_interval_s +/- random(follower_jitter_s)`.
    - Vehicle with **no** leader (new or gone): first attached trip becomes leader immediately.
11. Optionally set `"a":1` when slow-speed (walking) persists >= 15 min (RF16). `fix.role` is only an acknowledgement for hand-over; never grants anything.

**`endTrip(deviceId, reason)`**: remove the trip (its fix is gone with it), detach from the vehicle, emit `TripEnded` (no ids), delete the vehicle if no member remains.

**`tick(now)`** (every `tick_period_s`; never overlaps; expires reports even when there are no trips or vehicles):

0. **Prune reports:** drop every report whose `expiresAtMs <= now` and mark its line as changed, so a report can expire on a line with no live vehicle.
1. **End** trips: `now - lastSeenAt > trip_timeout_s` -> `timeout`; `now - startedAt > trip_max_s` -> `max_duration`.
2. **Per vehicle:** members = trips attached with `lastSeenAt > now - member_alive_s`; none -> remove the vehicle. `leaderAlive` = leader is a member and `lastSeenAt > now - leader_dead_after_s`. If not alive -> `next = best(members)` (clear the leader). Else if `now - lastElectAt >= reelect_every_s` -> `cand = best(members)`; if `cand !== leader` -> `next = cand`; `lastElectAt = now`. Add `tick_period_s` to the leader's `ledS`.
3. **Per line** with changes since the last emit (a vehicle updated, removed, or count changed): build the snapshot (vehicles with `now - fixAt <= publish_ttl_s`) and hand it to the WebSocket hub and the snapshot cache. `best(members)` = eligible members (battery >= `leader_min_battery`, or only member) ordered by: charging first, higher battery, lower `ledS`, older `startedAt`.

**Snapshot format** (REST and WebSocket):
`{"t":<epoch_s>,"v":[[id, lat5, lng5, heading, kmh, min(n,3), age_s],...],"r":[...]}`.
Coordinates rounded to 5 decimals (about 1.1 m). `n` is the member count **capped at 3**. The `r` array carries passenger reports (D82/D83): kind, coarse area cell, distinct count, ages and remaining TTL. No device ids, trip ids, battery, exact counts or exact report positions ever leave the server.

### 6.7 In-memory state and capacity

- Structures: `tripsByDevice: Map`, `vehiclesById: Map`, `vehiclesByLine: Map<lineId, Set>`, `reportsByLine: Map<lineId, Map>`, rate-limit buckets (pruned on tick), device cache (token hash -> device, TTL 60 s, bounded LRU), snapshot cache per line.
- A trip is well under 1 KB; 300 trips plus buffers is a few MB. The WebSocket hub dominates memory (per-connection buffers); caps in §6.3 bound it.
- **Restart behaviour (D18, KL6):** state is lost. Clients that get `404 gone` on ping while a trip is active call `POST /v1/trip` with `"resume":true` and the latest fix (no consent prompt: consent is already recorded; if the token is unknown they re-register and re-post the stored consent version). Viewers reconnect with backoff and jitter. SIGTERM triggers graceful shutdown: stop accepting, send `{"bye":"restart"}` on sockets, close with 1012, exit.
- A `StateStore` seam isolates this so a Redis implementation can be added later (YAGNI until needed).

### 6.8 WebSocket stream (`GET /v1/stream`)

- Public, read-only. Origin header checked against `ALLOWED_ORIGINS` for browsers.
- Client messages (schema-validated, max 128 bytes, max 10 per minute): `{"op":"sub","line":7}` (replaces any previous subscription; one line per connection) and `{"op":"unsub"}`. Anything else closes the socket.
- Server messages: on subscribe, immediately the current snapshot; afterwards on change `{"l":7,"t":<epoch_s>,"v":[...],"r":[...]}` (full snapshot for that line, including reports when enabled); `{"bye":"restart"}` before shutdown. The `r` array is always present; an empty array clears the client list.
- Server sends a protocol ping every 25 s (Cloudflare idle timeouts, VERIFY) and closes sockets without a pong in 60 s.
- Caps: `ws_max_connections` global, `ws_max_per_ip` (with CGNAT in mind: finite but generous). Backpressure: if a socket's send buffer is large, close it; the client falls back to polling the cached snapshot.
- No tokens or device ids on this channel. Reports are public and carry no identity.

### 6.9 Security controls implemented in the server (details in §12)

- **Middleware order:** request id -> secure headers -> client IP resolution -> body limit and content-type -> rate limit -> auth (if required) -> schema validation -> handler -> error handler.
- **Client IP:** from the socket; `CF-Connecting-IP` is trusted **only** when `TRUST_CLOUDFLARE=true`, which requires the API to be unpublished with only the tunnel on its internal edge network. IPs are used for in-memory rate-limit buckets and **never stored or logged**.
- **Tokens:** generated with the platform CSPRNG (`crypto.getRandomValues`, 32 bytes), prefix `bm1_`, only the SHA-256 hash is stored, lookups by hash, 30-day sliding expiry, `last_seen_at` written at most once per 6 h, revocation evicts the cache.
- **Registration abuse:** per-IP and global limits (finite but CGNAT-aware), Cloudflare Turnstile on the web client when abuse appears, Play Integrity attestation as a later hardening **[L]**.
- **Passenger reports (D82/D83):** auth required. The client reads location once, converts it to a coarse ~150 m cell on-device, and sends only the cell id; exact coordinates never reach the server. The server validates the id and that its center is inside the served bbox. The client never sends a vehicle id. Per-device and per-IP limits plus per-line/global caps bound abuse. There is no free text. Reports are in memory only, never logged with the cell, and `DELETE /v1/me` clears the device from reporter sets. A one-time in-app notice and the OS permission gate the first location read; legal review must confirm whether a server consent record is required before release.
- **Deno permissions** (VERIFY exact flags): `--allow-net=<bind addr>,<db host:port>`, `--allow-env=<listed vars>`, `--allow-read=<DATA_DIR>`; **no** `--allow-write`, `--allow-run`, `--allow-ffi`, `--allow-sys`.
- **Errors:** one global handler returns generic codes; details go to the protected log without personal data.
- **Logging:** structured JSON; a `Log` wrapper with no API that accepts coordinates, tokens or device ids; request logs contain method, route template, status, duration, request id only.

### 6.10 Background jobs (in-process)

| Job | Schedule | Does |
| --- | --- | --- |
| `tick` | every `tick_period_s` (5 s) | §6.6; guarded against overlap |
| `configRefresh` | every 30 s | reload `app_config` (kill switch, limits) |
| `devicePurge` | daily ~03:30 America/Sao_Paulo | delete devices past `expires_at` (cascades consents/blocks) |
| `dbHealth` | every 10 s | cheap `select 1`; marks readiness |
| `metrics` | continuous | counters on the localhost-only listener |

### 6.11 Capacity (VPS)

Pings are small (< 1 KB) and infrequent per phone; a single Deno process comfortably handles thousands of requests per second, far above the alpha's tens. The binding limits are WebSocket connections (RAM, file descriptors: raise `LimitNOFILE`) and the owner's bandwidth. Watch CPU, RAM, connections and DB latency weekly (§18).

### 6.12 Backend tests: see §12.6 and §15.2.

---

## 7. Static data (lines, schedules, routes)

### 7.1 Source of truth and pipeline

- **The repo is the source of truth.** Humans edit `data/lines/*.json` (one file per line) and `data/routes/<code>.geojson`. A Deno tool validates and builds:
  1. `build/lines.<hash>.json` - all lines + timetables (immutable, content-hashed name).
  2. `build/routes/<code>.<hash>.json` (and `<code>-return.<hash>.json` for the return shape) - encoded polyline (precision 5) per line/direction with recorded geometry. Manifest `routes` keeps `<code>` for the go/fallback shape and adds `<code>-return` for the return shape; single-code readers resolve `<code>`.
  3. `build/manifest.json` - `{ "data_version": "...", "lines": "lines.<hash>.json", "routes": {"<code>": "routes/<code>.<hash>.json", "<code>-return": "routes/<code>-return.<hash>.json"}, "generated_at": "..." }`.
  4. `build/config.json` - remote flags: `{ "min_app_version": "0.1.0", "maintenance": false, "message_pt": "", "consent_version": 2, "tile_url": "https://tile.openstreetmap.org/{z}/{x}/{y}.png" }`.
  5. A **server data bundle** (the same lines JSON and route files) deployed with the API release to `DATA_DIR`; the API loads it at boot and on `SIGHUP`.
- Build output is deployed to GitHub Pages (which sets its own cache headers with ETag revalidation): hashed files (`lines.<hash>.json`, `routes/*.<hash>.json`) are immutable by name; the app fetches `manifest.json` at most once per day (conditional GET) and downloads a new `lines.<hash>.json` only if the name changed.
- The app **bundles** the latest `lines.json` + `manifest.json` as assets (first run works offline). At runtime it fetches `manifest.json` at most once per day (conditional GET), downloads a new `lines.<hash>.json` only if the name changed, and swaps it atomically.

### 7.2 `data/lines/<code>.json` schema (v1)

```json
{
  "schema": 1,
  "id": 1,
  "code": "aroeira-cohab",
  "short": "AC",
  "name": "Aroeira / Cohab",
  "terminals": ["Aroeira", "Cohab"],
  "area_tags": ["Aroeira", "Cohab"],
  "is_active": true,
  "pilot": true,
  "schedules": [
    { "day_type": "weekday", "origin": "Aroeira", "times": ["05:30", "06:10"] },
    { "day_type": "saturday", "origin": "Aroeira", "times": ["06:00"] },
    { "day_type": "sunday_holiday", "origin": "Aroeira", "times": ["07:00"] }
  ],
  "source_ids": ["onibus-online"],
  "verified_at": null
}
```

Rules: `id` is a stable smallint, **never reused**; `code` is an immutable slug (`^[a-z0-9-]{2,40}$`); removing a line = `is_active:false`; times are `HH:MM` 24 h, ascending, unique; `day_type ∈ {weekday, saturday, sunday_holiday}`; `short` <= 3 chars (badge), unique across lines. `pilot` is the per-line live-capability switch: every active line sets it true, enabling trip sharing, the live map, passenger reports and personal arrival; an inactive line keeps it false and remains timetable-only. File budget: all lines <= 100 KB raw (≈ 10-15 KB compressed). `data/sources.md` lists every source with URL, retrieval date and licence/permission status.

### 7.3 Validation (CI-enforced)

JSON Schema validation, unique ids/codes/shorts, sorted times, UTF-8, size budget, no unknown keys, every `source_ids` entry exists.

### 7.4 Route geometry [A\*]

- Pilot-line route traces come from the **owner's own recorded rides** (Phase 0) or manual tracing - never from scraping Moovit.
- Tool: GPX/GeoJSON -> simplify (Douglas-Peucker ≈ 5 m) -> encoded polyline for the app, the route file loaded by the server (no database table).
- Each route file <= ~8 KB. Fetched lazily when a line screen opens; cached on disk.

### 7.5 Acquiring timetable data (care rules)

- Transcribe **manually** and sparingly from the public sources listed in the report (operator site, onibus.online, horariodeonibus.net). No aggressive automation, honour each site's terms and `robots.txt`.
- **Do not scrape Moovit** (terms of use); look at it manually only to cross-check names.
- Mark everything "best effort / unofficial" in the UI; keep `verified_at` null until confirmed by the operator or a rider.
- Contact the operator/Secretaria de Mobilidade in parallel (report §12.2); keep correspondence out of the repo if it contains personal data.
- If the owner later publishes compiled data, choose a licence (open question §19.2).

---

## 8. Client specification (Flutter)

### 8.1 Targets and versions

- Flutter **latest stable at M0**; pin it (`.fvmrc` or CI `flutter-version`) and write it in README. Dart 3 (sealed classes, records, pattern matching).
- Android: `minSdk` = Flutter's current default (VERIFY; >= API 24 likely), `targetSdk` = Play's current requirement (VERIFY at release). Build **AAB** for Play and **per-ABI split APKs** for direct tests.
- Web: `flutter build web --release` (+ `--wasm` if S4 proves it smaller/faster); PWA manifest + icons.
- iOS native: **not built** (D-report). iOS users use the PWA.

### 8.2 Package allow-list (anything else needs an ADR)

| Purpose | Package | Notes |
| --- | --- | --- |
| State | `flutter_riverpod` | plain providers, **no code generation** |
| Routing | `go_router` | flat routes, no shell route needed |
| HTTP | `http` (dart-lang) with an `IOClient` on a shared, keep-alive `HttpClient` | REST calls to our API (§11.2). On web the browser client is used. |
| WebSocket | `web_socket_channel` (dart-lang) | live stream (§8.8) |
| Map (2D default) | `flutter_map` (>= 8.2.0), `latlong2` | raster tiles + built-in cache (capped) |
| 3D map renderer | `maplibre` 0.4.0 (exact pin) | FFI on native, JS interop on web; opt-in 3D mode only (D147, D148) |
| Offline pack storage | `path_provider` 2.1.6 (direct) | native-only archive path in the app support dir (D154) |
| Vendored web map assets | maplibre-gl 6.20.0 (mjs, worker, css), pmtiles 4.5.0 JS, Noto Sans Regular glyphs 0-255 | committed under `app/web/maps/`, own-origin only, no CDN; hashes in `app/web/maps/vendor/NOTICE.md` and `app/web/maps/fonts/NOTICE.md` (D150, D151) |
| Location | `geolocator` | foreground-service config on Android; `isMocked` |
| Battery | `battery_plus` | level + charging only |
| Prefs | `shared_preferences` | tiny key/values (consent version, device token, theme, data version) |
| Wake lock (web/iOS/Android trip toggle) | `wakelock_plus` | generalized to `app/lib/platform/screen_wake.dart`; web defaults on and stays toggleable; Android uses `FLAG_KEEP_SCREEN_ON` with no `WAKE_LOCK` permission or new dependency (D117) |
| Links | `url_launcher` | open policy URL / mail |
| Material widgets | `material_ui` | official Flutter Material implementation, BSD-3-Clause; direct because Flutter 3.50 deprecates `package:flutter/material.dart`; already resolved at the same version and sha256 transitively, so no new supply-chain bytes (D129) |
| Notifications permission | `permission_handler` (notification permission only, best-effort request at share time; injects no manifest permissions) | approved by ADR 2026-10-10 |
| Polyline decode | tiny pure-Dart function (about 25 lines) | no package |
| Tests | `flutter_test`, `mocktail` | |

**Forbidden:** any backend-as-a-service SDK (including `supabase_flutter`), Firebase/FCM/Crashlytics/Analytics, Google Maps SDK, ad SDKs, any telemetry SDK, local DBs (Drift/Isar/ObjectBox, not needed in alpha), `permission_handler` (except the notification-only use approved by ADR 2026-10-10), `build_runner` code-gen, `freezed`, large icon/font packages (use system font + Material icons with tree-shaking).

### 8.3 Project layout (feature-first, layered; Dart files <= ~300 lines)

```
app/lib/
  main.dart (bootstrap only)
  app/ (app.dart, router.dart, theme/, strings_pt.dart)
  core/{config/, errors/, logging/, net/, geo/, time/}
  data/{static_data/, api/, realtime/, prefs/}
  domain/{models/, trip/}   # pure Dart, no Flutter imports
  features/{home/, line/, trip/, settings/, system/}
  platform/{android/, web/}
app/test/, app/integration_test/
server/ data/ tools/ docs/ .github/workflows/
```
Rules: `domain/` never imports Flutter or networking code; `features/*` talk to `data/*` only through Riverpod providers; UI widgets contain no business logic. One public class per file when large.

### 8.4 App bootstrap (performance-critical)

1. `main()` -> `runApp(ProviderScope(child: App()))` immediately; native splash only (no Flutter splash screen).
2. Home renders from **bundled** static data on the first frame.
3. After the first frame (`WidgetsBinding.addPostFrameCallback`): create the API client and load the stored device token if any (**no registration at startup**), then in idle time fetch `config.json` + `manifest.json`. **No network call may block rendering.**
4. If `config.json` says `maintenance:true` or `min_app_version` > current -> show system screen (S13). If the fetch fails -> ignore silently (use last known/bundled).

### 8.5 Trip state machine (pure Dart `TripReducer` - unit-test heavily)

```mermaid
stateDiagram-v2
  [*] --> Idle
  Idle --> Consent: tap Estou no onibus
  Consent --> Permissions: accepted
  Consent --> Idle: declined
  Permissions --> Starting: granted
  Permissions --> Idle: denied, show help
  Starting --> Active: trip started
  Starting --> Idle: error, show retry
  state Active {
    [*] --> Waiting
    Waiting --> Leader: server role L
    Waiting --> Follower: server role F
    Leader --> Follower: server role F
    Follower --> Leader: server role L
    Leader --> OfflineSaver: 3 failed sends or 120 s offline
    Follower --> OfflineSaver: 3 failed sends or 120 s offline
    Waiting --> OfflineSaver: 3 failed sends or 120 s offline
    OfflineSaver --> Waiting: send ok
  }
  Active --> Ending: Desci or server end or permission lost or max duration
  Ending --> Idle: end sent or best effort
```

State is a **sealed class**; transitions are a pure function `(state, event) -> (state, effects)`; effects (start service, call API, show notification) are executed by `TripController`. Only one trip at a time.

### 8.6 Location service and sampling policy (Android; Web uses the same policy with browser geolocation)

**Separation of concerns:** `LocationService` produces fixes; `SamplingPolicy` (pure) decides mode; `PingClient` sends. **Send each accepted fix immediately; keep one request in flight; coalesce (latest wins).**

| Mode | When | Location request | Send cadence |
| --- | --- | --- | --- |
| `waiting` | role `W` | high accuracy, ~5 s | every fix (~5 s) |
| `leaderMoving` | role `L`, moving | high accuracy, ~5 s interval | server `n` (~5 s) |
| `leaderStill` | role `L`, still >= 60 s | high accuracy, ~5 s | server `n` (~5 s) |
| `follower` | role `F` | high accuracy, ~5 s interval | server `n` (~5 s) |
| `offlineSaver` | 3 failed sends or no success for 120 s | low-power ~45 s, no uploads except **probes** (30 -> 60 -> 120 s, jitter) | probe only |
| `paused` | permission revoked / location services off / mock detected | low-power foreground service kept, ~45 s | none; show banner (see below) |

Rules:

- Change mode only on a role/state change, with **hysteresis on downgrades** (no stream recreation < 30 s when slowing down; 60 s while the last accepted fix is degraded >= 40 m so the stream does not churn during brief coarse patches; offline saver and paused keep the 30 s guard). Upgrades to a faster cadence apply immediately (D59, D60). All active reporting roles now request high accuracy for the whole trip (D121); there is no medium-to-high role accuracy upgrade anymore, but `waiting -> leaderMoving` still bypasses hysteresis as a role/cadence rule (both are high accuracy).
- **Drop** a fix if: `isMocked` (VERIFY), accuracy > 60 m, outside the bbox, timestamp older than 20 s, instantaneous speed > 25 m/s, or a jump > 200 m at implied speed > 30 m/s from the last good fix. (Server re-checks everything.) The last good fix stays the viewer/revive baseline; the send-time teleport check compares against the last server-acknowledged fix, seeded with the trip start fix, so accepted but unsent fixes cannot accumulate into a server strike (D126).
- Round before sending: lat/lng to 5 decimals, speed to 0.1 m/s, battery to 5 % steps. Heading null under 0.5 m/s (bearings need motion, D66).
- `seq` increments per **accepted fix** (not per attempt).
- Start anchors on the first fix <= 30 m arriving inside the 60 s GPS window, else the best-seen accepted fix (D65).
- Never queue history. If offline, keep only the **latest** fix. After reconnect send the latest only.
- Android GNSS quality (D68/D69): satellites in view/in fix plus mean SNR stream on `pontual/gnss_quality` while a trip listens. No coordinates cross it. Trip screen shows satellite count next to a weak/missing GPS tile; signal never gates a fix. True HDOP via NMEA stays future work.

**Android foreground service:**

- Permissions (merged manifest must contain exactly these location/FGS ones): `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, plus `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (owner order D61, trip foreground service only). **Not allowed:** `ACCESS_BACKGROUND_LOCATION`, `RECEIVE_BOOT_COMPLETED`, `WAKE_LOCK` unless a spike proves it is indispensable (wake locks cost battery). Audit the **merged** manifest in CI and strip stray plugin permissions with `tools:node="remove"`.
- Service type `location`; start it **only from the visible activity after a user tap** (Android 12+ forbids starting foreground services from the background).
- Persistent notification: title "Compartilhando viagem - {linha}", text "Toque para abrir ou encerrar". Include an "Encerrar" action if the plugin supports it; otherwise tapping opens the trip screen where "Desci" is one tap.
- **Swiping the app from recents ends the trip** (service stops; server times out in <= 10 min, usually sooner via no-ping end). Document this in the Help text.
- Doze/OEM battery killers: a moving bus rarely enters Doze, but some OEMs kill background work aggressively. While a trip is offline the trip screen shows a "Manter ativo" card (D61) that fires the system battery-exemption dialog **only from that user tap**, never at startup and never automatically. The help text still documents the manual "Sem restrições" path for devices where the dialog is not enough.

**Permission denied / revoked mid-trip:** stop stream, send `DELETE /v1/trip` best-effort, show S07 (with "Abrir ajustes"). **Approximate-only grant:** fail fast with `imprecise` and the Precise-location card at start (D67); mid-trip downgrades are caught by supervision rounds with the same card, sends held, no client auto-end (D71). **GPS toggled off:** `paused` + banner "Ative a localização"; auto-resume when it returns; if > 5 min paused -> end trip. **Mock location detected:** drop fixes, show "Localização simulada detectada - desative para compartilhar".

### 8.7 Ping client (`PingClient`)

- Calls `BusApi.ping(...)` (`POST /v1/trip/ping`) with `Authorization: Bearer <token>` through a **single persistent HTTP client** (keep-alive, §11.2), timeout 8 s.
- Success: apply `{r, n, e, a}`: update role/mode, schedule the next send `n` seconds after the **last send** (not after the response). Handle `e`: `timeout`/`idle`/`abuse` end the trip locally with the matching message; `a:1` shows the "Você ainda está no ônibus?" prompt.
- Failure classification:
  - network (timeout/DNS/TLS) -> count the failure, back off;
  - `401 auth` -> re-register once (`POST /v1/devices`), re-post the locally stored consent version, retry once; if it fails again, stop with a generic error;
  - `404 gone` while a trip is active (server restarted) -> `POST /v1/trip` with `"resume":true` and the latest fix (at most 3 attempts), otherwise end the trip locally;
  - `403 consent` -> re-run the consent flow; `403 blocked` -> end the trip with the "abuse" message;
  - `429`/`503` -> back off honouring `Retry-After`;
  - other `4xx` -> stop with a generic error (likely an outdated app).
- Backoff (only for connectivity failures): 5 s -> 10 s -> 20 s -> 40 s -> cap 60 s, **+/- 20 % jitter**, reset on success. Never retry a fix older than the newest one.

### 8.8 Vehicle repository (viewer)

1. On entering a line screen: show cached last-known vehicles instantly (if < 2 min old) and call `GET /v1/lines/{id}/vehicles` with `If-None-Match` (a `304` costs almost nothing).
2. Open the WebSocket `/v1/stream` and send `{"op":"sub","line":<id>}`. The server replies with the current snapshot, then a message per change. Each message replaces the line's vehicle list (full snapshots).
3. **Watchdog:** if the line has >= 1 vehicle and no message for 45 s, refetch the snapshot and reconnect the socket if it is closed. If the socket is down for > 30 s, **fall back to polling** the snapshot every 20 s (ETag) and stop polling when the socket returns. Reconnect backoff 1, 2, 4, 8, 15, 30 s with jitter. On `{"bye":"restart"}` reconnect after a random 1-10 s.
4. On app `paused` (background) or leaving the screen: **close the socket and stop polling**. On `resumed`: snapshot + reconnect.
5. Marker ages are computed locally: `ageNow = ageFromServer + (monotonicNow - receivedAt)`. Never use the device wall clock.
6. A vehicle absent from the newest snapshot is removed (fade out <= 300 ms).
7. Viewers never register or send a token.
8. While a trip is active, the line screen reuses `TripController`'s latest accepted in-memory fix for the viewer dot instead of a second foreground GPS read. Reuse requires a fix no older than 2 minutes, newer than the current viewer fix, and within the viewer accuracy gate (120 m native, 200 m web); otherwise the existing direct one-shot path and 60 s refresh run unchanged. No new timer, stream, permission or coordinate sending.

### 8.9 Map specification

- **Dual mode (D147):** the line screen defaults to 2D `flutter_map`; 3D MapLibre is opt-in via a 48 dp `2D`/`3D` switch persisted as `map_mode_v1` (absence means 2D). Only one engine is mounted at a time: switching disposes the other, 3D is created lazily and paused while hidden, and web loads it as a deferred import. Both modes share the same inputs (vehicles, stops, route, viewer, personal stop, selected key, theme).
- **2D default:** `flutter_map` with a `TileSource` abstraction: `OsmTileSource` (default, alpha) and room for `SelfHostedTileSource`/`KeyedTileSource` later (URL from `config.json`; no API keys in the repo).
- **OSM policy compliance (MUST):** set `userAgentPackageName`; show the visible attribution "© OpenStreetMap contributors" (tappable); **never bulk-download or pre-fetch** regions; keep the cache enabled; one tile layer; no multi-subdomain tricks.
- **Cap the 2D built-in cache** (default soft limit is 1 GB): set ≈ **50 MB** (VERIFY the `BuiltInMapCachingProvider` configuration API); on web rely on the browser HTTP cache.
- **3D renderer (D148):** `maplibre` 0.4.0 exact pin, FFI on native and JS interop on web. Both platforms read the same self-hosted Protomaps PMTiles by HTTP range requests from our own host. No terrain, satellite, Google 3D tiles, Mapbox or MapTiler.
- **Styles and extrusion (D149):** `app/assets/map/protomaps-light.json` / `protomaps-dark.json` (MapLibre v8, Protomaps v4 schema) carry POIs, street labels and landuse detail. `buildings-3d` is a `fill-extrusion` layer at minzoom 15 using `coalesce(get height, 5)` (5 m fallback when OSM height is missing); the flat `buildings` fill stays for the 2D-style look.
- **Glyphs (D151):** Noto Sans Regular 0-255, 76,044 B PBF under `app/web/maps/fonts/`, OFL, sha256 `62c6d49b15fa836eb6aa45e259c7ca6762f44b011b09e47776efbe4a6db1b397`. Web resolves glyphs relative to the app origin; native reads them from our own host. No font CDN.
- **Web vendor (D150):** maplibre-gl 6.20.0 (mjs, worker, css) and pmtiles 4.5.0 JS under `app/web/maps/vendor/` with pinned SHA-256 hashes; `window.flutterMapLibre` points at these local paths. No CDN at runtime (see §8.12).
- **Offline pack (D154, D159):** optional native-only PMTiles copy in app support `maps/sao_mateus.pmtiles`, rebuilt from the newest Protomaps build on every static deploy (size moves between deploys; settings shows the served total once known, ~41,6 MB estimate before that). `.part` resume with `If-Range` on HTTP 206, promotion only on served-total match plus `PMTiles` magic, delete (including the validator sidecar) falling back to range reads. Web hides the setting and keeps range reads. A download takes effect on the next 3D mount.
- **Buildings overlay (D157):** optional Microsoft GlobalMLBuildingFootprints `buildings.pmtiles` (22,772,988 B, 161,592 footprints, CDLA-Permissive-2.0) from our own host via a `buildings` vector source (`pmtiles://{BUILDINGS_URL}`, overridable with `MAP3D_BUILDINGS_URL`). `buildings-3d` reads it with the same 5 m height fallback. Static upload is a release prerequisite; without the overlay the base map and OSM extrusion keep working. No third-party host.
- **Attribution:** show the tappable "© OpenStreetMap contributors" chip in both modes; when the Microsoft overlay is active in 3D also show "Edificios: (c) Microsoft e contribuidores (CDLA-Permissive-2.0)".
- **Camera and tilt:** initial centre São Mateus city; `minZoom 12`, `maxZoom 17` (data saver 16; no zoom >= 18), camera constrained to the service-area bounds in both modes. 2D uses `retinaMode` **off** (4× fewer bytes; accept slightly softer tiles) and pan + pinch only (no rotation/fling tricks that cause tile churn). In 3D the tilt control appears at zoom >= 15, pitch is 0 to 45 degrees, rotation is disabled, and there is no compass; reduced motion jumps instead of animating, and data saver forces pitch 0 and hides the tilt control.
- Rendering: wrap the map in `RepaintBoundary`; markers are lightweight widgets (circle + arrow via `CustomPainter` or `Icon`), **max ~20 markers**; no per-frame animation: tween marker position once per update over <= 800 ms (skipped when `MediaQuery.disableAnimations`).
- Dark theme: keep standard 2D tiles (no colour filters - they cost GPU); dim UI chrome only.
- Tiles and PMTiles byte ranges are the largest viewing data cost. Defaults: limit zoom range, no retina, keep the 2D cache, no prefetch, and never fetch a whole archive when ranges work (the offline pack is an explicit rider download).

### 8.10 Static data repository

`StaticDataRepository` exposes `Stream<LinesData>`; loads bundled asset -> overlays cached remote copy -> conditional-GET manifest (<= 1/day, only on Wi-Fi _or_ mobile, tiny) -> atomic swap of file in app documents dir. Validates schema version; on any parse error keeps the previous copy.

### 8.11 Local storage

`shared_preferences` only: `consent_version_accepted`, `device_token` and `token_exp` (opaque credential, no PII), `theme_mode`, `data_version`, `last_manifest_etag`, `help_card_seen`. **Never** store coordinates, trip history or any trip identifier beyond the active trip's in-memory state. Android `allowBackup="false"` and `dataExtractionRules` excluding everything (prevents the token from being cloned through cloud backup).

### 8.12 Web/PWA specifics

- Same code; `kIsWeb` branches isolated in `platform/web/`.
- Sharing allowed only in **foreground**: request geolocation on tap; hold a **Screen Wake Lock** during a trip when the rider leaves it on (web defaults on and is toggleable; Android uses `FLAG_KEEP_SCREEN_ON` and defaults off so sharing continues with the screen off and the phone locked), battery cost: screen stays on - tell the user to lower brightness; if unsupported show text. The toggle can release the web wake lock while the banner stays honest (tab must stay open and visible).
- Banner (always visible during a web trip): "Mantenha esta tela aberta e o celular desbloqueado." Pause/stop on `visibilitychange` hidden for > 60 s.
- On visible after a hidden period, re-request the wake lock, request one high-accuracy one-shot, restart a dead/silent position stream, and let the accepted fix use normal ping pacing. Drop a queued fix already stale by delivery. Best-effort recovery, never background coverage.
- If the hide lasted at least the server timeout (10 min default), show the first `gone` as an explicit timeout end instead of reviving with a stale fix. A shorter gap keeps the one-time revive path for a server restart or lost record. The client never ends the trip on its own.
- iOS: show a one-time "Adicionar à Tela de Início" hint (Safari share sheet) for a better PWA experience.
- Service worker/offline shell: VERIFY the current Flutter default behaviour (S4). If the generated service worker is unavailable or unreliable, ship a minimal custom one that caches the app shell and `lines.<hash>.json` only (never API responses, never tiles).
- Map on web: maplibre-gl 6.20.0 (mjs, worker, css) and pmtiles 4.5.0 JS are vendored under `app/web/maps/vendor/` with pinned SHA-256 hashes (`NOTICE.md`); glyphs are the vendored Noto Sans Regular 0-255 PBF under `app/web/maps/fonts/` (`NOTICE.md`, OFL). `window.flutterMapLibre` points at these local paths, and the 3D engine is a deferred import. No CDN or third-party font/tile host at runtime (D150, D151).
- Security headers via Cloudflare Pages `_headers` (§12.5).

---

## 9. UI specification (every screen)

### 9.1 Design principles

1. **One-handed, glanceable, calm.** Few controls per screen; the primary action is always reachable with the thumb (bottom area).
2. **Instant.** Every screen paints from local data first; network results fill in. No full-screen spinners on cached content.
3. **Honest.** Always say what is live vs. timetable, how old a position is, and that timetables are unofficial.
4. **Cheap.** No images, no custom fonts, no Lottie, no gradients/blur, minimal shadows, minimal animation (respect "reduce motion").
5. **Accessible by default** (§9.4).

### 9.2 Design tokens

- Material 3. `ColorScheme.fromSeed(seedColor: 0xFF0B6E4F)` (deep green) for light and dark; allow `ThemeMode.system | light | dark`. Dark theme uses near-black surfaces (battery on OLED).
- Semantic colours: `live` green `#16A34A` (also paired with a **text label**, never colour alone), `stale` amber `#B45309`, `error` red per scheme.
- Typography: **system font only**, M3 text styles; never fix font sizes in px - use theme styles so 200 % text scale works.
- Spacing scale: 4 / 8 / 12 / 16 / 24 / 32. Corner radius 12 (cards), 20 (bottom sheets), full (chips/badges). Elevation 0-1.
- Touch targets >= 48×48 dp. Icons from the built-in Material set only (tree-shaken).
- Line badge: rounded rectangle, 40×28 dp, `short` text (<= 3 chars) on a colour derived deterministically from the line `id` (6-colour palette checked for contrast >= 4.5:1).
- All strings live in `app/lib/app/strings_pt.dart` as constants (pt-BR). No hard-coded text in widgets. Dates `dd/MM/yyyy`, times `HH:mm`, relative "há 12 s", "há 3 min".

### 9.3 Navigation map

```
Welcome (first run only)
  -> Home (Linhas) -> Line (tabs: Mapa | Horários) -> Share-trip sheet -> Trip (active)
        |                                                        -> Permission help / Consent
        -> Settings -> Privacy center -> Policy / Terms / Delete data
                    -> About & data sources
Global overlays: Offline banner · Maintenance screen · Update-required screen
```

`go_router` flat routes: `/welcome`, `/`, `/line/:id`, `/trip`, `/settings`, `/privacy`, `/privacy/policy`, `/privacy/terms`, `/about`, `/system`. The trip route cannot be popped by the system back button without confirmation while a trip is active (back minimises the app instead).

### 9.4 Accessibility rules (apply to all screens)

- Every interactive element has a `Semantics` label (pt-BR). Vehicles on the map are **also listed** below/over the map as text rows (TalkBack and low-vision users do not need the map).
- Contrast >= 4.5:1 text, >= 3:1 UI. State is never by colour alone (icon + text).
- Focus order follows visual order. Dialog titles announce. Live status text uses `liveRegion`.
- Respect reduce-motion and bold-text settings. Tested at 200 % text scale on a 360 dp-wide screen: no clipped or overlapping text (use `Flexible`/wrapping; lists scroll).

### 9.5 Screens

The full screen-by-screen spec (layouts, states, microcopy) lives in `docs/ui/UI_SPEC.md`. The condensed contract below lists each screen, its purpose and the behaviours that must hold.

#### S01 - Native splash

Native Android splash (theme background + launcher icon). No Flutter splash. Goal: first Flutter frame <= 2 s (mid), <= 3.5 s (low-end).

#### S02 - Welcome (first run only) `/welcome`

Explain in 20 s, no permissions yet. "Começar" stores `welcome_seen` -> Home. No location prompt. Static.

#### S03 - Home / Linhas `/`

Purpose: choose a line; see which have live vehicles. Lines from static data (instant). Live indicators from `GET /v1/live` (edge-cached): on open, on `resumed`, on pull-to-refresh (min 10 s); **no polling timer**. States: loading live info -> list without dots (no spinner); live failed -> inline retry; search empty -> "Nenhuma linha encontrada"; offline -> global banner; list still works. Tap tile -> S04; settings icon -> S10. `ListView.builder`, const-friendly items, fixed item extent. Place search filters locally.

#### S04 - Line screen, Mapa tab `/line/:id`

Purpose: see vehicles of this line; start sharing. Map (flutter_map), vehicle markers, status row (live/stale/no vehicles/connecting/offline), list rows as text alternative, primary "Estou no ônibus" button. Every active line is shareable; inactive lines hide the share button and show "Esta linha ainda não tem rastreamento ao vivo." Marker: circle + heading arrow; tooltip "Há N s". Leaving the screen closes the live stream. Status states in `docs/ui/UI_SPEC.md`.

#### S05 - Line screen, Horários tab

Timetable without live data. Day-type segmented control (default = today from local São Mateus date), origin selector, next departure highlighted, time chips grouped by hour, past times dimmed. Disclaimer "Horários não oficiais...". Empty state "Sem horários cadastrados para este dia." Never hits the network.

#### S06 - Share-trip sheet (consent) - modal bottom sheet

**Prominent disclosure + consent** (LGPD + Play policy). Shown before the first trip and whenever `consent_version` changes. Accept -> if no token, `POST /v1/devices`; then `POST /v1/consents {version}` (if offline, store acceptance locally and retry before starting); permission dialogs (S07); `POST /v1/trip`. No pre-ticked boxes; text versioned; sheet dismissible without side effects. Includes the lone-rider disclosure (KL2).

#### S07 - Permission education and denied states

Before system prompt (if not yet granted): explain location "enquanto estiver em uso", no "o tempo todo"; then (Android 13+) notification permission. Denied (can ask again): retry/cancel. Denied permanently: "Abrir ajustes". Notification denied: non-blocking note. Location services off: "Ative a localização do aparelho." Web: browser prompt pre-explained; if blocked, Safari/Chrome site settings instructions.

#### S08 - Trip screen (active) `/trip`

Purpose: show that sharing is on, big way out, health at a glance, cost almost nothing. No map, no animations. Status (liveRegion), elapsed time (ticker only while visible), connection, GPS, role (follower/leader), one-time help card for battery "Sem restrições". "Desci" -> immediate local end then best-effort `DELETE /v1/trip`. Web variant adds banner and wake-lock status. Prompt dialog (RF16): "Você ainda está no ônibus?" [Sim, continuar] [Desci]; shown after 15 min slow; no answer in 5 min -> end trip. States: waiting, leader, follower, offline saver, paused.

#### S09 - Trip ended

"Viagem encerrada. Obrigado por ajudar!" plus reason when automatic (idle, timeout/limit, permission, abuse, server maintenance). Button [Voltar às linhas]. No statistics, history or share button.

#### S10 - Settings `/settings`

List (no network): theme; privacy & data -> S11; about & data sources -> S12; help; contact (mailto); version + data version.

#### S11 - Privacy center `/privacy`

Bundled policy/terms (offline) with link to canonical web page. "O que coletamos" 6-line summary. "Apagar meus dados" -> confirmation -> `DELETE /v1/me`, discard local token, clear prefs, return to S02. If offline: honest error, no pretended success. "Revogar consentimento": ends any trip and clears local consent flag. Contact for data-subject requests (LGPD art. 18).

#### S12 - About and data sources `/about`

"App independente e não oficial. Não é da Viação São Gabriel nem da Prefeitura de São Mateus." Data sources list (from `data/sources.md`), OSM attribution with link, open-source licences (`showLicensePage`), repository link.

#### S13 - System screens (blocking)

Maintenance, update required, server unavailable. Timetables stay usable where applicable.

#### S14 - Offline banner (global, non-blocking)

Thin top banner "Sem conexão. Mostrando dados salvos." Appears after first failed request, disappears after next success. Never blocks input.

#### S15 - Sinalizações (passenger reports)

Purpose: let a passenger signal a short-lived, public condition without opening a chat, without a location prompt, and without pretending the report is verified. Entry points: line sheet "Sinalizar" ghost action plus a strip of at most two report chips and a `+N` overflow chip (on every active line); trip screen AppBar flag icon. Any viewer can use it; no trip or bus presence required. Stop dots (14 dp with a 22 dp ring) on every line map open the stop sheet at zoom 15+ for that stop by nearest-stop tap within 24 dp, listing each serving line with fixed terminal departure times, live predicted arrivals and, when available, the weekday-specific historical passage list (D124, D143, D145); below that zoom the dots stay visible but non-tappable because 48 dp hit boxes overlap. Reports still use the coarse ~150 m area and no stop picker (D83).

Report sheet: four closed options (`Ainda estou esperando`, `Ônibus lotado`, `Ônibus quebrado`, `Acesso bloqueado`). Waiting and blocked show a location card: app reads device location once, converts on-device to a coarse ~150 m cell, sends only the cell id. Exact coordinates never leave the device. First use shows a one-time notice before the OS permission prompt. Denied, blocked, services-off, imprecise (>150 m) and timeout states get a report-specific card with retry and, on Android, "Abrir ajustes". No free text, no photos, no confirm/deny votes.

Report rows: label, relative age, count that never exposes a single person as a number (`Alguém está esperando aqui`, `2 pessoas esperando`, `1 relato recente`, `2 pessoas relataram`). Detail sheet shows rounded distance to the area ("cerca de 100 m") when viewer location is known, or "Área aproximada de 150 m" otherwise. Waiting reports sort by distance when available. Incidents use the warning role; waiting stays neutral. Green reserved for live. Detail sheet can retract the device's own report; no "still true"/"resolved" actions.

States: no reports renders nothing; offline creation fails honestly and is not queued; `429` maps to a short wait message; kill switch hides entry points; a report that expires while the sheet is open shows `expired` and closes. 200 % text wraps chips and rows; icons never stand alone. Copy lives in `UiStrings`. Known alpha limits: reports are line-scoped; area is a ~150 m grid cell, not a stop or pin; no votes (TTL or retract). The local notice plus OS permission is not yet a server-recorded consent; legal review pending.

### 9.6 Notification (Android, trip active)

Title "Compartilhando viagem - {linha}"; text "Toque para abrir ou encerrar"; ongoing; low importance (no sound/vibration); small monochrome icon. Channel name "Viagem ativa".

### 9.7 Microcopy rules

Short, friendly, second person (você), no jargon ("ping", "cluster", "líder" never appear in the UI - use "enviando com mais frequência"). Errors say **what happened and what to do**. Never blame the user.

---

## 10. Performance, battery and data engineering rules

### 10.1 Budgets (measure on the reference devices; §15.5)

| Metric | Budget |
| --- | --- |
| First Flutter frame (release) | <= 2 s mid-range, <= 3.5 s low-end |
| Android download size (arm64 AAB) | <= 15 MB (universal APK <= 25 MB) |
| Web first load (compressed) | <= 3 MB; repeat load <= 0.2 MB |
| RAM (PSS) | <= 150 MB map visible; <= 80 MB trip with screen off |
| CPU during trip, screen off | average < 2 % |
| UI | build p95 < 8 ms, raster p95 < 8 ms on mid-range; map pan >= 55 fps (>= 90 % frames) on low-end |
| Leader data | <= ~0.45 MB/h (about 720 fixes x <= 0.6 KB) |
| Follower data | <= ~0.45 MB/h (same 5 s cadence as every role, D94) |
| Viewer stream | <= ~0.05 MB per 10 min |
| First map view | <= ~1.5 MB tiles; repeat <= ~0.1 MB |
| Battery | every role <= ~4 %/h above idle; offline saver and paused lower |
| Latency | fix -> viewer p95 <= 10 s (target < 15 s) |

**Measured 3D cost:** the shipped arm64 AAB download is **14,285,753 B** against the hard **15,728,640 B** (15 MB) CI gate (`bundletool get-size total --dimensions=ABI`, arm64-v8a), leaving about 1.44 MB headroom. The MapLibre renderer adds about **5.2 MB** over the raster-only baseline. The gate is a build blocker, not a target; growth above 5 % needs an ADR (§15.5).

**Reference devices (minimum):** one low-end Android (<= 2 GB RAM, Android 9-10), one mid-range Android (recent), one iPhone with Safari (PWA). Record exact models in `docs/field-tests/devices.md`.

### 10.2 Rules (CPU / RAM)

1. Release/profile builds only for measurements. Impeller default on Android.
2. `const` constructors everywhere possible; `ListView.builder`; no `shrinkWrap` on long lists; fixed `itemExtent` when rows are uniform.
3. Rebuild narrowly: Riverpod `select`, small widgets, no providers watched at the top of big screens.
4. No work in `build()`. No JSON parsing on the UI isolate for payloads > ~20 KB (use `compute`; timetable file is small enough to decode once at load).
5. Timers: **one** repeating timer at most per screen, cancelled in `dispose`; none in background except the ping scheduler.
6. Map: one `TileLayer`, <= ~20 markers, `RepaintBoundary`, no per-frame animation.
7. No images/assets beyond launcher icon; fonts = system; icons tree-shaken.
8. Dispose every `StreamSubscription`, `Timer`, `AnimationController`, `WebSocketChannel`. Lint rules enforce it (§14.2).
9. Avoid opacity animations, `BackdropFilter`, `ShaderMask`, large `ClipPath`, `saveLayer` triggers.
10. Release builds: `--obfuscate --split-debug-info`, R8 shrink on, `--tree-shake-icons`, split per ABI.

### 10.3 Rules (battery)

1. Foreground service **only** during an active trip; stop it on any end path.
2. Every reporting role samples at 5 s (owner directive); only offline-saver and paused drop to the slow 45 s cadence to save battery.
3. Prefer _fewer, well-spaced_ radio wake-ups; do not add extra timers/polls. Viewer screens never poll while the socket is healthy. On the line screen, an active trip's latest accepted in-memory fix is reused for the viewer dot before any new foreground GPS read (reuse requires a fix no older than 2 minutes, newer than the current viewer fix, and within the viewer accuracy gate: 120 m native, 200 m web); otherwise the existing direct one-shot path runs.
4. No power wake locks and no `WAKE_LOCK` permission on Android. The trip screen may keep the screen on via `FLAG_KEEP_SCREEN_ON` when the rider opts in, and the foreground service keeps sharing with the screen off and the phone locked when it is off. On web the screen wake lock is used on the trip screen when the rider leaves it on. See D117.
5. Trip screen: no map, no animation; the elapsed-time ticker pauses when the screen is off.
6. Drop to `offlineSaver` quickly when offline (stop high-accuracy GPS).
7. Don't hold the CPU awake for retries: backoff + jitter; no tight loops.

### 10.4 Rules (data)

1. Compact payloads: short JSON keys in realtime messages, coordinates rounded to 5 decimals, numbers not strings.
2. **Latest-wins**: never upload backlog. No batching of old fixes.
3. Keep-alive HTTP connection for pings (a fresh TLS handshake costs more than the ping). VERIFY in S2 how long the edge keeps idle connections; the 5 s role cadence already maximises reuse.
4. Static data: conditional GET, content-hashed immutable files, gzip/brotli from the CDN.
5. Map: capped zoom, no retina, disk cache, no prefetch.
6. Stream: one subscription at a time; close the socket when not visible.
7. No remote images, no web fonts, no telemetry.

---

## 11. Unstable-connection rules

### 11.1 Principles

- **Offline-first read path:** home list, timetables, last-known vehicles (< 2 min) work without network.
- **Latest-wins write path:** only the newest fix matters; old fixes are dropped.
- **Everything has a timeout, a backoff and a ceiling.** No unbounded retries, no tight loops, no blocking spinners.
- **Idempotent:** `seq` makes duplicate/out-of-order delivery harmless; `DELETE /v1/trip` is idempotent.
- **The server is the clock.**

### 11.2 Network client

- One shared HTTP client for the app, with: connect timeout 5 s, total request timeout 8 s, keep-alive/idle timeout >= 60 s, gzip accepted, no automatic retries (the app owns retry policy), TLS only.
- Tokens are long-lived opaque tokens (30-day sliding expiry); on `401` re-register once (§8.7).
- Offline detection by **request failures**, not by a connectivity plugin (fewer wake-ups, fewer plugins). Optionally use `connectivity_plus` hints later [L].

### 11.3 Failure matrix

| Situation | App behaviour | Server behaviour |
| --- | --- | --- |
| Brief loss (< 20 s) | skip sends; next fix goes out when possible | nothing special |
| Loss 20-120 s | backoff sends; keep leader role locally | leader considered dead after 45 s -> a follower may be promoted at its next ping |
| Loss > 120 s | `offlineSaver` (low-power GPS, probes 30->60->120 s) | trip survives until 10 min without ping |
| Back online | probe succeeds -> `W/L/F` as instructed; first send = latest fix | normal; may re-attach |
| Slow 3G (RTT > 2 s) | 8 s timeout; never queue; one request in flight | |
| Duplicate/out-of-order request | n/a | `seq` check ignores it |
| Token invalid or expired | re-register, re-post consent, retry once | `401 auth` |
| Stream socket drop | auto-reconnect with backoff; snapshot on reconnect; polling every 20 s (ETag) after 30 s down | |
| API restarting or down | `404 gone` on ping -> `resume`; timeouts/`5xx` -> backoff; S13 "server unavailable" after ~60 s | state is rebuilt from resumes within one interval |
| Capacity cap reached | `503 capacity` -> "Muitas pessoas compartilhando agora; tente em instantes." | refuse new trips, keep existing |
| App killed / swiped | trip ends; no resurrection | trip times out <= 10 min |
| Phone reboot | no auto-resume (no boot receiver) | trip times out |
| App update during trip | trip ends | |

---

## 12. Security specification

### 12.1 Threat model (summary)

| # | Threat | Example | Controls |
| --- | --- | --- | --- |
| T1 | Reading other users' data | guessing ids | no trip/session/user ids in any URL or body; token identifies the only trip a device can touch; stream/snapshots expose vehicles only |
| T2 | Writing/altering others' data | ending/pinging someone else's trip | operations act on the authenticated device's own trip only (device id from token) |
| T3 | Reaching DB or internal functions | direct DB connection, admin routes | DB bound to localhost/private net and firewalled; only API holds least-privilege credential; no admin API; metrics localhost-only |
| T4 | Fake vehicles/ghost buses (GPS spoofing, bots) | mock-location app, scripted pings | client `isMocked` filter; server bbox/accuracy/speed/teleport checks; moving-before-publish; route check; strikes -> trip ended; quotas; blocklist; global cap |
| T5 | Spoofed stream messages | forging broadcasts | stream is server-to-client only; inbound messages limited to `sub`/`unsub` with strict schema |
| T6 | Resource exhaustion / DoS | mass registrations, ping flooding, socket floods, large bodies | Cloudflare in front; origin accepts Cloudflare only; body/time limits; per-IP and per-device rate limits (CGNAT-aware); `min_ping_interval_s` strikes; WS caps/backpressure; capacity cap; kill switch; early-exit tick |
| T7 | Injection | SQL, JSON abuse, header abuse | strict schema validation, parameterised queries only, no dynamic SQL, no shell-outs, Deno permissions deny run/write/ffi |
| T8 | Secret leakage | DB URL in repo/client | secrets only in root-owned env file; secret scanning in CI/artifacts; clients hold no secret |
| T9 | Supply chain | malicious package or CI action | allow-list, pinned versions, lockfiles, Dependabot/Renovate review, GitHub Actions pinned by SHA with minimal permissions, `deno` import map pinned |
| T10 | Device-side compromise | other apps reading the token | app-private storage; backups disabled; token has no PII and is revocable; no WebView |
| T11 | Transport attacks | MITM | TLS only; no cleartext (`usesCleartextTraffic=false`); HSTS; **no cert pinning in alpha** (breaks with Cloudflare cert rotation) |
| T12 | Privacy attack by inference | watching a lone rider's bus | accepted and disclosed (KL2); no per-user ids or battery exposed; positions rounded; no history |
| T13 | Account/infra takeover | stolen VPS-provider, Cloudflare, GitHub or SSH credentials | 2FA everywhere, key-only SSH, least-privilege tokens, rotate secrets, no shared accounts |
| T14 | Host compromise | exploit in OS, proxy or runtime | automatic security updates, non-root sandboxed service, default-deny firewall, minimal packages, no coordinates at rest, encrypted backups, monitoring |
| T15 | Abuse of static data pipeline | malicious PR changing timetables | PR review + schema validation + CI; protected `main` |
| T16 | False/brigaded passenger reports | fake "bus broken", token farms, lone device refreshing | closed kinds, no free text, per-device and per-IP limits, per-line/global caps, distinct-reporter display capped, short TTL and hard max age, public "relato" wording, kill switch; counts are soft signals (D82/D83) |
| T17 | Presence inference from a report | "someone is waiting" in a small area revealing a lone person | coarse ~150 m cell only, never exact coordinate; counts of one shown as "alguém"; public by reporter's own action; memory only; TTL <= 2 h; no history; `DELETE /v1/me` clears reporter sets (D82/D83) |

### 12.2 Server rules (MUST)

1. **Every endpoint** declares: auth requirement, strict body/query schema, size limit, rate-limit key, and its error codes. Handlers without a schema do not merge.
2. **Authorisation is in the API and is part of the data access**: the device id comes from the verified token, never from the request; no client-supplied ids select trips, sessions or users.
3. **Tokens:** CSPRNG, 256-bit, store only SHA-256 hash, sliding expiry, revocation by deletion, no token in URLs or logs. The WebSocket carries no token at all (public, read-only).
4. **Database access:** `pontual_app` role only; parameterised queries via the driver's tagged templates; no string-built SQL; every query that touches a device is scoped by the authenticated device id; migrations run with a separate role.
5. **No location at rest:** coordinates, speed, heading, accuracy, battery never go to PostgreSQL, files, logs, metrics or error reports. A CI test scans migrations (`no_location_at_rest`) and a log-audit test (AC17) greps outputs.
6. **Engine purity:** `domain/` has no I/O and no clock; synchronous functions only (atomicity by design).
7. **Errors:** one global error handler; generic codes to clients; no stack traces, paths, SQL or config in responses.
8. **Rate limits and caps** (§6.3) on every public endpoint and the WebSocket; prune in-memory buckets on the tick.
9. **Deno permissions** minimal (§6.9); the container pins the exact flags; no `--allow-all`, ever.
10. **Headers:** `X-Content-Type-Options: nosniff`, `Cache-Control` set explicitly per endpoint, no `Server`/framework version headers, CORS only for exact allowed origins.
11. **Migrations** forward-only, reviewed, applied by the owner (or a gated workflow) to staging then prod; no ad-hoc prod DDL except documented emergency steps (kill switch update).
12. **Config** loaded and validated at boot; invalid config = refuse to start; runtime overrides only from `app_config` with schema validation and safe bounds.
13. **Time:** server clock only; the host runs NTP/chrony; engine receives time as a parameter (testable).

### 12.3 Android hardening (MUST)

- `android:allowBackup="false"`, `dataExtractionRules` exclude all, `android:usesCleartextTraffic="false"` + network security config (system CAs only), `android:debuggable` false in release, only the launcher activity and the plugin's service exported as strictly needed (`android:exported` explicit everywhere), no custom URL schemes/deep links, no WebView, no `ContentProvider`s of our own, no `SYSTEM_ALERT_WINDOW`.
- Release: R8 minify + resource shrink, Dart `--obfuscate --split-debug-info` (keep symbols privately for crash decoding), Play App Signing, keystore never in git (CI secret or local).
- Merged-manifest audit in CI: fail if any permission outside the allow-list in §8.6 appears.
- Use `android.permission.POST_NOTIFICATIONS` runtime flow on 13+; foreground-service type declared; Play "foreground service" declaration completed (VERIFY).
- Token storage: the opaque device token in app-private SharedPreferences. Rationale: the token carries no PII, is revocable and is useless outside the app sandbox; documented in `DECISIONS.md`. Revisit if accounts are ever added.

### 12.4 Abuse and CGNAT notes

Brazilian mobile carriers commonly place many subscribers behind one public IP. Therefore: **never block by IP permanently**, keep per-IP limits generous but finite (registration, snapshot reads, WebSocket connections), create a token only once per install, and rely on per-device and global limits. Do not store IPs; in-memory buckets only.

### 12.5 Web hardening (MUST)

The data tool still generates a Cloudflare-style `_headers` draft (CSP, HSTS, cache rules) for documentation and for a future move off GitHub Pages, but Pages does not serve it: TLS comes from Pages, and CSP/HSTS/cache headers are limited to Pages defaults in alpha (accepted, recorded in DECISIONS.md).

```
/*
  Content-Security-Policy: default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https://tile.openstreetmap.org; connect-src 'self' https://api.<DOMAIN> wss://api.<DOMAIN> https://tile.openstreetmap.org; worker-src 'self' blob:; manifest-src 'self'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-ancestors 'none'
  Strict-Transport-Security: max-age=31536000; includeSubDomains
  X-Content-Type-Options: nosniff
  Referrer-Policy: no-referrer
  Permissions-Policy: geolocation=(self), camera=(), microphone=(), payment=(), usb=()
  Cross-Origin-Opener-Policy: same-origin
/data/*
  Cache-Control: public, max-age=31536000, immutable
/data/manifest.json
  Cache-Control: no-cache
/data/config.json
  Cache-Control: no-cache
```

- Self-host CanvasKit/fonts instead of Flutter's default Google CDN fetch (`--no-web-resources-cdn`, VERIFY flag name): removes a third party that would see user IPs, shortens the critical path, and lets the CSP stay tight. If Roboto still loads from `fonts.gstatic.com`, bundle a minimal font or use a system font stack for web (VERIFY; document the choice).
- `--wasm` stays on: the build ships a JS fallback and the bootstrap loader uses it where cross-origin isolation (COOP/COEP) is absent, as on GitHub Pages which cannot serve custom headers. OSM tiles are plain `<img>` loads and unaffected either way.
- Turn on Cloudflare Turnstile for `POST /v1/devices` on the **web client only**, and only if abuse is observed.

### 12.6 Mandatory security tests (CI + manual; failing = release blocker)

HTTP-level tests run the real server in-process against a test PostgreSQL. Unit tests cover the engine.

| ID | Test | Expected |
| --- | --- | --- |
| AC01 | Call every authenticated endpoint with no/malformed/unknown/expired token | `401 auth`, no body details |
| AC02 | Device B pings/ends/deletes: B only affects B's own trip; A's trip and vehicle unchanged | verified by engine state |
| AC03 | No endpoint accepts or returns trip/session/user ids; scan routes and schemas for id fields | none found |
| AC04 | Direct DB access from outside the host (port scan, connection attempt) | refused; PostgreSQL not reachable |
| AC05 | Internal/metrics listener localhost-only; admin paths (`/admin`, `/internal`, `/metrics`, `/debug`) via public host | not found / refused |
| AC06 | WebSocket: unauthenticated read of a valid line works; invalid line, oversized message, unknown `op`, > 10 msg/min, > per-IP/global caps | rejected/closed; no data leak; service healthy |
| AC07 | Fixes outside bbox, accuracy 500 m, speed 60 m/s, teleport 5 km in 5 s | ignored, strikes increment; 5 strikes -> trip ended `abuse` |
| AC08 | Flood: 1000 pings/min from one device and 10 000 req/min from one IP | rate limits, strikes; CPU/memory bounded; other clients unaffected |
| AC09 | Start trip above `max_starts_per_hour`; above `max_active_trips` globally | `429 quota` / `503 capacity` |
| AC10 | Start trip without consent or with an old consent version | `403 consent` |
| AC11 | Schema fuzz on every body: nulls, NaN, +/-Inf, huge numbers, wrong types, extra keys, deeply nested JSON, giant bodies, wrong content type | `400/413/415` generic errors, no stack traces |
| AC12 | Spoof: attacker claims 100 % battery and a far fixed position next to a real bus | cannot attach (outside tolerance); with a route present not published; without a route may create a ghost vehicle, **documented residual risk** (mitigations: moving-before-publish, caps, blocklist) |
| AC13 | `DELETE /v1/me` removes the device row (cascade consents/blocks), ends the trip, evicts the cache, nothing else | verified by row counts |
| AC14 | Kill switch: set `service_enabled=false` | `503 maint` within ~30 s on start/ping; reads and static data keep working |
| AC15 | Android merged manifest audit; `allowBackup=false`; cleartext off; release not debuggable | pass |
| AC16 | Secret scan (gitleaks) on repo and built artifacts; no DB credentials or server secrets in clients | pass |
| AC17 | Log audit: full trip with debug logging, grep app/API/journald/proxy/CI logs for coords, tokens, device ids | none |
| AC18 | Web headers present; no mixed content; CSP violations = 0; CORS rejects other origins | pass |
| AC19 | Dependency audit: pinned versions, lockfiles committed, no unlisted packages; `deno.lock` verified | pass |
| AC20 | No host 80/443 listener; the API is reachable only through the Cloudflare Tunnel | refused / no listener |
| AC21 | Process sandbox: no writes outside state dirs, no process spawn, non-root (container inspect and manual probes) | pass |
| AC22 | `no_location_at_rest`: migrations have no location-like columns; DB dump after a simulator run has no coordinates | pass |
| AC23 | Token handling: DB holds only hashes; deleting a device invalidates its token within cache TTL (immediately in-process) | pass |

### 12.7 Incident response (alpha)

1. **Contain:** flip the kill switch (`update app_config set value='false' where key='service_enabled'`, effective within ~30 s) and/or set `config.json.maintenance=true`; if the host is suspected compromised, stop the service and close the firewall.
2. **Assess:** what data, which devices, which window (API/proxy/journald logs, Cloudflare and GitHub audit logs, provider console).
3. **Eradicate/fix:** patch and redeploy; rotate DB password, env secrets, SSH keys, tokens; invalidate device tokens if needed (delete rows in `devices`); rebuild the host from the documented provisioning if compromise is suspected.
4. **Notify:** LGPD breach communication to ANPD and affected people when there is relevant risk (deadline currently **3 business days**, VERIFY Res. CD/ANPD no. 15/2024). Keep a dated incident log in `docs/security/incidents.md` (no personal data).
5. **Learn:** add a regression test (§12.6) and an ADR.

### 12.8 Host and infrastructure hardening (MUST)

Because the owner operates the server, these are part of the product's security (LGPD art. 46 security measures). Document the exact steps in `docs/runbooks/vps-hardening.md` and keep `server/deploy/` files in git.

- **Access:** SSH keys only; password/root login disabled; dedicated admin user with sudo; 2FA on provider; `fail2ban`; SSH restricted source range if possible.
- **Firewall:** default-deny inbound (`nftables`/`ufw`); allow SSH only. No inbound 80/443/8080/5432. Allow outbound TCP 443 and UDP 7844 for `cloudflared`, plus image pulls. PostgreSQL and the metrics port are never opened.
- **Updates:** automatic security updates (`unattended-upgrades`), documented reboot policy, time sync (chrony).
- **Service user:** containers run as non-root (`deno` in the API, `65532` in `cloudflared`, and non-root numeric users for `db` and `migrate`); the host admin user owns deployment. There is no dedicated host `pontual` user.
- **Container sandbox** (`server/deploy/Dockerfile` and `compose.yaml`): pinned Deno base image, non-root `deno` user, read-only root filesystem with a small noexec `/tmp`, all Linux capabilities dropped, `no-new-privileges`, bounded PIDs, memory and CPU, locked dependencies cached at build time, no secret in any image layer. The API is not published to the host; it is reachable only by `cloudflared` on the internal `edge` network. Metrics and PostgreSQL stay off the host network. The container's Deno flags deny write, run, ffi and sys. Compose also runs a pinned PostgreSQL container with a named volume, a first-start script that generates a self-signed certificate, requires TLS on TCP, and creates the least-privilege app role, plus a one-shot dbmate migration with the schema-owner role. A `cloudflared` container joins the `edge` and `egress` networks, mounts a locally managed config and the tunnel credentials JSON, and targets `http://api:8080`. Database secrets use a separate env file so the API never receives the migrator password. See DECISIONS.md#D101 and #D102.
- **No host reverse proxy:** TLS terminates at Cloudflare; there is no host Caddy and no host Cloudflare tunnel unit. Docker `restart: unless-stopped` plus Docker enabled at boot handle restarts.
- **Memory hygiene:** live positions only in process memory. Swap off or encrypted; prefer full-disk encryption (VERIFY provider) so hibernation/swap cannot persist them.
- **Cloudflare edge:** TLS 1.2+ at the edge; the origin is unpublished, so there is no host reverse proxy to configure. Keep request size/time limits in the API and at Cloudflare where applicable.
- **PostgreSQL:** internal `data` network only, no host port; TLS, `scram-sha-256`, separate migrator and app roles, `log_statement=none`, minimal extensions, regular minor-version updates.
- **Secrets:** env files `0600` root-owned (`/etc/pontual/api.env`, `/etc/pontual/db.env`); tunnel config world-readable `0644`/`0444` or owner uid 65532 with owner-read (`/etc/pontual/cloudflared.yml`) and credentials JSON owned by uid 65532 mode `0400` (`/etc/pontual/cloudflared_credentials.json`); never in repo, image layers, compose.yaml, or CI logs; rotate every 6 months and after suspicion.
- **Backups:** nightly `pg_dump` of the four small tables, encrypted (e.g. `age`), copied off-host, 30-day retention, **restore drill** before alpha exit. Pseudonymous device ids and consent proofs only (no location). Deletions honoured in live DB at once; backup copies expire within retention (disclosed in policy).
- **Monitoring:** external uptime check on `/v1/health`, weekly review of CPU/RAM/disk/connections, disk-full alert, cert expiry check, Docker `logs` review (no PII).
- **Deploy integrity:** deploy from a tagged checkout with `deploy.sh deploy <tag>`, which builds `pontual-api:<tag>`, runs Compose and migrations, checks the API and tunnel, and keeps the previous image tag for rollback.

---

## 13. LGPD (Brazilian data-protection law) specification

> This section is an engineering implementation of LGPD principles (Lei 13.709/2018), **not legal advice**. A lawyer/DPO review is a **gate before Phase 2 (public students)** and mandatory before Phase 3 (public). Items marked VERIFY need confirmation.

### 13.1 Roles

- **Controlador (controller):** the owner (natural person, until a legal entity exists). Name and contact are published in the policy. The owner also **operates the infrastructure**, so the security duties of LGPD art. 46 apply directly (§12.8).
- **Operadores (processors) / suboperadores:** the VPS provider (hosting of the API and database), Cloudflare (static hosting, CDN and proxy in front of the API), GitHub (code, CI), Google Play (distribution). **Third parties receiving IP/metadata:** OpenStreetMap tile servers (while OSM tiles are used), Google (Play services/Play Store), and, unless self-hosted, Google's CDN for Flutter web assets (§12.5).
- **Encarregado (DPO):** designate a contact person/channel. ANPD Resolution CD/ANPD no. 2/2022 relaxes some obligations for small processing agents (including individuals) but still requires a communication channel (VERIFY applicability with counsel).

### 13.2 Data inventory

| Data | Purpose | Where | Retention | Personal data? |
| --- | --- | --- | --- | --- |
| Device id + hash of opaque token, created/last-seen/expiry times | rate limits, ownership, consent proof | PostgreSQL `devices` | until user deletes or 30 days inactive | **Yes (pseudonymous)** |
| Consent version + timestamp | prove consent (art. 8 par. 2) | PostgreSQL `consents` | with the device record | Yes (linked to pseudonym) |
| Blocklist entry (device id, reason) | abuse control | PostgreSQL `blocked_devices` | with the device record | Yes (pseudonymous) |
| Latest fix: lat, lng, speed, heading, accuracy | place the bus | **API process memory only** | until trip ends (<= 10 min after last ping) | **Yes** (location) |
| Battery % (5 % steps) + charging | choose a leader | **API process memory only** | until trip ends | Yes (device state) |
| Vehicle position (merged) | show the bus | **API process memory only** | <= 2 min after last fix; removed when no member alive | May reveal a lone rider's position (KL2) |
| Passenger report (kind, line, coarse ~150 m area cell, server timestamps, distinct count) | short-lived public crowd signal | **API process memory only** | TTL <= 2 h; dropped on expiry, restart or kill switch | Potentially personal (approximate presence), public, memory-only, no durable id, no exact coord |
| In-memory rate-limit buckets (IP, device) | abuse control | **API process memory only** | minutes; never persisted/logged | Yes (IP), ephemeral |
| Infra logs (IP, user-agent) | security/operation | Cloudflare, OSM tile servers, VPS provider; own proxy logs disabled or IP-free | per provider (short) | Yes (IP), provider-side |
| Encrypted backups of the four tables | recovery | off-host storage | 30 days | Yes (pseudonymous), encrypted |
| Local prefs (theme, consent flag, device token) | UX | device | until uninstall or "Apagar meus dados" | Token is a credential, no PII |

**Never collected (PRV02):** name, e-mail, phone, contacts, device/advertising IDs, IMEI, installed apps, photos, mic, history of past trips. **Viewers who never share a trip and never send a report create no record at all.** A first report creates the same pseudonymous device record used for abuse control (D82); the report itself is not stored with that record.

### 13.3 Legal basis and consent (D10)

- **Location sharing:** consent (art. 7, I). Free, informed, unambiguous, **specific** (location sharing for positioning the bus), obtained by a clear affirmative action in S06; revocable at any time (end trip, "Revogar consentimento", "Apagar meus dados"). Consent text is versioned; changing it bumps `consent_version` and re-prompts.
- **Map viewing without sharing:** no location of the viewer is collected; infra-level logs rely on legitimate interest (art. 7, IX) - keep the minimum.
- Consent is **not** a condition for viewing timetables or the map.
- Do not request more permissions than needed (principle of necessity). No background-location permission (D11).

### 13.4 Retention rules (enforced by code)

| Item | Rule | Mechanism |
| --- | --- | --- |
| Location in a trip | exists only in memory; dropped on end (user, idle, timeout, max duration, abuse, permission) and on process restart | engine `endTrip`/tick; nothing is persisted |
| Vehicle | hidden after 120 s without a fix, removed when no member alive (<= ~5 min) | tick |
| Passenger report | memory only; TTL 10-30 min, hard max 2 h; only a coarse ~150 m cell, never an exact coordinate; removed on expiry, restart or kill switch; `DELETE /v1/me` removes the device from reporter sets | tick; account route |
| Device record | deleted after 30 days without activity (cascades consents and blocks) | `devicePurge` job |
| Local data | cleared by "Apagar meus dados" | client + `DELETE /v1/me` |
| Backups | encrypted, 30-day retention; deletions reach them by expiry | backup script; disclosed in the policy |
| Logs | no coordinates, tokens or device ids ever; proxy access logs off or IP-free; provider logs follow provider defaults (disclosed) | AC17 |

### 13.5 Data-subject rights (art. 18) - how each is served

- **Confirmation/access:** we hold no linkable history; the policy explains this. For a request, the owner can look up the device record only if the user provides the support code (the device id, shown in S11 behind a "mostrar código de suporte" action, optional [A\*]).
- **Correction:** n/a (no user-entered data).
- **Anonymisation/blocking/deletion:** `DELETE /v1/me` (S11) - immediate.
- **Portability:** n/a (no history).
- **Information about sharing:** policy lists processors and third parties (§13.1).
- **Revocation of consent:** S11.
- **Contact:** e-mail channel in the policy; answer within the legal period (VERIFY: 15 days for the complete declaration).

### 13.6 Minors

The app is not directed to children. Many riders are adolescents (students): process in their **best interest** (art. 14), keep the minimal design above, no profiling, no ads, no engagement tricks. VERIFY with counsel whether **ECA Digital (Lei 15.211/2025)** imposes extra duties on this kind of service and, if so, add them (e.g., age-appropriate defaults, parental-consent mechanisms for under-12s). The app does not ask for age; the policy states the minimum recommended age (VERIFY wording).

### 13.7 International transfers

Primary data (pseudonymous device records and consents) is on the owner's VPS; its region is an owner decision (§19.2), **Brazil preferred**. If the VPS is outside Brazil, the policy must disclose the international transfer (art. 33) and counsel must confirm the mechanism. Providers with global infrastructure (Cloudflare, Google, OSM) may process IPs outside Brazil: disclose in the policy (art. 33). Self-hosting tiles and Flutter web assets reduces this.

### 13.8 Privacy by design checklist (must stay true)

- [ ] No history table; location NULLed at end.
- [ ] Server timestamps only; no device clock stored.
- [ ] No third-party SDKs; no analytics; no ads.
- [ ] Consent screen before any location access; text versioned; proof stored.
- [ ] "Delete my data" works and is tested (AC13).
- [ ] Policy + terms in-app and on the web; contact channel works.
- [ ] RIPD (relatório de impacto, DPIA-lite) written in `docs/privacy/ripd.md` before Phase 2 (threats, controls, residual risk, KL2).
- [ ] Passenger reports carry a coarse ~150 m area cell, never an exact coordinate, and no free text; they live in memory only, expire within 2 h, and are public by design (D82/D83).
- [ ] The first location-based report shows the one-time notice before the OS permission prompt; legal review confirms whether a server consent record is required before release.
- [ ] The first report discloses the pseudonymous device record created for abuse control; the report is not stored with that record.
- [ ] `DELETE /v1/me` removes the device from in-memory reporter sets.
- [ ] Records of processing (data inventory §13.2) kept current in `docs/privacy/`.

### 13.9 Policy and terms outline (pt-BR; the owner/lawyer finalises text)

**Política de Privacidade:** who we are (controller + contact) · what we collect and what we do not · purposes · legal bases · how long we keep data · who receives data (processors and third parties) · international transfers · your rights and how to exercise them · security measures · children and adolescents · changes to the policy · date/version. **Termos de Uso:** what the app is (independent, **not affiliated** with Viação São Gabriel or Prefeitura) · no guarantee of accuracy/availability (timetables unofficial, positions approximate) · acceptable use (no fake locations, no automation/abuse, no sharing while not on the bus, no false passenger reports) · passenger reports are public claims, not official information · right to remove reports and end sessions/block abusive users · open-source/data licences · liability limits · governing law (Brazil) · contact.

---

## 14. Coding, architecture and commenting rules

### 14.1 General principles

1. **Simple > clever.** Smallest design that meets MUST rules. Delete code you do not need.
2. **Pure core, thin edges.** Business rules in pure functions (Dart `domain/`, TypeScript `server/src/domain/`); I/O at the edges.
3. **Make illegal states unrepresentable** (sealed classes, enums, non-nullable types).
4. **Fail safe:** on doubt, stop sharing location rather than keep sharing.
5. **Measure before optimising** (§10, §15.5), but never violate the budgets knowingly.
6. **Security and privacy rules override convenience.**
7. **Every behaviour with a rule in this plan has a test.**

### 14.2 Dart / Flutter

- `analysis_options.yaml`: `flutter_lints` + `strict-casts`, `strict-inference`, `strict-raw-types`; enable at least: `always_declare_return_types`, `avoid_print`, `cancel_subscriptions`, `close_sinks`, `unawaited_futures`, `use_build_context_synchronously`, `prefer_const_constructors`, `prefer_const_declarations`, `prefer_final_locals`, `require_trailing_commas`, `avoid_dynamic_calls`, `only_throw_errors`, `public_member_api_docs` (`domain/`, `data/`).
- `dart format` enforced. Files <= ~300 lines; functions <= ~40 lines; nesting <= 3; cyclomatic complexity <= ~10.
- No logic in widgets; no `setState` outside tiny local UI state; no `BuildContext` across async gaps; no globals/singletons (use providers).
- Names carry **units**: `intervalS`, `distanceM`, `speedMps`, `ageMs`. Boolean names are questions (`isLeader`, `hasConsent`).
- Immutable models: `final` fields, `const` constructors, `copyWith` hand-written; value equality only where needed.
- Errors: typed failures (sealed `AppFailure`), no bare `catch (e)` that swallows; log with context **without coordinates**; user-facing messages from `strings_pt.dart`.
- Async: every `Future` awaited or `unawaited(...)` with a comment explaining why; every subscription/timer/controller disposed.
- Time: use a `Clock` abstraction (injectable, monotonic for ages) - never `DateTime.now()` sprinkled in logic; tests use a fake clock.
- Randomness (jitter) via injectable `Random`.
- Platform code only under `platform/`; `domain/` never imports Flutter or networking code.
- Generated files: none (no code-gen).

### 14.3 Architecture rules

- Dependency direction: `features -> data -> core`, `features -> domain`, `data -> domain`, `domain -> (nothing)`.
- One provider per concern; providers are overridable in tests; side effects live in controllers/notifiers, not in widgets.
- `TripController` is the **only** place that starts/stops the foreground service and sends pings.
- Constants that mirror server config live in `core/config/constants.dart` with a comment pointing to the server config key; the **server instruction (`n`) always wins** over client defaults.
- No feature flags beyond `config.json`'s remote flags.

### 14.4 TypeScript (server) and SQL rules

**TypeScript / Deno**

- `strict` TypeScript; no `any` (use `unknown` and parse); no non-null assertions on external data; `deno lint` and `deno fmt` clean.
- Validate at the boundary with the single schema library; internal code receives typed values only.
- `domain/` is pure and synchronous; time and randomness are parameters; no imports from `http/`, `db/`, `ws/`.
- One responsibility per module; handlers stay thin; no business rules in middleware.
- SQL only via the driver's parameterised tagged templates in `db/` repositories; no string concatenation into queries; no `SELECT *`; every query touching a device is scoped by the authenticated device id.
- Errors: typed error classes mapped to the codes in §6.5 by one handler; never leak internals.
- Logging through the `Log` wrapper (no API for coordinates, tokens or device ids).
- Resource hygiene: every timer, socket and interval is registered for graceful shutdown; no unbounded maps (cap and prune).
- Constants come from the validated config; no magic numbers in logic (defaults documented next to the config schema).

**SQL (migrations)**

- lower-case keywords, snake_case, schema-qualified names where it helps, comments on non-obvious tables/columns.
- Forward-only files `NNNN_description.sql`, never edited after merge; idempotent where practical.
- No triggers, no functions with side effects, no dynamic SQL; least-privilege grants stated explicitly in the migration.
- **No location-like columns** (CI check `no_location_at_rest`).

### 14.5 Deno tooling and server (`tools/`, `server/`)

`deno fmt`, `deno lint`, `deno check`, `deno test`; commit `deno.lock`; run with the **minimum** permission flags (server: §6.9; tools: `--allow-read=data,build --allow-write=build`, network only for the simulator against local/staging); no `npm:` imports without an ADR; scripts are deterministic and idempotent.

### 14.6 Commenting and documentation practices

- Comment **why**, constraints, invariants and units - not what the code obviously does. If a comment explains _what_, rename or refactor.
- Public APIs: `///` doc comments (what, params, errors, example when non-obvious).
- Reference decisions in code: `// See DECISIONS.md#D04` for non-obvious choices (e.g., why dead reckoning).
- TODO format: `// TODO(#issue): action - reason`. No commented-out code. No TODO without an issue.
- Security-sensitive spots get `// SECURITY:` comments stating the invariant (e.g., ownership predicate).
- Privacy-sensitive spots get `// PRIVACY:` comments (e.g., "never log coordinates").
- Keep `README.md` (setup, run, test, release), `DECISIONS.md` (ADRs, append-only), `docs/` (privacy, security, runbooks, field tests) current in the same PR as the change.

### 14.7 Dependency policy (hard-won lesson: blanket major upgrades broke a previous Flutter project)

1. Add a package only if on the allow-list (§8.2) or via ADR (reason, size impact, maintainer health, licence, permissions it adds).
2. Pin via `pubspec.lock` (committed). Use caret ranges in `pubspec.yaml` but **never** run `flutter pub upgrade --major-versions` for everything.
3. Upgrade **one package at a time**, with a changelog read, tests green, and a size/permission diff.
4. Review the merged Android manifest and APK size after every plugin change.
5. Prefer deleting a dependency over adding one.

### 14.8 Git and workflow

- Trunk-based with short branches `feat/…`, `fix/…`, `chore/…`; PRs <= ~400 changed lines; protected `main` (CI green + review/self-review checklist).
- Conventional commits (`feat:`, `fix:`, `chore:`, `docs:`, `test:`, `refactor:`, `perf:`, `security:`).
- **One logical change per PR/task**; update tests and docs in the same PR.
- Tag releases `v0.1.0-alpha.N`; keep `CHANGELOG.md`.

### 14.9 Logging

- `Log.d/i/w/e` wrapper; debug builds verbose; release builds keep warnings/errors in an in-memory ring buffer (never sent anywhere, never persisted in alpha).
- **Never** log coordinates, tokens, session ids or user ids. Redact by construction (the wrapper has no overloads that accept lat/lng).

### 14.10 Definition of Done (every task/PR)

- [ ] Acceptance criteria of the task met.
- [ ] Unit/widget/server tests added or updated; all green in CI.
- [ ] `dart format`, analyzer clean (no new warnings), `deno lint` clean where relevant.
- [ ] No new permission/dependency without ADR; merged-manifest check passes.
- [ ] Budgets not regressed (size check in CI; manual perf check if UI/location/net touched).
- [ ] Security/privacy checklist items touched are re-verified (§12.6, §13.8).
- [ ] Docs/ADR/CHANGELOG updated.

---

## 15. Testing and QA strategy

### 15.1 Pyramid

| Layer | Tool | Scope | Gate |
| --- | --- | --- | --- |
| Unit (pure Dart) | `flutter_test`, `mocktail` | `domain/` (trip reducer, sampling policy, auto-end, backoff, plausibility, polyline decode, time formatting), `core/geo` | CI, coverage >= 90 % on `domain/` |
| Widget | `flutter_test` | each screen's states (loading/empty/error/offline/live/stale), 200 % text scale, semantics labels | CI |
| Integration | `integration_test` + fake API | trip flow with a fake location source and fake `BusApi` (leader/follower switch, offline->online, server `end` codes) | CI (emulator optional) / manual before release |
| Server unit (pure engine) | `deno test` | `server/src/domain/` (attach, election, validation, tick), fake clock | CI, coverage >= 90 % on `domain/` |
| Server HTTP / security | `deno test` + test PostgreSQL (container) | endpoints, authorisation, abuse, WebSocket, AC01-AC23 | CI |
| Simulation | Deno `tools/sim` | N buses x M riders against the **local/staging** server; latency, message counts, leader hand-over gaps, abuse scenarios | before each milestone close, 8-h soak before alpha |
| Field | real bus rides | §15.4 protocol | alpha exit |
| Security | §12.6 list | manual + CI | release blocker |

### 15.2 Backend test cases (minimum)

Engine (pure unit tests, fake clock):

- Attach/create: (1) first moving trip creates a vehicle; (2) a stopped lone trip never publishes; (3) a second rider within tolerance attaches (even if the bus is stopped); (4) a rider 600 m away does **not** attach; (5) a dead-reckoned follower fix 60 s later still attaches; (6) detach after 2 incoherent fixes; (7) two interleaved starts do not create duplicate vehicles.
- Election: (8) charging beats higher battery; (9) battery < 15 % ineligible unless alone; (10) tie goes to the lowest `ledS`; (11) dead leader (> 45 s) -> next leader chosen; (12) two-phase hand-over: the old leader keeps `L` until the new leader pings with `role = "L"`; (13) re-election at most every 300 s.
- Lifecycle: (14) no idle end: stationary trips survive traffic jams and construction stops (movement gates only decide publishing); (15) timeout 10 min; (16) max 4 h; (17) `DELETE /v1/trip` idempotent; (18) vehicle removed when no members alive; (19) restart: state empty, `gone` then `resume` rebuilds.
- Snapshot: (20) emitted only for changed lines; (21) payload shape and size; (22) coordinates rounded to 5 decimals; (23) `n` capped at 3; (24) no device or trip ids in any payload. HTTP/DB integration (real server, test PostgreSQL): registration, consent, start/ping/end, `DELETE /v1/me` cascade, config refresh and kill switch, device purge, rate limits, ETag/304 on snapshots, body limits and schema fuzz. Security: AC01 to AC23 (§12.6). Realtime: WebSocket subscribe, snapshot on subscribe, change push, caps, heartbeat, backpressure, `bye` on shutdown.

### 15.3 Client test cases (minimum)

- `TripReducer`: every arrow in the state diagram, plus illegal events ignored.
- `SamplingPolicy`: mode per role/speed/offline; hysteresis (no stream recreation < 30 s).
- `PingClient`: success -> schedules next at `n` after last send; timeout -> backoff 5/10/20/40/60 s with jitter bounds; 401 -> single refresh+retry; duplicate-suppression; latest-wins coalescing; server codes `gone/idle/timeout/abuse/maint`.
- `AutoEndPolicy`: GPS off > 5 min, permission revoked, walking prompt timeout (5 min after a 15 min slow window).
- `VehicleRepository`: snapshot -> WebSocket -> watchdog resync at 45 s -> polling fallback after 30 s socket-down -> stop on background; age maths with a fake monotonic clock.
- `StaticDataRepository`: bundle first, newer remote swaps atomically, corrupt remote keeps old.
- Widgets: S03 live dots and no-spinner behaviour; S04 states; S05 day-type default and "próximo"; S06 consent gating; S08 states; S11 delete flow offline error.

### 15.4 Field-test protocol (`docs/field-tests/`)

1. **Solo ride** (Phase 0): one phone, one line, full route. Record: observed vs. displayed position lag, first publish delay after boarding, battery start/end, data used, any crash. Capture the route trace for the line polyline.
2. **Two-phone ride:** both phones on the same bus; verify one becomes follower, hand-over every ~5 min without gap > 20 s, killing the leader's app promotes the other within ~90 s (KL1).
3. **Bad network:** airplane mode 30 s, 3 min; tunnel/dead zone; verify `offlineSaver` and recovery; viewer sees "última posição há N".
4. **Lifecycle:** screen off 30 min; swipe app away (trip must end); GPS off/on; permission revoked; low-battery mode; incoming call.
5. **Viewer on another phone** at a stop: measure latency (stopwatch against a known landmark/timestamp), data used, battery.
6. **Web/iOS:** Safari PWA viewer; foreground sharing with wake lock for 10 min. Log results in a table (date, line, devices, OS, result, notes). **Never** commit raw GPS traces of real people; traces of the owner's own route may be committed only as a simplified polyline.

### 15.5 Measuring budgets (how)

- **Data:** Android Studio Network Profiler or `adb shell dumpsys netstats detail` per UID before/after a 1-hour trip; browser DevTools for web.
- **Battery:** `adb shell dumpsys batterystats --reset`, ride, then `dumpsys batterystats` / Battery Historian; compare to an idle baseline and to a reference navigation app with screen off.
- **CPU/RAM/frames:** profile-mode build, Flutter DevTools (CPU, memory, performance overlay), `adb shell dumpsys meminfo <package>`, `adb shell dumpsys gfxinfo`.
- **Startup:** `flutter run --profile --trace-startup` and `adb shell am start -W`.
- **Size:** `flutter build appbundle --analyze-size`, `--target-platform android-arm64`; CI measures the arm64 download size from the AAB with pinned bundletool (1.18.3, SHA-256 verified) and fails above the §10.1 15 MB budget; review growth above 5 % between releases with an ADR.
- **Latency:** simulator publishes a timestamped fix; viewer client logs receive time (both on one machine/NTP) -> p50/p95.

---

## 16. Build plan (spikes, milestones, atomic tasks)

Order matters. Each task = **one prompt/PR**. **M/E** = recommended model and effort for the implementing assistant (S5.5 = Claude Sonnet 5.5, H4.5 = Claude Haiku 4.5, O5.5 = Claude Opus 5.5; effort L/M/H). Raise effort/model for security-critical server code, ping/election logic, consent and anything that touches money-like risk (data leaks).

### Phase A - Spikes (time-boxed, 0.5-1 day each; result -> `DECISIONS.md`)

| ID | Question | Pass criteria | Fallback | M/E |
| --- | --- | --- | --- | --- |
| S1 | Does `geolocator`'s Android foreground service keep fixes + HTTPS calls running with screen off for 30 min? What happens on swipe-away? `isMocked` available? Notification action? | continuous fixes at configured cadence; trip ends on swipe-away as designed; no `ACCESS_BACKGROUND_LOCATION` needed | `flutter_foreground_task` (separate isolate) or a minimal custom native service | S5.5/M |
| S2 | Deno server on the VPS behind the container-only Cloudflare tunnel: Hono + `Deno.upgradeWebSocket` + postgres.js work; WebSocket survives the Cloudflare idle timeout with 25 s pings; keep-alive reuse at 15 s vs 90 s cadence; bytes per `ping` request/response; permission flags run; dbmate works; snapshot endpoint cacheable at the edge | all true; measured bytes recorded (target <= ~0.6 KB per ping on the wire) | bare `Deno.serve` router; poll-based viewers (cached snapshot every 15 s) if WebSockets misbehave; different cadence | S5.5/H |
| S3 | `flutter_map` + built-in cache cap (~50 MB) + OSM `User-Agent`/attribution on a low-end device; frame times | >= 55 fps pan; cache cap honoured | custom tile provider with `dart:io` LRU | S5.5/M |
| S4 | Flutter Web: `--wasm` vs default size/startup on a mid phone; service worker; CDN-free assets; wake lock + geolocation on iOS Safari PWA | first load <= 3 MB; viewer usable | default renderer; minimal custom service worker; web = viewer only | S5.5/M |

### Milestones (status)

Build plan is largely implemented through 0.3.x. Milestone status and per-task acceptance criteria are tracked in `CHANGELOG.md` and `DECISIONS.md`; the original task IDs are retained below for cross-reference.

| Milestone | Scope | Status |
| --- | --- | --- |
| M0 | Repo, tooling and server host (T01-T05) | done |
| M1 | Backend core (Deno/TS + PostgreSQL) (T06-T13) | done |
| M2 | Static data (T14-T17) | done |
| M3 | Client foundation (T18-T23) | done |
| M4 | Viewing (read-only value) (T24-T28) | done |
| M5 | Trip sharing (Android) (T29-T35) | done |
| M6 | Web/PWA (T36-T39) | done |
| M7 | Privacy and settings (T40-T42) | done |
| M8 | Hardening (T43-T47) | done |
| M9 | Alpha release (T48-T50) | in progress |
| M10 | Passenger reports (T51, D82/D83) | done (0.3.x) |
| M11 | Intelligence/learning subsystem (D-momentum) | done (0.3.x) |
| M12 | Place search | done (0.3.x) |

Task ID reference (compact): T01 repo skeleton; T02 Flutter scaffold; T03 CI; T04 VPS provisioning; T05 deploy script; T06 server skeleton; T07 migrations; T08 security middleware; T09 pure engine; T10 trip endpoints; T11 jobs; T12 read endpoints + WS hub; T13 simulator; T14 data validator/builder; T15 seed pilot lines; T16 Pages deploy; T17 route tool; T18 theme/router; T19 core; T20 net client; T21 BusApi; T22 static data repo; T23 config handling; T24 home; T25 horários; T26 map widget; T27 VehicleRepository; T28 line map tab; T29 trip domain; T30 consent/permissions; T31 LocationService; T32 PingClient; T33 TripController + trip screen; T34 auto-end; T35 two-device test; T36 web build; T37 web viewer; T38 web sharing; T39 iOS hint; T40 settings/about; T41 privacy center; T42 policy/terms drafts; T43 security review; T44 perf measurements; T45 release hardening; T46 soak; T47 field tests; T48 distribution; T49 pilot kit; T50 ops; T51 passenger reports.

### Critical path

S1, S2 -> T06-T11 -> T20-T21 -> T27 -> T29-T33 -> T35 -> T43-T47 -> T48. M2/M3/M4 run in parallel with M1 once S2 is closed.

### Cut order if time slips (alpha)

T38 (web sharing) -> T17/RF19 (route polyline) -> RF16 prompt -> T41 support code -> T39. Never cut: consent, delete-my-data, security tests, kill switch, auto-end.

---

## 17. CI/CD, environments and release

### 17.1 Environments

| Env | Backend | Static host | Use |
| --- | --- | --- | --- |
| local | `deno task dev` + Docker PostgreSQL | `flutter run` | development, server tests |
| staging (optional) | second instance on the VPS (own port/DB/subdomain) | same Pages site (no per-PR previews in alpha) | simulator, integration, field tests |
| prod | main instance on the VPS (Docker Compose, container-only edge) | GitHub Pages | pilot users |

Client env via `--dart-define-from-file=env/<env>.json` containing `API_BASE_URL` and `STATIC_BASE_URL`, plus test-only overrides (never in production builds): `FIX_ACCURACY_MAX_M` (default 60; easy-test phones use 500 to match a TEST_EASY_PUBLISH server) and `FORCE_PING_BUTTON` (default false; test builds set true to show the force-ping button on the trip screen; no secrets exist for clients). Server env lives in a root-owned env file on the host (never in git); `server/.env.example` lists the variable names only.

### 17.2 CI workflows (GitHub Actions; pin actions by SHA; `permissions: contents: read` by default)

1. `ci.yml` (PR): `flutter analyze`, format check, tests, `deno fmt --check`, `deno lint`, `deno check`, `deno test` (with a PostgreSQL service container, including the security tests AC01-AC23 that can run in CI), data validation, gitleaks, manifest audit, size report.
2. `deploy-static.yml` (main): build data + web -> GitHub Pages.
3. Server deploy: **manual in alpha** (the owner runs the deploy script from T05 after CI is green). A GitHub workflow with a restricted deploy key is optional later; if added it uses a dedicated unprivileged deploy user, never root, and a protected environment with approval.
4. `release-android.yml` (tag): build AAB/APKs, attach to the GitHub release; signing material from encrypted secrets (or sign locally, acceptable for alpha).

### 17.3 Release checklist (every alpha build)

- [ ] CHANGELOG + version bump (`0.1.0-alpha.N`, build number).
- [ ] All CI green; §12.6 tests green; budgets checked.
- [ ] Privacy policy/terms versions match `consent_version`.
- [ ] Server release and migrations deployed to prod **before** the client that needs them (backward compatible changes only: add, don't remove, for one release).
- [ ] `config.json` `min_app_version` correct.
- [ ] Rollback plan noted (previous AAB/APK, previous static data version, kill switch).

### 17.4 Distribution plan (Android) - VERIFY details at release time

- Enforcement of Android developer verification began 30 Sep 2026 in Brazil. Options: (a) **limited-distribution account** (<= 20 devices, no fee) for Phase 0-1; (b) **Play Console** one-time US$25 for anything wider, which also gives internal/closed testing tracks and automatic updates; (c) advanced sideload flow/ADB only for the owner's own testing.
- New personal Play accounts may need a **closed test with a minimum number of testers for a minimum period** before production access (requirement has changed over time) - start it **early** (Phase 1) so Phase 3 is not blocked.
- Play requires: privacy policy URL, Data safety form (location collected, not shared, deletion available), foreground-service declaration (type `location`) with justification/video, content rating, target audience (not children).
- iOS users: PWA only.

### 17.5 Server release and rollback

1. Tag `server-vX.Y.Z` after CI is green.
2. Check out the tag on the VPS.
3. Run `deploy.sh deploy server-vX.Y.Z`. It builds the image, runs `docker compose up -d`, applies pending migrations, checks the API and the tunnel, records the current and previous tags, and rolls back on failure.
4. Deploy off-peak: a restart drops live state (KL6); clients resume within one ping interval.
5. **Rollback:** run `deploy.sh rollback`, or point `PONTUAL_TAG` at the previous image tag and run `up -d`. Migrations are backward compatible by rule (add, never remove, for one release). Use the kill switch if the problem is data-related. See `docs/runbooks/docker.md` and DECISIONS.md#D101 and #D102.

---

## 18. Operations and runbooks (`docs/runbooks/`)

| Runbook | Trigger | Steps |
| --- | --- | --- |
| Kill switch | abuse, bug, incident | `update app_config set value='false' where key='service_enabled'` (~30 s); set `config.json.maintenance=true` and redeploy static; verify clients show S13; investigate |
| API down or restarting | uptime alert, `502/503` | `docker compose -f server/deploy/compose.yaml ps`; `docker compose -f server/deploy/compose.yaml logs --tail=100 api cloudflared`; restart with `docker compose up -d` or roll back (§17.5); health via `docker compose exec -T api deno eval ...`; clients resume |
| Database down | `/v1/health` degraded | check PG service, disk, connections; API serves reads/active trips from memory but refuses registration/consent; restore from backup only if data lost |
| Disk full / high load | monitor alert | find cause (logs, backups), rotate/prune, raise limits; lower `max_active_trips` or raise intervals temporarily |
| Certificate / Cloudflare issue | TLS errors | check Cloudflare SSL mode, tunnel status, DNS; fall back to known-good config |
| Ghost bus / spoofing | reports of fake vehicles | identify via admin SQL on `devices` and live metrics (no coords in tickets); add to `blocked_devices`; tighten route/bbox; trip ends at next ping |
| Rotate secrets | suspicion or schedule (6 months) | DB password, env file, SSH keys, CF/GitHub tokens; restart API; re-issue tokens only if hashes may have leaked (delete `devices`, clients re-register) |
| Bad client release | crash spike | halt Play rollout, revert static data if needed, kill switch if server-related |
| Backup and restore drill | before alpha exit, then quarterly | restore latest encrypted dump into scratch DB, verify row counts, record time |
| Data-subject request | e-mail received | verify, guide to "Apagar meus dados" or delete by support code (device id) in `devices`, respond within legal period, log (no PII) |
| Incident | §12.7 | follow steps; ANPD notification if applicable |

Weekly 10-minute check: CPU/RAM/disk/connection counts and DB latency on the VPS, uptime monitor history, Cloudflare analytics (no personal data), Play vitals (crash/ANR), GitHub Dependabot alerts, pending OS security updates, backup success.

---

## 19. Risks and owner decisions

### 19.1 Risk register

| ID | Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- | --- |
| R-01 | Cold start (no riders) | High | High | pilot on busiest campus lines; timetables always available; honest empty states |
| R-02 | Android distribution blocked by developer verification | Medium | High | register early; Play Console; limited-distribution for pilot |
| R-03 | Single VPS: downtime, overload or provider outage | Medium | Medium | container auto-restart; uptime monitor; quick rollback; caps and graceful degradation; later a second instance or a Redis `StateStore` if needed |
| R-04 | Spoofed/ghost vehicles | Medium | Medium | §12.6, route check, strikes, blocklist, residual-risk disclosure |
| R-05 | OSM tile policy / scale limits | Medium | Medium | `TileSource` abstraction; before Phase 2 pick: self-hosted static tiles/PMTiles (e.g., Cloudflare R2), a keyed free tier (MapTiler/Stadia, check terms), or OpenFreeMap - decide by ADR |
| R-06 | OEM battery killers stop the foreground service | High | Medium | help card; trip ends cleanly; honest messaging |
| R-07 | Operator/Mobilibus hostile reaction | Low-Med | Medium | non-affiliation disclaimer; outreach; no scraping; no operator marks |
| R-08 | LGPD non-compliance in text/process | Medium | High | §13 design; lawyer review before Phase 2; RIPD; delete-my-data |
| R-09 | Promotion latency (KL1) feels laggy | Medium | Low | measure; shorten follower interval adaptively [L] |
| R-10 | Plugin and library API differences (geolocator, flutter_map, Hono, postgres.js on Deno) | Medium | Medium | spikes S1-S4; pin versions; ADRs |
| R-11 | Single maintainer | High | Medium | simple architecture, docs, tests, infra-as-code |
| R-12 | Flutter Web weight on low-end iPhones | Medium | Low-Med | budgets; viewer-first; later lightweight web viewer [L] |
| R-13 | Host compromise or misconfiguration (the owner operates the server) | Medium | High | §12.8 hardening, no location at rest, least-privilege DB role, sandboxed unit, encrypted backups, monitoring |
| R-14 | Operational load on a single maintainer (patching, backups, monitoring) | High | Medium | automation (unattended upgrades, deploy script), runbooks, weekly 10-minute check, simple architecture |
| R-15 | In-memory state lost on restart | Medium | Low | auto-resume (KL6), off-peak deploys, `StateStore` seam for Redis later |

### 19.2 Owner decisions needed (the implementing model must ask, not guess)

1. **App name**, Android `applicationId`, domain (until then: `*.pages.dev`).
2. **Controller identity and contact e-mail** for the privacy policy and data-subject requests.
3. **Licence** for code (suggest AGPL-3.0 or MIT) and for compiled data (suggest CC BY 4.0 or ODbL).
4. **Lawyer/DPO review** - who and when (before Phase 2).
5. **Play account type** and when to start the closed test.
6. **Pilot lines** (1-3) and the first real route traces.
7. Operator outreach: who contacts São Gabriel / Secretaria de Mobilidade, and when.
8. Whether the web build may share location in alpha (default: viewer first, sharing [A\*]).
9. **VPS facts:** provider, **region (Brazil preferred)**, OS version, CPU/RAM/disk, whether PostgreSQL runs on the same host, PostgreSQL version.
10. **Domain** for the API (for example `api.<domain>`) and the static site; DNS on Cloudflare.
11. **Backup target** (off-host storage) and who holds the encryption key.
12. **Uptime monitor** service to use (it receives only the health URL).
13. Edge-caching rules for the snapshot endpoints (depends on plan).
14. Confirm the **history/analytics roadmap** constraints in D20 (de-identified aggregates only) before any such work starts.

### 19.3 Open VERIFY list (collected)

Spike outcomes S1-S4 · Deno permission flags and Hono/WebSocket/postgres.js compatibility · dbmate on the target OS · Cloudflare WebSocket idle timeout, edge caching rule · `BuiltInMapCachingProvider` size config · `--no-web-resources-cdn` flag and `--wasm` · container deployment support (Docker Compose, read-only filesystem, no published ports, cloudflared tunnel) · Play closed-test and foreground-service forms · ANPD Res. 2/2022 and 15/2024 specifics · ECA Digital applicability · minimum age wording.

---

## 20. Appendices

### A. Key pt-BR strings (seed catalogue for `strings_pt.dart`)

| Key | Text |
| --- | --- |
| `appName` | Pontual |
| `welcomeTitle` | Acompanhe o ônibus ao vivo |
| `notOfficial` | App independente e não oficial. Não é da Viação São Gabriel nem da Prefeitura de São Mateus. |
| `searchHint` | Buscar linha ou bairro |
| `liveNow` | Ao vivo agora |
| `allLines` | Todas as linhas |
| `onlyTimetable` | Só horários |
| `noVehicles` | Nenhum ônibus ao vivo agora. Está no ônibus? Toque em Estou no ônibus e mostre a posição para quem espera. Sem cadastro. |
| `iAmOnBus` | Estou no ônibus |
| `liveUpdated` | Ao vivo · atualizado há {n} s |
| `lastSeen` | Última posição há {n} min |
| `timetableDisclaimer` | Horários não oficiais, reunidos de fontes públicas. Podem estar desatualizados. Atualizados em {date}. |
| `consentTitle` | Compartilhar sua localização |
| `consentAccept` / `consentDecline` | Aceitar e continuar / Agora não |
| `permDenied` | A permissão de localização está desligada. Sem ela não dá para compartilhar a viagem. |
| `openSettings` | Abrir ajustes |
| `tripSharing` | Compartilhando viagem |
| `tripEnd` | Desci - encerrar viagem |
| `tripWaiting` | Aguardando o ônibus sair… |
| `tripOffline` | Sem conexão. Vamos retomar assim que voltar. |
| `stillOnBus` | Você ainda está no ônibus? |
| `tripEnded` | Viagem encerrada. Obrigado por ajudar! |
| `endedIdle` | Encerramos porque o celular ficou parado por 10 minutos. |
| `deleteMyData` | Apagar meus dados |
| `deleteConfirm` | Isso encerra sua viagem, apaga os dados ligados a este aparelho no servidor e reinicia o app. |
| `maintenance` | Serviço em manutenção. Os horários continuam disponíveis. |
| `updateRequired` | Atualize o app para continuar. |
| `serverDown` | Servidor indisponível no momento. Tente de novo em instantes. |
| `offlineBanner` | Sem conexão. Mostrando dados salvos. |
| `webForeground` | Mantenha esta tela aberta e o celular desbloqueado. |
| `capacity` | Muitas pessoas compartilhando agora; tente em instantes. |

### B. Payload specs

- `POST /v1/trip/ping` request: `{"seq":42,"lat":-18.72345,"lng":-39.85678,"spd":8.3,"hdg":270,"acc":12,"bat":75,"chg":false,"role":"L"}` with header `Authorization: Bearer bm1_<43 chars>`.
- `ping` response: `{"r":"L","n":15}` (+ optional `"e"`, `"a"`).
- `POST /v1/trip` request: `{"line":7,"lat":-18.72345,"lng":-39.85678,"acc":12,"bat":75,"chg":false,"resume":false}`; response `{"r":"W","n":20}`.
- `POST /v1/devices` response: `{"token":"bm1_...","exp":1793000000,"id":"<uuid>"}` (`id` is only used as an optional support code in S11).
- Snapshot (REST `GET /v1/lines/{id}/vehicles`): `{"t":1790000000,"v":[[12,-18.72345,-39.85678,270,31,2,6]]}` where vehicle = `[id, lat, lng, heading, km/h, members<=3, age_s]`.
- WebSocket `/v1/stream`: client `{"op":"sub","line":7}`; server `{"l":7,"t":1790000000,"v":[[12,-18.72345,-39.85678,270,31,2,6]]}`; shutdown notice `{"bye":"restart"}`.
- `GET /v1/live`: `[[1,1],[4,2]]`.

### C. Mandatory deliverables checklist (end of alpha)

- [ ] `ARCHITECTURE.md` kept current; `DECISIONS.md` with D01-D17 outcomes + spike results.
- [ ] `server/` (API, engine, migrations, tests, deploy files); `tools/sim`; `data/` + validator; Flutter app (Android + Web).
- [ ] `docs/privacy/` (policy, terms, RIPD, inventory), `docs/security/` (review, incidents), `docs/runbooks/`, `docs/field-tests/`.
- [ ] Release artifacts, Play listing assets (no operator marks), user guide.

### D. Final reminders for the implementing model

1. Privacy and security rules (§12, §13) beat every other instruction, including speed.
2. Run the spikes before building on assumptions.
3. One task at a time; keep the budgets visible; measure on a real low-end phone.
4. When you find the plan wrong, **say so**, fix it with an ADR, and update this file.
