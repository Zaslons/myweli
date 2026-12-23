import 'package:flutter/material.dart';

import '../../../core/constants/failure_messages.dart';
import '../../../core/forms/field_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../core/utils/pop_own_route.dart';
import '../../../core/utils/status_labels.dart';
import '../../../core/utils/validators.dart';
import '../../../models/admin_client.dart';
import '../../../services/admin/admin_response.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/form_dialog.dart';
import '../../../widgets/common/inline_feedback.dart';
import '../../../widgets/common/reveal_when_shown.dart';
import 'account_lookup_dialog.dart';
import 'admin_owner_contact.dart';
import 'status_chip.dart';

/// Asks the server for the client account behind one address
/// (`AdminUsersProvider.findClient`).
typedef ClientLookupCall =
    Future<AdminResponse<AdminClientLookup>> Function(String email);

List<String> _marks(AdminClientLookup found) =>
    adminOwnerMarks(email: found.email, reviewAccount: found.reviewAccount);

String _emailState(AdminClientLookup found) => found.emailVerified
    ? ClientLabels.emailVerified
    : ClientLabels.emailNotVerified;

/// What a screen reader hears of the account found: the address, its marks,
/// its state, the account's status and its day. A status this build does not
/// know is not said.
String clientLookupSentence(AdminClientLookup found) => [
  found.email,
  ..._marks(found),
  _emailState(found),
  ?StatusLabels.ofRaw(found.status),
  lookupCreatedOn(found.createdAt),
].map((part) => '$part.').join(' ');

/// « Trouver par e-mail » on the clients' list
/// (docs/design/admin-clients-page-erase.md §2.3): the client account behind
/// one exact address, sent in the BODY of `POST /admin/users/lookup` and
/// never in a web address.
///
/// The Pro lookup's rules (`showAccountLookupDialog`, which says why): it
/// never closes on « Rechercher »; its address is checked on submit, then on
/// each edit once a fault shows; what it says never belongs to another
/// address than the one in the field; a failure is worded by its code; the
/// address typed and the account found die with it.
///
/// | Outcome | In the dialog | Focus |
/// |---|---|---|
/// | nothing typed, not an address, or refused by the server | under the field | the field |
/// | found | the result, announced | the result |
/// | none | [ClientLabels.lookupNone], as information | the field |
/// | a server without the route | [ClientLabels.lookupOlderServer] | the field |
/// | no connection / anything else | [kNoConnectionMessage] / [kGenericErrorMessage] | the field |
///
/// [onOpenClient] is the list's way to a client's page: the dialog closes
/// itself first, then calls it.
Future<void> showClientLookupDialog(
  BuildContext context, {
  required ValueChanged<ClientId> onOpenClient,
  required ClientLookupCall find,
}) async {
  // So that `onSubmit` reaches the field's state: the frame is the shared
  // dialog's, the field and what it found are this file's.
  final key = GlobalKey<_ClientLookupFieldsState>();
  await showFormDialog(
    context: context,
    title: ClientLabels.lookupTitle,
    submitLabel: kLookupSubmit,
    cancelLabel: kLookupClose,
    child: _ClientLookupFields(
      key: key,
      find: find,
      onOpenClient: onOpenClient,
    ),
    onSubmit: () async {
      await key.currentState?.search();
      return false;
    },
  );
}

class _ClientLookupFields extends StatefulWidget {
  const _ClientLookupFields({
    super.key,
    required this.find,
    required this.onOpenClient,
  });

  final ClientLookupCall find;
  final ValueChanged<ClientId> onOpenClient;

  @override
  State<_ClientLookupFields> createState() => _ClientLookupFieldsState();
}

class _ClientLookupFieldsState extends State<_ClientLookupFields> {
  static const _field = 'email';

  final _email = TextEditingController();
  final _emailFocus = FocusNode(debugLabel: 'adresse du compte client');

  /// The result's own node: it takes the focus when an account is found, and
  /// Tab goes on from it to « Ouvrir la fiche ». No Tab stop itself.
  final _resultFocus = FocusNode(
    debugLabel: 'compte client trouvé',
    skipTraversal: true,
  );
  final _resultBlock = GlobalKey();

  late final _errors = FieldErrors({_field: Validators.email});
  late final Map<String, FocusNode> _nodes = {_field: _emailFocus};

  /// The address the lines under the field answer for; null when nothing is
  /// said.
  String? _answeredFor;
  AdminClientLookup? _found;
  String? _message;
  SnackKind _messageKind = SnackKind.error;

  @override
  void dispose() {
    _email.dispose();
    _emailFocus.dispose();
    _resultFocus.dispose();
    super.dispose();
  }

  void _forget() {
    _answeredFor = null;
    _found = null;
    _message = null;
  }

  void _typed(String text) => setState(() {
    _errors.revalidate(_field, text);
    if (text.trim() != _answeredFor) _forget();
  });

  /// « Rechercher », or Enter in the field.
  Future<void> search() async {
    final valid = _errors.validate({_field: _email.text});
    setState(_forget);
    if (!valid) {
      focusFirstError(_errors, _nodes);
      return;
    }
    final address = _email.text.trim();
    AdminResponse<AdminClientLookup> res;
    try {
      res = await widget.find(address);
    } catch (_) {
      // The call itself threw: the stored session could not be read.
      res = AdminResponse.failure(kGenericErrorMessage);
    }
    if (!mounted) return;
    // The field holds another address: the answer is for nothing on screen.
    // The focus still goes back to the field, which an Enter dropped while
    // the search was out had taken it from.
    if (_email.text.trim() != address) {
      _emailFocus.requestFocus();
      return;
    }
    final found = res.data;
    if (res.success && found != null) {
      setState(() {
        _answeredFor = address;
        _found = found;
      });
      _focusResult();
      return;
    }
    setState(() {
      _answeredFor = address;
      _messageKind = SnackKind.error;
      switch (AdminClientLookupFailure.ofCode(res.code)) {
        case AdminClientLookupFailure.invalidInput:
          _errors.set(_field, Validators.emailInvalid);
        case AdminClientLookupFailure.notFound:
          // Nothing failed: the answer is « none ».
          _message = ClientLabels.lookupNone;
          _messageKind = SnackKind.info;
        case AdminClientLookupFailure.olderServer:
          _message = ClientLabels.lookupOlderServer;
        case AdminClientLookupFailure.noConnection:
          _message = kNoConnectionMessage;
        case AdminClientLookupFailure.other:
          _message = kGenericErrorMessage;
      }
    });
    // Enter took the focus out of the field, and the button pressed was
    // disabled under it.
    _emailFocus.requestFocus();
  }

  /// The block is in the tree the frame after: then it takes the focus and is
  /// brought into view, its button included.
  void _focusResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _found == null) return;
      _resultFocus.requestFocus();
      final block = _resultBlock.currentContext;
      if (block != null) Scrollable.ensureVisible(block);
    });
  }

  /// The dialog closes, then the page opens: over the list, never over a
  /// dialog that would still be under it.
  void _open(ClientId id) {
    final open = widget.onOpenClient;
    popOwnRoute(context);
    open(id);
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          label: kLookupFieldLabel,
          helperText: kLookupFieldHelp,
          controller: _email,
          focusNode: _emailFocus,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.search,
          errorText: _errors[_field],
          onChanged: _typed,
          onSubmitted: (_) => FormDialog.submit(context),
        ),
        RevealWhenShown(
          message: _message,
          child: InlineFeedback(_message, kind: _messageKind),
        ),
        if (found != null)
          Padding(
            key: _resultBlock,
            padding: const EdgeInsets.only(top: AppTheme.spacingM),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: clientLookupSentence(found),
                  // Inside the node: the focus is the sentence's.
                  child: Focus(
                    focusNode: _resultFocus,
                    child: ExcludeSemantics(child: _Found(found)),
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                AppButton(
                  text: ClientLabels.openPage,
                  type: AppButtonType.secondary,
                  isFullWidth: false,
                  onPressed: () => _open(found.id),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The account found, drawn: no name and no phone, the server sends none.
class _Found extends StatelessWidget {
  const _Found(this.found);

  final AdminClientLookup found;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AdminEmailText(found.email),
      const SizedBox(height: AppTheme.spacingXS),
      // The status is the account's, the marks the address's: pills on one
      // line that wraps.
      Wrap(
        spacing: AppTheme.spacingXS,
        runSpacing: AppTheme.spacingXS,
        children: [
          for (final mark in _marks(found)) AdminOwnerMark(mark),
          StatusChip.forStatus(found.status),
        ],
      ),
      const SizedBox(height: AppTheme.spacingXS),
      Text(_emailState(found), style: AppTextStyles.bodyMedium),
      Text(lookupCreatedOn(found.createdAt), style: AppTextStyles.bodyMedium),
    ],
  );
}
