import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/router/admin_router.dart';
import '../../../providers/admin/admin_auth_provider.dart';
import '../../../providers/admin/admin_user_detail_provider.dart';
import '../../../widgets/common/app_snack_bar.dart';
import 'client_erase.dart';

/// Says once, on whichever console page is in front, how an erase ended whose
/// session was over before its answer
/// ([AdminUserDetailProvider.takeLateErase];
/// docs/design/admin-clients-page-erase.md §2.9, « Told later »).
///
/// Every page of the console holds one, in its `AdminScaffold`. The one in
/// front speaks, once somebody is signed in; with a dialog open, it waits for
/// the dialog to go: a bar under a modal is neither seen nor heard.
class AdminLateEraseNotice extends StatelessWidget {
  const AdminLateEraseNotice({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // `?`: a screen pumped alone has neither.
    final store = context.watch<AdminUserDetailProvider?>();
    final signedIn =
        context.watch<AdminAuthProvider?>()?.isAuthenticated ?? false;
    if (store != null && signedIn && isPageInFront(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final late = store.takeLateErase();
        if (late == null) return;
        final (message, kind) = lateEraseBar(late.result);
        AppSnackBar.show(context, message, kind: kind);
      });
    }
    return child;
  }
}
