import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_source.dart';

/// Where the client app shows each label that the texts sent to Apple and
/// Google quote (`docs/design/app-store-forms-client.md` §6,
/// `docs/design/play-store-forms.md` §8.2). One list for the two stores.
///
/// **The button, not the word.** Several of these words are in their file twice:
/// « Supprimer mon compte » is the tile AND the title of the dialog it opens.
/// Looking for the word alone, the tile could be renamed and the test stay green
/// (found by the review of 2026-12-04, which did it). So each label comes with
/// the code that puts it on the thing the reviewer touches or reads.
///
/// What this cannot see: whether that widget is drawn. A renamed field or a
/// rewrapped call turns it red for a repair, on purpose: someone looks.
const Map<String, List<({String file, String code})>> clientLabels = {
  'Accueil': [(file: _tabs, code: "Icons.home, 'Accueil', '/home'")],
  'Carte': [(file: _tabs, code: "Icons.map, 'Carte', '/carte'")],
  'Rendez-vous': [
    (file: _tabs, code: "Icons.calendar_today, 'Rendez-vous', '/bookings'"),
  ],
  'Actu': [
    (file: _tabs, code: "Icons.notifications_none, 'Actu', '/notifications'"),
  ],
  // Signed out, the profile's button; then the code step's.
  'Se connecter': [
    (file: _profile, code: "AppButton( text: 'Se connecter',"),
    (file: _login, code: "AppButton( text: 'Se connecter',"),
  ],
  'Votre e-mail': [(file: _login, code: "label: 'Votre e-mail',")],
  'Continuer avec e-mail': [
    (file: _login, code: "AppButton( text: 'Continuer avec e-mail',"),
  ],
  'Code à 6 chiffres': [(file: _login, code: "label: 'Code à 6 chiffres',")],
  'Continuer avec Apple': [
    (file: _login, code: "AppButton( text: 'Continuer avec Apple',"),
  ],
  'Continuer avec Google': [
    (file: _login, code: "AppButton( text: 'Continuer avec Google',"),
  ],
  // The chip of a booking the salon has not accepted.
  'En attente': [
    (
      file: 'lib/core/utils/status_labels.dart',
      code: "AppointmentStatus.pending => 'En attente',",
    ),
  ],
  'Annuler le rendez-vous': [
    (
      file: 'lib/screens/appointments/appointment_detail_screen.dart',
      code: "AppButton( text: 'Annuler le rendez-vous',",
    ),
  ],
  'Signaler': [
    (
      file: 'lib/widgets/review/review_tile.dart',
      code: "child: Text( 'Signaler',",
    ),
  ],
  'Aide & Support': [(file: _profile, code: "title: 'Aide & Support',")],
  'Près de moi': [
    (
      file: 'lib/widgets/common/commune_picker_sheet.dart',
      code: "title: const Text('Près de moi'),",
    ),
  ],
  // On iPhone; Android's is « Activer » (consumer-location.md §16).
  'Continuer': [
    (
      file: 'lib/screens/map/map_screen.dart',
      code: "? [_BannerAction('Continuer', idle ? _readFromBanner : null)]",
    ),
  ],
  // The tile, not the title of the dialog it opens.
  'Supprimer mon compte': [
    (file: _profile, code: "title: 'Supprimer mon compte', danger: true,"),
  ],
  'Supprimer définitivement': [
    (file: _profile, code: "confirmLabel: 'Supprimer définitivement',"),
  ],
};

/// The labels only the closed test's guides quote (`play-store-forms.md` §8.6).
/// Apart from [clientLabels], which Apple's notes quote whole: a label that
/// leaves those notes is a step that left, and their test counts on it.
const Map<String, List<({String file, String code})>> testerLabels = {
  // The bar of a salon's page, not the smaller ones of its team and reviews.
  'Réserver': [
    (
      file: 'lib/screens/providers/provider_detail_screen.dart',
      code: "label: const Text('Réserver'),",
    ),
  ],
  'Confirmer': [
    (
      file: 'lib/screens/booking/booking_hub_screen.dart',
      code: "child: const Text('Confirmer'),",
    ),
  ],
  'Confirmer la réservation': [
    (file: _confirm, code: "AppButton( text: 'Confirmer la réservation',"),
  ],
  // The line that says how much, before the booking is made.
  'Acompte': [(file: _confirm, code: "label: 'Acompte (\${")],
  'Modifier le profil': [
    (file: _profile, code: "title: 'Modifier le profil',"),
  ],
  'Nom': [(file: _editProfile, code: "AppTextField( label: 'Nom',")],
  'Enregistrer': [
    (file: _editProfile, code: "AppButton( text: 'Enregistrer',"),
  ],
};

const _tabs = 'lib/widgets/common/consumer_bottom_nav.dart';
const _login = 'lib/screens/auth/login_screen.dart';
const _profile = 'lib/screens/profile/profile_screen.dart';
const _editProfile = 'lib/screens/profile/edit_profile_screen.dart';
const _confirm = 'lib/screens/booking/booking_confirmation_screen.dart';

/// A file's code, comments gone, on one line.
String oneLine(String path) => stripDartComments(
  File(path).readAsStringSync(),
).replaceAll(RegExp(r'\s+'), ' ');

/// Every « label » of [text] is in [clientLabels] (or [more], or [sentences],
/// which the caller checks itself), and is where the list says. Answers the labels found.
Set<String> expectClientLabels(
  String text, {
  Set<String> sentences = const {},
  Map<String, List<({String file, String code})>> more = const {},
}) {
  final quoted = {
    for (final m in RegExp(r'«\s*([^»]*?)\s*»').allMatches(text)) m.group(1)!,
  };
  expect(quoted, isNotEmpty, reason: 'no « label » read');
  for (final label in quoted.difference(sentences)) {
    final places = clientLabels[label] ?? more[label];
    expect(
      places,
      isNotNull,
      reason: '« $label » is quoted to a store and is in no list of the app',
    );
    for (final (:file, :code) in places!) {
      expect(
        oneLine(file),
        contains(code),
        reason:
            '« $label » is quoted to a store and is no longer on that button '
            'or field of $file. The reviewer follows these words.',
      );
    }
  }
  return quoted;
}
