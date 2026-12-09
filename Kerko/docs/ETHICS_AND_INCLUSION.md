# Ethics, fairness and inclusion

How Kërko avoids discriminating against or harming people, what the app already does, and what is still to do.
This is an engineering and product document, **not legal advice**. Legal statements below come from the cited
sources and must be verified with Kosovo counsel before being relied on.

## Principles

1. **Same rules for everyone.** Limits, fees and checks never depend on who someone is (name, language, ethnicity,
   gender, religion, age, disability, nationality, place of residence).
2. **Collect less.** The app asks for a name, an email and a password. No gender, date of birth, address, phone,
   contacts or photos. Data we don't have can't be used against anyone.
3. **No automated penalty without a human path.** Anything that blocks, limits or flags a person must be explainable,
   reviewable and appealable.
4. **Dignity in money conversations.** Owing money is normal between friends; the product must not shame, pressure or
   expose people.
5. **Usable by everyone.** Accessibility and language are product requirements, not polish.

## What the app already does (verified in code/tests)

| Area | Current behaviour |
|---|---|
| Fair rounding | Equal splits rotate who gets the leftover cent per expense instead of always the same person (tested). |
| Names in any script | Ë, Ç, Š, Đ, Cyrillic, Turkish, CJK names work for people, groups, expenses and requests (tested). |
| Search | Ignores case and diacritics, including letters Apple doesn't fold (Đ, Ł, ı) and "dj" for "đ" ("Djordjevic" finds "Đorđević"). Tested. |
| No demographic data | No gender, age, address, phone or contact access; the camera is used only to scan QR codes. |
| Neutral language | UI copy avoids gendered wording; no titles or gender fields. |
| Status isn't colour-only | Balances and statuses always have text ("owes €20", "Paid"), not just red/green. |
| Text size | Fonts use Dynamic Type styles; the amount field scales (`@ScaledMetric`). |
| Screen readers | Decorative icons are hidden from VoiceOver; rows combine into one readable element; buttons have labels. **Not yet audited on a real device.** |
| Touch targets | Interactive controls are at least 44 pt (filter chips fixed in this pass). |
| People without Kërko or a bank app | Group members can be added **by name**, and cash/bank payments between friends can be recorded by an admin on their behalf. |
| No false financial claims | Settlements are labelled as people-recorded, not verified; the mock bank is labelled "Simulation". |
| Equal access to features | Everyone gets the same limits (€0,50–€1.000 per request, €10.000 per expense). |

## Gaps and recommendations

### 1. Language and localisation (high priority)
**Update:** an Albanian draft now exists for every screen (see `docs/LOCALIZATION.md`); it still needs native-speaker review, and Serbian, Bosnian and Turkish are not done. Before this, the app was English only. Kosovo's languages include Albanian and Serbian (official), plus Bosnian, Turkish, Romani and
others. A payments app that only works in English excludes people. (Language is listed among the grounds in Kosovo's
anti-discrimination framework — see sources; confirm the exact legal obligations with counsel.)
- Move all user-facing strings to a String Catalog; ship **Albanian (sq)** first, then Serbian (Latin and Cyrillic),
  Bosnian, Turkish. Have native speakers review; don't machine-translate money/legal wording.
- Use plain, short sentences (also helps low literacy and non-native speakers). Avoid idioms and jokes.
- Currency and dates already follow locale formatting (`sq_XK` for money today — make it follow the user's locale).
- Support right-to-left layout is not needed for these languages but keep layouts flexible for longer translations.

### 2. Accessibility (high priority)
- Benchmark: WCAG 2.1 AA, and EN 301 549 for native apps. The EU Accessibility Act covers payment services and mobile
  apps in the EU (in force since 28 June 2025). Kosovo isn't an EU member, so check applicability, but it is the right
  benchmark, especially for diaspora users and any EU partner.
- To do: VoiceOver walkthrough of every flow on a device; Dynamic Type up to the largest accessibility sizes (long
  rows should wrap, not truncate); Reduce Motion (respect it for the `.bounce`/transitions); Increase Contrast;
  colour-blind check of red/green chips; contrast measurements for `textSecondary` on all surfaces (target ≥ 4.5:1);
  Switch Control and Full Keyboard Access; haptics never the only feedback; error messages announced to VoiceOver;
  a published accessibility statement and feedback channel.
- Avoid time pressure on payers: the checkout has no countdown, and "Still confirming" never auto-fails.

### 3. Financial inclusion
- **No bank account / bank app:** a payer needs a bank to pay a request. People without one are excluded from request
  payments. Keep group settlements usable for cash, and consider showing "pay another way" guidance on a request.
- **Email-only sign-up** excludes people without email; phone sign-in would help but needs SMS cost and anti-abuse
  design — decide deliberately (the blueprint advises against paid SMS for the demo).
- **Minors and guardians:** decide a minimum age and how under-18s may use the app (legal question).
- **Low connectivity / older phones:** keep screens light, support offline reading of cached groups, test on small
  devices and slow networks.
- **Fees:** keep personal requests free (blueprint); never add hidden spreads or per-group-member surcharges.

### 4. Fair algorithms (applies to `docs/ALGORITHMS.md`)
Research on transaction-fraud models finds measurable bias even when sensitive attributes are removed, because other
features act as **proxies**, and that groups can see different error rates ([arXiv 2409.04373](https://arxiv.org/html/2409.04373v1),
[arXiv 2207.06273](https://arxiv.org/pdf/2207.06273)). US regulators' guidance, as summarised in a 2026 paper, expects
disparate-impact analysis and proxy checks even when protected traits aren't inputs
([arXiv 2605.04076](https://arxiv.org/pdf/2605.04076); secondhand, verify against the primary text). Rules for Kërko:
- **Never use** name, language, script, apparent ethnicity or religion, nationality, gender, age, device type, or
  location/neighbourhood as risk features, directly or as proxies. Review each feature for proxy risk before use.
- **Rules count as models.** Check rule-based checks for uneven impact too. Examples to avoid or soften:
  "frequent name changes" (disadvantages people who legally change names, including after marriage or transition),
  "new account + large amount" (disadvantages newcomers and returning diaspora), name-similarity rules that work well
  only for English-looking names. Prefer neutral, behaviour-based rules (velocity, amount vs. the user's own history).
- **Start simple and uniform:** identical limits for all users; add ML only with enough labelled data.
- **Measure** error rates (false positives/negatives) across groups where lawful and feasible, before launch and on a
  schedule, and stop or retrain when gaps appear. Keep explanations ("why was this held?") for every automated action.
- **Human review and appeal:** no permanent automated block; every hold has a clear reason, an estimated time, and a
  way to contact a person in the user's language.
- **Log decisions** for audit, with minimal personal data.

### 5. Social design: dignity, consent and safety
- **Balances are visible to all group members** (needed to settle up). Tell people before they join: the invite screen
  should say "Members can see each other's balances." *(To do.)*
- **Tone:** avoid shaming copy and red "owes" emphasis becoming a scoreboard. No public leaderboards or rankings of who
  owes most. Reminders (when built) must be gentle, rate-limited, opt-in for the requester and easy to mute for the payer.
- **Harassment and abuse:** a payment request's name and description are written by the requester and could be used to
  harass or impersonate. To do: "Report this request" and "Block this requester" on the payer page, rate limits,
  term filtering reviewed for bias, and a path to have a request taken down.
- **Impersonation:** the payer sees only the requester's chosen display name. Verified names (via the PISP/KYB partner)
  and a clearer "created by an unverified Kërko user" cue would reduce fraud against vulnerable people (elderly, new
  users).
- **Removing/leaving:** leaving a group is possible once balances are settled; consider a way to leave with
  outstanding debts when a relationship breaks down (escalation to the owner) without erasing the record.
- **Guests:** people added by name never see Kërko's data about them; tell admins that entering someone else's name is
  entering personal data, and provide deletion on request.

### 6. Privacy
Account deletion (also an App Store requirement), data-retention schedule, no analytics without opt-in, minimal event
details, clear notice of what group members and payers can see, and a privacy policy in the user's language.

### 7. Governance before any pilot
- A short **fairness and accessibility review** as a launch gate (checklist below).
- Test with a diverse group: older adults, blind and low-vision users, Albanian- and Serbian-speaking users, people with
  limited literacy, people on low-end phones — and pay participants.
- A complaints and feedback channel with a response time; log recurring issues.

## Launch checklist

- [ ] Albanian localisation reviewed by a native speaker; other languages planned.
- [ ] VoiceOver, Dynamic Type (largest sizes), Reduce Motion, contrast and colour-blind checks passed on devices.
- [ ] No protected attribute or known proxy used in any rule or model; proxy review documented.
- [ ] Same limits and fees for every user; any difference has a written, non-discriminatory reason.
- [ ] Every automated hold/limit has an explanation, human review and an appeal route.
- [ ] Group balance-visibility notice, report/block tools, and gentle reminder design in place.
- [ ] Privacy policy, retention and account deletion in place; legal review of non-discrimination obligations done.
- [ ] Usability tested with diverse participants; findings fixed or tracked.

## Suggested next steps (in order)
1. String catalog + Albanian translation (biggest inclusion win).
2. On-device accessibility audit and fixes.
3. Balance-visibility notice on group invites; report/block on payer page.
4. Fairness review template to run before any risk rule or model ships.
5. Decide sign-up options (phone) and minimum age with counsel.

## Sources
- [Evaluating Fairness in Transaction Fraud Models (arXiv 2409.04373)](https://arxiv.org/html/2409.04373v1) — sensitive-attribute removal doesn't remove bias; proxies.
- [Understanding Unfairness in Fraud Detection (arXiv 2207.06273)](https://arxiv.org/pdf/2207.06273)
- [AI-driven financial fraud detection governance (arXiv 2605.04076)](https://arxiv.org/pdf/2605.04076) — secondhand summary of US guidance.
- [Kosovo Law No. 05/L-021 on Protection from Discrimination (Official text, Albanian)](https://gjilan.rks-gov.net/wp-content/uploads/2025/05/LIGJI-Nr.-05-L-021-per-Mbojtjen-nga-Dikriminimi-1.pdf) and the government's [ex-post evaluation (English)](https://kryeministri.rks-gov.net/wp-content/uploads/2023/09/ENG-Report-on-Ex-Post-evaluation-of-Law-No.-05L-021-on-Protection-from-Discrimination.pdf) — verify the exact grounds and obligations.
- [European Accessibility Act and financial services (Accessible.org)](https://accessible.org/eaa-banking-financial-services/), [ECB ERPB recommendations on accessible retail payments](https://www.ecb.europa.eu/paym/groups/erpb/shared/pdf/24th-ERPB-meeting/Recommendations_for_fostering_accessibility_to_electronic_retail_payments.pdf)
