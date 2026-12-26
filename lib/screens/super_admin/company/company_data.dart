import '../../../services/super_admin_service.dart';
import '../console_data.dart';

/// What the page of one company shows. Each part begins to load when somebody
/// first looks at it.
class CompanyData {
  CompanyData(this._service, this.id);

  final SuperAdminService _service;
  final String id;

  late final Live<List<Map<String, dynamic>>> members = Live(
    () => _service.watchCompanyUsers(id),
    fallback: 'Could not load its people.',
  );
  late final Live<List<Map<String, dynamic>>> roles = Live(
    () => _service.watchCompanyRoles(id),
    fallback: 'Could not load its jobs.',
  );

  /// As it is stored, with its settings.
  late final Live<Map<String, dynamic>> document = Live(
    () => _service
        .watchCompanyDocument(id)
        .map((data) => data ?? const <String, dynamic>{}),
    fallback: 'Could not load its settings.',
  );

  /// The numbers its next papers get. Empty while it has made none.
  late final Live<Map<String, dynamic>> billCounters = Live(
    () => _service
        .watchBillCounters(id)
        .map((data) => data ?? const <String, dynamic>{}),
    fallback: 'Could not load its next bill.',
  );

  /// By the name of the collection. Null could not be counted.
  late final Asked<Map<String, int?>> counts = Asked(
    () => _service.collectionCounts(id),
    fallback: 'Could not count what it has.',
  );

  void dispose() {
    for (final one in [members, roles, document, billCounters]) {
      one.dispose();
    }
    counts.dispose();
  }
}
