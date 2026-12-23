# Fitting the app to a business

A new owner says what their business does; the app sets itself up around that
and shows only what they need. Everything else stays one tap away.

## The one idea: needs

`lib/config/business_needs.dart` lists what a business can do, in an owner's
words ("Sell on credit", "Track expiry dates"). Each need owns a set of
features. Every switchable feature belongs to exactly one need, or to the
basics that are always on; `test/config/business_needs_test.dart` fails if a
new feature is added without a home.

Needs are not stored. Saving them writes the existing
`settings.hiddenFeatures`, `vendorsEnabled`, `barcodeEnabled` and
`billing.billingEnabled` / `enableTax`, and `WorkspaceNeeds` reads them back.
So there is still only one thing that decides what is visible.

## Setup (`lib/screens/onboarding/`)

1. **Describe.** Type, speak, or tap a kind of business. A company with records
   can also choose "go by what I already use".
2. **Check.** At most three yes/no questions, then what the app will do,
   business details, products they named, and starter lists.
3. **Build.** `WorkspaceSetupApplier` saves in steps that are safe to repeat.

Nothing is written before the owner approves. It opens by itself for a new,
empty workspace; others reach it from the card on Home, All features, or
Settings.

### Who works it out

| Source | When |
| --- | --- |
| `POST /api/setup/plan` (`rag_backend/workspace_setup.py`) | Normally |
| `business_description_reader.dart`, on the device | The assistant is slow, down or unreachable |
| `shop_type_presets.dart` | The owner taps a kind of business |
| `workspace_usage_probe.dart` | An existing company goes by its records |

The assistant only picks from the ids in `rag_backend/setup_vocab.json`, which
tests keep equal to the app's. It cannot invent a feature. Details it returns
(phone, GSTIN, prices, names) are dropped unless the owner said them.

### In a workspace already in use

- A need with records behind it is never switched off by setup.
- Its own categories, units and locations are left alone.
- A need that records cannot settle (such as GST) keeps its current state.

## Home

- **Shortcuts** follow the needs until someone chooses their own on that device.
- **Your tools** shows six (eight on a wide screen), most used first. Use is
  counted per device and workspace in `FeatureUsage`, and the order is fixed
  until the next start so tiles do not move while someone works.
- **All features** lists everything, with a button to switch on what is off.

## Adding a feature

Add it to `FeatureMap`, then to a need in `business_needs.dart`. For a new need,
also add its id and description to `rag_backend/setup_vocab.json`.
