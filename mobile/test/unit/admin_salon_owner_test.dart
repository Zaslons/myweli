import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/models/admin_salon_owner.dart';
import 'package:myweli/models/admin_salon_validation.dart';

import '../support/admin_salon_validation_fixtures.dart';
import '../support/admin_salons_fixtures.dart';

/// docs/design/admin-salons-list-owner.md §2.3, §3.1, §5.2, §8 « Console »
/// item 1 — the typed reader of a Salons-list row's `owner`: absent, null and
/// present are three answers, and a value this build cannot read is the
/// first, never the second.
void main() {
  group('AdminSalonOwner.ofRow — the three answers', () {
    test('no `owner` key (an older server) is UNKNOWN, not « no owner »', () {
      final owner = AdminSalonOwner.ofRow(salonRow(owner: kNoOwnerKey));
      expect(owner, isA<AdminSalonOwnerUnknown>());
      expect(owner, AdminSalonOwner.unknown);
      expect(owner.isKnown, isFalse);
      expect(owner.contact, isNull);
    });

    test('`owner: null` is NO owner, and known', () {
      final owner = AdminSalonOwner.ofRow(salonRow(owner: null));
      expect(owner, isA<AdminSalonOwnerNone>());
      expect(owner, AdminSalonOwner.none);
      expect(owner.isKnown, isTrue);
      expect(owner.contact, isNull);
    });

    test('unknown and none are not each other', () {
      expect(AdminSalonOwner.unknown, isNot(AdminSalonOwner.none));
    });

    test('an owner with an address and a phone', () {
      final owner = AdminSalonOwner.ofRow(salonRow());
      expect(
        owner,
        const AdminSalonOwnerContact(
          accountId: 'acc_1',
          email: 'awa@example.com',
          phone: '+2250707070707',
          reviewAccount: false,
        ),
      );
      expect(owner.isKnown, isTrue);
      expect(owner.contact, same(owner));
      expect(owner.contact!.isAppleRelay, isFalse);
    });

    test('a phone only — an account older than the e-mail sign-in', () {
      final c = AdminSalonOwner.ofRow(
        salonRow(owner: ownerJson(email: null)),
      ).contact!;
      expect(c.email, isNull);
      expect(c.phone, '+2250707070707');
    });

    test('neither an address nor a phone is still an OWNER', () {
      final owner = AdminSalonOwner.ofRow(
        salonRow(owner: ownerJson(email: null, phone: null)),
      );
      expect(owner, isA<AdminSalonOwnerContact>());
      expect(owner.contact!.email, isNull);
      expect(owner.contact!.phone, isNull);
    });

    test('a blank address or phone reads as none of it', () {
      final c = AdminSalonOwner.ofRow(
        salonRow(
          owner: ownerJson(email: '', phone: '  '),
        ),
      ).contact!;
      expect(c.email, isNull);
      expect(c.phone, isNull);
    });

    test('the review account is flagged; the flag missing is false', () {
      expect(
        AdminSalonOwner.ofRow(
          salonRow(owner: ownerJson(reviewAccount: true)),
        ).contact!.reviewAccount,
        isTrue,
      );
      expect(
        AdminSalonOwner.ofRow(
          salonRow(owner: ownerJson()..remove('reviewAccount')),
        ).contact!.reviewAccount,
        isFalse,
      );
    });

    test('the address is kept as stored — its case, a relay address', () {
      final c = AdminSalonOwner.ofRow(
        salonRow(owner: ownerJson(email: kRelayAddress)),
      ).contact!;
      expect(c.email, kRelayAddress);
      expect(c.isAppleRelay, isTrue);
      expect(
        AdminSalonOwner.ofRow(
          salonRow(owner: ownerJson(email: 'Awa.Kone@Example.com')),
        ).contact!.email,
        'Awa.Kone@Example.com',
      );
    });
  });

  group('a value this build cannot read is UNKNOWN', () {
    final malformed = <String, Object?>{
      'a string': 'awa@example.com',
      'a list': [ownerJson()],
      'a number': 7,
      'a boolean': false,
      'an empty object': <String, dynamic>{},
      'no account id': ownerJson()..remove('accountId'),
      'an empty account id': ownerJson(accountId: ''),
      'an account id that is not a string': {...ownerJson(), 'accountId': 12},
      'no `email` key': ownerJson()..remove('email'),
      'no `phone` key': ownerJson()..remove('phone'),
      'an address that is not a string': {...ownerJson(), 'email': 12},
      'a phone that is not a string': {...ownerJson(), 'phone': 2250707070707},
      'a flag that is not a boolean': {...ownerJson(), 'reviewAccount': 'yes'},
    };
    for (final MapEntry(key: what, value: value) in malformed.entries) {
      test(what, () {
        final owner = AdminSalonOwner.ofRow(salonRow(owner: value));
        expect(owner, AdminSalonOwner.unknown);
        expect(owner, isNot(AdminSalonOwner.none));
        expect(AdminSalonOwner.read(value), AdminSalonOwner.unknown);
      });
    }
  });

  group('isAppleRelayAddress — « Relais Apple »', () {
    test('the ending, whatever its case', () {
      expect(isAppleRelayAddress(kRelayAddress), isTrue);
      expect(isAppleRelayAddress('ABC@PrivateRelay.AppleID.com'), isTrue);
    });

    test('nothing else', () {
      expect(isAppleRelayAddress(null), isFalse);
      expect(isAppleRelayAddress(''), isFalse);
      expect(isAppleRelayAddress('awa@example.com'), isFalse);
      expect(isAppleRelayAddress('awa@icloud.example'), isFalse);
      // The ending, not a part: a look-alike domain is not Apple's relay.
      expect(
        isAppleRelayAddress('awa@privaterelay.appleid.com.example.com'),
        isFalse,
      );
      expect(isAppleRelayAddress('awa@appleid.com'), isFalse);
      expect(
        isAppleRelayAddress('privaterelay.appleid.com@example.com'),
        isFalse,
      );
    });
  });

  group('samePhoneNumber — the salon’s phone shows only when it differs', () {
    test('the international form and the local one are one number', () {
      expect(samePhoneNumber('+225 07 07 07 07 07', '07 07 07 07 07'), isTrue);
      expect(samePhoneNumber('07 07 07 07 07', '+225 07 07 07 07 07'), isTrue);
      expect(samePhoneNumber('+2250707070707', '0707070707'), isTrue);
    });

    test('digits only: spaces, dots, dashes and brackets do not count', () {
      expect(
        samePhoneNumber('+225 07.07.07.07.07', '(07) 07-07-07-07'),
        isTrue,
      );
      expect(samePhoneNumber('+2250707070707', '+225 07 07 07 07 07'), isTrue);
    });

    test('two numbers are two numbers', () {
      expect(samePhoneNumber('+2250707070707', '+2250707070708'), isFalse);
      expect(samePhoneNumber('+2250707070707', '+2250101010101'), isFalse);
    });

    test('an ending shorter than 8 digits proves nothing', () {
      // 7 digits: « 7070707 » ends many numbers.
      expect(samePhoneNumber('+2250707070707', '7070707'), isFalse);
      expect(samePhoneNumber('+2250707070707', '07'), isFalse);
      // 8 digits, the legacy local form: enough.
      expect(samePhoneNumber('+22507070707', '07070707'), isTrue);
      expect(kSamePhoneMinDigits, 8);
    });

    test('one must END with the other, not hold it', () {
      expect(samePhoneNumber('+2250707070707', '22507070707'), isFalse);
      expect(samePhoneNumber('07070707079', '0707070707'), isFalse);
    });

    test('the very same digits are one number, even a short one', () {
      expect(samePhoneNumber('12345', '12 345'), isTrue);
    });

    test('nothing is the same as nothing', () {
      expect(samePhoneNumber(null, null), isFalse);
      expect(samePhoneNumber(null, '+2250707070707'), isFalse);
      expect(samePhoneNumber('+2250707070707', ''), isFalse);
      expect(samePhoneNumber('—', '—'), isFalse);
    });
  });

  group('ValidationOwner.reviewAccount (§3.2, §5.2)', () {
    Map<String, dynamic> owner(Map<String, dynamic>? over) =>
        detailJson(owner: over)['owner'] as Map<String, dynamic>;

    test('read from the request’s owner', () {
      expect(
        ValidationOwner.fromJson(owner({'reviewAccount': true})).reviewAccount,
        isTrue,
      );
      expect(ValidationOwner.fromJson(owner(null)).reviewAccount, isFalse);
    });

    test('absent — a server older than B20.1’s backend — is false', () {
      final json = owner(null)..remove('reviewAccount');
      expect(json.containsKey('reviewAccount'), isFalse);
      final read = ValidationOwner.fromJson(json);
      expect(read.reviewAccount, isFalse);
      expect(read.email, 'awa@example.com');
    });

    test('two owners that differ by the flag alone are not equal', () {
      expect(
        ValidationOwner.fromJson(owner({'reviewAccount': true})),
        isNot(ValidationOwner.fromJson(owner({'reviewAccount': false}))),
      );
    });

    test('the whole detail still reads, with or without an owner', () {
      expect(
        SalonValidationDetail.fromJson(detailJson()).owner!.reviewAccount,
        isFalse,
      );
      expect(
        SalonValidationDetail.fromJson(detailJson(noOwner: true)).owner,
        isNull,
      );
    });
  });
}
