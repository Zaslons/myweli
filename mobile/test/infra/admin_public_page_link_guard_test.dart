import 'package:flutter_test/flutter_test.dart';

import '../support/pro_closure.dart';

/// The salon's page of the admin console links to that salon's public page
/// (docs/design/admin-salon-page-offer-payment.md §2.5): a page of our site
/// that is on no list of the pages a store app may open
/// (`web/lib/storeLinkedPages.ts`).
///
/// It may, because the console is a website of its own and ships in no store
/// binary. `web/tests/store-linked-pages.test.tsx` reads all of `lib/` and
/// lets this one file through by name; this is what keeps that name true. A
/// file that says `siteBaseUrl` inside a store app's closure also fails
/// `consumer_site_links_test.dart` or `pro_site_links_test.dart`.
void main() {
  const page = 'lib/screens/admin/admin_provider_detail_screen.dart';

  test(
    'the console reaches the salon’s page, and the page builds the link',
    () {
      final console = proClosure('lib/main_admin.dart');
      expect(console.keys, contains(page));
      expect(console[page], contains('siteBaseUrl'));
    },
  );

  for (final entry in [
    'lib/main.dart',
    'lib/main_pro.dart',
    'lib/main_pro_android.dart',
  ]) {
    test('$entry does not reach it', () {
      final app = proClosure(entry);
      // A closure that read nothing would not hold it either.
      expect(app.keys, contains('lib/core/config/app_config.dart'));
      expect(app.keys, isNot(contains(page)));
    });
  }
}
