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
  'hold': (null, 'Unke naam se alag rakho, jab tak wo aayein.'),
  'release': (null, 'Koi lene nahi aaya? Wapas shelf par.'),
  'fastPos': (null, 'Grahak khada hai, aur bill ban jaata hai.'),
  // -------------------------------------------------------- orders and customers
  'purchaseOrders': (
    'A list to buy for each supplier. Send it with one tap.',
    'Har supplier ki kharid list. Ek tap mein bhejo.',
  ),
  'salesOrders': (null, 'Grahak ne kya maanga, aur kya bhejna baaki hai.'),
  'returns': (null, 'Grahak jo wapas laye, aur jo supplier ko wapas jaye.'),
  'customers': (null, 'Kaun aapse khareedta hai, aur kitna baaki hai.'),
  // --------------------------------------------------------------------- billing
  'invoices': (null, 'Naya bill banao, ya koi purana dhoondho.'),
  'billingReports': (null, 'Kitna bill bana, kitna mila, kitna aana hai.'),
  // ----------------------------------------------------------------------- stock
  'shopScan': (null, 'Apni shelf ka video banao aur daam bolo.'),
  'barcodeScanner': (null, 'Camera code par rakho, product dikh jaata hai.'),
  'batchTracking': (null, 'Kaunsa batch kab expire hoga.'),
  'stockForecast': (
    'When each thing will be finished.',
    'Kaunsi cheez kab khatam hogi.',
  ),
  'stockTake': (
    'Count the shelf and put the numbers right.',
    'Shelf gino aur ginti theek karo.',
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
    'Kachche maal se taiyaar maal banao.',
  ),
  'serials': (null, 'Har piece ka number, warranty aur wapsi ke liye.'),
  'transferOrders': (null, 'Raaste mein jo parcel hai. Kholo aur gino.'),
  'labelPrint': (null, 'Maal par lagane ke barcode aur daam.'),
  'requisitions': (null, 'Helper maangta hai, aap haan bolo, phir aata hai.'),
  'landedCosts': (null, 'Bhada aur duty maal ke daam mein baanto.'),
  'recurringInvoices': (
    'The same bill every month, without typing it again.',
    'Har mahine wahi bill, dobara likhe bina.',
  ),
  'priceLists': (null, 'Kuch grahakon ke liye alag daam aur chhoot.'),
  'quotations': (
    'Send your prices first. A yes becomes an order.',
    'Pehle daam bhejo. Haan bole to order ban jaata hai.',
  ),
  'shipments': (null, 'Maal chuno, pack karo, bhej do.'),
  'serviceJobs': (null, 'Repair ka saaman lo, part lagao, wapas do.'),
  'expenses': (null, 'Kiraya, tankhwah aur dukaan ka baaki kharcha.'),
  'registerSessions': (
    'Count the cash when a shift starts and ends.',
    'Shift shuru aur khatam par galla gino.',
  ),
  'closeDay': (null, 'Galla gino aur shutter band karo.'),
  'jobWork': (null, 'Kachcha maal bahar bhejo, taiyaar maal wapas lo.'),
  'variantGenerator': (null, 'Bahut size aur rang ek saath jodo.'),
  // ---------------------------------------------------- pages without a line there
  'products': (
    'Everything you sell, and how much is left.',
    'Jo bhi aap bechte ho, aur kitna bacha hai.',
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
    'Grahak ko baad mein kya chahiye, likh lo.',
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
    'App kaise dikhe aur chale, yahan chuno.',
  ),
  'home': ('Your day at a glance.', 'Aapka din, ek nazar mein.'),
  'reports': (
    'Sales, money and stock, in numbers.',
    'Bikri, paisa aur maal, ginti mein.',
  ),
  'everything': (
    'Turn on what your shop needs, and hide the rest.',
    'Jo chahiye use chalu karo, baaki chhupao.',
  ),
  // -------------------------------------------------------------------- settings
  'account.profile': (null, 'Aapka naam aur phone number.'),
  'account.email': (
    'The address you sign in with. It stays the same.',
    'Jis email se aap login karte ho. Yeh nahi badalta.',
  ),
  'account.password': (null, 'Is account ka password badlo.'),
  'account.delete': (
    'Deletes your account and all its data for ever.',
    'Account aur saara data hamesha ke liye mitata hai.',
  ),
  'appearance.theme': (
    'Light or dark, or as your phone is.',
    'Halka ya gehra rang, ya phone jaisa.',
  ),
  'appearance.textSize': (null, 'Akshar bade karo, padhna aasaan.'),
  'appearance.hideAmounts': (null, 'Bikri aur munafa screen par mat dikhao.'),
  'appearance.quickActions': (null, 'Home par kya dikhe, aap chuno.'),
  'notifications.tray': (
    'Alerts also show at the top of your phone.',
    'Alert phone ke upar bhi dikhte hain.',
  ),
  'notifications.types': (
    'Choose which alerts you want.',
    'Kaunse alert chahiye, chuno.',
  ),
  'notifications.expiryWindow': (
    'How many days before expiry the app tells you.',
    'Expiry se kitne din pehle app bataye.',
  ),
  'features.pricing': (null, 'Kharid aur bikri ke daam poore app mein.'),
  'features.vendors': (null, 'Supplier, aur har ek ki kharid list.'),
  'features.barcode': (null, 'Camera se product dhoondho aur label chhapo.'),
  'features.billing': (null, 'Bill, payment aur counter ki bikri.'),
  'features.modules': (null, 'Ek ek page sabke liye dikhao ya chhupao.'),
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
  'catalog.units': (null, 'Kisme ginte ho: piece, box, kilo.'),
  'catalog.lowStock': (
    'From how many pieces on a product counts as low.',
    'Kitne piece bachne par maal kam maana jaye.',
  ),
  'catalog.unitConversions': (
    'Say once that 1 box is 10 pieces.',
    'Ek baar bata do: 1 box mein 10 piece.',
  ),
  'team.vendors': (null, 'Supplier jodo, badlo aur dekho kaise hain.'),
  'data.bulkEdit': (
    'Change many products at once.',
    'Bahut products ek saath badlo.',
  ),
  'data.companySwitcher': (
    'Open another shop of yours, or start one more.',
    'Apni doosri dukaan kholo, ya ek aur shuru karo.',
  ),
  'features.setup': (
    'Say what you sell. The app hides the rest.',
    'Batao kya bechte ho. App baaki chhupa dega.',
  ),
  'plan.features': (null, 'Aapke plan mein kya hai, aur kya band hai.'),
  'help.guides': (
    'Ask me, or write to the people behind the app.',
    'Mujhse poochho, ya app walon ko likho.',
  ),
  'help.about': (null, 'App ka version aur licence.'),
  'help.privacy': (null, 'Hum kya lete hain, aur uska kya karte hain.'),
  'help.terms': (null, 'App chalane ke niyam.'),
  'help.support': (null, 'App banane walon se baat karo.'),
  'help.dataDeletion': (null, 'Apna data kaise hatwaye.'),
};

/// The three steps of each [NeedGuide], as they are said in Hinglish.
const Map<String, List<String>> needSteps = {
  'billing': ['Saaman chuno', 'Paisa lo', 'Bill chhapo ya bhejo'],
  'counter': ['Saaman tap ya scan karo', 'Cash ya UPI lo', 'Agla grahak'],
  'credit': [
    'Abhi becho, paisa baad mein',
    'Dekho kiska kitna baaki hai',
    'WhatsApp par yaad dilao',
  ],
  'gst': [
    'GST rate ek baar likho',
    'Har bill mein apne aap judta hai',
    'Mahine ka GST ek page mein',
  ],
  'quotes': ['Daam likho', 'Grahak ko batao', 'Haan bole: order bana do'],
  'orders': ['Order lo', 'Maal pack karo', 'Bhejo aur bill banao'],
  'price_lists': [
    'Ek list banao, jaise Wholesale',
    'Grahak ko us par rakho',
    'Unka daam apne aap aata hai',
  ],
  'recurring': ['Bill ek baar likho', 'Din chuno', 'Us din Make dabao'],
  'till_shifts': [
    'Shuru mein galla gino',
    'Din bhar becho',
    'Phir gino aur milao',
  ],
  'suppliers': [
    'Kya khareedna hai, chuno',
    'Order bhejo',
    'Jo aaya use tick karo: stock badhta hai',
  ],
  'barcode': [
    'Phone us par rakho',
    'Product khul jaata hai',
    'Khule maal ke label chhapo',
  ],
  'expiry': [
    'Maal aaye to tareekh likho',
    'Time par pata chalta hai',
    'Purana maal pehle becho',
  ],
  'variants': [
    'Naam ek baar likho',
    'Size aur rang likho',
    'Sab jud jaate hain',
  ],
  'serials': [
    'Maal aaye to number likho',
    'Bechte waqt us piece ko chuno',
    'Warranty kabhi bhi dekho',
  ],
  'locations': [
    'Apni jagahon ke naam likho',
    'Har subah dekho kya laana hai',
    'List bhejo, ya parcel pack karo',
  ],
  'wastage': [
    'Cheez chuno',
    'Batao kitni aur kyun',
    'Har mahine nuksaan dekho',
  ],
  'counting': [
    'Ek shelf gino',
    'Dekho kya nahi milta',
    'Sab ek saath theek karo',
  ],
  'reserve': [
    'Likho kiska hai, aur kab tak',
    'Abhi jo paisa diya, likho',
    'Wo aaye: ek tap mein bill',
  ],
  'approvals': [
    'Helper maangta hai',
    'Aap haan ya na bolo',
    'Haan ke baad mangwao',
  ],
  'repairs': [
    'Saaman andar lo',
    'Part aur kaam likho',
    'Wapas do aur paisa lo',
  ],
  'manufacturing': [
    'Recipe ek baar likho',
    'Batao kitne banaye',
    'Dono stock sahi rehte hain',
  ],
  'job_work': [
    'Kachcha maal bahar bhejo',
    'Dekho kiske paas kya hai',
    'Taiyaar maal andar lo',
  ],
  'profit': [
    'Roz ki tarah becho',
    'Profit and loss kholo',
    'Dekho kya nahi bikta',
  ],
  'expenses': [
    'Kiraya ya tankhwah likho',
    'Din ka cash dekho',
    'Munafe mein bhi gina jaata hai',
  ],
  'planning': [
    'Dekho kya khatam hoga',
    'Dekho kya sabse zyada bikta hai',
    'Mahine ka budget likho',
  ],
  'commission': [
    'Hissa likho, jaise 2%',
    'Wo bill banate hain',
    'Dekho kisne kitna kamaya',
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
      'Kuch nahi dikhta? Maalik se poochho.',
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
      'Search mein scan karo, to product milta hai.',
      'Product mein scan karo, to code us par save hota hai.',
      'Camera nahi hai? Code likho, ya USB scanner lagao.',
    ],
  ),
  'answer.offline': (
    'Does it work without internet?',
    [
      'Yes. You can sell without internet, too.',
      'The bills go by themselves when it is back.',
    ],
    [
      'Haan. Bina internet ke bhi bech sakte ho.',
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
      'Phir Billing mein bill kholo aur dobara print karo.',
    ],
  ),
  'answer.saved': (
    'Was my last bill saved?',
    [
      'Open Billing. The newest bill stands on top.',
      'It is not there? Then it was not saved.',
    ],
    [
      'Billing kholo. Sabse naya bill upar hota hai.',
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
      'Naya phone? Wahan login karo, sab mil jaayega.',
      'Apni copy ke liye "Take your list out" kholo.',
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
      'Yes. Tap "Hindi" at the top of my page.',
      'You can always ask me in Hindi or English.',
    ],
    [
      'Haan. Mere page ke upar "Hindi" dabaiye.',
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

/// What stands on the line of a setting, where that is not its name in the search.
const Map<String, String> onTheLine = {
  'notifications.expiryWindow': 'How early to warn about expiry',
  'billing.businessProfile': 'Shop name',
  'billing.taxId': 'GST number',
  'billing.taxRate': 'Usual GST',
  'billing.currency': 'Money sign',
  'billing.invoiceNumbering': 'Bills',
  'billing.terms': 'Time to pay on credit',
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
  'dashboard': ['Dashboard', 'My stock'],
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
