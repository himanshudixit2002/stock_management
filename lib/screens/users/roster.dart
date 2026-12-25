import 'dart:async';

import '../../models/person_rights.dart';
import '../../models/role_model.dart';
import '../../models/user_model.dart';
import '../../models/workspace_member_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/person_key.dart';

/// Somebody who works in the shop: with it open, or with another shop open right
/// now and free to come back.
class Person {
  const Person({this.user, this.member});

  /// Their own record. It can only be read while they have this shop open.
  final UserModel? user;
  final WorkspaceMember? member;

  bool get isHere => user != null;
  String get uid => user?.uid ?? member!.uid;
  String get name => (user?.name ?? member!.displayName).trim();
  String get email => user?.email ?? member!.email;

  /// "Key KX7M 2QPA", or their email.
  String get signsInWith => PersonKey.signInWords(email);
  bool get hasKey => PersonKey.isKey(email);
  DateTime? get since => user?.createdAt;
  String get phone => user?.phone ?? '';
  String get role => user?.role ?? member!.role;

  /// The oldest records name only the role. A ready role has that name as its id.
  String get roleId => switch (user?.roleId ?? member!.roleId) {
    '' => role,
    final id => id,
  };

  PersonRights rights(RoleModel? Function(String roleId) roleById) =>
      switch (user) {
        final user? => PersonRights.of(user, roleById),
        null => PersonRights.ofRole(roleId, roleById),
      };
}

/// Everybody in the shop: the accounts that have it open, together with the
/// member docs.
///
/// An account can only be read here while it has this shop open, so somebody who
/// looks at another shop would be missing, and could still come back at any time.
/// The member docs are the only way to see, and remove, them.
class Roster {
  const Roster(this.people);

  final List<Person> people;

  Person? byUid(String uid) =>
      people.where((person) => person.uid == uid).firstOrNull;

  /// The accounts drive the stream, and its errors. Without the member docs only
  /// the ones who are elsewhere are missing.
  static Stream<Roster> of(AuthProvider auth) {
    // Broadcast, because a page can be taken away and come back while it holds
    // on to this.
    late final StreamController<Roster> controller;
    StreamSubscription<List<UserModel>>? usersSub;
    StreamSubscription<List<WorkspaceMember>>? membersSub;
    List<UserModel>? users;
    var members = const <WorkspaceMember>[];
    void emit() {
      final here = users;
      if (here == null) return;
      final byUid = {for (final member in members) member.uid: member};
      final uids = {for (final user in here) user.uid};
      controller.add(
        Roster([
          for (final user in here) Person(user: user, member: byUid[user.uid]),
          for (final member in members)
            if (!uids.contains(member.uid)) Person(member: member),
        ]),
      );
    }

    controller = StreamController<Roster>.broadcast(
      onListen: () {
        usersSub = auth.getAllUsers().listen((u) {
          users = u;
          emit();
        }, onError: controller.addError);
        membersSub = auth.getWorkspaceMembers().listen((m) {
          members = m;
          emit();
        }, onError: (Object _) {});
      },
      onCancel: () async {
        await usersSub?.cancel();
        await membersSub?.cancel();
      },
    );
    return controller.stream;
  }
}
