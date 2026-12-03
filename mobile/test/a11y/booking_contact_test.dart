import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/pro_booking_provider.dart';
import 'package:myweli/widgets/booking/booking_phone_line.dart';
import 'package:myweli/widgets/common/app_card.dart';
import 'package:myweli/widgets/pro/booking_contact.dart';

import '../support/fonts.dart';
import '_a11y.dart';

/// A client's number where it is read, at the widths and text sizes phones have
/// (docs/design/client-phone-for-salon.md §3.5, SYSTEM.md §13.3): on ONE line
/// while the screen can give it one, its controls moving first, and broken
/// between two pairs when it cannot.
void main() {
  const shown = '+225 07 00 00 01 01';

  setUpAll(loadRealFonts);

  final booking = Appointment(
    id: 'b1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1'],
    appointmentDate: DateTime.utc(2026, 3, 11, 14),
    status: AppointmentStatus.pending,
    totalPrice: 15000,
    clientContact: const ClientContact(
      phone: '+2250700000101',
      verified: false,
    ),
    createdAt: DateTime.utc(2026, 3),
  );

  /// The lines [text] is drawn on.
  List<String> linesOf(WidgetTester tester, String text) {
    final p = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(text),
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    );
    final lines = <int, String>{};
    for (var i = 0; i < text.length; i++) {
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.isEmpty) continue;
      final top = boxes.first.top.round();
      lines[top] = (lines[top] ?? '') + text[i];
    }
    return [for (final l in lines.values) l.trim()];
  }

  // The booking's page: `spacingL` around the card, `spacingM` inside it.
  Widget onTheBooking() => Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: AppCard(
        child: BookingContact(
          booking: booking,
          read: ProBookingRead.done,
          onRetry: () {},
        ),
      ),
    ),
  );

  // « Confirmer »: `spacingM` around the page.
  Widget onConfirm() => Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: BookingPhoneLine(
        phone: '+2250700000101',
        missing: false,
        onEdit: () {},
      ),
    ),
  );

  for (final (where, subject, controls) in [
    ('a booking in MyWeli Pro', onTheBooking, ['Appeler', 'WhatsApp']),
    ('« Confirmer » in MyWeli', onConfirm, ['Modifier']),
  ]) {
    for (final (width, scale, lines) in [
      (360.0, 1.0, 1),
      (360.0, 1.3, 1),
      (360.0, 2.0, 1),
      (320.0, 1.0, 1),
      (320.0, 2.0, 2),
    ]) {
      testWidgets('$where, ${width.round()}dp at ${scale}x: the number on '
          '$lines line${lines > 1 ? 's' : ''}', (tester) async {
        await pumpAtWidth(tester, home: subject(), width: width, scale: scale);
        final drawn = linesOf(tester, shown);
        expect(drawn, hasLength(lines), reason: '$drawn');
        expect(drawn.join(' '), shown, reason: 'broken between two pairs');

        final number = tester.getRect(find.text(shown));
        expect(number.right, lessThanOrEqualTo(width));
        for (final label in controls) {
          final control = find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          );
          final box = tester.getRect(control);
          expect(box.height, greaterThanOrEqualTo(48), reason: label);
          expect(box.right, lessThanOrEqualTo(width), reason: label);
          expect(box.overlaps(number), isFalse, reason: '$label over it');
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('what a screen reader hears', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpAtWidth(tester, home: onTheBooking(), width: 360);
    // One sentence, in the order it is read: what it is, the number, what it
    // is worth.
    expect(
      find.bySemanticsLabel(
        RegExp(
          'Téléphone.*${RegExp.escape(shown)}.*Donné par le client, non vérifié',
          dotAll: true,
        ),
      ),
      findsOneWidget,
    );
    for (final label in ['Appeler', 'WhatsApp']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
        reason: label,
      );
    }
    await pumpAtWidth(tester, home: onConfirm(), width: 360);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Modifier le numéro')),
      isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
      reason: 'never a bare « Modifier »',
    );
    handle.dispose();
  });
}
