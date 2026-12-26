import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/company_plan_model.dart';
import 'platform_log.dart';

/// Reads and writes the platform's tier catalog.
///
/// The tiers used to be `const` in [PlanCatalog], so changing a price meant a
/// code change and a redeploy. They now live in a root `plans` collection that
/// the platform console edits; the compiled tiers remain as the seed and the
/// offline fallback.
///
/// `plans` is world-readable in the security rules — a price list is public
/// information, and the signed-out register screen needs it — and writable only
/// by a platform admin.
class PlanCatalogService {
  PlanCatalogService({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  /// Resolved lazily so a subclass can be constructed in a test without
  /// Firebase being initialised.
  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _plans =>
      _firestore.collection('plans');

  /// Every tier, live.
  ///
  /// A document that cannot be parsed is skipped rather than allowed to throw:
  /// one bad edit in the console must not take the catalog offline for every
  /// tenant.
  Stream<List<PlanDefinition>> watchPlans() {
    return _plans.snapshots().map((snap) {
      final out = <PlanDefinition>[];
      for (final doc in snap.docs) {
        try {
          out.add(PlanDefinition.fromMap(doc.data(), doc.id));
        } catch (_) {
          // Skip the malformed tier, keep the rest.
        }
      }
      return out;
    });
  }

  Future<List<PlanDefinition>> fetchPlans() async {
    final snap = await _plans.get();
    final out = <PlanDefinition>[];
    for (final doc in snap.docs) {
      try {
        out.add(PlanDefinition.fromMap(doc.data(), doc.id));
      } catch (_) {
        // As above.
      }
    }
    return out;
  }

  /// Writes [change] and its line in the platform's log as one step.
  Future<void> _logged(
    PlatformActor actor,
    void Function(WriteBatch batch) change, {
    required String action,
    required String planId,
    String name = '',
    PlanDefinition? before,
    PlanDefinition? after,
  }) => PlatformLog(actor, firestore: _firestore).write(
    change,
    action: action,
    targetType: 'plan',
    targetId: planId,
    targetName: name,
    before: before?.toMap(),
    after: after?.toMap(),
  );

  /// Creates or updates one tier. [before] is what it was, for the log.
  Future<void> savePlan(
    PlanDefinition plan, {
    required PlatformActor actor,
    PlanDefinition? before,
  }) => _logged(
    actor,
    (batch) => batch.set(_plans.doc(plan.id), plan.toMap()),
    action: before == null ? 'catalog.new' : 'catalog.save',
    planId: plan.id,
    name: plan.label,
    before: before,
    after: plan,
  );

  /// Removes a tier outright.
  ///
  /// Prefer archiving: companies that are still on it get the one of that id
  /// that comes with the app, or MAX ([PlanCatalog.byId]).
  Future<void> deletePlan(
    PlanDefinition plan, {
    required PlatformActor actor,
  }) => _logged(
    actor,
    (batch) => batch.delete(_plans.doc(plan.id)),
    action: 'catalog.delete',
    planId: plan.id,
    name: plan.label,
    before: plan,
  );

  /// Writes the compiled tiers if the collection is empty.
  ///
  /// Idempotent, and never overwrites an edited catalog — it only fills in a
  /// database that has never had one.
  Future<bool> seedIfEmpty({required PlatformActor actor}) async {
    final snap = await _plans.limit(1).get();
    if (snap.docs.isNotEmpty) return false;
    await _logged(
      actor,
      (batch) {
        for (final (i, plan) in PlanCatalog.seedDefaults.indexed) {
          batch.set(_plans.doc(plan.id), plan.copyWith(sortOrder: i).toMap());
        }
      },
      action: 'catalog.publish',
      planId: 'all',
    );
    return true;
  }
}
