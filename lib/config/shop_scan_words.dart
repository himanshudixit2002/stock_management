import 'package:shared_preferences/shared_preferences.dart';

import '../services/nova_voices.dart';
import '../services/voice/voice_piece.dart';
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
/// This part is for someone who may be opening an app like this for the first
/// time, so each sentence is short and uses the words one shopkeeper would use
/// to another. The three languages are kept side by side so none is forgotten.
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

  /// [write] said aloud, a sentence at a time. A Hindi voice stumbles over Hindi
  /// in English letters, so Hinglish is written one way and spoken from the
  /// Hindi.
  ///
  /// The questions are the same for every product and every shop, so they are
  /// made once ([always]). Only the names and the numbers in between are new.
  NovaSpeech aloud(String Function(ShopScanWords w) write) {
    final w = _spoken;
    return NovaSpeech.all([
      for (final sentence in _sentences(write(w).replaceAll(symbol, '')))
        NovaSpeech(sentence, language.voice, same: w._fixed.contains(sentence)),
    ]);
  }

  ShopScanWords get _spoken => language == ScanLanguage.hinglish
      ? const ShopScanWords(ScanLanguage.hindi)
      : this;

  static Iterable<String> _sentences(String text) =>
      text.trim().split(RegExp(r'(?<=[.!?।])\s+')).where((s) => s.isNotEmpty);

  /// What she asks and answers whatever the shop sells.
  Set<String> get _fixed => {
    for (final line in [
      '$headline. $intro',
      askName,
      askCost,
      for (final unit in const ['pcs', 'kg', 'ltr', 'm']) ...[
        askPrice(unit),
        askStock(unit),
        askBoth(unit),
      ],
      isThisRight,
      aboveMrp,
      belowCost,
      didNotCatch,
      sayPriceLike,
      sayCountLike,
      okay,
      removed,
      wentBack,
      askLater,
      whatIsWrong,
      waitForMore,
    ])
      ..._sentences(line),
  };

  /// All of that, to have it ready before the talk begins.
  List<NovaSpeech> get always => [
    for (final sentence in _spoken._fixed)
      NovaSpeech(sentence, language.voice, same: true),
  ];

  /// Why nothing is heard.
  String cannotSpeak(VoiceQuiet why) => switch (why) {
    VoiceQuiet.offline => _t(
      why.words,
      'इंटरनेट के बिना मैं बोल नहीं सकती। यहाँ पढ़ लीजिए।',
      'Internet ke bina main bol nahi sakti. Yahan padh lijiye.',
    ),
    VoiceQuiet.call => _t(
      why.words,
      'आप कॉल पर हैं, इसलिए मैं चुप हूँ।',
      'Aap call par hain, isliye main chup hoon.',
    ),
    VoiceQuiet.away => _t(
      why.words,
      'आप ऐप में नहीं थे, इसलिए मैं चुप रही। यहाँ पढ़ लीजिए।',
      'Aap app mein nahi the, isliye main chup rahi. Yahan padh lijiye.',
    ),
    VoiceQuiet.resting || VoiceQuiet.off || VoiceQuiet.trouble => _t(
      why.words,
      'अभी मैं बोल नहीं पा रही। यहाँ पढ़ लीजिए।',
      'Abhi main bol nahi pa rahi. Yahan padh lijiye.',
    ),
  };

  // Start ---------------------------------------------------------------------

  String get title => _t(
    'Add products by video',
    'वीडियो से सामान जोड़ें',
    'Video se saamaan jodein',
  );
  String get headline =>
      _t('Show me your shop', 'अपनी दुकान दिखाइए', 'Apni dukaan dikhaiye');
  String get intro => _t(
    'Make a video of your shelves. Say the prices. I will make the list.',
    'शेल्फ का वीडियो बनाइए। दाम बोलिए। लिस्ट मैं बना दूँगी।',
    'Shelf ka video banaiye. Daam boliye. List main bana dungi.',
  );
  String get film => _t('Make a video', 'वीडियो बनाइए', 'Video banaiye');
  String get filmHint => _t(
    'Fastest way. Say: “Parle-G, 10 rupees, 2 dozen”',
    'सबसे तेज़। बोलिए: “पारले-जी, दस रुपये, दो दर्जन”',
    'Sabse tez. Boliye: “Parle-G, das rupaye, do darjan”',
  );
  String get photos => _t('Photos', 'फ़ोटो', 'Photo');
  String get video => _t('Video', 'वीडियो', 'Video');
  String get dropHere => _t(
    'Drop photos or a video here',
    'फ़ोटो या वीडियो यहाँ छोड़िए',
    'Photo ya video yahan chhodiye',
  );
  String get choosePhotos => _t('Pick photos', 'फ़ोटो चुनिए', 'Photo chuniye');
  String get chooseVideo => _t('Pick a video', 'वीडियो चुनिए', 'Video chuniye');
  String get listen => _t('Listen', 'सुनिए', 'Suniye');
  String get privacy => _t(
    'We do not keep your photos or your voice.',
    'हम आपकी फ़ोटो और आवाज़ नहीं रखते।',
    'Hum aapki photo aur awaaz nahi rakhte.',
  );
  String photosLeft(int left, int monthly) => _t(
    '$left of $monthly photos left this month',
    'इस महीने $monthly में से $left फ़ोटो बाकी',
    'Is mahine $monthly mein se $left photo baaki',
  );
  String unfinished(int count) => _t(
    count == 1 ? '1 product is left to check' : '$count products left to check',
    '$count सामान देखने बाकी हैं',
    '$count saamaan dekhne baaki hain',
  );
  String get carryOn => _t('Continue', 'आगे बढ़िए', 'Aage badhiye');
  String get startOver => _t('Delete', 'हटाइए', 'Hataiye');
  String get startOverAsk => _t(
    'Delete these products? They are not saved yet.',
    'ये सामान हटा दें? ये अभी सेव नहीं हुए हैं।',
    'Yeh saamaan hata dein? Yeh abhi save nahi hue hain.',
  );
  String get keep => _t('Keep', 'रहने दें', 'Rehne dein');

  // Filming -------------------------------------------------------------------

  List<String> get filmTips => [
    _t('Walk slowly', 'धीरे चलिए', 'Dheere chaliye'),
    _t(
      'Stop at each shelf',
      'हर शेल्फ पर थोड़ा रुकिए',
      'Har shelf par thoda rukiye',
    ),
    _t(
      'Say the price and how many',
      'दाम बोलिए और कितने हैं बोलिए',
      'Daam boliye aur kitne hain boliye',
    ),
    _t(
      'Go close, so I can read the packet',
      'पास जाइए, ताकि पैकेट पढ़ सकूँ',
      'Paas jaiye, taaki packet padh sakoon',
    ),
  ];
  String get photoTip => _t(
    'One photo for each shelf',
    'हर शेल्फ की एक फ़ोटो',
    'Har shelf ki ek photo',
  );
  String get tapToFilm => _t(
    'Press to start',
    'शुरू करने के लिए दबाइए',
    'Shuru karne ke liye dabaiye',
  );
  String get tapToStop =>
      _t('Press when done', 'हो जाए तो दबाइए', 'Ho jaye to dabaiye');
  String donePhotos(int count) =>
      _t('Done ($count)', 'हो गया ($count)', 'Ho gaya ($count)');
  String get cameraOff => _t(
    'The camera did not open. Allow the camera in your phone settings, or pick photos.',
    'कैमरा नहीं खुला। फ़ोन की सेटिंग में कैमरा चालू कीजिए, या फ़ोटो चुनिए।',
    'Camera nahi khula. Phone ki setting mein camera chalu kijiye, ya photo chuniye.',
  );
  String get openingCamera =>
      _t('Opening the camera…', 'कैमरा खुल रहा है…', 'Camera khul raha hai…');

  // Reading -------------------------------------------------------------------

  String get lookingAtVideo => _t(
    'Looking at your video…',
    'आपका वीडियो देख रही हूँ…',
    'Aapka video dekh rahi hoon…',
  );
  String get reading => _t(
    'Reading your products…',
    'सामान पढ़ रही हूँ…',
    'Saamaan padh rahi hoon…',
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
    'More products are coming',
    'और सामान आ रहे हैं',
    'Aur saamaan aa rahe hain',
  );
  String get walkSlower => _t(
    'The video was not clear in many places. Walk slowly next time.',
    'वीडियो कई जगह साफ़ नहीं था। अगली बार धीरे चलिए।',
    'Video kai jagah saaf nahi tha. Agli baar dheere chaliye.',
  );
  String get samePhotos => _t(
    'I have already seen these photos.',
    'ये फ़ोटो मैं देख चुकी हूँ।',
    'Yeh photo main dekh chuki hoon.',
  );
  String get badVideo => _t(
    'This video did not open. Try photos.',
    'यह वीडियो नहीं खुला। फ़ोटो से कीजिए।',
    'Yeh video nahi khula. Photo se kijiye.',
  );
  String get tryAgain => _t('Try again', 'फिर से कीजिए', 'Phir se kijiye');

  /// Why nothing was found in the photos.
  String problem(String code) => switch (code) {
    'blurry' => _t(
      'The photo is not clear. Do not move the phone.',
      'फ़ोटो साफ़ नहीं है। फ़ोन हिलाइए मत।',
      'Photo saaf nahi hai. Phone hilaiye mat.',
    ),
    'dark' => _t(
      'It is too dark. Turn on a light.',
      'बहुत अँधेरा है। लाइट जलाइए।',
      'Bahut andhera hai. Light jalaiye.',
    ),
    'too_far' => _t(
      'Too far. Go closer to the shelf.',
      'बहुत दूर है। शेल्फ के पास जाइए।',
      'Bahut door hai. Shelf ke paas jaiye.',
    ),
    _ => _t(
      'I did not find any product. Take the photo from closer.',
      'कोई सामान नहीं मिला। पास से फ़ोटो लीजिए।',
      'Koi saamaan nahi mila. Paas se photo lijiye.',
    ),
  };

  /// Why reading failed. [message] is the server's own, used in English.
  String failure(String code, String message) => switch (code) {
    'offline' => _t(
      'No internet. Your photos are safe. Try again when the internet is back.',
      'इंटरनेट नहीं है। आपकी फ़ोटो यहीं हैं। नेट आने पर फिर कीजिए।',
      'Internet nahi hai. Aapki photo yahin hain. Net aane par phir kijiye.',
    ),
    'timeout' => _t(
      'It took too long. Please try again.',
      'बहुत देर लग गई। फिर से कीजिए।',
      'Bahut der lag gayi. Phir se kijiye.',
    ),
    'monthly_limit' => _t(
      'You have used all photos for this month. It starts again on the 1st. You can still add products by barcode or by typing.',
      'इस महीने की सब फ़ोटो हो गईं। 1 तारीख से फिर शुरू होगा। आप बारकोड से या लिखकर सामान जोड़ सकते हैं।',
      'Is mahine ki sab photo ho gayi. 1 tareekh se phir shuru hoga. Aap barcode se ya likhkar saamaan jod sakte hain.',
    ),
    'permission_denied' => _t(
      'You cannot add products yet. Ask the shop owner to allow you.',
      'आप अभी सामान नहीं जोड़ सकते। मालिक से चालू करवाइए।',
      'Aap abhi saamaan nahi jod sakte. Maalik se chalu karvaiye.',
    ),
    _ => _t(
      message.isEmpty
          ? 'I could not read the photos. Please try again.'
          : message,
      'फ़ोटो पढ़ नहीं पाई। फिर से कीजिए।',
      'Photo padh nahi paayi. Phir se kijiye.',
    ),
  };

  // Checking ------------------------------------------------------------------

  String get askName =>
      _t('What is its name?', 'इसका नाम क्या है?', 'Iska naam kya hai?');
  String askPrice(String unit) => _isLoose(unit)
      ? _t(
          'What is the price of 1 $unit?',
          'एक ${_unit(unit)} का दाम क्या है?',
          'Ek $unit ka daam kya hai?',
        )
      : _t(
          'What price do you sell it at?',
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

  /// Both at once: most people answer both in one breath anyway.
  String askBoth(String unit) => _isLoose(unit)
      ? _t(
          'What is the price of 1 $unit, and how many $unit do you have?',
          'एक ${_unit(unit)} का दाम क्या है, और कितने ${_unit(unit)} हैं?',
          'Ek $unit ka daam kya hai, aur kitne $unit hain?',
        )
      : _t(
          'What is the price, and how many do you have?',
          'दाम क्या है, और कितने पीस हैं?',
          'Daam kya hai, aur kitne piece hain?',
        );
  String get askCost => _t(
    'What price do you buy it at?',
    'कितने में खरीदते हैं?',
    'Kitne mein kharidte hain?',
  );
  String get isThisRight => _t('Is this right?', 'सही है?', 'Sahi hai?');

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
    'm' => 'मीटर',
    'ft' => 'फुट',
    _ => unit,
  };

  String get price => _t('Price', 'दाम', 'Daam');
  String get stock => _t('How many', 'कितने हैं', 'Kitne hain');
  String get cost => _t('Buying price', 'खरीद दाम', 'Kharid daam');
  String get optional => _t('if you want', 'चाहें तो', 'chahein to');
  String get yes => _t('Yes, right', 'हाँ, सही है', 'Haan, sahi hai');
  String get no => _t('Remove', 'हटाइए', 'Hataiye');
  String get next => _t('Next', 'आगे', 'Aage');
  String get undo => _t('Go back', 'पीछे', 'Peeche');
  String get speak => _t('Speak', 'बोलिए', 'Boliye');
  String get listening => _t('Listening…', 'सुन रही हूँ…', 'Sun rahi hoon…');
  String get countLater =>
      _t('Count later', 'बाद में गिनेंगे', 'Baad mein ginenge');
  String iCanSee(int count) =>
      _t('I see $count', '$count दिख रहे हैं', '$count dikh rahe hain');
  String onPack(double mrp) => 'MRP ${money(mrp)}';
  String get fromPack => _t('On the packet', 'पैकेट पर', 'Packet par');
  String get youSaid => _t('You said', 'आपने बोला', 'Aapne bola');
  String get youTyped => _t('You told me', 'आपने बताया', 'Aapne bataya');
  String get tellMe => _t('Tell me', 'बताइए', 'Bataiye');
  String get which => _t('Which one?', 'कौन सा?', 'Kaun sa?');
  String get aboveMrp => _t(
    'This price is more than the MRP.',
    'यह दाम MRP से ज़्यादा है।',
    'Yeh daam MRP se zyada hai.',
  );
  String get belowCost => _t(
    'This price is less than your buying price.',
    'यह दाम खरीद दाम से कम है।',
    'Yeh daam kharid daam se kam hai.',
  );
  String alreadyListed(String stock) => _t(
    'Already in your list. You have $stock',
    'यह लिस्ट में पहले से है। अभी $stock हैं',
    'Yeh list mein pehle se hai. Abhi $stock hain',
  );
  String get leaveIt => _t('Leave it', 'रहने दें', 'Rehne dein');
  String get addStock => _t('Add more', 'और जोड़ें', 'Aur jodein');
  String get isDifferent => _t(
    'No, this is a different product',
    'नहीं, यह अलग सामान है',
    'Nahi, yeh alag saamaan hai',
  );
  String get details => _t('More details', 'और जानकारी', 'Aur jaankari');
  String get name => _t('Name', 'नाम', 'Naam');
  String get brand => _t('Company', 'कंपनी', 'Company');
  String get size => _t('Size', 'साइज़', 'Size');
  String get category =>
      _t('Type of product', 'किस तरह का सामान', 'Kis tarah ka saamaan');
  String get unit =>
      _t('Count it in', 'किसमें गिनते हैं', 'Kismein ginte hain');
  String get save => _t('Save', 'सेव करें', 'Save karein');
  String readyTogether(int count) => _t(
    '$count are ready. Check them together',
    '$count तैयार हैं। एक साथ देखिए',
    '$count taiyaar hain. Ek saath dekhiye',
  );
  String allCorrect(int count) => _t(
    count == 1 ? 'Yes, this is right' : 'Yes, all $count are right',
    'हाँ, सभी $count सही हैं',
    'Haan, sabhi $count sahi hain',
  );
  String progressOf(int at, int of) =>
      _t('$at of $of', '$of में से $at', '$of mein se $at');
  String get everything => _t('All', 'सभी', 'Sabhi');

  // Talking -------------------------------------------------------------------

  String get talkToMe =>
      _t('Talk to me', 'मुझसे बात कीजिए', 'Mujhse baat kijiye');
  String get stopTalking =>
      _t('Stop talking', 'बात बंद करें', 'Baat band karein');
  String get didNotCatch => _t(
    'I did not understand. Please say it again.',
    'समझ नहीं आया। फिर से बोलिए।',
    'Samajh nahi aaya. Phir se boliye.',
  );

  /// After a miss, an example says more than asking again does.
  String get sayPriceLike => _t(
    'I did not understand. Say only the price. Like: ten rupees.',
    'समझ नहीं आया। सिर्फ़ दाम बोलिए। जैसे: दस रुपये।',
    'Samajh nahi aaya. Sirf daam boliye. Jaise: das rupaye.',
  );
  String get sayCountLike => _t(
    'I did not understand. Say only how many. Like: twenty.',
    'समझ नहीं आया। सिर्फ़ गिनती बोलिए। जैसे: बीस।',
    'Samajh nahi aaya. Sirf ginti boliye. Jaise: bees.',
  );
  String get noMic => _t(
    'The mic is not working. You can type.',
    'माइक नहीं चल रहा। आप लिख सकते हैं।',
    'Mic nahi chal raha. Aap likh sakte hain.',
  );

  /// What can be said, shown while talking.
  String get canSay => _t(
    'You can say: “10 rupees, 2 dozen”, “remove”, “go back”, “stop”',
    'आप बोल सकते हैं: “दस रुपये, दो दर्जन”, “हटाओ”, “वापस”, “रुको”',
    'Aap bol sakte hain: “das rupaye, do darjan”, “hatao”, “wapas”, “ruko”',
  );
  String get iHeard => _t('I heard', 'मैंने सुना', 'Maine suna');
  String get okay => _t('OK.', 'ठीक है।', 'Theek hai.');
  String get removed => _t('Removed.', 'हटा दिया।', 'Hata diya.');
  String get wentBack => _t(
    'OK, back.',
    'ठीक है, पीछे चलते हैं।',
    'Theek hai, peeche chalte hain.',
  );
  String get askLater => _t(
    'OK. I will ask this at the end.',
    'ठीक है। यह आख़िर में पूछूँगी।',
    'Theek hai. Yeh aakhir mein poochhungi.',
  );
  String get whatIsWrong => _t(
    'What is wrong? Say price, count or name.',
    'क्या गलत है? बोलिए: दाम, गिनती या नाम।',
    'Kya galat hai? Boliye: daam, ginti ya naam.',
  );
  String get waitForMore => _t(
    'Please wait. More products are coming.',
    'थोड़ा रुकिए। और सामान आ रहे हैं।',
    'Thoda rukiye. Aur saamaan aa rahe hain.',
  );
  String get cannotHear => _t(
    'I cannot hear you. Press “Talk to me” to start again.',
    'आपकी आवाज़ नहीं आ रही। फिर से “मुझसे बात कीजिए” दबाइए।',
    'Aapki awaaz nahi aa rahi. Phir se “Mujhse baat kijiye” dabaiye.',
  );
  String get typeTheRest => _t(
    'Something is still missing here. You can type it.',
    'यहाँ अभी कुछ बाकी है। आप लिख सकते हैं।',
    'Yahan abhi kuch baaki hai. Aap likh sakte hain.',
  );
  String get wholeOnly =>
      _t('Say a full number.', 'पूरी गिनती बोलिए।', 'Poori ginti boliye.');

  /// "Parle-G is already in your list. You have 24. How many more?"
  String askMore(String title, String stock) => _t(
    '$title is already in your list. You have $stock. '
        'How many more to add? Or say: next.',
    '$title लिस्ट में पहले से है। अभी $stock हैं। '
        'और कितने जोड़ूँ? या बोलिए: आगे।',
    '$title list mein pehle se hai. Abhi $stock hain. '
        'Aur kitne jodoon? Ya boliye: aage.',
  );

  /// A name that could only be half read.
  String isItCalled(String name) => _t(
    'Is this $name? If not, say its name.',
    'क्या यह $name है? नहीं तो नाम बोलिए।',
    'Kya yeh $name hai? Nahi to naam boliye.',
  );

  /// A number with nothing to say what it is.
  String priceOrCount(String number) => _t(
    '$number is the price, or how many you have?',
    '$number दाम है, या गिनती?',
    '$number daam hai, ya ginti?',
  );

  /// "10 or 12 rupees?"
  String whichPrice(List<double> prices) => _t(
    '${prices.map(_plain).join(' or ')} rupees?',
    '${prices.map(_plain).join(' या ')} रुपये?',
    '${prices.map(_plain).join(' ya ')} rupaye?',
  );
  String whichCount(List<int> counts) => _t(
    '${counts.join(' or ')}?',
    '${counts.join(' या ')}?',
    '${counts.join(' ya ')}?',
  );

  /// A price the way it is said: "12 rupees 50 paise".
  String rupees(double value) {
    final whole = value.truncate();
    final paise = ((value - whole) * 100).round();
    final big = _t('$whole rupees', '$whole रुपये', '$whole rupaye');
    final small = _t('$paise paise', '$paise पैसे', '$paise paise');
    return paise == 0
        ? big
        : whole == 0
        ? small
        : '$big $small';
  }

  /// "24", or "24 kilo" for what is weighed.
  String counted(int value, String unit) => _isLoose(unit)
      ? _t('$value $unit', '$value ${_unit(unit)}', '$value $unit')
      : _t('$value', '$value पीस', '$value piece');

  /// What is known, said back: "10 rupees, 24."
  String sayBack({double? price, int? stock, String unit = ''}) => [
    if (price != null) rupees(price),
    if (stock != null) counted(stock, unit),
  ].join(', ');

  // Finishing -----------------------------------------------------------------

  String readyToSave(int count) => _t(
    count == 1 ? '1 product is ready' : '$count products are ready',
    '$count सामान तैयार हैं',
    '$count saamaan taiyaar hain',
  );
  String get nothingToSave => _t(
    'Nothing to save yet',
    'अभी सेव करने को कुछ नहीं है',
    'Abhi save karne ko kuch nahi hai',
  );
  String get worth => _t('Total value', 'कुल कीमत', 'Kul keemat');
  String get skippedCount => _t('Removed', 'हटाए गए', 'Hataye gaye');
  String get lookAgain => _t('See them again', 'फिर देखें', 'Phir dekhein');
  String get keptWhere => _t(
    'Where do you keep these?',
    'यह सामान कहाँ रखा है?',
    'Yeh saamaan kahan rakha hai?',
  );
  String gstFor(int count) => _t(
    'Add GST to $count ${count == 1 ? 'product' : 'products'}',
    '$count सामान पर GST लगाएँ',
    '$count saamaan par GST lagayein',
  );
  String get gstNote => _t(
    'Rates are from the government list of September 2025. Ask your accountant to check.',
    'रेट सितंबर 2025 की सरकारी लिस्ट से हैं। अपने अकाउंटेंट को दिखा लीजिए।',
    'Rate September 2025 ki sarkari list se hain. Apne accountant ko dikha lijiye.',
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
    count == 1 ? '1 product saved' : '$count products saved',
    '$count सामान सेव हो गए',
    '$count saamaan save ho gaye',
  );
  String get wellDone => _t(
    'Your products are in the app now.',
    'आपका सामान अब ऐप में है।',
    'Aapka saamaan ab app mein hai.',
  );
  String get savingOffline => _t(
    'The internet stopped. The rest is safe on this phone. Press save again when the internet is back.',
    'इंटरनेट रुक गया। बाकी सामान इसी फ़ोन में है। नेट आने पर फिर सेव दबाइए।',
    'Internet ruk gaya. Baaki saamaan isi phone mein hai. Net aane par phir save dabaiye.',
  );
  String get savingFailed => _t(
    'Some products did not save. Please try again.',
    'कुछ सामान सेव नहीं हुए। फिर से कीजिए।',
    'Kuch saamaan save nahi hue. Phir se kijiye.',
  );
  String get anotherShelf =>
      _t('Show another shelf', 'और शेल्फ दिखाएँ', 'Aur shelf dikhayein');
  String get seeProducts =>
      _t('See my products', 'मेरा सामान देखें', 'Mera saamaan dekhein');
  String get close => _t('Close', 'बंद करें', 'Band karein');
  String get back => _t('Back', 'पीछे', 'Peeche');
  String get leaveNote => _t(
    'Your list is safe. You can come back any time.',
    'आपकी लिस्ट यहीं है। कभी भी वापस आइए।',
    'Aapki list yahin hai. Kabhi bhi wapas aaiye.',
  );

  static String _plain(double value) => value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(2);

  /// "₹10", "₹12.50": paise only when there are some.
  String money(double value) => Money.short(symbol, value);

  /// "24", or "24 kg" for what is weighed.
  static String count(int value, String unit) =>
      unit.isEmpty || unit.toLowerCase() == 'pcs' ? '$value' : '$value $unit';
}
