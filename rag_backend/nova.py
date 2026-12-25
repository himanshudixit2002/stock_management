"""One turn of a conversation with Nova.

    a yes or a no to what is on the screen      done, or dropped
    the answer to what Nova asked               filled in, and on with it
    anything else                               reader.py says what is wanted

then, for each thing wanted: ``answers.py`` for the shop's figures, ``changes.py`` for
a change (a card, never the change itself), ``advice.py`` for an opinion and
``talk.py`` for the rest. The model reads, and writes advice; it never supplies a
figure, and nothing it says is ever done without a yes from the person.
"""

from __future__ import annotations

import asyncio
import json
import re
from dataclasses import dataclass, field, replace
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import advice
import answers
import changes
import chips
import hearing
import language
import memory
import model
import money
import persona
import phrases
import reader
import talk
import voice_text
import who
from answers import Answer, num, say
from asks import IN_APP, STOCK, Ask
from facts import InventoryFacts, fact_store, load_expenses
from pending import is_cancellation, is_confirmation, is_heard, is_weak, pending_actions

CHANGES = {*STOCK, *IN_APP, "move", "count", "limit", "new_product"}
# What the app sends for its Confirm button. Anybody typing says "haan" or "yes".
_PRESSED = {"confirm", "confirmed"}
# "Cancel all", "dono rehne do".
_ALL = re.compile(r"\b(?:all|both|everything|sab|sabhi|saare|sare|dono|teeno|kuch bhi)\b")
Emit = Callable[[Dict[str, Any]], None]


@dataclass
class Line:
    """What came in, from whom."""

    text: str
    company_id: str
    session_id: str
    permissions: Any = None
    # What else the phone thought it might have heard.
    other_ways: Sequence[str] = ()
    name: str = ""
    # The app can carry out a card by itself.
    app_can: bool = False
    # The card a yes belongs to.
    action_id: str = ""
    # The last lines of the talk: (theirs, text).
    before: Sequence[Tuple[bool, str]] = ()
    # Nothing was said: the app is through with a card, and this was to come after it.
    after: Sequence[Dict[str, Any]] = ()


@dataclass
class Part:
    """The reply to one thing."""

    answer: Answer
    ask: Optional[Ask] = None
    pending: Optional[Dict[str, Any]] = None
    executed: List[Dict[str, Any]] = field(default_factory=list)
    by: str = "deterministic"            # deterministic | llm | pending
    streamed: bool = False


def _prose(text: str, **more: Any) -> Answer:
    return Answer(text, "prose", **more)


class _Turn:
    def __init__(self, line: Line, facts: InventoryFacts, emit: Emit):
        self.line, self.facts, self.emit = line, facts, emit
        self.text = " ".join(line.text.split())[:500]
        self.asks = self.text.endswith(("?", "？"))
        self.steps: List[Dict[str, Any]] = []
        self.calls = 0
        self.spoken = "english"
        self.session = memory.Session(line.company_id, line.session_id)
        self.waiting: Optional[Dict[str, Any]] = None

    # ---------------- helpers ----------------

    @property
    def shown(self) -> InventoryFacts:
        """The shop as whoever asks may see it."""
        return self.facts.for_asker()

    def tappable(self, buttons: Optional[Sequence[Dict[str, Any]]]) -> List[Dict[str, Any]]:
        """[buttons] without those for something they may not do or see: nobody should tap one to be told that."""
        def allowed(ask: Ask) -> bool:
            return all(who.may(p) for p in changes.needs(ask)) if ask.do in CHANGES else not who.missing(ask.about)

        return [b for b in buttons or [] if who.may("*") or not b.get("prompt") or all(allowed(a) for a in phrases.known(b["prompt"], self.facts, in_talk=True) or [])]

    def step(self, step: str, detail: str, kind: str) -> None:
        entry = {"id": f"{kind}{len(self.steps)}", "step": step, "kind": kind, "status": "done"}
        if detail:
            entry["detail"] = detail
        self.steps.append(entry)
        self.emit({"type": "step", **entry})

    async def drop_waiting(self) -> None:
        await asyncio.to_thread(pending_actions.clear, self.line.company_id, self.line.session_id)
        self.waiting = None

    def settle(self, ask: Ask, tries: int = 0) -> Part:
        """The card for a change, or the question that stands in its way."""
        reply = changes.settle(ask, self.facts, self.line.permissions, self.line.app_can, tries)
        if reply.kind == "clarification" and tries >= changes.MOST_TRIES:
            reply.text = f"{persona.try_again(language.is_hinglish(''))}\n\n{reply.text}"
        return Part(Answer(reply.text, reply.kind, options=reply.options, chips=reply.chips, about=reply.about), ask, reply.pending, by="pending" if reply.pending else "deterministic")

    # ---------------- what is on the screen ----------------

    async def to_the_screen(self) -> Optional[List[Part]]:
        """The reply when the line belongs to what is already there, else None."""
        yes, no, waiting = is_confirmation(self.text), is_cancellation(self.text), self.waiting
        if is_heard(self.text):
            return [Part(_prose(persona.ready(language.is_hinglish("")), chips=chips.chips(chips.FIRST)))]
        if waiting and waiting.get("tool") == changes.QUESTION:
            slot, options = str(waiting.get("slot") or ""), waiting.get("options") or []
            # "Do you mean Kissan Jam?" "Haan." Yes, that one.
            meant = str(options[0]["name"]) if yes and len(options) == 1 and slot != "same" else self.text
            if slot == "maybe":
                picked = changes.picked(waiting, meant)
                if picked is not None:
                    self.text = str(picked["name"])
                    await self.drop_waiting()
                    return None
            if meant is not self.text and (form := changes.answered(waiting, meant, self.facts)) is not None:
                return [await self.go_on(form, waiting)]
            # "Nahi" may choose "it is another one". Anywhere else a no is a no: "cancel" is
            # not what the new product is called, and neither is "haan".
            if no and slot != "same" and changes.picked(waiting, self.text) is None:
                return await self.dropped(waiting)
            if yes and slot != "same" and changes.picked(waiting, self.text) is None:
                asked = changes.ask_from(waiting.get("form") or {})
                return [self.settle(asked, int(waiting.get("tries") or 0) + 1)] if asked.do in CHANGES else [await self.one(asked, alone=True)]
            form = changes.answered(waiting, self.text, self.facts)
            if form is not None:
                return [await self.go_on(form, waiting)]
            if no:
                return await self.dropped(waiting)
        elif waiting:
            if yes and (self.session.offer is None or self.text.lower().strip(" .!") in _PRESSED):
                if is_weak(self.text) and not self.line.action_id and waiting.get("action_id") != self.session.card:
                    return [self.sure(waiting)]  # "accha" was about something else
                return await self.carry_out(waiting)
            if no and self.line.action_id in {"", waiting.get("action_id")}:
                return await self.dropped(waiting)
            # "Parle G hai?" asks. It does not say to take Parle G instead.
            form = None if self.asks else changes.edited(waiting, self.text) or changes.renamed(waiting, self.text, self.facts)
            if form is not None:
                return [await self.go_on(form, waiting)]
        elif yes and self.line.action_id and (again := await self.done_before()) is not None:
            return [again]
        elif yes and self.line.action_id:
            return [Part(_prose(say("Yeh card purana ho gaya, isliye kuch nahi badla. Ek baar phir se boliye.", "That card is too old, so nothing was changed. Please ask again.")))]
        if yes:
            if self.session.offer is not None:
                return [await self.one(self.session.offer, alone=True)]
            return [Part(_prose(persona.ready(language.is_hinglish("")), chips=chips.chips(chips.FIRST)))]
        if no:
            return [Part(_prose(persona.another_time(language.is_hinglish(""))))]
        return None

    async def dropped(self, waiting: Dict[str, Any]) -> List[Part]:
        """A no. What was asked for in the same breath is still wanted, unless all of it is dropped."""
        await self.drop_waiting()
        later = [] if _ALL.search(hearing.plain(self.text)) else waiting.get("then") or []
        return [Part(_prose(persona.dropped(language.is_hinglish(""))), by="pending"), *self.following(later)]

    def sure(self, waiting: Dict[str, Any]) -> Part:
        """The card once more, for a yes that may not have been one."""
        return Part(Answer(say("Pakka? **Haan** boliye, ya card par dabaiye.", "Sure? Say **yes**, or tap the card."), "preview"), pending=waiting, by="pending")

    def following(self, then: Sequence[Dict[str, Any]]) -> List[Part]:
        """The next card of several that were asked for at once."""
        parts: List[Part] = []
        for at, raw in enumerate(then):
            parts.append(self.settle(changes.ask_from(raw)))
            if parts[-1].pending is not None:
                self.then(parts[-1], list(then[at + 1:]))
                break
        return parts

    def then(self, part: Part, later: List[Dict[str, Any]]) -> None:
        """Keeps [later] for after the card of [part], and says so on it."""
        if not later or part.pending is None:
            return
        part.pending["then"] = later
        titles = [str((self.settle(changes.ask_from(raw)).pending or {}).get("title") or "") for raw in later]
        if part.pending.get("tool") != changes.QUESTION and any(titles):
            named = ", ".join(f"**{t}**" for t in titles if t)
            part.answer.text += say(f"\n\nIske baad: {named}.", f"\n\nAfter this: {named}.")

    async def go_on(self, form: Ask, waiting: Dict[str, Any]) -> Part:
        """The request with one more thing known. What was to come after it still is."""
        if form.do not in CHANGES:
            await self.drop_waiting()
            return await self.one(form, alone=True)
        tries = int(waiting.get("tries") or 0)
        part = self.settle(form)
        if part.pending is None:
            # It cannot be done. A yes after that is not for what was there before.
            await self.drop_waiting()
        else:
            if part.pending.get("slot") == waiting.get("slot") and part.pending.get("tool") == changes.QUESTION:
                part = self.settle(form, tries + 1)
            self.then(part, list(waiting.get("then") or []))
        return part

    async def done_before(self) -> Optional[Part]:
        """The same yes once more: a double tap, or the phone did not get the answer to the first."""
        done = await asyncio.to_thread(pending_actions.done_before, self.line.company_id, self.line.session_id, self.line.action_id)
        for _ in range(20):
            if done is None or done.get("text") is not None:
                break
            await asyncio.sleep(0.25)            # the first is still at it
            done = await asyncio.to_thread(pending_actions.done_before, self.line.company_id, self.line.session_id, self.line.action_id)
        if done is not None and done.get("text") is None:
            return Part(_prose(say("Yeh abhi ho raha tha. Ek baar dekh lijiye, phir se mat boliye.", "That was being done just now. Please check it before you ask again.")), by="pending")
        return None if done is None else Part(Answer(str(done["text"]), "executed"), executed=list(done.get("executed") or []), by="pending")

    async def carry_out(self, waiting: Dict[str, Any]) -> List[Part]:
        """A yes to the card: do what it says, once."""
        line = self.line
        if waiting.get("runs") == "app":
            button = waiting.get("confirm_label") or "Confirm"
            return [Part(Answer(say(f"Card par **{button}** dabaiye.", f"Tap **{button}** on the card."), "preview"), pending=waiting, by="pending")]
        status, action = await asyncio.to_thread(pending_actions.pop_if_match, line.company_id, line.session_id, line.action_id)
        if status != "claimed" and (again := await self.done_before()) is not None:
            return [again]
        if status == "mismatch" and action is not None:
            return [Part(Answer(say("Woh card purana tha. Ab yeh hai: ", "That was an older card. This is the one now: ") + f"**{action.get('title') or action.get('product_name')}**", "preview"), pending=action, by="pending")]
        if status != "claimed" or action is None:
            return [Part(_prose(say("Yeh card purana ho gaya, isliye kuch nahi badla. Ek baar phir se boliye.", "That card is too old, so nothing was changed. Please ask again.")))]
        self.waiting = None
        text, record = await asyncio.to_thread(changes.run, action, self.facts, line.company_id, line.permissions)
        worked = bool(record["result"].get("success"))
        if action.get("action_id"):
            await asyncio.to_thread(pending_actions.finished, line.company_id, line.session_id, str(action.get("action_id") or ""), {"text": text, "executed": [record]})
        self.facts = await asyncio.to_thread(fact_store.get, line.company_id, force=True)
        part = Part(Answer(text, "executed" if worked else "prose", about=[str(action.get("product_id") or "")]), executed=[record], by="pending")
        product = self.facts.by_id(str(action.get("product_id") or ""))
        if worked and product is not None and record["tool"] == "update_stock" and int(record["result"].get("qty_change") or 0) < 0 and product.needs_reorder and not action.get("then"):
            tail, part.answer.offer, part.answer.actions = answers.ordering([product])
            part.answer.text += tail
        if worked and "create_purchase_order" in record["tool"]:
            part.answer.actions = [{"label": say("Order dekhiye", "See the order"), "open": "purchaseOrders", "icon": "open"}]
        return [part, *self.following(action.get("then") or [])]

    # ---------------- what is wanted ----------------

    async def read(self) -> List[Part]:
        screen = changes.on_screen(self.waiting)
        offered = json.dumps(self.session.offer.to_dict(), ensure_ascii=False) if self.session.offer is not None else ""
        said = [(mine, voice_text.opening(text, 2)[:240]) for mine, text in list(self.line.before)[-2:]]
        try:
            found = await reader.read(self.text, self.facts, last=self.session.last, said=said, screen=screen, offered=offered, other_ways=self.line.other_ways)
        except model.ModelError as trouble:
            print(f"[nova] nobody to read it: {trouble.code}")
            return [Part(self.without_model(trouble.code), by="fallback")]
        self.calls += found.how == "model"
        if found.lang and self.spoken == "english":
            # The words a phone types in are not always telling. Whoever read the line knows.
            self.spoken = "hinglish" if found.lang == "hi" else "english"
            language.use(self.spoken)
        wants = _joined(found.asks)
        earlier = [changes.ask_from(self.waiting.get("form") or {})] if self.waiting else [*self.session.last, *([self.session.offer] if self.session.offer else [])]
        if len(wants) == 1 and self.waiting and not self.asks:
            wants = [changes.corrected(wants[0], earlier[0], self.text)]
        if len(wants) == 1 and (unsaid := changes.which_way(wants[0], self.text, self.facts, earlier)) is not None:
            return [Part(Answer(unsaid.text, unsaid.kind, options=unsaid.options), wants[0], unsaid.pending, by="pending")]
        self.step(say("Baat samjhi", "Understood"), ", ".join(dict.fromkeys(chips.title(a) for a in wants)), "route")
        if len(wants) == 1 and wants[0].do in {"yes", "no"}:
            return await self.said_yes_or_no(wants[0].do == "yes")
        if answers.only_when_differs(wants):
            return [Part(answers.over_time(wants, self.shown), wants[0])]
        parts: List[Part] = []
        later: List[Dict[str, Any]] = []
        for ask in wants:
            if ask.do in CHANGES and any(p.pending for p in parts):
                # One card at a time. The next comes up by itself after this one.
                later.append(ask.to_dict())
                continue
            parts.append(await self.one(ask, alone=len(wants) == 1))
        if later:
            self.then(next(p for p in parts if p.pending), later)
        if self.waiting and any(a.do in CHANGES for a in wants) and not any(p.pending for p in parts):
            await self.drop_waiting()            # as in [go_on]
        return parts

    async def said_yes_or_no(self, yes: bool) -> List[Part]:
        """The model takes it for a yes or a no that ``pending.py`` did not know.

        It once took "good day wala" for a yes. So its yes only opens things: a card is
        carried out by a yes that is one word for word, or by a tap.
        """
        if not yes:
            if self.waiting:
                return await self.dropped(self.waiting)
            return [Part(_prose(persona.another_time(language.is_hinglish(""))))]
        if self.waiting and self.waiting.get("tool") != changes.QUESTION and self.session.offer is None:
            return [self.sure(self.waiting)]
        if self.session.offer is not None:
            return [await self.one(self.session.offer, alone=True)]
        return [Part(_prose(persona.ready(language.is_hinglish("")), chips=chips.chips(chips.FIRST)))]

    async def one(self, ask: Ask, alone: bool) -> Part:
        """The reply to one thing that is wanted."""
        if ask.do in CHANGES:
            return self.settle(ask)
        if ask.do == "look" and ask.about in {"price", "profit_each", "earned"} and ask.amount and len(ask.things) == 1:
            ask.do, ask.about = "advice", "price"        # "if I sell Dolo at 35, what do I earn?"
        if ask.do == "advice" and ask.about == "grow" and not advice.asks_why(self.text):
            ask = Ask(about="grow", category=ask.category, supplier=ask.supplier)
        if ask.do in {"look", "sum"}:
            if ask.about == "spent" and who.may(*who.EXPENSES):
                await asyncio.to_thread(load_expenses, self.shown)
            return Part(answers.answer(ask, self.shown), ask)
        if ask.do == "chat":
            return Part(talk.chat(ask, self.shown), ask)
        if ask.do == "not_shop":
            return Part(talk.not_shop(ask), ask)
        if ask.do in {"advice", "how_to", "setting", "open"}:
            return await self.written(ask, alone)
        return Part(talk.which_meaning(ask), ask)

    async def written(self, ask: Ask, alone: bool) -> Part:
        """Advice and help: the two things whose words are the model's."""
        source = advice.advise(ask, self.text, self.shown) if ask.do == "advice" else talk.how_to(self.text)
        answer: Optional[Answer] = None
        streamed = False
        try:
            async for piece in source:
                if isinstance(piece, Answer):
                    answer = piece
                elif alone:
                    streamed = True
                    self.emit({"type": "delta", "content": piece})
        except model.ModelError as trouble:
            print(f"[nova] nobody to write it: {trouble.code}")
        if answer is not None and not streamed and answer.used:
            return Part(answer, ask)             # worked out, with nobody asked
        self.calls += 1
        if answer is None or not answer.text:
            if streamed:
                self.emit({"type": "reset"})
            fallback = answers.answer(Ask(about="grow"), self.shown) if ask.do == "advice" else talk.how_to_offline(self.text)
            return Part(fallback, ask, by="fallback")
        return Part(answer, ask, by="llm", streamed=streamed)

    def without_model(self, why: str) -> Answer:
        """Still worth something: a product that is named, or what can always be asked."""
        thing = reader.only_a_name(self.text, self.facts)
        return answers.answer(thing, self.shown) if thing else talk.no_model(why)


# A card of these is about one product.
_ONE_BY_ONE = {"damage", "move", "count", "limit"}


def _joined(wants: Sequence[Ask]) -> List[Ask]:
    """Two of the same change to different products are one change to both, where one card can hold them."""
    out: List[Ask] = []
    for ask in wants:
        if ask.do in _ONE_BY_ONE and len(ask.things) > 1:
            out += [replace(ask, things=[thing]) for thing in ask.things]
            continue
        same = next((a for a in out if a.do == ask.do and a.do in STOCK and a.things and ask.things and not a.every and not ask.every
                     and (a.place, a.supplier) == (ask.place, ask.supplier)), None)
        if same is not None:
            same.things += ask.things
        elif ask not in out:
            out.append(ask)
    return out


# ---------------------------------------------------------------------------
# The whole reply
# ---------------------------------------------------------------------------

_PRIVATE = {"form", "then", "tries"}


def _moods(part: Part) -> str:
    ask, answer = part.ask, part.answer
    if ask is None or ask.do != "look" or not answer.used:
        return ""
    if ask.about in {"low", "out"} and not ask.things:
        return "short" if answer.kind == "report" else "fine"
    return "hit" if ask.about == "best_sellers" and ask.rank != "least" and answer.kind == "report" else ""


async def turn(line: Line, facts: InventoryFacts, emit: Emit = lambda event: None) -> Dict[str, Any]:
    """The reply, as ``/api/chat`` sends it. What happens on the way goes to [emit]."""
    money.use(facts.currency)
    who.use(line.permissions)
    work = _Turn(line, facts, emit)
    work.session, work.waiting = await asyncio.gather(
        asyncio.to_thread(memory.get, line.company_id, line.session_id), asyncio.to_thread(pending_actions.get, line.company_id, line.session_id))
    session = work.session
    spoken = language.read(line.text)
    if spoken == "english" and session.language and len(line.text.split()) <= 3:
        spoken = session.language                # "20" and "Dolo" are in whatever was spoken before
    language.use(spoken)
    work.spoken = spoken
    persona.meet(session.turn, line.name)

    emit({"type": "step", **_data_step(facts)})
    if not facts.products_loaded:
        # Not one word about a shop that could not be opened: it would sound like an empty one.
        parts: Optional[List[Part]] = [Part(_prose(say("Abhi aapki dukaan khul nahi rahi. Thodi der mein phir poochiye.", "I can't open your shop right now. Please ask again in a moment.")), by="fallback")]
    else:
        parts = work.following(line.after) if line.after else await work.to_the_screen()
    if parts is None:
        parts = await work.read()
    card = next((p for p in parts if p.pending), None)
    for part in parts:
        if part.answer.slot and not part.pending and card is None and part.ask is not None:
            # "Which Sharma?" for a question. The answer to it continues that question.
            part.pending = changes.question(part.ask, part.answer.slot, part.answer.text, part.answer.options).pending
            card = part
    if card is not None and card.pending is not work.waiting:
        card.pending = await asyncio.to_thread(pending_actions.put, line.company_id, line.session_id, card.pending)

    first, asked = parts[0], [p.ask for p in parts if p.ask is not None and p.ask.do not in {"chat", "not_shop", "unsure", "how_to", "open", "setting"}]
    session.last = asked or session.last
    session.offer = next((p.answer.offer for p in reversed(parts) if p.answer.offer is not None), None) if card is None else None
    session.card = str(card.pending.get("action_id") or "") if card is not None and card.pending else ""
    session.turn += 1
    session.language = spoken = work.spoken
    saving = asyncio.create_task(asyncio.to_thread(memory.keep, session))

    hi = spoken == "hinglish"
    sections = [{"title": chips.title(p.ask) if p.ask else "Nova", "text": p.answer.text, "visual": p.answer.visual, "items": p.answer.items} for p in parts] if len(parts) > 1 and all(p.ask is not None for p in parts) else None
    if len(parts) == 1:
        text = persona.flavour(_moods(first), first.answer.text, hi) if not first.streamed else first.answer.text
    elif sections:
        text = "\n\n".join(f"### {s['title']}\n\n{s['text']}" for s in sections)
    else:
        text = "\n\n".join(p.answer.text for p in parts)
    lead = card or first
    shown = lead.answer
    question = bool(card and card.pending and card.pending.get("tool") == changes.QUESTION)
    kind = shown.kind
    if card and not question:
        kind = "bulk_preview" if card.pending.get("tool") == changes.MANY else "preview"  # type: ignore[union-attr]
    about = shown.about[0] if len(shown.about) == 1 else ""
    product = work.facts.by_id(about) if about else None
    suggestions = work.tappable(shown.chips) or work.tappable([] if card else chips.after(lead.ask, product.name if product and lead.ask and lead.ask.things else "") if lead.ask and lead.ask.do in {"look", "advice"} else [])
    for part in parts:
        for step, detail, step_kind in part.answer.steps:
            work.step(step, detail, step_kind)
    executed = [e for p in parts for e in p.executed]
    speech = voice_text.speech(text, hi, sections)
    await saving
    return {
        "answer": text,
        "streamed": first.streamed and len(parts) == 1,
        "intent": "EXECUTION" if card or executed else "ANALYTICS" if lead.ask and lead.ask.do == "look" else "KNOWLEDGE",
        "answered_by": next((p.by for p in parts if p.by != "deterministic"), "deterministic"),
        "response_kind": kind,
        "executed_actions": executed,
        "pending_action": {k: v for k, v in card.pending.items() if k not in _PRIVATE} if card and card.pending and not question else None,
        "clarification_options": shown.options,
        "items": shown.items if not sections else None,
        "visual": shown.visual if not sections else None,
        "sections": sections,
        "suggestions": suggestions[:3],
        "actions": work.tappable(shown.actions) or None,
        "evidence": shown.evidence(work.facts),
        "speech": speech,
        "expects_reply": bool(card or session.offer or shown.kind == "clarification"),
        "trace": [_data_step(work.facts), *work.steps],
        # For the log only: what kind of thing was asked, and how often the model was.
        "did": ",".join(f"{p.ask.do}:{p.ask.about}" if p.ask.about else p.ask.do for p in parts if p.ask) or "reply",
        "model_calls": work.calls,
    }


def _data_step(facts: InventoryFacts) -> Dict[str, Any]:
    counted = [say(f"{num(len(facts.products))} cheezein", f"{num(len(facts.products))} products")]
    if facts.invoices and who.may(*who.BILLS):
        counted.append(f"{num(len(facts.invoices))} bills")
    return {"id": "data", "step": say("Aapki dukaan dekhi", "Looked at your shop"), "detail": ", ".join(counted), "kind": "data", "status": "done"}
