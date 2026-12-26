/// More of what people in a shop say, by topic, in one line each. "|" stands between
/// two sentences. Like `phrases.dart`: imagined, until real ones are known.
///
/// Short on purpose, and as people write on WhatsApp: "maal aaya", not "goods have
/// been received".
const Map<String, String> morePhrases = {
  // ---------------------------------------------------------------- every day
  'stockIn':
      'maal aaya|maal aa gaya|naya maal aaya hai kaise daalu|aaj maal aaya hai|'
      'naya maal aaya hai|maal kaise chadhaye|maal chadhana hai|stock kaise badhaye|'
      'stock add karna hai|stock badhana hai|naya stock daalna hai|'
      'gaadi aayi hai maal lekar|tempo aaya hai|supplier maal de gaya|'
      'company se maal aaya|distributor ka maal utra hai|peti aayi hai|'
      'das peti aayi hai kaise likhu|kal ka maal ab daalna hai|maal andar lena hai|'
      'maal ki entry kaise kare|aaya hua maal likhna hai|maal receive karna hai|'
      'supplier ka bill aaya maal ke saath|maal utar gaya ab kya karu|'
      'new goods came|goods came today|new stock came|stock has come|'
      'the supplier brought things|the van is here with goods|'
      'how do I add stock|add stock to my products|I got a delivery|'
      'a delivery came just now|enter the delivery|put new stock in|'
      'receive goods from the supplier|I bought goods, where do I write it|'
      'increase my stock|fill the stock|twenty boxes came|'
      'maal aaya to number kaise badhega|purchase entry karni hai|'
      'kharida hua maal daalna hai|purchase kaise daale|'
      'माल आया है|नया माल आया|माल कैसे चढ़ाएं|स्टॉक बढ़ाना है|गाड़ी से माल उतरा|'
      'सप्लायर माल दे गया|माल की एंट्री करनी है',
  'createInvoice':
      'bill banana hai|bill kaise banaye|bill kaise banate hain|naya bill|'
      'customer ka bill banana hai|grahak ka bill kaise banaye|bill kaatna hai|'
      'bill kat do|parchi banani hai|invoice banana hai|invoice kaise banaye|'
      'party ko bill dena hai|naam wala bill banana hai|pehla bill banana hai|'
      'GST bill kaise banaye|GST wala bill banana hai|pakka bill banana hai|'
      'whatsapp par bill bhejna hai|bill bana kar bhejna hai|bill likhna hai|'
      'mujhe ek bill banana hai|sale ka bill|maal becha uska bill banana hai|'
      'make a bill|I want to make a bill|make my first bill|how to make a bill|'
      'create a bill for a customer|new invoice|create invoice|write a bill|'
      'bill for Sharma ji|make a GST bill|tax invoice for a customer|'
      'I sold something and need a bill|send a bill on WhatsApp|'
      'bill with the customer name|I need to give a proper bill|बिल बनाना है|'
      'बिल कैसे बनाएं|ग्राहक का बिल बनाना है|जीएसटी बिल बनाना है|'
      'पक्का बिल देना है|पर्ची बनानी है|GST bill for a company|'
      'a proper bill for an office|naam daal kar bill banana hai|'
      'pakka bill chahiye|a bill for the school|नाम के साथ बिल चाहिए',
  'sellOnCredit':
      'He took goods and will pay later|Udhaar likhna hai Pappu ka|'
      'Bahi khaate mein naam chadhao|उधार सामान दिया, लिखना है|udhaar dena hai|'
      'udhaar kaise likhe|udhaar mein diya|take now pay later|'
      'give goods on credit|उधार देना है|udhaar likhna hai|udhaar becha|'
      'udhaar le gaya|udhaar maal diya|udhaar bill banana hai|'
      'abhi le gaya paisa baad mein dega|paisa kal dega|khate mein likhna hai|'
      'khate mein likh do|naam khate mein chadhana hai|mahine ke end mein dega|'
      'credit par diya|credit bill banana hai|'
      'he takes it now and pays tomorrow|sell on credit|sell on udhaar|'
      'bill with money later|he will pay next week|write it in his khata|'
      'उधार लिखना है|उधार ले गया|पैसा बाद में देगा|खाते में लिखना है',
  'fastPos':
      'counter par bheed hai|jaldi jaldi bill banana hai|jaldi bill kaise banaye|'
      'line lagi hai|customer khada hai|fatafat bill|bahut grahak khade hain|'
      'counter wala bill|scan karke bill banana hai|barcode scan karke bechna hai|'
      'bina naam ke bill|cash wala grahak hai|turant bill dena hai|'
      'customer is standing here|there is a line at the counter|'
      'bill fast at the counter|sell quickly|quick bill|quick sale|'
      'scan and sell|cash counter|checkout|till|point of sale|pos kaise chalaye|'
      'the shop is full of people|customer is in a hurry|'
      'many customers are waiting|billing counter kholna hai|'
      'जल्दी बिल बनाना है|ग्राहक खड़ा है|काउंटर पर भीड़ है|लाइन लगी है',
  'invoices':
      'purana bill dekhna hai|kal ka bill dikhao|pichle hafte ka bill chahiye|'
      'bill dhundhna hai|bill kahan milega|saare bill dikhao|bill ki list|'
      'customer purana bill maang raha hai|bill dobara print karna hai|'
      'bill dobara bhejna hai|bill cancel karna hai|bill mein galti hai|'
      'bill theek karna hai|bill edit karna hai|bane hue bill kahan hain|'
      'find an old bill|show all bills|where are my bills|see old invoices|'
      'yesterday\'s bill|the customer wants the old bill again|'
      'print the bill again|send the bill once more|cancel a bill|'
      'there is a mistake in a bill|change a bill I made|list of invoices|'
      'पुराना बिल देखना है|सारे बिल दिखाओ|बिल दोबारा प्रिंट करना है|'
      'बिल कहाँ है|kal wala bill nikalo|purana bill nikalna hai|parso ka bill|'
      'bill mein zyada paise lag gaye|the bill is too high|'
      'the amount on the bill is wrong|bill ki rakam galat hai',
  'returns':
      'grahak ne saman wapas kiya|customer maal wapas laya|maal wapas aaya hai|'
      'customer wapas karne aaya hai|saman wapas lena hai|return kaise kare|'
      'return lena hai|customer ko pasand nahi aaya|'
      'customer badalna chahta hai|size badalna hai customer ko|'
      'bech diya tha wapas aa gaya|kharab nikla grahak wapas laya|'
      'paisa wapas karna hai grahak ko|refund karna hai|customer gives it back|'
      'a customer brought it back|take a return|how to do a return|'
      'the customer does not want it any more|he wants to exchange it|'
      'give the money back to the customer|refund a customer|'
      'credit note banana hai|ग्राहक ने सामान वापस किया|माल वापस आया है|'
      'वापस लेना है|पैसा वापस करना है|it came back|the shirt came back|'
      'maal wapis aaya|saman wapis aaya|customer wapis de gaya|'
      'it does not work, he brought it back|he returned it|wapsi hui hai|'
      'वापसी हुई है',
  'giveBack':
      'Send expired strips back to the distributor|'
      'Company will take back the unsold material|'
      'Kharab maal supplier ko bhejna hai wapas|सप्लायर को माल वापस भेजना है|'
      'supplier ko maal wapas karna hai|company ko wapas bhejna hai|'
      'send goods back to the supplier|सप्लायर को माल वापस करना है|'
      'supplier ko wapas dena hai|supplier ne galat maal bheja|'
      'galat maal aaya wapas bhejna hai|expired maal company ko wapas|'
      'distributor ko wapas dena hai|company ko kharab maal dena hai|'
      'purana maal supplier le jaayega|unki gaadi mein wapas bhejna hai|'
      'party ko maal lautana hai|return to the supplier|'
      'give it back to the supplier|the company takes it back|'
      'wrong goods from the supplier|the supplier sent broken goods|'
      'return expired goods to the company|कंपनी को माल लौटाना है|'
      'एक्सपायर माल वापस भेजना है|सप्लायर ने गलत माल भेजा',
  'damage':
      'kuch toot gaya|saman toot gaya|anda toot gaya|glass toot gaya|'
      'maal kharab ho gaya|doodh phat gaya|sabzi sad gayi|chuha kha gaya|'
      'packet phata hua hai|gir ke toot gaya|bhig gaya maal|kharab maal hatana hai|'
      'tuta hua saman kahan likhu|expire ho gaya phenkna hai|maal phenkna pada|'
      'nuksaan likhna hai|toot phoot|kharab nikal gaya|chori ho gaya maal|'
      'maal gum ho gaya|something broke|a thing is broken|goods are damaged|'
      'it got spoiled|eggs broke|milk went bad|rats ate it|it fell down and broke|'
      'throw away expired goods|write off bad stock|damaged stock|'
      'something was stolen|goods are lost|the packet is torn|water got into it|'
      'कुछ टूट गया|माल खराब हो गया|सामान टूट गया|चूहा खा गया|फेंकना पड़ा|चोरी हो गया',
  'adjust':
      'ginti galat hai|ginti galat aa rahi hai|stock galat dikha raha hai|'
      'stock galat hai|number galat hai|stock theek karna hai|'
      'stock sahi karna hai|app mein 10 hai par dukaan mein 8|'
      'dukaan mein kam hai app mein zyada|shelf par kam hai|'
      'quantity theek karni hai|quantity galat hai|'
      'stock kam karna hai galti se zyada likh diya|stock update karna hai|'
      'galti se zyada daal diya|galti se do baar chadha diya|'
      'ek item ka stock badalna hai|asli ginti alag hai|the number is wrong|'
      'stock is wrong|the count is wrong|fix the stock|correct the quantity|'
      'app shows 10 but I have 8|the shelf has less|'
      'the shelf has more than the app|change the quantity of one product|'
      'I entered the wrong quantity|the stock shows minus|set the stock right|'
      'स्टॉक गलत है|गिनती गलत है|स्टॉक ठीक करना है|'
      'दुकान में कम है ऐप में ज़्यादा|मात्रा गलत है|'
      'app 10 bata raha hai par 8 hai|app zyada dikha raha hai|'
      'app galat bata raha hai|dabbe mein kam hai app mein zyada',
  'stockOut':
      'maal bahar gaya|maal nikalna hai|dukaan ke kaam mein liya|'
      'ghar ke liye liya|khud ke liye nikala|muft mein diya|free sample diya|'
      'bina bill ke diya|bina bill ke maal gaya|dukaan mein use kiya|'
      'gift mein diya|staff ne khaya|stock ghatana hai|stock kam karna hai|'
      'maal diya par bill nahi banaya|we used it in the shop|'
      'I took some home|gave it for free|free samples|goods left without a bill|'
      'take stock out|reduce the stock|take things out of stock|'
      'used it myself|given as a gift|goods went out|'
      'माल बाहर गया|घर के लिए लिया|मुफ्त में दिया|दुकान में इस्तेमाल किया|स्टॉक घटाना है',
  'aging':
      'udhaar kiska hai|kis kis ka udhaar baaki hai|kisko paisa dena hai mujhe|'
      'kis kis se paisa lena hai|khata dekhna hai|khata kholna hai|'
      'paisa lena baaki hai|udhaar ki list|lena baaki|who has to pay me|'
      'who still owes|money to collect|pending money|show the khata|'
      'who must pay me today|किसका उधार बाकी है|पैसा लेना बाकी है|'
      'खाता देखना है|How much does Mohan owe me|Khaata kitna chadh gaya unka|'
      'Kiske paas mera paisa phasa hai|kiska paisa baaki hai|'
      'kitne logon ka paisa baaki hai|customers who owe money|'
      'list of people who owe me|who has not paid yet|kitna udhaar baaki hai|'
      'total udhaar kitna hai|किसका पैसा बाकी है|बकाया कितना है|'
      'कितना उधार बाकी है|किस पर कितना बाकी है',
  'takeMoney':
      'udhaar wapas aaya|customer ne paisa diya|udhaar ka paisa aaya|'
      'paisa jama karna hai|customer ne udhaar chukaya|udhaar chuka diya|'
      'a customer paid his dues|he paid the old amount|'
      'take money from a customer|receive a payment|the customer came to pay|'
      'ग्राहक ने पैसा दिया|उधार चुकाया|purana paisa de diya|usne paisa de diya|'
      'paisa de gaya|udhaar ka paisa de diya|bakaya chuka diya|'
      'paisa wapas de diya|khate mein paisa jama karo|'
      'grahak paisa dene aaya hai|aadha paisa de gaya|'
      'payment aaya hai udhaar ka|udhaar vapas mila|khate ka paisa mila|'
      'he gave me the old money|he pays his udhaar|they paid what they owed|'
      'somebody pays me|write down that he paid|half of the money came|'
      'पुराना पैसा दे दिया|उधार वापस आया|खाते में पैसा जमा करना है|'
      'Ramesh gave two thousand rupees, note it|'
      'Grahak ne paise diye, chadhane hain|Vasooli ki entry karni hai|'
      'ग्राहक से मिले पैसे दर्ज करने हैं|usne hisaab clear kar diya|'
      'pura hisaab chukta kar diya|he settled his account|'
      'got 500 rupees from Ramesh|I got money from a customer|'
      'udhaar jama karna hai|udhaari jama karni hai',
  'askMoney':
      'baaki paisa kaise lu|vasooli karni hai|paise maangne hain|'
      'yaad dilana hai paise ke liye|collect my money|remind them to pay|'
      'वसूली करनी है|Send a polite message asking for dues|'
      'Baaki paise ka WhatsApp yaad dilao|बकाया याद दिलाने का संदेश भेजें|'
      'udhaar maangna hai|udhaar kaise maangu|'
      'paisa maangne ka message bhejna hai|sabko yaad dilana hai|'
      'takaza karna hai|paise ka reminder bhejna hai|ask for my money|'
      'send a reminder|send a payment reminder|how do I ask them to pay|'
      'message to pay|उधार मांगना है|पैसे मांगने हैं|याद दिलाना है',
  'paySupplier':
      'supplier ko paisa dena hai|supplier ko payment kiya|I paid my supplier|'
      'सप्लायर को पैसा दिया|supplier ka paisa chukana hai|'
      'company ko paisa diya|distributor ko payment karna hai|'
      'supplier ka baaki kitna hai|party ko paisa diya|'
      'maine supplier ko cheque diya|supplier ka udhaar chukana hai|'
      'pay the supplier|pay my supplier|I gave money to the supplier|'
      'what do I owe my supplier|pay the distributor|I have to pay the company|'
      'सप्लायर को पैसा देना है|कंपनी को पैसा दिया|सप्लायर का बकाया',
  'creditControl':
      'udhaar kitna de sakte hain|udhaar ki limit|limit lagani hai udhaar par|'
      'zyada udhaar nahi dena|udhaar band karna hai|isko aur udhaar mat do|'
      '5000 se zyada udhaar nahi|how much credit may he have|'
      'set a credit limit|stop giving him credit|credit limit|'
      'he may owe five thousand at most|no more udhaar for this customer|'
      'उधार की लिमिट|और उधार मत दो|उधार बंद करना है',
  'purchaseOrders':
      'maal mangwana hai|maal mangana hai|order dena hai supplier ko|'
      'supplier ko order bhejna hai|kya kya mangwana hai|khareedna hai|'
      'maal kharidna hai|kharidari ki list|list bhejni hai distributor ko|'
      'whatsapp par order bhejna hai supplier ko|company ko order dena hai|'
      'saman lana hai mandi se|kal kya lana hai|order karna hai|'
      'I need to buy goods|order from the supplier|'
      'send an order to my supplier|what should I buy|make a buying list|'
      'shopping list for the shop|reorder|order more stock|purchase order|'
      'write what to buy|call the distributor for more|I want to order goods|'
      'माल मंगवाना है|सप्लायर को ऑर्डर देना है|क्या क्या खरीदना है|'
      'खरीदारी की लिस्ट|mangane ki parchi banani hai|dobara mangana hai|'
      'मंगाने की पर्ची बनानी है',
  'lowStock':
      'kya khatam ho raha hai|kya kya khatam hone wala hai|kaunsa maal kam hai|'
      'kam bacha hai kya|stock khatam|kya nahi bacha|kaunsa saman khatam ho gaya|'
      'kya kam hai dukaan mein|khatam hone wala maal dikhao|'
      'what is running out|what runs low|what is almost finished|'
      'which things are finished|out of stock items|low stock|'
      'what is left only a little|nothing left of what|which items are few|'
      'क्या खत्म हो रहा है|कौन सा माल कम है|खत्म हुआ माल दिखाओ',
  'userManagement':
      'helper jodna hai|naya helper|staff ko jodna hai|staff add karna hai|'
      'ladke ko app dena hai|bhai ko app dikhana hai|beta bhi app chalayega|'
      'biwi ko bhi app chahiye|doosre phone par app chalana hai|'
      'do log ek saath app chalaye|naukar ko app dena hai|'
      'worker ko login dena hai|munshi ko access dena hai|'
      'kaam wale ko key deni hai|add a helper|add my staff|add a worker|'
      'give the app to my brother|my son should use it too|'
      'my wife helps in the shop|let somebody else use the app|'
      'use the app on two phones|give a key to a helper|'
      'a new boy started today|login for my staff|share the app with my helper|'
      'हेल्पर जोड़ना है|स्टाफ को ऐप देना है|नया लड़का रखा है|भाई को ऐप देना है|'
      'कर्मचारी जोड़ना है|I hired a new girl|new girl at the counter|'
      'naye naukar ko bhi jodna hai|नए नौकर को जोड़ना है|'
      'नए लड़के को ऐप में शामिल करना है',
  'takeKeyBack':
      'Remove the worker who left the job|Jo chhod gaya usko hatao|'
      'नौकरी छोड़ने वाले को हटाना है|staff ko nikalna hai|helper ko hatana hai|'
      'remove a worker|helper chala gaya|ladka kaam chhod gaya|'
      'naukar ko nikal diya|staff ka app band karna hai|'
      'uska login band karna hai|usko app se hatana hai|chaabi wapas leni hai|'
      'purane staff ko hatana hai|worker ko nikalna hai|ladke ko hatana hai|'
      'remove a helper|remove my staff|delete a helper|take the key back|'
      'my worker left|he does not work here any more|lock him out of the app|'
      'stop his login|I fired somebody|हेल्पर को हटाना है|लड़का काम छोड़ गया|'
      'स्टाफ को निकालना है|उसका लॉगिन बंद करना है|usko hata do|isko hatao|'
      'woh ladka ab nahi aata|ab woh kaam par nahi aata|'
      'remove him from the shop|he left, close his app|'
      'ladke ne kaam chhod diya|usne kaam chhod diya|helper ne kaam chhod diya|'
      'kaam chhod kar chala gaya|usne naukri chhod di|he quit the job|'
      'she left the job|उसने काम छोड़ दिया|लड़के ने काम छोड़ दिया',
  'transfer':
      'godown bhejna hai|godown se dukaan lana hai|godown se maal lana hai|'
      'doosri dukaan bhejna hai|ek jagah se doosri jagah|'
      'branch ko maal bhejna hai|dukaan se godown|maal shift karna hai|'
      'godown ka maal dukaan mein|maal idhar se udhar karna hai|'
      'send to my godown|bring it from the godown|move goods to the other shop|'
      'shift stock to the second shop|send stock to another branch|'
      'from the warehouse to the shop|transfer stock|move it to another place|'
      'गोदाम भेजना है|गोदाम से दुकान लाना है|दूसरी दुकान भेजना है|'
      'माल शिफ्ट करना है|store se dukaan mein laana|'
      'upar ke store se neeche laana|peeche wale kamre se laana hai',
  'changePrices':
      'daam badalna hai|daam badalne hain|rate badalna hai|price change karna hai|'
      'rate badh gaya|daam badh gaye|naya rate daalna hai|MRP badal gayi|'
      'rate kaise badle|sabka daam badhana hai|daam kam karna hai|sasta karna hai|'
      'change a price|change the price|new prices|the price went up|'
      'the MRP is new|raise the prices|make it cheaper|update rates|'
      'edit selling price|price badhao|the company changed the rate|'
      'दाम बदलना है|रेट बदलना है|नया रेट डालना है|दाम बढ़ गए',
  'closeDay':
      'din band karna hai|dukaan band karni hai|aaj ka kaam khatam|'
      'raat ko hisaab|galle mein kitna hona chahiye|cash milana hai|'
      'galle ka paisa ginna hai|aaj ka cash ginna hai|dukaan badhani hai|'
      'close the day|I am closing the shop|close the shop|'
      'count the cash at night|match the cash|how much should be in the drawer|'
      'day end|end the day|shut the shop|we are done for today|'
      'दिन बंद करना है|दुकान बंद करनी है|कैश मिलाना है|गल्ला गिनना है',
  'dayBook':
      'aaj ka hisaab|aaj kitna aaya kitna gaya|aaj kya kya hua paise ka|'
      'kal ka hisaab dekhna hai|roz ka hisaab|roz ki bikri|rojnamcha|'
      'paisa aaya aur gaya|aaj ki kamai|din bhar ka hisaab|'
      'what happened today|money in and out today|today\'s accounts|'
      'what did we sell yesterday|day by day|daily book|day book|'
      'each day\'s sales|the accounts of one day|'
      'आज का हिसाब|आज कितना आया कितना गया|रोज़ का हिसाब|कल का हिसाब देखना है',
  'firstProducts':
      'mera saaman jodna hai|saara saaman daalna hai|bahut saare product daalne hain|'
      'dukaan ka saaman app mein daalna hai|product kaise daale|'
      'app mein saman kaise daale|poori dukaan ka maal chadhana hai|'
      'pehli baar product daalna hai|sab product ek saath|500 item hain kaise daalu|'
      'add my products|put my shop in the app|add all my goods|'
      'I have 500 items, how do I add them|how do I put my things in|'
      'fill the app with my products|start adding products|'
      'the app is empty, what now|the easiest way to add products|'
      'सारा सामान डालना है|मेरा सामान जोड़ना है|प्रोडक्ट कैसे डालें',
  'addProduct':
      'naya product|naya product jodna hai|naya item daalna hai|ek product jodna hai|'
      'naya saaman jodna hai list mein|product add karna hai|item add karna hai|'
      'ek nayi cheez aayi hai jo pehle nahi thi|naya item banana hai|'
      'add a product|add one product|new item|new product|create a product|'
      'I want to add a new thing|this item is not in my list|'
      'start selling something new|enter a product by hand|type in a product|'
      'नया प्रोडक्ट जोड़ना है|नया आइटम डालना है|एक चीज़ जोड़नी है',
  'whereIsIt':
      'kahan rakha hai|saman kahan rakha hai|yeh cheez kahan hai|kis rack mein hai|'
      'nahi mil raha saman|kaunse khane mein hai|dhundh nahi pa raha|'
      'where is it kept|where did we keep it|which rack|which shelf is it on|'
      'I cannot find a thing in my shop|find a product in the shop|'
      'where does it lie|कहाँ रखा है|सामान कहाँ है|किस रैक में है',
  'products':
      'saare product dikhao|product ki list|mera saaman dikhao|stock dekhna hai|'
      'kitna stock hai|kitna maal hai dukaan mein|item ki list|'
      'product ka photo lagana hai|product hatana hai|product delete karna hai|'
      'product ka naam galat hai|show my products|list of items|'
      'see my stock|how much stock is there|delete a product|'
      'rename a product|change a product|put a photo on a product|'
      'सारे प्रोडक्ट दिखाओ|स्टॉक देखना है|प्रोडक्ट हटाना है',
  'customers':
      'customer jodna hai|naya customer|customer ka number|grahak ki list|'
      'customer ka phone number badalna hai|customer ka naam likhna hai|'
      'grahak ka khata banana hai|party jodni hai|customer ki details|'
      'add a customer|new customer|list of customers|save a phone number|'
      'who are my customers|customer address|change a customer\'s number|'
      'ग्राहक जोड़ना है|ग्राहक की लिस्ट|ग्राहक का नंबर',
  'salesOrders':
      'customer ke order|kis kis ka order baaki hai|kaunsa order bhejna hai|'
      'order pending hai|order ki list|kal kis ko dena hai|order kahan dekhu|'
      'orders to send|what did customers order|open orders|pending orders|'
      'which orders are left|see customer orders|orders for tomorrow|'
      'ग्राहक के ऑर्डर|कौन सा ऑर्डर बाकी है',
  'createSalesOrder':
      'order likhna hai|customer ka order lena hai|order lena hai|'
      'whatsapp par order aaya|kal ke liye order|shaadi ka order|advance order|'
      'customer ko baad mein dena hai|take an order|write an order|'
      'a customer wants it tomorrow|new order from a customer|order for later|'
      'somebody ordered by phone|ऑर्डर लिखना है|ग्राहक का ऑर्डर लेना है',
  'hold':
      'customer ke liye rakhna hai|alag rakhna hai|side mein rakh do|'
      'kal lene aayega|baad mein le jayega|token diya hai rakh do|'
      'advance diya hai customer ne|kisi ke liye bacha ke rakhna hai|'
      'keep it for a customer|keep it aside|he will come tomorrow for it|'
      'reserve it|put it away for somebody|do not sell this, it is booked|'
      'ग्राहक के लिए रखना है|अलग रखना है|कल लेने आएगा|'
      'keep this for him till Friday|shaam tak alag rakhna|'
      'woh shanivaar ko lenge|iske naam se rakh do',
  'release':
      'lene nahi aaya|wapas shelf par rakhna hai|rakha hua chhodna hai|'
      'customer ne mana kar diya|ab nahi chahiye usko|booking cancel|'
      'nobody came for it|put it back on the shelf|he does not want it now|'
      'cancel the booking|free what I kept|unreserve|'
      'लेने नहीं आया|वापस शेल्फ पर रखना है',
  'stockHolds':
      'kis kis ka saman rakha hai|alag rakha hua maal dikhao|booked saman ki list|'
      'kitna maal booked hai|what is kept aside|whose things do we keep|'
      'list of reserved goods|अलग रखा माल दिखाओ',
  'goodsCame':
      'pehle kya maal aaya tha|purani delivery|pichla maal kab aaya|'
      'aaye hue maal ka bill|maal ka daam likhna baaki hai|aaya hua maal wapas|'
      'old deliveries|see what came before|when did it come last|'
      'deliveries of this month|price of what came|the delivery was wrong|'
      'purchase history|purchase ki list|supplier se kya kya aaya tha|'
      'पहले क्या माल आया था|पुरानी डिलीवरी दिखाओ|pichli baar kis bhav aaya tha|'
      'pichli baar kitne mein diya tha|last time what did he charge|'
      'what did I pay for it last time|usne pehle kis rate mein diya tha',
  'stockTake':
      'poori dukaan ginni hai|saara stock ginna hai|stock ginna hai|'
      'stock check karna hai|saal ki ginti|mahine ki ginti|sab kuch ginna hai|'
      'maal ka milan|count everything|count the whole shop|stock check|'
      'year end counting|audit the stock|physical stock|count a shelf|'
      'पूरा स्टॉक गिनना है|सारी दुकान गिननी है|स्टॉक चेक करना है',

  // -------------------------------------------------------- money and numbers
  'profitLoss':
      'munafa kitna hua|kitna kamaya|kitna fayda hua|nafa nuksaan|'
      'is mahine kitni kamai hui|ghata ho raha hai kya|asli kamai kitni hai|'
      'kharcha nikal ke kitna bacha|how much did I earn|my profit|'
      'am I making money|profit this month|did I lose money|'
      'what is left after expenses|net profit|show profit and loss|'
      'मुनाफा कितना हुआ|कितना कमाया|नफा नुकसान|इस महीने की कमाई',
  'expenses':
      'kharcha likhna hai|kharcha daalna hai|kiraya diya|bijli ka bill bhara|'
      'chai paani ka kharcha|salary deni hai|tankhwah di|petrol ka kharcha|'
      'dukaan ka kharcha|roz ka kharcha|paise kharch hue|'
      'write an expense|add an expense|I paid the rent|I paid the electricity|'
      'wages for my staff|shop expenses|money I spent|transport cost|'
      'खर्चा लिखना है|किराया दिया|बिजली का बिल भरा|तनख्वाह दी|दुकान का खर्चा',
  'paymentsLedger':
      'kis kis ne paisa diya|kitna paisa aaya|paisa kisko diya|payment ki list|'
      'UPI se kitna aaya|sab payment dikhao|kisne kab paisa diya|all payments|'
      'payments received|money I gave to suppliers|list of payments|'
      'did the payment come|how much came by UPI|payment history|'
      'सारे पेमेंट दिखाओ|किसने पैसा दिया|how much did I give to suppliers|'
      'how much did I pay suppliers this month|is hafte supplier ko kitna diya',
  'billingReports':
      'kitne bill bane|kitne bill baaki hain|kaun se bill ka paisa nahi aaya|'
      'bill ka report|bill aur payment ka report|unpaid bills|bills not paid|'
      'how many bills this month|billing report|total of all bills|'
      'which bills are still open|बिल की रिपोर्ट|कितने बिल बाकी हैं',
  'salesBy':
      'kya kya bika|kaunsa item kitna bika|kis item ki kitni bikri|'
      'kis customer ne kitna liya|kisne kitna becha|kis time zyada bikri hoti hai|'
      'bikri ka report|item wise bikri|what sold today|sales by product|'
      'sales report|which item sold how much|sales of each helper|'
      'at what time do we sell most|item wise sales|'
      'क्या क्या बिका|बिक्री की रिपोर्ट|कौन सा आइटम कितना बिका',
  'reports':
      'report dekhna hai|saare report|report kahan hai|hisaab kitaab dekhna hai|'
      'show reports|all reports|I want to see numbers|where are the reports|'
      'रिपोर्ट देखनी है|सारी रिपोर्ट',
  'abcAnalysis':
      'sabse zyada kya bikta hai|best selling item|top 10 product|best sellers|'
      'most sold items|which product sells best|kaunsa item sabse achha chalta hai|'
      'सबसे ज़्यादा क्या बिकता है|टॉप प्रोडक्ट',
  'deadStock':
      'kya nahi bik raha|pada hua maal|kaunsa maal pada hai|'
      'mahino se nahi bika|dhool kha raha hai maal|phansa hua paisa maal mein|'
      'what does not sell|old stock lying around|slow items|dead stock|'
      'items nobody buys|stock that is stuck|'
      'क्या नहीं बिक रहा|पड़ा हुआ माल',
  'valuationTrends':
      'dukaan mein kitne ka maal hai|stock ki keemat|total stock value|'
      'kitne rupaye ka maal pada hai|stock worth|value of my stock|'
      'how much money is in my goods|what is my stock worth|'
      'दुकान में कितने का माल है|स्टॉक की कीमत',
  'taxSummary':
      'GST kitna bharna hai|GST report|GST return|CA ko dena hai|'
      'CA ne GST ka hisaab manga|kitna tax liya|GSTR 1|GSTR 3B|'
      'tax for this month|GST report for my accountant|how much GST do I pay|'
      'tax summary|जीएसटी कितना भरना है|जीएसटी रिपोर्ट|सीए को देना है',
  'stockForecast':
      'kitne din chalega|stock kab tak chalega|kab khatam hoga|'
      'agle hafte tak chalega kya|how many days will it last|'
      'when will it be finished|will it last until Sunday|'
      'how long does my stock last|कितने दिन चलेगा|कब खत्म होगा',
  'damageHistory':
      'kitna nuksaan hua|toot phoot ki report|kharab maal ki list|'
      'kya kya toota is mahine|damage report|list of broken things|'
      'how much was spoiled|loss from damage|कितना नुकसान हुआ|खराब माल की लिस्ट',
  'transactionHistory':
      'stock mein kya badla|kya aaya kya gaya|maal ka aana jaana|'
      'stock kab badla|stock entry dikhao|what came in and went out|'
      'all stock changes|stock movement|see all entries|stock register|'
      'माल का आना जाना|स्टॉक में क्या बदला',
  'stockLedger':
      'ek product ki poori history|is item ka record|yeh item kab kab aaya gaya|'
      'history of one product|all changes of this item|item ledger|'
      'track one product|एक प्रोडक्ट की हिस्ट्री',
  'priceHistory':
      'pehle kya daam tha|purana rate kya tha|rate kab badla|kisne rate badla|'
      'daam wapas purana karna hai|old price of a product|when did the price change|'
      'what was the price before|put the old price back|price history|'
      'पहले क्या दाम था|रेट कब बदला',
  'auditLog':
      'kisne kya kiya|kisne kiya yeh|staff ne kya kiya|kisne bill delete kiya|'
      'kisne stock badla|who did this|who deleted it|who changed the stock|'
      'what did my helper do|see what my staff did|who made this bill|'
      'किसने क्या किया|स्टाफ ने क्या किया',
  'activityTimeline':
      'abhi kya hua|latest kya hua|taaza kaam|recent activity|what is new|'
      'last changes|what happened just now|अभी क्या हुआ',
  'dataHealth':
      'hisaab match nahi ho raha|number nahi mil rahe|kuch gadbad hai data mein|'
      'numbers do not match|something is wrong with the numbers|check my data|'
      'is everything correct|हिसाब मैच नहीं हो रहा',
  'dashboard':
      'stock ka haal|maal ka summary|kitna maal kahan hai|overview of stock|'
      'stock dashboard|my shelves|स्टॉक का हाल',
  'budgets':
      'budget banana hai|kitna kharch kar sakte hain|mahine ka target|'
      'bikri ka target|set a target|monthly budget|sales target|'
      'how much may I spend|बजट बनाना है|बिक्री का टारगेट',
  'commissions':
      'commission kitna bana|ladke ka commission|commission dena hai|'
      'sales commission|commission for my staff|pay the salesman his share|'
      'कमीशन देना है',
  'registerSessions':
      'shift shuru karni hai|shift khatam|subah ka cash likhna hai|'
      'galle mein kitna daala|counter kholna hai|shift change|'
      'cashier badal raha hai|start my shift|end my shift|open the till|'
      'cash in the drawer in the morning|hand over the counter|'
      'शिफ्ट शुरू करनी है|शिफ्ट खत्म',
  'landedCosts':
      'bhada maal mein jodna hai|transport ka kharcha maal par baantna hai|'
      'freight jodna hai|import duty|add freight to the cost|'
      'share the transport cost over the goods|custom duty|भाड़ा जोड़ना है',
  // --------------------------------------------------------------- the goods
  'categories':
      'category banani hai|category jodni hai|category badalni hai|'
      'saman alag alag karna hai|group banana hai|add a category|new category|'
      'delete a category|sort my products into groups|kinds of products|'
      'कैटेगरी बनानी है|कैटेगरी बदलनी है',
  'expiryAlerts':
      'kya expire hone wala hai|expiry check karni hai|expire hone wala maal|'
      'kis kis ki expiry aa rahi hai|expiry date dekhna hai|'
      'what expires soon|expiring goods|which medicines expire this month|'
      'near expiry|check expiry dates|क्या एक्सपायर होने वाला है|'
      'एक्सपायरी देखनी है',
  'batchTracking':
      'expiry date daalna hai|batch number daalna hai|batch jodna hai|'
      'expiry kaise likhe|enter an expiry date|add a batch|batch number|'
      'write the expiry of a medicine|lot number|एक्सपायरी डेट डालनी है|'
      'बैच नंबर डालना है',
  'variantGenerator':
      'size aur colour|kapde ke size|joote ke number|ek shirt ke kai size|'
      'colour wise product|S M L XL|size and colour of a shirt|'
      'one product in many sizes|shoes in all sizes|variants|'
      'साइज़ और रंग|कपड़े के साइज़',
  'serials':
      'IMEI likhna hai|serial number daalna hai|warranty check karni hai|'
      'mobile ka IMEI|warranty kab tak hai|IMEI number|serial number|'
      'is it still in warranty|find a phone by its IMEI|'
      'आईएमईआई डालना है|वारंटी चेक करनी है',
  'boms':
      'khud banate hain|recipe banani hai|kachha maal se banana|'
      'packing karke bechte hain|gift pack banana hai|combo banana hai|'
      'we make it ourselves|recipe|make sweets|assemble a product|raw material|'
      'make a combo pack|खुद बनाते हैं|रेसिपी बनानी है|'
      'apne doodh se dahi banaya|hum khud banate hain, usmein kitna lagta hai|'
      'what goes into it when we make it',
  'jobWork':
      'bahar kaam karwana hai|karigar ko maal diya|silai ke liye bheja|'
      'job work|cloth sent for stitching|material given to a worker outside|'
      'बाहर काम करवाना है|कारीगर को माल दिया',
  'labelPrint':
      'label chhapna hai|sticker chhapna hai|price tag banana hai|'
      'barcode print karna hai|barcode banana hai|rate ka sticker|'
      'print labels|print barcodes|make price tags|make a barcode|'
      'stickers for my products|लेबल छापना है|स्टिकर बनाना है|बारकोड छापना है',
  'barcodeScanner':
      'barcode scan karna hai|scan karke daam dekhna hai|scan kaise kare|'
      'code scan karna hai|scanner kholna hai|scan a barcode|scan a code|'
      'check a price with the camera|what is this product|open the scanner|'
      'how to scan|बारकोड स्कैन करना है|स्कैन कैसे करें',
  'shopScan':
      'video se product daalna hai|video banake saman daalna|'
      'dukaan ka video|shelf ka video banana hai|camera se product jodna|'
      'photo se product daalna|add products with a video|film my shelves|'
      'record a video of my shop|scan my shop|add products by camera|'
      'वीडियो से सामान डालना है|दुकान का वीडियो',
  'excelImport':
      'excel se daalna hai|excel file hai mere paas|tally se lana hai|'
      'vyapar se data lana hai|purane app ka data lana hai|marg se lana hai|'
      'list upload karni hai|import from excel|upload my list|'
      'bring data from Tally|bring data from Vyapar|I have a list in Excel|'
      'move from my old app|import products|'
      'एक्सेल से डालना है|पुराने ऐप का डेटा लाना है',
  'excelExport':
      'excel mein nikalna hai|data download karna hai|list download karni hai|'
      'excel file chahiye|export to excel|download my products|'
      'download a list|take my data out|send the list as excel|'
      'एक्सेल में निकालना है|डेटा डाउनलोड करना है',
  'productTidy':
      'list theek karni hai|bina daam ke product|bina category ke product|'
      'do baar aaya hai same product|duplicate product|products without a price|'
      'clean up my list|same product twice|missing prices|merge two products|'
      'लिस्ट ठीक करनी है|डुप्लीकेट प्रोडक्ट',
  'data.bulkEdit':
      'bahut saare product ek saath badalna|ek saath edit|bulk edit|'
      'change many products at once|edit all together|'
      'कई प्रोडक्ट एक साथ बदलने हैं',
  // ------------------------------------------------------- selling and people
  'quotations':
      'quotation banana hai|quotation bhejna hai|estimate dena hai|'
      'customer rate pooch raha hai|pehle rate bhejna hai|kachha bill|'
      'make a quotation|send an estimate|quote for a customer|proforma|'
      'he wants to know the price first|कोटेशन बनाना है|एस्टीमेट देना है',
  'shipments':
      'parcel bhejna hai|courier karna hai|delivery deni hai|'
      'ghar par bhejna hai saman|packing karni hai|home delivery|'
      'send a parcel|pack an order|deliver to the customer|courier|'
      'delivery challan|पार्सल भेजना है|होम डिलीवरी|पैकिंग करनी है',
  'transferOrders':
      'raaste mein kya hai|bheja hua maal pahuncha kya|parcel aaya godown se|'
      'what is on the way|did the parcel arrive|open the parcel from the godown|'
      'रास्ते में क्या है',
  'requisitions':
      'staff ne maal manga hai|helper ko kuch chahiye|maang aayi hai|'
      'my staff asks for goods|approve a request|stock request|'
      'स्टाफ ने माल मांगा है|my helper wants to ask for goods|'
      'my helper asks me to buy something|helper ne kya maanga hai|'
      'helper ki maang dekhni hai',
  'recurringInvoices':
      'har mahine same bill|mahine ka bill apne aap|dabba service ka bill|'
      'doodh ka mahine ka bill|monthly bill for a customer|repeat a bill|'
      'the same bill every month|subscription|हर महीने का बिल|महीने वाला बिल',
  'priceLists':
      'thok ka rate alag hai|wholesale rate|khaas customer ka rate|'
      'purane grahak ko sasta dena hai|alag alag rate|special price for a customer|'
      'wholesale price|different price for a dealer|discount for one customer|'
      'थोक का रेट|खास ग्राहक का रेट',
  'serviceJobs':
      'repair ke liye aaya hai|mobile repair|fridge theek karna hai|'
      'servicing karni hai|repairing ka kaam|customer ka phone repair karna hai|'
      'repair a phone|a customer brought a thing to repair|service job|'
      'is the repair ready|रिपेयर के लिए आया है|मरम्मत करनी है',
  'team.vendors':
      'supplier jodna hai|naya supplier|distributor ka number|supplier ki list|'
      'supplier ka phone number|vendor jodna hai|add a supplier|new supplier|'
      'list of suppliers|supplier phone number|change a supplier|'
      'सप्लायर जोड़ना है|सप्लायर की लिस्ट',
  'vendorScorecard':
      'kaunsa supplier achha hai|kaun time par maal deta hai|'
      'which supplier is best|supplier comes late|compare suppliers|'
      'कौन सा सप्लायर अच्छा है',
  'roles':
      'kaun kya dekh sakta hai|staff ko munafa nahi dikhana|'
      'staff ko buying price nahi dikhana|helper ko kam dikhana hai|'
      'staff se chhupana hai|permission badalni hai|what may my helper see|'
      'hide profit from my staff|hide the buying price from the helper|'
      'permissions|what each person may do|change what a helper can do|'
      'स्टाफ को मुनाफा नहीं दिखाना|कौन क्या देख सकता है',
  // ---------------------------------------------------------------- settings
  'settings':
      'setting kahan hai|settings kholo|setting badalni hai|open settings|'
      'where are the settings|change a setting|सेटिंग कहाँ है',
  'billingSettings':
      'bill ki setting|GST ki setting|bill kaisa dikhe|bill ka design|'
      'bill settings|settings for bills|how my bill looks|'
      'change the look of the bill|बिल की सेटिंग|जीएसटी की सेटिंग',
  'billing.businessProfile':
      'bill par naam nahi aa raha|dukaan ka naam badalna hai|'
      'dukaan ka naam bill par|my shop name on bills|my shop name on the bill|'
      'change my shop name|name of my business|बिल पर नाम नहीं आ रहा|'
      'दुकान का नाम बदलना है|Dukaan ka naam aur logo sudharo',
  'billAddress':
      'shop address on the invoice|bill par pata galat hai|'
      'bill par address daalna hai|dukaan ka pata badal gaya|'
      'address on the bill|बिल पर पता डालना है|'
      'Shop address is wrong on the printout|'
      'Bill pe dukaan ka pata badalna hai|बिल पर दुकान का पता बदलें|'
      'bill par pata chahiye|dukaan ka address badalna hai|'
      'dukaan ka pata likhna hai|pata badalna hai|address galat hai|'
      'dukaan doosri jagah aa gayi|change my address|'
      'change the address of my shop|my shop moved|new address on the bill|'
      'दुकान का पता बदलना है|पता गलत है|my shop is at another place now|'
      'we have moved to a new place|the shop is in another street now|'
      'dukaan nayi jagah par hai',
  'billPhone':
      'bill par phone number|phone number on the bill|bill par mobile number|'
      'dukaan ka phone number badalna hai|dukaan ka number badal gaya|'
      'change the phone number on my bills|my number is wrong on the bill|'
      'mobile number on the bill|phone number of my shop|बिल पर फोन नंबर|'
      'दुकान का नंबर बदलना है|बिल पर मोबाइल नंबर|mobile no on the bill|'
      'print my mobile number on the bill|parchi par mobile number|'
      'bill par mera mobile number galat hai',
  'billing.taxId':
      'GST number kahan daale|GSTIN daalna hai|mera GST number|'
      'GST number on my bill|where do I put my GST number|add GSTIN|'
      'मेरा जीएसटी नंबर|जीएसटी नंबर कहाँ डालें|Put my GST number on the slip|'
      'GST number daalna hai bill mein',
  'billing.taxRate':
      'GST percent|GST rate badalna hai|GST lagana hai bill par|GST hatana hai|'
      'bina GST ka bill|GST off karna hai|GST on karna hai|charge GST|'
      'turn GST on|turn GST off|I do not charge GST|bill without tax|'
      'prices with tax inside|change the tax rate|जीएसटी लगाना है|'
      'जीएसटी हटाना है|बिना जीएसटी का बिल|kitna percent GST lagta hai|'
      'GST kitne percent|जीएसटी कितने प्रतिशत',
  'billing.currency':
      'rupaye ka nishaan|currency badalni hai|currency symbol|'
      'show dollars|change rupee sign|रुपये का निशान',
  'billing.invoiceNumbering':
      'bill number badalna hai|bill number 1 se shuru|naya saal naya bill number|'
      'invoice number|bill series|start numbers again|'
      'next bill number|बिल नंबर बदलना है',
  'billing.terms':
      'bill ke neeche likhna hai|bika hua maal wapas nahi hoga likhna hai|'
      'thank you likhna hai bill par|terms and conditions|note on the bill|'
      'words at the end of the bill|goods once sold will not be taken back|'
      'बिल के नीचे लिखना है',
  'billing.upi':
      'QR code lagana hai|UPI kaise jode|bill par QR|PhonePe ka QR|'
      'online paisa lena hai|Paytm ka number|put a QR on the bill|add my UPI|'
      'QR code for payment|take money by UPI|क्यूआर कोड लगाना है|'
      'यूपीआई जोड़ना है|Show payment QR at bottom of receipt|'
      'Parchi pe UPI QR lagana hai',
  'catalog.companies':
      'company ka naam jodna hai|brand jodna hai|brand hatana hai|new brand|'
      'add a company|list of brands|कंपनी जोड़नी है|ब्रांड जोड़ना है',
  'catalog.subCategories':
      'size banana hai|type jodna hai|naya size jodna hai list mein|'
      'add a type|kinds of size|साइज़ जोड़ना है',
  'catalog.locations':
      'godown jodna hai|godown banana hai|jagah jodni hai|rack banana hai|'
      'doosra godown hai mera|add a godown|add a place|new location|'
      'I have a second store room|name of a place|गोदाम जोड़ना है|जगह जोड़नी है',
  'catalog.units':
      'kilo jodna hai|unit badalna hai|litre mein bechna hai|meter mein|'
      'dozen|add a unit|sell in metres|sell by weight|kg and gram|new unit|'
      'किलो में बेचना है|यूनिट जोड़नी है',
  'catalog.unitConversions':
      'peti aur piece|box mein kitne piece|1 peti 24 piece|khula bechna hai|'
      'peti mein kharid ke piece mein bechna|loose bechna hai|'
      'how many pieces in a box|sell single pieces from a box|'
      'one carton is 12 pieces|buy boxes and sell pieces|'
      'पेटी में कितने पीस|खुला बेचना है',
  'catalog.lowStock':
      'kitna bache to alert|low stock limit|kam hone ka number|'
      'warn me earlier|when to warn me|alert at 10 pieces|minimum stock|'
      'कितना बचे तो बताना है',
  'appearance.theme':
      'dark mode|screen kaali karni hai|raat ko aankh dukhti hai|light mode|'
      'black screen|white screen|the screen is too bright|डार्क मोड|'
      'स्क्रीन काली करनी है|Screen hurts eyes at night, make it black|'
      'Kaala wala mode chalu karna hai|रात वाला काला रंग लगाओ|'
      'andhera wala rang|kaala rang chahiye|ऐप काला करना है',
  'appearance.textSize':
      'likhai chhoti hai|bada likha hua chahiye|font bada karna hai|'
      'padhne mein dikkat|chashma lagana padta hai|bigger letters|'
      'I cannot read it, it is too small|large text|font size|make it bigger|'
      'अक्षर छोटे हैं|फॉन्ट बड़ा करना है|पढ़ने में दिक्कत|'
      'Text looks tiny, make letters bigger|Akshar chhote hain, bade karo|'
      'अक्षर बड़े करने हैं',
  'appearance.hideAmounts':
      'bikri chhupani hai|kamai chhupani hai|customer ko amount na dikhe|'
      'paisa chhupana hai screen se|hide my sales|hide amounts|'
      'others can see my earnings|do not show the total|बिक्री छुपानी है|'
      'kamai kisi ko na dikhe|do not show my sales to others|'
      'screen par paisa na dikhe',
  'appearance.quickActions':
      'home badalna hai|home par button jodna hai|home par kya dikhe|'
      'shortcut lagana hai|change my home|put a button on Home|'
      'move things on Home|shortcuts|होम बदलना है',
  'notifications':
      'alert dekhne hain|notification dikhao|ghanti mein kya hai|'
      'show my alerts|what is the bell|messages from the app|अलर्ट दिखाओ',
  'notifications.tray':
      'notification nahi aa raha|phone par alert nahi aata|'
      'alerts on my phone|no notifications come|notification chalu karna hai|'
      'नोटिफिकेशन नहीं आ रहा',
  'notifications.evening':
      'shaam ko yaad dilao|roz raat ko message bhejo|din band karna bhool jata '
      'hoon|remind me to close the day|message every evening|'
      'tell me when it is time to close|शाम को याद दिलाओ',
  'notifications.types':
      'alert band karna hai|bahut alert aate hain|kaunse alert chahiye|'
      'too many alerts|stop the alerts|choose alerts|अलर्ट बंद करना है',
  'notifications.expiryWindow':
      'expiry se kitne din pehle batana|30 din pehle batao|'
      'warn me 30 days before expiry|expiry reminder earlier|'
      'एक्सपायरी से पहले बताना',
  'features.pricing':
      'daam nahi dikh rahe|price dikhana hai|price chhupana hai app mein|'
      'show prices in the app|prices are not shown|दाम नहीं दिख रहे',
  'features.vendors':
      'supplier wala option chalu karna hai|supplier ka page nahi hai|'
      'turn on suppliers|use suppliers in the app|सप्लायर वाला ऑप्शन चालू करना है',
  'features.barcode':
      'barcode chalu karna hai|scanner ka option nahi hai|turn on barcodes|'
      'use barcodes in my shop|I have a barcode scanner|बारकोड चालू करना है',
  'features.billing':
      'billing chalu karni hai|bill ka option nahi dikh raha|turn on billing|'
      'I cannot make bills|billing is off|बिलिंग चालू करनी है',
  'features.modules':
      'page band karna hai|yeh page nahi chahiye|ek page chhupana hai|'
      'hide a page|turn off a feature|I do not need this page|'
      'turn on a feature|कोई पेज छुपाना है',
  'features.setup':
      'app set karna hai|app apni dukaan jaisa banana hai|setup karna hai|'
      'kirana ki dukaan hai meri|medical store hai mera|kapde ki dukaan hai|'
      'main naya hoon|kahan se shuru karu|app kaise shuru kare|'
      'fit the app to my shop|set up my shop|I have a grocery shop|'
      'I am new here|how do I start|where do I begin|start from the beginning|'
      'ऐप सेट करना है|मैं नया हूँ|कहाँ से शुरू करूं|मेरी किराना की दुकान है',
  'everything':
      'app mein aur kya hai|aur kya kya kar sakta hai app|chalu karne ki list|'
      'what else can the app do|turn things on and off|ऐप में और क्या है',
  'allFeatures':
      'saare page dikhao|sab option dikhao|poora menu|show all pages|'
      'all options|full menu|I want to see everything|सारे पेज दिखाओ',
  'home':
      'home par jana hai|wapas home|go to home|'
      'main page|होम पर जाना है',
  'search':
      'kuch dhundhna hai|search karna hai|search kahan hai|find something|'
      'search the app|look for a name|कुछ ढूंढना है',
  'answer.searchWords':
      'what can I write in the search|search words|search mein kya likhu|'
      'search mein kya likh sakte hain|'
      'find only one kind of goods in the search|'
      'search mein sirf khatam maal kaise dekhu|stock low search|'
      'सर्च में क्या लिखूं',
  'data.companySwitcher':
      'doosri dukaan kholni hai|meri do dukaan hain|dukaan badalni hai|'
      'nayi dukaan banani hai app mein|open my other shop|I have two shops|'
      'switch shop|add another shop|दूसरी दुकान खोलनी है|मेरी दो दुकानें हैं',
  // ----------------------------------------------------- the account and help
  'account.profile':
      'apna naam badalna hai|mera phone number badalna hai|profile|'
      'change my phone number|my name is wrong|मेरा फोन नंबर बदलना है',
  'account.email':
      'email badalna hai|kis email se login hai|which email is mine|'
      'my email address|ईमेल बदलना है',
  'account.password':
      'password badlo|naya password|password change|new password|'
      'reset my password|पासवर्ड भूल गया',
  'account.delete':
      'account delete karna hai|app chhodna hai|account band karo|'
      'delete my account|remove my account|अकाउंट डिलीट करना है',
  'plan.features':
      'mera plan kya hai|kitna paisa lagega app ka|app ka price|plan badalna hai|'
      'free hai kya app|upgrade karna hai|what is my plan|is the app free|'
      'how much does the app cost|upgrade|yeh lock kyun hai|why is it locked|'
      'मेरा प्लान क्या है|ऐप कितने का है',
  'help.guides':
      'madad chahiye|help chahiye|samajh nahi aa raha|I need help|help me|'
      'I do not understand|help page|मदद चाहिए|समझ नहीं आ रहा',
  'help.support':
      'aapse baat karni hai|customer care|complaint karni hai|'
      'app mein problem hai|phone number do company ka|talk to a person|'
      'call me|write to you|report a problem|the app does not work|'
      'I have a complaint|आपसे बात करनी है|शिकायत करनी है',
  'help.about':
      'app ka version|kaunsa version hai|kisne banaya app|app version|'
      'who made this app|ऐप का वर्ज़न',
  'help.privacy':
      'data safe hai kya|mera data kaun dekhta hai|privacy|'
      'do you sell my data|डेटा सुरक्षित है क्या',
  'help.terms': 'terms|rules of the app|app ke niyam|नियम और शर्तें',
  'help.dataDeletion':
      'mera data hatao|sara data delete karna hai|delete all my data|'
      'remove my data|मेरा डेटा हटाओ',
  // ------------------------------------------------- what words can answer
  'answer.undo':
      'galti se ho gaya|galti se delete ho gaya|wapas kaise kare|'
      'undo kaise kare|galti se bill ban gaya|I deleted it by mistake|undo|'
      'take it back|I pressed the wrong button|can I undo that|गलती से हो गया|'
      'वापस कैसे करें|I entered it wrong, can I take it back|'
      'can it be reversed|galat daal diya, wapas karna hai|'
      'galat likh diya, kaise hatau',
  'answer.menu':
      'option nahi mil raha|yeh button mere paas nahi hai|page nahi dikh raha|'
      'I do not see this page|the button is not there|'
      'my helper cannot see it|ऑप्शन नहीं मिल रहा',
  'answer.names':
      'stock in kahan gaya|naam badal gaye|purana option kahan hai|'
      'app badal gaya hai|the app looks different|where is stock in|'
      'names have changed|ऐप बदल गया है',
  'answer.scan':
      'scan karne se kya hoga|scan ka matlab|what does scan do|'
      'barcode kis kaam ka hai|स्कैन से क्या होता है',
  'answer.offline':
      'internet nahi hai|bina internet ke chalega|net band hai|'
      'network nahi aa raha|no internet|without internet|I am offline|'
      'the net is slow|इंटरनेट बंद है|बिना इंटरनेट के चलेगा',
  'answer.printer':
      'printer connect nahi ho raha|print nahi ho raha|bill print nahi hua|'
      'printer kaise jode|bluetooth printer|the printer does not work|'
      'nothing prints|connect a printer|how to print|thermal printer|'
      'प्रिंट नहीं हो रहा|प्रिंटर कैसे जोड़ें',
  'answer.saved':
      'bill save hua kya|app band ho gaya tha|entry save hui ya nahi|'
      'was it saved|is my bill saved|the app closed while I was working|'
      'सेव हुआ क्या|phone band ho gaya, bill gaya kya|did the bill go through|'
      'light chali gayi, bill save hua kya|power went off, is my bill saved',
  'answer.backup':
      'naya phone liya hai|phone badal raha hoon|phone toot gaya data ka kya|'
      'data kahan save hota hai|backup lena hai|new phone|change my phone|'
      'where is my data kept|backup|phone chori ho gaya|'
      'नया फोन लिया है|बैकअप लेना है',
  'answer.nova':
      'nova kaun hai|nova se kya pooch sakte hain|haathi kya karta hai|'
      'who is Nova|what does the elephant do|नोवा कौन है',
  'answer.language':
      'hindi mein chahiye|hindi mein karo|bhasha badalni hai|change language|'
      'language badalni hai|I do not know English|speak Hindi please|'
      'हिंदी में चाहिए|भाषा बदलनी है',
  'answer.hello':
      'hello|hi|hey|helo|hello chiku|hi chiku|hey chiku|namaste|namaste chiku|'
      'namaskar|ram ram|salaam|sat sri akal|good morning|good afternoon|'
      'good evening|suprabhat|chiku|sun|suno|suniye|are you there|'
      'हेलो|नमस्ते|नमस्कार|राम राम|चीकू|सुनो',
  'answer.fine':
      'how are you|how are you chiku|kaise ho|kaise ho chiku|kaise ho aap|'
      'aap kaise ho|tum kaise ho|kya haal hai|kya haal chaal|sab theek|'
      'kya kar rahe ho|what are you doing|khana khaya|kya khate ho|'
      'what do you eat|कैसे हो|आप कैसे हो|क्या हाल है|क्या कर रहे हो|खाना खाया',
  'answer.thanks':
      'thank you|thank you chiku|thanks|thanks chiku|thank you so much|ty|'
      'dhanyawad|dhanyavaad|shukriya|bahut shukriya|bahut achha|very good|'
      'good job|well done|shabash|wah|waah|mast|badhiya|you are cute|so cute|'
      'cute|bahut pyare ho|kitne pyare ho|i love you|love you|'
      'धन्यवाद|शुक्रिया|बहुत अच्छा|शाबाश|वाह',
  'answer.you':
      'chiku kaun hai|tum kya kar sakte ho|tera naam kya hai|who is Chiku|'
      'are you a squirrel|what can you help with|चीकू कौन है',
};
