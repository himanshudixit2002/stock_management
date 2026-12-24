# Nova actions: the plan

**Goal.** Anything a person can do in the app, they can ask Nova to do, in one sentence
and one tap.

**Where it stood.** The app has about 110 operations that change something, and more than
100 screens. Nova could do 7 of the operations and open none of the screens.

## One simple system

Every request ends the same way, whatever it is about:

```
say it  →  one card: what will happen  →  Confirm  →  done, with Undo where it can be undone
```

- **Something missing?** Nova asks for that one thing ("How much did Sharma pay?"), with
  answers to tap.
- **Something wrong?** It says so before the card, not after ("Sharma owes ₹12,500, so I
  can't record ₹20,000").
- **Every answer offers the next step.** "Who owes me money" comes with *Remind* and
  *Record payment*.

### Nova proposes, the app does

The obvious way to add 100 actions is to write 100 of them again in the backend. That is
also the way to get them wrong. Recording a payment, for one, has to refuse credit notes
and overpayments and keep a part-paid late invoice overdue. The app already does that.

So Nova's backend works out *what* is meant and the app carries it out, through the same
code its own screens use, signed in as the same person:

| | Before | Now |
| :--- | :--- | :--- |
| Business rules | Copied into the backend | The app's own, one copy |
| Permission | Checked by the backend alone | Checked by the backend, the app and Firestore's rules |
| To add an action | A backend write, a preview, a parser, a card | One entry in `actions.py`, one in `nova_actions.dart` |

The seven stock and ordering actions that already ran in the backend stay there. They are
tested and work from other clients too.

### Three kinds of action

| Kind | Example | Guard |
| :--- | :--- | :--- |
| **Open** | "open day book", "GST report kholo" | None needed. Works offline. |
| **Do** | "Sharma paid 5000 by UPI" | One confirm card |
| **Prepare** | "bill Sharma for 2 milk and 3 salt" | Opens the real screen, filled in, for the person to check and save |

*Prepare* is for documents with tax, terms and numbering on them. A form that is already
filled in is quicker to check than a chat message.

## The waves

### Wave 1: the counter, every day (built)

| Ask | Kind |
| :--- | :--- |
| Open any screen | Open |
| Record a payment, spread over the oldest invoices | Do |
| Add an expense | Do |
| Add a customer, supplier or category | Do |
| Change a price, for one product or a whole category, by amount or percent | Do |
| Set a credit limit, stop or allow credit | Do |
| Set a product's supplier or category | Do |
| Report damage | Do |
| Remind a customer on WhatsApp | Prepare |
| Start a bill with the customer and items in it | Prepare |
| Next-step buttons on answers | |
| Undo for prices, credit, supplier, category and expenses | |

### Wave 2: orders, start to finish

Needs purchase and sales orders, quotations and returns added to the shop graph, which
also lets Nova answer "what is still to arrive?".

- Receive a purchase order, in full or part. Cancel one.
- Confirm, dispatch and deliver a sales order.
- Send a quotation; turn an accepted one into an order.
- Take a return. Hold stock for a customer and release it.
- Add a batch with its expiry. Move stock on a transfer order.

*Done when* an order can go from "order 20 milk" to "received" without leaving chat.

### Wave 3: money and paperwork

- Credit notes, recurring bills, open and close a register shift, cash in and out, budgets.
- "Export this month's GST", "send me the day book as PDF", Tally and Excel exports.
- Customer and supplier statements on WhatsApp.

*Done when* closing the day is one conversation.

### Wave 4: several things at once, and on its own

- **Plans.** "Restock everything low and send the orders to suppliers" becomes one card
  listing each step, one approval, and a result per step. It stops at the first failure
  and says what was and was not done.
- **Routines.** "Every morning tell me what to order", "tell me when Sharma crosses his
  limit". Set up in chat, listed in settings, switched off in one tap. Routines prepare
  and notify; they never change stock or money without a confirm.

*Done when* the three most common multi-step jobs take one approval.

### Wave 5: specialist modules

Bills of materials, job work, service jobs, serial numbers, landed cost, price lists,
commissions, labels. Each follows the same two-entry pattern, in the order shops use them.

## What Nova will not do from chat

Settings, tax included, she does change since December 2026: read on the phone, shown
on a card with what it was and what it will be, and undone with one tap. See
`docs/WORKSPACE_SETUP.md`.

For the rest she opens the right screen instead, because a mistake is hard to see or
undo:

- Delete anything.
- Change users, roles or permissions.
- Change the plan or switch company.
- Send a message by itself. It writes the message; the person presses send.

## Rules every action follows

1. **No guessing.** A name that matches two things is a question. A figure not given is a
   question.
2. **The card is the promise.** What it says is exactly what is written, including which
   invoices a payment goes to.
3. **The app decides.** If a permission, plan or business rule says no, that reason is
   what the person sees.
4. **Fresh afterwards.** The next answer already includes the change.
5. **On the record.** Each action is written to the audit log as done through Nova.

## Keeping it honest

- `rag_backend/actions.json` lists every action. A backend test checks it is current, and
  a Flutter test checks the app can run each one under the same permission. An action
  known to only one side fails the build.
- Each action has tests for the plain sentence, the Hinglish one, a missing detail, a
  refusal, and a question that must not trigger it.
