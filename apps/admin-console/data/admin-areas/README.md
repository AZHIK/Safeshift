# Administrative areas

One file per country (`TZ.json`, `KE.json`, …): its **regions** (official level 1) and each region's
**districts** (official level 2), with simplified outlines (about 100 m) and a centre that lies inside
each shape. The console uses them to register regions and cities:

- **Region:** chosen from the country's official regions.
- **City:** made of one or more districts of its region. Its boundary is the districts joined
  together, and its centre lies inside it.

The files are generated, never edited by hand.

## Source and licence

UN OCHA **Common Operational Datasets – Administrative Boundaries (COD-AB)**, from the Humanitarian
Data Exchange (`https://data.humdata.org/dataset/cod-ab-<iso3>`), licensed **CC BY-IGO**. These are
the boundaries the UN and national statistics offices use. Every area has an official code
("P-code", e.g. `TZ19` = Mwanza, `TZ1903` = Nyamagana); regions and cities store these codes.

Each file's `source` records the dataset, licence and date. Show the `attribution` text wherever the
boundaries are displayed.

## Countries

The East African Community: TZ, KE, UG, RW, BI, SS, CD, SO.

## Rebuilding

From `apps/admin-console`:

```bash
node scripts/build-admin-areas.mjs          # every country
node scripts/build-admin-areas.mjs TZ KE    # some
```

Review the printed summary (regions, districts, size, source date) and the diff, then commit. Codes
are stable between releases. If a newer release renames, splits or merges areas, existing regions and
cities keep their stored boundary; re-save a city to rebuild it from its districts.

To add a country, add it to `COUNTRIES` in the script and to `FILES` in `lib/admin-areas.ts`.

## Known limits

- Some releases are older than recent administrative changes. Tanzania's (2018) has Dar es Salaam as
  Ilala, Kinondoni and Temeke; Ubungo and Kigamboni, created later, lie inside them, so a city made
  of those three still covers all of Dar es Salaam.
- Islets smaller than the simplification tolerance are left out.
- Official boundaries are administrative. Trim a city to the area you actually serve by choosing
  fewer districts.
