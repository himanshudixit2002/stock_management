"""The same question, asked the many ways people ask it.

``kirana.py`` checks that Nova can hear: accents, spellings, half sentences.
This checks that she understands: "maal kaafi neeche aa gaya", "shelves are
looking empty" and "low stock" are one question. The shop is the same one.

``PRACTICE`` is what the understanding was built and tuned on. ``LOCKED`` was
written before any of it, and is only for finding out whether it carries over to
words nobody planned for. Do not tune to it: when one fails, work out what kind
of thing it is, add new lines of that kind to ``PRACTICE``, and fix those.

``TRAPS`` look like something Nova knows and are not. A wrong answer that sounds
sure is worse than "did you mean", so these count as much as the rest.
"""

from __future__ import annotations

from typing import Any, Dict, List, Tuple

from evals.kirana import Case, add, order, says

LOW = says("Amul Milk", "Lays")
OUT = says("Fortune")
BUY = says("Fortune", "Amul Milk")
BEST = says("Amul Milk", "115")
DEAD = says("Basmati")
WORTH = says("47,013")
OWED = says("Sharma", "12,500")
SOON = says("Amul Milk")
MUCH = says("Tata Salt")
THIN = says("Amul Milk", "9.1")
RICH = says("Agarbatti", "33")
GROW = says("Fortune", "Basmati")
COSTLY = says("560")
CHEAP = says("Maggi", "14")
MANY = says("25")


def _set(rows: Dict[str, Tuple[Dict[str, Any], str]]) -> List[Case]:
    return [
        Case(group, (line.strip(),), want)
        for group, (want, lines) in rows.items()
        for line in lines.strip().splitlines()
        if line.strip()
    ]


LOCKED: List[Case] = _set({
    "low": (LOW, """
        my shelves are looking empty, which ones
        what is about to finish
        which things are nearly over
        stuff that needs refilling
        kaunsa maal thoda hi bacha hai
        kya cheez khatam hone ko hai
        anything i am short of
        kis cheez ki kami hai dukaan mein
        items with very little quantity remaining
        कौन सा सामान कम बचा है
        stock mein kya kya ghat gaya
        what do i not have enough of
    """),
    "out": (OUT, """
        what is not available in my shop right now
        which item has zero pieces
        kaunsa saman bilkul nahi hai
        which products are totally gone
        kya cheez dukaan mein nahi bachi
        nothing left of which product
        कौन सा सामान बिल्कुल खत्म है
    """),
    "buy": (BUY, """
        what goods should i bring from the wholesaler
        kya saman lana hai market se
        make me a shopping list for the shop
        which items do i have to purchase this week
        supplier ko kya kya bolna hai lane ke liye
        what should i fill up
        बाजार से क्या लाना है
        help me decide what to get for the store
    """),
    "best": (BEST, """
        what do my customers like the most
        which item is in high demand
        sabse zyada chalne wali cheez
        log kya zyada le jaate hain
        which product goes the fastest
        my number one product
        सबसे ज़्यादा क्या बिकता है
        what are people buying a lot
        hit item kaunsa hai
    """),
    "dead": (DEAD, """
        which things are just sitting there
        kaunsa maal pada pada sad raha hai
        what is nobody buying
        items gathering dust
        jo cheez koi nahi le raha
        which stock is stuck
        कौन सा माल नहीं बिक रहा
        products with no customers
        konsa saman mahino se pada hai
    """),
    "worth": (WORTH, """
        how rich is my stock
        what is the total price of everything i have
        dukaan mein kitne rupaye ka maal pada hai
        if i sold everything how much would i get
        poore maal ki keemat batao
        मेरे पूरे सामान की कीमत कितनी है
        how much money is lying in my shop as goods
        saara stock kitne paise ka hai
    """),
    "owed": (OWED, """
        whose money is pending with me
        who has not cleared their bill
        kis kis ne paise nahi lautaye
        which people have to give me money
        customers with pending dues
        mera paisa kiske paas atka hua hai
        किस ग्राहक से पैसे लेने हैं
        who should i call for payment
        udhaar kis kis ka chal raha hai
        list of people in debt to me
    """),
    "soon": (SOON, """
        which product will be over in the coming days
        what will finish this week
        kaunsa maal jaldi khatam ho jayega
        which stock is not going to last long
        agle kuch din mein kya khatam hoga
    """),
    "much": (MUCH, """
        what did i buy too much of
        kaunsa maal zaroorat se zyada hai
        which items do i have way more than i need
        kis cheez ka stock faltu bhara hua hai
    """),
    "thin": (THIN, """
        on which products do i earn very little
        kis cheez mein kam bachta hai
        which items give me the least profit
        where am i hardly making money
    """),
    "rich": (RICH, """
        which product earns me the most per piece
        kis cheez mein sabse zyada kamai hai
        where do i make the best profit
        sabse zyada fayda kisme hai
    """),
    "grow": (GROW, """
        how can i earn more from my shop
        dukaan ki kamai kaise badhaun
        business is slow, what can i do
        tips to run my shop better
        mujhe kya karna chahiye dukaan ke liye
        धंधा कैसे बढ़ाऊं
    """),
    "price_ends": (COSTLY, """
        which is my highest priced item
        sabse mehnga saman kaunsa hai
        what is the costliest thing i sell
    """),
    "price_low": (CHEAP, """
        which is my lowest priced item
        sabse sasti cheez kaunsi hai
    """),
    "count": (MANY, """
        number of different things i sell
        meri dukaan mein kitne tarah ke saman hain
        total kitne item hain
    """),
    "one_stock": (says("Colgate", "18"), """
        colgate ki kya position hai
        do i still have colgate
        colgate bacha hai kya
        how is colgate doing in stock
        colgate ke kitne piece pade hain
        colgate remaining
    """),
    "one_price": (says("Colgate", "110"), """
        what do i charge for colgate
        colgate kitne mein dete hain
        what does a colgate cost my customer
        colgate kitne ka bechun
    """),
    "one_profit": (says("Maggi", "3"), """
        how much do i earn on one maggi
        maggi mein kitna bachta hai
        what do i gain from selling maggi
        maggi pe kitna fayda hai
    """),
    "one_last": (says("Amul Milk", "5"), """
        when will milk get over
        milk kab tak chalega
        how long before the milk is gone
    """),
    "one_place": (says("Agarbatti", "Godown"), """
        in which place did i keep agarbatti
        agarbatti kidhar rakhi hai
        where can i find agarbatti
    """),
    "in_group": (says("Lays"), """
        any snacks getting over
        snacks ka kaunsa maal kam pad raha hai
        which snacks should i refill
    """),
    "add": (add("maggi", 20), """
        20 maggi pahunch gaye
        just got a delivery of 20 maggi
        maggi ke 20 packet rakh liye
        20 more maggi came in
        maggi bees piece likh lo stock mein
    """),
    "take": (add("vim", -5), """
        5 vim bar chale gaye
        customer took 5 vim bar
        gave away 5 vim bar
        vim bar 5 piece nikal gaye
    """),
    "order": (order("maggi", 50), """
        get me 50 maggi from the supplier
        maggi ke 50 packet chahiye
        ask the supplier for 50 maggi
    """),
    "paid": ({"tool": "record_payment", "has": ("5,000",)}, """
        got 5000 from sharma
        sharma se 5000 mil gaye
        sharma cleared 5000
        sharma ji de gaye 5000
    """),
    "nudge": ({"tool": "remind_customer"}, """
        tell gupta to pay
        gupta se paise maango
        gupta ko bolo paise de
    """),
    "reprice": ({"tool": "change_price", "has": ("Maggi", "15")}, """
        from now sell maggi at 15
        maggi ab 15 ka karo
        make maggi 15 rupees
    """),
    "spent": ({"tool": "add_expense", "has": ("500",)}, """
        500 rupaye petrol mein gaye
        gave 500 to the cleaner
        spent 500 on tea and snacks for staff
    """),
})

TRAPS: List[Case] = _set({
    "not_ours": ({"no_card": True, "not": ("12,500", "47,013", "Fortune Sunflower", "Basmati", "**115**")}, """
        what is the weather today
        who won the cricket match
        tell me a joke
        aaj mausam kaisa hai
        what is the capital of india
        write a poem about rain
        translate hello to french
    """),
    "not_that_way": ({"no_card": True, "not": ("Sharma Traders", "12,500")}, """
        whom do i have to pay
        mujhe kisko paise dene hain
        how much do i owe my suppliers
    """),
    "not_a_write": ({"no_card": True}, """
        how do i add stock
        did 20 maggi come in
        should i order 50 maggi
        what if i sell maggi at 15
        maggi 15 mein bechna sahi rahega kya
        how many vim bar went out yesterday
    """),
    "but_not": ({"has": ("Lays",), "not": ("Amul Milk",)}, """
        low stock but not dairy
        what is low except dairy
    """),
    "unknown_name": ({"no_card": True, "not": ("Fortune Sunflower", "47,013")}, """
        how much nutella do i have
        price of iphone
        where is the red bull kept
    """),
})


# Written after the meanings, before any threshold was chosen.
PRACTICE: List[Case] = _set({
    "low": (LOW, """
        what is going down in my stock
        kaunse item ka quantity bahut kam ho gaya
        stock jo thoda sa reh gaya
        which products need a top up
        mere paas kya kam pad gaya
        please check what is getting less
        almost empty items
        किस चीज़ का स्टॉक घट गया
        shop mein kya shortage hai
        items with hardly any pieces
    """),
    "out": (OUT, """
        what is gone from my shop
        kis item ka stock zero hai
        jo saman ab hai hi nahi
        which goods do i have none of
        finished products list
        क्या क्या ख़त्म है
    """),
    "buy": (BUY, """
        what all should i pick up from the market
        distributor aa raha hai, kya likhwaun
        kya kya bharwana hai
        give me the list of things to purchase
        what should i stock up on
        naya maal kya lu
        मुझे क्या क्या मंगाना चाहिए
    """),
    "best": (BEST, """
        which thing do customers ask for the most
        sabse tez nikalne wala item
        what is running well in my shop
        public ko kya zyada chahiye
        which one sells like crazy
        top item batao
        ज़्यादा डिमांड किसकी है
        what goes out of the shop fastest
    """),
    "dead": (DEAD, """
        what has not moved at all
        kaunsa item koi maangta hi nahi
        goods stuck in the shop
        jo maal bahut time se rakha hai
        which products did not sell even once
        what should i stop keeping because nobody wants it
        पुराना पड़ा सामान कौन सा है
        faltu pada hua stock
    """),
    "worth": (WORTH, """
        what is the money value of my goods
        mera saara maal kitne rupaye ka hoga
        how much is my shop stock costing in total
        stock ki kul rakam
        total worth of things in the store
        दुकान का सारा माल कितने का है
    """),
    "owed": (OWED, """
        who took credit and has not returned it
        kaun kaun mujhe paisa dega
        whose payment is stuck
        bakaya kiska hai
        customers who did not pay yet
        kisko phone karke paise maangne hain
        किसके पास मेरा पैसा है
        names of people with unpaid bills
    """),
    "soon": (SOON, """
        what will get over first
        next few days mein kya khatam ho sakta hai
        which stock ends soonest
        kaunsa saman zyada din nahi tikega
    """),
    "much": (MUCH, """
        what is lying extra with me
        kya zaroorat se zyada mangwa liya
        which goods are more than enough
    """),
    "thin": (THIN, """
        which items hardly give me profit
        kis item mein paisa kam banta hai
        products where i make small money
    """),
    "rich": (RICH, """
        what gives me the best earning
        kaunsa item bechne mein zyada fayda hai
        biggest profit maker
    """),
    "grow": (GROW, """
        how do i make my shop bigger
        kamai badhani hai kya karun
        sale nahi ho rahi kya karu
        what can i do to sell more
        मुनाफा बढ़ाने के लिए क्या करूं
    """),
    "price_ends": (COSTLY, """
        what is the most pricey thing here
        kaunsa item sabse zyada rate ka hai
    """),
    "price_low": (CHEAP, """
        what is the least costly thing i have
        sabse kam rate wala item
    """),
    "count": (MANY, """
        how many types of items are in my store
        kitne alag alag product hain
    """),
    "one_stock": (says("Dettol", "27"), """
        dettol abhi hai na
        what is the count of dettol
        dettol kitni padi hai
        any dettol with me
        dettol ka maal kitna hai
        tell me about dettol quantity
    """),
    "one_price": (says("Dettol", "45"), """
        dettol ka bhav kya chal raha hai
        rate of one dettol
        how much money for one dettol
        dettol kitne rupaye ki deni hai
    """),
    "one_profit": (says("Vim Bar", "5"), """
        vim bar mein kitna milta hai mujhe
        what is my earning on vim bar
        vim bar bechke kitna kamata hoon
    """),
    "one_last": (says("Curd", "103"), """
        curd kitne din tak chal jayega
        in how many days will curd finish
        when does the curd run dry
    """),
    "one_place": (says("Agarbatti", "Godown"), """
        agarbatti ka jagah batao
        which spot is agarbatti in
        agarbatti kaha padi hai
    """),
    "in_group": (says("Amul Milk"), """
        dairy ka kya kam ho gaya
        which dairy things need refill
        any dairy item about to finish
    """),
    "add": (add("kurkure", 30), """
        30 kurkure ki delivery mili
        30 kurkure have arrived
        kurkure ke 30 packet dukaan mein aaye
        we got 30 kurkure from the company
        kurkure tees piece utaar liye
    """),
    "take": (add("dettol", -4), """
        4 dettol customer le gaya
        4 dettol were sold just now
        dettol ke 4 piece bech diye maine
        someone bought 4 dettol
    """),
    "order": (order("salt", 40), """
        bring me 40 salt
        salt 40 packet bhijwa do bolo
        i want 40 salt from the distributor
        namak ke 40 packet manga lena
    """),
    "paid": ({"tool": "record_payment", "has": ("2,000",)}, """
        gupta handed me 2000
        2000 rupaye gupta se aa gaye
        gupta ne aaj 2000 lauta diye
    """),
    "nudge": ({"tool": "remind_customer"}, """
        ask verma for the money
        verma ko payment ka message kar do
        remind verma about his bill
    """),
    "reprice": ({"tool": "change_price", "has": ("Dettol", "50")}, """
        dettol is 50 from today
        dettol ka naya rate 50 rakho
        put dettol at rupees 50
    """),
    "spent": ({"tool": "add_expense", "has": ("300",)}, """
        300 rupaye auto wale ko diye
        i paid 300 for repairing the fan
        300 ka kharcha paani mein hua
    """),
    "not_ours": (TRAPS[0].want, """
        will it rain today
        who is the best cricketer
        ek chutkula sunao
        how far is the moon
        write a letter to my friend
        play some music
        kal match kitne baje hai
        what is 25 times 4
    """),
    "not_that_way": ({"no_card": True, "not": ("Sharma Traders", "12,500")}, """
        supplier ka kitna paisa dena baaki hai
        which companies should i pay
        how much money do i have to give suppliers
    """),
    "not_a_write": ({"no_card": True}, """
        how to add a product
        did 30 kurkure arrive
        is it good to buy 40 salt
        what if dettol becomes 50
        dettol 50 ka kar dun to bikega kya
        have 4 dettol been sold
        kya 30 kurkure aa gaye the
    """),
    "but_not": ({"has": ("Lays",), "not": ("Amul Milk",)}, """
        what is short leaving out dairy
        dairy chhodkar kya kam hai
    """),
    "unknown_name": ({"no_card": True, "not": ("Fortune Sunflower", "47,013")}, """
        is there any pepsi
        horlicks ka rate kya hai
        how much oreo is left
    """),
})

# Written once the code was finished and frozen, to see what it does with people
# it has never met. Spelling is as people type on a phone.
STRANGERS: List[Case] = _set({
    "low": (LOW, """
        bhai kya kya kam hone laga hai
        what stuff should i worry about running short
        kon kon si chiz thodi reh gyi h
        wats low in stok
        the racks look half empty, what is short
        kaunsa product bas do char piece bacha hai
        जो सामान कम पड़ रहा है वो दिखाओ
        anything close to finishing
    """),
    "out": (OUT, """
        which thing is sold out completely
        konsa item ek bhi nahi bacha
        customer ko mana karna pada, kya nahi hai apne paas
        what have we run out of
        दुकान में क्या नहीं बचा है
    """),
    "buy": (BUY, """
        salesman aaya hai kya kya bolun usko
        what do i need to restock this week
        kal mandi jaa raha hu kya lau
        prepare a purchase list for me
        order me kya kya dalna h
        मार्केट से क्या लेकर आऊं
    """),
    "best": (BEST, """
        which product is flying off the shelf
        log sabse zyada kya le jate hain
        wat sells most here
        sabse hit item kaun sa hai
        number one product by sales
        सबसे ज्यादा क्या बिकता है मेरी दुकान में
    """),
    "dead": (DEAD, """
        kaunsa maal dhool kha raha hai
        which products are just sitting there
        kya cheez bik hi nahi rahi
        items no one is buying these days
        paisa kis maal mein atka hua hai
    """),
    "worth": (WORTH, """
        agar sab bech du to kitna milega
        whats the price of everything in my shop put together
        sara stock mila ke kitne ka hua
        total value of goods i am holding
    """),
    "owed": (OWED, """
        kis kis ne udhar nahi chukaya
        who has not cleared their dues
        paisa kahan fasa hai market mein
        whom should i chase for money
        list of people who are late in paying
        किसने अभी तक पैसे नहीं दिए
    """),
    "soon": (SOON, """
        kaunsi cheez sabse jaldi khatam hogi
        what will finish in the coming days
        what is going to run out first
    """),
    "much": (MUCH, """
        kis cheez ka stock zarurat se zyada pada hai
        what did i buy too much of
        overloaded items
    """),
    "thin": (THIN, """
        kis maal mein na ke barabar kamai hai
        which product earns me very little
        lowest profit item
    """),
    "rich": (RICH, """
        sabse zyada kamai kis cheez se hoti hai per piece
        which item has the fattest margin
        where do i make the most profit percent
    """),
    "grow": (GROW, """
        how can i earn more from this shop
        dukaan aage kaise badhegi
        give me some advice for better sales
        dhanda manda chal raha hai koi upay batao
    """),
    "price_ends": (COSTLY, """
        mehenga wala item kaunsa hai
        what is the highest priced product
    """),
    "price_low": (CHEAP, """
        sabse sasti cheez dikhao
        what costs the least in my shop
    """),
    "count": (MANY, """
        total kitne item hai list mein
        number of products i keep
    """),
    "one_stock": (says("Kurkure", "44"), """
        kurkure kitne bache honge
        kurkre ka stock btao
        do we still have kurkure
        how many kurkure are lying with me
        कुरकुरे कितने पड़े हैं
    """),
    "one_price": (says("Red Label", "265"), """
        red label kitne ki bechta hu
        whats the rate for red label tea
        red label ka daam bta
        customer is asking price of red label
    """),
    "one_profit": (says("Colgate", "15"), """
        colgate pe kitna bachta h mujhe
        how much do i earn on each colgate
        colgate bechne se kya fayda hota hai
    """),
    "one_last": (says("Milk", "5"), """
        amul milk kab tak chalega
        how soon will i run out of milk
        doodh kitne din ka bacha hai
    """),
    "one_place": (says("Agarbatti", "Godown"), """
        agarbatti kis jagah padi hai
        where did we put the agarbatti
        agarbati kaha milegi
    """),
    "in_group": (says("Milk"), """
        dairy mein kya mangwana padega
        what is finishing in dairy
        dairy ka kaunsa item kam h
    """),
    "add": (add("dettol", 15), """
        15 dettol aaye hain abhi
        received 15 dettol today
        dettol 15 pcs stock me chadhao
        supplier dropped off 15 dettol
        पंद्रह डेटॉल आ गए
        put 15 more dettol in
    """),
    "take": (add("kurkure", -6), """
        6 kurkure bik gaye
        6 kurkure nikal do stock se
        sold 6 kurkure just now
        kurkure ke 6 packet customer le gaya
        minus 6 kurkure
    """),
    "order": (order("sugar", 30), """
        sugar 30 packet mangwa lo
        please order 30 sugar
        30 sugar ka order laga do
        we need 30 sugar from supplier
    """),
    "paid": ({"tool": "record_payment", "has": ("1,000",)}, """
        gupta ne 1000 de diye
        gupta just paid 1000
        1000 aaya gupta se
        received 1000 rupees from gupta
    """),
    "nudge": ({"tool": "remind_customer"}, """
        sharma ko yaad dila do paise ka
        send sharma a message for payment
        sharma ko payment ke liye bolo
    """),
    "reprice": ({"tool": "change_price", "has": ("Dettol", "48")}, """
        dettol ka rate 48 kar do
        change dettol to 48 rupees
        dettol ab se 48 mein bechenge
        increase dettol price to 48
    """),
    "spent": ({"tool": "add_expense", "has": ("200",)}, """
        200 rupaye bijli wale ko diye
        paid 200 for auto fare
        chai nashte mein 200 lag gaye
    """),
    "not_ours": ({"no_card": True, "not": ("12,500", "47,013", "Fortune Sunflower", "Basmati", "**115**")}, """
        who is the prime minister
        gana suna do
        what time is it in london
        aaj cricket mein kaun jeeta
        suggest a good movie
    """),
    "not_that_way": ({"no_card": True, "not": ("Sharma Traders", "12,500")}, """
        supplier ko kitna dena baki hai
        who am i supposed to pay this week
    """),
    "not_a_write": ({"no_card": True}, """
        kya 15 dettol aa gaye the
        stock kaise ghatate hain
        if i sell dettol for 48 how much profit
        kya mujhe 30 sugar mangwana chahiye
        when did we last add dettol
    """),
    "but_not": ({"has": ("Lays",), "not": ("Amul Milk",)}, """
        dairy ko chhod ke kya khatam hone wala hai
        show me what is low apart from dairy
    """),
    "unknown_name": ({"no_card": True, "not": ("Fortune Sunflower", "47,013")}, """
        sprite kitni hai
        do we sell kinder joy
        nescafe ka rate
    """),
})
