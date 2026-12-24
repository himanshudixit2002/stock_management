# The web app opens without internet

24 December 2026. Follows the 1.0.39 release, where a check of the live site
showed that the browser kept nothing: with no internet the app did not open.

## What was missing

| What | Before |
|---|---|
| The app's files | Flutter's own offline worker is gone since 3.41; the file it leaves behind only removes itself |
| The shop's data | Kept in memory only, so every opening downloaded every bill again |
| A phone with signal but no internet | "Connection Error" after 20 seconds |
| A bad line at start | The person was **signed out**, because their account could not be read |
| The "No internet" band | Yellow lines under the text, on Android too |

## How it works now

- `scripts/build_offline_app.mjs` packs a finished build into one file and fills
  in `web/app_worker.js`, which keeps it in the browser. It starts after the
  first sign-in, so visitors download nothing extra.
- A copy is one whole release, checked by hash. A new release is fetched in the
  background and takes over at the next opening, or when "Update" is pressed,
  and only when no other tab is using the present one.
- Firestore keeps the shop's data in the browser (`FirestoreConfig`), shared by
  all tabs.
- `WebDevice` wipes that data at every way out: the button, an ended session,
  being removed, signing out in another tab. A wipe that was cut short is
  finished at the next start. Changes never sent are pointed out first.
- At start the site is asked for one small answer. If none comes in three
  seconds the app starts from what it has, and asks again every five.

## To switch it off

Deploy `web/app_worker.js` as it is in the repository, unfilled. Every browser
that opens the site removes the copy and the worker.

Going back to a Hosting version from before this (`hosting:clone`) is **not**
enough. It has no `app_worker.js`, and a browser that gets a 404 for it keeps
the copy it has. Put the unfilled file beside the older build.

## Rules to keep

- `build_offline_app.mjs` is the last step that touches `build/web`.
  `check_web_assets.mjs --built` fails when it was forgotten or something
  changed after it.
- Files of two releases never mix. The chunk names of one build mean nothing to
  the next.

## Measured

Test shop with 687 bills and 1,739 stock changes, on the emulators, Chromium.

| | Before | Now |
|---|---|---|
| Opens without internet | no | 1.4 s |
| Signal but no internet | error after 23 s | 5 s |
| Report numbers, processor slowed 4 times, 9 Mbit/s and 120 ms | 18.5 s | 7.1 s |
| Same, no internet | no | 3.5 s |
| Same processor, no network delay at all | 3.3 s | 5.5 s |

The emulator sends its answers uncompressed, so the 18.5 s is more than a real
shop would see. The last row is the cost of writing to the browser's store, and
shows only where the network is as fast as the computer itself.

## Not done

- Safari and Firefox were not tried; only Chromium was at hand.
- The first opening after a release downloads about 2.8 MB in the background.
- Things that need the server still do: stock in and out, supplier orders, Nova.
- The browser may drop its copy when the disk is full. The app then loads as
  before and makes a new copy.
