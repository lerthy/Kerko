# Localization

Languages: **English** (development language) and **Albanian (sq)**. Albanian is a first draft written for this project
and **must be reviewed by a native speaker before release**, especially money, legal and safety wording.

## How it works
- All user-facing text lives in `Kerko/Localizable.xcstrings` (String Catalog, ~400 strings). SwiftUI literals
  (`Text("…")`, `Button("…")`, `KField(title:)`) and `String(localized: "…")` in the domain layer both read from it.
- Text that is **data**, not interface (people's names, group names, request descriptions) is never translated.
- Group and payment events are stored as pieces (names, formatted amounts) and turned into a sentence at display time
  (`GroupEvent.localizedText`, `PaymentEvent.localizedText`), so history reads correctly in the viewer's language.
  Events saved before this change fall back to their English text.
- `STRING_CATALOG_GENERATE_SYMBOLS` is off (keys contain placeholders and punctuation).

## Switching language inside the app
- **Profile → Language** (English, Shqip, or System default) and a globe menu on the **welcome screen**.
- The choice is saved on the device (`UserDefaults`, key `kerko.language`) and applies immediately, with no restart:
  views read the language through the SwiftUI `locale` environment (`LanguageStore`), and non-view code (errors,
  statuses, history sentences, dates) goes through `loc("…")` and `Date.kFormatted`, which use the same language.
- Use `loc("…")` instead of `String(localized:)` in code outside views; it keeps the switch consistent.
- The screen tree is rebuilt when the language changes (state such as an open sheet is reset), while the selected tab
  is kept.

## Try it
- Simulator/device: Settings → General → Language & Region → add Albanian, or in Xcode edit the scheme → Run →
  Options → App Language → Albanian.
- UI test with screenshots of every main screen in Albanian:
  `TEST_RUNNER_KERKO_SHOTS=/some/dir xcodebuild test -scheme Kerko -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:KerkoUITests`

## Guard rails (tests)
`KerkoTests/LocalizationTests.swift` fails if any catalog string lacks an Albanian translation, if a translation's
placeholders (`%@`, `%lld`, …) don't match the English, or if `sq.lproj` is missing from the app.

## Adding a string
Write it as a normal SwiftUI literal or `String(localized:)`, build, then add its Albanian text in Xcode's catalog
editor (or edit the JSON). Avoid string concatenation: one sentence = one key, so translators can reorder words
(use positional placeholders `%1$@ … %2$@` when needed).

## Adding a language
Add the language code to `localizations.supported` in `Kerko.xcodeproj/project.xcproj`, add a localization block per
key in the catalog, and extend the tests. Serbian (Latin and Cyrillic), Bosnian and Turkish are the planned next ones.

## Translation decisions (for the reviewer)
- **Informal "ti"** to match the friendly, between-friends tone. Switch to the polite "ju" if brand voice prefers it.
- **Names are not declined.** Albanian changes names by case ("Arta" → "Artës"), which can't be done reliably for any
  name, so sentences are phrased to avoid it ("Pagesë nga Elira te Arta" rather than "Elira i pagoi Artës").
- **Gender-neutral wording** where the person is a variable ("ka për të paguar", not gendered adjectives).
- **"lidhje"** for link, **"kërkesë"** for request, **"shlyerje"** for settling up, **"ofrues"** for provider.
- Balance chips read "për të marrë / për të paguar" (to receive / to pay) rather than "owed / owes", which sounds like debt.
- Currency stays in the Kosovo style (`25,00 €`) in every language.

## Known gaps
- Server-side messages from Supabase (`kerko:…` errors and SQL text) are English; the iOS client maps the known codes.
- Audit text stored in the database (`payment_events.detail`) is English by design (exports, support).
- Dates and times follow the system language automatically; plurals are handled with separate keys (e.g. "1 person").
- No Serbian/Bosnian/Turkish yet, and no right-to-left support (not needed for these languages).
- Accessibility labels were translated with the rest, but a VoiceOver review in Albanian is still to do.
