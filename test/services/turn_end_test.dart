import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/turn_end.dart';

void main() {
  int ms(String words, {bool whole = false, bool careful = false}) =>
      waitAfter(words, whole: whole, careful: careful).inMilliseconds;

  test('somebody who has not begun gets time to think', () {
    expect(ms(''), 5000);
    expect(ms('  '), 5000);
  });

  test('a finished sentence is answered soon', () {
    for (final said in [
      'kya khatam ho raha hai',
      'aaj kitna bika',
      'Sharma ka hisaab dikhao',
      'maggi kitne bache hain',
      'क्या खत्म हो रहा है',
      'आज कितना बिका?',
      'शर्मा जी को मैसेज भेजो',
      '20 maggi add karo',
      '20 maggi add kar do',
      'मैगी जोड़ दो',
      'maggi hai kya',
      'kal kitne customer the',
      'कल कितने कस्टमर थे',
      'mujhe batao agar stock kam hai',
      'jo khatam ho raha hai uska order banao',
      'agar kam hai to order karo',
      'wo dikhao jo khatam ho raha hai',
      'low stock please',
      'Sharma ne 500 diye',
      'शर्मा ने पांच सौ दिए',
      'naya bill banao',
      'galti se bola 300 the',
      'Gupta ko message bhejo payment ke liye',
    ]) {
      expect(ms(said), 600, reason: said);
    }
  });

  test('a question may end on a small word', () {
    for (final said in [
      'what am I running out of',
      'who do I owe money to',
      'how much money came in',
      'what should I do',
      'GST ka matlab',
      'जीएसटी का मतलब',
      'kitna udhaar hai Sharma ka',
      'message bhej do Sharma ko',
      'kitna maal hai dukaan mein',
      '20 tablets came in',
      // What about him? Asked after the last answer, it is all of it.
      'aur Sharma ka',
      'और शर्मा का',
      'ok aur cerelac ka',
    ]) {
      expect(ms(said), 1000, reason: said);
    }
    // "Kitne ka maal bika" goes on, "yeh kitne ka" does not.
    for (final said in ['yeh kitne ka', 'यह कितने का', 'yeh kis ka']) {
      expect(ms(said), 1300, reason: said);
    }
  });

  test('whoever is in the middle of something is not cut off', () {
    for (final said in [
      'maggi aur',
      '20 packet lekin',
      'sharma ka',
      'मैगी और',
      'शर्मा जी को',
      'add twenty packets of',
      'show me the',
      'what did I sell and',
      'Sharma ne',
      'शर्मा ने',
      'maggi add karo aur Sharma ka',
      'Sharma ke liye',
      'शर्मा के लिए',
      'agar stock kam ho to',
    ]) {
      expect(ms(said), 2200, reason: said);
      expect(ms(said, whole: true), 2200, reason: said);
    }
  });

  test('half a sentence is no sentence, though it ends like one', () {
    for (final said in [
      'agar stock kam hai',
      'अगर स्टॉक कम है',
      'jo khatam ho raha hai',
      'jab maal aaya tha',
      'jitna bacha hai',
      'if the milk is low',
      // Where? Or what about it.
      'godown mein',
      'Sharma se',
      'काउंटर पर',
      // Two of them, and not "kar do".
      'maggi do',
      'मैगी दो',
    ]) {
      expect(ms(said), 1300, reason: said);
    }
    for (final said in [
      'Sharma ji',
      'शर्मा जी',
      'Rahul bhai',
      'aaj kitna',
      'आज कितना',
      'aaj kya',
      'Sharma ka hisaab kab',
    ]) {
      expect(ms(said), 1000, reason: said);
    }
  });

  test('some words only open what is to come', () {
    for (final said in [
      'mujhe batao',
      'मुझे बताओ',
      'ek kaam karo',
      'theek hai',
      'accha suno',
      'show me',
      'can you tell me',
    ]) {
      expect(ms(said), 2200, reason: said);
    }
    expect(ms('theek hai', whole: true), 350, reason: 'a yes to her question');
    expect(ms('Sharma ka hisaab batao'), 600);
  });

  test('after a number there may come more of it', () {
    for (final said in ['maggi bees', '98200', 'das', 'दाम दस', 'add 20']) {
      expect(ms(said), 1300, reason: said);
    }
  });

  test('a plain yes is answered at once, and a no nearly', () {
    expect(ms('haan', whole: true), 350);
    expect(ms('हाँ जी', whole: true), 350);
    expect(ms('nahi', whole: true), 800);
    expect(ms('नहीं', whole: true), 800);
  });

  test('a yes that changes the stock is heard to the end', () {
    expect(ms('haan', whole: true, careful: true), 1300);
    expect(ms('haan lekin', careful: true), 2200);
  });

  test('anything else gets a second', () {
    expect(ms('parle g'), 1000);
    expect(ms('low stock'), 1000);
  });
}
