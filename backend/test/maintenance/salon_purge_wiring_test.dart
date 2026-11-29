import 'dart:io';

import 'package:myweli_backend/src/maintenance/salon_purge_repository.dart';
import 'package:myweli_backend/src/maintenance/salon_purge_service.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// The salon purge is wired where production builds it (B0.24,
/// deleted-owner-salon-purge.md §6.7, test 22): the composition root, the
/// tick, the deletion and the manifests.
///
/// **The behavioural tests cannot catch an omission.** The deletion's
/// `purgeQueue`, `purgeNotifier` and `purgeMode` are OPTIONAL constructor
/// parameters, so a missing one compiles and every test that builds its own
/// stays green: no deleted owner's salon is ever stamped, and the job finds
/// it only by its absence of owner. A repository left in memory in
/// production would purge nothing, ever, and say zeros. The idiom of
/// `salon_place_notice_wiring_test.dart`.
void main() {
  // Comments stripped BEFORE matching: the DI site's comments name what
  // this test looks for.
  String code(String path) => File(path)
      .readAsStringSync()
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
      .replaceAll(RegExp(r'//[^\n]*'), '');

  final src = code('lib/src/dependencies.dart');
  final flat = src.replaceAll(RegExp(r'\s+'), ' ');

  String construction(String name) {
    final open = RegExp('=\\s*$name\\(').firstMatch(src);
    expect(open, isNotNull, reason: '$name is constructed in dependencies');
    final end = src.indexOf(');', open!.start);
    expect(end, isNonNegative, reason: '$name construction is terminated');
    return src.substring(open.start, end).replaceAll(RegExp(r'\s+'), ' ');
  }

  test('the repository is Postgres whenever there is a database', () {
    expect(
      flat,
      contains(
        'final SalonPurgeRepository salonPurgeRepository = _pool == null '
        '? InMemorySalonPurgeRepository() '
        ': PostgresSalonPurgeRepository(_pool!);',
      ),
    );
  });

  test('the service: that repository, the real storage, the notifier, the '
      'mode and the limit from the environment', () {
    final c = construction('SalonPurgeService');
    expect(
      c,
      contains(
        'SalonPurgeService( salonPurgeRepository, storageService, '
        'salonPurgeNotifier, mode: salonPurgeMode, '
        'maxPerRun: salonPurgeMaxPerRun,',
      ),
    );
    expect(flat, contains("_envOrNull('SALON_PURGE_MODE')"));
    expect(flat, contains("_envOrNull('SALON_PURGE_MAX_PER_RUN')"));
    expect(
      construction('SalonPurgeNotifier'),
      contains(
        'SalonPurgeNotifier( membershipRepository, providersRepository, '
        'emailProvider,',
      ),
      reason: 'the budgeted provider, as every send',
    );
  });

  // §6.9: the summary line is the only way a night can be read. A `log:`
  // handed in here would replace `print`, and a no-op one would swallow it
  // with every test still green.
  test('production keeps the summary line: no log override, so print', () {
    expect(construction('SalonPurgeService'), isNot(contains('log:')));
  });

  // The rehearsal reads filter on the line's prefix. A rename in the code
  // alone would leave the documented command reading nothing — a silence
  // that looks exactly like a purge that never ran.
  for (final path in [
    '../docs/design/deleted-owner-salon-purge.md',
    '../docs/DEPLOYMENT.md',
  ]) {
    test('$path reads the summary line by the prefix the code prints', () {
      expect(
        File(path).readAsStringSync(),
        contains('textPayload:"${SalonPurgeService.kSummaryPrefix}"'),
      );
    });
  }

  test('the tick runs it, last', () {
    final tick = construction('MaintenanceTick');
    expect(tick, contains('salonPurge: salonPurgeService.run'));
    expect(
      tick.indexOf('salonPurge:'),
      greaterThan(tick.indexOf('demoReset:')),
    );
  });

  test('the deletion stamps with the same repository, notifier and mode', () {
    final c = construction('ProviderAccountService');
    for (final arg in [
      'purgeQueue: salonPurgeRepository',
      'purgeNotifier: salonPurgeNotifier',
      'purgeMode: salonPurgeMode',
    ]) {
      expect(c, contains(arg), reason: arg);
    }
  });

  // The manifest is where real purges are switched on (§6.6 step 4), so its
  // value must be one the code reads — a typo would quietly rehearse.
  for (final (name, path) in [
    ('production', '../infra/gcp/service.yaml'),
    ('staging', '../infra/gcp/service-staging.yaml'),
  ]) {
    test('$name declares SALON_PURGE_MODE, and its value is a real mode', () {
      final doc = loadYaml(File(path).readAsStringSync()) as YamlMap;
      final containers =
          ((doc['spec'] as YamlMap)['template'] as YamlMap)['spec'] as YamlMap;
      final env = <String, String?>{};
      for (final c in containers['containers'] as YamlList) {
        for (final e in ((c as YamlMap)['env'] as YamlList?) ?? YamlList()) {
          final m = e as YamlMap;
          env[m['name'] as String] = m['value']?.toString();
        }
      }
      expect(env.containsKey('SALON_PURGE_MODE'), isTrue);
      final raw = env['SALON_PURGE_MODE']!;
      expect(
        SalonPurgeMode.values.map((m) => m.name),
        contains(raw.trim().toLowerCase()),
        reason: 'a mistyped mode runs as rehearse — read it here instead',
      );
    });

    // §6.6 steps 4–5: real purges start limited to one salon a night, and the
    // limit is raised only on the owner's yes. `dependencies.dart` reads it
    // with `int.tryParse(...) ?? 10`, so a value it cannot parse, or none at
    // all, would quietly allow ten — the limit must be declared, a string (an
    // env value is one, #824), and a whole number from 1 to the default.
    test('$name: `execute` only with SALON_PURGE_MAX_PER_RUN declared, '
        'quoted, and 1 to ${SalonPurgeService.kDefaultMaxPerRun}', () {
      final doc = loadYaml(File(path).readAsStringSync()) as YamlMap;
      final containers =
          ((doc['spec'] as YamlMap)['template'] as YamlMap)['spec'] as YamlMap;
      final values = <String, Object?>{};
      for (final c in containers['containers'] as YamlList) {
        for (final e in ((c as YamlMap)['env'] as YamlList?) ?? YamlList()) {
          final m = e as YamlMap;
          values[m['name'] as String] = m['value'];
        }
      }
      final mode = SalonPurgeMode.parse(values['SALON_PURGE_MODE']?.toString());
      if (mode != SalonPurgeMode.execute) return;
      expect(
        values.containsKey('SALON_PURGE_MAX_PER_RUN'),
        isTrue,
        reason: 'execute with no limit declared purges up to the default',
      );
      final limit = values['SALON_PURGE_MAX_PER_RUN'];
      expect(
        limit,
        isA<String>(),
        reason: 'quote it: an env value is a string',
      );
      final n = int.tryParse((limit! as String).trim());
      expect(n, isNotNull, reason: 'an unparseable limit falls back to 10');
      expect(n, inInclusiveRange(1, SalonPurgeService.kDefaultMaxPerRun));
    });
  }

  test('production purges for real, one salon a night (§6.6 step 4)', () {
    final text = File('../infra/gcp/service.yaml').readAsStringSync();
    final doc = loadYaml(text) as YamlMap;
    final containers =
        ((doc['spec'] as YamlMap)['template'] as YamlMap)['spec'] as YamlMap;
    final values = <String, Object?>{};
    for (final c in containers['containers'] as YamlList) {
      for (final e in ((c as YamlMap)['env'] as YamlList?) ?? YamlList()) {
        final m = e as YamlMap;
        values[m['name'] as String] = m['value'];
      }
    }
    expect(values['SALON_PURGE_MODE'], 'execute');
    expect(values['SALON_PURGE_MAX_PER_RUN'], '1');
  });
}
