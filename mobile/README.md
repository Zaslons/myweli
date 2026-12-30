# MyWeli mobile

The Flutter codebase behind three products:

| Product | Entry file | Runs on |
|---|---|---|
| MyWeli (clients) | `lib/main.dart` | iOS, Android |
| MyWeli Pro (salons) | `lib/main_pro.dart` on iOS, `lib/main_pro_android.dart` on Android | iOS, Android |
| Admin console (MyWeli team) | `lib/main_admin.dart` | Web |

## Run

```bash
flutter pub get
flutter run --flavor consumer          # MyWeli
scripts/run_pro.sh <device-id>         # MyWeli Pro: picks the entry for the device
```

Both apps use sample data unless you pass `--dart-define=USE_API_BACKEND=true` and an `API_BASE_URL`. The sign-in code on sample data is `123456`. The admin console always needs the API:

```bash
flutter run -d chrome --web-port 3000 -t lib/main_admin.dart \
  --dart-define=USE_API_BACKEND=true \
  --dart-define=API_BASE_URL=http://localhost:8080
```

Keep port 3000: it is the only browser address a local API accepts by default. To use another, or to run the website at the same time, start the API with `WEB_ORIGINS` set to the addresses you need, separated by commas.

## Structure

| Folder in `lib/` | What it holds |
|---|---|
| `core/` | Theme, routing, dependency injection, networking and helpers |
| `models/` | Data models, shaped like the API contract |
| `services/` | Interfaces, with one implementation for the API and one for sample data |
| `providers/` | State |
| `screens/`, `widgets/` | The interface |

## Checks

```bash
dart format .
flutter analyze --fatal-infos --fatal-warnings
flutter test
```

Image tests only run on Linux. To regenerate their pictures, use `../tool/update_goldens.sh`.

## Store builds

Always use [`../tool/release_build.sh`](../tool/release_build.sh), never `flutter build` alone. Version numbers are in [`store_versions.yaml`](store_versions.yaml), and the steps are in [the deployment guide](../docs/DEPLOYMENT.md), Phase F.

Design rules: [the design system](../docs/design/SYSTEM.md).
