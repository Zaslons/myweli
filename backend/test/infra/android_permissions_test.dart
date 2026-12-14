import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// No library adds a permission to our Android apps without us.
///
/// ## Why this file exists
///
/// Google sign-in's library brought `USE_BIOMETRIC` and `USE_FINGERPRINT` into
/// both apps' merged manifests, and nobody had decided on either: no line of
/// ours names them, so no source pin could see them
/// (docs/design/consumer-store-packet.md §10 F5, decision 305). CI's `apk-size`
/// job therefore compares the BUILT APK's permissions with the list in
/// `tool/verify_android_permissions.sh`, both ways. This file:
///
/// 1. runs the script's verdicts on saved badgings, so its refusal paths run
///    on every PR and not only on the day the APK goes wrong;
/// 2. pins CI's step: after the build, on the APK, and impossible to skip.
///
/// CI builds the client only. MyWeli Pro's list is exercised here and read on
/// the AAB before each upload (docs/design/android-play-release.md, step 5).

const _script = 'verify_android_permissions.sh';
const _apk = 'build/app/outputs/flutter-apk/app-consumer-release.apk';

String _package(String id) =>
    "package: name='$id' versionCode='1' versionName='0.0.2' "
    "platformBuildVersionName='16' platformBuildVersionCode='36' "
    "compileSdkVersion='36' compileSdkVersionCodename='16'";

String _uses(String permission) => "uses-permission: name='$permission'";

/// The permissions of two release APKs (arm64) built on 2026-11-27, as
/// `aapt2 dump badging` printed them, without the two that were removed.
List<String> _badging(String id) => [
  _package(id),
  if (id == 'com.myweli.pro') _uses('android.permission.ACCESS_FINE_LOCATION'),
  _uses('android.permission.INTERNET'),
  _uses('android.permission.ACCESS_COARSE_LOCATION'),
  _uses('android.permission.POST_NOTIFICATIONS'),
  _uses('android.permission.WAKE_LOCK'),
  _uses('android.permission.ACCESS_NETWORK_STATE'),
  _uses('android.permission.VIBRATE'),
  _uses('com.google.android.c2dm.permission.RECEIVE'),
  _uses('$id.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'),
  "  uses-feature: name='android.hardware.location'",
];

/// The defect itself, as both APKs carried it.
final _fingerprint = [
  _uses('android.permission.USE_BIOMETRIC'),
  _uses('android.permission.USE_FINGERPRINT'),
];

/// A shell script without its comments or progress lines: a flag quoted in
/// an `echo` describing the command is not the command
/// (myweli-verification-guardrails §2, learned on release_build.sh).
String _code(String shell) => shell
    .split('\n')
    .map((l) {
      final t = l.trimLeft();
      return t.startsWith('#') || t.startsWith('echo ') ? '' : l;
    })
    .join('\n');

void main() {
  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;

  Future<ProcessResult> verdict(List<String> lines) async {
    final dir = await Directory.systemTemp.createTemp('permissions-badging');
    try {
      final file = File('${dir.path}/badging.txt')
        ..writeAsStringSync('${lines.join('\n')}\n');
      return await Process.run('bash', [
        '$root/tool/$_script',
        '--badging',
        file.path,
      ]);
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  group('the script judges the badging', () {
    for (final id in ['com.myweli.app', 'com.myweli.pro']) {
      test('$id: accepts its own list', () async {
        final r = await verdict(_badging(id));
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      });

      for (final line in _fingerprint) {
        test('$id: refuses « $line » (the defect itself)', () async {
          final r = await verdict([..._badging(id), line]);
          expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
          expect(r.stderr, contains(line.split("'")[1]));
        });
      }

      test('$id: refuses a list with one permission less', () async {
        final r = await verdict([
          for (final l in _badging(id))
            if (!l.contains('POST_NOTIFICATIONS')) l,
        ]);
        expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
        expect(r.stderr, contains('POST_NOTIFICATIONS'));
      });
    }

    test('the client is refused Pro’s precise location', () async {
      final r = await verdict([
        ..._badging('com.myweli.app'),
        _uses('android.permission.ACCESS_FINE_LOCATION'),
      ]);
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    });

    for (final form in [
      "uses-permission-sdk-23: name='android.permission.CAMERA'",
      "uses-permission: name='android.permission.CAMERA' maxSdkVersion='30'",
    ]) {
      test('refuses another form: $form', () async {
        final r = await verdict([..._badging('com.myweli.app'), form]);
        expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      });
    }

    test(
      'an empty or foreign read is no verdict (exit 2), not a pass',
      () async {
        for (final lines in [
          <String>[],
          _badging('com.myweli.app').skip(1).toList(),
          _badging('com.example.other'),
        ]) {
          final r = await verdict(lines);
          expect(r.exitCode, 2, reason: '$lines: ${r.stdout}${r.stderr}');
        }
      },
    );
  });

  group('CI reads the built APK, after the build, and cannot skip it', () {
    final ci =
        loadYaml(File('$root/.github/workflows/ci.yml').readAsStringSync())
            as YamlMap;
    final job = (ci['jobs'] as YamlMap)['apk-size'] as YamlMap?;
    final List<Object?> steps = job == null
        ? const []
        : (job['steps'] as YamlList).toList();
    String run(Object? step) => _code('${(step as YamlMap)['run'] ?? ''}');

    int index(String what, bool Function(String run) matches) {
      final found = [
        for (var i = 0; i < steps.length; i++)
          if (matches(run(steps[i]))) i,
      ];
      expect(found, hasLength(1), reason: 'apk-size: exactly one step $what');
      return found.single;
    }

    test('the script runs on the CLIENT release APK, after the build', () {
      expect(job, isNotNull, reason: 'ci.yml lost its apk-size job');
      expect(job!.containsKey('if'), isFalse);
      expect(job.containsKey('continue-on-error'), isFalse);

      final build = index(
        'builds the client release APK',
        (r) =>
            r.contains('flutter build apk') &&
            r.contains('--release') &&
            r.contains('--flavor consumer'),
      );
      final check = index(
        'runs $_script on the APK',
        (r) => r.contains('../tool/$_script $_apk'),
      );
      expect(
        check,
        greaterThan(build),
        reason: 'before the build it reads nothing — or a stale file',
      );

      final step = steps[check] as YamlMap;
      expect(step.containsKey('if'), isFalse, reason: '${step['name']}');
      expect(
        step.containsKey('continue-on-error'),
        isFalse,
        reason: '${step['name']}',
      );
      expect(
        run(step),
        isNot(contains('|| true')),
        reason: '${step['name']}: a refusal must fail the job',
      );
    });
  });
}
