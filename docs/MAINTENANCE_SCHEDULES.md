# Manufacturer maintenance tables

`assets/data/maintenance_schedules.json` drives the "הטיפול הבא" card and the
service alerts in the bell. The app says when a car is due **only** on a
documented authority: a maker's published table, or the interval the owner
copied from their own service booklet. That is why the file is short.

## Rules for adding an entry

1. **A source you actually read.** `source.title` and `source.url` are
   required; an entry without them is dropped when the file loads. Prefer the
   Israeli importer's booklet or page. Otherwise the maker's owner's manual,
   and say which market in `source.market`.
2. **The market matters.** Makers change intervals by region. Kia's own manual
   for one model gives engine oil every 15,000 km in Australia and every
   10,000 km "except Europe". Do not copy a number from another market unless
   you have checked it against the Israeli booklet.
3. **Only what the document says.** No "usually", no rounding, no lines from a
   neighbouring model. If the table is unclear, leave the line out.
4. **`checkedAt`** is the day you compared the entry with the document.

## Fields

| Field | Meaning |
|---|---|
| `makeKeywords` | Substrings of the registry make (`tozeret_nm`), e.g. `"טויוטה"` |
| `modelKeywords` | Substrings of the registry model or commercial name; empty = any |
| `fuel` | Substrings of the registry fuel type (`בנזין`, `חשמל`, `דיזל`); empty = any |
| `yearFrom` / `yearTo` | Model years, inclusive |
| `items[].everyKm` / `everyMonths` | Repeat interval; "whichever first" when both |
| `items[].firstKm` / `firstMonths` | First due point when it differs from the repeat |
| `items[].anchoredBy` | `routine` or `timingBelt`: the owner's logged service of that type resets the line |
| `items[].action` | `replace`, `inspect` or `rotate` |

Use `"id": "periodic"` with `"anchoredBy": "routine"` for the periodic service.
When the owner enters an interval from their booklet, it replaces that line.

## Candidate sources not yet entered

Found while building this, not yet checked against Israeli booklets:

- Toyota petrol hybrids: Toyota New Zealand publishes 15,000 km / 12 months,
  with spark plugs at 90,000 km and coolant first at 150,000 km.
- Kia: ownersmanual.kia.com has per-model tables, split by region.
- Hyundai: ownersmanual.hyundai.com, same layout as Kia.
