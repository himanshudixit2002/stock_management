import 'package:shared_preferences/shared_preferences.dart';

import '../services/nova_voices.dart';
import '../utils/currency.dart';

/// The languages Shop Scan speaks.
enum ScanLanguage {
  english('English', 'en-IN', 'EN'),
  hindi('हिन्दी', 'hi-IN', 'हिं'),

  /// Hindi in English letters, the way most people type it.
  hinglish('Hinglish', 'hi-IN', 'Hi');

  const ScanLanguage(this.label, this.voice, this.short);
  final String label;
  final String voice;
  final String short;
}

/// Everything Shop Scan says, in the owner's language.
///
/// The rest of the app is in English. This part is for someone who may be
/// opening an app like this for the first time, so each sentence is one a
/// shopkeeper would say, kept side by side so none is forgotten.
class ShopScanWords {
  const ShopScanWords(this.language, {this.symbol = Money.fallbackSymbol});

  final ScanLanguage language;

  /// The workspace's own currency sign.
  final String symbol;

  static const _prefsKey = 'shop_scan_language';

  static Future<ScanLanguage> savedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return ScanLanguage.values.asNameMap()[prefs.getString(_prefsKey)] ??
          ScanLanguage.english;
    } catch (_) {
      return ScanLanguage.english;
    }
  }

  static Future<void> saveLanguage(ScanLanguage language) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, language.name);
    } catch (_) {
      // Asked again next time.
    }
  }

  String _t(String en, String hi, String hing) => switch (language) {
    ScanLanguage.english => en,
    ScanLanguage.hindi => hi,
    ScanLanguage.hinglish => hing,
  };

  /// [write] said aloud. A Hindi voice stumbles over Hindi in English letters,
  /// so Hinglish is written one way and spoken from the Hindi.
  NovaSpeech aloud(String Function(ShopScanWords w) write) => NovaSpeech(
    write(
      language == ScanLanguage.hinglish
          ? const ShopScanWords(ScanLanguage.hindi)
          : this,
    ).replaceAll(symbol, ''),
    language.voice,
  );

  // Start ---------------------------------------------------------------------

  String get title =>
      _t('List my shop', 'मेरी दुकान की लिस्ट', 'Meri dukaan ki list');
  String get headline =>
      _t('Show me your shop', 'अपनी दुकान दिखाइए', 'Apni dukaan dikhaiye');
  String get intro => _t(
    'Film your shelves and say the prices. I will make the list.',
    'अपने शेल्फ का वीडियो बनाइए और दाम बोलिए। लिस्ट मैं बना दूँगी।',
    'Shelf ka video banaiye aur daam boliye. List main bana dungi.',
  );
  String get film =>
      _t('Film my shop', 'दुकान का वीडियो बनाएँ', 'Dukaan ka video banayein');
  String get filmHint => _t(
    'Fastest. Say: “Parle-G, ten rupees, two dozen”',
    'सबसे तेज़। बोलिए: “पारले-जी, दस रुपये, दो दर्जन”',
    'Sabse tez. Boliye: “Parle-G, das rupaye, do darjan”',
  );
  String get photos => _t('Photos', 'फ़ोटो', 'Photos');
  String get video => _t('Video', 'वीडियो', 'Video');
  String get dropHere => _t(
    'Drop photos or a video here',
    'फ़ोटो या वीडियो यहाँ छोड़िए',
    'Photo ya video yahan chhodiye',
  );
  String get choosePhotos =>
      _t('Choose photos', 'फ़ोटो चुनिए', 'Photo chuniye');
  String get chooseVideo =>
      _t('Choose a video', 'वीडियो चुनिए', 'Video chuniye');
  String get listen => _t('Listen', 'सुनिए', 'Suniye');
  String get privacy => _t(
    'We never keep your photos or your voice.',
    'आपकी फ़ोटो और आवाज़ हम कभी नहीं रखते।',
    'Aapki photo aur awaaz hum kabhi nahi rakhte.',
  );
  String photosLeft(int left, int monthly) => _t(
    '$left of $monthly photos left this month',
    'इस महीने $monthly में से $left फ़ोटो बाकी',
    'Is mahine $monthly mein se $left photo baaki',
  );
  String unfinished(int count) => _t(
    count == 1 ? '1 product is waiting' : '$count products are waiting',
    '$count सामान बाकी हैं',
    '$count saamaan baaki hain',
  );
  String get carryOn => _t('Carry on', 'आगे बढ़िए', 'Aage badhiye');
  String get startOver => _t('Discard', 'हटाइए', 'Hataiye');
  String get startOverAsk => _t(
    'Discard these products? They have not been saved.',
    'ये सामान हटा दें? ये अभी सेव नहीं हुए हैं।',
    'Yeh saamaan hata dein? Yeh abhi save nahi hue hain.',
  );
  String get keep => _t('Keep', 'रहने दें', 'Rehne dein');

  // Filming -------------------------------------------------------------------

  List<String> get filmTips => [
    _t('Walk slowly', 'धीरे-धीरे चलिए', 'Dheere-dheere chaliye'),
    _t(
      'Stop a moment at each shelf',
      'हर शेल्फ पर थोड़ा रुकिए',
      'Har shelf par thoda rukiye',
    ),
    _t(
      'Say the price and how many',
      'दाम और गिनती बोलिए',
      'Daam aur ginti boliye',
    ),
    _t(
      'Go close enough to read the pack',
      'इतने पास जाइए कि पैकेट पढ़ा जाए',
      'Itne paas jaiye ki packet padha jaye',
    ),
  ];
  String get photoTip => _t(
    'One photo for each shelf',
    'हर शेल्फ की एक फ़ोटो',
    'Har shelf ki ek photo',
  );
  String get tapToFilm => _t(
    'Tap to start',
    'शुरू करने के लिए दबाइए',
    'Shuru karne ke liye dabaiye',
  );
  String get tapToStop =>
      _t('Tap when finished', 'हो जाए तो दबाइए', 'Ho jaye to dabaiye');
  String donePhotos(int count) =>
      _t('Done ($count)', 'हो गया ($count)', 'Ho gaya ($count)');
  String get cameraOff => _t(
    'The camera is not available. Allow it in your settings, or choose photos instead.',
    'कैमरा नहीं खुला। सेटिंग में इजाज़त दीजिए, या फ़ोटो चुनिए।',
    'Camera nahi khula. Settings mein ijazat dijiye, ya photo chuniye.',
  );
  String get openingCamera =>
      _t('Opening the camera…', 'कैमरा खुल रहा है…', 'Camera khul raha hai…');

  // Reading -------------------------------------------------------------------

  String get lookingAtVideo => _t(
    'Picking the clearest pictures…',
    'सबसे साफ़ तस्वीरें चुन रही हूँ…',
    'Sabse saaf tasveerein chun rahi hoon…',
  );
  String get reading => _t(
    'Reading your shelves…',
    'शेल्फ पढ़ रही हूँ…',
    'Shelf padh rahi hoon…',
  );
  String foundSoFar(int count) => _t(
    count == 1 ? 'product found' : 'products found',
    'सामान मिले',
    'saamaan mile',
  );
  String check(int count) => _t(
    'Check $count ${count == 1 ? 'product' : 'products'}',
    '$count सामान देखिए',
    '$count saamaan dekhiye',
  );
  String get addMore => _t('Add more', 'और जोड़िए', 'Aur jodiye');
  String get stillReading => _t(
    'More are on the way',
    'और सामान आ रहे हैं',
    'Aur saamaan aa rahe hain',
  );
  String get walkSlower => _t(
    'Much of the video was blurred. Walk slower next time.',
    'वीडियो का काफ़ी हिस्सा धुंधला था। अगली बार धीरे चलिए।',
    'Video ka kaafi hissa dhundhla tha. Agli baar dheere chaliye.',
  );
  String get samePhotos => _t(
    'I have already read those photos.',
    'ये फ़ोटो मैं पढ़ चुकी हूँ।',
    'Yeh photo main padh chuki hoon.',
  );
  String get badVideo => _t(
    'This video could not be opened. Try photos instead.',
    'यह वीडियो नहीं खुला। फ़ोटो से कोशिश कीजिए।',
    'Yeh video nahi khula. Photo se koshish kijiye.',
  );
  String get tryAgain =>
      _t('Try again', 'फिर से कोशिश करें', 'Phir se koshish karein');

  /// Why nothing was found in the photos.
  String problem(String code) => switch (code) {
    'blurry' => _t(
      'The photos are blurred. Hold the phone still.',
      'फ़ोटो धुंधली है। फ़ोन को स्थिर रखिए।',
      'Photo dhundhli hai. Phone ko sthir rakhiye.',
    ),
    'dark' => _t(
      'It is too dark. Switch on a light.',
      'अंधेरा है। लाइट जलाइए।',
      'Andhera hai. Light jalaiye.',
    ),
    'too_far' => _t(
      'Too far away. Go closer to the shelf.',
      'बहुत दूर है। शेल्फ के पास जाइए।',
      'Bahut door hai. Shelf ke paas jaiye.',
    ),
    _ => _t(
      'I could not find any products there. Try a closer photo.',
      'वहाँ कोई सामान नहीं मिला। पास से फ़ोटो लीजिए।',
      'Wahan koi saamaan nahi mila. Paas se photo lijiye.',
    ),
  };

  /// Why reading failed. [message] is the server's own, used in English.
  String failure(String code, String message) => switch (code) {
    'offline' => _t(
      'No internet. Your photos are safe; try again when it is back.',
      'इंटरनेट नहीं है। फ़ोटो सुरक्षित हैं, नेट आने पर फिर कोशिश कीजिए।',
      'Internet nahi hai. Photo surakshit hain, net aane par phir koshish kijiye.',
    ),
    'timeout' => _t(
      'That took too long. Please try again.',
      'बहुत समय लग गया। फिर से कोशिश कीजिए।',
      'Bahut samay lag gaya. Phir se koshish kijiye.',
    ),
    'monthly_limit' => _t(
      'This month’s photos are used up. You can still add products by barcode or by typing.',
      'इस महीने की फ़ोटो पूरी हो गईं। बारकोड या टाइप करके सामान जोड़ सकते हैं।',
      'Is mahine ki photo poori ho gayi. Barcode ya type karke saamaan jod sakte hain.',
    ),
    'permission_denied' => _t(
      'Ask the shop owner to let you add products.',
      'सामान जोड़ने की इजाज़त मालिक से लीजिए।',
      'Saamaan jodne ki ijazat maalik se lijiye.',
    ),
    _ => _t(
      message.isEmpty
          ? 'I could not read these right now. Please try again.'
          : message,
      'अभी पढ़ नहीं पाई। फिर से कोशिश कीजिए।',
      'Abhi padh nahi paayi. Phir se koshish kijiye.',
    ),
  };

  // Checking ------------------------------------------------------------------

  String get askName =>
      _t('What is this called?', 'इसका नाम क्या है?', 'Iska naam kya hai?');
  String askPrice(String unit) => _isLoose(unit)
      ? _t(
          'Price for one $unit?',
          'एक ${_unit(unit)} का दाम?',
          'Ek $unit ka daam?',
        )
      : _t(
          'What do you sell it for?',
          'कितने में बेचते हैं?',
          'Kitne mein bechte hain?',
        );
  String askStock(String unit) => _isLoose(unit)
      ? _t(
          'How many $unit do you have?',
          'कितने ${_unit(unit)} हैं?',
          'Kitne $unit hain?',
        )
      : _t('How many do you have?', 'कितने पीस हैं?', 'Kitne piece hain?');
  String get askCost => _t(
    'What do you buy it for?',
    'कितने में खरीदते हैं?',
    'Kitne mein kharidte hain?',
  );
  String get isThisRight =>
      _t('Is this right?', 'क्या यह सही है?', 'Kya yeh sahi hai?');

  static bool _isLoose(String unit) => const {
    'kg',
    'g',
    'ltr',
    'l',
    'litre',
    'ml',
    'm',
    'ft',
  }.contains(unit.toLowerCase());
  static String _unit(String unit) => switch (unit.toLowerCase()) {
    'kg' => 'किलो',
    'g' => 'ग्राम',
    'l' || 'ltr' || 'litre' => 'लीटर',
    _ => unit,
  };

  String get price => _t('Price', 'दाम', 'Daam');
  String get stock => _t('Stock', 'गिनती', 'Ginti');
  String get cost => _t('Buying price', 'खरीद दाम', 'Kharid daam');
  String get optional => _t('if you like', 'चाहें तो', 'chahein to');
  String get yes => _t('Yes, correct', 'हाँ, सही है', 'Haan, sahi hai');
  String get no => _t('Not this', 'यह नहीं', 'Yeh nahi');
  String get next => _t('Next', 'आगे', 'Aage');
  String get undo => _t('Undo', 'वापस', 'Wapas');
  String get speak => _t('Speak', 'बोलिए', 'Boliye');
  String get listening => _t('Listening…', 'सुन रही हूँ…', 'Sun rahi hoon…');
  String get countLater =>
      _t('Count later', 'बाद में गिनेंगे', 'Baad mein ginenge');
  String iCanSee(int count) =>
      _t('I see $count', '$count दिख रहे हैं', '$count dikh rahe hain');
  String onPack(double mrp) => 'MRP ${money(mrp)}';
  String get fromPack => _t('On the pack', 'पैकेट पर', 'Packet par');
  String get youSaid => _t('You said', 'आपने कहा', 'Aapne kaha');
  String get youTyped => _t('You entered', 'आपने भरा', 'Aapne bhara');
  String get tellMe => _t('Tell me', 'बताइए', 'Bataiye');
  String get which => _t('Which one?', 'कौन सा?', 'Kaun sa?');
  String get aboveMrp => _t(
    'This is more than the MRP on the pack.',
    'यह पैकेट के MRP से ज़्यादा है।',
    'Yeh packet ke MRP se zyada hai.',
  );
  String get belowCost => _t(
    'This is less than you buy it for.',
    'यह खरीद दाम से कम है।',
    'Yeh kharid daam se kam hai.',
  );
  String alreadyListed(String stock) => _t(
    'Already in your list, with $stock',
    'यह लिस्ट में पहले से है, स्टॉक $stock',
    'Yeh list mein pehle se hai, stock $stock',
  );
  String get leaveIt => _t('Leave it', 'रहने दें', 'Rehne dein');
  String get addStock => _t('Add this stock', 'स्टॉक जोड़ें', 'Stock jodein');
  String get isDifferent => _t(
    'It is a different product',
    'यह अलग सामान है',
    'Yeh alag saamaan hai',
  );
  String get details => _t('More details', 'और जानकारी', 'Aur jaankari');
  String get name => _t('Name', 'नाम', 'Naam');
  String get brand => _t('Brand', 'ब्रांड', 'Brand');
  String get size => _t('Size', 'साइज़', 'Size');
  String get category => _t('Category', 'किस्म', 'Kism');
  String get unit => _t('Counted in', 'किसमें गिनते हैं', 'Kismein ginte hain');
  String get save => _t('Save', 'सेव करें', 'Save karein');
  String readyTogether(int count) => _t(
    '$count are ready. Check them together',
    '$count तैयार हैं। एक साथ देखिए',
    '$count taiyaar hain. Ek saath dekhiye',
  );
  String allCorrect(int count) => _t(
    'All $count are correct',
    'सभी $count सही हैं',
    'Sabhi $count sahi hain',
  );
  String get talkToMe =>
      _t('Talk to me', 'मुझसे बात कीजिए', 'Mujhse baat kijiye');
  String get stopTalking =>
      _t('Stop talking', 'बात बंद करें', 'Baat band karein');
  String get didNotCatch => _t(
    'I did not catch that. Please say it again.',
    'समझ नहीं आया। फिर से बोलिए।',
    'Samajh nahi aaya. Phir se boliye.',
  );
  String get noMic => _t(
    'The microphone is not available. You can type instead.',
    'माइक नहीं चल रहा। आप टाइप कर सकते हैं।',
    'Mic nahi chal raha. Aap type kar sakte hain.',
  );
  String progressOf(int at, int of) =>
      _t('$at of $of', '$of में से $at', '$of mein se $at');
  String get everything => _t('All', 'सभी', 'Sabhi');

  /// A product read out whole: "Parle-G, 100 g. Price 10 rupees. 24 pieces."
  String readOut(String title, double? price, int? stock) => [
    title,
    if (price != null)
      _t(
        'Price ${_plain(price)} rupees',
        'दाम ${_plain(price)} रुपये',
        'Daam ${_plain(price)} rupaye',
      ),
    if (stock != null) _t('Stock $stock', 'स्टॉक $stock', 'Stock $stock'),
  ].join('. ');

  // Finishing -----------------------------------------------------------------

  String readyToSave(int count) => _t(
    count == 1 ? '1 product is ready' : '$count products are ready',
    '$count सामान तैयार हैं',
    '$count saamaan taiyaar hain',
  );
  String get nothingToSave => _t(
    'Nothing to save yet',
    'अभी सेव करने को कुछ नहीं',
    'Abhi save karne ko kuch nahi',
  );
  String get worth => _t('Stock worth', 'माल की कीमत', 'Maal ki keemat');
  String get skippedCount => _t('Left out', 'छोड़े गए', 'Chhode gaye');
  String get lookAgain => _t('Look again', 'फिर देखें', 'Phir dekhein');
  String get keptWhere => _t(
    'Where is this stock kept?',
    'यह माल कहाँ रखा है?',
    'Yeh maal kahan rakha hai?',
  );
  String gstFor(int count) => _t(
    'Use suggested GST for $count',
    '$count पर सुझाया GST लगाएँ',
    '$count par sujhaya GST lagayein',
  );
  String get gstNote => _t(
    'From the government list of September 2025. Check with your accountant.',
    'सितंबर 2025 की सरकारी सूची से। अपने अकाउंटेंट से पूछ लीजिए।',
    'September 2025 ki sarkari soochi se. Apne accountant se poochh lijiye.',
  );
  String saveAll(int count) => _t(
    'Save $count ${count == 1 ? 'product' : 'products'}',
    '$count सामान सेव करें',
    '$count saamaan save karein',
  );
  String saving(int done, int of) => _t(
    'Saving $done of $of',
    '$of में से $done सेव हुए',
    '$of mein se $done save hue',
  );
  String saved(int count) => _t(
    count == 1 ? '1 product is listed' : '$count products are listed',
    '$count सामान लिस्ट में आ गए',
    '$count saamaan list mein aa gaye',
  );
  String get wellDone => _t(
    'Your shop is in the app now.',
    'अब आपकी दुकान ऐप में है।',
    'Ab aapki dukaan app mein hai.',
  );
  String get savingOffline => _t(
    'The internet stopped. The rest are kept on this phone; press save again when it is back.',
    'इंटरनेट रुक गया। बाकी सामान इसी फ़ोन में है, नेट आने पर फिर सेव कीजिए।',
    'Internet ruk gaya. Baaki saamaan isi phone mein hai, net aane par phir save kijiye.',
  );
  String get savingFailed => _t(
    'Some products could not be saved. Please try again.',
    'कुछ सामान सेव नहीं हुए। फिर से कोशिश कीजिए।',
    'Kuch saamaan save nahi hue. Phir se koshish kijiye.',
  );
  String get anotherShelf =>
      _t('Film another shelf', 'और शेल्फ दिखाएँ', 'Aur shelf dikhayein');
  String get seeProducts =>
      _t('See my products', 'मेरा सामान देखें', 'Mera saamaan dekhein');
  String get close => _t('Close', 'बंद करें', 'Band karein');
  String get back => _t('Back', 'पीछे', 'Peeche');
  String get leaveNote => _t(
    'Your list is kept. Come back any time.',
    'आपकी लिस्ट सुरक्षित है। कभी भी वापस आइए।',
    'Aapki list surakshit hai. Kabhi bhi wapas aaiye.',
  );

  static String _plain(double value) => value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(2);

  /// "₹10", "₹12.50": paise only when there are some.
  String money(double value) => '$symbol${_grouped(value)}';

  /// 1,25,000, the way it is read here.
  static String _grouped(double value) {
    final [whole, ...paise] = _plain(value).split('.');
    final groups = whole.replaceAllMapped(
      RegExp(r'(\d)(?=(\d\d)*\d{3}$)'),
      (m) => '${m[1]},',
    );
    return [groups, ...paise].join('.');
  }

  /// "24", or "24 kg" for what is weighed.
  static String count(int value, String unit) =>
      unit.isEmpty || unit.toLowerCase() == 'pcs' ? '$value' : '$value $unit';
}
