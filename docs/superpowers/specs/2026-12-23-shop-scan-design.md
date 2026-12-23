# Shop Scan: list a shop's products from photos, video and voice

Status: approach approved in chat on 2026-12-23 ("go as far as you can, and
implement it"). Items marked **my call** were not discussed and can be changed.

## Why

Small shops in India have no Excel sheet and only some of their bills. Typing
several hundred products is what stops them from using the app at all. The
person doing it may never have used business software, may not read English,
and is doing it on a phone in a working shop.

**Goal.** Walk past the shelves once, talking, and have the products listed
after a quick check. Nothing is saved that the owner did not confirm.

**What would make it a failure even if it works:** wrong prices saved quietly;
a bill the shop did not expect; a screen full of forms; or having to know what
"SKU", "HSN" or "unit" means.

## What the research settled

| Question | Finding | Decision |
| --- | --- | --- |
| Is anyone doing this? | [Outlet AI](https://play.google.com/store/apps/details?id=com.lohiya.kirana_ai) counts shelves and adds stock from photos in 7 languages. Vyapar and myBillBook read supplier bills. None advertises listing a whole shop from one spoken walk. | Lead with the walk: video and voice together. Photos also work. |
| Which model? | `gemini-2.5-flash-lite` is gone from Vertex (404 in Mumbai and global). `gemini-3.5-flash-lite` answers in Mumbai at $0.33 in / $2.75 out per million tokens. | `gemini-3.5-flash-lite`, in Mumbai. |
| What costs money? | A photo is 1,120 tokens, a second of speech 25. One product written out is about 110 to 140 tokens at eight times the price. Measured on a drawn shelf of 10 products: Rs 0.34 to 0.42 a photo, Rs 0.60 with speech. | Short answer keys; never send the same view twice. |
| Send the video? | Same model cost, but 60-100 MB of upload a minute, and frames are read at a quarter of the detail. | Frames and sound are taken out on the device. |
| Speech | Sarvam Saaras V4 leads on Indian languages (about Rs 30/hour) but hears without seeing. Gemini hears the words and sees the packet together, in the same call. | Gemini for the walk. The phone's own recogniser, free, for short answers. Sarvam is the upgrade if real shops show a need. |
| Barcode lookup | Open Food Facts has about 27,000 Indian products, under half with a size. GS1 DataKart is for subscribers. | No lookup. A barcode identifies the product and is checksummed. |
| MRP | Packs carry MRP *and* a unit sale price ("Rs 0.10 per g"), a rule since 2022. Selling above MRP is illegal. | The unit price is never taken for the MRP; a price above MRP is questioned. |
| GST | Blogs contradict each other (detergent: 5% on one, 18% on another). | Rates only from the [56th GST Council notice](https://pib.gov.in/PressReleasePage.aspx?PRID=2163555). Otherwise blank. |
| Low-literacy use | [Microsoft Research India](https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/ToCHI2711_Medhi.pdf): text screens were unusable for first-time low-literacy users; pictures had the highest completion, speech was fastest. | Every step is a picture, a number and a voice. One decision per screen. |
| Trusting the model's confidence | A model's own "0.95" is not a probability. | Confidence comes from evidence: the text it read, the words it heard, whether two photos agree. |

## The flow

1. **Start.** Pick a language (English, हिन्दी, Hinglish). Three big choices:
   film my shop, choose photos, choose a video. On a computer, drop files in.
2. **Film.** One short tip at a time: walk slowly, stop at each shelf. Talk while walking:
   "Parle-G, das rupaye, do darjan."
3. **Read.** Photos appear with boxes drawn over each product as it is found.
   The first products arrive while the rest are still being read.
4. **Check.** One product at a time on a phone, a list beside the card on a
   computer. Yes / Not this / fix a value by tapping or speaking. Products with
   everything known can be checked together on one page. **Talk to me** reads
   each product out and takes spoken answers.
5. **Save.** Only what was confirmed.

Unfinished work stays on the device and is offered again next time.

## How accuracy is earned

Each value carries where it came from: *pack*, *you said*, *you typed*, or
nothing. These rules decide, not the model:

- A printed MRP counts only if the exact text it was read from contains that
  number, and that text is not a price per gram, ml or piece.
- A spoken number counts only if the quoted words contain it, after Hindi and
  Hinglish numbers are worked out (*dhai sau* is 250, *do darjan* is 24).
- A barcode counts only if its check digit is right.
- The same product in several photos becomes one. Two different values for it
  become a question with both offered, not a silent choice.
- Different sizes, or different MRPs with no size read, stay separate products.
- How many are visible is only a hint; it is never the stock.
- A selling price above the MRP, or below the buying price, is pointed out.
- A product already in the catalogue is flagged and never added twice.

## Cost control

- Frames: blurred, dark and repeated ones are dropped on the device.
- 300 photos per workspace per month (`SHOP_SCAN_MONTHLY_PHOTOS`), counted on
  the server where the app cannot change it. A failed read is given back.
- The same photo sent again within ten minutes is answered from memory.
- Photos, video and sound are never stored: not in Firebase, not on our server.
  (Google may hold a request briefly on its side; see the privacy policy.)

Worst case per workspace: about Rs 100 to 180 a month.

## Parts

**Server** `rag_backend/shop_scan.py`: prompt, evidence checks, GST hints
(`gst_hints.json`), monthly allowance. One route, `POST /api/products/scan`,
needing `canAddProducts`. It never reads or writes products.

**App**

| Part | Job |
| --- | --- |
| `lib/models/shop_scan_item.dart` | A product being checked, with the source of each value |
| `lib/services/shop_scan/spoken_value.dart` | "dhai sau", "do darjan", "das ka" to numbers |
| `lib/services/shop_scan/scan_merge.dart` | One product from many sightings; match to catalogue |
| `lib/services/shop_scan/frame_picker.dart` | Which frames are worth reading |
| `lib/services/shop_scan/shop_media*.dart` | Frames and sound from a video, per platform |
| `lib/services/shop_scan/shop_scan_controller.dart` | Reading, checking, draft |
| `lib/services/shop_scan/shop_scan_saver.dart` | Categories, products, stock |
| `lib/config/shop_scan_words.dart` | Every sentence in three languages |
| `lib/screens/shop_scan/` | The screens |

New package: `camera`. Taking frames and sound out of a video uses the
platforms' own decoders through a small channel, because the packages found
for it are little used and none covers the web.

Entry points: the end of setup, Home's "Get started" and tools, the feature
list, and asking Nova to "scan my shop". Not yet the Products page: that file
would need about 675 unrelated lines reformatted to pass the format check.

## Decided without asking (my calls)

- Selling price starts as the MRP when only the MRP is known.
- Buying price is optional and never blocks a product.
- "Count later" saves a product with zero stock.
- GST suggestions are off until switched on for the whole batch, and only shown
  when the workspace charges GST.
- Videos up to three minutes at a time.

## Not included

Product pictures in the catalogue, automatic price lookup online, counting
stock from pictures, answering spoken questions in languages other than Hindi
and English (the walk itself can be narrated in any language Gemini knows), and
sharing product details between shops.

## Order of work

1. Move the service off retired models. 2. Server route and its tests.
3. Numbers, merging, frame choice (pure Dart, tests first). 4. Media per
platform. 5. Controller, saver, draft. 6. Screens and entry points. 7. Full
suites, then a click-through on the emulators at phone, tablet and desktop
sizes.
