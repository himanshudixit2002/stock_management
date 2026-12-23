"""What Nova says aloud, written the way a voice needs it.

The screen shows "Amul Milk ke **6** bache hain". Handed to an English voice,
that comes out as English words nobody has ever said. Hindi voices read Hindi
script, and read the English names in between with the right accent, so the
Hindi half of a sentence is put back into its own script before it is spoken.

Every Hindi word Nova's own lines use has to be in ``HINDI``; a test walks the
conversations and fails on one that is not.
"""

from __future__ import annotations

import re
from typing import Any, Dict, List, Optional

MAX_SENTENCES = 3
MAX_CHARS = 220

HINDI: Dict[str, str] = {}
for _line in """
hai है|hain हैं|ho हो|hoon हूँ|hun हूँ|hoga होगा|hogi होगी|honge होंगे|tha था|the थे|thi थी|ka का|ki की|ke के|ko को|se से|mein में|me में
pe पे|par पर|ne ने|tak तक|aur और|ya या|toh तो|bhi भी|hi ही|na ना|nahi नहीं|haan हाँ|ji जी|kya क्या|kaun कौन|kaunsa कौनसा|kaunsi कौनसी|kitna कितना
kitne कितने|kitni कितनी|kaise कैसे|kahan कहाँ|kab कब|kyun क्यों|jab जब|ab अब|abhi अभी|aaj आज|kal कल|phir फिर|pehle पहले|baad बाद|sab सब|saari सारी|saara सारा
kuch कुछ|koi कोई|kisi किसी|kisne किसने|ek एक|do दो|dono दोनों|yeh ये|woh वो|isse इससे|isliye इसलिए|inka इनका|inmein इनमें से|mera मेरा|meri मेरी|main मैं|hum हम
aap आप|aapka आपका|aapki आपकी|aapke आपके|aapko आपको|apna अपना|apni अपनी|apne अपने|har हर|kul कुल|bas बस|sirf सिर्फ़|thoda थोड़ा|zyada ज़्यादा|kam कम|bahut बहुत
kareeb करीब|yaani यानी|sabse सबसे|saaf साफ़|theek ठीक|sahi सही|achha अच्छा|accha अच्छा|badhiya बढ़िया|mast मस्त|ekdum एकदम|shabash शाबाश|wah वाह|baat बात|arre अरे
suniye सुनिए|dhyan ध्यान|dijiye दीजिए|lijiye लीजिए|kijiye कीजिए|boliye बोलिए|poochiye पूछिए|pooch पूछ|inme इनमें|dhanda धंधा|badhaun बढ़ाऊं|bik बिक|deta देता|dilao दिलाओ|haal हाल|jaldi जल्दी|kisse किससे|lene लेने|mere मेरे|nikalo निकालो|nuksaan नुकसान|saare सारे|aaiye आइए|chaliye चलिए|lagaiye लगाइए|mangwaiye मंगवाइए|dekhein देखें
karun करूँ|karo करो|kar कर|karna करना|karni करनी|karne करने|bikte बिकते|barabar बराबर|doosra दूसरा|kamai कमाई|pakka पक्का|mujhe मुझे|dekhna देखना|sun सुन|hote होते|karke करके|karti करती|deti देती|doon दूँ|doongi दूँगी|di दी|diya दिया|dete देते|dena देना|lena लेना|loon लूँ|len लें|lein लें|liya लिया|lete लेते
bana बना|bhej भेज|dila दिला|yaad याद|daal डाल|nikaalun निकालूँ|mangwa मंगवा|mangwani मंगवानी|mangwana मंगवाना|mangwane मंगवाने|bata बता|sakti सकती|sakte सकते|sakta सकता
jayega जाएगा|jayegi जाएगी|jaye जाए|jaiye जाइए|jaisa जैसा|jaise जैसे|gaya गया|gaye गए|gayi गई|aayi आई|aaya आया|aata आता|jaata जाता|hue हुए|hua हुआ|hui हुई|rehne रहने|bijli बिजली|diye दिए|kiraya किराया|chai चाय|petrol पेट्रोल|doodh दूध|mile मिले|kharcha ख़र्चा|kharab ख़राब|udhaar उधार|kisko किसको|dilana दिलाना|badalna बदलना|badal बदल|rakhni रखनी|rakhna रखना|rakhein रखें|khol खोल|chalu चालू|band बंद|kis किस|likh लिख|bhejun भेजूँ|bol बोल|banwaiye बनवाइए|neeche नीचे|update अपडेट|liye लिए|mangwao मंगवाओ|mangao मंगाओ|dikhaati दिखाती|raha रहा|rahi रही|rahe रहे
khatam ख़त्म|bacha बचा|bache बचे|bachi बची|bachte बचते|baki बाक़ी|bharpoor भरपूर|bhari भरी|khaali ख़ाली|naya नया|cheez चीज़|cheezein चीज़ें|dukaan दुकान|dukan दुकान|saman सामान|maal माल
bikta बिकता|bikti बिकती|bika बिका|bike बिके|bikri बिक्री|bech बेच|kharid ख़रीद|laagat लागत|paisa पैसा|paise पैसे|rupaye रुपये|fansa फँसा|khulega खुलेगा|hisaab हिसाब|logon लोगों|naam नाम|jagah जगह
din दिन|mahine महीने|ghante घंटे|roz रोज़|zaroorat ज़रूरत|chahein चाहें|chahiye चाहिए|chuka चुका|chuke चुके|mila मिला|mil मिल|milte मिलते|kahin कहीं|andar अंदर|neeche नीचे|upar ऊपर
awaaz आवाज़|samajh समझ|samjhaati समझाती|pakad पकड़|paayi पाई|baar बार|saathi साथी|bina बिना|badla बदला|badalti बदलती|dekhti देखती|rakhti रखती|nazar नज़र|chhod छोड़|waisa वैसा|kaam काम
khushi ख़ुशी|hamesha हमेशा|namaste नमस्ते|haazir हाज़िर|yahan यहाँ|yakeen यक़ीन|gappe गप्पे|chalti चलती|chalega चलेगा|padta पड़ता|padi पड़ी|pada पड़ा|likha लिखा|likhi लिखी|likhte लिखते|rakha रखा
mehenga महँगा|sasta सस्ता|wala वाला|wale वाले|wali वाली|dete देते|daalte डालते|dekhe देखे|dekh देख|aise ऐसे|aisa ऐसा|kaunsi कौनसी|roza रोज़|dete देते|kabhi कभी|mat मत|bol बोल|dijiyega दीजिएगा|rakhiyega रखिएगा
clear क्लियर|jo जो|uska उसका|us उस|unka उनका|is इस|apne अपने|lagte लगते|likha लिखा|bharosa भरोसा|bhejti भेजती|achhe अच्छे|umeed उम्मीद|chinta चिंता|sahib साहब|behen बहन|saal साल|late लेट|toh तो|sahi सही|kaafi काफ़ी
badhega बढ़ेगा|badhega बढ़ेगा|galat ग़लत|maaf माफ़|shukriya शुक्रिया|swagat स्वागत|dikha दिखा|dikhao दिखाओ|dikhaun दिखाऊँ|kholun खोलूँ|kholti खोलती|taiyaar तैयार|haha हाहा
""".strip().splitlines():
    for _pair in _line.split("|"):
        _latin, _, _script = _pair.partition(" ")
        HINDI[_latin.strip()] = _script.strip()

# English that Indians say in the middle of Hindi, and that Hindi voices know.
ENGLISH_IN_HINDI = set(
    """
    add order stock total rate margin product products offer reminder overdue supplier customer cancel done ready clear tap
    sorry software not a person live good morning afternoon evening bye best sellers shelves shelf set growth reorder point
    list expire packets packet units unit pcs piece whatsapp payment bill bills invoice invoices record catalog bharosa ok okay
    superhit star low minimum time maggi change orders payments expiry limit whatsapp category phone number customer shop report whole all nova ai an of the percent cost discount rupees yes no print item items first
     average kg g ml """.split()
)

_NOT_PROSE = re.compile(r"^\s*(?:#{1,6}\s|\||>)")
_BULLET = re.compile(r"^\s*(?:[-*•]|\d+\.)\s+")
_TAGS = re.compile(r"\[(?:STATS|ACTION|PENDING):.*?\]", re.DOTALL)
_MARKS = re.compile(r"[*~`]+|(?<!\w)_|_(?!\w)")
_LINK = re.compile(r"\[([^\]]+)\]\([^)]+\)")
_SENTENCE = re.compile(r"(?<=[.!?।])\s+")
_RUPEES = re.compile(r"₹\s?(-?[\d,]+(?:\.\d+)?)")
_WORD = re.compile(r"[A-Za-z]+(?:'[a-z]+)?")


def opening(text: str, sentences: int = MAX_SENTENCES) -> str:
    """The part of an answer worth saying: its first paragraph of prose.

    The app shows this same part in its voice screen (``spokenSummary`` in
    nova_voice_service.dart). The two have to cut in the same place, or what is
    heard is not what is read.
    """
    for paragraph in re.split(r"\n\s*\n", _TAGS.sub("", text or "")):
        lines = [ln for ln in paragraph.split("\n") if ln.strip() and not _NOT_PROSE.match(ln)]
        if not lines:
            continue
        lead: List[str] = []
        for ln in lines:
            if _BULLET.match(ln):
                break
            lead.append(ln)
        chosen = lead or lines[:2]
        said = " ".join(
            ln if re.search(r"[.!?:,;।]$", ln) else f"{ln}."
            for ln in (_MARKS.sub("", _BULLET.sub("", c)).strip() for c in chosen)
        )
        said = re.sub(r"\s+", " ", _LINK.sub(r"\1", said)).strip()
        said = re.sub(r":$", ".", said)
        kept: List[str] = []
        for sentence in _SENTENCE.split(said):
            if len(kept) == sentences or kept and sum(map(len, kept)) + len(sentence) > MAX_CHARS:
                break
            kept.append(sentence)
        return " ".join(kept)
    return ""


def speech(text: str, hinglish: bool, sections: Optional[List[Dict[str, Any]]] = None) -> Optional[Dict[str, str]]:
    """``{text, lang}`` for the voice, or None when there is nothing to say."""
    if sections and len(sections) > 1:
        said = " ".join(filter(None, (opening(str(s.get("text") or ""), 1) for s in sections[:3])))
    else:
        said = opening(text)
    if not said:
        return None
    if not hinglish or not _is_hindi(said):
        return {"text": _english(said), "lang": "en-IN"}
    return {"text": _hindi(said), "lang": "hi-IN"}


# Hindi words that are spelled like English ones.
_ALSO_ENGLISH = {"the", "to", "me", "main", "is", "in", "do", "so", "hi", "are", "se", "par", "log", "din", "sab", "kal", "hue", "ho"}


def _is_hindi(said: str) -> bool:
    """Whether a line is Hindi at all, whoever it is for.

    An English line in the Hindi voice is the worst of both: "at the quantity"
    comes out as "at थे quantity".
    """
    return any(
        w.lower() in HINDI and w.lower() not in _ALSO_ENGLISH
        for w in _WORD.findall(said) if not w[0].isupper() or said.startswith(w)
    )


def _english(said: str) -> str:
    said = _RUPEES.sub(r"\1 rupees", said)
    said = re.sub(r"(\d)\.00\b", r"\1", said)
    said = re.sub(r"\bpcs\b", "pieces", said).replace("→", " to ").replace("%", " percent")
    # "Asha ji", said as one breath rather than two letters.
    return re.sub(r"\s+", " ", re.sub(r"\bji\b", "jee", said)).strip()


def _hindi(said: str) -> str:
    said = _RUPEES.sub(r"\1 रुपये", said)
    said = re.sub(r"(\d)\.00\b", r"\1", said).replace("→", " से ").replace("%", " परसेंट")
    said = re.sub(r"\bpcs\b", "पीस", said)

    def script(m: re.Match) -> str:
        word = m.group(0)
        # A capital inside a sentence is a name, and names keep their letters.
        start = m.start() == 0 or said[: m.start()].rstrip()[-1:] in ".!?।"
        if word[0].isupper() and not start:
            return word
        # "The Power" is a name; "kitne the" is not.
        if word.lower() == "the" and said[m.end() :].lstrip()[:1].isupper():
            return word
        return HINDI.get(word.lower(), word)

    said = _WORD.sub(script, said)
    return re.sub(r"\s+", " ", re.sub(r"(?<=[\u0900-\u097F])\.(?=\s|$)", "।", said)).strip()


def unwritten(text: str) -> List[str]:
    """Latin words left in a Hindi line that are neither names nor English."""
    out = []
    for m in _WORD.finditer(text):
        word = m.group(0)
        if word[0].isupper() or word.lower() in ENGLISH_IN_HINDI or word.lower() in HINDI:
            continue
        out.append(word)
    return out
