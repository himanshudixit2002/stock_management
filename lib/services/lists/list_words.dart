/// What the heading of a column means.
///
/// Lists come from wholesalers, from Tally, Vyapar, Marg, from a nephew's Excel
/// and from a notebook typed out. Each has its own word for the same thing:
/// "Item", "Particulars", "माल का नाम" are all the name.
///
/// A heading only says what a column might be. "Stock Item" is a name and
/// "Godown Stock" is a number, so `list_reader.dart` looks at the cells too.
library;

/// The sheet in our own file that is not shown: the products as they were when it
/// was made. With it the app knows which cells a person has changed, and a price
/// that a colleague set in the meantime does not go back to the one in the file.
const String asItWas = 'As it was';

/// What a column can hold.
enum ListField {
  // Goods
  name,
  category,
  company,
  size,
  barcode,
  hsn,
  gst,

  /// Whether the GST is in the price, said for each thing.
  gstInside,

  /// Half of the GST rate, in a column of its own.
  cgst,
  sgst,
  mrp,
  sell,
  cost,

  /// Just "Rate" or "Price". What a shop takes in its own list, and what it
  /// pays in the list of its supplier.
  rate,
  stock,

  /// In our own file: the stock at the moment the file was made.
  stockBefore,

  /// In our own file: the yellow column a new count is written in.
  newStock,

  /// In our own file: "Shop:12, Godown:5".
  places,

  /// One place, or where a thing lies.
  place,
  unit,
  packUnit,
  inPack,
  low,
  supplier,
  note,
  id,

  // People
  phone,
  email,
  gstin,
  address,

  /// What is open between the shop and a person, either way round.
  balance,
  toGet,
  toGive,
  personKind,

  /// Known, and not brought: batch, expiry, discount.
  notBrought,

  /// Counts, sums and notes of the program that made the file.
  skip,
}

/// What a heading says. Not [sure] when only a part of it is known.
class HeadingMeaning {
  const HeadingMeaning(this.field, {this.sure = true, this.withTax});

  final ListField field;
  final bool sure;

  /// The heading says that GST is in the price, or that it is not.
  final bool? withTax;
}

const Map<ListField, String> _words = {
  ListField.name:
      'product name|item name|stock item name|stock item|product|products|'
      'item|items|name|particulars|particular|goods|goods name|'
      'goods description|material|material name|article|article name|'
      'item details|product details|item particulars|description of goods|item description|'
      'product description|medicine|medicine name|name of item|'
      'name of the item|name of product|name of the product|name of medicine|'
      'name of goods|नाम|सामान|सामान का नाम|वस्तु|वस्तु का नाम|उत्पाद|विवरण|माल|'
      'माल का नाम|माल का विवरण|आइटम|naam|saman|saman ka naam',
  ListField.category:
      'category|item category|product category|group|item group|stock group|'
      'product group|department|dept|type|item type|product type|श्रेणी|वर्ग|प्रकार|कैटेगरी',
  ListField.company:
      'company|brand|make|mfg|mfr|mfg by|mfg company|manufacturer|'
      'manufactured by|marketed by|made by|company brand|कंपनी|ब्रांड|ब्रैंड',
  ListField.size:
      'size|pack|packing|pkg|pack size|weight|wt|net wt|net weight|volume|'
      'colour|color|shade|variant|sub category|subcategory|model|model no|flavour|flavor|design|'
      'grade|साइज|साइज़|'
      'वजन|वज़न|पैकिंग',
  ListField.barcode:
      'barcode|bar code|barcode item code|ean|ean code|upc|gtin|item code|'
      'product code|code|sku|sku code|part no|part number|article no|'
      'article code|sku id|product id|item id|item no|material code|'
      'style no|style code|design no|alias|बारकोड|कोड',
  ListField.hsn: 'hsn|hsn code|hsn sac|hsn sac code|sac|sac code|एचएसएन',
  ListField.gst:
      'gst|gst rate|gst tax rate|tax|tax rate|tax percent|gst percent|'
      'gst slab|igst|igst rate|rate of gst|rate of tax|vat|जीएसटी|टैक्स|कर',
  ListField.gstInside:
      'inclusive of tax|inclusive of taxes|tax inclusive|tax type|'
      'sale price tax type|price includes tax|price includes gst|'
      'gst included|tax included',
  ListField.cgst: 'cgst|cgst rate|cgst percent',
  ListField.sgst: 'sgst|sgst rate|sgst percent|utgst|sgst utgst',
  ListField.mrp:
      'mrp|mrp rate|max retail price|maximum retail price|print price|'
      'print rate|printed price|printed rate|एमआरपी|अधिकतम मूल्य',
  ListField.sell:
      'selling price|selling rate|sell price|sell rate|sale price|sale rate|'
      'sales price|sales rate|s rate|srate|s price|sp|retail price|'
      'retail rate|retail|selling|customer price|our price|counter price|'
      'sell|sale|offer price|billing rate|billing price|mop|'
      'बिक्री|बिक्री मूल्य|बिक्री दर|बिक्री रेट|बेचने का दाम|बेचने का रेट|बेचान दर|बेचान',
  ListField.cost:
      'cost price|cost|cost rate|purchase|purchase price|purchase rate|'
      'purchase cost|p rate|prate|p price|pp|cp|buying price|buying rate|'
      'landing|landing cost|landing price|landing rate|landed cost|'
      'net landing|net rate|net price|dealer price|dealer rate|dp|ptr|pts|'
      'price to retailer|rate to retailer|wholesale price|wholesale rate|'
      'wholesale|ws rate|basic|basic rate|basic price|buy price|buy rate|buy|nlc|trade price|trade rate|tp|'
      'opening rate|खरीद|खरीद मूल्य|खरीद दर|खरीद रेट|खरीदने का दाम|लागत',
  ListField.rate:
      'rate|price|unit price|unit rate|price per unit|rate per unit|'
      'price per pc|rate per pc|rate pc|price list|दाम|भाव|रेट|दर|कीमत|मूल्य',
  ListField.stock:
      'quantity|qty|stock|stock qty|stock quantity|opening stock|'
      'opening stock qty|opening stock quantity|opening qty|'
      'opening quantity|closing stock|closing qty|closing quantity|'
      'closing balance qty|current stock|current qty|available|'
      'available qty|available stock|available quantity|stock available|'
      'balance qty|balance quantity|balance stock|in hand|on hand|'
      'qty in hand|quantity in hand|stock in hand|stock on hand|in stock|'
      'total stock|remaining|remaining qty|remaining stock|left|stock left|total qty|total quantity|total pcs|physical stock|nos|'
      'pcs|pieces|मात्रा|स्टॉक|संख्या|नग|पीस|कुल स्टॉक',
  ListField.stockBefore: 'stock when made',
  ListField.newStock: 'new stock',
  ListField.places: 'locations|places',
  ListField.place:
      'location|godown|warehouse|shop|store|rack|rack no|shelf|place|bin|'
      'item location|गोदाम|स्थान|जगह|रैक',
  ListField.unit:
      'unit|units|uom|unit of measure|unit of measurement|measuring unit|'
      'base unit|base units|primary unit|per|इकाई|यूनिट',
  ListField.packUnit: 'pack unit|secondary unit|bigger unit',
  ListField.inPack:
      'units per pack|pcs per box|pieces per box|pcs in box|pieces in box|'
      'pieces in a box|pcs in a box|pieces in one box|pcs in one box|in a box|'
      'qty per box|per box|pcs box|qty box|pcs case|pcs per case|'
      'pcs per carton|pcs carton|units per case|units per box|case size|'
      'case pack|case qty|box qty|carton qty|conversion|'
      'conversion rate|packing qty|pack qty',
  ListField.low:
      'low stock limit|low stock threshold|low stock at|low stock|min stock|'
      'minimum stock|minimum stock quantity|minimum stock qty|'
      'min stock qty|min qty|minimum qty|minimum quantity|reorder level|'
      'reorder point|reorder qty|reorder',
  ListField.supplier:
      'supplier|supplier name|preferred supplier|preferred vendor|vendor|'
      'vendor name|distributor|distributor name|party|सप्लायर',
  ListField.note: 'description|desc|notes|note|detail|details|remarks|remark',
  ListField.id: 'id',
  ListField.phone:
      'phone|phone no|phone number|mobile|mobile no|mobile number|contact|'
      'contact no|contact number|whatsapp|whats app|whatsapp no|whatsapp number|cell|'
      'फोन|फोन नंबर|मोबाइल|मोबाइल नंबर|नंबर',
  ListField.email: 'email|email id|e mail|mail|email address',
  ListField.gstin: 'gstin|gstin uin|gst no|gst number|gstin no',
  ListField.address:
      'address|billing address|party address|city|area|पता|शहर|गांव',
  ListField.balance:
      'balance|opening balance|closing balance|current balance|due|dues|'
      'amount due|balance due|pending|pending amount|outstanding|udhar|udhaar|'
      'baki|baaki|left to pay|बाकी|उधार|बकाया|शेष',
  ListField.toGet:
      'receivable|receivable balance|to receive|to get|you will get|'
      'you ll get|debit|dr|lena|lena hai|they owe|they owe you|they owe me|'
      'they owe us|owes you|owes me|owes us|has to pay|they have to pay|'
      'लेना|लेने है',
  ListField.toGive:
      'payable|payable balance|to pay|to give|you will give|you ll give|'
      'credit|cr|dena|dena hai|advance|you owe|you owe them|i owe|we owe|'
      'i have to pay|you have to pay|we have to pay|देना|देने है',
  ListField.personKind: 'party type|customer type|ledger group|under|parent',
  ListField.notBrought:
      'batch|batch no|batch number|lot|lot no|expiry|expiry date|exp|'
      'exp date|mfg date|mfg dt|exp dt|serial number|serial numbers|imei|'
      'discount|disc|sale discount|discount type|disc type|discount on sale|'
      'discount on sale price|scheme|free|free qty|'
      'image|photo',
  ListField.skip:
      's no|sno|sr|sr no|srno|sl|sl no|slno|serial|serial no|no|number|'
      'amount|total|total amount|value|stock value|total value|amt|status|'
      'date|created|updated|क्र|क्रम|क्रमांक|कुल|राशि|रकम',
};

/// Names of people, over a list of customers or suppliers.
const Map<String, ListField> _peopleNames = {
  'gst in': ListField.gstin,
  'customer': ListField.name,
  'customer name': ListField.name,
  'name of customer': ListField.name,
  'party name': ListField.name,
  'party': ListField.name,
  'ledger': ListField.name,
  'ledger name': ListField.name,
  'supplier': ListField.name,
  'supplier name': ListField.name,
  'vendor name': ListField.name,
  'vendor': ListField.name,
  'account name': ListField.name,
  'account': ListField.name,
  'shop name': ListField.name,
  'ग्राहक': ListField.name,
  'ग्राहक का नाम': ListField.name,
  'पार्टी': ListField.name,
  'पार्टी का नाम': ListField.name,
  'group': ListField.personKind,
  'type': ListField.personKind,
  'amount': ListField.balance,
  'total': ListField.balance,
  'राशि': ListField.balance,
  'रकम': ListField.balance,
};

final Map<String, ListField> _known = {
  for (final MapEntry(key: field, value: words) in _words.entries)
    for (final word in words.split('|')) plainHeading(word): field,
};
final Map<String, ListField> _knownForPeople = {..._known, ..._peopleNames};

/// Short forms of one word.
const Map<String, String> _long = {
  'stk': 'stock', 'avl': 'available', 'avail': 'available', //
  'pur': 'purchase', 'purch': 'purchase', 'sel': 'selling',
  'dlr': 'dealer', 'prod': 'product', 'prdt': 'product', 'itm': 'item',
  'qnty': 'qty', 'qtty': 'qty', 'quan': 'quantity', 'cat': 'category',
  'grp': 'group', 'mfgr': 'manufacturer', 'desc': 'description',
  'op': 'opening', 'cl': 'closing', 'clo': 'closing', 'bal': 'balance',
  'min': 'minimum', 'brnd': 'brand', 'mob': 'mobile', 'ph': 'phone',
  'cust': 'customer', 'supp': 'supplier', 'addr': 'address', 'co': 'company',
};

/// Behind another word these add nothing: "Godown Name", "HSN Number".
final RegExp _tail = RegExp(
  r'(?:\s(?:name|no|number|code|rs|का नाम))+$',
  unicode: true,
);

/// Words that say how, and not what.
final RegExp _how = RegExp(
  r'\b(?:inc|incl|including|inclusive|ex|excl|excluding|exclusive|with|without|of|'
  r'in|per|unit|gst|tax|taxes|all|rs|inr|each|pc|nos|new|old|current|final|'
  r'approx|the)\b',
);

final RegExp _money = RegExp(
  r'\b(?:price|rate|amount|value|cost|mrp|sale|selling|purchase)\b',
);

/// A heading in small letters without signs: "M.R.P. (₹)" is "mrp", "S.Rate" is
/// "s rate", and Hindi stays Hindi.
String plainHeading(String heading) => heading
    // "SalePrice", "HSNCode"
    .replaceAllMapped(
      RegExp(r'(?<=[a-z])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])'),
      (_) => ' ',
    )
    .toLowerCase()
    .replaceAll(RegExp(r'[₹$%*]'), ' ')
    // "M.R.P."
    .replaceAllMapped(
      RegExp(
        r'(?<![\p{L}\p{M}])\p{L}(?:\.\s?\p{L})+(?![\p{L}\p{M}])',
        unicode: true,
      ),
      (m) => m[0]!.replaceAll(RegExp(r'[.\s]'), ''),
    )
    .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
    .trim()
    // "M R P"
    .replaceAllMapped(
      RegExp(r'(?<![^ ])[a-z](?: [a-z](?![^ ]))+'),
      (m) => m[0]!.replaceAll(' ', ''),
    );

/// What [heading] means, or null when no part of it is known.
///
/// Over a list of [people] "Supplier Name" is the name of the person, over goods
/// it says who sells them.
HeadingMeaning? meaningOf(String heading, {bool people = false}) {
  final known = people ? _knownForPeople : _known;
  final plain = plainHeading(heading);
  if (plain.isEmpty) return null;
  final spelled = plain
      .replaceFirst('re order', 'reorder')
      .split(' ')
      .map((w) => _long[w] ?? w)
      .join(' ');
  final withTax = gstWords(plain);

  for (final words in {plain, spelled}) {
    if (known[words] case final field?) {
      return HeadingMeaning(field, withTax: withTax);
    }
  }
  final bare = spelled.replaceFirst(_tail, '');
  if (known[bare] case final field? when bare != spelled) {
    return HeadingMeaning(field, withTax: withTax);
  }

  // One word that can mean only one thing, wherever it stands.
  final all = spelled.split(' ').toSet();
  if (all.contains('mrp')) return const HeadingMeaning(ListField.mrp);
  if (all.contains('hsn')) return const HeadingMeaning(ListField.hsn);
  if (all.contains('barcode') || all.contains('ean')) {
    return const HeadingMeaning(ListField.barcode);
  }
  if ((all.contains('gst') || all.contains('igst')) &&
      !_money.hasMatch(spelled)) {
    return const HeadingMeaning(ListField.gst);
  }

  // "Sale Price incl. GST", "Rate per pc"
  final what = spelled
      .replaceAll(_how, ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim();
  if (known[what] case final field? when field != ListField.skip) {
    return HeadingMeaning(field, withTax: withTax);
  }

  // "Item Name / Description", "Barcode (EAN)": the first that is known.
  final parts = heading.split(RegExp(r'[/|(,]')).where((p) => p != heading);
  for (final part in parts) {
    final plainPart = plainHeading(part);
    if (known[plainPart] case final field? when field != ListField.skip) {
      return HeadingMeaning(field, sure: false, withTax: withTax);
    }
  }
  // "Description of Item" is an item description.
  if (spelled.split(' of ') case [final what, final whose]) {
    if (known['$whose $what'] case final field?) {
      return HeadingMeaning(field, sure: false, withTax: withTax);
    }
  }

  // The last words say what it is: "Godown Stock" is a stock, "Stock Value" a
  // value. Then the first ones.
  for (final ends in const [true, false]) {
    MapEntry<String, ListField>? best;
    for (final entry in known.entries) {
      final word = entry.key;
      if (word.length < 4 || word.length <= (best?.key.length ?? 0)) continue;
      if (!ends && entry.value == ListField.skip) continue;
      if (ends ? spelled.endsWith(' $word') : spelled.startsWith('$word ')) {
        best = entry;
      }
    }
    if (best != null) {
      return HeadingMeaning(best.value, sure: false, withTax: withTax);
    }
  }
  return null;
}

/// Whether GST is in the prices, as far as [plain] words in small letters say so:
/// "rate incl gst", "gst extra".
bool? gstWords(String plain) {
  if (!RegExp(r'\b(?:gst|tax|taxes)\b').hasMatch(plain)) return null;
  if (RegExp(
    r'\b(?:excl|exclu|excluding|exclusive|without|before|extra|plus|ex)\b|'
    r'\+\s*(?:gst|tax)',
  ).hasMatch(plain)) {
    return false;
  }
  return RegExp(
        r'\b(?:inc|incl|including|inclusive|included|with)\b',
      ).hasMatch(plain)
      ? true
      : null;
}
