# SafeShift — Platform setup runbook

How to set up a new SafeShift environment by hand, from an empty database to the first real job, and how
to keep it running day to day. Every step is done in the **admin console**. Nothing is seeded: every
value is entered by a person, checked, and written down in the [setup record](#appendix-a--setup-record).

The same steps work for a test environment, for production, and for a move to a new server. Hand this
document to the engineer doing the setup.

**Not covered here:** deploying the database, Edge Functions, apps or console; secrets and provider
credentials. Those belong to the deployment runbook. This document starts when the console opens and you
can sign in.

---

## Contents

1. [Before you start](#1-before-you-start)
2. [Order of setup](#2-order-of-setup)
3. [Step 1 — Your access](#step-1--your-access)
4. [Step 2 — Currencies and languages](#step-2--currencies-and-languages)
5. [Step 3 — Country](#step-3--country)
6. [Step 4 — Regions, cities and service zones](#step-4--regions-cities-and-service-zones)
7. [Step 5 — Vehicle catalogue](#step-5--vehicle-catalogue)
8. [Step 6 — Cargo catalogue](#step-6--cargo-catalogue)
9. [Step 7 — Documents and verification](#step-7--documents-and-verification)
10. [Step 8 — Money: providers, commission, taxes](#step-8--money-providers-commission-taxes)
11. [Step 9 — Pricing](#step-9--pricing)
12. [Step 10 — Trip rules: dispatch and cancellation](#step-10--trip-rules-dispatch-and-cancellation)
13. [Step 11 — Messages to customers and drivers](#step-11--messages-to-customers-and-drivers)
14. [Step 12 — Support, safety and ratings](#step-12--support-safety-and-ratings)
15. [Step 13 — Staff](#step-13--staff)
16. [Step 14 — Fleets](#step-14--fleets)
17. [Step 15 — Go-live rehearsal](#step-15--go-live-rehearsal)
18. [Running the platform](#running-the-platform)
19. [Adding a city or a country later](#adding-a-city-or-a-country-later)
20. [When something fails](#when-something-fails)
21. [Appendix A — Setup record](#appendix-a--setup-record)

---

## 1. Before you start

**You need**

- The console address for this environment and a **super admin** account (created during deployment).
- An authenticator app on your phone. The console asks for a second sign-in step on every sign-in.
- The business decisions for the launch market, agreed before you start. Use
  [Appendix A](#appendix-a--setup-record) to collect them: currency, cities and their boundaries,
  vehicle classes, prices, commission, required documents, cancellation fees, payment provider.

**Where things are in the console**

| You need to                                                       | Go to                                           |
| ----------------------------------------------------------------- | ----------------------------------------------- |
| Most setup lists (countries, cities, vehicle types, documents, …) | **All tools → Settings**, then the page by name |
| Pricing plans and regulated tariffs                               | **All tools → Pricing and tariffs**             |
| Tables with no page of their own (payment providers)              | **All tools → All data**, then the table        |
| Staff accounts                                                    | **All tools → Staff**                           |
| Fleets                                                            | **All tools → Fleets**                          |

**Rules for this runbook**

1. **Follow the order.** Later steps choose from lists created in earlier steps (a city needs its
   country, a pricing plan needs its city and vehicle type).
2. **Codes are permanent.** Codes (e.g. `TZS`, `pickup_1t`, `driving_licence`) are used by the apps and
   reports. Agree them once, write them in the setup record, and use the same codes in every
   environment.
3. **Use the same values everywhere.** Production should be set up exactly like the rehearsal
   environment. Copy the values from the setup record, not from memory.
4. **Check after each step.** Every step ends with a _Check_ line. Do not continue until it passes.
5. **Deactivate, don't delete.** Once a record is in use, turn **Active** off instead of deleting it.
   History (jobs, payments, audit) keeps pointing at it.

Everything you create or change is recorded in **All tools → Change history** with your name.

---

## 2. Order of setup

```
 1 Your access (roles)                         13 Staff
 2 Currencies, languages                       14 Fleets
       │
 3 Country ──────────────┬───────────────┬──────────────┐
       │                 │               │              │
 4 Regions → Cities → Service zones   7 Documents    8 Payment providers, commission, taxes
       │                 │               │              │
 5 Vehicle catalogue ────┤               │              │
 6 Cargo catalogue       │               │              │
                         ▼               ▼              ▼
                    9 Pricing ◄────────────────────────┘
                         │
              10 Dispatch & cancellation rules
              11 Message templates
              12 Support, safety, ratings
                         │
              15 Go-live rehearsal
```

**The minimum for the first job** (everything else can follow):
country (which adds its currency and language), a city **with its boundary**, a vehicle type, the driver and vehicle
document types, a payment provider, a commission rule, and a pricing plan for that city and vehicle type.

---

## Step 1 — Your access

Roles and their permissions come with the installation; you do not create them.

1. Sign in with the super admin account and complete the second sign-in step.
2. Open **Settings → Permissions catalog** and confirm these roles exist: Super admin, Operations admin,
   Verification admin, Support agent, Finance admin, Analyst, Fleet owner.
3. Open **Your access** (top of All tools) and confirm your role is **Super admin**, all countries.

**Check:** All tools shows every group, including Settings, Staff and All data.

> If the roles are missing, the installation is incomplete. Stop and go back to the deployment
> runbook; do not create roles by hand.

---

## Step 2 — Currencies and languages

Countries, currencies and languages are **never typed by hand**. They come from the international
standards built into the console: ISO 3166 (countries), ISO 4217 (currencies), ISO 639 (languages) and
the IANA time-zone list. You pick from a list and the details (names, symbols, decimal places, calling
codes, time zones) are filled in. The server checks every value against the standards again when you
save, so a mistake in the browser cannot reach the database.

**You do not need to add the country's currency or language first:** saving the country (step 3) adds
them automatically. Use these pages only for:

- **Extra currencies or languages**, e.g. English as a second language, or USD for business invoices:
  **Settings → Currencies → Add** / **Settings → Languages → Add**, then pick from the list.
- **Adjusting a currency:** the symbol shown on receipts (e.g. `TSh`), or **decimal places**. The
  standard gives Tanzanian and Kenyan shillings 2 decimal places; set **0** if prices are never quoted
  in cents. Do this before any price is entered and record it in the setup record.
- **Switching one off:** deactivate it. Codes cannot be changed or deleted once used.

**Check (after step 3):** **Settings → Currencies** and **Settings → Languages** list the country's
currency and language as active.

---

## Step 3 — Country

**Settings → Countries → Add**

| Field                     | What to do                                                                                    | Example                    |
| ------------------------- | --------------------------------------------------------------------------------------------- | -------------------------- |
| Country                   | **Pick from the list** (ISO 3166). This fills the fields below. It cannot be changed later.   | 🇹🇿 Tanzania                |
| Country name              | Filled in; the standard English name.                                                         | `Tanzania`                 |
| Default currency          | Filled in with the country's currency. Change only if the market settles in another currency. | `TZS — Tanzanian Shilling` |
| Default language          | Filled in with the country's first official language. Pick the one the apps should start in.  | `Swahili (Kiswahili)`      |
| Phone code                | Filled in.                                                                                    | `+255`                     |
| Time zone                 | Filled in with the country's own zone. Countries with several zones: pick the operating one.  | `Africa/Dar_es_Salaam`     |
| Regulatory framework      | Type the regulator's name; shown on regulatory reports.                                       | `LATRA`                    |
| Tax registration required | Per legal advice.                                                                             |                            |
| Launched on               | Leave empty until go-live; set it on go-live day (step 15).                                   |                            |
| Active                    | On.                                                                                           |                            |

On save, the server re-checks the country, currency, language and time zone against the standards,
replaces anything that does not match, and adds the currency and language if the platform does not have
them yet.

**Optional — Settings → Country configurations:** country-specific notes (key and value). Nothing in the
platform reads them today; use them only to record decisions.

**Check:** the country appears in the country list of the Cities form.

---

## Step 4 — Regions, cities and service zones

### 4a. Regions

**Settings → Regions → Add.** Choose the country, then the **official region** from its list (UN OCHA
administrative boundaries). The name is filled in. Add the regions you will operate in; each official
region can be added once per country.

> For a country without official boundary data in the console, the official-region list is empty:
> type the region name instead.

### 4b. Cities

**Settings → Cities → Add**

| Field                         | What to do                                                                                    | Example                |
| ----------------------------- | --------------------------------------------------------------------------------------------- | ---------------------- |
| Country, Region               | Choose. The region list shows only the country's regions.                                     | `Tanzania`, `Mwanza`   |
| Districts                     | **Tick every official district the city covers.** The list shows only the region's districts. | `Nyamagana`, `Ilemela` |
| City name                     | Type the name customers know.                                                                 | `Mwanza`               |
| Time zone                     | Leave empty to use the country's.                                                             |                        |
| Latitude, Longitude, Boundary | **Leave them.** They are made from the districts when you save.                               |                        |
| Launched on                   | Empty until go-live.                                                                          |                        |
| Active                        | On.                                                                                           |                        |

> **The boundary decides where SafeShift operates.** A customer can book only when pickup _and_
> destination are inside an active city's boundary. Choosing the districts sets it. Choose only the
> districts you serve; the outline is official and administrative, not your service area.
>
> Examples: Dar es Salaam = Ilala + Kinondoni + Temeke (the data predates Ubungo and Kigamboni, which
> lie inside them); Mwanza = Nyamagana + Ilemela; Arusha = Arusha (city district).
>
> For a country without official districts in the console, type the boundary as WKT (longitude
> first, last point repeating the first) and the centre's latitude and longitude.

Record the districts chosen for each city in the setup record.

### 4c. Service zones (optional)

**Settings → Service zones → Add.** Areas inside a city (CBD, airport, port) that need their own price
multipliers or surge. Zone types: `operating_area` (ordinary area), `pricing_zone`, `surge_zone`,
`restricted_zone` (no service), `priority_zone`. Add a boundary the same way as for
cities. Skip this step if the whole city has one price.

### 4d. Neighbourhoods and addresses (optional)

Named places within zones, and saved addresses. Not needed to start.

**Check:** in **Settings → Cities** the city is active and has a boundary.

---

## Step 5 — Vehicle catalogue

### 5a. Vehicle equipment (optional)

**Settings → Vehicle equipment.** Items a vehicle class must carry or a customer can ask for (straps,
dolly, tail-lift). Code and name.

### 5b. Vehicle types

**Settings → Vehicle types → Add.** These are the classes customers choose from in the app.

| Field                           | Example                                | Notes                                          |
| ------------------------------- | -------------------------------------- | ---------------------------------------------- |
| Applies to (country)            | `Tanzania`, or empty for all countries |                                                |
| Code                            | `pickup_1t`                            | Permanent.                                     |
| Name                            | `Pickup (1 tonne)`                     | Shown in the apps.                             |
| Minimum / maximum capacity (kg) | `100` / `1000`                         | A booking heavier than the maximum is refused. |
| Minimum / maximum capacity (m³) | `0.5` / `4`                            | Optional; used if customers enter volume.      |
| Number of wheels                | `4`                                    |                                                |
| Requires a special licence      | off                                    | Turn on for heavy goods vehicles.              |
| Required equipment              | from 5a                                |                                                |
| Display order                   | `10`, `20`, `30` …                     | Order in the apps, smallest first.             |
| Icon                            | upload                                 | Shown in the apps.                             |
| Active                          | on                                     |                                                |

Add every class you will price in step 9.

### 5c. Makes and models (recommended)

**Settings → Vehicle makes**, then **Vehicle models** (make, model name, optional vehicle type and model
years). Drivers and fleet owners pick from these when registering a vehicle.

**Check:** the vehicle types appear in **Pricing and tariffs → New plan → Vehicle type**.

---

## Step 6 — Cargo catalogue

Optional for the first job (a booking without a cargo type is allowed), but needed before marketing
specific services.

1. **Settings → Cargo categories:** groups such as `household`, `building_materials`, `electronics`.
2. **Settings → Cargo types:** for each, the category, code, name, whether it needs special handling, a
   declared value, or insurance, the maximum value, and **allowed / prohibited vehicle types** (a booking
   with a prohibited combination is refused).
3. **Settings → Packaging options:** what customers can choose (boxes, crates, pallets).
4. **Settings → Cargo restrictions:** cargo types that cannot travel together, or need a certificate.
5. **Settings → Prohibited items:** what may never be carried, per country, with the legal reference.

**Check:** a test quote in the customer app offers the cargo types.

---

## Step 7 — Documents and verification

The document list is **the single standard** for every driver and vehicle: the driver app's sign-up, the
fleet owner's Add driver / Add vehicle forms, and the approval check all use it. A driver or vehicle
cannot be approved while a **required** document is missing, rejected or expired. A **profile photo**
(drivers) and **vehicle photo** are always required as well.

**Settings → Document types → Add**

| Field                                     | Example                           | Notes                                                |
| ----------------------------------------- | --------------------------------- | ---------------------------------------------------- |
| Applies to (country)                      | empty, or one country             | Empty means every country.                           |
| Code                                      | `driving_licence`                 | Permanent. **Use the codes below** where they apply. |
| Name                                      | `Driving licence`                 | Shown to drivers and owners.                         |
| Applies to                                | `driver` / `vehicle` / `business` |                                                      |
| Required                                  | on/off                            | Required documents block approval when missing.      |
| The document expires                      | on/off                            | When on, an expiry date must be entered.             |
| Validity (days), Verification SLA (hours) | `1825`, `48`                      |                                                      |
| Active                                    | on                                |                                                      |

Codes the platform treats specially — use exactly these:

| Code                    | Applies to | Why                                                          |
| ----------------------- | ---------- | ------------------------------------------------------------ |
| `driving_licence`       | driver     | Its number and expiry become the driver's licence on record. |
| `national_id`           | driver     |                                                              |
| `vehicle_registration`  | vehicle    |                                                              |
| `insurance_certificate` | vehicle    | Forms also ask for the insurance company.                    |

Add any others the regulator requires (e.g. `road_service_licence`, `vehicle_inspection`,
`police_clearance`, `latra_permit`). Mark them **Required** only if a driver or vehicle must not work
without them.

**Settings → Verification checklists (optional):** per country and request type, which documents the
checks team must look at. Use it as the checks team's reference.

**Check:** the driver app's sign-up screen (or a fleet's Add driver form) lists exactly these documents.

> Changing the required list later applies to everyone **from the next approval**: drivers and vehicles
> already waiting will be blocked until they add the new documents. Announce such changes first.

---

## Step 8 — Money: providers, commission, taxes

### 8a. Payment providers

**All data → payment_providers → Add record.** One per provider and country.

| Field                              | Example                                          | Notes                                                                      |
| ---------------------------------- | ------------------------------------------------ | -------------------------------------------------------------------------- |
| Country                            | `Tanzania`                                       |                                                                            |
| Code                               | `selcom` or `flutterwave`                        | Must be one of these two: they are the providers the platform can talk to. |
| Name                               | `Selcom`                                         |                                                                            |
| Provider type                      | `mobile_money_aggregator`                        |                                                                            |
| Supports refunds / partial refunds | on                                               |                                                                            |
| Supports payouts                   | on for the provider that pays drivers and fleets |                                                                            |
| Active                             | on                                               |                                                                            |

The provider's credentials are set during deployment, not here.

### 8b. Commission

**Settings → Commission rules → Add.** **At least one rule is required:** completing a job fails if no
rule applies to it.

Start with one **platform default**: leave country, city, vehicle type, fleet and driver empty; type
`percentage`; value e.g. `15`; minimum `0`; starts today; active.

Add narrower rules only where the commission differs. The most specific rule wins:
driver › fleet › vehicle type › city › country › platform default. A fleet's own rate can also be set on
the fleet (step 14).

### 8c. Taxes

- **VAT on customer fares is set in each pricing plan** (step 9), not here.
- **Settings → Tax rates:** add rates that apply elsewhere, e.g. **withholding** on driver payouts
  (tax type `withholding`, applies to `driver_payout`, rate as a percentage), with the start date from
  the tax authority's notice.

**Check:** **Settings → Commission rules** shows an active rule with no scope.

---

## Step 9 — Pricing

A customer gets a price only if there is an **active pricing plan with a published version** for the
pickup city and the chosen vehicle type. Create one plan per **city × vehicle type**.

**Pricing and tariffs → New plan**

| Field                       | Example                                         | Notes      |
| --------------------------- | ----------------------------------------------- | ---------- |
| Country, City, Vehicle type | `Tanzania`, `Dar es Salaam`, `Pickup (1 tonne)` |            |
| Currency                    | `TZS`                                           |            |
| Name                        | `Dar es Salaam · Pickup 1t`                     |            |
| Code                        | `dsm_pickup_1t`                                 | Permanent. |
| Base fare                   | `5000`                                          |            |
| Per km                      | `1200`                                          |            |
| Per minute                  | `100`                                           |            |
| Minimum charge              | `15000`                                         |            |
| VAT %                       | `18`                                            |            |

Saving publishes **version 1** straight away. To add distance or weight tiers, surcharges, time-of-day
multipliers or zone multipliers, open the plan and **create a draft**, edit it, then **publish**.
Published versions never change, so past quotes stay explainable.

**Regulated tariffs:** if the regulator caps fares, add the tariff under **Pricing and tariffs →
Regulated tariffs** (body, approval reference and date, effective dates, structure) and link it in the
plan's draft. Quotes above the cap are reduced to it.

**Optional, later:** surge windows and zone price overrides (Settings → Commercial).

**Check:** in the customer app, a quote between two addresses inside the city returns a price for each
vehicle type you priced.

---

## Step 10 — Trip rules: dispatch and cancellation

### 10a. Dispatch rules

**Settings → Dispatch rules → Add** one country-wide rule (vehicle type empty), then narrower ones if
needed. The most specific active rule wins.

| Field                      | Example       |
| -------------------------- | ------------- |
| Maximum search radius (km) | `10`          |
| Offer timeout (seconds)    | `30`          |
| Maximum concurrent offers  | `3`           |
| Reassign after (seconds)   | `120`         |
| Minimum acceptance rate    | `0` at launch |
| Minimum driver rating      | `0` at launch |

### 10b. Cancellation policies

**Settings → Cancellation policies → Add** — at least one for customers and one for drivers.

| Field                              | Example                                                |
| ---------------------------------- | ------------------------------------------------------ |
| Country                            | `Tanzania`                                             |
| Name                               | `Customer — standard`                                  |
| Applies to                         | `customer` or `driver`                                 |
| Free cancellation window (minutes) | `5`                                                    |
| Fee type, Fee value                | `flat` `2000`, `percentage_of_quote` `10`, or `tiered` |

**Check:** both lists show active rules for the country.

---

## Step 11 — Messages to customers and drivers

**Settings → Notification templates → Add**, one per **code × channel × language**.

Codes the platform sends today:

| Code                    | When                                                       |
| ----------------------- | ---------------------------------------------------------- |
| `job_offer`             | A driver is offered a job.                                 |
| `job_status`            | A job changes status (accepted, arriving, delivered, …).   |
| `sos_emergency_contact` | A rider triggers SOS: message to their emergency contacts. |
| `sos_admin_alert`       | A rider triggers SOS: alert to the safety team.            |

For each: language, channel (`push`, `sms`, `email`, `in_app`), title, body and the variables it uses.
Keep SMS bodies short (one SMS is 160 characters).

**Settings → Localization strings (optional):** overrides for text shown in the apps, per language.

**Check:** the safety team receives a test SOS alert in step 15.

---

## Step 12 — Support, safety and ratings

1. **Settings → Support categories:** the topics customers and drivers choose when opening a ticket
   (e.g. `payment`, `damaged_goods`, `driver_behaviour`, `account`).
2. **Settings → Saved replies:** standard answers for support agents.
3. **Settings → Rating categories:** what customers rate drivers on and drivers rate customers on.
4. **Settings → Data retention:** how long location history, chat and logs are kept (per your privacy
   policy; e.g. driver locations `90 days`).
5. **Settings → Feature flags (optional):** switch features on per country, city or person.

---

## Step 13 — Staff

**All tools → Staff → Add staff member** for every person who works in the console.

| Field                        | Notes                                         |
| ---------------------------- | --------------------------------------------- |
| Full name, work email, phone | The email is their sign-in.                   |
| Role                         | Least access that lets them work (see table). |
| Country, City                | Limits what they see and do. Empty = all.     |
| Access ends                  | For contractors and temporary staff.          |

| Role               | Typical person                                  |
| ------------------ | ----------------------------------------------- |
| Super admin        | 1–2 people. Can manage staff and every setting. |
| Operations admin   | Operations lead.                                |
| Verification admin | Checks driver and vehicle documents.            |
| Support agent      | Answers tickets.                                |
| Finance admin      | Payments, refunds, payouts, invoices.           |
| Analyst            | Reports only.                                   |

The console shows a **temporary password once**. Give it to the person directly (not by email or chat).
They set their own password and second sign-in step at first sign-in.

**Check:** each new staff member signs in and sees only their own pages.

---

## Step 14 — Fleets

**All tools → Fleets → Add fleet** for each fleet company: fleet name, primary city, and the **owner's**
name, email and phone. The registration number is generated. A new owner account is created and its
temporary password shown once.

Then on the fleet card:

1. **Verify fleet** once its business documents have been checked.
2. **Edit commission** if the fleet has a negotiated rate.

The owner signs in, adds their drivers and vehicles with all documents and photos, and sets the fleet's
payout number under **Fleet details**. Their drivers' earnings are paid to the fleet.

---

## Step 15 — Go-live rehearsal

Run this full journey on the environment before any real customer uses it. Use real phones and the
apps as customers and drivers will.

| #   | Do                                                                 | Expect                                           |
| --- | ------------------------------------------------------------------ | ------------------------------------------------ |
| 1   | Register a driver in the driver app with all documents and photos. | It appears in **Document checks**.               |
| 2   | Approve the driver and the vehicle.                                | Approve works; the driver can go online.         |
| 3   | As a customer, ask for a quote inside the city.                    | A price for each priced vehicle type.            |
| 4   | Book and pay with the real provider (smallest amount).             | Payment shows in **Payments**.                   |
| 5   | Driver accepts, picks up, delivers, completes.                     | Job **completed**; no stuck job.                 |
| 6   | Customer and driver rate each other.                               | Ratings recorded.                                |
| 7   | Open a support ticket from the app.                                | It reaches **Support** with the right category.  |
| 8   | Trigger SOS on a test job.                                         | The safety team gets the alert.                  |
| 9   | **Payouts → New batch** for the period.                            | The driver's earnings, after commission. Pay it. |
| 10  | Refund the test payment.                                           | The refund reaches the test phone.               |

When everything passes:

1. Set **Launched on** for the country (step 3) and the city (step 4b).
2. Record the date and who ran the rehearsal in the setup record.

---

## Running the platform

### Daily

| Task                                              | Where                   |
| ------------------------------------------------- | ----------------------- |
| Open safety alerts and incidents first            | **Home**, **Incidents** |
| Jobs that need help (no driver, stalled)          | **Jobs → Stuck jobs**   |
| Driver and vehicle document checks (oldest first) | **Document checks**     |
| Support tickets past their reply time             | **Support**             |
| Failed payments and refunds                       | **Payments**            |

### Weekly

| Task                                   | Where                                           |
| -------------------------------------- | ----------------------------------------------- |
| Build, review and pay the payout batch | **Payouts**                                     |
| Business invoices for the period       | **Business invoices**                           |
| Documents expiring in the next 30 days | **Drivers**, **Vehicles** (verification status) |
| Disputes                               | **Disputes**                                    |

### Monthly

| Task                                       | Where                                                                |
| ------------------------------------------ | -------------------------------------------------------------------- |
| Review prices, commission and promos       | **Pricing and tariffs**, **Settings → Commission rules**, **Promos** |
| Staff access: remove leavers, check scopes | **Staff**                                                            |
| Unusual changes                            | **Change history**                                                   |
| Regulatory report                          | **Regulatory reporting**                                             |

### Changing settings safely

- Prices: always through a **draft**, published with a note on why.
- Required documents and commission: announce to drivers and fleets first; they apply from the next
  approval or the next completed job.
- Turn records **inactive** instead of deleting them.

---

## Adding a city or a country later

**New city in an existing country:** step 4 (region if new, city **with boundary**), step 9 (a pricing
plan for each vehicle type), step 10 (only if it needs its own rules), step 13 (staff scoped to it),
then a rehearsal (step 15) in that city.

**New country:** steps 2 to 15 for that country: currency, language, country, cities, vehicle types for
the country, its required documents, a payment provider, commission, taxes, pricing, rules, templates in
its language, support categories, staff.

---

## When something fails

| Message                                                        | Cause                                                       | Fix                                                |
| -------------------------------------------------------------- | ----------------------------------------------------------- | -------------------------------------------------- |
| "pickup point is outside every active service city"            | No active city boundary covers the address.                 | Step 4b: add or widen the city boundary.           |
| "vehicle type … is not available in …"                         | The vehicle type is for another country or inactive.        | Step 5b.                                           |
| "no active pricing plan for city …, vehicle type …"            | No plan for that city and vehicle type.                     | Step 9.                                            |
| "no active published version for pricing plan …"               | The plan's draft was never published.                       | Pricing → open plan → publish.                     |
| "no commission rule configured for job …"                      | No commission rule applies.                                 | Step 8b: add the platform default.                 |
| "Cannot approve yet. Missing or expired required documents: …" | The driver or vehicle lacks a required document or photo.   | The driver (app) or fleet owner uploads it.        |
| A staff member sees no pages                                   | No role, wrong country scope, or no second sign-in step.    | Step 13: check their role and scope.               |
| Payout has "no payout phone number"                            | The driver has no phone, or the fleet has no payout number. | Fix the profile, or the fleet's **Fleet details**. |

---

## Appendix A — Setup record

Fill one copy per environment. Keep it with the environment's documentation; it is how the next
engineer rebuilds the same setup.

**Environment:** ________ **Console address:** ________ **Set up by:** ________ **Date:** ________

| Step | Item                                                                     | Values entered | Done by / date |
| ---- | ------------------------------------------------------------------------ | -------------- | -------------- |
| 1    | Super admin account                                                      |                |                |
| 2a   | Currencies (code, symbol, decimals)                                      |                |                |
| 2b   | Languages (code, name)                                                   |                |                |
| 3    | Country (ISO, currency, language, time zone)                             |                |                |
| 4a   | Regions                                                                  |                |                |
| 4b   | Cities (name, region, **districts chosen**)                              |                |                |
| 4c   | Service zones (name, type, boundary)                                     |                |                |
| 5b   | Vehicle types (code, name, kg range, order)                              |                |                |
| 5c   | Makes and models                                                         |                |                |
| 6    | Cargo categories and types (code, allowed vehicles)                      |                |                |
| 7    | Document types (code, applies to, required, expires)                     |                |                |
| 8a   | Payment providers (code, payouts on/off)                                 |                |                |
| 8b   | Commission rules (scope, %, start date)                                  |                |                |
| 8c   | Tax rates (type, applies to, %, start date)                              |                |                |
| 9    | Pricing plans (code, city, vehicle, base, per km, per min, minimum, VAT) |                |                |
| 9    | Regulated tariffs (reference, effective dates)                           |                |                |
| 10a  | Dispatch rules                                                           |                |                |
| 10b  | Cancellation policies (applies to, free minutes, fee)                    |                |                |
| 11   | Notification templates (code × channel × language)                       |                |                |
| 12   | Support categories, saved replies, rating categories, retention          |                |                |
| 13   | Staff (name, role, scope)                                                |                |                |
| 14   | Fleets (name, city, owner, commission)                                   |                |                |
| 15   | Rehearsal passed; Launched on set for country and city                   |                |                |
