<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="web/public/brand/myweli_lockup_horizontal_white.svg">
    <img alt="MyWeli" src="web/public/brand/myweli_lockup_horizontal_black.svg" width="260">
  </picture>
</p>

<p align="center">
  Beauty and wellness booking for Côte d'Ivoire: a marketplace for clients, and the software salons run on.
</p>

<p align="center">
  <a href="https://www.myweli.com">Website</a> ·
  <a href="https://www.myweli.com/professionnels">For salons</a> ·
  <a href="https://apps.apple.com/ci/app/myweli-pro/id6805272779">MyWeli Pro on the App Store</a> ·
  <a href="https://play.google.com/store/apps/details?id=com.myweli.pro">MyWeli Pro on Google Play</a>
</p>

<p align="center">
  <a href="https://github.com/Zaslons/myweli/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/Zaslons/myweli/actions/workflows/ci.yml/badge.svg?branch=main"></a>
</p>

## What it is

Clients find a salon, barber, nail bar or spa, choose services and a time, and book online at any hour. Salons manage their calendar, team, clients and deposits in **MyWeli Pro**.

It is built for the local market: in French, priced in FCFA, organised by city and commune, and with deposits by Mobile Money (Wave, Orange Money, MTN, Moov). **MyWeli never holds funds.** The client pays the salon directly and attaches a screenshot as proof.

## Status

As of 30 December 2026:

| Product | For | State |
|---|---|---|
| Website | Clients and salons | Live at [myweli.com](https://www.myweli.com) |
| MyWeli Pro | Salons | Released on the [App Store](https://apps.apple.com/ci/app/myweli-pro/id6805272779) and [Google Play](https://play.google.com/store/apps/details?id=com.myweli.pro) |
| MyWeli | Clients | Not released yet: submitted to Apple, in closed testing on Google Play |
| Admin console | The MyWeli team | In use, private |
| API | All of the above | Live |

## Features

**Clients** (website and MyWeli app)

- Search by service, city and commune, in a list or on a map
- Salon pages with services, prices, team, photos and reviews
- Booking with several services, a chosen professional and live availability
- Rescheduling, cancelling and rebooking
- Favourites, reviews after a visit, and reminders 24 hours and 2 hours before

**Salons** (MyWeli Pro and the website's Pro space)

- Day calendar for the whole team, with bookings entered by hand for walk-ins and phone calls
- Services, team, opening hours, breaks and photos
- Client list with history, notes and tags
- Deposit rules and review of deposit proofs
- Revenue by service, team member and booking channel
- Team access by role, and several salons under one account

**MyWeli team** (admin console)

- Salon approval and identity checks
- Review moderation, disputes, client and salon support
- Audit log of every change

Sign-in uses Google, Apple or a code sent by email, depending on the platform. SMS and WhatsApp messages are not switched on yet.

## How it is built

```mermaid
flowchart LR
  A["MyWeli<br/>iOS · Android"] --> API
  B["MyWeli Pro<br/>iOS · Android"] --> API
  C["Admin console<br/>Flutter Web"] --> API
  D["Website<br/>Next.js"] --> API
  API["REST API<br/>dart_frog"] --> DB[("PostgreSQL 16")]
  API --> R2["Images<br/>Cloudflare R2"]
  API --> N["Push and email<br/>FCM · Resend"]
```

| Folder | What it holds | Main tools |
|---|---|---|
| [`mobile/`](mobile/) | Both apps and the admin console, from one codebase | Flutter, Provider, go_router |
| [`web/`](web/) | Public pages, client accounts, and the Pro space | Next.js, React, TypeScript, Tailwind |
| [`backend/`](backend/) | The REST API | Dart, dart_frog, PostgreSQL |
| [`infra/`](infra/) | Hosting and monitoring | Google Cloud Run and Cloud SQL, Cloudflare |
| [`tool/`](tool/) | Store builds, screenshots and marketing videos | Shell, Python |
| [`docs/`](docs/) | Product, design and engineering documents | |

The API contract, [`docs/api/openapi.yaml`](docs/api/openapi.yaml), is the reference for every client. The website's TypeScript types are generated from it.

## Run it locally

You need Flutter at the version pinned in [`mobile/pubspec.yaml`](mobile/pubspec.yaml), with Xcode or Android Studio. The API also needs the Dart SDK (included with Flutter), and the website needs Node 22.

### The apps

They run on sample data by default, so no server is needed. The sign-in code is `123456`.

```bash
cd mobile
flutter pub get
flutter run --flavor consumer          # MyWeli
scripts/run_pro.sh <device-id>         # MyWeli Pro: picks the right entry for iOS or Android
```

### The API

```bash
dart pub global activate dart_frog_cli   # once
cd backend
dart pub get
dart pub global run dart_frog_cli:dart_frog dev
```

It answers on `http://localhost:8080` with sample salons kept in memory. To keep data between runs, start PostgreSQL with Docker and pass its address:

```bash
docker compose up -d
cd backend
DATABASE_URL=postgres://postgres:postgres@localhost:5432/myweli \
  dart pub global run dart_frog_cli:dart_frog dev
```

### The website

It needs the API running.

```bash
cd web
cp .env.example .env.local
npm install
npm run dev                            # http://localhost:3000
```

### An app or the admin console against the local API

```bash
cd mobile
flutter run --flavor consumer \
  --dart-define=USE_API_BACKEND=true \
  --dart-define=API_BASE_URL=http://localhost:8080   # Android emulator: http://10.0.2.2:8080
```

The admin console has no sample data and always needs the API: [`mobile/README.md`](mobile/README.md) has its command. [SETUP.md](SETUP.md) has more detail, including installing Flutter.

## Checks

Every pull request must pass CI. To run the main checks yourself:

| Folder | Commands |
|---|---|
| `mobile/` | `dart format .` · `flutter analyze --fatal-infos` · `flutter test` |
| `backend/` | `dart format .` · `dart analyze --fatal-infos` · `dart test` |
| `web/` | `npm run lint` · `npm run typecheck` · `npm test` · `npm run e2e` |

CI also runs a full booking against a real server and database, checks page speed and app size, and scans for secrets and vulnerable dependencies. A separate workflow checks the live site every day.

## Documentation

| Document | What it covers |
|---|---|
| [Product requirements](docs/PRD.md) | Vision, market and scope |
| [Module map](docs/MODULES.md) | Each part of the product and its state |
| [Backlog](docs/BACKLOG.md) | What is next, and the decisions taken |
| [Backend guide](docs/BACKEND.md) | Architecture, security model and testing |
| [Web guide](docs/WEB.md) | Architecture, rendering and conventions |
| [Design system](docs/design/SYSTEM.md) | Colours, type, components and accessibility |
| [Design specs](docs/design/README.md) | One document per feature, written before the code |
| [Deployment](docs/DEPLOYMENT.md) | What runs where, and how it is released |

Changes are logged one file at a time in [`docs/roadmap/entries/`](docs/roadmap/entries/). Run `./tool/roadmap-log.sh` to read them, newest first.

## License

Copyright © MyWeli. All rights reserved. The code is public to read, but no license is granted to use, copy or distribute it.
