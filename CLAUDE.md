# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Rules for Claude

- Kullanıcıya her zaman Türkçe cevap ver.
- `tools\test_cihazi.ps1` gerçek Firebase projesine (`solar-6422e`) veri yazar; çalıştırmadan önce mutlaka sor.
- `firebase deploy` veya gerçek projeye yazan hiçbir komutu sormadan çalıştırma. `firestore.rules` değiştiyse önce kural testlerini çalıştır.

## Project

Flutter + Firebase app that monitors solar panel sites: live measurements from ESP32 devices, history, period energy/income reports, efficiency warnings. `README.md` (Turkish) is the authoritative description of the data model, roles and algorithms; `docs/KURULUM.md` covers setup and the device data protocol. Identifiers, Firestore field names, UI strings, comments and commit messages are in Turkish — keep new code consistent with that.

## Commands

```bash
flutter pub get
flutter run
flutter analyze --no-fatal-infos          # what CI runs
flutter test                              # all tests
flutter test test/report_service_test.dart                 # one file
flutter test test/report_service_test.dart --plain-name "<test name>"   # one test
```

CI runs `flutter test` with `TZ=America/New_York`: tests must not depend on the machine's time zone (panel-local time is `kPanelUtcOffset`, UTC+3, independent of the phone's zone). Shift local dates by calendar day (`DateTime(y, m, d ± 1)`), not `Duration(days: 1)`, which is 23/25 h across a DST change.

On Windows, Dart ignores the `TZ` environment variable (it uses the Windows time zone), so time-zone behavior cannot be verified locally: setting `TZ` before `flutter test` changes nothing. Trust the CI (Linux) result and never report a local run as "passed with TZ=America/New_York"; say that time-zone/DST tests are only verified on CI.

Firestore security rule tests (need Java + `firebase-tools`; uses emulator, project `demo-solar`):

```bash
cd rules-test && pnpm install && cd ..
firebase emulators:exec --only firestore --project demo-solar "cd rules-test && node --test firestore_rules.test.js"
```

Fake device without hardware (writes sample data to the real Firebase project as device `TEST-0001`): `powershell -ExecutionPolicy Bypass -File tools\test_cihazi.ps1` (`-Kirli` simulates a dirty panel, `-Gun 0 -Canli` streams live readings).

## Architecture

**No server code — Firebase Spark plan.** `functions/` contains only stray `node_modules`; there are no Cloud Functions. Everything a backend would normally do (hourly/daily summaries, calibration, efficiency warnings, reports) is computed in the Flutter client and written back to Firestore. `firestore.rules` is the only enforcement layer for authorization and data validation, so any change to who can read/write what must be made in the rules **and** covered in `rules-test/firestore_rules.test.js`, not just in the UI.

**Data flow:** ESP32 (`esp32/solar_cihaz/`) signs in via Auth REST as `cihaz-<id>@solarapp.local`, creates `cihazlar/{id}` (pairing code) and `paneller/{id}`, then writes raw readings to `paneller/{id}/dakikalik` (every ~10 min despite the name). The app derives `saatlik/` and `gunluk/` summaries from raw data; reports read daily summaries first and fall back to raw data for missing days, persisting completed days (48 h after day end) as summaries.

**Pairing & roles:** a user joins a panel by creating `paneller/{id}/uyelikler/{uid}` with the code; rules compare it against `cihazlar/{id}.eslestirmeKodu` (which users can never read). First member becomes `sahip`; later ones are pending requests until the owner approves. Roles `sahip | yonetici | izleyici` live in `paneller/{id}.roller`; the role table in README must stay in sync between rules and UI (`widget.role.canEdit` etc.).

**Legacy path:** panels with `eskiYol: true` read from the old single-panel `sensorVerisi/olcumler/...` paths. Always build collection paths through `PanelPaths` (`lib/services/panel_paths.dart`) rather than hardcoding `paneller/...` strings.

**App layering:**
- `main.dart` → `AuthStateChanges` → `AuthGate` (keyed by uid; resolves the user's panels, membership/pending state, role) → `SolarDashboardPage`, which owns the per-panel services/controllers and hosts the tabs in `screens/dashboard/` (live, charts, history, reports, settings).
- `services/` hold Firestore access (`SolarRepository` per panel, `PanelRepository`, `MemberService`, `AuthService`, `PerformanceService`, `ReportService`, `FcmService`, ...). `controllers/` are `ChangeNotifier`-style state holders for history/reports/dashboard settings. `utils/` are pure helpers (energy integration, chart building, cache parsing).
- `SolarRepository.detectTimestampType()` copes with `zaman_damgasi` stored as Timestamp, int ms, or int seconds — preserve that tolerance when touching queries.
- Expected-production model (`models/expected_production.dart`): one-time log-log calibration of `a`, `b` stored on the panel doc; "Verim düşük" when ratio < 70% for 3 consecutive sunny hours. See README for the formula.

**Testing approach:** no Firebase emulator or fake Firestore package in Dart tests. Services/widgets take optional injected dependencies (`firestore:`, `repository:`, `panelRepository:`, ...) and tests subclass or `implements`/`Fake` them by hand (see `test/auth_gate_test.dart`, `test/live_retry_test.dart`); use `SharedPreferences.setMockInitialValues`. Sample measurements are in `test/fixtures/`. Keep new services injectable the same way.

**Notifications:** without Cloud Functions there is no push while the app is closed; device-created `bildirimler` and efficiency warnings are shown while the app is open. FCM token registration is kept for a possible future Blaze upgrade.

**Firebase project:** `solar-6422e` (`.firebaserc`, `lib/firebase_options.dart`). Client API keys in those files are public by design.
