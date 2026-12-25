import 'package:firebase_auth/firebase_auth.dart';
import 'database_service.dart';
import 'device_id.dart';

class AiBackend {
  static const String baseUrl = String.fromEnvironment(
    'AI_BACKEND_URL',
    defaultValue: 'https://rag-backend-647731796550.asia-south1.run.app',
  );

  static Future<Map<String, String>> headers() async {
    final companyId = DatabaseService().companyId;
    if (companyId.isEmpty) {
      throw StateError('Workspace not ready: companyId is missing.');
    }

    final user = FirebaseAuth.instance.currentUser;
    final idToken = user != null ? await user.getIdToken() : null;

    return headersFor(companyId, idToken, deviceId: await DeviceId.get());
  }

  /// The names here are the server's, not wording: `rag_backend/main.py` turns
  /// away any request with a header it does not list.
  static Map<String, String> headersFor(
    String companyId,
    String? idToken, {
    String deviceId = '',
  }) => {
    'Content-Type': 'application/json',
    'x-company-id': companyId,
    if (deviceId.isNotEmpty) 'x-device-id': deviceId,
    if (idToken != null) 'Authorization': 'Bearer $idToken',
  };
}
