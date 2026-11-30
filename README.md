# Plume GPS

### *Travel light. Drive calm. Arrive easy.*

> A privacy-first, reliable navigation app that combines the best of Waze and TomTom, and adds what neither does well: convoy mode, calm routes, and multimodal multi-stop trips.

**Status:** Early development (solo project) — Android MVP: search, route comparison, turn-by-turn voice guidance, rerouting.

## Download (Android)

[![APK](https://github.com/ESomnard/plume-navigation/actions/workflows/apk.yml/badge.svg)](https://github.com/ESomnard/plume-navigation/actions/workflows/apk.yml)

**[⬇ Download the latest APK](https://github.com/ESomnard/plume-navigation/releases/latest/download/plume-navigation.apk)** · [all versions](https://github.com/ESomnard/plume-navigation/releases)

1. Open the link above on your Android phone and download `plume-navigation.apk`.
2. Open the file. If asked, allow your browser to *install unknown apps*.
3. To update, download the latest APK again and install it over the old one: settings and habits are kept.

Every push to `main` is tested and built automatically (`.github/workflows/apk.yml`). The app uses free public servers
(routing, search, map tiles): fine for personal use and a few friends, not for a large audience yet.

## Getting started

```bash
flutter pub get
flutter test                 # navigation logic, parsers, formatting
flutter run                  # on an Android phone or emulator
flutter build apk --debug    # build/app/outputs/flutter-apk/app-debug.apk
dart run tool/live_check.dart  # smoke test against the routing/search servers
dart run tool/readme_check.dart [plume-server]  # EV charging, meeting point, drivers' fuel prices
dart run tool/events_check.dart  # official road events (Bison Futé)
dart run tool/traffic_check.dart # live sensor speeds (Bison Futé) matched on a real route
```

- Task breakdown and technical decisions: [docs/TASKS.md](docs/TASKS.md)
- Self-hosted Valhalla + Photon: [server/docker-compose.yml](server/docker-compose.yml)
- Server URLs can be overridden with `--dart-define=PLUME_VALHALLA_URL=...`, `PLUME_PHOTON_URL`, `PLUME_STYLE_URL` (see `lib/config.dart`).
- Convoy mode needs the convoy server: `cd server/convoy && dart run bin/server.dart` (port 8090), then in the app *Réglages > Serveur du convoi* enter `http://<computer-ip>:8090` (same Wi-Fi). End-to-end check: `dart run tool/convoy_check.dart`.
- The Plume server also serves drivers' fuel prices (`/v1/fuel`) and clickable convoy invites (`/j/CODE`). Use another port if 8090 is taken: `dart run bin/server.dart 8091`.
- Release signing and iOS: [docs/RELEASE.md](docs/RELEASE.md).
- No GPS fix on the emulator? Set a location in the emulator's extended controls, pick a destination, then tap **Simuler**.

Code layout: `lib/core` (geo maths, formatting) · `lib/models` · `lib/services` (Valhalla, Photon, GPS, TTS, storage) · `lib/navigation` (pure-Dart navigation engine + simulator) · `lib/state` · `lib/ui`.

---

## Table of contents

1. [Vision](#vision)
2. [Problems with current GPS apps](#problems-with-current-gps-apps)
3. [Features](#features)
4. [What needs a large user base (and what doesn't)](#what-needs-a-large-user-base-and-what-doesnt)
5. [Tech stack](#tech-stack)
6. [Traffic data strategy](#traffic-data-strategy)
7. [Multimodal and multi-stop routing](#multimodal-and-multi-stop-routing)
8. [Security, privacy and legal](#security-privacy-and-legal)
9. [Monetization](#monetization)
10. [Cost estimate](#cost-estimate)
11. [Hosting](#hosting)
12. [Development roadmap](#development-roadmap)
13. [Contributing](#contributing)
14. [License and attribution](#license-and-attribution)

---

## Vision

Existing navigation apps are either community-driven but buggy and cluttered (Waze), or reliable but paid and less connected (TomTom). This project aims to take the strongest features of both and focus on:

- **Reliability first**: fewer gimmicks, more testing.
- **Privacy as a product feature**: no ads, no resale of location data.
- **Innovation that works without millions of users**: convoy mode, calm routes, vehicle profiles, multimodal trips.

## Problems with current GPS apps

Based on recent user reports and press coverage (to be re-verified over time).

### Waze
- Bugs: connection loss mid-trip, freezes, crashes, "No GPS / approximate position" messages, Android Auto issues.
- Questionable routes: detours through residential streets after some updates; alternative routes get saturated as more drivers use them.
- Unreliable reports: anyone can report non-existent hazards; police and speed cameras are not clearly distinguished.
- Battery and data usage, even in the background.
- Cluttered interface and too many notifications.
- Past security research showed fake traffic ("ghost cars") and user tracking were possible.

### TomTom (Go)
- Subscription only.
- Compatibility issues reported on Android Auto after some updates.
- Less community-sourced real-time information.

### Google Maps
- Not analyzed in depth here; general points only (privacy, data collection).

### How this project responds

| Problem | Planned solution |
|---|---|
| Bugs and instability | Fewer features, better tested; real-device tests; staged rollouts with rollback |
| Updates that break things | Public beta, clear release notes, no silent routing changes |
| Odd detours | "Stay on main roads" setting by default; only suggest a detour above a time-gain threshold |
| Saturated alternatives | Spread drivers across several alternatives |
| Inaccurate ETA | Show an honest range (e.g. 25-32 min) |
| Fake reports | Multi-user confirmation, auto-expiry, reliability score per contributor |
| Cluttered UI | Clean default mode, limited notifications, adjustable voice verbosity |
| Battery and data | No collection outside navigation, map updates over Wi-Fi only |
| Pricing and ads | Good free tier with no ads, reasonable paid tier |
| Privacy | Anonymized data, short retention, on-device processing when possible |
| Fake data attacks | Validate authenticity of incoming data, rate-limit accounts |
| Android Auto / CarPlay issues | Test every new iOS/Android release before shipping; fallback mode |

## Features

### Best of TomTom (target)
- Full offline navigation
- Accurate lane guidance
- No ads
- Control-zone alerts (in compliance with French law)
- EV charging planning
- Car integration (CarPlay, Android Auto)

### Best of Waze (target)
- Community reports (accidents, hazards, roadworks)
- Live rerouting based on real traffic
- Fuel prices
- Fun, customizable interface
- Share-your-arrival with contacts

### Unique features
- **Convoy mode**: see all vehicles of a group on the map, time gap between them, separation alerts, smart meeting point, join via a simple link (no account needed for guests).
- **Calm route**: fewer roundabouts, lane changes and stressful maneuvers, not only the fastest path.
- **Scenic / fun route** for bikers and leisure drives.
- **Smart stops**: breaks suggested based on driving time and meal time.
- **Suggested departure time**: "Leave at 7:40 instead of 8:00 to save 20 minutes."
- **Vehicle profiles**: motorhome, motorbike, truck, electric, trailer (height, weight, width).
- **Habit learning**: remembers what you avoid (tolls, city centers) without manual setup.
- **Safety extras**: fatigue break suggestions, warnings before dangerous spots, clear lane voice guidance.
- **Privacy by design**: your position stays on your device whenever possible.
- **Multimodal trips** and **multi-stop / multi-itinerary** planning (see below).

## What needs a large user base (and what doesn't)

**Needs many users (crowdsourced data):**
- Real-time traffic
- Community hazard reports and their confirmation
- Roadworks and closure detection
- Map corrections (can be offset by using OpenStreetMap)
- Place reviews (rest areas, chargers, parking)
- Collective learning of best routes

**Works with very few users:**
- Convoy mode
- Calm / scenic routes
- Vehicle profiles
- Offline mode
- Privacy features
- Personal habit learning
- Suggested departure time (using open or purchased traffic data)

**Compensating at launch:** use existing traffic data, focus on one dense region instead of the whole country, and ship community features later.

## Tech stack

Planned components (open source first):

- **Maps:** OpenStreetMap (ODbL, attribution required)
- **Routing engine:** Valhalla, OSRM or GraphHopper (Valhalla is the most complete: car, bike, truck, offline)
- **Map rendering:** MapLibre
- **Geocoding / address search:** Nominatim, Photon or Pelias
- **Voice guidance:** device text-to-speech
- **Mobile app:** Flutter or React Native (single codebase for iOS and Android)
- **Transit / multimodal:** OpenTripPlanner, MOTIS or Navitia, with GTFS / GTFS-Realtime / GBFS data
- **Multi-stop optimization:** Valhalla / OSRM built-in optimization, or VROOM for advanced cases

## Traffic data strategy

Highway radio is audio, not structured data, and RDS-TMC needs a dedicated receiver (obsolete and imprecise). Alternatives:

1. **French open data** (transport.data.gouv.fr): traffic, roadworks and road events, often in DATEX II format.
2. **Bison Futé / national road network** information.
3. **Highway operators** (Vinci, APRR, Sanef, etc.): some provide data or APIs, sometimes under contract.
4. **Local authorities**: many publish sensor, roadworks and closure data.
5. **Paid providers**: TomTom Traffic, HERE, INRIX (most complete, costly).
6. **Own users' speed data**, once the user base grows.

Limits: open data mostly covers major roads, updates slower than crowdsourcing, and formats vary by source.

**Strategy:** start with open data on highways and national roads, add a paid source if city coverage is needed, then complement with user-contributed speed data.

## Multimodal and multi-stop routing

### Multimodal trips
The user chooses the transport modes they accept and how far each is used (e.g. car to a train station, train, then shared bike). Settings: allowed modes, max transfers, max walking distance, accessibility, bikes on trains, price.

- **Data:** GTFS (schedules), GTFS-Realtime (delays), GBFS (bike/scooter sharing)
- **Hard parts:** merging data of different formats, missed connections, uneven data quality across cities
- **Realistic start:** car + train (park and ride) or bike + public transport in a pilot region

### Multi-stop and multiple itineraries
- **Multiple stops:** the app proposes the best order (with a "keep this order" option).
- **Compared alternatives:** 2-3 options (fast, calm, cheap) with total time, cost, walking, transfers and comfort level.
- **Combination:** stops + transports + comparison on one map, with mode-by-mode guidance.

**Rule:** smart defaults. Advanced options live in a separate menu.

## Security, privacy and legal

### Road safety
- Minimal interface while driving; voice first; no typing while moving.
- Avoid roads forbidden for the chosen vehicle (height, weight), one-way streets, level crossings, unpaved tracks.
- Show an "uncertain data" message instead of guessing.
- Clear terms of use (driver stays responsible).
- French rules on control-zone alerts and phone use to be checked with a lawyer.

### Privacy (GDPR)
- Location is highly sensitive data: collect the minimum, anonymize, delete after a few days.
- Clear, revocable consent; collection off outside navigation.
- Right of access and deletion; EU hosting preferred.

### Convoy mode specifics
- Sharing is always explicit and time-limited (stops on arrival).
- Visible indicator while sharing; expiring invite links; leave in one tap.
- Option to stop sharing before arrival so home addresses are not revealed.

### Technical security
- Validate the authenticity of incoming traffic and reports; limit what one account can send.
- HTTPS everywhere; encrypted storage; hashed passwords.
- API keys kept server-side.
- Rate limiting and bot detection.
- Regular dependency updates.
- Data breach plan (the CNIL must be notified within 72 hours for personal data breaches).
- Signed releases and staged rollouts with rollback.

## Monetization

Principle: free to navigate, paid for comfort. Never lock essentials.

**Free tier**
- Map, routing, voice guidance
- Basic convoy mode (2 people)
- Basic traffic and reports
- No ads

**Premium (about 20-30 EUR/year, to be tested)**
- Unlimited offline maps
- Extended convoy (more vehicles, trip history)
- Calm and scenic routes
- Advanced EV charging planning
- Vehicle profiles
- Driving and fuel-savings statistics

**Other revenue**
- One-time purchases (country map packs)
- Travel pass (7 or 30 days)
- B2B licenses for fleets, delivery, transport, rental companies
- Non-intrusive partnerships (charging booking, parking, tolls) with clear disclosure
- API for third-party developers

**Avoid:** in-trip ads, locking basic features, hard-to-cancel subscriptions, surprise trial conversions, selling location data.

**Best practices:** 14-30 day free trial without card, one-tap cancellation, renewal reminders, clear pricing, discounted annual plan.

## Cost estimate

All figures are **assumptions**, not verified data. Adjust to real prices.

Assumptions: 25 EUR/year subscription, about 15% store commission (about 1.75 EUR net per subscriber per month), 3% free-to-paid conversion.

| Scenario | Monthly costs | Break-even subscribers | Break-even users (3%) |
|---|---|---|---|
| A: solo, open data | about 600-800 EUR | about 350-450 | about 12,000-15,000 |
| B: with paid traffic data | about 7,500 EUR | about 4,300 | about 140,000 |
| C: A + two salaries | about 9,000 EUR | about 5,000 | about 170,000 |

Notes: staying on open data makes the project viable with about 10x fewer users; B2B contracts can accelerate (for example, 200 fleet vehicles at 5 EUR/month equals about 570 consumer subscribers); VAT, taxes, refunds and scaling server costs are not included.

## Hosting

- **NAS at home:** fine for development and a few testers. Do not expose ports directly (use a tunnel or VPN such as Cloudflare Tunnel or Tailscale), isolate in containers, back up, and do not store real users' location data on it. Home connections have limited upload, changing IPs, possible CGNAT, and no redundancy.
- **Rented server (recommended once external testers join):** a small server at a European host (OVH, Scaleway, Hetzner), roughly 20-50 EUR/month to start (estimate).

## Development roadmap

Estimates assume about 15-20 hours per week, solo. Adjust to your reality.

| Phase | Duration | Content | Deliverable |
|---|---|---|---|
| 0. Scoping | 2 weeks | Target, pilot region, tech choice, Git, test server | A map displayed on a phone |
| 1. Core | 2-3 months | Routing engine on pilot region, address search, route display, position tracking, turn-by-turn voice, rerouting | A real trip with the app |
| 2. Reliability | 1-2 months | Road tests, tunnels and signal loss, simple offline mode, battery use | Closed beta (5-10 friends) |
| 3. Differentiation | 2 months | Convoy mode, calm route, compared alternatives, privacy features | Convoy works with two cars |
| 4. Launch | 1-2 months | Rented server, security, GDPR, terms, store publication | Public app in pilot region |
| 5. Traffic and revenue | 2-3 months | Open traffic data, simple Premium, subscription tracking | First revenue |
| 6. Multi-stop and multimodal | 3-4 months | Multi-stop optimization, public transport in one region, combined trips | First multimodal version |
| 7. Later | - | CarPlay / Android Auto, fuel prices, EV charging, community reports, B2B | - |

Total: roughly 9-13 months for a solid public version (before the multimodal phase).

**Principles:** always ship a usable version before adding a feature; do not build your own routing engine or maps; test on real trips from phase 1; keep a "later" list to avoid scope creep.

## Contributing

The project is at an early stage. Ideas, issues and feedback are welcome. A contribution guide will be added once the core is in place.

## License and attribution

License: to be defined.

Map data (c) OpenStreetMap contributors, available under the Open Database License (ODbL). Other data sources keep their own licenses and must be credited accordingly.
