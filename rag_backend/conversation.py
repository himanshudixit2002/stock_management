"""Talking, as opposed to querying.

The answer bank in `deterministic.py` is very good at questions that are really
database queries. Everything else — a greeting, "how can you help me", "thanks",
"are you a bot", "I don't understand" — used to fall through it, reach a model
that had nothing useful to add, and land on the same fallback:

    deterministic._summary(facts)

...which is the inventory metrics table. So four different conversational turns
in a row produced four identical tables, and the assistant looked broken. That
default is the single worst thing in the transcript: it answers nothing, it is
the same every time, and it is *confidently* the same every time.

Three rules here:

* **Never a metrics table.** If the assistant did not understand, it says so
  and asks. A wall of numbers is not a way of saying "pardon?".
* **Always grounded.** Even "hello" reports something true about this
  workspace, so the answer could not have come from any other shop.
* **Never word-for-word twice.** Replies rotate on how far into the
  conversation we are, and a repeat of the same intent changes shape.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Dict, List, Optional, Sequence

import language
import pending
import persona
from facts import InventoryFacts


@dataclass
class Reply:
    text: str
    kind: str = "prose"


# ---------------------------------------------------------------------------
# Matching
# ---------------------------------------------------------------------------

def _norm(text: str) -> str:
    return " ".join((text or "").lower().replace("?", " ").replace("!", " ").split())


def _has(q: str, phrases: Sequence[str]) -> bool:
    return any(p in q for p in phrases)


def _has_thanks_or_bye(q: str, phrases: Sequence[str]) -> bool:
    """Short tokens like ``ty`` must be whole words.

    Substring matching treated *kis party ka paisa baki hai?* as thanks,
    because ``ty`` sits inside ``party``.
    """
    for phrase in phrases:
        if len(phrase) <= 3:
            if re.search(rf"\b{re.escape(phrase)}\b", q):
                return True
        elif phrase in q:
            return True
    return False


GREETING_EXACT = {
    "hi", "hii", "hiii", "hey", "heya", "hello", "helo", "yo", "sup", "hola",
    "namaste", "namaskar", "hi there", "hello there", "hey there", "good morning",
    "good afternoon", "good evening", "morning", "gm", "greetings", "howdy",
    "hi ai", "hello ai", "hey ai", "kaise ho", "kya haal", "kya haal hai",
    "suno", "hello nova", "hi nova", "hey nova",
}
GREETING_PHRASES = (
    "how are you", "how r u", "how's it going", "hows it going", "what's up",
    "whats up", "you there", "are you there", "you awake",
    "kaise ho", "kya haal", "sab theek", "namaste nova",
)

ATTENTION_PHRASES = (
    "sun rahi ho", "sun rahe ho", "sun raha hai", "awaaz aa rahi", "can you hear", "are you listening",
    "nova sun", "nova suno",
)

# Deliberately generous. "How can you help me" reaching the fallback instead of
# this list is exactly the bug that produced four identical stock tables.
CAPABILITY_PHRASES = (
    "what can you do", "what can u do", "what do you do", "what are you capable",
    "what are your capabilities", "your capabilities", "capabilities",
    "how can you help", "how can u help", "how do you help", "can you help",
    "what can you help", "how can you assist", "what can you offer",
    "what are your features", "your features", "what features",
    "who are you", "what are you", "tell me about yourself", "about yourself",
    "introduce yourself", "what is this", "what's this app", "whats this app",
    "what should i ask", "what can i ask", "give me examples", "show me examples",
    "examples of what you can do", "what are you for", "why should i use you",
    "what's the point of you", "how are you useful", "use of you", "your job",
    "your purpose",
    "kya kar sakte ho", "kya kar sakti ho", "kaise help", "kya help",
    "tum kaun ho", "aap kaun ho", "kya kya kar sakte", "help karo",
    "kya pooch sakta", "kya puch sakta", "examples do",
)

# A bare "help me" is a request for the menu. "Help me find gauze pads" is a
# lookup with manners on it, so these only count on a short message.
CAPABILITY_WEAK = ("help me", "i need help", "need help", "can you help", "help")

IDENTITY_PHRASES = (
    "are you a bot", "are you human", "are you real", "are you ai", "are you an ai",
    "who made you", "who built you", "who built this", "who created you",
    "who developed", "who owns you", "which model",
    "what model", "are you chatgpt", "are you gemini", "are you claude",
    "do you use ai", "are you a robot", "are you a person",
)

HOW_PHRASES = (
    "how do you work", "how does this work", "how do you know", "where do you get",
    "how are you calculating", "how do you calculate", "can i trust", "are you accurate",
    "are you sure", "is this accurate", "is this correct", "how reliable",
    "do you make things up", "do you hallucinate", "is this real data",
)

THANKS_PHRASES = (
    "thank", "thanks", "thx", "ty", "appreciate", "well done", "good job",
    "nice work", "great work", "perfect", "awesome", "brilliant", "helpful",
    "you're the best", "youre the best", "love it", "good bot", "nice one",
    "shukriya", "dhanyavad", "dhanyavaad", "thank you ji",
)

BYE_PHRASES = (
    "bye", "goodbye", "see you", "see ya", "later", "that's all", "thats all",
    "that is all", "i'm done", "im done", "nothing else", "no more questions",
    "good night", "goodnight", "catch you later",
    "alvida", "phir milenge", "bas itna", "theek hai bye",
)

CONFUSED_PHRASES = (
    "i don't understand", "i dont understand", "don't understand",
    "dont understand", "what do you mean", "what does that mean", "confusing",
    "explain that", "explain this", "explain it", "in simple words",
    "simpler", "i'm lost", "im lost", "come again", "say that again",
    "what does this mean", "not clear", "unclear", "makes no sense", "lost me",
    "samajh nahi aaya", "samajh nahi aayi", "phir se bolo", "simple mein",
)

# Whole-message only. As substrings these would swallow every "what ..."
# question in the app.
CONFUSED_EXACT = {"huh", "what", "eh", "sorry", "wdym", "?", "come again"}

ADVICE_PHRASES = (
    "what should i do", "what do you suggest", "any advice", "give me advice",
    "advise me", "what would you do", "your suggestion", "suggest something",
    "where should i start", "what's my next step", "whats my next step",
    "what next", "help me improve", "make it better", "what's wrong",
    "whats wrong", "anything i should know", "anything wrong",
)

SMALLTALK_PHRASES = (
    "tell me a joke", "joke", "sing", "poem", "who is your favourite",
    "do you sleep", "do you get tired", "are you happy", "do you like",
    "what's your name", "whats your name", "your name", "how old are you",
    "where are you from", "do you have feelings",
)

# Unambiguous: these are aimed at the assistant and nothing else.
_FRUSTRATION_DIRECT = (
    "are you dumb", "you are dumb", "you're dumb", "so dumb", "are you stupid",
    "you are stupid", "you're stupid", "you suck", "you are useless",
    "you're useless", "not helping", "you are not helping", "you're not helping",
    "waste of time", "you don't understand", "you dont understand",
    "you didn't understand", "you didnt understand", "not what i asked",
    "i didn't ask", "i didnt ask", "read my question", "same answer",
    "same thing again", "same reply", "you repeat", "stop repeating",
    "repeating yourself", "be more advanced", "understand my question",
    "answer my question", "wrong answer", "that's not what i meant",
    "thats not what i meant", "you keep giving", "again the same",
)

# Bare complaints. "My dead stock situation is terrible" is a data question,
# not a complaint about me, so these only count when the message is short and
# actually pointed at the assistant.
_FRUSTRATION_VAGUE = (
    "useless", "rubbish", "nonsense", "garbage", "terrible", "this sucks",
    "pointless", "hopeless", "awful",
)
_AIMED_AT_ME = ("you", "your", "this", "that", "it")


def is_frustrated(question: str) -> bool:
    q = _norm(question)
    if _has(q, _FRUSTRATION_DIRECT):
        return True
    if not _has(q, _FRUSTRATION_VAGUE):
        return False
    words = q.split()
    return len(words) <= 8 and any(w.strip(".,") in _AIMED_AT_ME for w in words)


# Things outside this workspace entirely: no feed, no scrape, no browsing.
_EXTERNAL_TOPICS = (
    ("market trends", (
        "market trend", "market trends", "trending", "trend in market", "trends in market",
        "whats trending", "what's trending", "in demand right now", "hot selling",
        "hot in market", "market demand", "popular right now", "viral", "google trend",
        "according to the market", "as per market", "market research", "what sells well",
        "selling well in market", "demand in market",
    )),
    ("competitor and market pricing", (
        "competitor", "competition price", "market price", "market rate",
        "what others charge", "other shops", "amazon price", "flipkart price",
        "cheapest supplier online", "find me a supplier", "wholesale rate online",
    )),
    ("news and outside events", (
        "the news", "weather", "festival calendar", "gst rate", "tax rate",
        "government scheme", "import duty", "stock market", "share price",
    )),
)


def external_topic(question: str) -> Optional[str]:
    """The outside-world thing a question asks for, if any."""
    q = _norm(question)
    for label, phrases in _EXTERNAL_TOPICS:
        if _has(q, phrases):
            return label
    return None


# ---------------------------------------------------------------------------
# Variation
# ---------------------------------------------------------------------------

def _turns(history: Optional[List[Dict[str, str]]]) -> int:
    return len(history or [])


def _pick(options: Sequence[str], history) -> str:
    """Rotate through phrasings so two turns never read identically."""
    return options[_turns(history) // 2 % len(options)]


def said_before(history, marker: str) -> bool:
    """Has the assistant already said this, anywhere in this conversation?

    The whole window is searched, not the last turn or two: the transcript that
    prompted this had the identical capability table printed at turn one and
    again at turn five. The client already caps what it sends, so there is
    nothing to scan past.
    """
    if not history:
        return False
    for turn in history:
        if not isinstance(turn, dict):
            continue
        if turn.get("role") in ("user", "human"):
            continue
        if marker.lower() in str(turn.get("content", "")).lower():
            return True
    return False


# ---------------------------------------------------------------------------
# The one live detail that proves this is their shop
# ---------------------------------------------------------------------------

def _hook(facts: InventoryFacts) -> str:
    """A true, specific sentence about this workspace, right now."""
    s = facts.summary()
    out, low = facts.out_of_stock, facts.low_stock
    hi = language.is_hinglish("")
    if out:
        name = out[0].name
        if len(out) == 1:
            return f"**{name}** khatam hai." if hi else f"**{name}** is out of stock."
        if hi:
            return f"**{len(out)}** cheezein khatam hain, **{name}** bhi."
        return f"**{len(out)}** products are out of stock, **{name}** among them."
    if low:
        name = sorted(low, key=lambda p: p.quantity)[0].name
        if len(low) == 1:
            return f"**{name}** kam bacha hai." if hi else f"**{name}** is running low."
        if hi:
            return f"**{len(low)}** cheezein kam hain, sabse zyada **{name}**."
        return f"**{len(low)}** products are running low, **{name}** the most."
    if s["total_products"]:
        return "Aaj sab shelves bhari hain!" if hi else "Nothing is running low today."
    return "Abhi catalog khaali hai, pehla product daalte hain?" if hi else "Your catalog is empty so far."


def _next_step(facts: InventoryFacts) -> str:
    """The most useful thing this workspace could do next, as an invitation."""
    s = facts.summary()
    hi = language.is_hinglish("")
    if s["reorder_count"]:
        return "Boliye *kya order karna hai*, list bana deti hoon." if hi else "Ask *what should I order?* for the list."
    if s["low_stock_count"]:
        return "Boliye *low stock dikhao*." if hi else "Say *restock all low stock items to their minimum* to fix it."
    if s["history_coverage_pct"] < 25:
        return (
            "Bikri likhte jaiye, phir main order bhi bata doongi."
            if hi
            else "Record stock going out as you sell, and I can tell you what to order."
        )
    return "Aaj kya dekhein?" if hi else "Ask *what should I order next?* any time."


# ---------------------------------------------------------------------------
# The replies
# ---------------------------------------------------------------------------

def _greeting(facts: InventoryFacts, business_type: str, history, lang: str = "english") -> str:
    return f"{persona.greeting(lang == 'hinglish')} {_hook(facts)} {_next_step(facts)}"


def _capabilities(
    facts: InventoryFacts,
    business_type: str,
    history,
    repeat: bool,
    lang: str = "english",
) -> str:
    s = facts.summary()
    if repeat:
        # They have read the menu and are telling me it didn't help. Asking is
        # more useful than printing it again.
        return (
            "Let me just ask: what are you actually trying to get done? I could "
            f"reorder the **{s['reorder_count']}** products that need it, or top up the "
            f"**{s['low_stock_count']}** running low."
        )

    rows = [
        "| **Check stock** | *How many gauze pads do I have?* |",
        "| **Change stock** | *Add 50 units of Cannula 18G* |",
        "| **Order what's needed** | *Order what each low stock item needs* |",
        "| **Collect payments** | *Who owes me money?* |",
        "| **Find problems** | *What is expiring soon?* |",
    ]
    intro = (
        "Main **Nova** hoon, aapki dukaan ki saathi. Stock ya payment poochiye, order banwaiye, "
        "sab bol ke ho jayega!"
        if lang == "hinglish"
        else "I'm **Nova**. Ask me about stock, orders, payments or expiry, or tell me "
        "what to change."
    )
    return (
        intro
        + "\n\n"
        + _table(["What I do", "Just say"], rows)
        + (
            "\n\nMain sirf aapki dukaan dekhti hoon, not market prices or the web."
            if lang == "hinglish"
            else "\n\nI only see your shop, not market prices or the web."
        )
    )


def _identity(facts: InventoryFacts, history) -> str:
    if language.is_hinglish(""):
        return (
            "Main Nova hoon, aapki dukaan ki AI saathi: software, not a person. Live stock dekhti "
            "hoon, aur aapki haan ke bina kuch nahi badalti."
        )
    return (
        "I'm Nova, your shop's AI buddy: software, not a person. I read your live stock and "
        "sales, and only change what you approve."
    )


def _how_it_works(facts: InventoryFacts, history) -> str:
    s = facts.summary()
    return (
        f"Every number is read from your live inventory: **{s['total_products']}** "
        f"products and the last **{facts.window_days}** days of movement. I can only be as "
        f"good as what's recorded, and **{s['history_coverage_pct']}%** of your products "
        "have sales history. Before I change anything, I show you and wait for a yes."
    )


def _thanks(facts: InventoryFacts, history) -> str:
    who = persona.ji(True)
    if language.is_hinglish(""):
        return persona.pick((f"Arre{who}, yeh toh mera kaam hai!", f"Hamesha{who}!", "Khushi hui. Aur kuch?"))
    return persona.pick((f"Any time{who}!", f"Happy to help{who}!", "Always. Anything else?"))


def _goodbye(facts: InventoryFacts, history) -> str:
    low = len(facts.low_stock) + len(facts.out_of_stock)
    if language.is_hinglish(""):
        tail = f" **{low}** cheezein mangwani hain, yaad rakhiyega." if low else " Dukaan ekdum set hai!"
        return persona.pick(("Phir milte hain!", "Chaliye, milte hain.", "Bye! Achha din ho.")) + tail
    tail = f" **{low}** product{'s' if low != 1 else ''} still need{'' if low != 1 else 's'} restocking." if low else " Your shop is all set!"
    return persona.pick(("See you!", "Until next time!", "Bye for now!")) + tail


def _confused(facts: InventoryFacts, history) -> str:
    if language.is_hinglish(""):
        return "Sorry ji, phir se samjhaati hoon. Kaunsi baat clear nahi hui? Ya poochiye *kya kam hai* ya *kya order karna hai*."
    return (
        "Sorry, let me try again in plainer terms. Which part was unclear? Or ask "
        "*what's running low?* or *what should I order next?*"
    )


def _smalltalk(facts: InventoryFacts, history) -> str:
    if language.is_hinglish(""):
        return f"Haha, gappe bhi chalti hain! Main Nova, aapke stock pe nazar rakhti hoon. {_hook(facts)}"
    return f"Always up for a chat! I'm Nova, I look after your stock. {_hook(facts)}"


def _own_trend_offer(facts: InventoryFacts) -> str:
    """What can honestly stand in for market data: their own sales."""
    if facts.history_is_reliable:
        movers = sorted(
            (p for p in facts.products if p.units_out_window > 0),
            key=lambda p: -p.units_out_window,
        )[:3]
        if movers:
            named = ", ".join(f"**{p.name}**" for p in movers)
            return f"Selling fastest in your shop: {named}."
    return "Record stock going out as you sell, and I can show what's trending in your shop."


def out_of_scope(topic: str, facts: InventoryFacts) -> str:
    return (
        f"I can't see {topic}: no market data, competitor prices or web, only your own "
        f"stock and sales. {_own_trend_offer(facts)}"
    )


def scope_note(topic: str) -> str:
    """Appended when a question asks for one thing I have and one I don't."""
    return f"\n\n> On {topic}: no outside feed reaches me, only your own stock and sales."


def repair(question: str, facts: InventoryFacts, history=None) -> str:
    """Own it, say what went wrong, and offer something concrete.

    Repeating the previous answer here is what turned one bad reply into an
    argument.
    """
    topic = external_topic(question)
    opening = _pick(
        (
            "Sorry, that wasn't the answer you asked for.",
            "You're right, sorry.",
            "Fair point, sorry.",
        ),
        history,
    )
    if topic:
        return (
            f"{opening} You asked about {topic}, and I can't see outside your shop. "
            f"{_own_trend_offer(facts)}"
        )
    return (
        f"{opening} Tell me again in your own words, or try *what's running low?* or "
        "*what should I order next?*"
    )


def fallback(question: str, facts: InventoryFacts, history=None) -> str:
    """What to say when nothing understood the question.

    Never the metrics table. That table was the old default, and printing it
    for four unrelated questions in a row is what made the assistant look
    broken. Not understanding is a thing you *say*.
    """
    opening = _pick(
        (
            "I didn't quite catch that.",
            "I'm not sure what you mean.",
            "I don't want to guess at that one.",
        ),
        history,
    )
    topic = external_topic(question)
    if topic:
        return out_of_scope(topic, facts)

    s = facts.summary()
    if language.is_hinglish(""):
        return (
            persona.pick(("Yeh theek se samajh nahi aaya.", "Hmm, yeh pakad nahi paayi.", "Ek baar aur boliye?"))
            + " Aise poochiye: *kya kam hai*, *maggi kitna hai*, ya *20 maggi add karo*."
        )
    return (
        f"{opening} Try asking another way, like *{_example(facts)}* You have "
        f"**{s['total_products']}** products, **{s['low_stock_count']}** running low."
    )


def _example(facts: InventoryFacts) -> str:
    if facts.summary()["reorder_count"]:
        return "what should I order next?"
    if facts.low_stock or facts.out_of_stock:
        return "what's running low?"
    return "how is my inventory configured?"


def _table(headers: List[str], rows: List[str]) -> str:
    head = "| " + " | ".join(headers) + " |"
    sep = "| " + " | ".join([":---"] * len(headers)) + " |"
    return "\n".join([head, sep] + rows)


# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------

def reply(
    question: str,
    facts: InventoryFacts,
    business_type: str = "retail_store",
    history: Optional[List[Dict[str, str]]] = None,
) -> Optional[Reply]:
    """A conversational answer, or None to let the data layer take the question."""
    q = _norm(question)
    if not q:
        return None

    lang = language.detect(question)

    # Being told the answer was bad outranks everything. Running the normal
    # dispatch here is what printed the same rejected table a third time.
    if is_frustrated(q):
        return Reply(repair(question, facts, history))

    if q in GREETING_EXACT or _has(q, GREETING_PHRASES):
        return Reply(_greeting(facts, business_type, history, lang=lang))

    if _has(q, IDENTITY_PHRASES):
        return Reply(_identity(facts, history))

    if _has(q, HOW_PHRASES):
        return Reply(_how_it_works(facts, history))

    if _has(q, CAPABILITY_PHRASES) or (
        len(q.split()) <= 4 and _has(q, CAPABILITY_WEAK)
    ):
        return Reply(
            _capabilities(
                facts,
                business_type,
                history,
                repeat=said_before(history, "I'm **Nova**")
                or said_before(history, "Main **Nova**"),
                lang=lang,
            )
        )

    # Thanks and goodbyes are short by nature; a long message that merely
    # contains "thanks" is usually a real question with manners attached.
    if len(q.split()) <= 6:
        if _has_thanks_or_bye(q, THANKS_PHRASES):
            return Reply(_thanks(facts, history))
        if _has_thanks_or_bye(q, BYE_PHRASES):
            return Reply(_goodbye(facts, history))

    if q in CONFUSED_EXACT or _has(q, CONFUSED_PHRASES):
        return Reply(_confused(facts, history))

    if _has(q, SMALLTALK_PHRASES):
        return Reply(_smalltalk(facts, history))

    # A yes or a no with nothing waiting for one is someone being polite, or
    # changing their mind. "I didn't get that" is the wrong thing to say back.
    if len(q.split()) <= 5:
        hinglish = lang == "hinglish"
        if _has(q, ATTENTION_PHRASES):
            return Reply(persona.here(hinglish))
        if pending.is_cancellation(question):
            return Reply(persona.another_time(hinglish))
        if pending.is_confirmation(question):
            return Reply(persona.ready(hinglish))

    # Asked *only* about the outside world. Mixed questions fall through to the
    # data layer and pick up `scope_note` at the end instead.
    topic = external_topic(q)
    if topic and not _has(q, (
        "grow", "growth", "my stock", "my inventory", "reorder", "order next",
        "low stock", "what should i buy", "my business", "my shop",
    )):
        return Reply(out_of_scope(topic, facts))

    return None
