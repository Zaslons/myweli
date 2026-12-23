import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/failure_messages.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/status_labels.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/admin_client.dart';
import 'admin_owner_contact.dart';
import 'status_chip.dart';

/// Who a booking is with, as its row draws it: the salon on a client's page,
/// the client on a salon's. The card knows neither kind.
class AdminBookingWho {
  const AdminBookingWho(this.text, {this.onOpen, this.muted = false});

  /// Null when nothing is known: drawn « — », and not said.
  final String? text;

  /// Opens their page; null draws plain text.
  final VoidCallback? onOpen;

  /// Words that stand where a name is missing.
  final bool muted;
}

/// « Rendez-vous », on a client's page and on a salon's
/// (docs/design/admin-clients-page-erase.md §2.5): the bookings to come, then
/// the past or cancelled ones, as the server sorts them.
///
/// | [bookings] | The card shows |
/// |---|---|
/// | null | the title and [ClientLabels.bookingsOlderServer]: a server that does not send them, never two empty sections |
/// | a section with none | its own sentence |
/// | more than the section holds | the rows, and « Les 20 premiers sur {N}. » |
///
/// - **Every row takes the same shape**, the widest whose dates, prices,
///   pills and words all stay whole ([_Shape]; SYSTEM.md §13.3), measured on
///   the rows shown. A name wraps, and is never cut.
/// - **A row is one sentence for a screen reader**, then its controls, each
///   named by its booking: who it is with, the dispute's pill, « Ouvrir un
///   litige ». Tab follows the same order.
/// - **A control takes the focus when it is pressed**, with the mouse too, so
///   that « Retour » finds it there.
class AdminBookingsCard extends StatefulWidget {
  const AdminBookingsCard({
    super.key,
    required this.bookings,
    required this.who,
    required this.timezone,
    required this.onOpenDispute,
    required this.onSeeDispute,
    this.about,
    this.counts,
  });

  final AdminBookings? bookings;
  final AdminBookingWho Function(AdminBooking booking) who;

  /// The zone a booking's hour is written in: its salon's; null is Abidjan's.
  final String? Function(AdminBooking booking) timezone;

  /// « Ouvrir un litige », on a booking that has no open one.
  final void Function(AdminBooking booking) onOpenDispute;

  /// A dispute's pill pressed.
  final void Function(String disputeId) onSeeDispute;

  /// Under the title: what is counted here.
  final String? about;

  /// The account's three counts; null draws none.
  final AdminBookingCounts? counts;

  /// Whether a card [cardWidth] wide draws each date with its hour, and each
  /// price, on one line in its narrowest shape: a page of two columns stacks
  /// them when this is false.
  static bool holds(
    TextFit fit,
    double cardWidth, {
    required AdminBookings? bookings,
    required String? Function(AdminBooking booking) timezone,
  }) {
    if (bookings == null) return true;
    final width = cardWidth - _rowInset;
    return [...bookings.upcoming.items, ...bookings.past.items].every(
      (b) =>
          fit.lineWidth(
                    ClientLabels.bookingWhen(b.at, tz: timezone(b)),
                    _valueStyle,
                  ) +
                  TextFit.slack <=
              width &&
          fit.lineWidth(_price(b) ?? _unknown, _valueStyle) + TextFit.slack <=
              width,
    );
  }

  /// What a row takes of the card's width: the list's hairline and the row's
  /// padding, on both sides.
  static const double _rowInset = 2 * (_line + AppTheme.spacingM);
  static const double _line = 1;

  static const TextStyle _valueStyle = AppTextStyles.bodyMedium;

  /// What nobody knows.
  static const _unknown = '—';

  /// The platform's currency, whatever the salon's: the console compares.
  static String? _price(AdminBooking b) => switch (b.totalPrice) {
    final price? => Formatters.formatCurrency(price.toDouble()),
    null => null,
  };

  @override
  State<AdminBookingsCard> createState() => AdminBookingsCardState();
}

/// The shapes a row can take, widest first.
enum _Shape {
  /// Date, status, price, who, dispute, on one line and in columns.
  oneLine,

  /// Date and status, then price and who; the dispute beside both.
  twoLines,

  /// The same, the dispute under both.
  stacked,
}

/// What a row draws, worded once for the measure, the drawing and the
/// screen reader.
class _Row {
  _Row(this.booking, this.when, this.who)
    : status = StatusLabels.ofRaw(booking.status),
      price = AdminBookingsCard._price(booking),
      dispute = switch (booking.dispute) {
        AdminBookingDispute(isOpen: true) => ClientLabels.disputeOpen,
        AdminBookingDispute(isResolved: true) => ClientLabels.disputeResolved,
        _ => null,
      };

  final AdminBooking booking;
  final String when;
  final AdminBookingWho who;
  final String? status;
  final String? price;

  /// The dispute's words; null without one, or in a state this build does
  /// not know.
  final String? dispute;

  bool get hasPill => booking.dispute != null;

  /// One open dispute at a time; a resolved one leaves the way open.
  bool get canDispute => !(booking.dispute?.isOpen ?? false);

  String get sentence => ClientLabels.bookingSentence(
    when: when,
    status: status,
    price: price,
    who: who.text,
    dispute: dispute,
  );
}

/// The columns' widths and the shape they allow.
typedef _Measure = ({
  _Shape shape,
  double date,
  double status,
  double price,
  double side,
});

typedef _RowFocus = ({FocusNode who, FocusNode pill, FocusNode open});

class AdminBookingsCardState extends State<AdminBookingsCard> {
  /// Each row's controls, by booking: a re-read that moves a row keeps the
  /// focus on it.
  final _focus = <String, _RowFocus>{};

  _RowFocus _focusOf(String id) => _focus[id] ??= (
    who: FocusNode(debugLabel: 'rendez-vous : fiche'),
    pill: FocusNode(debugLabel: 'rendez-vous : litige'),
    open: FocusNode(debugLabel: 'rendez-vous : ouvrir un litige'),
  );

  /// Sends the focus to the dispute of the booking [appointmentId], and
  /// brings it into view: its pill once one is open, else « Ouvrir un
  /// litige ». Nothing when the booking is not among those shown.
  void focusDispute(String appointmentId) {
    final booking = widget.bookings?.find(appointmentId);
    if (booking == null) return;
    final focus = _focusOf(appointmentId);
    _show((booking.dispute?.isOpen ?? false) ? focus.pill : focus.open);
  }

  /// Sends the focus to the link of who the booking [appointmentId] is with,
  /// and brings it into view. False, and nothing moves, when the booking is
  /// not among those shown or its party has no link.
  bool focusWho(String appointmentId) {
    final booking = widget.bookings?.find(appointmentId);
    if (booking == null || widget.who(booking).onOpen == null) return false;
    _show(_focusOf(appointmentId).who);
    return true;
  }

  static void _show(FocusNode node) {
    node.requestFocus();
    if (node.context case final at?) Scrollable.ensureVisible(at);
  }

  /// A dispute opened from a row: its « Ouvrir un litige » leaves with this
  /// update, and the focus it holds goes to the pill that takes its place. A
  /// button the admin has since moved on from holds nothing. Under a dialog or
  /// another page, nothing moves: the focus is theirs.
  @override
  void didUpdateWidget(covariant AdminBookingsCard old) {
    super.didUpdateWidget(old);
    for (final MapEntry(key: id, value: row) in _focus.entries) {
      if (row.open.enclosingScope?.focusedChild != row.open) continue;
      if (!(widget.bookings?.find(id)?.dispute?.isOpen ?? false)) continue;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
          focusDispute(id);
        }
      });
    }
  }

  @override
  void dispose() {
    for (final row in _focus.values) {
      row.who.dispose();
      row.pill.dispose();
      row.open.dispose();
    }
    super.dispose();
  }

  static final TextStyle _muted = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textTertiary,
  );
  static final TextStyle _priceStyle = AdminBookingsCard._valueStyle.copyWith(
    color: AppColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final bookings = widget.bookings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(ClientLabels.bookings, AppTextStyles.titleMedium),
        if (bookings == null) ...[
          const SizedBox(height: AppTheme.spacingS),
          Text(ClientLabels.bookingsOlderServer, style: _muted),
        ] else ...[
          if (widget.about case final about?) ...[
            const SizedBox(height: AppTheme.spacingXS),
            Text(about, style: _muted),
          ],
          if (widget.counts case final counts?) ...[
            const SizedBox(height: AppTheme.spacingS),
            _counts(counts),
          ],
          const SizedBox(height: AppTheme.spacingM),
          LayoutBuilder(
            builder: (context, box) => _sections(context, box, bookings),
          ),
        ],
      ],
    );
  }

  static Widget _heading(String text, TextStyle style) =>
      Semantics(header: true, headingLevel: 2, child: Text(text, style: style));

  /// Three numbers and nothing else: no rate, no colour, no threshold. Each
  /// keeps its word when the line wraps; read as one line.
  static Widget _counts(AdminBookingCounts counts) {
    final pieces = ClientLabels.counts(counts);
    return Semantics(
      container: true,
      label: '${pieces.join(' · ')}\n${ClientLabels.countsAbout}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppTheme.spacingXS,
              children: [
                for (final (i, piece) in pieces.indexed)
                  Text(
                    i < pieces.length - 1 ? '$piece ·' : piece,
                    style: AdminBookingsCard._valueStyle,
                  ),
              ],
            ),
            Text(ClientLabels.countsAbout, style: _muted),
          ],
        ),
      ),
    );
  }

  Widget _sections(
    BuildContext context,
    BoxConstraints box,
    AdminBookings bookings,
  ) {
    final upcoming = _rowsOf(bookings.upcoming);
    final past = _rowsOf(bookings.past);
    final measure = _measure(
      context,
      box.maxWidth - AdminBookingsCard._rowInset,
      [...upcoming, ...past],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._section(
          ClientLabels.upcoming(bookings.upcoming.total),
          bookings.upcoming,
          upcoming,
          measure,
          none: ClientLabels.noUpcoming,
          more: ClientLabels.firstOf,
        ),
        const SizedBox(height: AppTheme.spacingL),
        ..._section(
          ClientLabels.past(bookings.past.total),
          bookings.past,
          past,
          measure,
          none: ClientLabels.noPast,
          more: ClientLabels.lastOf,
        ),
      ],
    );
  }

  List<_Row> _rowsOf(AdminBookingSection section) => [
    for (final b in section.items)
      _Row(
        b,
        ClientLabels.bookingWhen(b.at, tz: widget.timezone(b)),
        widget.who(b),
      ),
  ];

  List<Widget> _section(
    String title,
    AdminBookingSection section,
    List<_Row> rows,
    _Measure measure, {
    required String none,
    required String Function(int shown, int total) more,
  }) => [
    _heading(title, AppTextStyles.titleSmall),
    const SizedBox(height: AppTheme.spacingS),
    if (rows.isEmpty)
      // Bookings the server counts and this build cannot read are not
      // « none ».
      Text(section.total == 0 ? none : kGenericErrorMessage, style: _muted)
    else
      Container(
        decoration: BoxDecoration(
          color: AppColors.secondary,
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          border: Border.all(
            color: AppColors.border,
            width: AdminBookingsCard._line,
          ),
        ),
        child: Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.divider),
              _row(row, measure),
            ],
          ],
        ),
      ),
    if (rows.length > 1 && section.total > rows.length) ...[
      const SizedBox(height: AppTheme.spacingS),
      Text(more(rows.length, section.total), style: _muted),
    ],
  ];

  /// The width of each column, the widest string's, and the widest shape in
  /// which every row [width] wide stays whole.
  static _Measure _measure(BuildContext context, double width, List<_Row> all) {
    final fit = TextFit.of(context);
    double widest(double Function(_Row row) of) =>
        all.fold(0, (most, row) => math.max(most, of(row)));
    double line(String text, TextStyle style) =>
        (fit.lineWidth(text, style) + TextFit.slack).ceilToDouble();
    double chip(String? label) =>
        line(label ?? AdminBookingsCard._unknown, AppTextStyles.bodySmall) +
        AdminOwnerContact.markPadding;

    final date = widest((r) => line(r.when, AdminBookingsCard._valueStyle));
    final status = widest((r) => chip(r.status));
    final price = widest(
      (r) => line(r.price ?? AdminBookingsCard._unknown, _priceStyle),
    );
    final side = widest(
      (r) => [
        if (r.hasPill) math.max(kMinInteractiveDimension, chip(r.dispute)),
        if (r.canDispute) kMinInteractiveDimension,
      ].reduce((pill, open) => pill + AppTheme.spacingS + open),
    );
    final link = _linkStyle(context);
    bool namesHold(double room) => all.every(
      (r) => fit.holds(room, [
        (
          text: r.who.text ?? AdminBookingsCard._unknown,
          style: r.who.onOpen == null ? _priceStyle : link,
        ),
      ]),
    );

    const gap = AppTheme.spacingM;
    final beside = width - side - gap;
    return (
      shape: namesHold(beside - date - status - price - 3 * gap)
          ? _Shape.oneLine
          : date + gap + status <= beside &&
                price <= beside &&
                namesHold(beside)
          ? _Shape.twoLines
          : _Shape.stacked,
      date: date,
      status: status,
      price: price,
      side: side,
    );
  }

  /// A text button's label, as the theme draws it: it inherits nothing from
  /// the text around it.
  static TextStyle _linkStyle(BuildContext context) =>
      (TextButtonTheme.of(context).style?.textStyle?.resolve(const {}) ??
              AppTextStyles.labelLarge)
          .copyWith(inherit: false);

  Widget _row(_Row row, _Measure measure) {
    final date = Text(row.when, style: AdminBookingsCard._valueStyle);
    final status = StatusChip.forStatus(row.booking.status);
    final price = Text(
      row.price ?? AdminBookingsCard._unknown,
      style: _priceStyle,
    );
    final controls = _controls(row);
    const gap = SizedBox(width: AppTheme.spacingM);
    // Said once, by the sentence.
    Widget said(Widget child) => ExcludeSemantics(child: child);

    Widget lines() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ends(said(date), said(status)),
        const SizedBox(height: AppTheme.spacingXS),
        _ends(said(price), _who(row)),
      ],
    );

    return Semantics(
      // A re-read that draws the booking lower moves it, with its focus.
      key: ValueKey(row.booking.id),
      container: true,
      explicitChildNodes: true,
      label: row.sentence,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingM,
          vertical: AppTheme.spacingS,
        ),
        child: switch (measure.shape) {
          _Shape.oneLine => Row(
            children: [
              SizedBox(width: measure.date, child: said(date)),
              gap,
              SizedBox(
                width: measure.status,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: said(status),
                ),
              ),
              gap,
              SizedBox(width: measure.price, child: said(price)),
              gap,
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _who(row),
                ),
              ),
              gap,
              SizedBox(width: measure.side, child: controls),
            ],
          ),
          _Shape.twoLines => Row(
            children: [
              Expanded(child: lines()),
              gap,
              SizedBox(width: measure.side, child: controls),
            ],
          ),
          _Shape.stacked => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [lines(), controls],
          ),
        },
      ),
    );
  }

  /// Two things at opposite ends of a line while both fit, the second under
  /// the first when they do not.
  static Widget _ends(Widget first, Widget second) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: AppTheme.spacingM,
    runSpacing: AppTheme.spacingXS,
    children: [first, second],
  );

  Widget _who(_Row row) {
    final AdminBookingWho(:text, :onOpen, :muted) = row.who;
    if (text == null || onOpen == null) {
      return ExcludeSemantics(
        child: Text(
          text ?? AdminBookingsCard._unknown,
          style: muted ? AdminOwnerContact.mutedStyle : _priceStyle,
        ),
      );
    }
    return _bare(
      _focusOf(row.booking.id).who,
      onOpen,
      alignment: AlignmentDirectional.centerStart,
      child: Text(text),
    );
  }

  Widget _controls(_Row row) {
    final focus = _focusOf(row.booking.id);
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.spacingS,
      runSpacing: AppTheme.spacingS,
      children: [
        if (row.booking.dispute case final dispute?)
          _bare(
            focus.pill,
            () => widget.onSeeDispute(dispute.id),
            child: Semantics(
              label: [
                ?row.dispute,
                ClientLabels.seeDisputeOf(row.when),
              ].join('. '),
              excludeSemantics: true,
              child: StatusChip(
                label: row.dispute ?? AdminBookingsCard._unknown,
                kind: dispute.isOpen
                    ? AdminChipKind.pending
                    : dispute.isResolved
                    ? AdminChipKind.ok
                    : AdminChipKind.neutral,
              ),
            ),
          ),
        if (row.canDispute)
          // Not `IconButton.tooltip`, which would be heard beside the name.
          Tooltip(
            message: ClientLabels.openDispute,
            excludeFromSemantics: true,
            child: IconButton(
              focusNode: focus.open,
              icon: Icon(
                Icons.gavel_outlined,
                size: AppTheme.iconS,
                semanticLabel: ClientLabels.openDisputeOf(row.when),
              ),
              onPressed: _press(
                focus.open,
                () => widget.onOpenDispute(row.booking),
              ),
            ),
          ),
      ],
    );
  }

  static VoidCallback _press(FocusNode node, VoidCallback action) => () {
    node.requestFocus();
    action();
  };

  /// A text button no wider than its [child], so that it stands in its
  /// column, on a 48 dp target.
  static Widget _bare(
    FocusNode node,
    VoidCallback action, {
    required Widget child,
    AlignmentGeometry? alignment,
  }) => TextButton(
    focusNode: node,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingS),
      minimumSize: const Size.square(kMinInteractiveDimension),
      alignment: alignment,
    ),
    onPressed: _press(node, action),
    child: child,
  );
}
