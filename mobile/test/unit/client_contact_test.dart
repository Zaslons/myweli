import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/appointment.dart';

/// `Appointment.clientContact` — the number a client gave, on the one booking
/// their salon opens (docs/design/client-phone-for-salon.md §3.2, §6).
void main() {
  Map<String, dynamic> booking([Object? contact = _absent]) => {
    'id': 'a1',
    'userId': 'u1',
    'providerId': 'p1',
    'serviceIds': ['s1'],
    'appointmentDate': '2026-12-04T10:00:00.000Z',
    'status': 'confirmed',
    'totalPrice': 15000,
    'createdAt': '2026-12-01T10:00:00.000Z',
    if (contact != _absent) 'clientContact': contact,
  };

  test('read with whether it was proven, and kept through a round trip', () {
    for (final verified in [false, true]) {
      final a = Appointment.fromJson(
        booking({'phone': '+2250700000101', 'verified': verified}),
      );
      expect(
        a.clientContact,
        ClientContact(phone: '+2250700000101', verified: verified),
      );
      expect(Appointment.fromJson(a.toJson()).clientContact, a.clientContact);
    }
  });

  test('absent: null, and it is not written', () {
    final a = Appointment.fromJson(booking());
    expect(a.clientContact, isNull);
    expect(a.toJson().containsKey('clientContact'), isFalse);
  });

  test('anything else is no contact — the booking opens all the same', () {
    for (final odd in <Object?>[
      null,
      'nope',
      12,
      <Object?>[],
      <String, Object?>{},
      {'verified': true},
      {'phone': '', 'verified': true},
      {'phone': null, 'verified': false},
      {'phone': 2250700000101, 'verified': true},
    ]) {
      final a = Appointment.fromJson(booking(odd));
      expect(a.clientContact, isNull, reason: '$odd');
      expect(a.id, 'a1');
    }
  });

  test(
    '« proven » is the server’s plain true, and nothing that looks like it',
    () {
      for (final odd in <Object?>['true', 1, null, 'yes']) {
        final a = Appointment.fromJson(
          booking({'phone': '+2250700000101', 'verified': odd}),
        );
        expect(a.clientContact!.verified, isFalse, reason: '$odd');
      }
    },
  );

  test('part of the booking’s identity, and carried by a change to it', () {
    final bare = Appointment.fromJson(booking());
    const contact = ClientContact(phone: '+2250700000101', verified: false);
    final reachable = bare.copyWith(clientContact: contact);
    expect(reachable, isNot(bare));
    expect(
      reachable.copyWith(status: AppointmentStatus.completed).clientContact,
      contact,
    );
    expect(reachable.clientPhone, isNull, reason: 'never the guest’s key');
    expect(reachable.copyWith(clearClientContact: true), bare);
    expect(reachable.providerId, const SalonId('p1'));
  });
}

const _absent = Object();
