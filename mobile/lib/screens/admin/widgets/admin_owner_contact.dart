import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/admin_salon_owner.dart';
import '../../../widgets/common/app_snack_bar.dart';
import 'admin_stacked_table.dart';
import 'status_chip.dart';

/// An owner account that gave no address: it signed up with a phone, before
/// the e-mail sign-in. Muted, and never a phone in the address's place.
const kOwnerNoEmail = 'Pas d’e-mail';

/// A salon with no active owner linked to an account — the words « Salons à
/// valider » already uses (`ValidationLabels`, `no_owner`).
const kOwnerNone = 'sans propriétaire';

/// What the console cannot say: a server older than the owner's column.
/// Never [kOwnerNone]: absent means unknown.
const kOwnerUnknown = '—';

/// The mark on an Apple « Masquer mon adresse e-mail » address.
const kOwnerMarkRelay = 'Relais Apple';

/// The mark on the store-review account.
const kOwnerMarkReview = 'Compte de revue';

/// The copy buttons' names, and what each says once the clipboard holds the
/// value. « Numéro copié » is the deposit sheet's.
const kCopyEmail = 'Copier l’e-mail';
const kCopyPhone = 'Copier le numéro';
const kEmailCopied = 'E-mail copié';
const kPhoneCopied = 'Numéro copié';

/// A clipboard write the browser refused.
const kCopyFailed = 'La copie a échoué. Réessayez.';

/// What a row knows of its salon's owner (§2.3). Three answers, each worded
/// differently: an owner, no owner, and a server that does not say.
enum AdminOwnerPresence {
  /// The salon has an active owner; its address and phone may still be
  /// missing.
  known,

  /// The salon has no active owner: « sans propriétaire ».
  none,

  /// The server did not say (older than the column): « — ».
  unknown,
}

/// The marks an owner's contact carries, in the order they are drawn and
/// read: [kOwnerMarkRelay] for an Apple relay address, [kOwnerMarkReview] for
/// the store-review account. What each means is written in full on the
/// salon's page.
List<String> adminOwnerMarks({String? email, bool reviewAccount = false}) => [
  if (isAppleRelayAddress(email)) kOwnerMarkRelay,
  if (reviewAccount) kOwnerMarkReview,
];

/// A phone number the way the console writes one: through
/// [Formatters.formatPhoneNumber], so the list's cell and the salon's page
/// group a number the same way.
String adminPhoneShown(String phone) => Formatters.formatPhoneNumber(phone);

/// The salon's own phone, on the owner's cell: « Salon : +225 07 … ».
String adminSalonPhoneLine(String salonPhone) =>
    'Salon : ${adminPhoneShown(salonPhone)}';

/// « Propriétaire » on the admin's Salons list, and the pieces the salon
/// page's card reuses (B20.1 — docs/design/admin-salons-list-owner.md §2.3,
/// §2.9; SYSTEM.md §11.2).
///
/// **Plain values, not a model**: the list reads its owner from a row
/// (`AdminSalonOwner`) and the salon's page from the validation view
/// (`ValidationOwner`); both feed this.
///
/// | Case | The cell shows |
/// |---|---|
/// | an address | the address, the owner's phone, « Salon : » and the salon's phone when it differs; « Copier l’e-mail » |
/// | no address, a phone | « Pas d’e-mail », the phones; « Copier le numéro » |
/// | neither | « Pas d’e-mail », the salon's phone if any; no button |
/// | an Apple relay address | the address as stored and « Relais Apple » |
/// | the store-review account | the address and « Compte de revue » |
/// | no active owner | « sans propriétaire », the salon's phone if any; no button |
/// | a server that does not say | « — » |
///
/// - **The address breaks only at its seams** ([AdminEmailText]); **a phone
///   is one line** while its host gives it one — the table measures both
///   ([cellTexts]) and becomes blocks when a page's strings do not hold.
/// - **One sentence for a screen reader** ([sentence]), then the button as
///   its own node. The drawn lines are not read again.
/// - **The button copies the RAW value** ([AdminCopyButton]) and takes its
///   own press: a row that opens on a tap does not open under it.
class AdminOwnerContact extends StatelessWidget {
  const AdminOwnerContact({
    super.key,
    required this.presence,
    this.email,
    this.phone,
    this.salonPhone,
    this.reviewAccount = false,
  });

  /// An owner: its address and phone as stored, either possibly null.
  const AdminOwnerContact.known({
    super.key,
    required this.email,
    required this.phone,
    this.salonPhone,
    this.reviewAccount = false,
  }) : presence = AdminOwnerPresence.known;

  /// No active owner. The salon's phone is the only contact left on the row.
  const AdminOwnerContact.none({super.key, this.salonPhone})
    : presence = AdminOwnerPresence.none,
      email = null,
      phone = null,
      reviewAccount = false;

  /// A server that does not say.
  const AdminOwnerContact.unknown({super.key})
    : presence = AdminOwnerPresence.unknown,
      email = null,
      phone = null,
      salonPhone = null,
      reviewAccount = false;

  final AdminOwnerPresence presence;

  /// The owner account's address, as stored. Blank is none.
  final String? email;

  /// The owner account's phone, as stored. Blank is none.
  final String? phone;

  /// The salon's own phone. Shown only when it is not the owner's
  /// ([samePhoneNumber]), and never beside « — ».
  final String? salonPhone;

  /// The store-review account: [kOwnerMarkReview].
  final bool reviewAccount;

  /// The address.
  static const TextStyle addressStyle = AppTextStyles.bodyMedium;

  /// The phones, and « — »: the table's other cells' grey.
  static final TextStyle phoneStyle = AppTextStyles.bodyMedium.copyWith(
    color: AppColors.textSecondary,
  );

  /// « Pas d’e-mail », « sans propriétaire »: words that stand where a value
  /// is missing.
  static final TextStyle mutedStyle = AppTextStyles.bodyMedium.copyWith(
    color: AppColors.textTertiary,
  );

  /// What the copy button takes from the cell's width: its 48 dp target and
  /// the gap before it.
  static const double buttonExtent =
      kMinInteractiveDimension + AppTheme.spacingS;

  /// What a mark's pill takes around its label ([StatusChip]'s padding).
  static const double markPadding = 2 * AppTheme.spacingSM;

  bool get _known => presence == AdminOwnerPresence.known;

  String? get _email => _known ? _nonBlank(email) : null;
  String? get _phone => _known ? _nonBlank(phone) : null;

  /// The salon's phone, when the cell draws it.
  String? get _salonPhone {
    if (presence == AdminOwnerPresence.unknown) return null;
    final salon = _nonBlank(salonPhone);
    if (salon == null || samePhoneNumber(_phone, salon)) return null;
    return salon;
  }

  List<String> get _marks => _known
      ? adminOwnerMarks(email: _email, reviewAccount: reviewAccount)
      : const [];

  /// The one button: the address when there is one, else the owner's phone,
  /// else none — there is nothing to copy.
  AdminCopyButton? get _button {
    if (_email case final address?) return AdminCopyButton.email(address);
    if (_phone case final number?) return AdminCopyButton.phone(number);
    return null;
  }

  /// What a screen reader hears for the cell, before the button (§2.3).
  String get sentence {
    switch (presence) {
      case AdminOwnerPresence.unknown:
        return 'Propriétaire : non disponible.';
      case AdminOwnerPresence.none:
        return ['Sans propriétaire.', ?_salonSentence].join(' ');
      case AdminOwnerPresence.known:
        final phone = _phone;
        final who = _email ?? 'pas d’e-mail';
        return [
          phone == null
              ? 'Propriétaire : $who.'
              : 'Propriétaire : $who, téléphone ${adminPhoneShown(phone)}.',
          ?_salonSentence,
          for (final mark in _marks) '$mark.',
        ].join(' ');
    }
  }

  String? get _salonSentence => switch (_salonPhone) {
    final salon? => 'Téléphone du salon : ${adminPhoneShown(salon)}.',
    null => null,
  };

  /// Every string the cell draws, for the table's measure
  /// ([AdminStackedColumn.texts], §2.4): the address in two lines at most at
  /// its seams, each phone line whole on one line, each word of the rest
  /// whole — in what the button, and a mark's pill, leave of the column.
  List<AdminCellText> get cellTexts {
    final side = _button == null ? 0.0 : buttonExtent;
    final salon = _salonPhone;
    return switch (presence) {
      AdminOwnerPresence.unknown => [
        AdminCellText.words(kOwnerUnknown, phoneStyle, fixedWidth: 0),
      ],
      AdminOwnerPresence.none => [
        AdminCellText.words(kOwnerNone, mutedStyle, fixedWidth: 0),
        if (salon != null)
          AdminCellText.oneLine(
            adminSalonPhoneLine(salon),
            phoneStyle,
            fixedWidth: 0,
          ),
      ],
      AdminOwnerPresence.known => [
        if (_email case final address?)
          AdminCellText.address(address, addressStyle, fixedWidth: side)
        else
          AdminCellText.words(kOwnerNoEmail, mutedStyle, fixedWidth: side),
        if (_phone case final number?)
          AdminCellText.oneLine(
            adminPhoneShown(number),
            phoneStyle,
            fixedWidth: side,
          ),
        if (salon != null)
          AdminCellText.oneLine(
            adminSalonPhoneLine(salon),
            phoneStyle,
            fixedWidth: side,
          ),
        for (final mark in _marks)
          AdminCellText.words(
            mark,
            AdminOwnerMark.labelStyle,
            fixedWidth: side + markPadding,
          ),
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final salon = _salonPhone;
    final marks = _marks;
    final lines = <Widget>[
      ...switch (presence) {
        AdminOwnerPresence.unknown => [Text(kOwnerUnknown, style: phoneStyle)],
        AdminOwnerPresence.none => [Text(kOwnerNone, style: mutedStyle)],
        AdminOwnerPresence.known => [
          if (_email case final address?)
            AdminEmailText(address)
          else
            Text(kOwnerNoEmail, style: mutedStyle),
          if (_phone case final number?)
            Text(adminPhoneShown(number), style: phoneStyle),
        ],
      },
      if (salon != null) Text(adminSalonPhoneLine(salon), style: phoneStyle),
      if (marks.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppTheme.spacingXS),
          child: Wrap(
            spacing: AppTheme.spacingXS,
            runSpacing: AppTheme.spacingXS,
            children: [for (final mark in marks) AdminOwnerMark(mark)],
          ),
        ),
    ];
    // One node, one sentence: the lines are what it says, drawn. `container`
    // keeps it apart from a row that takes a tap, which would otherwise read
    // it as part of its own name.
    return AdminCopyRow(
      button: _button,
      child: Semantics(
        container: true,
        label: sentence,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: lines,
          ),
        ),
      ),
    );
  }
}

/// « E-mail » on the salon page's owner card (§2.9): the address, drawn and
/// copied as in the list's cell, with its button — or [kOwnerNoEmail], muted,
/// and no button. The card puts the row's label, and a marked address's mark
/// ([adminOwnerMarks], [AdminOwnerMark]) with what it means, around it.
class AdminOwnerEmailRow extends StatelessWidget {
  const AdminOwnerEmailRow({super.key, required this.email});

  /// The owner account's address, as stored. Null or blank: none.
  final String? email;

  @override
  Widget build(BuildContext context) {
    final address = _nonBlank(email);
    return address == null
        ? Text(kOwnerNoEmail, style: AdminOwnerContact.mutedStyle)
        : AdminCopyRow(
            button: AdminCopyButton.email(address),
            child: AdminEmailText(address),
          );
  }
}

/// « Téléphone » on the salon page's owner card (§2.9): the owner's number,
/// written as the list writes it ([adminPhoneShown]), with « Copier le
/// numéro », which copies it as stored.
class AdminOwnerPhoneRow extends StatelessWidget {
  const AdminOwnerPhoneRow({super.key, required this.phone});

  /// The owner account's phone, as stored.
  final String phone;

  @override
  Widget build(BuildContext context) => AdminCopyRow(
    button: AdminCopyButton.phone(phone),
    child: Text(adminPhoneShown(phone), style: AdminOwnerContact.phoneStyle),
  );
}

/// A value and, beside it, the button that copies it: the value takes what
/// the button leaves ([AdminOwnerContact.buttonExtent]), so it wraps under
/// itself and never under the button. No [button], nothing to copy: the value
/// alone, at the whole width.
class AdminCopyRow extends StatelessWidget {
  const AdminCopyRow({super.key, required this.child, required this.button});

  final Widget child;
  final AdminCopyButton? button;

  @override
  Widget build(BuildContext context) {
    final button = this.button;
    if (button == null) return child;
    return Row(
      children: [
        Expanded(child: child),
        const SizedBox(width: AppTheme.spacingS),
        button,
      ],
    );
  }
}

/// An e-mail address, drawn whole: it breaks **only at its seams** — before
/// its « @ », or before a « . » of its name part
/// ([Formatters.breakableEmail], SYSTEM.md §13.3) — and a screen reader hears
/// it without the break marks.
///
/// **For drawing.** What is copied, compared or sent is the address given,
/// never this text.
class AdminEmailText extends StatelessWidget {
  const AdminEmailText(this.address, {super.key, this.style});

  /// The address as stored.
  final String address;

  /// [AdminOwnerContact.addressStyle] when null.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    Formatters.breakableEmail(address),
    semanticsLabel: address,
    style: style ?? AdminOwnerContact.addressStyle,
  );
}

/// A fact about an owner's address or account, as a pill: [kOwnerMarkRelay],
/// [kOwnerMarkReview]. The console's neutral pill — a fact, not an action —
/// in words, never colour alone (SYSTEM.md §13.6). **No tooltip**: a pill
/// cannot take the keyboard's focus, so a sentence there would reach a mouse
/// only.
class AdminOwnerMark extends StatelessWidget {
  const AdminOwnerMark(this.label, {super.key});

  final String label;

  /// The style [StatusChip] draws its label in — its colour apart, which no
  /// width depends on.
  static const TextStyle labelStyle = AppTextStyles.bodySmall;

  @override
  Widget build(BuildContext context) =>
      StatusChip(label: label, kind: AdminChipKind.neutral);
}

/// « Copier »: an icon button that puts [value] on the clipboard and says so
/// (§2.3).
///
/// - It copies the **raw** value it is given — an address without the break
///   marks it is drawn with, a phone as stored, not as grouped.
/// - The write is **awaited** before either bar shows: « E-mail copié » or
///   « Numéro copié » (success, 3 s), or [kCopyFailed] (error) when the
///   browser refuses the clipboard.
/// - A 48 dp target whose tooltip is its name (SYSTEM.md §13.2, §13.4). It
///   takes its own press: inside a row that opens on a tap, the row does not
///   open. No confirmation: nothing is changed.
class AdminCopyButton extends StatelessWidget {
  /// « Copier l’e-mail », then « E-mail copié ».
  const AdminCopyButton.email(this.value, {super.key})
    : tooltip = kCopyEmail,
      copied = kEmailCopied;

  /// « Copier le numéro », then « Numéro copié ».
  const AdminCopyButton.phone(this.value, {super.key})
    : tooltip = kCopyPhone,
      copied = kPhoneCopied;

  /// What goes on the clipboard, to the character.
  final String value;

  /// The button's name.
  final String tooltip;

  /// The success bar's words.
  final String copied;

  Future<void> _copy(BuildContext context) async {
    // Before the await: the bar is the messenger's, and a context does not
    // survive the gap (SYSTEM.md §15).
    final messenger = ScaffoldMessenger.of(context);
    var ok = true;
    try {
      await Clipboard.setData(ClipboardData(text: value));
    } catch (_) {
      // Whatever the refusal is made of: a browser without the permission,
      // a page that is not focused, an engine that has no clipboard. Which
      // error a browser throws is not something this code can rely on.
      ok = false;
    }
    AppSnackBar.outcomeOn(
      messenger,
      ok: ok,
      success: copied,
      error: kCopyFailed,
    );
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: const Icon(Icons.copy_outlined, size: AppTheme.iconS),
    onPressed: () => _copy(context),
  );
}

String? _nonBlank(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
