/// What Chiku says about each page and each setting, by its id.
///
/// The first is English, and stands here only where the line in `FeatureMap` or
/// `SettingsCatalog` is too long to be said, or is no whole thought. The second is
/// Hinglish, as people write it on WhatsApp.
///
/// Easy words, and at most twelve of them.
const Map<String, (String?, String)> aboutPages = {
  // ------------------------------------------------------------------ daily work
  'stockIn': (null, 'Supplier jo laya, ek cheez ya poori gaadi.'),
  'goodsCame': (null, 'Pehle jo maal aaya, uske daam aur kya galat tha.'),
  'stockOut': (null, 'Bina bill bika, dukaan mein laga, ya wapas diya.'),
  'transfer': (null, 'Godown se dukaan, ya doosri dukaan.'),
  'damage': (null, 'Jo toot gaya, kharab hua ya kho gaya.'),
  'adjust': (null, 'Shelf par ginti app se kam ya zyada hai.'),
  'hold': (null, 'Unke naam se alag rakhiye, jab tak wo aayein.'),
  'release': (null, 'Koi lene nahi aaya? Wapas shelf par.'),
  'fastPos': (null, 'Grahak khada hai, aur bill ban jaata hai.'),
  // -------------------------------------------------------- orders and customers
  'purchaseOrders': (
    'A list to buy for each supplier. Send it with one tap.',
    'Har supplier ki kharid list. Ek tap mein bhejiye.',
  ),
  'salesOrders': (null, 'Grahak ne kya maanga, aur kya bhejna baaki hai.'),
  'returns': (null, 'Grahak jo wapas laye, aur jo supplier ko wapas jaye.'),
  'customers': (null, 'Kaun aapse khareedta hai, aur kitna baaki hai.'),
  // --------------------------------------------------------------------- billing
  'invoices': (null, 'Naya bill banaiye, ya koi purana dhoondhiye.'),
  'billingReports': (null, 'Kitna bill bana, kitna mila, kitna aana hai.'),
  // ----------------------------------------------------------------------- stock
  'shopScan': (null, 'Apni shelf ka video banaiye aur daam boliye.'),
  'barcodeScanner': (null, 'Camera code par rakhiye, product dikh jaata hai.'),
  'batchTracking': (null, 'Kaunsa batch kab expire hoga.'),
  'stockForecast': (
    'When each thing will be finished.',
    'Kaunsi cheez kab khatam hogi.',
  ),
  'stockTake': (
    'Count the shelf and put the numbers right.',
    'Shelf giniye aur ginti theek kijiye.',
  ),
  'stockHolds': (null, 'Kiska maal alag rakha hai, aur kab tak.'),
  'lowStock': (null, 'Kya khatam hone wala hai.'),
  'categories': (null, 'Kism, company aur jagah, aur un par kya rakha hai.'),
  'whereIsIt': (null, 'Product kahan aur kis rack mein rakha hai.'),
  'expiryAlerts': (null, 'Jo jaldi expire hone wala hai.'),
  'changePrices': (
    'New prices for one company, one kind, or all.',
    'Ek company, ek kism ya sabke naye daam.',
  ),
  'productTidy': (null, 'Jinka daam ya kism nahi likhi, ek ek karke.'),
  'dashboard': (null, 'Kitna maal hai, kya bikta hai, kya kam hai.'),
  // --------------------------------------------------------------------- reports
  'transactionHistory': (null, 'Jo bhi aaya, gaya ya theek kiya gaya.'),
  'damageHistory': (null, 'Kya kharab hua, aur kitna nuksaan hua.'),
  'salesBy': (
    'What sold: by item, customer, helper and hour.',
    'Kya bika: item, grahak, helper aur ghante se.',
  ),
  'profitLoss': (null, 'Maal, nuksaan aur kharche ke baad kitna bacha.'),
  'abcAnalysis': (null, 'Wo thode products jo sabse zyada paisa laate hain.'),
  'valuationTrends': (null, 'Dukaan ke maal ki kul keemat.'),
  'aging': (
    'Who has to pay you, and whom to ask today.',
    'Kisko paisa dena hai, aur aaj kisse maangna hai.',
  ),
  'creditControl': (null, 'Kaun kitna udhaar le sakta hai, aur kaun nahi.'),
  'paymentsLedger': (null, 'Jo bhi paisa aaya aur gaya.'),
  'stockLedger': (null, 'Ek product mein kya badla, aur kitna bacha.'),
  'auditLog': (null, 'Kisne kya badla, aur kab.'),
  'activityTimeline': (null, 'Abhi abhi kya aaya, gaya ya badla.'),
  'priceHistory': (null, 'Naye daam, kisne badle, aur wapas kaise karein.'),
  'dataHealth': (null, 'Jahan stock aur bill ki ginti nahi milti.'),
  'taxSummary': (null, 'Kitna tax liya aur diya, rate ke hisaab se.'),
  'deadStock': (
    'What does not sell, and how much money is stuck.',
    'Jo nahi bikta, aur usmein kitna paisa phansa hai.',
  ),
  'dayBook': (
    'What each day sold, and the money in and out.',
    'Har din ki bikri, aur paisa aaya aur gaya.',
  ),
  'vendorScorecard': (
    null,
    'Kaunsa supplier time par, poora aur sahi daam deta.',
  ),
  'commissions': (null, 'Kis salesman ne bill se kitna kamaya.'),
  'budgets': (null, 'Socha kya tha, aur hua kya.'),
  // --------------------------------------------------------------- lists and tools
  'excelImport': (null, 'Excel, Tally, Vyapar, WhatsApp ya copy se list laao.'),
  'excelExport': (null, 'Products, grahak ya bill, Excel file mein.'),
  'userManagement': (null, 'Yahan kaun kaam karta hai, aur kya kar sakta hai.'),
  'roles': (null, 'Kaunsa kaam wala kya khol sakta hai.'),
  'boms': (
    'Make finished goods from parts.',
    'Kachche maal se taiyaar maal banaiye.',
  ),
  'serials': (null, 'Har piece ka number, warranty aur wapsi ke liye.'),
  'transferOrders': (null, 'Raaste mein jo parcel hai. Kholiye aur giniye.'),
  'labelPrint': (null, 'Maal par lagane ke barcode aur daam.'),
  'requisitions': (null, 'Helper maangta hai, aap haan boliye, phir aata hai.'),
  'landedCosts': (null, 'Bhada aur duty maal ke daam mein baantiye.'),
  'recurringInvoices': (
    'The same bill every month, without typing it again.',
    'Har mahine wahi bill, dobara likhe bina.',
  ),
  'priceLists': (null, 'Kuch grahakon ke liye alag daam aur chhoot.'),
  'quotations': (
    'Send your prices first. A yes becomes an order.',
    'Pehle daam bhejiye. Haan bole to order ban jaata hai.',
  ),
  'shipments': (null, 'Maal chuniye, pack kijiye, bhej dijiye.'),
  'serviceJobs': (null, 'Repair ka saaman lijiye, part lagaiye, wapas dijiye.'),
  'expenses': (null, 'Kiraya, tankhwah aur dukaan ka baaki kharcha.'),
  'registerSessions': (
    'Count the cash when a shift starts and ends.',
    'Shift shuru aur khatam par galla giniye.',
  ),
  'closeDay': (null, 'Galla giniye aur shutter band kijiye.'),
  'jobWork': (null, 'Kachcha maal bahar bhejiye, taiyaar maal wapas lijiye.'),
  'variantGenerator': (null, 'Bahut size aur rang ek saath jodiye.'),
  // ---------------------------------------------------- pages without a line there
  'products': (
    'Everything you sell, and how much is left.',
    'Jo bhi aap bechte hain, aur kitna bacha hai.',
  ),
  'firstProducts': (
    'By video, by photo, from your list, or typed in.',
    'Video se, photo se, apni list se, ya likh kar.',
  ),
  'addProduct': (
    'One new thing for your shop.',
    'Dukaan ke liye ek nayi cheez.',
  ),
  'createInvoice': (
    'A new bill, with name and GST.',
    'Naya bill, naam aur GST ke saath.',
  ),
  'createSalesOrder': (
    'Write down what a customer wants later.',
    'Grahak ko baad mein kya chahiye, likh lijiye.',
  ),
  'billingSettings': (
    'Your shop name, GST and UPI on every bill.',
    'Har bill par dukaan ka naam, GST aur UPI.',
  ),
  'notifications': (
    'What needs your eye: low stock, expiry, late bills.',
    'Kis par nazar chahiye: kam maal, expiry, late bill.',
  ),
  'search': (
    'Finds products, customers and pages.',
    'Product, grahak aur page dhoondhta hai.',
  ),
  'allFeatures': (
    'All pages of the app, in one place.',
    'App ke saare page, ek jagah.',
  ),
  'settings': (
    'How the app looks and works for you.',
    'App kaise dikhe aur chale, yahan chuniye.',
  ),
  'home': ('Your day at a glance.', 'Aapka din, ek nazar mein.'),
  'reports': (
    'Sales, money and stock, in numbers.',
    'Bikri, paisa aur maal, ginti mein.',
  ),
  'everything': (
    'Turn on what your shop needs, and hide the rest.',
    'Jo chahiye use chalu kijiye, baaki chhupaiye.',
  ),
  // ------------------------------------------- jobs that share a page with another
  'takeMoney': (
    'A customer pays what they owe. Write it down.',
    'Grahak udhaar chukata hai. Likh lijiye.',
  ),
  'askMoney': (
    'A message to everybody who has to pay, one by one.',
    'Jinka paisa baaki hai, sabko ek ek message.',
  ),
  'paySupplier': (
    'You paid a supplier. Write it down.',
    'Aapne supplier ko paisa diya. Likh lijiye.',
  ),
  'sellOnCredit': (
    'They take it today and pay later.',
    'Maal aaj, paisa baad mein.',
  ),
  'giveBack': (
    'Broken, old or wrong goods go back to who brought them.',
    'Toota, purana ya galat maal, jo laaya use wapas.',
  ),
  'takeKeyBack': (
    'Somebody left? Their app closes at once.',
    'Koi chala gaya? Unka app turant band.',
  ),
  'billAddress': (
    'Where your shop is, on top of every bill.',
    'Dukaan kahan hai, har bill ke upar.',
  ),
  'billPhone': (
    'Your number, on top of every bill.',
    'Aapka number, har bill ke upar.',
  ),
  // -------------------------------------------------------------------- settings
  'account.profile': (null, 'Aapka naam aur phone number.'),
  'account.email': (
    'The address you sign in with. It stays the same.',
    'Jis email se aap login karte hain. Yeh nahi badalta.',
  ),
  'account.password': (null, 'Is account ka password badliye.'),
  'account.delete': (
    'Deletes your account and all its data for ever.',
    'Account aur saara data hamesha ke liye mitata hai.',
  ),
  'appearance.theme': (
    'Light or dark, or as your phone is.',
    'Halka ya gehra rang, ya phone jaisa.',
  ),
  'appearance.textSize': (null, 'Akshar bade kijiye, padhna aasaan.'),
  'appearance.hideAmounts': (null, 'Bikri aur munafa screen par mat dikhaiye.'),
  'appearance.quickActions': (null, 'Home par kya dikhe, aap chuniye.'),
  'notifications.tray': (
    'Alerts also show at the top of your phone.',
    'Alert phone ke upar bhi dikhte hain.',
  ),
  'notifications.evening': (
    'One message when the shop closes, so that nobody forgets to count.',
    'Dukaan band hone par ek message, taaki ginti yaad rahe.',
  ),
  'notifications.types': (
    'Choose which alerts you want.',
    'Kaunse alert chahiye, chuniye.',
  ),
  'notifications.expiryWindow': (
    'How many days before expiry the app tells you.',
    'Expiry se kitne din pehle app bataye.',
  ),
  'features.pricing': (null, 'Kharid aur bikri ke daam poore app mein.'),
  'features.vendors': (null, 'Supplier, aur har ek ki kharid list.'),
  'features.barcode': (
    null,
    'Camera se product dhoondhiye aur label chhapiye.',
  ),
  'features.billing': (null, 'Bill, payment aur counter ki bikri.'),
  'features.modules': (null, 'Ek ek page sabke liye dikhaiye ya chhupaiye.'),
  'billing.businessProfile': (
    'The name and address on top of your bills.',
    'Bill ke upar dukaan ka naam aur pata.',
  ),
  'billing.taxId': ('Your GST number.', 'Aapka GST number.'),
  'billing.taxRate': (
    'How much GST, and if your prices include it.',
    'Kitna GST, aur kya daam mein juda hai.',
  ),
  'billing.currency': (null, 'Har rakam ke aage kaunsa nishaan aaye.'),
  'billing.invoiceNumbering': (
    'How the numbers of new bills are made.',
    'Naye bill ka number kaise bane.',
  ),
  'billing.terms': (
    'When to pay, and the words under each bill.',
    'Kab tak dena hai, aur bill ke neeche ke shabd.',
  ),
  'billing.upi': (
    'For the QR on your bills, so people can pay.',
    'Bill par QR ke liye, taaki log pay karein.',
  ),
  'catalog.companies': (null, 'Kaunsi company banati hai: Tata, Parle.'),
  'catalog.subCategories': (
    'XL, 500 g, red: what one thing comes in.',
    'XL, 500 g, laal: ek cheez kis kis mein aati hai.',
  ),
  'catalog.locations': (null, 'Maal kahan rakha hai: dukaan, godown.'),
  'catalog.units': (null, 'Kisme ginte hain: piece, box, kilo.'),
  'catalog.lowStock': (
    'From how many pieces on a product counts as low.',
    'Kitne piece bachne par maal kam maana jaye.',
  ),
  'catalog.unitConversions': (
    'Say once that 1 box is 10 pieces.',
    'Ek baar bata dijiye: 1 box mein 10 piece.',
  ),
  'team.vendors': (null, 'Supplier jodiye, badliye aur dekhiye kaise hain.'),
  'data.bulkEdit': (
    'Change many products at once.',
    'Bahut products ek saath badliye.',
  ),
  'data.companySwitcher': (
    'Open another shop of yours, or start one more.',
    'Apni doosri dukaan kholiye, ya ek aur shuru kijiye.',
  ),
  'features.setup': (
    'Say what you sell. The app hides the rest.',
    'Bataiye kya bechte hain. App baaki chhupa dega.',
  ),
  'plan.features': (
    null,
    'Aap kya use kar sakte hain, aur kitna paisa lagta hai.',
  ),
  'help.guides': (
    'Ask me, or write to the people behind the app.',
    'Mujhse poochhiye, ya app walon ko likhiye.',
  ),
  'help.about': (null, 'App ka version aur licence.'),
  'help.privacy': (null, 'Hum kya lete hain, aur uska kya karte hain.'),
  'help.terms': (null, 'App chalane ke niyam.'),
  'help.support': (null, 'App banane walon se baat kijiye.'),
  'help.dataDeletion': (null, 'Apna data kaise hatwaye.'),
};

/// The three steps of each [NeedGuide], as they are said in Hinglish.
const Map<String, List<String>> needSteps = {
  'billing': ['Saaman chuniye', 'Paisa lijiye', 'Bill chhapiye ya bhejiye'],
  'counter': ['Saaman tap ya scan kijiye', 'Cash ya UPI lijiye', 'Agla grahak'],
  'credit': [
    'Abhi bechiye, paisa baad mein',
    'Dekhiye kiska kitna baaki hai',
    'WhatsApp par yaad dilaiye',
  ],
  'gst': [
    'GST rate ek baar likhiye',
    'Har bill mein apne aap judta hai',
    'Mahine ka GST ek page mein',
  ],
  'quotes': [
    'Daam likhiye',
    'Grahak ko bataiye',
    'Haan bole: order bana dijiye',
  ],
  'orders': ['Order lijiye', 'Maal pack kijiye', 'Bhejiye aur bill banaiye'],
  'price_lists': [
    'Ek list banaiye, jaise Wholesale',
    'Grahak ko us par rakhiye',
    'Unka daam apne aap aata hai',
  ],
  'recurring': ['Bill ek baar likhiye', 'Din chuniye', 'Us din Make dabaiye'],
  'till_shifts': [
    'Shuru mein galla giniye',
    'Din bhar bechiye',
    'Phir giniye aur milaiye',
  ],
  'suppliers': [
    'Kya khareedna hai, chuniye',
    'Order bhejiye',
    'Jo aaya use tick kijiye: stock badhta hai',
  ],
  'barcode': [
    'Phone us par rakhiye',
    'Product khul jaata hai',
    'Khule maal ke label chhapiye',
  ],
  'expiry': [
    'Maal aaye to tareekh likhiye',
    'Time par pata chalta hai',
    'Purana maal pehle bechiye',
  ],
  'variants': [
    'Naam ek baar likhiye',
    'Size aur rang likhiye',
    'Sab jud jaate hain',
  ],
  'serials': [
    'Maal aaye to number likhiye',
    'Bechte waqt us piece ko chuniye',
    'Warranty kabhi bhi dekhiye',
  ],
  'locations': [
    'Apni jagahon ke naam likhiye',
    'Har subah dekhiye kya laana hai',
    'List bhejiye, ya parcel pack kijiye',
  ],
  'wastage': [
    'Cheez chuniye',
    'Bataiye kitni aur kyun',
    'Har mahine nuksaan dekhiye',
  ],
  'counting': [
    'Ek shelf giniye',
    'Dekhiye kya nahi milta',
    'Sab ek saath theek kijiye',
  ],
  'reserve': [
    'Likhiye kiska hai, aur kab tak',
    'Abhi jo paisa diya, likhiye',
    'Wo aaye: ek tap mein bill',
  ],
  'approvals': [
    'Helper maangta hai',
    'Aap haan ya na boliye',
    'Haan ke baad mangwao',
  ],
  'repairs': [
    'Saaman andar lijiye',
    'Part aur kaam likhiye',
    'Wapas dijiye aur paisa lijiye',
  ],
  'manufacturing': [
    'Recipe ek baar likhiye',
    'Bataiye kitne banaye',
    'Dono stock sahi rehte hain',
  ],
  'job_work': [
    'Kachcha maal bahar bhejiye',
    'Dekhiye kiske paas kya hai',
    'Taiyaar maal andar lijiye',
  ],
  'profit': [
    'Roz ki tarah bechiye',
    'Profit and loss kholiye',
    'Dekhiye kya nahi bikta',
  ],
  'expenses': [
    'Kiraya ya tankhwah likhiye',
    'Din ka cash dekhiye',
    'Munafe mein bhi gina jaata hai',
  ],
  'planning': [
    'Dekhiye kya khatam hoga',
    'Dekhiye kya sabse zyada bikta hai',
    'Mahine ka budget likhiye',
  ],
  'commission': [
    'Hissa likhiye, jaise 2%',
    'Wo bill banate hain',
    'Dekhiye kisne kitna kamaya',
  ],
};

/// Questions that are no page: what he answers with words alone. The old list in
/// Help had them. By id: the question's own words to find it, the answer in
/// English, and in Hinglish.
const Map<String, (String, List<String>, List<String>)> answers = {
  'answer.undo': (
    'I made a mistake. Can I put it back?',
    [
      'Mostly yes. "Undo" stays for a few seconds after saving.',
      'Old prices are in "What was changed".',
      'A delivery is taken back on its own page.',
    ],
    [
      'Aksar haan. Save ke baad "Undo" kuch second rehta hai.',
      'Purane daam "What was changed" mein hain.',
      'Aaya hua maal apne hi page par wapas hota hai.',
    ],
  ),
  'answer.menu': (
    'Why can I not find a menu?',
    [
      'You see what the owner opened for you.',
      'Something is missing? Ask the owner.',
    ],
    [
      'Aapko wahi dikhta hai jo maalik ne khola hai.',
      'Kuch nahi dikhta? Maalik se poochhiye.',
    ],
  ),
  'answer.names': (
    'Where did the old pages go?',
    [
      'Some pages have new names.',
      '"Stock In" is now "Goods came in".',
      'Say an old name, and I take you there.',
    ],
    [
      'Kuch pages ke naam badal gaye hain.',
      '"Stock In" ab "Goods came in" hai.',
      'Purana naam boliye, main le chalta hoon.',
    ],
  ),
  'answer.scan': (
    'What does scanning do?',
    [
      'In a search, scanning finds the product.',
      'In a product, scanning saves the code on it.',
      'No camera? Type the code, or use a USB scanner.',
    ],
    [
      'Search mein scan kijiye, to product milta hai.',
      'Product mein scan kijiye, to code us par save hota hai.',
      'Camera nahi hai? Code likhiye, ya USB scanner lagaiye.',
    ],
  ),
  'answer.searchWords': (
    'What can I type in the search?',
    [
      'A name, or the code on the pack.',
      '"stock:low" shows what runs low, "stock:out" what is finished.',
      '"cat:soap" shows one kind of goods.',
    ],
    [
      'Naam, ya packet par likha code.',
      '"stock:low" se kam bacha maal, "stock:out" se khatam maal.',
      '"cat:soap" se ek kism ka maal.',
    ],
  ),
  'answer.offline': (
    'Does it work without internet?',
    [
      'Yes. You can sell without internet, too.',
      'The bills go by themselves when it is back.',
    ],
    [
      'Haan. Bina internet ke bhi bech sakte hain.',
      'Internet aate hi bill apne aap chale jaate hain.',
    ],
  ),
  'answer.printer': (
    'The printer does not print. What now?',
    [
      'Your bill is safe. Only the paper did not come.',
      'Is the printer on, and is there paper in it?',
      'Then open the bill in Billing and print it again.',
    ],
    [
      'Bill safe hai. Sirf parchi nahi nikli.',
      'Printer chalu hai? Usmein paper hai?',
      'Phir Billing mein bill kholiye aur dobara print kijiye.',
    ],
  ),
  'answer.saved': (
    'Was my last bill saved?',
    [
      'Open Billing. The newest bill stands on top.',
      'It is not there? Then it was not saved.',
    ],
    [
      'Billing kholiye. Sabse naya bill upar hota hai.',
      'Wahan nahi hai? Matlab save nahi hua.',
    ],
  ),
  'answer.backup': (
    'Is my data safe? How do I use a new phone?',
    [
      'Your shop is kept safe online by itself.',
      'New phone? Sign in there, and all is back.',
      'For a copy of your own, open "Take your list out".',
    ],
    [
      'Dukaan ka data online apne aap safe rehta hai.',
      'Naya phone? Wahan login kijiye, sab mil jaayega.',
      'Apni copy ke liye "Take your list out" kholiye.',
    ],
  ),
  'answer.nova': (
    'What can I ask Nova?',
    [
      'Nova knows your numbers: "Aaj kitni bikri hui?"',
      'She can also do a job: "Add 20 Maggi".',
      'She always asks before she changes anything.',
    ],
    [
      'Nova ko aapki ginti pata hai: "Aaj kitni bikri hui?"',
      'Wo kaam bhi karti hai: "20 Maggi jodo".',
      'Kuch badalne se pehle hamesha poochhti hai.',
    ],
  ),
  'answer.language': (
    'Can you speak Hindi?',
    [
      'Yes. Tap "Hindi" right here.',
      'You can always ask me in Hindi or English.',
    ],
    [
      'Haan. Yahin "Hindi" dabaiye.',
      'Hindi ya English, kisi mein bhi poochhiye.',
    ],
  ),
  'answer.you': (
    'Who are you?',
    [
      'I am Chiku. I show you where things are.',
      'I never press or save anything for you.',
    ],
    [
      'Main Chiku hoon. Kya kahan hai, main dikhata hoon.',
      'Main khud kuch dabata ya save nahi karta.',
    ],
  ),
  'answer.hello': (
    'Hello!',
    ['Hello! Good that you are here.', 'What do you want to do?'],
    ['Namaste! Achha laga aap aaye.', 'Aaj kya karna hai?'],
  ),
  'answer.fine': (
    'How are you?',
    ['Very well! I just ate an almond.', 'And you? What shall we do?'],
    ['Bahut badhiya! Abhi ek badaam khaya.', 'Aap bataiye, kya karein?'],
  ),
  'answer.thanks': (
    'Thank you!',
    ['Happy to help! Call me any time.'],
    ['Mujhe khushi hui! Jab chahiye, bulaiye.'],
  ),
};

/// Words between friends. He knows them only as they are, and offers his choices
/// again right after: nobody comes to him for that alone.
const Set<String> smallTalk = {'answer.hello', 'answer.fine', 'answer.thanks'};

/// What a job or a question is called in Hinglish. A page has the same name in both:
/// it is the one on its button.
const Map<String, String> hindiNames = {
  'takeMoney': 'Udhaar ka paisa lena',
  'askMoney': 'Paisa maangna',
  'paySupplier': 'Supplier ko paisa dena',
  'sellOnCredit': 'Udhaar dena',
  'giveBack': 'Supplier ko wapas dena',
  'takeKeyBack': 'Chaabi wapas lena',
  'billAddress': 'Bill par pata',
  'billPhone': 'Bill par phone number',
  'answer.undo': 'Galti ho gayi. Wapas ho sakta hai?',
  'answer.menu': 'Mujhe koi menu kyun nahi dikhta?',
  'answer.names': 'Purane pages kahan gaye?',
  'answer.scan': 'Scan karne se kya hota hai?',
  'answer.searchWords': 'Search mein kya likh sakte hain?',
  'answer.offline': 'Kya bina internet ke chalta hai?',
  'answer.printer': 'Printer print nahi karta. Ab kya?',
  'answer.saved': 'Kya mera pichhla bill save hua?',
  'answer.backup': 'Mera data safe hai? Naya phone ho to?',
  'answer.nova': 'Nova se kya poochh sakte hain?',
  'answer.language': 'Kya aap Hindi bolte hain?',
  'answer.you': 'Aap kaun hain?',
};

/// What stands on the line of a setting, where that is not its name in the search.
const Map<String, String> onTheLine = {
  'notifications.expiryWindow': 'How early to warn about expiry',
  'billing.businessProfile': 'Shop name',
  'billing.taxId': 'GST number',
  'billing.taxRate': 'Usual GST',
  'billing.currency': 'Money sign',
  'billing.invoiceNumbering': 'Bills',
  'billing.terms': 'Time to pay on credit',
  'billAddress': 'Address',
  'billPhone': 'Phone',
};

/// Whole names a page used to have, for somebody who learned it by them.
const Map<String, List<String>> oldNames = {
  'stockIn': ['Stock In', 'Bulk Stock In', 'Receive stock'],
  'stockOut': ['Stock Out'],
  'transfer': ['Transfer', 'Transfer stock', 'Move stock'],
  'transferOrders': ['Transfers', 'Transfer orders'],
  'adjust': ['Adjust', 'Adjust stock', 'Stock adjustment'],
  'hold': ['Hold stock', 'Stock hold', 'Keep stock aside', 'Reserve stock'],
  'release': ['Free or send', 'Release stock', 'Release hold'],
  'stockHolds': ['Stock holds', 'Hold dashboard', 'Holds'],
  'purchaseOrders': [
    'Purchase orders',
    'Purchase order',
    'Buy again',
    'Reorder suggestions',
    'Reorder',
  ],
  'salesOrders': ['Sales orders', 'Sales order', 'Orders'],
  'customers': ['Customer'],
  'invoices': ['Invoices', 'Invoice', 'Bills', 'Bill'],
  'billingReports': ['Billing reports'],
  'batchTracking': ['Batches', 'Batch tracking'],
  'stockForecast': ['Stock forecast', 'Forecast', 'Future sales'],
  'stockTake': ['Stock take', 'Stock takes', 'Stock count'],
  'expiryAlerts': ['Expiry alerts', 'Expiring items', 'Expiry'],
  'whereIsIt': ['Warehouse zones'],
  'dashboard': ['Dashboard', 'My stock', 'My shelves'],
  'goodsCame': ['Goods that came', 'Deliveries'],
  'notifications': ['Notifications', 'Notification'],
  'transactionHistory': ['Full history', 'Transactions', 'History'],
  'activityTimeline': ['Activity timeline', 'Activity'],
  'abcAnalysis': ['ABC analysis'],
  'valuationTrends': ['Inventory valuation', 'Valuation'],
  'aging': [
    'Ageing',
    'Aging',
    'Late payments',
    'Credit control',
    'Udhaar',
    'Khata',
  ],
  'creditControl': ['Credit limits'],
  'stockLedger': ['Stock ledger'],
  'priceHistory': ['Price history', 'Price changes'],
  'dataHealth': ['Data health check'],
  'deadStock': ['Dead stock', 'Slow stock'],
  'dayBook': ['Day book & cash book', 'Cash book'],
  'vendorScorecard': ['Vendor scorecard', 'Supplier scorecard'],
  'excelImport': ['Import from Excel', 'Import', 'Update from Excel'],
  'excelExport': ['Export to Excel', 'Export'],
  'userManagement': ['User management', 'Users', 'Staff', 'Team'],
  'roles': ['Roles & permissions', 'Roles'],
  'boms': ['Bills of materials', 'Bill of materials'],
  'labelPrint': ['Label printing', 'Labels'],
  'requisitions': ['Requisitions'],
  'landedCosts': ['Landed costs'],
  'recurringInvoices': ['Billing schedules', 'Recurring invoices'],
  'quotations': ['Quotation', 'Quote', 'Estimate'],
  'shipments': ['Pick, pack & ship', 'Shipments'],
  'serviceJobs': ['Service & repairs', 'Service jobs', 'Repair'],
  'expenses': ['Expense'],
  'registerSessions': ['Shift'],
  'closeDay': ['Register shifts'],
  'variantGenerator': ['Product variants', 'Variants'],
  'taxSummary': ['GST report', 'GST summary'],
  'team.vendors': ['Vendors', 'Supplier'],
  'catalog.locations': ['Locations', 'Location'],
  'data.companySwitcher': ['Switch company'],
  'features.setup': ['Set up your shop', 'Setup'],
  'help.guides': ['Help'],
  'billing.upi': ['UPI'],
};
