import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Android copies neither app's data, and cannot start again unnoticed.
///
/// ## Why this file exists
///
/// Neither app said anything about backups, and Android takes silence as a
/// yes: it put an old install's data back on the owner's phone, the saved
/// session without the key that opens it (BACKLOG B0.30, decisions 485 to 488,
/// docs/design/android-backup-off.md). `tool/verify_android_backup.py` reads
/// the BUILT app. This file:
///
/// 1. runs its verdicts, one fault at a time, on readings saved from real
///    builds, so its refusals run on every PR and not only on the day an app
///    goes wrong;
/// 2. pins CI's step: after the build, on the APK, and impossible to skip.
///
/// The store script's own use of it is run in
/// mobile/test/infra/release_build_test.dart. CI builds the client only, so
/// that one is what reads MyWeli Pro.

const _script = 'verify_android_backup.py';
const _apk = 'build/app/outputs/flutter-apk/app-consumer-release.apk';

const _places = [
  'root',
  'file',
  'database',
  'sharedpref',
  'external',
  'device_root',
  'device_file',
  'device_database',
  'device_sharedpref',
];

const _android = 'http://schemas.android.com/apk/res/android';
const _backup = '$_android:allowBackup(0x01010280)=';
const _rules = '$_android:dataExtractionRules(0x0101063e)=';

/// What `aapt2` prints for an app, as three readings and the file they are in.
///
/// Taken from the release builds of 2026-12-27, shortened: a client APK (R8
/// shortens the file names, and references are numbers) and a MyWeli Pro
/// bundle (names, and every value a second time as « Raw »).
class _App {
  _App.client()
    : id = 'com.myweli.app',
      bundle = false,
      rulesFile = 'res/4j.xml',
      manifest = [
        'N: android=$_android (line=2)',
        '  E: manifest (line=2)',
        '    A: $_android:versionCode(0x0101021b)=1',
        '    A: package="com.myweli.app" (Raw: "com.myweli.app")',
        '      E: uses-sdk (line=7)',
        '        A: $_android:targetSdkVersion(0x01010270)=36',
        '      E: application (line=124)',
        '        A: $_android:label(0x01010001)=@0x7f0f001f',
        '        A: $_android:name(0x01010003)="android.app.Application" '
            '(Raw: "android.app.Application")',
        '        A: ${_backup}false',
        '        A: $_android:networkSecurityConfig(0x01010527)=@0x7f120003',
        '        A: $_rules@0x7f120000',
        '          E: activity (line=132)',
        '            A: $_android:exported(0x01010010)=true',
      ],
      resources = [
        'Binary APK',
        'Package name=com.myweli.app id=7f',
        '  type xml id=12 entryCount=4',
        '    resource 0x7f120000 xml/data_extraction_rules',
        '      () (file) res/4j.xml type=XML',
        '    resource 0x7f120003 xml/network_security_config',
        '      () (file) res/8G.xml type=XML',
      ];

  _App.pro()
    : id = 'com.myweli.pro',
      bundle = true,
      rulesFile = 'res/xml/data_extraction_rules.xml',
      manifest = [
        'N: android=$_android (line=2)',
        '  E: manifest (line=2)',
        '    A: package="com.myweli.pro" (Raw: "com.myweli.pro")',
        '    A: $_android:versionCode(0x0101021b)=1 (Raw: "1")',
        r"      T: '\n\n    '",
        '      E: uses-sdk (line=7)',
        '        A: $_android:targetSdkVersion(0x01010270)=36 (Raw: "36")',
        '      E: application (line=135)',
        '        A: ${_backup}false (Raw: "false")',
        '        A: $_rules@xml/data_extraction_rules '
            '(Raw: "@xml/data_extraction_rules")',
        '        A: $_android:label(0x01010001)=@string/app_name '
            '(Raw: "@string/app_name")',
        r"          T: '\n        '",
        '          E: activity (line=145)',
        '            A: $_android:exported(0x01010010)=true (Raw: "true")',
      ],
      resources = [
        'Proto APK',
        'Package name=com.myweli.pro id=7f',
        '  type xml id=12 entryCount=4',
        '    resource 0x7f120000 xml/data_extraction_rules',
        '      () (file) res/xml/data_extraction_rules.xml type=protoXML '
            'src=com.myweli.myweli.app-main-54:/xml/data_extraction_rules.xml:0',
        '    resource 0x7f120003 xml/network_security_config',
        '      () (file) res/xml/network_security_config.xml type=protoXML',
      ];

  final String id;
  final bool bundle;
  final String rulesFile;
  List<String> manifest;
  List<String> resources;

  /// The rules file, element by element: a fault edits this list.
  List<String> rules = [
    'E: data-extraction-rules (line=13)',
    for (final section in ['cloud-backup', 'device-transfer']) ...[
      '    E: $section (line=14)',
      for (final place in _places) ..._rule('exclude', place),
    ],
  ];

  /// More files inside the app: name → reading.
  final Map<String, List<String>> more = {};

  int get _application =>
      manifest.indexWhere((l) => l.contains('E: application'));

  void drop(String what) {
    final before = manifest.length;
    manifest = [
      for (final l in manifest)
        if (!l.contains(':$what(')) l,
    ];
    expect(manifest, hasLength(before - 1), reason: 'the fault did not apply');
  }

  void say(String attribute) =>
      manifest.insert(_application + 1, '        A: $_android:$attribute');

  /// The lines of one section, its own included: (first, one past the last).
  (int, int) _section(String name) {
    final from = rules.indexWhere((l) => l.contains('E: $name '));
    expect(from, isNonNegative, reason: 'no $name to break');
    final next = rules.indexWhere((l) => l.startsWith('    E: '), from + 1);
    return (from, next < 0 ? rules.length : next);
  }

  void dropSection(String name) {
    final (from, to) = _section(name);
    rules.removeRange(from, to);
  }

  int _place(String section, String place) {
    final (from, to) = _section(section);
    final at = rules.indexWhere((l) => l.contains('domain="$place"'), from);
    expect(at, inExclusiveRange(from, to), reason: 'no $place in $section');
    return at;
  }

  void dropPlace(String section, String place) {
    final at = _place(section, place);
    rules.removeRange(at - 1, at + 2);
  }

  void narrow(String section, String place, String path) {
    final at = _place(section, place);
    rules[at + 1] = '          A: path="$path" (Raw: "$path")';
  }

  void add(String section, List<String> lines) =>
      rules.insertAll(_section(section).$2, lines);
}

List<String> _rule(String kind, String place, [String path = '.']) => [
  '        E: $kind (line=15)',
  '          A: domain="$place" (Raw: "$place")',
  '          A: path="$path" (Raw: "$path")',
];

/// `aapt2`, for the three questions the script asks. Like the real one, it
/// answers about the file it is GIVEN: a manifest, a resource table or a rules
/// file that is not in that zip is an error. So a bundle put back in the wrong
/// order is not read by luck. The readings are in $STUB_READINGS.
const _aapt2 = r'''
#!/usr/bin/env python3
import os, sys, zipfile
if os.environ.get('STUB_AAPT2_FAILS'):
    sys.exit('error: the stub was asked to fail')
args = sys.argv[1:]
names = zipfile.ZipFile(args[-1]).namelist()
if args[:3] == ['dump', 'xmltree', '--file'] and len(args) == 5:
    wanted, reading = [args[3]], args[3].replace('/', '_')
elif args[:2] == ['dump', 'resources'] and len(args) == 3:
    wanted, reading = ['resources.arsc', 'resources.pb'], 'resources'
else:
    sys.exit('error: unknown command')
if not any(w in names for w in wanted):
    sys.exit('error: failed to find file.')
path = os.path.join(os.environ['STUB_READINGS'], reading + '.txt')
with open(path, encoding='utf-8') as f:
    sys.stdout.write(f.read())
''';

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

  /// How the script finds the SDK. The release Mac sets neither variable.
  const viaHome = 'ANDROID_HOME';
  const viaProperties = 'local.properties';

  // One SDK for the whole file: macOS inspects each new program before its
  // first run, which cost more than all the verdicts together.
  late Directory sdkRoot;
  setUpAll(() {
    sdkRoot = Directory.systemTemp.createTempSync('android-backup-sdk');
    // The older one answers nothing: « 9 » sorts after « 36 » as text.
    final tools = {'36.0.0': _aapt2, '9.0.0': '#!/bin/sh\nexit 1\n'};
    for (final e in tools.entries) {
      final f = File('${sdkRoot.path}/build-tools/${e.key}/aapt2')
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value.trimLeft());
      Process.runSync('chmod', ['+x', f.path]);
    }
  });
  tearDownAll(() => sdkRoot.deleteSync(recursive: true));

  /// Runs a copy of the script beside a copy of the folders it looks in, so
  /// this machine's own SDK is never the one that answers.
  Future<ProcessResult> verdict(
    _App app, {
    String sdk = viaHome,
    bool aapt2Fails = false,
    bool notAZip = false,
    List<String>? arguments,
  }) async {
    final dir = await Directory.systemTemp.createTemp('android-backup');
    try {
      final d = dir.path;
      Directory('$d/repo/tool').createSync(recursive: true);
      Directory('$d/repo/mobile/android').createSync(recursive: true);
      File(
        '$d/repo/tool/$_script',
      ).writeAsStringSync(File('$root/tool/$_script').readAsStringSync());

      final files = {app.rulesFile: app.rules, ...app.more};
      final readings = {
        'AndroidManifest.xml': app.manifest,
        'resources': app.resources,
        ...files,
      };
      for (final e in readings.entries) {
        File('$d/readings/${e.key.replaceAll('/', '_')}.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync('${e.value.join('\n')}\n');
      }
      if (sdk == viaProperties) {
        File('$d/repo/mobile/android/local.properties').writeAsStringSync(
          'flutter.buildMode=release\nsdk.dir=${sdkRoot.path}\n',
        );
      }

      final path = '$d/app.${app.bundle ? 'aab' : 'apk'}';
      final entries = app.bundle
          ? [
              'base/manifest/AndroidManifest.xml',
              'base/resources.pb',
              for (final f in files.keys) 'base/$f',
              'BundleConfig.pb',
            ]
          : ['AndroidManifest.xml', 'resources.arsc', ...files.keys];
      if (notAZip) {
        File(path).writeAsStringSync('not a zip');
      } else {
        final zip = await Process.run('python3', [
          '-I',
          '-c',
          'import sys, zipfile\n'
              'with zipfile.ZipFile(sys.argv[1], "w") as z:\n'
              '    for n in sys.argv[2:]: z.writestr(n, "x")\n',
          path,
          ...entries,
        ]);
        expect(zip.exitCode, 0, reason: '${zip.stderr}');
      }
      return await Process.run(
        'python3',
        [
          '-I',
          '$d/repo/tool/$_script',
          ...arguments ?? [path],
        ],
        environment: {
          'ANDROID_HOME': sdk == viaHome ? sdkRoot.path : '',
          'ANDROID_SDK_ROOT': '',
          'STUB_AAPT2_FAILS': aapt2Fails ? '1' : '',
          'STUB_READINGS': '$d/readings',
        },
      );
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  void expectVerdict(ProcessResult r, int code, [String? says]) {
    final o = '${r.stdout}${r.stderr}';
    expect(r.exitCode, code, reason: o);
    if (says != null) expect(r.stderr, contains(says));
    expect(o, isNot(contains('Traceback')), reason: 'it fell over');
    expect(o.contains('OK:'), code == 0, reason: o);
  }

  final apps = {'the client’s APK': _App.client, 'Pro’s bundle': _App.pro};

  for (final MapEntry(key: name, value: make) in apps.entries) {
    group('$name, read by the script', () {
      Future<void> refused(void Function(_App) fault, String says) async {
        final app = make();
        fault(app);
        expectVerdict(await verdict(app), 1, says);
      }

      test('is accepted as built', () async {
        final r = await verdict(make());
        expectVerdict(r, 0);
        expect(r.stdout, contains(make().id));
      });

      test('is refused with nothing said (the defect itself)', () async {
        final app = make()
          ..drop('allowBackup')
          ..drop('dataExtractionRules');
        final r = await verdict(app);
        expectVerdict(r, 1, 'allowBackup is not there');
        expect(r.stderr, contains('dataExtractionRules is not there'));
      });

      test('is refused without allowBackup', () {
        return refused(
          (a) => a.drop('allowBackup'),
          'allowBackup is not there',
        );
      });

      for (final value in ['true', '@0x7f050001']) {
        test('is refused with allowBackup=$value', () {
          return refused((a) {
            a.drop('allowBackup');
            a.say('allowBackup(0x01010280)=$value');
          }, 'allowBackup is « $value »');
        });
      }

      for (final attribute in [
        'fullBackupContent(0x010104eb)=@0x7f120009',
        'backupAgent(0x0101027f)="com.example.Agent" '
            '(Raw: "com.example.Agent")',
      ]) {
        final what = attribute.split('(').first;
        test('is refused with a $what', () {
          return refused((a) => a.say(attribute), '$what is there');
        });
      }

      test('is refused without dataExtractionRules: allowBackup alone does '
          'not stop the copy from phone to phone', () {
        return refused(
          (a) => a.drop('dataExtractionRules'),
          'dataExtractionRules is not there',
        );
      });

      test('is refused when the rules file is not in the app', () {
        return refused(
          (a) => a.resources.removeRange(3, 5),
          'which is not in the app',
        );
      });

      test('is refused when the rules are another kind of file', () {
        return refused(
          (a) => a.rules[0] = 'E: full-backup-content (line=1)',
          'not <data-extraction-rules>',
        );
      });

      for (final section in ['cloud-backup', 'device-transfer']) {
        test('is refused without <$section>', () {
          return refused(
            (a) => a.dropSection(section),
            'has no <$section>: Android then copies everything',
          );
        });

        test('is refused with <$section> twice', () {
          return refused(
            (a) => a.rules.add('    E: $section (line=40)'),
            'has <$section> 2 times',
          );
        });

        test('is refused with an <include> in <$section>', () {
          return refused(
            (a) => a.add(section, _rule('include', 'sharedpref')),
            '<$section>: <include> sharedpref is not an exclusion',
          );
        });

        // Together: one place each, so nine verdicts at the same time.
        test('is refused when <$section> forgets any one of the nine '
            'places', () {
          return Future.wait([
            for (final place in _places)
              refused(
                (a) => a.dropPlace(section, place),
                '<$section> leaves in the copy: $place\n',
              ),
          ]);
        });

        test('is refused when <$section> excludes a part of a place', () {
          return refused(
            (a) => a.narrow(section, 'file', 'cache/'),
            '<$section> leaves in the copy: file\n',
          );
        });
      }

      test('is refused with a section nobody decided on', () {
        return refused(
          (a) => a.rules.add('    E: cross-platform-transfer (line=40)'),
          'a section nobody decided on: <cross-platform-transfer>',
        );
      });

      test('is refused when a second rules file, for newer phones, is bad', () {
        return refused((a) {
          a.resources.insert(5, '      (v35) (file) res/v35.xml type=XML');
          a.more['res/v35.xml'] = ['E: data-extraction-rules (line=1)'];
        }, 'res/v35.xml has no <device-transfer>');
      });
    });
  }

  group('no verdict is exit 2, never a pass', () {
    test('an empty reading', () async {
      final app = _App.client()..manifest = [];
      expectVerdict(await verdict(app), 2, 'printed no element');
    });

    test('an empty rules reading', () async {
      final app = _App.client()..rules = [];
      expectVerdict(await verdict(app), 2, 'printed no element');
    });

    test('another app', () async {
      final app = _App.client();
      app.manifest = [
        for (final l in app.manifest)
          l.replaceAll('com.myweli.app', 'com.example.other'),
      ];
      expectVerdict(await verdict(app), 2, 'not a MyWeli app');
    });

    test('rules that are not a file', () async {
      final app = _App.client();
      app.resources[4] = '      () @0x7f120009';
      expectVerdict(await verdict(app), 2, 'is not a file');
    });

    test('a file that is not an app', () async {
      expectVerdict(await verdict(_App.client(), notAZip: true), 2, 'open');
    });

    test('no aapt2 anywhere', () async {
      final r = await verdict(_App.client(), sdk: 'nowhere');
      expectVerdict(r, 2, 'no aapt2');
    });

    test('an aapt2 that fails', () async {
      final r = await verdict(_App.client(), aapt2Fails: true);
      expectVerdict(r, 2, 'aapt2 dump xmltree failed');
    });

    test('no file named', () async {
      final r = await verdict(_App.client(), arguments: []);
      expectVerdict(r, 2, 'usage');
    });
  });

  test('without ANDROID_HOME, as on the release Mac, it takes the SDK Flutter '
      'wrote in local.properties', () async {
    expectVerdict(await verdict(_App.pro(), sdk: viaProperties), 0);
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
        (r) => r.trim() == 'python3 -I ../tool/$_script $_apk',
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
    });
  });
}
