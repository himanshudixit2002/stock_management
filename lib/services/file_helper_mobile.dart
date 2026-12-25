import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<void> saveAndShareFile(String fileName, List<int> bytes) async {
  final directory = await getApplicationDocumentsDirectory();
  final filePath = '${directory.path}/$fileName';
  final file = File(filePath);
  await file.writeAsBytes(bytes);
  // Without words of our own: they would stand under a bill for a customer.
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(filePath, mimeType: _kindOf(fileName))],
      subject: fileName.replaceFirst(RegExp(r'\.[a-z]+$'), ''),
    ),
  );
}

/// Asks where to, and puts the file there. False when they closed the question.
Future<bool> saveFile(String fileName, List<int> bytes) async =>
    await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List.fromList(bytes),
      mimeType: _kindOf(fileName) ?? 'application/octet-stream',
    ) !=
    null;

/// By this other apps know what they can do with a file.
String? _kindOf(String fileName) => switch (fileName.split('.').last) {
  'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'csv' => 'text/csv',
  'pdf' => 'application/pdf',
  'png' => 'image/png',
  _ => null,
};

Future<Uint8List> readFileBytes(String path) async {
  final file = File(path);
  return await file.readAsBytes();
}
