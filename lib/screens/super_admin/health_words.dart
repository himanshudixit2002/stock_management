import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// One way to put something right.
class HealthRepair {
  const HealthRepair(
    this.what,
    this.label, {
    this.done = 'Put right',
    this.asks,
  });

  /// As the server calls it.
  final String what;
  final String label;
  final String done;

  /// The question before it, for one that takes something away.
  final String? asks;
}

/// What the server looks for, in words. It names each by an id
/// (`platform_checks.py`); a test compares the two lists.
class HealthWords {
  const HealthWords({
    required this.title,
    required this.means,
    required this.fine,
    required this.icon,
    this.color = AppTheme.warningColor,
    this.repairs = const [],
    this.of = HealthThing.other,
  });

  final String title;

  /// What it is like for the people it is about, and what to do.
  final String means;

  /// The same while nothing is wrong.
  final String fine;
  final IconData icon;
  final Color color;
  final List<HealthRepair> repairs;

  /// What the ids of the ones that were found belong to.
  final HealthThing of;

  static const all = {
    'account_without_record': HealthWords(
      title: 'Accounts without a record',
      means:
          'They can sign in, but the app knows nothing of them, and their '
          'email cannot sign up again. Write records, and they can open or '
          'join a shop. Or delete the accounts, and the emails are free.',
      fine: 'Every account has a record',
      icon: Icons.person_search_rounded,
      of: HealthThing.person,
      repairs: [
        HealthRepair(
          'account_without_record',
          'Write records',
          done: 'They can use the app now',
        ),
        HealthRepair(
          'account_without_record.delete',
          'Delete the accounts',
          done: 'The accounts are deleted',
          asks:
              'These people cannot sign in any more. Their emails can sign up '
              'again. It cannot be undone.',
        ),
      ],
    ),
    'record_without_account': HealthWords(
      title: 'Records nobody can sign in to',
      means:
          'The account is gone, and only the record is left. An owner stays: '
          'make somebody else the owner first.',
      fine: 'Every record has an account',
      icon: Icons.person_off_rounded,
      of: HealthThing.person,
      repairs: [
        HealthRepair(
          'record_without_account',
          'Delete the records',
          done: 'The records are deleted',
          asks:
              'Only the records go. What these people did stays in the books.',
        ),
      ],
    ),
    'company_gone': HealthWords(
      title: 'People in a company that is gone',
      means:
          'The app opens a company for them that does not exist. After this it '
          'asks them which one they want.',
      fine: 'Everybody\'s company is there',
      icon: Icons.wrong_location_rounded,
      color: AppTheme.dangerColor,
      of: HealthThing.person,
      repairs: [
        HealthRepair('company_gone', 'Free them', done: 'They are free'),
      ],
    ),
    'company_without_owner': HealthWords(
      title: 'Companies without an owner',
      means:
          'Nobody can change its people or its settings. Open it, and make one '
          'of its people the owner.',
      fine: 'Every company has an owner',
      icon: Icons.key_off_rounded,
      color: AppTheme.dangerColor,
      of: HealthThing.company,
    ),
    'same_code': HealthWords(
      title: 'Two companies with one shop code',
      means: 'Whoever types the code comes into the other company.',
      fine: 'Every shop code is there once',
      icon: Icons.content_copy_rounded,
      color: AppTheme.dangerColor,
      of: HealthThing.company,
      repairs: [
        HealthRepair(
          'same_code',
          'Give new codes',
          done: 'They have codes of their own',
        ),
      ],
    ),
    'code_not_in_index': HealthWords(
      title: 'Shop codes that do not work',
      means: 'Somebody types the code, and the app says there is no such shop.',
      fine: 'Every shop code works',
      icon: Icons.password_rounded,
      of: HealthThing.company,
      repairs: [
        HealthRepair(
          'code_not_in_index',
          'Make them work',
          done: 'The codes work',
        ),
      ],
    ),
    'code_to_nowhere': HealthWords(
      title: 'Shop codes that lead nowhere',
      means: 'The company is gone, and its code is still there.',
      fine: 'No code leads nowhere',
      icon: Icons.link_off_rounded,
      color: AppTheme.infoColor,
      repairs: [
        HealthRepair('code_to_nowhere', 'Delete them', done: 'They are gone'),
      ],
    ),
    'key_to_nowhere': HealthWords(
      title: 'Keys that open nothing',
      means: 'The shop that gave them is gone.',
      fine: 'Every key opens its shop',
      icon: Icons.key_off_rounded,
      color: AppTheme.infoColor,
      repairs: [
        HealthRepair('key_to_nowhere', 'Delete them', done: 'They are gone'),
      ],
    ),
    'leftovers': HealthWords(
      title: 'Left over from deleted companies',
      means: 'The company is gone, and some of its records are still stored.',
      fine: 'Nothing is left over',
      icon: Icons.cleaning_services_rounded,
      color: AppTheme.infoColor,
      repairs: [
        HealthRepair(
          'leftovers',
          'Delete the rest',
          done: 'The rest is gone',
          asks: 'The company itself is gone already. Nobody can see these.',
        ),
      ],
    ),
    'half_erased': HealthWords(
      title: 'Companies that are half deleted',
      means: 'Deleting them forever broke off in the middle.',
      fine: 'No company is half deleted',
      icon: Icons.delete_sweep_rounded,
      of: HealthThing.company,
      repairs: [
        HealthRepair(
          'half_erased',
          'Finish deleting',
          done: 'They are gone',
          asks: 'What is left of them goes too. It cannot be undone.',
        ),
      ],
    ),
  };

  /// For something a newer server finds and this app has no words for.
  static HealthWords of_(String id) =>
      all[id] ??
      HealthWords(
        title: id,
        means: 'This version of the app does not know it. Load it again.',
        fine: id,
        icon: Icons.help_rounded,
      );
}

enum HealthThing { person, company, other }
