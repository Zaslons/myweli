import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/failure_messages.dart';
import '../../../core/constants/unnamed_salon.dart';
import '../../../core/forms/field_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/pop_own_route.dart';
import '../../../core/utils/salon_id.dart';
import '../../../core/utils/salon_time.dart';
import '../../../core/utils/validators.dart';
import '../../../models/admin_provider_account_lookup.dart';
import '../../../models/api_response.dart';
import '../../../models/team_member.dart';
import '../../../providers/admin/admin_providers_provider.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/form_dialog.dart';
import '../../../widgets/common/inline_feedback.dart';
import 'status_chip.dart';

/// The Salons list's button that opens the dialog: its label, and the name
/// the search field's sentence gives it (« Pour chercher une adresse e-mail,
/// utilisez « Trouver par e-mail ». »).
const kFindByEmail = 'Trouver par e-mail';

/// The dialog's title, its one field and the line under it, and its two
/// buttons (§2.8, §2.10).
const kLookupTitle = 'Trouver un compte Pro par e-mail';
const kLookupFieldLabel = 'Adresse e-mail';
const kLookupFieldHelp = 'L’adresse exacte du compte, en entier.';
const kLookupSubmit = 'Rechercher';
const kLookupClose = 'Fermer';

/// The result block's words (§2.8, §2.10).
const kLookupOwnedSalons = 'Salons dont ce compte est propriétaire';
const kLookupOwnsNone = 'Ce compte n’est propriétaire d’aucun salon.';
const kLookupSalonGone = 'Salon introuvable';
const kLookupOtherAccesses = 'Autres accès';

/// « Compte créé le 12 nov. 2026 »: the day the account was made, through
/// the app's date formatter and its clock (SYSTEM.md §18 — never the
/// machine's zone).
String lookupCreatedOn(DateTime createdAt) =>
    'Compte créé le ${Formatters.formatDateCompact(toSalonTime(createdAt))}';

/// One line of « Autres accès », under the salon's name: the role in the
/// app's words, and the access in words — « Manager · Actif ».
String lookupAccessLine(AdminLookupMembership access) =>
    '${teamRoleLabel(access.role)} · ${access.accessLabel}';

/// Asks the server for the Pro account behind one address
/// (`AdminService.findProviderAccount`, through the Salons list's store).
typedef AccountLookupCall =
    Future<ApiResponse<AdminProviderAccountLookup>> Function(String email);

/// « Trouver par e-mail » (B20.1 — docs/design/admin-salons-list-owner.md
/// §2.8): the dialog that finds a Pro account by its exact address, sent in
/// the BODY of `POST /admin/provider-accounts/lookup` and never in a web
/// address — which is why it is a box of its own and not the list's search
/// field (decision 342).
///
/// A [FormDialog], so no screen builds the dialog (SYSTEM.md §15): one
/// field, « Rechercher » (also Enter) and « Fermer » (also Esc). It never
/// closes on « Rechercher »: what the search gives shows inside it.
///
/// | Outcome | In the dialog |
/// |---|---|
/// | nothing typed, or not an address | under the field, `Validators.email`'s sentence; checked on submit only (§14 rule 2) |
/// | the server refuses the address (`invalid_input`) | under the field too, the same sentence |
/// | searching | the button's loader; « Fermer » and Esc wait for the answer |
/// | no account (`not_found`) | [kNoProAccountAtAddress] |
/// | found | the result block: announced, and it takes the focus |
/// | no connection / anything else — a call that throws included | [kNoConnectionMessage] / [kGenericErrorMessage]; the typed address stays |
/// | an answer for an address that is no longer in the field | nothing; the focus goes back to the field |
///
/// Every failure is worded **by its code** (`AdminLookupFailure.ofCode`),
/// never by the service's sentence (§3.6).
///
/// **Its state lives in the dialog and dies with it** (§5.2): the address
/// typed and the account found are kept nowhere else, so nothing of them is
/// left once it closes — by « Fermer », by a salon pressed, or with its page
/// when the session ends (the router takes the page and the dialog on it).
///
/// Called by the Salons list's « Trouver par e-mail » button with the list's
/// own [context]. [onOpenSalon] is the list's way to a salon's page: the
/// dialog closes itself first (`popOwnRoute`), then calls it. [find] is the
/// call it asks through; by default the Salons list store's
/// (`AdminProvidersProvider.findAccount`), read from [context].
Future<void> showAccountLookupDialog(
  BuildContext context, {
  required ValueChanged<SalonId> onOpenSalon,
  AccountLookupCall? find,
}) async {
  // A GlobalKey so `onSubmit` can reach the field's state: the dialog frame
  // is the shared component, the field and what it found are this file's.
  final key = GlobalKey<_LookupFieldsState>();
  final call = find ?? context.read<AdminProvidersProvider>().findAccount;
  await showFormDialog(
    context: context,
    title: kLookupTitle,
    submitLabel: kLookupSubmit,
    cancelLabel: kLookupClose,
    child: _LookupFields(key: key, find: call, onOpenSalon: onOpenSalon),
    onSubmit: () async {
      await key.currentState?.search();
      // Never closed by « Rechercher »: its results show inside it.
      return false;
    },
  );
}

class _LookupFields extends StatefulWidget {
  const _LookupFields({
    super.key,
    required this.find,
    required this.onOpenSalon,
  });

  final AccountLookupCall find;
  final ValueChanged<SalonId> onOpenSalon;

  @override
  State<_LookupFields> createState() => _LookupFieldsState();
}

class _LookupFieldsState extends State<_LookupFields> {
  static const _field = 'email';

  final _email = TextEditingController();
  final _emailFocus = FocusNode(debugLabel: 'adresse du compte Pro');

  /// The result block's own node: it takes the focus when an account is
  /// found, and Tab goes on from it to the first salon. Never a Tab stop
  /// itself — it is not a control.
  final _resultFocus = FocusNode(
    debugLabel: 'compte Pro trouvé',
    skipTraversal: true,
  );

  late final _errors = FieldErrors({_field: Validators.email});
  late final Map<String, FocusNode> _nodes = {_field: _emailFocus};

  /// The address the lines under the field answer for: the account found, or
  /// the sentence that says why there is none. Null: nothing is said.
  String? _answeredFor;
  AdminProviderAccountLookup? _account;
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
    _account = null;
    _message = null;
  }

  /// Each edit of the field: an error already shown is checked again (§14
  /// rule 2), and what was said of ANOTHER address leaves — the lines under
  /// the field never answer for an address that is no longer in it.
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
    ApiResponse<AdminProviderAccountLookup> res;
    try {
      res = await widget.find(address);
    } catch (_) {
      // The call itself threw — the stored session could not be read, which
      // nothing under it catches. A failure with no code: worded below as
      // any failure the dialog has no sentence for.
      res = ApiResponse.error(kGenericErrorMessage);
    }
    // The dialog went meanwhile (the session ended): nothing to say, and
    // nobody to say it to.
    if (!mounted) return;
    // The field holds another address by now: the answer is for nothing on
    // screen, so nothing is shown. The focus still goes back to the field:
    // an Enter on the corrected address was dropped (a search was out) and
    // took the focus out of it.
    if (_email.text.trim() != address) {
      _emailFocus.requestFocus();
      return;
    }
    final account = res.data;
    if (res.success && account != null) {
      setState(() {
        _answeredFor = address;
        _account = account;
      });
      _focusResult();
      return;
    }
    // By the answer's CODE: the service's own sentences (« Introuvable. »,
    // « Données invalides. ») are not this dialog's (§3.6).
    final failure = AdminLookupFailure.ofCode(res.code);
    setState(() {
      _answeredFor = address;
      switch (failure) {
        case AdminLookupFailure.invalidInput:
          // A fault that names a field goes to the field (§14).
          _errors.set(_field, Validators.emailInvalid);
        case AdminLookupFailure.notFound:
          // Nothing failed: the answer is « none ».
          _message = kNoProAccountAtAddress;
          _messageKind = SnackKind.info;
        case AdminLookupFailure.noConnection:
          _message = kNoConnectionMessage;
          _messageKind = SnackKind.error;
        case AdminLookupFailure.other:
          _message = kGenericErrorMessage;
          _messageKind = SnackKind.error;
      }
    });
    // Enter took the focus out of the field, and the button that was
    // pressed was disabled under it: back to the address, which is still
    // typed and is what there is to correct or to send again.
    _emailFocus.requestFocus();
  }

  /// The block is in the tree the frame after: then it takes the focus and
  /// is brought into view (at 200 % text it starts under the fold).
  void _focusResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _account == null) return;
      _resultFocus.requestFocus();
      final block = _resultFocus.context;
      if (block != null) Scrollable.ensureVisible(block);
    });
  }

  /// A salon pressed: the dialog closes, then the list opens the salon's
  /// page. In that order — the page is pushed over the list, not over a
  /// dialog that would still be under it.
  void _openSalon(SalonId id) {
    final open = widget.onOpenSalon;
    popOwnRoute(context);
    open(id);
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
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
          // Enter is the button's press: the dialog's own submit, its
          // loader, and nothing while a search is out.
          onSubmitted: (_) => FormDialog.submit(context),
        ),
        InlineFeedback(_message, kind: _messageKind),
        if (account != null)
          Padding(
            padding: const EdgeInsets.only(top: AppTheme.spacingM),
            child: Focus(
              focusNode: _resultFocus,
              child: Semantics(
                container: true,
                liveRegion: true,
                child: _Result(account: account, onOpenSalon: _openSalon),
              ),
            ),
          ),
      ],
    );
  }
}

/// What the lookup found (§2.8): when the account was made, the salons it
/// owns, and — only when there are any — its other accesses. No name, no
/// phone, no KYC: the server sends none.
///
/// **To a screen reader** (SYSTEM.md §13.4) the block sits under one live
/// region, and a live region's node takes in everything below it that does
/// not make a node of its own. So each [_Heading] and each line that can be
/// pressed makes its own, whatever the answer holds. Left to itself, the
/// block of the ordinary account — one salon, no other access — was ONE node:
/// a button that was also a heading, named by every word in it, and a press
/// anywhere on it opened the salon. What stays the block's own, and is what
/// the live region says: « Compte créé le … », and the lines that are only
/// text ([kLookupOwnsNone], [kLookupSalonGone]).
class _Result extends StatelessWidget {
  const _Result({required this.account, required this.onOpenSalon});

  final AdminProviderAccountLookup account;
  final ValueChanged<SalonId> onOpenSalon;

  static final TextStyle _muted = AppTextStyles.bodyMedium.copyWith(
    color: AppColors.textTertiary,
  );
  static final TextStyle _detail = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final owned = account.ownedSalons;
    final others = account.otherAccesses;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          lookupCreatedOn(account.createdAt),
          style: AppTextStyles.bodyMedium,
        ),
        const SizedBox(height: AppTheme.spacingM),
        const _Heading(kLookupOwnedSalons),
        if (owned.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppTheme.spacingXS),
            child: Text(kLookupOwnsNone, style: _muted),
          )
        else
          for (final salon in owned)
            if (salon.isGone)
              // Its record is gone: there is no page to open, and no status
              // to show.
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(kLookupSalonGone, style: _muted),
              )
            else
              // One node of its own, a button named by the salon and its
              // status (see the class's note).
              MergeSemantics(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: _NameAndStatus(
                    name: salonNameOr(salon.name, kUnnamedSalon),
                    status: salon.status,
                  ),
                  onTap: () => onOpenSalon(salon.id),
                ),
              ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: AppTheme.spacingM),
          const _Heading(kLookupOtherAccesses),
          for (final access in others)
            // One node of its own too: the salon, the role and the access.
            MergeSemantics(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  salonNameOr(access.salonName, kUnnamedSalon),
                  style: AppTextStyles.bodyMedium,
                ),
                subtitle: Text(lookupAccessLine(access), style: _detail),
                onTap: () => onOpenSalon(access.providerId),
              ),
            ),
        ],
      ],
    );
  }
}

/// A section's title inside the result (SYSTEM.md §13.4: a heading of the
/// second level). `container: true`: the heading is a node of its own, never
/// a flag on the block around it.
class _Heading extends StatelessWidget {
  const _Heading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    headingLevel: 2,
    child: Text(title, style: AppTextStyles.titleSmall),
  );
}

/// A salon's name and, at the line's end, its status pill. While both fit
/// they share the line; when they do not, the pill goes under the name
/// rather than the name breaking inside a word (SYSTEM.md §13.3 — the dialog
/// is as narrow as 264 dp, in a 360 dp window at 200 % text).
class _NameAndStatus extends StatelessWidget {
  const _NameAndStatus({required this.name, required this.status});

  final String name;
  final String? status;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.spacingS,
      runSpacing: AppTheme.spacingXS,
      children: [
        Text(name, style: AppTextStyles.bodyMedium),
        StatusChip.forStatus(status),
      ],
    ),
  );
}
