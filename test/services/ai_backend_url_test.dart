import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/ai_backend.dart';

void main() {
  test('AI backend URL keeps the Cloud Run default without a dart-define', () {
    expect(
      AiBackend.baseUrl,
      'https://rag-backend-647731796550.asia-south1.run.app',
    );
  });
}
