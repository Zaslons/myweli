import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// A cut download of the Android NDK does not lose the APK job.
///
/// ## Why this file exists
///
/// The runner image does not carry the NDK the Android build asks for, so
/// `flutter build apk` downloaded it (722 MB) on every run, once. Twice on
/// 2026-12-03 the connection was cut: sdkmanager took the short file for the
/// whole one, failed to unzip it and exited 1, and the job was lost with
/// nothing wrong in the diff. `tool/install_android_ndk.sh` installs that NDK
/// before the build, in three attempts at most. This file:
///
/// 1. runs the script against a fake SDK whose sdkmanager fails as the real one
///    did: exit 1, a folder at the NDK's path holding only `.installer`. The
///    same leftover was read on disk after the real sdkmanager (22.0) had its
///    connection cut by a proxy, on 2026-12-03;
/// 2. holds the version to one source: a Flutter that asks for another NDK gets
///    that other one, and a version the script cannot read is a refusal;
/// 3. pins CI's step: before the build, and impossible to skip.

const _script = 'install_android_ndk.sh';
const _version = '28.2.13676358';

/// A shell script without its comments or progress lines: a command quoted in
/// an `echo` is not the command (myweli-verification-guardrails §2).
String _code(String shell) => shell
    .split('\n')
    .map((l) {
      final t = l.trimLeft();
      return t.startsWith('#') || t.startsWith('echo ') ? '' : l;
    })
    .join('\n');

/// A repository, a Flutter and an Android SDK, all fake, around the real
/// script. [attempts] is what sdkmanager does, call by call; the last one
/// repeats.
class _World {
  _World(
    String root, {
    required this.attempts,
    this.flutterNdk = '    val ndkVersion: String = "$_version"',
    this.appNdk = '    ndkVersion = flutter.ndkVersion',
  }) {
    _write(
      'repo/tool/$_script',
      File('$root/tool/$_script').readAsStringSync(),
    );
    _write('repo/mobile/android/app/build.gradle.kts', '''
android {
    namespace = "com.myweli.myweli"
$appNdk
}
''');
    _write('flutter/bin/flutter', '#!/bin/bash\nexit 99\n', executable: true);
    _write(
      'flutter/packages/flutter_tools/gradle/src/main/kotlin/'
          'FlutterExtension.kt',
      '''
open class FlutterExtension {
    /** Sets the ndkVersion used by default in Flutter app projects. */
$flutterNdk

    val targetSdkVersion: Int = 36
}
''',
    );
    // The pauses between attempts are real time on CI and none here.
    _write(
      'flutter/bin/sleep',
      '#!/bin/bash\necho "\$1" >> "${dir.path}/pauses"\n',
      executable: true,
    );
    for (final (i, what) in attempts.indexed) {
      _write('behaviour/${i + 1}', what.name);
    }
    _write('sdk/cmdline-tools/latest/bin/sdkmanager', '''
#!/bin/bash
echo "\$*" >> "${dir.path}/calls"
n=\$(wc -l < "${dir.path}/calls" | tr -d ' ')
last=${attempts.length}
[[ \$n -le \$last ]] || n=\$last
ndk="\$(sed -nE 's/.*ndk;([^ ]+).*/\\1/p' <<<"\$*")"
target="${dir.path}/sdk/ndk/\$ndk"
[[ -e "\$target" ]] && echo "\$n" >> "${dir.path}/found-leftovers"
case "\$(cat "${dir.path}/behaviour/\$n")" in
  cut)
    mkdir -p "\$target/.installer"
    echo 'Warning: An error occurred while preparing SDK package NDK (Side by side) 28.2.13676358: Error reading Zip content from a SeekableByteChannel.'
    exit 1 ;;
  nothing) exit 0 ;;
  installs)
    mkdir -p "\$target"
    echo "Pkg.Revision = \$ndk" > "\$target/source.properties" ;;
esac
''', executable: true);
  }

  final Directory dir = Directory.systemTemp.createTempSync('ndk-install');
  final List<_Sdk> attempts;
  final String flutterNdk;
  final String appNdk;

  void _write(String path, String content, {bool executable = false}) {
    final file = File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    if (executable) Process.runSync('chmod', ['+x', file.path]);
  }

  List<String> _lines(String name) {
    final file = File('${dir.path}/$name');
    return file.existsSync() ? file.readAsLinesSync() : const [];
  }

  /// What sdkmanager was asked, one line per call.
  List<String> get calls => _lines('calls');

  /// The calls that started on top of what an earlier one had left.
  List<String> get foundLeftovers => _lines('found-leftovers');

  List<String> get pauses => _lines('pauses');

  bool installed(String version) =>
      File('${dir.path}/sdk/ndk/$version/source.properties').existsSync();

  ProcessResult run() => Process.runSync(
    'bash',
    ['${dir.path}/repo/tool/$_script'],
    environment: {
      'PATH': '${dir.path}/flutter/bin:${Platform.environment['PATH']}',
      'ANDROID_HOME': '${dir.path}/sdk',
    },
  );
}

enum _Sdk {
  /// The defect: the connection was cut, exit 1, `.installer` left behind.
  cut,

  /// Exit 0 with nothing on disk: the exit code alone is no proof.
  nothing,
  installs,
}

void main() {
  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;

  _World world({
    List<_Sdk> attempts = const [_Sdk.installs],
    String? flutterNdk,
    String? appNdk,
  }) {
    final w = flutterNdk != null
        ? _World(root, attempts: attempts, flutterNdk: flutterNdk)
        : appNdk != null
        ? _World(root, attempts: attempts, appNdk: appNdk)
        : _World(root, attempts: attempts);
    addTearDown(() => w.dir.deleteSync(recursive: true));
    return w;
  }

  group('the script survives a cut download', () {
    test('the first attempt is enough when nothing is cut', () {
      final w = world();
      final r = w.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(w.calls, ['--sdk_root=${w.dir.path}/sdk --install ndk;$_version']);
      expect(w.pauses, isEmpty);
      expect(r.stdout, isNot(contains('::warning::')));
    });

    test('a cut download is tried again, on a clean folder, and said on the '
        "run's page", () {
      final w = world(attempts: [_Sdk.cut, _Sdk.installs]);
      final r = w.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(w.calls, hasLength(2));
      expect(w.foundLeftovers, isEmpty);
      expect(w.installed(_version), isTrue);
      expect(r.stdout, contains('::warning::NDK $_version: attempt 1 of 3'));
    });

    test('the attempts are bounded: the third failure fails the job', () {
      final w = world(attempts: [_Sdk.cut]);
      final r = w.run();
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      expect(w.calls, hasLength(3));
      expect(w.pauses, ['15', '30']);
      expect(r.stderr, contains('::error::'));
    });

    test('sdkmanager that says yes and installs nothing is a failure', () {
      final w = world(attempts: [_Sdk.nothing]);
      final r = w.run();
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      expect(w.calls, hasLength(3));
    });

    test('an NDK that is already there is not downloaded again', () {
      final w = world();
      expect(w.run().exitCode, 0);
      final again = w.run();
      expect(again.exitCode, 0, reason: '${again.stdout}${again.stderr}');
      expect(w.calls, hasLength(1));
    });
  });

  group('the version has one source: the build', () {
    test('a Flutter that asks for another NDK gets that one', () {
      final w = world(
        flutterNdk: '    val ndkVersion: String = "30.1.2345678"',
      );
      final r = w.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(w.calls.single, endsWith('ndk;30.1.2345678'));
      expect(w.installed('30.1.2345678'), isTrue);
    });

    for (final (what, line) in [
      ('its own version', '    ndkVersion = "27.0.12077973"'),
      ('no version', ''),
      (
        'two versions',
        '    ndkVersion = flutter.ndkVersion\n    ndkVersion = "27.0.12077973"',
      ),
      ('a version in a comment only', '    // ndkVersion = flutter.ndkVersion'),
    ]) {
      test('an app that names $what is a refusal, not a guess', () {
        final w = world(appNdk: line);
        final r = w.run();
        expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
        expect(r.stderr, contains('ndkVersion = flutter.ndkVersion'));
        expect(w.calls, isEmpty);
      });
    }

    for (final (what, line) in [
      ('gone', ''),
      ('computed', '    val ndkVersion: String = versions.ndk'),
      ('not a version', '    val ndkVersion: String = ""'),
    ]) {
      test("Flutter's version $what is a refusal, not a guess", () {
        final w = world(flutterNdk: line);
        final r = w.run();
        expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
        expect(r.stderr, contains('no NDK version in'));
        expect(w.calls, isEmpty);
      });
    }

    test('neither the script nor the workflow types one', () {
      final typed = RegExp(r'\b\d{2}\.\d+\.\d{6,}\b');
      // The control: what a typed version looks like, so the two reads below
      // cannot pass by matching nothing.
      expect(typed.hasMatch(_version), isTrue);
      for (final path in ['tool/$_script', '.github/workflows/ci.yml']) {
        expect(
          typed.hasMatch(File('$root/$path').readAsStringSync()),
          isFalse,
          reason: path,
        );
      }
    });
  });

  group('CI installs it before the build, and cannot skip it', () {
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

    test('after Flutter, before the build, bounded, and not optional', () {
      expect(job, isNotNull, reason: 'ci.yml lost its apk-size job');
      final flutter = steps.indexWhere(
        (s) => '${(s! as YamlMap)['uses'] ?? ''}'.contains('flutter-action'),
      );
      final install = index(
        'runs $_script',
        (r) => r.trim() == 'bash ../tool/$_script',
      );
      final build = index(
        'builds the release APK',
        (r) => r.contains('flutter build apk') && r.contains('--release'),
      );
      expect(flutter, isNonNegative);
      expect(
        install,
        greaterThan(flutter),
        reason: 'the version is read from the Flutter on the PATH',
      );
      expect(
        install,
        lessThan(build),
        reason: 'after the build, the NDK was already downloaded, unprotected',
      );

      final step = steps[install]! as YamlMap;
      expect(step.containsKey('if'), isFalse);
      expect(step.containsKey('continue-on-error'), isFalse);
      expect(
        step['timeout-minutes'],
        isA<int>(),
        reason: 'a download that hangs would hold the job for six hours',
      );
    });
  });
}
