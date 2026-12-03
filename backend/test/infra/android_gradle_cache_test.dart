import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Maven Central refusing a runner does not lose the APK job.
///
/// ## Why this file exists
///
/// Every run of CI's `apk-size` job asked the Maven repositories for the same
/// files again, and Maven Central blocks addresses that ask too much: from
/// 2026-11-25 to 2026-12-03 it answered 429 to 11 of the 46 builds GitHub ran
/// at AWS, which were lost, and to none of the 340 at Azure. The job now
/// restores those files from a cache that `main` writes.
///
/// A cache fails in silence: the job goes back to downloading, or builds from
/// files an upgrade replaced, and stays green either way. This file pins what
/// keeps it from doing so:
///
/// 1. the key moves when Flutter, Gradle, AGP or Kotlin does, and a partial
///    match never crosses one of them;
/// 2. every file the key reads exists: `hashFiles` of a path that is gone is
///    an empty string, not an error;
/// 3. the versions are written in those files and nowhere else;
/// 4. the restore is before the build, the save after it, of the same folder
///    under the same key, and only `main` writes.
///
/// What it cannot see is whether GitHub has an entry to give back. The job's
/// log does: « Cache restored from key ».

const _folder = '~/.gradle/caches/modules-2';
const _settings = 'mobile/android/settings.gradle.kts';
const _wrapper = 'mobile/android/gradle/wrapper/gradle-wrapper.properties';

void main() {
  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;
  final ci =
      loadYaml(File('$root/.github/workflows/ci.yml').readAsStringSync())
          as YamlMap;
  final job = (ci['jobs'] as YamlMap)['apk-size'] as YamlMap?;
  final steps = job == null
      ? const <YamlMap>[]
      : (job['steps'] as YamlList).cast<YamlMap>().toList();

  /// The one step of the job that [matches].
  int index(String what, bool Function(YamlMap step) matches) {
    final found = [
      for (var i = 0; i < steps.length; i++)
        if (matches(steps[i])) i,
    ];
    expect(found, hasLength(1), reason: 'apk-size: exactly one step $what');
    return found.single;
  }

  int uses(String action) =>
      index('uses $action', (s) => '${s['uses'] ?? ''}'.startsWith('$action@'));
  Map<Object?, Object?> inputs(int step) => steps[step]['with'] as YamlMap;

  /// The files `hashFiles(…)` reads in [expression].
  List<String> hashed(String expression) => [
    for (final call in RegExp(r'hashFiles\(([^)]*)\)').allMatches(expression))
      for (final path in RegExp("'([^']*)'").allMatches(call[1]!)) path[1]!,
  ];

  test('the job is still there', () {
    expect(job, isNotNull, reason: 'ci.yml lost its apk-size job');
  });

  group('an upgrade cannot keep the old files', () {
    late String key;
    late String partial;
    setUp(() {
      final restore = inputs(uses('actions/cache/restore'));
      key = '${restore['key']}';
      partial = '${restore['restore-keys']}'.trim();
    });

    test('a partial match is the same Flutter, Gradle, AGP and Kotlin', () {
      expect(partial.split('\n'), hasLength(1));
      expect(partial, contains(r'${{ steps.flutter.outputs.VERSION }}'));
      expect(hashed(partial), unorderedEquals([_settings, _wrapper]));
    });

    test('the full key is that, then everything else Gradle reads', () {
      expect(key, startsWith(partial));
      // Listed from the disk: a build file, a version catalogue or a buildSrc
      // added later is in the key, or this is red.
      final android = Directory('$root/mobile/android');
      final gradle =
          [
            for (final f in android.listSync(recursive: true).whereType<File>())
              f.path.substring('$root/'.length),
          ].where((path) {
            final parts = path.split('/');
            return !parts.any((p) => p.startsWith('.') || p == 'build') &&
                (RegExp(r'\.(gradle|gradle\.kts|toml)$').hasMatch(path) ||
                    parts.last == 'gradle.properties' ||
                    parts.last == 'gradle-wrapper.properties');
          });
      expect(gradle, contains(_settings));
      expect(hashed(key), unorderedEquals({...gradle, 'mobile/pubspec.lock'}));
    });

    test('the Flutter in the key is the one the job installs', () {
      final flutter = uses('subosito/flutter-action');
      expect(steps[flutter]['id'], 'flutter');
      expect(flutter, lessThan(uses('actions/cache/restore')));
    });

    test('every file the key reads exists', () {
      // hashFiles of a path that is gone is an empty string: the key would
      // stop moving, and nothing would say so.
      expect(hashed(key), isNotEmpty);
      for (final path in hashed(key)) {
        expect(File('$root/$path').existsSync(), isTrue, reason: path);
      }
    });

    test('the versions are written there and nowhere else', () {
      final settings = File('$root/$_settings').readAsStringSync();
      for (final plugin in [
        'com.android.application',
        'org.jetbrains.kotlin.android',
      ]) {
        expect(
          RegExp(
            '^\\s*id\\("${RegExp.escape(plugin)}"\\) version "[0-9.]+"',
            multiLine: true,
          ).allMatches(settings),
          hasLength(1),
          reason: '$plugin: its version left $_settings, follow it in the key',
        );
      }
      expect(
        File('$root/$_wrapper').readAsStringSync(),
        matches(RegExp(r'^distributionUrl=.*gradle-[0-9.]+-', multiLine: true)),
      );
    });
  });

  group('what is restored is what was downloaded', () {
    test('restored before the build, saved after it, the same folder', () {
      final restore = uses('actions/cache/restore');
      final save = uses('actions/cache/save');
      final build = index(
        'builds the release APK',
        (s) => '${s['run'] ?? ''}'.trim().startsWith('flutter build apk'),
      );
      expect(restore, lessThan(build));
      expect(save, greaterThan(build));
      expect(inputs(restore)['path'], _folder);
      expect(inputs(save)['path'], _folder);
    });

    test(
      'the restore cannot be skipped, and an empty cache is not a failure',
      () {
        final restore = steps[uses('actions/cache/restore')];
        expect(restore.containsKey('if'), isFalse);
        // The first run after an upgrade has nothing to restore and downloads.
        expect(
          inputs(
            uses('actions/cache/restore'),
          ).containsKey('fail-on-cache-miss'),
          isFalse,
        );
      },
    );

    test('only main writes, under the key that was looked for', () {
      final restore = steps[uses('actions/cache/restore')];
      final save = steps[uses('actions/cache/save')];
      expect(restore['id'], 'gradle');
      expect(
        save['if'],
        "github.ref == 'refs/heads/main' && "
        "steps.gradle.outputs.cache-hit != 'true'",
      );
      expect(
        (save['with'] as YamlMap)['key'],
        r'${{ steps.gradle.outputs.cache-primary-key }}',
      );
    });
  });
}
