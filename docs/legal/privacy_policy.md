# Privacy Policy

**Status:** Draft. To be reviewed by legal counsel and published at a stable URL (planned: `butlery.se/privacy` once BUT-680 lands).
**Last updated:** 2026-12-27
**Effective:** TBD upon publication.

## 1. Who we are

Butlery is a recipe management application operated by Malin Gisslén ("we", "us"). This Policy explains how we collect, use, store, and share your personal data, and the rights you have under the EU General Data Protection Regulation (GDPR).

If you have questions, contact: integritet@butlery.se.

## 2. What data we collect

| Category | Examples | Source |
|----------|----------|--------|
| Account data | Email, display name, password hash, MFA enrollment | You |
| Profile data | Avatar image, bio, language preference | You |
| Allergen & dietary preferences | Lactose intolerance, vegetarian, etc. | You |
| Recipes | Recipe content you create, import, or photograph | You |
| Social graph | Friend connections, group memberships, shared content, messages | You |
| Usage analytics | Feature usage events, session metadata, anonymous device identifier | App |
| Crash diagnostics | Stack traces, device model, OS version | App |
| Cooking activity | Recipes cooked, timestamps (used to surface "recent cooks" UI) | App |

We do NOT collect: precise geolocation, payment data (no monetization yet), microphone audio, contacts, or photo library beyond what you explicitly import. Voice input (see Section 5) uses the microphone but the audio is processed entirely on your device and is never collected, stored, or transmitted.

## 3. Allergens and dietary preferences

Allergen and dietary preference data may be treated as health-adjacent data under Apple's iOS Privacy Manifest framework (declared as `NSPrivacyCollectedDataTypeHealthAndFitness`). We use this data solely to (a) filter recipes you should avoid and (b) personalize menu suggestions. We do not share allergen data with third parties beyond the processors listed in Section 7.

**Shared allergies within your household (if you have consented):**

If you choose to share your allergy list with your household, its members — including anyone who joins later — can see the allergies and dietary choices you have entered, so the weekly menu can be planned around them. Allergy information is health data and is therefore processed on the basis of your **explicit consent (Art. 9(2)(a))**. Sharing is off by default, is per person, and can be withdrawn at any time, upon which the list is deleted immediately. The data never leaves your household, is never shared with third parties, and is not part of any public or aggregated figure.

If you shared with the newer consent text, or approved it later, your name is shown with your allergies, also to members under 18. The household then sees in “Who’s eating?” when a dish contains something you can’t eat, and the shopping list reminders can name you. If you shared with an earlier text, your allergies are shown without your name until you approve the newer one. Account holders aged 15–17 can share for themselves.

## 4. Legal basis (GDPR Article 6)

| Processing | Legal basis |
|-----------|-------------|
| Account creation + authentication | Contract (Art. 6(1)(b)) |
| Recipe & social data storage | Contract |
| Crash reporting | Legitimate interest (Art. 6(1)(f)) — service stability |
| Analytics (anonymized) | Legitimate interest |
| Allergen filtering | Explicit consent (Art. 9(2)(a)), asked before the first choice is saved |

## 5. On-device AI processing

We use on-device machine learning models for:

- **Ingredient recognition (NER):** identifying ingredient names in free-text recipes.
- **Recipe line classification:** distinguishing ingredient lines from instruction lines during import.
- **Voice input (speech-to-text):** when you use the microphone to speak your weekly-menu request, the audio is transcribed on your device by the KB-Whisper Swedish speech model (KBLab / National Library of Sweden). The audio is held only in temporary app storage for the duration of the transcription, is excluded from device backups, is deleted immediately afterwards, and is **never uploaded, stored, or sent to our servers**. Only the resulting text — which you can review and edit — is used, exactly as if you had typed it.

These models run locally on your device. The input text, images, and audio processed by these models are **not transmitted to our servers** as part of model inference. The models themselves are downloaded from our content delivery network (Firebase Storage) once per version and verified by SHA-256 hash before use.

Cloud-based AI processing (Gemini via Vertex AI) is used for recipe parsing from URLs, for the text under a video or post on YouTube, TikTok or Instagram, for pasted text in which the app itself finds at most two ingredients, and for OCR enhancement. When you trigger these features, the input is sent to Google Cloud's Vertex AI within the EU: text to the `europe-west4` region (the Netherlands) or to Google's EU multi-region (`eu`), and photos to Google's EU multi-region (`eu`). If the AI model is not available in one location, the other is used.

## 6. Data retention

- **Active account data:** retained for as long as your account exists.
- **Recipes you have deleted:** stay in the trash for **30 days** so you can restore them, and are then deleted automatically along with their photos. You can delete them for good or empty the trash sooner, and they are deleted with the account.
- **Deleted account data:** processed within **30 days** of your deletion request, except:
  - **Audit logs:** retained for **365 days** under the GDPR Article 17(3)(b) derogation (legal compliance with our cascade-delete logging obligations).
  - **Backups:** containing deleted data expire within **30 days** of the deletion request.
  - **Evidence in an ongoing content review:** if someone has reported content of yours and the review is not finished when you delete your account, the report, its counter and your identifier are kept until the review closes — and at most **180 days** from the deletion. The ground is GDPR Article 17(3)(e). You are told in-app when this happens, including what was kept and for how long.
  - **A report you made that is still being handled:** if you reported someone else's content and that case is not finished when you delete your account, the report is kept **without your identifier** but with what you wrote, until the case closes — and at most **180 days** from the deletion. The ground is GDPR Article 17(3)(b): we have to finish handling a report once it is made. You are told in-app when this happens.
- **Crash reports:** 90 days.
- **Analytics events:** 14 months (Firebase Analytics default).

## 7. Sub-processors

We share necessary data with the following sub-processors. All are GDPR-compliant and bound by data processing agreements.

| Sub-processor | Purpose | Data category | Region |
|---------------|---------|---------------|--------|
| Google Cloud — Firestore | Primary database | All user data | europe-west1 |
| Google Cloud — Authentication | Account auth + MFA | Email, password hash, MFA token | Global (EU-routed) |
| Google Cloud — Storage | Recipe images, exports | User-uploaded images | europe-west1 |
| Google Cloud — Cloud Functions | Server-side logic | Account deletion, content moderation | europe-west1 |
| Google Cloud — Vertex AI (Gemini) | Recipe parsing, OCR | Inputs you submit to AI features | Within the EU: europe-west4 or EU multi-region `eu` (text), EU multi-region `eu` (photos, otherwise europe-west4) |
| Google Cloud — Vision API | Image moderation (SafeSearch) | Uploaded images | europe-west1 |
| Google Cloud — reCAPTCHA Enterprise | App Check (anti-abuse) | Device attestation token | Global |
| Firebase Crashlytics | Crash reports | Stack traces, device metadata | Global |
| Firebase Analytics + GA4 | Anonymous usage metrics | Event names, session IDs | Global |

**Deferred (not yet active):**

| Sub-processor | When | Status |
|---------------|------|--------|
| RevenueCat | Subscription management | Not yet — monetization not implemented |

This list will be updated when we add or remove processors.

## 8. International transfers

Primary data is stored in the EU (`europe-west1`, Belgium). Some Google services (Authentication, Crashlytics, Analytics) are global by architecture. Where data leaves the EEA, Google uses Standard Contractual Clauses (SCCs) approved by the European Commission as the transfer mechanism.

## 9. Your rights (GDPR Articles 15–22)

You have the right to:

- **Access** your data (Article 15) — in-app data export under Account → Privacy & Data.
- **Rectify** inaccuracies (Article 16) — edit any field in-app, or contact us.
- **Erase** your data (Article 17) — in-app account deletion under More → Privacy and data. Exception: evidence in an ongoing content review is kept until the review closes, at most 180 days (Article 17(3)(e), see section 6), and a report you made that is still being handled is kept without your identifier, at most 180 days (Article 17(3)(b), see section 6). You are told if this applies to you, and you may complain to IMY or seek a judicial remedy.
- **Restrict** processing (Article 18) — contact us.
- **Data portability** (Article 20) — JSON export available in-app.
- **Object** to processing (Article 21) — contact us.
- **Withdraw consent** (Article 7(3)) — remove your allergies under Consents, or delete your account.
- **Lodge a complaint** with the Swedish Authority for Privacy Protection (IMY): https://www.imy.se

## 10. Children's privacy

Butlery accounts are for users aged 15 and over (see our Terms). We do not knowingly allow under-15s to create accounts.

**Managed diner profiles (children in a household).** An adult household member can create a "diner profile" for a child too young for their own account, so the household can plan meals around that child's needs. A diner profile holds the child's first name, a coarse age band, an avatar colour, and — only with separate, explicit consent — allergen and dietary information (health data, GDPR Article 9). These profiles are created and controlled by an adult who confirms they hold parental responsibility; that consent is recorded, versioned and timestamped, and can be withdrawn at any time in the "Min familj" screen, which erases the associated allergen data. A profile can be created without any allergen data.

A child's meal ratings (1–5 stars) are private to the household at the individual level — no one outside the household sees who rated what — but contribute, anonymously and only in aggregate, to a recipe's public average rating. Allergen and health data is never made public.

A child's data is shared only within the household, is included in that household's data export, and is deleted (or re-homed to a remaining household member) when an account is deleted, per our retention policy. If you believe a child's data has been stored without a guardian's consent, contact us and we will remove it.

## 11. Security

We use Transport Layer Security (TLS 1.2+) for all network traffic, certificate pinning on mobile clients, App Check attestation, and Firestore security rules to enforce per-user data isolation. Passwords are never stored in plaintext.

## 12. Changes to this policy

We will notify you of material changes via in-app notification and update the "Last updated" date above. Continued use after the change constitutes acceptance.

## 13. Contact

Data controller: Malin Gisslén
Email: integritet@butlery.se
