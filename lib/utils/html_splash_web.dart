import 'package:web/web.dart' as web;

/// Dismisses the inline splash in [web/index.html] (idempotent).
void hideHtmlLoadingSplash() {
  web.window.dispatchEvent(web.Event('stockmgmt-hide-html-splash'));
}

/// Replaces the browser URL hash without adding a history entry so popping
/// back to the root shell clears stale hashes like `#/register` or `#/customers`.
void syncWebUrlHash(String routeName) {
  final target = routeName.startsWith('/') ? '#$routeName' : '#/$routeName';
  if (web.window.location.hash == target) return;
  web.window.history.replaceState(
    null,
    '',
    '${web.window.location.pathname}${web.window.location.search}$target',
  );
}
