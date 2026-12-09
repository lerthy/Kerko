# Kërko

Payment requests for Kosovo, inspired by Tikkie. A requester creates a EUR request and shares a link. The payer picks their bank and approves in their own bank. Kërko marks the request paid only after a verified server-side provider notification.

> **This build is a simulation.** Every bank, the payment provider and the bank authorization screen are mock components, labelled as such in the UI. No real bank is contacted and no money moves.

The iOS app uses SwiftUI, with a Supabase backend (Postgres, row-level security, Edge Functions). It also has a local demo backend, so it runs with no configuration.

## Repository layout

```
Kerko/                 iOS app, Supabase backend, tests and technical docs
  README.md            how to run, test and what works today (start here)
  docs/                architecture, algorithms, Supabase setup, production readiness, localization
presentations/         PowerPoint decks (Intro, Intro 10 slides, Deep Dive, Prezantim in Albanian)
video-projects/        HyperFrames sources for the launch ad and promo, plus TTS voice samples
media/images/          thumbnail and screenshots
Kerko_Research_Paper_Kosovo_Albanian.pdf   research paper (Albanian)
```

Rendered videos (`*.mp4`) are not stored in git; they are ignored and rebuilt from `video-projects/`.

## Quick start

```bash
cd Kerko
open Kerko.xcodeproj     # pick the Kerko scheme and an iPhone simulator, then Run
./scripts/test-backend.sh   # backend migrations, RLS/SQL tests and Edge Function tests
```

Requirements: Xcode 27+, Swift 6.x. Full instructions, test commands and the status table are in [Kerko/README.md](Kerko/README.md).

## Status

A working simulation. Real payments would need a licensed payment initiation provider, bank coverage and regulatory clearance. See [Kerko/docs/PRODUCTION_READINESS.md](Kerko/docs/PRODUCTION_READINESS.md).
