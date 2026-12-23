# Add products by video (Shop Scan)

Called "List my shop" until 2026-12-23. The old name still finds it in search.

Lists a shop's products from a video, photos and what the owner says while
filming. Design and research: `docs/superpowers/specs/2026-12-23-shop-scan-design.md`.

```
phone or browser                                   server (Mumbai)            Gemini
video -> sharp, new frames + sound  --- pieces -->  /api/products/scan  --->  proposes
         (nothing else is uploaded)                 checks every number <---
owner confirms each product         <-- products --
save, under the owner's own permissions
```

## Rules that must stay true

1. **Nothing is saved that was not confirmed.** The server route never writes a
   product. "Check together" confirms only what is on the page and ticked.
2. **A number needs evidence.** `shop_scan.py` drops an MRP that is not in the
   text it was read from, and marks a spoken number that is not in the words.
3. **Photos and voice are not kept.** Do not add logging or storage of them.
4. **The whole catalogue is compared**, not the first page: use
   `ProductProvider.fullCatalog()`.

## How spoken answers are read

`spoken_value.dart` works out what was meant. Where a sentence can mean two
things it says so (`priceSure`, `prices`), and the app asks. It knows:

| Said | Taken as |
| --- | --- |
| "dhai sau gram, bees rupaye" | price 20; the 250 is the pack |
| "das packet nahi, bees packet" | 20 |
| "das ke do" | 5 each, said back first |
| "do peti, ek mein chaubees" | 48 |
| "das ya barah" | asks which |
| "khatam ho gaya" | 0 |

The model's numbers are checked against the owner's words by the same reader
(`checkedAgainstWords`). Both agree: not asked again. They differ: both offered.

`scan_orders.dart` has the words that do what buttons do: *hatao, wapas, phir se
bolo, ruko, pata nahi, daam galat hai*. `spoken_name.dart` writes a name said in
Hindi in English letters.

**When a real answer goes wrong**, add the sentence to
`test/services/shop_scan/spoken_answers_test.dart` first, then fix it.

The number words and brand names are also in `rag_backend/number_words.json` and
`known_brands.json`. A test keeps the two sides equal.

## Adding a product by chat

`rag_backend/new_product.py`: "naya product add karo", then name, price, count
and place, asking only for what is missing and never more than twice. It reads
what was really typed, not the line `hearing.py` bends towards the shop's own
products. `test_create_product.py` has whole conversations.

## Settings (server environment)

| Name | Default | What |
| --- | --- | --- |
| `SHOP_SCAN_MODEL` | `gemini-3.5-flash-lite` | Must be served in `GCP_LOCATION` |
| `SHOP_SCAN_SECOND_MODEL` | `gemini-3.5-flash` | Looks again at a photo where the first found one or two small things. `off` never does |
| `SHOP_SCAN_MONTHLY_PHOTOS` | `300` | Per workspace, per month in India |
| `SHOP_SCAN_TIMEOUT_SECONDS` | `45` | |

Use is counted in `companies/{id}/ai_usage/shop_scan_YYYYMM`, which only the
server can write.

## Changing things

- **A sentence:** `lib/config/shop_scan_words.dart`, all three languages.
- **A GST rate:** `rag_backend/gst_hints.json`. Only from an official notice.
- **What the model is asked:** `SYSTEM_PROMPT` and `SPEECH_PROMPT`. Try it on
  real photos afterwards; the tests use a stand-in and cannot tell.
- **Number words:** `lib/services/shop_scan/spoken_value.dart` and
  `rag_backend/number_words.json`, both.
