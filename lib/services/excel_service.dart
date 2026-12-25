import 'file_helper.dart' as file_helper;

/// A file, ready to be saved or sent.
class ExportResult {
  final String fileName;
  final List<int> bytes;
  ExportResult(this.fileName, this.bytes);
}

/// What every file that goes out has in common. The lists of the shop are made
/// in `lists/list_files.dart`, and read in `lists/list_reader.dart`.
class ExcelService {
  /// Puts an apostrophe before a text that starts like a formula, so that Excel
  /// and Google Sheets show it and do not run it. For CSV: in an Excel file a text
  /// is never run.
  static String neutralizeFormula(String value) {
    if (value.isEmpty) return value;
    const triggers = {'=', '+', '-', '@', '\t', '\r'};
    return triggers.contains(value[0]) ? "'$value" : value;
  }

  Future<void> saveAndShare(ExportResult result) async {
    await file_helper.saveAndShareFile(result.fileName, result.bytes);
  }
}
