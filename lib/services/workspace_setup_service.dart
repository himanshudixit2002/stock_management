import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/workspace_setup_plan.dart';
import 'ai_backend.dart';
import 'business_description_reader.dart';

/// Turns an owner's description into a proposed setup.
///
/// Asks the assistant first. If it is slow, down or out of reach, the same
/// words are read on the device instead, so setup never ends in an error
/// screen. [WorkspaceSetupPlan.source] says which one answered.
class WorkspaceSetupService {
  WorkspaceSetupService({
    http.Client? client,
    Future<Map<String, String>> Function()? headers,
  }) : _client = client ?? http.Client(),
       _headers = headers ?? AiBackend.headers;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  /// A little over the backend's own limit, so its answer wins the race.
  static const Duration timeout = Duration(seconds: 22);

  /// Wakes the assistant while the owner is still typing. The backend scales
  /// to nothing when idle, and starting it is most of the first wait.
  void wake() {
    unawaited(
      _client
          .get(Uri.parse('${AiBackend.baseUrl}/health'))
          .timeout(timeout)
          .then<void>((_) {}, onError: (_) {}),
    );
  }

  Future<WorkspaceSetupPlan> propose(
    String description, {
    String businessName = '',
  }) async {
    final local = readBusinessDescription(
      description,
      businessName: businessName,
    );
    if (description.trim().length < 3) return local;
    try {
      final response = await _client
          .post(
            Uri.parse('${AiBackend.baseUrl}/api/setup/plan'),
            headers: await _headers(),
            body: jsonEncode({
              'description': description.trim(),
              'business_name': businessName.trim(),
            }),
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        debugPrint('Workspace setup: assistant said ${response.statusCode}');
        return local;
      }
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is! Map<String, dynamic>) return local;
      final plan = WorkspaceSetupPlan.fromAi(json);
      // The device reads numbers exactly, so it fills what the reply missed.
      return plan.copyWith(details: _merge(plan.details, local.details));
    } catch (e) {
      debugPrint('Workspace setup: assistant unreachable: $e');
      return local;
    }
  }

  static SetupDetails _merge(SetupDetails a, SetupDetails b) {
    String first(String x, String y) => x.isNotEmpty ? x : y;
    return SetupDetails(
      businessName: first(a.businessName, b.businessName),
      ownerName: a.ownerName,
      phone: first(a.phone, b.phone),
      email: first(a.email, b.email),
      address: a.address,
      state: first(a.state, b.state),
      gstin: first(a.gstin, b.gstin),
      upiId: first(a.upiId, b.upiId),
    );
  }

  void dispose() => _client.close();
}
