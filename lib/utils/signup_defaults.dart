/// Defaults used when a new owner signs up with only email and password.
///
/// Extra profile fields (owner name, phone, GST, address) are collected later
/// from the getting-started checklist and Settings, so signup itself stays
/// unblocked.
const String kDefaultSignupCompanyName = 'My Shop';

/// Owner display name: the typed name, otherwise the email local-part.
String signupDisplayName({required String email, String name = ''}) {
  final trimmed = name.trim();
  if (trimmed.isNotEmpty) return trimmed;
  final local = email.trim().split('@').first.trim();
  if (local.isEmpty) return 'Shop owner';
  return local;
}

/// Workspace name: the typed business name, otherwise [kDefaultSignupCompanyName].
String signupCompanyName(String companyName) {
  final trimmed = companyName.trim();
  return trimmed.isEmpty ? kDefaultSignupCompanyName : trimmed;
}
