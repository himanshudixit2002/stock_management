/// Keeps nothing.
class VoiceFiles {
  Future<String?> read(String name) async => null;
  Future<void> write(String name, String text) async {}
  Future<void> clear() async {}
}
