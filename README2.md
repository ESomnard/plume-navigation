# Plume GPS

### *Travel light. Drive calm. Arrive easy.*

> A privacy-first, reliable navigation app that combines the best of Waze and TomTom, and adds what neither does well: convoy mode, calm routes, and multimodal multi-stop trips.

**Status:** Planning / early development (solo project)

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

### Ideas inspired by Amap (Gaode)

Amap, Alibaba's navigation app, is one of the most feature-rich apps in the world. Many details come from press releases and unofficial sources, so treat them as claims to verify. Features worth borrowing, sorted by realism for a solo project:

**Priority (feasible with some work)**
- **Lane-level guidance** with enlarged 3D views of complex junctions and lane-change timing (depends on OpenStreetMap lane data quality).
- **Accessibility**: wheelchair, visually impaired and hearing impaired navigation. A real differentiator.
- **Natural-language assistant**: breaks vague requests ("avoid tolls and stop for lunch") into route settings, using a language-model API, processed with privacy in mind.
- **EV charging**: charger search, prices, availability, announcements of free chargers on upcoming rest areas.
- **Cycling**: bike-lane detection, dedicated routes, slope indication (also useful for multimodal trips).
- **Walking**: pedestrian guidance, stairs detection, indoor navigation where plans exist.
- **Automatic start** (similar to Amap "Car Cruise"): detects usual trips when you get in the car, opt-in only, with privacy respected.
- **Offline navigation**, **lock-screen navigation**, music during navigation.
- **Rest-area and break reminders**, restriction and electronic-toll awareness (to verify for France).

**Later**
- Safety alerts (lane departure, blind spot, collision), which need sensors or a camera.
- Accident-prone zone warnings, using open accident data.
- Two-wheeler support: lane guidance and traffic-light countdown for scooters and motorbikes.
- Warning cyclists when a vehicle approaches from behind.
- "Arrived safely" position confirmation, close to convoy mode.
- Traffic-light countdown (depends on data few cities publish; to verify in France).

**Very hard or out of reach (for now)**
- Satellite SOS and offline detection of no-coverage areas.
- A live AI that reads the road and talks continuously ("Navigation Live").
- AR driving navigation, 3D venue tours, ride-hailing and global services.

**Note:** convoy mode is not unique to Amap (it offers team travel with live teammate positions and intercom). Plume GPS differentiates through privacy, the time gap between vehicles, a smart meeting point, and guest links without an account.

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

### Map data sources: is there anything better than OpenStreetMap?

It depends on the need. For a solo project, **OpenStreetMap (OSM) remains the best starting point**, complemented by other sources. Licenses and prices change often and must be re-checked before committing.

| Source | Strengths | Limits |
|---|---|---|
| **OpenStreetMap** | Free, flexible, offline possible, large community | Places and small businesses can be missing or poorly named |
| **Overture Maps** | Open base backed by large companies; merges OSM and other sources; strong for places/businesses | Licenses vary by layer (to verify); not enough alone for navigation |
| **HERE** | Professional navigation data (speed limits, truck restrictions, lanes) | Paid, strict terms |
| **TomTom Maps** | Strong for navigation and traffic | Paid |
| **Mapbox** | Easy tools, partly based on OSM with its own additions | Pay per use |
| **Google Maps Platform** | Very rich places data | Terms strongly restrict use (no mixing with other maps, no competing navigation); to verify |
| **IGN / BD TOPO (France)** | Very precise roads, open data | France only; needs conversion work |

| Need | Best option |
|---|---|
| Reliable roads and traffic rules | HERE or TomTom (paid), IGN / OSM (free) |
| Places and businesses | Overture Maps (or Google Places, with strict terms) |
| Free and open | OSM |
| Freshest data on small places | Community + mixed sources |

**Recommended path:**
1. Start with OSM for roads and navigation.
2. Add Overture Maps to improve place search.
3. Complete with IGN data in France where OSM is weak.
4. Later, consider HERE or TomTom once the business model allows it.

**To do before committing to any data source or provider:**
- [ ] Re-read the current license terms (what is allowed: commercial use, offline storage, mixing with other data, building a competing navigation app).
- [ ] Check the attribution requirements (for example, OSM's ODbL requires crediting contributors).
- [ ] Check current pricing, free-tier limits and what happens when usage grows.
- [ ] Check data coverage and freshness on the pilot region.
- [ ] Check the terms for storing and processing users' location data (GDPR).
- [ ] Note the date of each check in this repository, since licenses and prices change often.

### Place search: why some destinations are not found

A destination such as a company parking lot may be missing because it is absent from OSM, registered under another name or code, not understood by the geocoder (abbreviations like "ETZ2"), or tagged as private land. Large competitors benefit from years of community and commercial place data.

Planned fixes:
- Add missing places to OpenStreetMap (free, benefits everyone).
- Combine several place sources (OSM, Overture Maps, optionally a paid geocoder, license permitting).
- Use a tolerant geocoder (Photon or Pelias) with synonyms for acronyms and internal names.
- Let users drop a pin on the map or paste coordinates.
- Accept shared position links from other apps.
- Community-created places, validated by several users (once there is a user base).
- Remember previously chosen destinations.

### Map design: making the map beautiful

A map looks polished when it is custom-styled, not when it has better data. Key practices:
- **Simplify**: hide minor points of interest and small labels while navigating.
- **Clear road hierarchy**: thicker, higher-contrast main roads; secondary roads fade out.
- **Consistent, soft palette**, with a real night mode from the start.
- **One highly visible route color**, simple readable fonts.
- **Smooth camera**: slight 3D tilt, speed-based zoom, rotation along the road.
- **Smooth vehicle movement**: interpolate positions instead of jumping between raw GPS points.
- **Custom icons** (vehicle, markers, reports), drawn consistently.
- **Tools:** Maputnik (visual style editor for MapLibre) and open basemaps such as Protomaps, OpenFreeMap, MapTiler or Stadia as starting points (check licenses and pricing).
- The visual identity must be original to Plume GPS, not a copy of another app's design.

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
| 3. Differentiation | 2-3 months | Convoy mode, calm route, compared alternatives, privacy features, lane-level guidance, accessibility basics | Convoy works with two cars |
| 4. Launch | 1-2 months | Rented server, security, GDPR, terms, store publication | Public app in pilot region |
| 5. Traffic and revenue | 2-3 months | Open traffic data, simple Premium, subscription tracking | First revenue |
| 6. Multi-stop and multimodal | 3-4 months | Multi-stop optimization, public transport in one region, combined trips | First multimodal version |
| 7. Later | - | CarPlay / Android Auto, fuel prices, EV charging, cycling and walking modes, natural-language assistant, automatic trip start, community reports, safety alerts, B2B | - |

Total: roughly 9-13 months for a solid public version (before the multimodal phase).

**Principles:** always ship a usable version before adding a feature; do not build your own routing engine or maps; test on real trips from phase 1; keep a "later" list to avoid scope creep.

## Contributing

The project is at an early stage. Ideas, issues and feedback are welcome. A contribution guide will be added once the core is in place.

## License and attribution

License: to be defined.

Map data (c) OpenStreetMap contributors, available under the Open Database License (ODbL). Other data sources keep their own licenses and must be credited accordingly.
