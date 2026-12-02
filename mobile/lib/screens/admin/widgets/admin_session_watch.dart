import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../providers/admin/admin_auth_provider.dart';

/// Checks, whenever the admin comes back to this tab, that the session is
/// still there ([AdminAuthProvider.recheck]): the tabs of one browser share
/// it, and « Déconnexion » in another left this one open on what it showed.
/// Design: docs/design/backend-session-end.md §17.
class AdminSessionWatch extends StatefulWidget {
  const AdminSessionWatch({super.key, required this.child});

  final Widget child;

  @override
  State<AdminSessionWatch> createState() => _AdminSessionWatchState();
}

class _AdminSessionWatchState extends State<AdminSessionWatch> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AdminAuthProvider>();
    _lifecycle = AppLifecycleListener(onResume: auth.recheck);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
