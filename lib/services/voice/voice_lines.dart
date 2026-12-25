import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../nova_voices.dart';
import 'voice_files.dart';
import 'voice_piece.dart';

/// Asks the server for [lines] in her voice, and gives back its rows.
typedef AskForVoice =
    Stream<Map<String, dynamic>> Function(List<NovaSpeech> lines);

/// The lines she has said or is about to say.
///
/// What is asked for twice is there at once the second time. Lines that are the
/// same in every shop also stay on the device, so a question of the setup talk
/// is heard at once and without internet from the second time on. What a shop's
/// own sums and names sound like is kept nowhere.
class VoiceLines {
  VoiceLines({required AskForVoice ask, VoiceFiles? files})
    : _ask = ask,
      _files = files ?? VoiceFiles();

  final AskForVoice _ask;
  final VoiceFiles _files;
  final Map<String, VoiceTake> _takes = {};

  /// Enough for a long talk, and a few megabytes.
  static const _most = 80;

  /// The server takes no more at a time.
  static const _together = 12;

  static String _key(NovaSpeech line) => '${line.lang}|${line.text}';

  /// [lines] in her voice, each on its way if it was not here already.
  List<VoiceTake> take(List<NovaSpeech> lines) {
    final missing = <NovaSpeech, VoiceTake>{};
    final out = [
      for (final line in lines)
        _takes[_key(line)] =
            _takes.remove(_key(line)) ?? (missing[line] = VoiceTake()),
    ];
    while (_takes.length > _most) {
      _takes.remove(_takes.keys.first);
    }
    final all = missing.entries.toList();
    for (var at = 0; at < all.length; at += _together) {
      unawaited(_load(all.skip(at).take(_together).toList()));
    }
    return out;
  }

  Future<void> _load(List<MapEntry<NovaSpeech, VoiceTake>> missing) async {
    final wanted = <MapEntry<NovaSpeech, VoiceTake>>[];
    for (final MapEntry(key: line, value: take) in missing) {
      final kept = line.same ? await _kept(line) : null;
      if (kept == null) {
        wanted.add(MapEntry(line, take));
      } else {
        kept.forEach(take.add);
        take.close();
      }
    }
    if (wanted.isEmpty) return;
    var why = VoiceQuiet.offline;
    try {
      final rows = _ask([for (final w in wanted) w.key]);
      await for (final row in rows.timeout(const Duration(seconds: 15))) {
        if (row['voice'] case final String voice) await _isNow(voice);
        if (row['quiet'] case final reason?) {
          why = VoiceQuiet.of(reason);
          break;
        }
        final at = row['line'];
        if (at is! int || at < 0 || at >= wanted.length) continue;
        final MapEntry(key: line, value: take) = wanted[at];
        if (row['sound'] is String) take.add(VoicePiece.fromJson(row));
        if (row['end'] == true) {
          take.close();
          if (line.same) unawaited(_keep(line, take));
        }
      }
    } catch (e) {
      debugPrint('Nova has no voice: ${e.runtimeType}');
    }
    for (final MapEntry(key: line, value: take) in wanted) {
      if (take.isOver) continue;
      // The next time is a new try.
      if (identical(_takes[_key(line)], take)) _takes.remove(_key(line));
      take.close(why);
    }
  }

  // ---------------------------------------------------------------------------
  // On the device
  // ---------------------------------------------------------------------------

  static const _voiceFile = 'voice';

  Future<List<VoicePiece>?> _kept(NovaSpeech line) async {
    try {
      final text = await _files.read(_name(line));
      if (text == null) return null;
      final json = jsonDecode(text) as Map<String, dynamic>;
      if (json['line'] != _key(line)) return null;
      return [
        for (final piece in json['pieces'] as List)
          VoicePiece.fromJson(piece as Map<String, dynamic>),
      ];
    } catch (_) {
      return null; // Nothing is kept here, or it is broken: she says it anew.
    }
  }

  Future<void> _keep(NovaSpeech line, VoiceTake take) async {
    if (take.pieces.isEmpty) return;
    try {
      await _files.write(
        _name(line),
        jsonEncode({'line': _key(line), 'pieces': take.pieces}),
      );
    } catch (_) {
      // Full, or not allowed. She still speaks.
    }
  }

  String? _voice;

  /// The voice the server speaks with. Lines kept from another one are thrown
  /// away: she must not sound like somebody else for half a talk.
  Future<void> _isNow(String voice) async {
    if (_voice == voice) return;
    _voice = voice;
    try {
      if (await _files.read(_voiceFile) == voice) return;
      await _files.clear();
      await _files.write(_voiceFile, voice);
    } catch (_) {
      // Nothing is kept here.
    }
    _takes.removeWhere((_, take) => take.isOver);
  }

  /// A short name for a file. The line itself is in it, so two that share a name
  /// are told apart.
  static String _name(NovaSpeech line) {
    var a = 7, b = 11;
    for (final unit in _key(line).codeUnits) {
      // Small enough to be the same number in a browser.
      a = (a * 31 + unit) % 4294967291;
      b = (b * 131 + unit) % 4294967279;
    }
    return '${a.toRadixString(16)}-${b.toRadixString(16)}';
  }
}
