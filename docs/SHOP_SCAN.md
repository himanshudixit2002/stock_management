# List my shop (Shop Scan)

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

## Settings (server environment)

| Name | Default | What |
| --- | --- | --- |
| `SHOP_SCAN_MODEL` | `gemini-3.5-flash-lite` | Must be served in `GCP_LOCATION` |
| `SHOP_SCAN_MONTHLY_PHOTOS` | `300` | Per workspace, per month in India |
| `SHOP_SCAN_TIMEOUT_SECONDS` | `45` | |

Use is counted in `companies/{id}/ai_usage/shop_scan_YYYYMM`, which only the
server can write.

## Changing things

- **A sentence:** `lib/config/shop_scan_words.dart`, all three languages.
- **A GST rate:** `rag_backend/gst_hints.json`. Only from an official notice.
- **What the model is asked:** `SYSTEM_PROMPT` and `SPEECH_PROMPT`. Try it on
  real photos afterwards; the tests use a stand-in and cannot tell.
- **Number words:** `lib/services/shop_scan/spoken_value.dart` for the app,
  `rag_backend/hearing.py` for the server.
