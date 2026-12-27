import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `tool/release_build.sh` — the one script that produces store artifacts.
///
/// ## Why this file exists
///
/// It passed `--flavor` and **not** `--target`. `--flavor` selects the NATIVE
/// configuration — bundle id, icon, Firebase config — and has nothing to say
/// about which Dart `main` is compiled, which defaults to `lib/main.dart`. So
/// `release_build.sh <platform> pro` produced an artifact wearing the Pro
/// identity and containing the CONSUMER app. It builds, signs, uploads and
/// installs; `mobile-store-submission.md` §5 named the script **in bold** as
/// the thing to use.
///
/// **Nothing could have caught it.** CI builds `--flavor consumer` only
/// (`ci.yml`'s APK-size job, `ios-build.yml`), so the pro flavour is compiled
/// nowhere in this repository — and for consumer the missing flag is harmless,
/// because the default target is the one it wanted. The failure is invisible
/// until someone opens the app. This test is the substitute for a build nobody
/// runs.
///
/// It greps a shell script, which is a weak instrument — but the defect was a
/// missing flag, and that is exactly what a grep can see.
void main() {
  final script = File('../tool/release_build.sh').readAsStringSync();

  /// **Comments AND `echo` lines stripped**, and the second half was learned
  /// the hard way: the first version of this file stripped only comments, and
  /// under mutation both of its important assertions passed anyway. Removing
  /// `--target "$ENTRY"` from the actual invocation — the original defect,
  /// exactly — left `echo "→ flutter build ipa … --target $ENTRY"` behind, and
  /// the grep found the flag in a sentence *about* the command rather than in
  /// the command. A progress message is no more executable than a comment.
  final code = script
      .split('\n')
      .map((l) {
        final t = l.trimLeft();
        return t.startsWith('#') || t.startsWith('echo ') ? '' : l;
      })
      .join('\n');

  group('the iOS IPA survives building the OTHER flavour', () {
    // `flutter build ipa` always exports to build/ios/ipa/MyWeli.ipa, so
    // without the flavour-suffixed move, `ios pro` after `ios consumer`
    // silently replaces the consumer IPA — measured 2026-08-29, caught only
    // by a bytes-level entitlement check on what was ABOUT to be uploaded.
    test('the script parks the IPA under the flavour name', () {
      expect(
        code,
        contains(r'MyWeli-$FLAVOUR.ipa'),
        reason:
            'the move to a flavour-suffixed IPA is gone — the second iOS '
            'build will silently overwrite the first again',
      );
    });

    test('and refuses unless THIS build exported exactly one IPA', () {
      // Found by recency, not by name: since the App Store audit (#550)
      // Xcode names the export after the flavour's CFBundleName (« MyWeli
      // Pro.ipa »), and the old fixed-name check refused a good build 551.
      expect(
        code,
        contains(r'-newer "$BUILD_MARK"'),
        reason:
            'without the marker, yesterday\'s IPA counts as this build\'s '
            'and the operator uploads it',
      );
      expect(
        code,
        contains(r'${#FRESH[@]} -ne 1'),
        reason:
            'without the exactly-one check, a build that produced nothing '
            'still "succeeds", or two candidates are guessed between',
      );
      expect(
        code,
        isNot(contains(r'"$IPA_DIR/MyWeli.ipa"')),
        reason: 'the fixed export name is wrong since #550 (CFBundleName)',
      );
    });
  });

  group('the release script compiles the app it is naming', () {
    test('it passes --target at all', () {
      expect(
        code,
        contains('--target'),
        reason:
            'without it every build compiles lib/main.dart, so the pro artifact '
            'carries the Pro identity and the consumer app',
      );
    });

    test('and the target depends on the flavour', () {
      // A hardcoded `--target lib/main.dart` would satisfy the test above and
      // reintroduce the whole defect.
      expect(code, contains('lib/main_pro.dart'));
      expect(code, contains('lib/main_pro_android.dart'));
      expect(code, contains('lib/main.dart'));
      expect(
        RegExp(r'--target\s+"?\$').hasMatch(code),
        isTrue,
        reason: 'the target must be a variable, not a literal',
      );
    });

    test('both entry points it names actually exist', () {
      // A target pointing at a file that is not there fails the build loudly,
      // which is fine — but a RENAMED entry point would leave this script
      // silently wrong again, and renames are how the first defect arrived.
      expect(File('lib/main.dart').existsSync(), isTrue);
      expect(File('lib/main_pro.dart').existsSync(), isTrue);
      expect(File('lib/main_pro_android.dart').existsSync(), isTrue);
    });

    test('Android produces an app bundle, not an APK', () {
      // Play requires an AAB for a new app. The two scripts deleted alongside
      // this fix built APKs, so their output could not be uploaded at all.
      expect(code, contains('flutter build appbundle'));
      expect(
        code.contains('flutter build apk'),
        isFalse,
        reason: 'an APK cannot be uploaded for a new Play listing',
      );
    });
  });

  group('every artifact gets its own build number', () {
    /// **Every build this script ever produced claimed to be build 1.**
    ///
    /// `pubspec.yaml`'s build number is `+1` and nothing overrode it, so the
    /// number was frozen. Both stores reject a second upload reusing a build
    /// number — but that is the least of it. `client-version-gate.md` makes the
    /// build number the identity of a release, and three things already key on
    /// it: the server-side version floor, the Sentry release string, and the
    /// staged-rollout crash-free signal. All three were reading a constant.
    test('it passes --build-number at all', () {
      expect(
        code,
        contains('--build-number'),
        reason:
            'without it every artifact is build 1, the second upload to either '
            'store is rejected, and the version-gate floor can never be raised '
            'above a shipped build',
      );
    });

    test('and the number is a variable, not a literal', () {
      // A hardcoded `--build-number 2` satisfies the test above and reintroduces
      // the whole defect one release later.
      expect(
        RegExp(r'--build-number\s+"?\$').hasMatch(code),
        isTrue,
        reason: 'the build number must be derived, not typed',
      );
    });

    test('it refuses rather than defaulting when it cannot derive one', () {
      // The script's stated philosophy: a build that cannot read what it needs
      // FAILS here rather than shipping blind. A default would be worse than
      // useless — a build number that goes backwards can never be used again,
      // because the store has already seen the higher one.
      expect(code, contains('BUILD_NUMBER'));
      expect(
        code.contains('is-shallow-repository'),
        isTrue,
        reason:
            'a shallow clone returns a SMALLER commit count, which is the one '
            'way this number can go backwards — and it does so silently',
      );
    });

    test('the premise: pubspec still carries the frozen +1', () {
      // If someone starts bumping pubspec by hand, the derived number and the
      // typed one disagree and the last one on the command line wins. This test
      // exists so that day is noticed rather than discovered from a store.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(
        r'^version:\s*(\S+)',
        multiLine: true,
      ).firstMatch(pubspec)?.group(1);
      expect(
        version,
        isNotNull,
        reason: 'pubspec.yaml has no version line at all',
      );
      expect(
        version,
        contains('+'),
        reason:
            'the +N suffix IS the build number Flutter passes through to '
            'CFBundleVersion and versionCode',
      );
    });
  });

  group('the maps get their basemap key (docs/design/map-basemap-key.md)', () {
    /// **Builds up to 555 draw « API KEY REQUIRED » on every map.** Since
    /// 2026-09-25 CARTO serves no raster tile without a usable key, and the
    /// key is a `String.fromEnvironment` that defaults to empty — so a build
    /// missing the define does not fail, warn or crash. It ships, and every
    /// map is a watermark. This script is the only place that can refuse.

    test('it reads CARTO_BASEMAPS_KEY from Secret Manager', () {
      expect(
        code,
        contains('--secret=CARTO_BASEMAPS_KEY'),
        reason: 'the key must come from Secret Manager, never be typed',
      );
    });

    test('and refuses to build when it is empty', () {
      final at = code.indexOf(r'-z "$CARTO_KEY"');
      expect(at, isNonNegative, reason: 'no emptiness check on the key');
      final end = RegExp(
        r'^\s*fi\s*$',
        multiLine: true,
      ).allMatches(code).firstWhere((m) => m.start > at).start;
      final branch = code.substring(at, end);
      expect(
        branch,
        contains('exit 1'),
        reason: 'an empty key must stop the build, not be reported and ignored',
      );
    });

    test('and refuses a key with whitespace in it', () {
      // A key pasted with a stray space or line ends up in the URL as `%20` /
      // `%0A` — CARTO treats a damaged key as no key: the watermark again.
      // (`$(…)` strips trailing newlines; anything else survives into it.)
      final at = code.indexOf(r'"$CARTO_KEY" =~ [[:space:]]');
      expect(at, isNonNegative, reason: 'no whitespace check on the key');
      final end = RegExp(
        r'^\s*fi\s*$',
        multiLine: true,
      ).allMatches(code).firstWhere((m) => m.start > at).start;
      expect(
        code.substring(at, end),
        contains('exit 1'),
        reason:
            'a damaged key must stop the build, not be reported and ignored',
      );
      final build = code.indexOf('flutter build');
      expect(build, isNonNegative);
      expect(at, lessThan(build), reason: 'refuse before anything compiles');
    });

    group('and refuses a key not shaped like one — run for real', () {
      // Non-empty and blank-free still lets a placeholder through (`TODO`, a
      // truncated paste), and CARTO answers a key it does not know with the
      // watermark: every map « API KEY REQUIRED » in a build that looked
      // fine. So the script checks the SHAPE — letters, digits, `_`, `-`, at
      // least 20 — never the value, and never prints it.
      //
      // Executed, not grepped: `gcloud` and `node` are stubbed on PATH, so the
      // script runs its real checks and stops at the first thing it cannot
      // fake. A refused key exits 1 before the Google sign-in check; an
      // accepted one reaches it (the stub `node` exits 42) — still before any
      // `flutter build`.
      // Run in a throwaway repository at its own `origin/main` (B9.2: the
      // script builds nothing else), with the tools stubbed.
      late _ReleaseRepo repo;
      setUpAll(() => repo = _ReleaseRepo());
      tearDownAll(() => repo.dispose());

      ProcessResult build(String key) => repo.run(
        'ios',
        'consumer',
        env: {'STUB_CARTO_KEY': key, 'STUB_NODE_EXIT': '42'},
      );

      final bad = {
        'a placeholder': 'TODO',
        'another placeholder': 'changeme',
        'one character short': 'a' * 19,
        'a dot': '${'a' * 24}.',
        'base64 padding': '${'A' * 22}==',
        'a slash': '${'k' * 12}/${'k' * 12}',
        'a plus': '${'k' * 12}+${'k' * 12}',
      };
      bad.forEach((what, key) {
        test('refuses $what, and does not print it', () {
          final r = build(key);
          final out = '${r.stdout}${r.stderr}';
          expect(r.exitCode, 1, reason: out);
          expect(out, contains('CARTO_BASEMAPS_KEY'));
          expect(
            out,
            isNot(contains('STUB_NODE_REACHED')),
            reason: 'refused only after the next step started',
          );
          expect(out, isNot(contains(key)), reason: 'the key was printed');
        });
      });

      test('accepts a well-shaped key and goes on — without printing it', () {
        const good = 'aB3_-zZ9-q_Wk8yLmN0pQrStU';
        final r = build(good);
        final out = '${r.stdout}${r.stderr}';
        expect(out, contains('STUB_NODE_REACHED'), reason: out);
        expect(r.exitCode, 42, reason: out);
        expect(out, isNot(contains(good)));
      });
    });

    test('it passes the key as a define, from the variable', () {
      expect(
        RegExp(
          r'--dart-define=CARTO_BASEMAPS_KEY="?\$CARTO_KEY',
        ).hasMatch(code),
        isTrue,
        reason:
            'without the define the app builds keyless and every map shows '
            'the watermark',
      );
    });

    test('the define is the very name AppConfig reads', () {
      // A rename on either side compiles, builds and ships keyless — the
      // define is passed, nothing reads it.
      final config = File('lib/core/config/app_config.dart').readAsStringSync();
      final read = RegExp(
        r"cartoBasemapsKey\s*=\s*String\.fromEnvironment\(\s*'(\w+)'",
      ).firstMatch(config)?.group(1);
      final passed = RegExp(
        r'--dart-define=(\w+)="?\$CARTO_KEY',
      ).firstMatch(code)?.group(1);
      expect(read, isNotNull, reason: 'AppConfig no longer reads a define');
      expect(passed, read);
    });

    test('the refusal comes before anything compiles', () {
      // A refusal after `flutter build` would leave a keyless artifact on
      // disk, ready to be uploaded by hand.
      final refusal = code.indexOf(r'-z "$CARTO_KEY"');
      expect(refusal, isNonNegative, reason: 'no emptiness check on the key');
      for (final build in ['flutter build ipa', 'flutter build appbundle']) {
        final at = code.indexOf(build);
        expect(at, isNonNegative, reason: '$build is gone from the script');
        expect(refusal, lessThan(at), reason: 'refuse before $build');
      }
    });

    test('the key never reaches a progress line', () {
      // Uses the RAW script: `code` has the echo lines stripped.
      final leaks = script
          .split('\n')
          .where((l) => l.trimLeft().startsWith('echo '))
          .where((l) => l.contains(r'$CARTO_KEY') || l.contains(r'${CARTO_KEY'))
          .toList();
      expect(leaks, isEmpty);
    });
  });

  // docs/design/hygiene-batch9.md §2.2 (B9.2) — run for real, in a
  // throwaway repository with `gcloud`, `node`, `flutter` and `xcrun` stubbed.
  group('a store build is a reviewed commit, archived, validated (B9.2)', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';

    test('a commit that is not origin/main is refused before anything is '
        'read', () {
      repo.commit('a change nobody reviewed');
      final r = repo.run('ios', 'consumer');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('origin/main'));
      expect(repo.gcloudCalls, isEmpty, reason: 'no secret read for it');
      expect(out(r), isNot(contains('STUB_FLUTTER_REACHED')));
    });

    test('origin/main is fetched first: a main that moved on since the last '
        'fetch is not the one this HEAD is', () {
      repo.advanceOrigin();
      final r = repo.run('ios', 'consumer');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('origin/main'));
      expect(repo.gcloudCalls, isEmpty);
    });

    test('a tree that is not clean is refused — an untracked file too', () {
      File('${repo.work.path}/mobile/notes.txt').writeAsStringSync('x');
      final r = repo.run('ios', 'consumer');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('not clean'));
      expect(repo.gcloudCalls, isEmpty);
    });

    test('a modified tracked file is refused', () {
      File(
        '${repo.work.path}/mobile/pubspec.yaml',
      ).writeAsStringSync('name: myweli\nversion: 0.0.2+1\n');
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('not clean'));
    });

    test('an iOS build without the App Store Connect key is refused first', () {
      final r = repo.run('ios', 'consumer', env: {'ASC_KEY_ID': ''});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('ASC_KEY_ID'));
      expect(repo.gcloudCalls, isEmpty);
    });

    test('the archive is parked under its flavour AND build, the IPA is '
        'validated, then — only then — the upload command is printed', () {
      final r = repo.run('ios', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      const n = 1; // one commit: build 1 in this repository
      final archive = Directory(
        '${repo.work.path}/mobile/build/ios/archive/Runner-pro-$n.xcarchive',
      );
      expect(archive.existsSync(), isTrue, reason: o);
      expect(
        Directory(
          '${repo.work.path}/mobile/build/ios/archive/Runner.xcarchive',
        ).existsSync(),
        isFalse,
        reason: 'the next build would overwrite it',
      );
      expect(repo.xcrunCalls.join('\n'), contains('--validate-app'));
      expect(
        repo.xcrunCalls.join('\n'),
        contains('build/ios/ipa/MyWeli-pro.ipa'),
      );
      expect(o, contains('--upload-package'));
      expect(o, contains('MyWeli-pro.ipa'));
    });

    test('a refused validation stops everything: no upload command', () {
      final r = repo.run('ios', 'pro', env: {'STUB_VALIDATE_EXIT': '1'});
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, isNot(contains('--upload-package')));
      expect(o, isNot(contains('debug-files upload')));
    });

    test('a build that wrote no archive is refused, and its IPA renamed', () {
      final r = repo.run('ios', 'pro', env: {'STUB_NO_ARCHIVE': '1'});
      expect(r.exitCode, 1, reason: out(r));
      expect(
        out(r),
        contains('left no build/ios/archive/Runner.xcarchive'),
        reason: 'refused by the check, not by `mv` failing',
      );
      final ipa = '${repo.work.path}/mobile/build/ios/ipa/MyWeli-pro.ipa';
      expect(File(ipa).existsSync(), isFalse, reason: 'left uploadable');
      expect(File('$ipa.refused').existsSync(), isTrue);
    });

    test('the Sentry command carries the archive\'s dSYMs and the Dart '
        'symbols, and creates THIS release', () {
      final r = repo.run('ios', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      final upload = o
          .split('\n')
          .skipWhile((l) => !l.contains('debug-files upload'))
          .take(3)
          .join(' ');
      expect(upload, contains('mobile/build/symbols/pro'));
      expect(
        upload,
        contains('mobile/build/ios/archive/Runner-pro-1.xcarchive/dSYMs'),
      );
      // No store build before this one, so no commits are named: the
      // ranges are store-build-sentry.md §4's group below.
      expect(
        o,
        contains(
          'releases -o myweli -p myweli-app new "com.myweli.pro@2.7.18+1"',
        ),
        reason: 'the app release',
      );
    });

    test('Android: no validation step, the same release', () {
      final r = repo.run('android', 'consumer');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(repo.xcrunCalls, isEmpty);
      expect(o, contains('new "com.myweli.app@3.1.4+1"'));
      expect(o, isNot(contains('dSYMs')));
    });
  });

  // GHSA-frr6-h895-5pxp — docs/design/android-tls-artifact-gate.md §5. Run for
  // real: the stub `flutter` writes an AAB through the verifier's own
  // --write-fixture, and the REAL tool/verify_android_tls.py judges it.
  group('Android: the AAB is read before anything says how to ship it', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';
    File aab(String flavour) => File(
      '${repo.work.path}/mobile/build/app/outputs/bundle/'
      '${flavour}Release/app-$flavour-release.aab',
    );

    test('a bundle from a fixed engine passes, and the notes follow', () {
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains('carries the eMudhra blocklist'));
      expect(o, contains('base/lib/arm64-v8a/libflutter.so: Dart 3.13.7'));
      expect(o, contains('debug-files upload'));
      expect(aab('pro').existsSync(), isTrue);
    });

    test('a bundle from a vulnerable engine is refused, renamed, and nothing '
        'after it is printed', () {
      final r = repo.run('android', 'pro', env: {'STUB_AAB': 'vulnerable'});
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, contains('REFUSED'));
      expect(o, contains('Dart 3.12.2 < 3.13.7'));
      expect(o, isNot(contains('debug-files upload')));
      expect(o, isNot(contains('set-commits')));
      expect(aab('pro').existsSync(), isFalse, reason: 'left uploadable');
      expect(File('${aab('pro').path}.refused').existsSync(), isTrue);
    });

    test('a build that wrote no bundle is refused by the check', () {
      final r = repo.run('android', 'consumer', env: {'STUB_AAB': 'none'});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('left no mobile/build/app/outputs/bundle'));
      expect(out(r), isNot(contains('debug-files upload')));
    });

    test('a bundle left by an EARLIER run is never read as this one', () {
      // A good AAB from yesterday, then a build that writes nothing: without
      // the removal before the build, the verifier would bless the old file.
      aab('consumer').parent.createSync(recursive: true);
      final wrote = Process.runSync('python3', [
        '-I',
        '${repo.work.path}/tool/verify_android_tls.py',
        '--write-fixture',
        'fixed',
        aab('consumer').path,
      ]);
      expect(wrote.exitCode, 0, reason: '${wrote.stderr}');
      expect(aab('consumer').existsSync(), isTrue, reason: 'the premise');
      final r = repo.run('android', 'consumer', env: {'STUB_AAB': 'none'});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), isNot(contains('carries the eMudhra blocklist')));
    });
  });

  // docs/design/android-backup-off.md §6 (decision 488) — run for real: the
  // REAL tool/verify_android_backup.py judges the bundle the stub `flutter`
  // wrote, through a stub `aapt2` (its verdicts, one fault at a time, are in
  // backend/test/infra/android_backup_test.dart). CI builds the client only,
  // so this is the one automatic check that reads MyWeli Pro.
  group('Android: a bundle whose data Android may copy is not shipped', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';
    File aab(String flavour) => File(
      '${repo.work.path}/mobile/build/app/outputs/bundle/'
      '${flavour}Release/app-$flavour-release.aab',
    );

    for (final (flavour, id) in [
      ('consumer', 'com.myweli.app'),
      ('pro', 'com.myweli.pro'),
    ]) {
      test('$flavour: a bundle that says no passes, and the notes follow', () {
        final r = repo.run('android', flavour);
        final o = out(r);
        expect(r.exitCode, 0, reason: o);
        expect(o, contains('OK: $id lets Android copy nothing'));
        expect(o, contains('debug-files upload'));
        expect(aab(flavour).existsSync(), isTrue);
      });

      // `silent` is the defect itself: a manifest that says nothing. `broken`
      // is no verdict at all, and no verdict is not a pass.
      for (final (fault, says) in [
        ('silent', '$id: allowBackup is not there'),
        ('broken', 'nothing to judge'),
      ]) {
        test('$flavour: a $fault bundle is refused, renamed, and nothing says '
            'how to send it', () {
          final r = repo.run('android', flavour, env: {'STUB_BACKUP': fault});
          final o = out(r);
          expect(r.exitCode, 1, reason: o);
          expect(o, contains(says));
          // The refusal is the last word. Without its `exit`, the script goes
          // on and stops at the next check instead, on the file it renamed.
          expect(
            '${r.stderr}'.trimRight(),
            endsWith(
              'Renamed to mobile/build/app/outputs/bundle/'
              '${flavour}Release/app-$flavour-release.aab.refused.',
            ),
          );
          expect(o, isNot(contains('debug-files upload')));
          expect(o, isNot(contains('set-commits')));
          expect(aab(flavour).existsSync(), isFalse, reason: 'uploadable');
          expect(File('${aab(flavour).path}.refused').existsSync(), isTrue);
        });
      }
    }

    test('iOS: there is no such copy to refuse, and nothing is read', () {
      final r = repo.run('ios', 'pro', env: {'STUB_BACKUP': 'silent'});
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), isNot(contains('verify_android_backup')));
    });
  });

  // docs/design/store-version-per-app.md §8 (decisions 462–465) — run for
  // real. Both apps are one Flutter project, so `pubspec.yaml` has one version
  // line for the two: raised to 0.0.2 for MyWeli Pro's second release, it made
  // MyWeli's first store builds say 0.0.2 as well (978, 1005). A store build
  // now takes its app's own line of `mobile/store_versions.yaml`, and the
  // numbers are read back from the file that goes to the store.
  //
  // The throwaway repository's versions file says 3.1.4 for consumer and
  // 2.7.18 for pro, its pubspec 9.8.7, and this repository's own file other
  // numbers again. Every assertion reads what the stub `flutter` was GIVEN or
  // what the script PRINTED, never the script's text: its closing notes are
  // written inside it, and a search of the file would find the words there.
  group('each app carries its own version in the stores', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';
    const versions = {'consumer': '3.1.4', 'pro': '2.7.18'};
    const bundles = {'consumer': 'com.myweli.app', 'pro': 'com.myweli.pro'};

    /// The `--build-name` the newest build was given.
    String? buildName() => RegExp(r'--build-name (\S+)')
        .firstMatch(repo.flutterCalls.lastWhere((c) => c.contains('build ')))
        ?.group(1);

    /// The versions file as [content] (null: no file at all), MERGED: the
    /// script refuses a tree that is not clean, or a commit that is not
    /// origin/main, with the same exit code and no secret read — so a file
    /// only written here would prove nothing about the version's own refusal.
    void versionsFile(String? content) {
      final f = File('${repo.work.path}/mobile/store_versions.yaml');
      content == null ? f.deleteSync() : f.writeAsStringSync(content);
      repo.advance(1);
    }

    /// Refused by the versions file's own check, [sentence] and all, before a
    /// secret is read or anything is built. The refusal names the app that
    /// was being built, whichever line is at fault.
    void expectRefused(ProcessResult r, String sentence, String flavour) {
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, contains('mobile/store_versions.yaml $sentence'), reason: o);
      expect(o, contains('Refusing to build $flavour:'), reason: o);
      expect(repo.gcloudCalls, isEmpty, reason: 'a secret was read first');
      expect(o, isNot(contains('STUB_FLUTTER_REACHED')));
    }

    for (final platform in ['ios', 'android']) {
      for (final flavour in ['consumer', 'pro']) {
        test('V1, V2, V5: $platform $flavour is built with its own line of the '
            'versions file, and its release is named with it', () {
          final r = repo.run(platform, flavour);
          final o = out(r);
          expect(r.exitCode, 0, reason: o);
          expect(
            buildName(),
            versions[flavour],
            reason:
                'the build was not handed this app\'s number: without the '
                'flag Flutter takes the pubspec\'s line (9.8.7 here), the one '
                'both apps share',
          );
          expect(
            o,
            contains('new "${bundles[flavour]}@${versions[flavour]}+1"'),
            reason: 'a release named from another number: no phone reports it',
          );
          expect(o, isNot(contains('9.8.7')), reason: 'the pubspec\'s number');
          expect(
            o,
            contains('carries the numbers it was built for'),
            reason: 'the built file was not read back',
          );
        });
      }
    }

    test('V3: no versions file is a refusal, never the pubspec\'s number', () {
      versionsFile(null);
      expectRefused(repo.run('ios', 'consumer'), 'is missing.', 'consumer');
      expectRefused(repo.run('android', 'pro'), 'is missing.', 'pro');
    });

    test('V4, the control: comments, a blank line and no final line break '
        'are a well-formed file', () {
      versionsFile('# the apps\n\npro: 2.7.18\n# the client\nconsumer: 3.1.4');
      final r = repo.run('android', 'consumer');
      expect(r.exitCode, 0, reason: out(r));
      expect(buildName(), '3.1.4');
    });

    // what → (the file, the refusal's own sentence), for `android consumer`.
    const malformed = <String, (String, String)>{
      'no line for the app': ('pro: 2.7.18\n', 'holds no line for consumer.'),
      'no line for the other app': (
        'consumer: 3.1.4\n',
        'holds no line for pro.',
      ),
      'two lines for the app': (
        'consumer: 3.1.4\npro: 2.7.18\nconsumer: 3.1.5\n',
        'holds two lines for consumer.',
      ),
      'two lines for the other app': (
        'pro: 2.7.18\nconsumer: 3.1.4\npro: 2.7.18\n',
        'holds two lines for pro.',
      ),
      'two numbers only': (
        '# apps\nconsumer: 0.0\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'four numbers': (
        '# apps\nconsumer: 0.0.1.2\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a zero in front of a number': (
        '# apps\nconsumer: 0.0.01\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a letter in front': (
        '# apps\nconsumer: v0.0.1\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a build number after': (
        '# apps\nconsumer: 0.0.1+3\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'nothing after the colon': (
        '# apps\nconsumer: \npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'no space after the colon': (
        '# apps\nconsumer:3.1.4\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'quotes around the number': (
        '# apps\nconsumer: "3.1.4"\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a comment after the number': (
        '# apps\nconsumer: 3.1.4 # the client\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a space after the number': (
        '# apps\nconsumer: 3.1.4 \npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'a space in front of the line': (
        '# apps\n consumer: 3.1.4\npro: 2.7.18\n',
        'line 2 is not a version line.',
      ),
      'Windows line endings': (
        'consumer: 3.1.4\r\npro: 2.7.18\r\n',
        'line 1 is not a version line.',
      ),
      'a third app': (
        'consumer: 3.1.4\npro: 2.7.18\nadmin: 1.0.0\n',
        'line 3 is not a version line.',
      ),
      'the other app\'s line malformed': (
        'consumer: 3.1.4\npro: 2.7\n',
        'line 2 is not a version line.',
      ),
    };
    for (final e in malformed.entries) {
      test('V4: ${e.key} is refused, and the refusal says which', () {
        versionsFile(e.value.$1);
        expectRefused(repo.run('android', 'consumer'), e.value.$2, 'consumer');
      });
    }

    for (final (platform, flavour, artifact) in [
      ('ios', 'consumer', 'build/ios/ipa/MyWeli-consumer.ipa'),
      (
        'android',
        'pro',
        'build/app/outputs/bundle/proRelease/app-pro-release.aab',
      ),
    ]) {
      final faults = <String, (Map<String, String>, String)>{
        'another version': (
          {'STUB_VERSION': 'other'},
          'holds version 9.9.9, not ${versions[flavour]}',
        ),
        'another build number': (
          {'STUB_BUILD': 'other'},
          'holds build 424242, not 1',
        ),
        'no version at all': ({'STUB_VERSION': 'none'}, 'holds no version'),
        'no build number at all': ({'STUB_BUILD': 'none'}, 'holds no build'),
      };
      for (final e in faults.entries) {
        test('${platform == 'ios' ? 'V6' : 'V7'}: $platform, a file that holds '
            '${e.key} is refused, renamed, and nothing says how to send '
            'it', () {
          final r = repo.run(platform, flavour, env: e.value.$1);
          final o = out(r);
          expect(r.exitCode, 1, reason: o);
          expect(o, contains(e.value.$2), reason: o);
          final file = File('${repo.work.path}/mobile/$artifact');
          expect(file.existsSync(), isFalse, reason: 'left uploadable');
          expect(File('${file.path}.refused').existsSync(), isTrue);
          // « Nothing after it is printed », held on its own: without this,
          // a read-back that no longer stops the script still ended in an
          // error two steps later, when the map's pairing could not rename a
          // file already renamed, and every other line here still held.
          expect(
            (r.stdout as String).trimRight().split('\n').last,
            startsWith('→ python3 -I tool/store_artifact_version.py '),
            reason: 'the script went on after the refusal:\n$o',
          );
          expect(
            (r.stderr as String).trimRight(),
            endsWith('Renamed to mobile/$artifact.refused.'),
            reason: 'the refusal is not the last thing said:\n$o',
          );
          expect(o, isNot(contains('--upload-package')));
          expect(o, isNot(contains('debug-files upload')));
          expect(o, isNot(contains('git tag store/')));
          expect(
            repo.xcrunCalls,
            isEmpty,
            reason: 'Apple was asked to validate a file already refused',
          );
        });
      }
    }

    test('V8: this repository\'s own versions file names exactly the two apps, '
        'and the script reads each', () {
      final real = File('store_versions.yaml').readAsStringSync();
      final line = RegExp(r'^(consumer|pro): (\d+\.\d+\.\d+)$');
      final lines = real
          .split('\n')
          .where((l) => l.isNotEmpty && !l.startsWith('#'))
          .toList();
      expect(
        lines.map((l) => line.firstMatch(l)?.group(1) ?? l).toList()..sort(),
        ['consumer', 'pro'],
        reason: 'one line per app, the two apps and nothing else: $lines',
      );
      versionsFile(real);
      for (final l in lines) {
        final m = line.firstMatch(l)!;
        final r = repo.run('android', m.group(1)!);
        expect(r.exitCode, 0, reason: out(r));
        expect(buildName(), m.group(2), reason: 'for ${m.group(1)}');
      }
    });

    test('the reader of the built file gives every verdict it can, on files '
        'it builds itself', () {
      final r = Process.runSync('python3', [
        '-I',
        '../tool/store_artifact_version.py',
        '--self-test',
      ]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(r.stdout, contains('verdicts as expected'));
    });
  });

  // docs/design/android-play-release.md §6, §9 — decision 135. Run for real:
  // the stub `flutter` logs what it was given and leaves a mapping.txt where
  // AGP writes one, unless STUB_MAPPING=none.
  //
  // Java and Kotlin frames reach Sentry minified by R8. Sentry reads them only
  // with the mapping, and only if the app says which mapping it was built
  // with: `proguardUuid`, which sentry_flutter copies into the Android SDK
  // (sentry_native_java_init.dart:237 in 10.5.0 — null unless the app sets
  // it, and it erases the manifest's key). So each Android build gets its own UUID as a
  // define, and the printed upload must name that same UUID.
  group(
    'Android: each bundle names its R8 mapping, and the mapping is its own',
    () {
      late _ReleaseRepo repo;
      setUp(() => repo = _ReleaseRepo());
      tearDown(() => repo.dispose());

      String out(ProcessResult r) => '${r.stdout}${r.stderr}';
      String? definedUuid(String call) => RegExp(
        r'--dart-define=SENTRY_PROGUARD_UUID=(\S*)',
      ).firstMatch(call)?.group(1);
      String bundleCall() =>
          repo.flutterCalls.singleWhere((c) => c.contains('build appbundle'));
      String uploadLines(String o) => o
          .split('\n')
          .skipWhile((l) => !l.contains('upload-proguard'))
          .take(2)
          .join(' ');
      File mapping(String flavour) => File(
        '${repo.work.path}/mobile/build/app/outputs/mapping/'
        '${flavour}Release/mapping.txt',
      );
      File aab(String flavour) => File(
        '${repo.work.path}/mobile/build/app/outputs/bundle/'
        '${flavour}Release/app-$flavour-release.aab',
      );

      test('the printed upload names the UUID THIS build was given, and its '
          'mapping', () {
        final r = repo.run('android', 'pro');
        final o = out(r);
        expect(r.exitCode, 0, reason: o);
        final uuid = definedUuid(bundleCall());
        expect(
          uuid,
          matches(
            RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}'
              r'-[0-9a-f]{12}$',
            ),
          ),
          reason: bundleCall(),
        );
        final upload = uploadLines(o);
        expect(upload, contains('sentry-cli upload-proguard'));
        expect(upload, contains('--uuid $uuid'));
        expect(
          upload,
          contains('mobile/build/app/outputs/mapping/proRelease/mapping.txt'),
        );
      });

      test('two builds, two UUIDs — never a constant', () {
        final first = repo.run('android', 'pro');
        expect(first.exitCode, 0, reason: out(first));
        final second = repo.run('android', 'pro');
        expect(second.exitCode, 0, reason: out(second));
        final uuids = repo.flutterCalls
            .where((c) => c.contains('build appbundle'))
            .map(definedUuid)
            .toList();
        expect(uuids, hasLength(2));
        expect(uuids.first, isNotNull);
        expect(uuids.first, isNot(uuids.last));
      });

      test('a build that leaves no mapping is refused, renamed, and prints no '
          'upload — R8 did not run', () {
        final r = repo.run('android', 'pro', env: {'STUB_MAPPING': 'none'});
        final o = out(r);
        expect(r.exitCode, 1, reason: o);
        expect(o, contains('left no R8 mapping'));
        expect(o, isNot(contains('upload-proguard')));
        expect(o, isNot(contains('debug-files upload')));
        expect(aab('pro').existsSync(), isFalse, reason: 'left uploadable');
        expect(File('${aab('pro').path}.refused').existsSync(), isTrue);
      });

      test('a mapping left by an EARLIER run is never read as this one', () {
        mapping('pro').parent.createSync(recursive: true);
        mapping('pro').writeAsStringSync('# yesterday\n');
        final r = repo.run('android', 'pro', env: {'STUB_MAPPING': 'none'});
        expect(r.exitCode, 1, reason: out(r));
        expect(out(r), isNot(contains('upload-proguard')));
      });

      test('a bundle the TLS gate refuses prints no mapping upload', () {
        final r = repo.run('android', 'pro', env: {'STUB_AAB': 'vulnerable'});
        expect(r.exitCode, 1, reason: out(r));
        expect(out(r), isNot(contains('upload-proguard')));
      });

      test('iOS: no UUID is passed and no mapping upload is printed', () {
        final r = repo.run('ios', 'pro');
        expect(r.exitCode, 0, reason: out(r));
        final ipa = repo.flutterCalls.singleWhere(
          (c) => c.contains('build ipa'),
        );
        expect(ipa, isNot(contains('SENTRY_PROGUARD_UUID')));
        expect(out(r), isNot(contains('upload-proguard')));
      });

      test('the define the script passes is the very name the app reads', () {
        final r = repo.run('android', 'consumer');
        expect(r.exitCode, 0, reason: out(r));
        expect(definedUuid(bundleCall()), isNotNull, reason: bundleCall());
        expect(
          File(
            'lib/core/observability/error_reporting.dart',
          ).readAsStringSync(),
          contains("String.fromEnvironment('SENTRY_PROGUARD_UUID')"),
        );
      });
    },
  );

  // docs/design/pro-android-signup.md §5.1, §8.1 P9. Run for real, the
  // target read from what the stub `flutter` was given: the Android Pro app
  // signs salons up and the iOS one must not carry it, so the Pro flavour's
  // entry depends on the PLATFORM too. An `android pro` built from
  // main_pro.dart ships without its sign-up; an `ios pro` built from
  // main_pro_android.dart ships what Apple refused (3.1.1).
  group('the Pro entry is chosen by platform as well as flavour (P9)', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String targetOf(String platform, String flavour) {
      final r = repo.run(platform, flavour);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final call = repo.flutterCalls.lastWhere((c) => c.contains('build '));
      final target = RegExp(r'--target (\S+)').firstMatch(call)?.group(1);
      expect(target, isNotNull, reason: call);
      return target!;
    }

    test('android pro → lib/main_pro_android.dart', () {
      expect(targetOf('android', 'pro'), 'lib/main_pro_android.dart');
    });

    test('ios pro → lib/main_pro.dart', () {
      expect(targetOf('ios', 'pro'), 'lib/main_pro.dart');
    });

    test('consumer → lib/main.dart, on both', () {
      expect(targetOf('android', 'consumer'), 'lib/main.dart');
      expect(targetOf('ios', 'consumer'), 'lib/main.dart');
    });
  });

  // docs/design/store-build-sentry.md §3, §6 (G1–G9). Run for real: the stub
  // `flutter` writes a map, one `.symbols` per ABI and the iOS dSYM; the REAL
  // tool/dart_symbol_map.py judges them, the stub `sentry-cli` reading the
  // debug IDs. Builds 788, 794 and 956 wrote no map, so Sentry titled one
  // PlatformException « YJ », then « eK ».
  group('Sentry reads the Dart type names: the obfuscation map (§3)', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';
    String mapOption(String call) =>
        RegExp(
          r'--extra-gen-snapshot-options=--save-obfuscation-map=(\S+)',
        ).firstMatch(call)?.group(1) ??
        '';
    File map(String platform) => File(
      '${repo.work.path}/mobile/build/obfuscation/$platform-pro/'
      'obfuscation.map.json',
    );
    File aab() => File(
      '${repo.work.path}/mobile/build/app/outputs/bundle/proRelease/'
      'app-pro-release.aab',
    );
    File ipa() => File('${repo.work.path}/mobile/build/ios/ipa/MyWeli-pro.ipa');
    File refused(File f) => File('${f.path}.refused');

    /// A refusal prints nothing that says how to ship.
    void nothingPrinted(String o) {
      for (final step in [
        'debug-files upload',
        'dart-symbol-map upload',
        'releases -o',
        'upload-proguard',
        '--upload-package',
        'git tag store/',
      ]) {
        expect(o, isNot(contains(step)), reason: 'printed after a refusal');
      }
    }

    test('G1: the build keeps --obfuscate and its debug info, and writes the '
        'map to a folder of its own platform and flavour', () {
      final paths = <String>[];
      for (final platform in ['android', 'ios']) {
        final r = repo.run(platform, 'pro');
        expect(r.exitCode, 0, reason: out(r));
        final call = repo.flutterCalls.last;
        expect(call, contains('--obfuscate'));
        expect(call, contains('--split-debug-info=build/symbols/pro'));
        final path = mapOption(call);
        expect(path, startsWith('/'), reason: 'not absolute: $call');
        expect(
          path,
          endsWith(
            '/mobile/build/obfuscation/$platform-pro/obfuscation.map.json',
          ),
          reason: call,
        );
        paths.add(path);
      }
      expect(paths.toSet(), hasLength(2), reason: 'two platforms, one map');
    });

    test('G2: the map\'s folder exists when the build starts — without it '
        'gen_snapshot fails the build', () {
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), isNot(contains('Unable to write file')));
      expect(map('android').existsSync(), isTrue);
    });

    test('G3: a map left by an earlier run is never read as this one', () {
      map('android')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('["Yesterday","a"]');
      final r = repo.run('android', 'pro', env: {'STUB_MAP': 'none'});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('no obfuscation map'));
      expect(refused(aab()).existsSync(), isTrue);
    });

    for (final bad in ['none', 'odd', 'object', 'empty', 'space', 'numbers']) {
      test('G4: a map that is « $bad » is refused, the bundle renamed, and '
          'nothing printed after it', () {
        final r = repo.run('android', 'pro', env: {'STUB_MAP': bad});
        final o = out(r);
        expect(r.exitCode, 1, reason: o);
        expect(o, contains('REFUSED'));
        expect(o, contains('obfuscation map was refused'));
        nothingPrinted(o);
        expect(aab().existsSync(), isFalse, reason: 'left uploadable');
        expect(refused(aab()).existsSync(), isTrue);
      });
    }

    test('G4: on iOS, a bad map is refused before App Store Connect sees the '
        'IPA', () {
      final r = repo.run('ios', 'pro', env: {'STUB_MAP': 'odd'});
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, contains('a map is pairs'));
      expect(repo.xcrunCalls, isEmpty, reason: 'sent to Apple anyway');
      nothingPrinted(o);
      expect(ipa().existsSync(), isFalse, reason: 'left uploadable');
      expect(refused(ipa()).existsSync(), isTrue);
    });

    for (final (how, why) in [
      ('name', 'carries the map as'),
      ('copy', 'carries a copy of the map as'),
    ]) {
      test('G5: the map inside the bundle, by its $how, is refused', () {
        final r = repo.run('android', 'pro', env: {'STUB_LEAK': how});
        final o = out(r);
        expect(r.exitCode, 1, reason: o);
        expect(o, contains(why));
        nothingPrinted(o);
        expect(refused(aab()).existsSync(), isTrue);
      });
    }

    test('G5: a copy of the map inside the IPA is refused, before App Store '
        'Connect', () {
      final r = repo.run('ios', 'pro', env: {'STUB_LEAK': 'copy'});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('carries a copy of the map as'));
      expect(repo.xcrunCalls, isEmpty);
      expect(refused(ipa()).existsSync(), isTrue);
    });

    test('G5, the control: R8\'s …/obfuscation/proguard.map is in every '
        'bundle, and does not refuse it', () {
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(
        _zipNames(aab()),
        contains(
          'BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map',
        ),
        reason: 'the control must be real',
      );
    });

    test('G6: Android pairs the three .symbols THIS build wrote, never an '
        'older one', () {
      File('${repo.work.path}/mobile/build/symbols/pro/app.android-x86.symbols')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('11111111-1111-1111-1111-111111111111\n')
        ..setLastModifiedSync(
          DateTime.now().subtract(const Duration(hours: 1)),
        );
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(_mapUploads(o).map((p) => p.$2), [
        'mobile/build/symbols/pro/app.android-arm.symbols',
        'mobile/build/symbols/pro/app.android-arm64.symbols',
        'mobile/build/symbols/pro/app.android-x64.symbols',
      ]);
      expect(o, isNot(contains('11111111-1111')));
    });

    test('G6: a build that wrote no .symbols is refused', () {
      final r = repo.run('android', 'pro', env: {'STUB_SYMBOLS': 'none'});
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, contains('wrote no mobile/build/symbols/pro/app.android-*'));
      nothingPrinted(o);
      expect(refused(aab()).existsSync(), isTrue);
    });

    test('G7: iOS pairs the parked archive\'s App dSYM', () {
      final r = repo.run('ios', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(_mapUploads(o).map((p) => p.$2), [
        'mobile/build/ios/archive/Runner-pro-1.xcarchive/dSYMs/'
            'App.framework.dSYM/Contents/Resources/DWARF/App',
      ]);
    });

    test('G7: an archive without the App dSYM is refused, before App Store '
        'Connect', () {
      final r = repo.run('ios', 'pro', env: {'STUB_NO_DSYM': '1'});
      final o = out(r);
      expect(r.exitCode, 1, reason: o);
      expect(o, contains('holds no App dSYM'));
      expect(repo.xcrunCalls, isEmpty);
      nothingPrinted(o);
      expect(refused(ipa()).existsSync(), isTrue);
    });

    test('G8: each upload names its own marked copy and its own debug file, '
        'and the server read names every debug ID', () {
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      final names = jsonDecode(map('android').readAsStringSync()) as List;
      final pairs = _mapUploads(o);
      expect(pairs, hasLength(3), reason: o);
      final copies = <String>{};
      for (final (copy, debugFile) in pairs) {
        // The stub `sentry-cli` answers a file's first line as its debug ID.
        final id = File('${repo.work.path}/$debugFile').readAsLinesSync().first;
        expect(copy, 'mobile/build/obfuscation/android-pro/$id.json');
        final content = File('${repo.work.path}/$copy').readAsStringSync();
        final list = jsonDecode(content) as List;
        expect(list.take(2), ['SENTRY_DEBUG_ID_MARKER', id]);
        expect(list.skip(2), names, reason: 'the map itself, after the pair');
        expect(
          o.substring(o.indexOf('symbolType')),
          contains('  $id\n'),
          reason: 'the server read does not name $id',
        );
        copies.add(content);
      }
      expect(
        copies,
        hasLength(3),
        reason: 'identical copies: the server files them under one debug ID',
      );
    });

    for (final n in ['0', '2']) {
      test('G8: a debug file holding $n debug IDs is refused', () {
        final r = repo.run('android', 'pro', env: {'STUB_DEBUG_IDS': n});
        final o = out(r);
        expect(r.exitCode, 1, reason: o);
        expect(o, contains('holds $n debug IDs'));
        nothingPrinted(o);
      });
    }

    test('G9: no sentry-cli is refused before any secret is read', () {
      final r = repo.run(
        'android',
        'pro',
        env: {'SENTRY_CLI': '${repo.root.path}/nowhere/sentry-cli'},
      );
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('no usable sentry-cli'));
      expect(repo.gcloudCalls, isEmpty, reason: 'a secret was read first');
      expect(repo.flutterCalls, isEmpty);
    });

    test('G9: a sentry-cli without dart-symbol-map is refused the same way, '
        'its error shown', () {
      final r = repo.run('ios', 'pro', env: {'STUB_SENTRY_OLD': '1'});
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains("unrecognized subcommand 'dart-symbol-map'"));
      expect(out(r), contains('no usable sentry-cli'));
      expect(repo.gcloudCalls, isEmpty);
    });
  });

  // docs/design/store-build-sentry.md §4, §6 (G10–G16). Run for real, with
  // store tags on the throwaway origin only. Given ONE commit, Sentry starts
  // the range at the newest release of ANY app in the project: build 956
  // carried 0 commits instead of 162.
  group('each release names its own commits, from the previous store build '
      '(§4)', () {
    late _ReleaseRepo repo;
    setUp(() => repo = _ReleaseRepo());
    tearDown(() => repo.dispose());

    String out(ProcessResult r) => '${r.stdout}${r.stderr}';
    String range(int from) =>
        '--commit "Zaslons/myweli@${repo.shaOf(from)}..${repo.head}"';

    /// The single-commit form that gave build 956 zero commits.
    final singleCommit = RegExp(r'Zaslons/myweli@[0-9a-f]{40}"');

    test('G10: the range starts at the newest store build of THIS app on THIS '
        'platform; other apps\' and platforms\' tags are ignored', () {
      repo.advance(5); // HEAD is build 6
      repo.tag('store/android/pro/2', repo.shaOf(2));
      repo.tag('store/android/pro/3', repo.shaOf(3));
      repo.tag('store/ios/pro/4', repo.shaOf(4));
      repo.tag('store/android/consumer/5', repo.shaOf(5));
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains(range(3)));
      expect(o, contains('store/android/pro/3 (build 3)'));
      expect(o, contains('commitCount must be 3,'));
    });

    test('G10: iOS reads its own tags the same way', () {
      repo.advance(3); // HEAD is build 4
      repo.tag('store/ios/pro/2', repo.shaOf(2));
      repo.tag('store/android/pro/3', repo.shaOf(3));
      final r = repo.run('ios', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains(range(2)));
      expect(out(r), contains('commitCount must be 2,'));
    });

    // Sentry keeps the newest 100 commits of a release: 100 of 162 for build
    // 956, 100 of 179 for build 960. A check that asked for the range's own
    // count would call every long, correct range a failure.
    test('G17: a range of exactly 100 commits is asked for whole', () {
      repo.advance(101); // HEAD is build 102
      repo.tag('store/android/pro/2', repo.shaOf(2));
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains(range(2)));
      expect(o, contains('commitCount must be 100, the\n'));
      expect(o, isNot(contains('keeps the newest')));
    });

    test('G17: past 100, the check asks for the 100 Sentry keeps, names the '
        'real count, and the range itself is not shortened', () {
      repo.advance(102); // HEAD is build 103
      repo.tag('store/android/pro/2', repo.shaOf(2));
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains(range(2)));
      expect(o, contains('commitCount must be 100, not 101.'));
      expect(o, contains('counts 101 commits'));
      expect(o, contains('Sentry keeps the newest 100 of a release'));
      expect(o, isNot(contains('commitCount must be 101')));
    });

    test('G11: a store tag that exists on origin only is still found', () {
      repo.advance(2); // HEAD is build 3
      repo.tag('store/android/pro/2', repo.shaOf(2), local: false);
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains(range(2)));
    });

    test('G11: a store tag that moved on origin is refused, not followed, '
        'before any secret is read', () {
      repo.advance(2);
      repo.tag(
        'store/android/pro/2',
        repo.shaOf(2),
        local: false,
        annotated: true,
      );
      repo.tag('store/android/pro/2', repo.shaOf(2), remote: false);
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('could not fetch the store tags'));
      // The « (above) » the refusal points at: git's line naming the tag.
      expect(out(r), contains('[rejected]'));
      expect(out(r), contains('store/android/pro/2 -> store/android/pro/2'));
      expect(repo.gcloudCalls, isEmpty);
    });

    test('G11: a tag recorded here and not yet pushed is kept, even where '
        'git prunes on fetch', () {
      repo.advance(2); // HEAD is build 3
      repo.tag('store/android/pro/2', repo.shaOf(2), remote: false);
      final config = Process.runSync('git', [
        'config',
        'fetch.prune',
        'true',
      ], workingDirectory: repo.work.path);
      expect(config.exitCode, 0, reason: '${config.stderr}');
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains(range(2)));
    });

    test('G12: a commit this app already shipped on this platform is refused '
        'before any secret is read', () {
      repo.advance(1); // HEAD is build 2
      repo.tag('store/android/pro/2', repo.head);
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 1, reason: out(r));
      expect(out(r), contains('already store build 2 of pro on android'));
      expect(repo.gcloudCalls, isEmpty);
      expect(repo.flutterCalls, isEmpty);
    });

    for (final name in [
      'store/android/pro/5',
      'store/android/pro/latest',
      'store/android/pro/tmp/2', // `*` crosses `/`: its last part is a count
    ]) {
      test('G13: a tag whose number is not its commit\'s count is refused: '
          '$name', () {
        repo.advance(3);
        repo.tag(name, repo.shaOf(2));
        final r = repo.run('android', 'pro');
        expect(r.exitCode, 1, reason: out(r));
        expect(out(r), contains('$name does not name a store build'));
        expect(repo.gcloudCalls, isEmpty);
      });
    }

    test('G14: no earlier store build of this app on this platform: the '
        'release is created, no commits are named, never a single one', () {
      repo.advance(3); // other apps and platforms have shipped
      repo.tag('store/ios/pro/2', repo.shaOf(2));
      repo.tag('store/android/consumer/3', repo.shaOf(3));
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(
        o,
        contains(
          'releases -o myweli -p myweli-app new "com.myweli.pro@2.7.18+4"',
        ),
      );
      expect(o, contains('No set-commits'));
      expect(o, isNot(contains('set-commits "')));
      expect(singleCommit.hasMatch(o), isFalse, reason: o);
    });

    test('G15: a commit shipped on both platforms is one release: the range '
        'starts at the OLDER of the two previous builds', () {
      repo.advance(3); // HEAD is build 4
      repo.tag('store/ios/pro/2', repo.shaOf(2));
      repo.tag('store/android/pro/3', repo.shaOf(3));
      repo.tag('store/ios/pro/4', repo.head); // iOS already shipped HEAD
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains(range(2)));
      expect(o, contains('also shipped as store/ios/pro/4'));
      expect(o, contains('commitCount must be 2,'));
    });

    test('G15, the control: the other platform has not shipped this commit, '
        'so the range is this platform\'s own', () {
      repo.advance(3);
      repo.tag('store/ios/pro/2', repo.shaOf(2));
      repo.tag('store/android/pro/3', repo.shaOf(3));
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains(range(3)));
      expect(out(r), isNot(contains('also shipped as')));
    });

    test('G15: the other platform shipped this commit as its FIRST build: '
        'the range is this platform\'s own, and said so', () {
      repo.advance(3); // HEAD is build 4
      repo.tag('store/android/pro/2', repo.shaOf(2));
      repo.tag('store/ios/pro/4', repo.head);
      final r = repo.run('android', 'pro');
      final o = out(r);
      expect(r.exitCode, 0, reason: o);
      expect(o, contains(range(2)));
      expect(o, contains('also shipped\nas store/ios/pro/4'));
      expect(o, contains("that platform's first store build"));
      expect(o, isNot(contains('older of the two')));
    });

    test('G15: this platform\'s previous build when it is the older one', () {
      repo.advance(3);
      repo.tag('store/android/pro/2', repo.shaOf(2));
      repo.tag('store/ios/pro/3', repo.shaOf(3));
      repo.tag('store/ios/pro/4', repo.head);
      final r = repo.run('android', 'pro');
      expect(r.exitCode, 0, reason: out(r));
      expect(out(r), contains(range(2)));
    });

    test('G16: the tag to record names this platform, app, build and commit, '
        'and is printed, never pushed', () {
      repo.advance(2); // HEAD is build 3
      for (final platform in ['android', 'ios']) {
        final r = repo.run(platform, 'pro');
        final o = out(r);
        expect(r.exitCode, 0, reason: o);
        expect(o, contains('\n  git tag store/$platform/pro/3 ${repo.head}\n'));
        expect(
          o,
          contains('\n  git push origin refs/tags/store/$platform/pro/3\n'),
        );
        final other = platform == 'ios' ? 'android' : 'ios';
        expect(o, contains('Record it BEFORE building $other from this'));
      }
      expect(repo.originTags, isEmpty, reason: 'the script pushed a tag');
    });
  });

  // docs/design/store-build-sentry.md §6: the checker itself, each check given
  // a bad input, with the stub `sentry-cli` of _ReleaseRepo.
  group('tool/dart_symbol_map.py, given each bad input (§3.2)', () {
    late _ReleaseRepo repo;
    late Directory dir;
    setUpAll(() => repo = _ReleaseRepo());
    tearDownAll(() => repo.dispose());

    void write(String name, String content) =>
        File('${dir.path}/$name').writeAsStringSync(content);
    void zip(String name, Map<String, String> entries) =>
        _writeZip('${dir.path}/$name', entries);
    setUp(() {
      dir = Directory.systemTemp.createTempSync('symbol-map-');
      write('obfuscation.map.json', _goodMap);
      write('arm64.symbols', '$_id1\n');
      write('x64.symbols', '$_id2\n');
      zip('app.aab', {
        'base/lib/arm64-v8a/libapp.so': 'code',
        'BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map':
            '# R8',
      });
    });
    tearDown(() => dir.deleteSync(recursive: true));
    ProcessResult check({
      List<String> files = const ['arm64.symbols'],
      Map<String, String> env = const {},
      String cli = '',
    }) => Process.runSync(
      'python3',
      [
        '-I',
        '../tool/dart_symbol_map.py',
        '--map',
        '${dir.path}/obfuscation.map.json',
        '--artifact',
        '${dir.path}/app.aab',
        '--sentry-cli',
        cli.isEmpty ? '${repo.stubs.path}/sentry-cli' : cli,
        for (final f in files) '${dir.path}/$f',
      ],
      environment: {'STUB_LOG': '${repo.root.path}/log', ...env},
    );
    void refuses(ProcessResult r, String why) {
      expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
      expect(r.stderr, contains('REFUSED'));
      expect(r.stderr, contains(why));
      expect(r.stdout, isEmpty, reason: 'a pair printed after a refusal');
    }

    test('a good map, a clean artifact (R8\'s proguard.map in it) and two '
        'debug files: two marked copies, two pairs', () {
      final r = check(files: ['arm64.symbols', 'x64.symbols']);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(
        r.stdout,
        '$_id1\t${dir.path}/arm64.symbols\n$_id2\t${dir.path}/x64.symbols\n',
      );
      final names = jsonDecode(_goodMap) as List;
      for (final id in [_id1, _id2]) {
        expect(jsonDecode(File('${dir.path}/$id.json').readAsStringSync()), [
          'SENTRY_DEBUG_ID_MARKER',
          id,
          ...names,
        ]);
      }
    });

    final badMaps = {
      'missing': (null, 'no obfuscation map at'),
      'with a leading space': (' $_goodMap', 'does not start with "["'),
      'an object': ('{"a":"b"}', 'does not start with "["'),
      'cut short': ('["a","b"', 'is not valid JSON'),
      'not strings': ('[1,2]', 'not a JSON array of strings'),
      'empty': ('[]', 'is empty'),
      'odd': ('["a","b","c"]', 'has 3 entries'),
    };
    badMaps.forEach((what, bad) {
      test('a map $what is refused', () {
        final (content, why) = bad;
        final f = File('${dir.path}/obfuscation.map.json');
        content == null ? f.deleteSync() : f.writeAsStringSync(content);
        refuses(check(), why);
      });
    });

    test('an artifact that is not a zip is refused', () {
      write('app.aab', 'ipa');
      refuses(check(), 'cannot read');
    });

    test('an artifact holding a file named like the map, other bytes, is '
        'refused', () {
      zip('app.aab', {'base/assets/obfuscation.map.json': '["Older","x"]'});
      refuses(check(), 'carries the map as base/assets/obfuscation.map.json');
    });

    test('an artifact holding the map\'s bytes under another name is '
        'refused', () {
      zip('app.aab', {'base/assets/NOTICES.Z': _goodMap});
      refuses(check(), 'carries a copy of the map as base/assets/NOTICES.Z');
    });

    test('no debug file is refused', () {
      refuses(check(files: []), 'no debug file to pair');
    });

    test('a debug file that is not there is refused', () {
      refuses(check(files: ['arm.symbols']), 'no debug file at');
    });

    test('a debug file with no debug ID, or two, is refused', () {
      refuses(check(env: {'STUB_DEBUG_IDS': '0'}), 'holds 0 debug IDs');
      refuses(check(env: {'STUB_DEBUG_IDS': '2'}), 'holds 2 debug IDs');
    });

    test('two debug files sharing one debug ID are refused', () {
      write('x64.symbols', '$_id1\n');
      refuses(
        check(files: ['arm64.symbols', 'x64.symbols']),
        'share the debug ID',
      );
    });

    test(
      'an answer that is not a debug ID is refused: it would name a file',
      () {
        write('arm64.symbols', '../../evil\n');
        // Outside the temporary folder, so it outlives a run: one left by a
        // run without the check (a mutation) must not decide this one.
        final escaped = File('${dir.path}/../../evil.json');
        if (escaped.existsSync()) escaped.deleteSync();
        refuses(check(), 'is not a debug ID');
        expect(escaped.existsSync(), isFalse);
      },
    );

    test('a debug ID with a trailing newline is refused: it would name a '
        'file and break the pairs', () {
      refuses(check(env: {'STUB_DEBUG_IDS': 'nl'}), 'is not a debug ID');
    });

    test('a file sentry-cli cannot read is refused, its error shown', () {
      write('arm64.symbols', 'unsupported\n');
      final r = check();
      refuses(r, 'could not read');
      expect(r.stderr, contains('Unsupported file'));
    });

    test('a sentry-cli that does not run is refused', () {
      refuses(check(cli: '${repo.root.path}/nowhere/sentry-cli'), 'cannot run');
    });
  });

  group('the premise: the two entry points are different apps', () {
    /// If these ever converged, `--target` would stop mattering and the test
    /// above would be pinning a flag with no consequence. Stating the reason
    /// out loud is what keeps the rest of this file meaningful.
    test('they mount different routers', () {
      final consumer = File('lib/main.dart').readAsStringSync();
      final pro = File('lib/main_pro.dart').readAsStringSync();

      expect(consumer, contains('AppRouter.router'));
      expect(pro, contains('ProRouter.router'));
      expect(consumer.contains('ProRouter.router'), isFalse);
    });

    test('and nothing picks between them at runtime', () {
      // `--flavor` sets `FLUTTER_APP_FLAVOR`, but no Dart code reads it — so
      // there is no later chance for the app to notice it is the wrong one.
      final lib = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final readers = lib
          .where((f) => f.readAsStringSync().contains('appFlavor'))
          .map((f) => f.path)
          .toList();
      expect(
        readers,
        isEmpty,
        reason:
            'if something starts branching on the flavour at runtime, the '
            'wrong-app failure stops being silent and this file needs revisiting',
      );
    });
  });
}

/// A throwaway repository holding `tool/release_build.sh` (the real file), at
/// its own `origin/main` and clean — the only state the script builds from —
/// with `gcloud`, `node`, `flutter`, `xcrun` and `sentry-cli` stubbed on PATH.
/// The stubs log what reached them; `flutter build ipa` leaves an IPA and an
/// archive behind, and both builds an obfuscation map and their debug files.
/// Its versions file says 3.1.4 for consumer and 2.7.18 for pro; its pubspec
/// says 9.8.7, which no store build may carry.
class _ReleaseRepo {
  _ReleaseRepo() {
    root = Directory.systemTemp.createTempSync('release-repo-');
    work = Directory('${root.path}/work')..createSync();
    stubs = Directory('${root.path}/stubs')..createSync();
    Directory('${work.path}/tool').createSync();
    File(
      '${work.path}/tool/release_build.sh',
    ).writeAsStringSync(File('../tool/release_build.sh').readAsStringSync());
    // The real verifier, not a stub: the Android cases run it against an AAB
    // the stub `flutter` writes with its own --write-fixture.
    File('${work.path}/tool/verify_android_tls.py').writeAsStringSync(
      File('../tool/verify_android_tls.py').readAsStringSync(),
    );
    // The real map checker too (store-build-sentry.md §3.2): it judges what
    // the stub `flutter` wrote, with the stub `sentry-cli` reading debug IDs.
    File(
      '${work.path}/tool/dart_symbol_map.py',
    ).writeAsStringSync(File('../tool/dart_symbol_map.py').readAsStringSync());
    // The real reader of the built file too (store-version-per-app.md §3.3):
    // it judges the IPA or the bundle the stub `flutter` wrote, which its own
    // --stamp filled with the numbers that build was given.
    File('${work.path}/tool/store_artifact_version.py').writeAsStringSync(
      File('../tool/store_artifact_version.py').readAsStringSync(),
    );
    // The real check of Android's copy too (android-backup-off.md §6): it reads
    // the bundle with the stub `aapt2` below. That one sits in an SDK the stub
    // `flutter` names in local.properties, as the real one does at each build;
    // `run` empties ANDROID_HOME, which the release Mac does not set.
    File('${work.path}/tool/verify_android_backup.py').writeAsStringSync(
      File('../tool/verify_android_backup.py').readAsStringSync(),
    );
    final aapt2 = File('${root.path}/sdk/build-tools/36.0.0/aapt2')
      ..createSync(recursive: true)
      ..writeAsStringSync(_stubAapt2);
    Process.runSync('chmod', ['+x', aapt2.path]);
    Directory('${work.path}/mobile').createSync();
    // Three numbers that are nobody else's: the versions file's two differ
    // from the pubspec's, and from this repository's own file, so a script
    // that reads the wrong place gives a wrong answer, not the right one by
    // luck (store-version-per-app.md §8).
    File(
      '${work.path}/mobile/pubspec.yaml',
    ).writeAsStringSync('name: myweli\nversion: 9.8.7+1\n');
    File(
      '${work.path}/mobile/store_versions.yaml',
    ).writeAsStringSync('# one line per app\nconsumer: 3.1.4\npro: 2.7.18\n');
    Directory('${work.path}/infra/mobile').createSync(recursive: true);
    File(
      '${work.path}/infra/mobile/96-verify-google-identity.mjs',
    ).writeAsStringSync('// stub\n');
    File(
      '${work.path}/.gitignore',
    ).writeAsStringSync('mobile/build/\nmobile/android/local.properties\n');
    _git(['init', '-q', '-b', 'main']);
    commit('base');
    // `-b main` on the bare repository too: its HEAD otherwise follows the
    // machine's `init.defaultBranch` — `master` on the Linux runners — and a
    // clone of it checks out nothing (found by CI, invisible on a Mac set to
    // `main`).
    Process.runSync('git', [
      'init',
      '-q',
      '--bare',
      '-b',
      'main',
      '${root.path}/origin.git',
    ]);
    _git(['remote', 'add', 'origin', '${root.path}/origin.git']);
    _git(['push', '-q', 'origin', 'main']);
    _git(['fetch', '-q', 'origin']);
    _stub('gcloud', r'''
echo "$*" >> "$STUB_LOG/gcloud"
case "$*" in
  *--secret=MOBILE_SENTRY_DSN*) echo 'https://abc123@o1.ingest.de.sentry.io/2' ;;
  *--secret=SENTRY_DSN*) echo 'https://def456@o1.ingest.de.sentry.io/3' ;;
  *--secret=CARTO_BASEMAPS_KEY*) printf '%s\n' "${STUB_CARTO_KEY:-aB3_-zZ9-q_Wk8yLmN0pQrStU}" ;;
  *) exit 99 ;;
esac
''');
    _stub('node', r'''
echo STUB_NODE_REACHED
exit "${STUB_NODE_EXIT:-0}"
''');
    // Logs its arguments, one call per line, so a test can read what a build
    // was GIVEN (`flutterCalls`) — the R8 mapping's UUID, and B0.17's PR A
    // (pro-android-signup.md P9) after it.
    // gen_snapshot does not create the obfuscation map's folder: the real
    // build fails without it (store-build-sentry.md §2.1, measured), and so
    // does this stub. Otherwise it writes what a build leaves for Sentry —
    // the map, one `.symbols` per ABI, the iOS dSYM — and a zip IPA, through
    // stub_outputs.py below. Last, it writes into the IPA or the bundle the
    // `--build-name` and `--build-number` it was given, with the real reader's
    // own --stamp (STUB_VERSION and STUB_BUILD ask for a fault instead).
    _stub('flutter', r'''
echo STUB_FLUTTER_REACHED
echo "$*" >> "$STUB_LOG/flutter"
map=''
symbols=''
flavor=''
name=''
number=''
prev=''
for a in "$@"; do
  case "$a" in
    --extra-gen-snapshot-options=--save-obfuscation-map=*)
      map="${a#--extra-gen-snapshot-options=--save-obfuscation-map=}" ;;
    --split-debug-info=*) symbols="${a#--split-debug-info=}" ;;
  esac
  [ "$prev" = '--flavor' ] && flavor="$a"
  [ "$prev" = '--build-name' ] && name="$a"
  [ "$prev" = '--build-number' ] && number="$a"
  prev="$a"
done
# What the artifact will hold: the numbers this build was GIVEN, as a real
# build writes them. With no --build-name a real build takes the pubspec's
# version, so this one does too: a script that drops the flag then ships
# the number both apps share, which is the fault the read-back is for.
# A test can ask for a fault instead: `other` is another well-formed number,
# `none` no number at all.
if [ -z "$name" ]; then
  name="$(sed -n 's/^version:[[:space:]]*\([^+[:space:]]*\).*/\1/p' pubspec.yaml)"
fi
case "${STUB_VERSION:-given}" in other) name='9.9.9' ;; none) name='' ;; esac
case "${STUB_BUILD:-given}" in other) number='424242' ;; none) number='' ;; esac
if [ -n "$map" ] && [ ! -d "$(dirname "$map")" ]; then
  echo "Error: Unable to write file: $map" >&2
  echo "Dart snapshot generator failed with exit code 255" >&2
  exit 1
fi
case "$*" in
  *"build ipa"*)
    sleep 1
    mkdir -p build/ios/ipa build/ios/archive
    if [ -z "$STUB_NO_ARCHIVE" ]; then
      mkdir -p build/ios/archive/Runner.xcarchive/dSYMs
    fi
    python3 -I "$(dirname "$0")/stub_outputs.py" ios "$map" "$symbols" "$flavor"
    python3 -I ../tool/store_artifact_version.py --stamp \
      build/ios/ipa/MyWeli.ipa "$name" "$number"
    ;;
  *"build appbundle"*)
    if [ "${STUB_AAB:-fixed}" != none ]; then
      python3 -I ../tool/verify_android_tls.py --write-fixture \
        "${STUB_AAB:-fixed}" \
        "build/app/outputs/bundle/${flavor}Release/app-$flavor-release.aab"
    fi
    # What R8 leaves behind, at AGP's path for the flavour's release.
    if [ "${STUB_MAPPING:-yes}" != none ]; then
      mkdir -p "build/app/outputs/mapping/${flavor}Release"
      printf '# R8 mapping\n' > "build/app/outputs/mapping/${flavor}Release/mapping.txt"
    fi
    python3 -I "$(dirname "$0")/stub_outputs.py" android "$map" "$symbols" "$flavor"
    mkdir -p android
    echo "sdk.dir=$STUB_SDK" > android/local.properties
    aab="build/app/outputs/bundle/${flavor}Release/app-$flavor-release.aab"
    if [ -f "$aab" ]; then
      python3 -I ../tool/store_artifact_version.py --stamp "$aab" "$name" "$number"
    fi
    ;;
esac
''');
    File('${stubs.path}/stub_outputs.py').writeAsStringSync(_stubOutputs);
    // Sentry's tool, for the one thing the script asks of it: a debug file's
    // ID, read locally (`debug-files check --json`). The ID is the first line
    // of the file the stub `flutter` wrote; STUB_DEBUG_IDS=0 or 2 answers
    // none or two. STUB_SENTRY_OLD plays a sentry-cli without dart-symbol-map.
    _stub('sentry-cli', r'''
echo "$*" >> "$STUB_LOG/sentry-cli"
case "$1 $2" in
  'dart-symbol-map upload')
    if [ -n "$STUB_SENTRY_OLD" ]; then
      echo "error: unrecognized subcommand 'dart-symbol-map'" >&2
      exit 2
    fi
    echo 'Usage: sentry-cli dart-symbol-map upload [OPTIONS] <MAPPING> <DEBUG_FILE>'
    ;;
  'debug-files check')
    for f; do :; done
    if [ ! -f "$f" ]; then
      echo "error: Failed to open file at $f" >&2
      exit 1
    fi
    id="$(head -n 1 "$f")"
    if [ "$id" = unsupported ]; then
      printf 'error: Failed to open file at %s\n\nCaused by:\n    Unsupported file\n' "$f" >&2
      exit 1
    fi
    case "${STUB_DEBUG_IDS:-1}" in
      0) v='' ;;
      nl) v="{\"debug_id\": \"$id\\n\"}" ;;
      2) v="{\"debug_id\": \"$id\"}, {\"debug_id\": \"${id%????}0000\"}" ;;
      *) v="{\"debug_id\": \"$id\", \"arch\": \"arm64\"}" ;;
    esac
    printf '{"type": "elf", "variants": [%s]}\n' "$v"
    ;;
  *) exit 99 ;;
esac
''');
    _stub('xcrun', r'''
echo "$*" >> "$STUB_LOG/xcrun"
exit "${STUB_VALIDATE_EXIT:-0}"
''');
    Directory('${root.path}/log').createSync();
  }

  late final Directory root;
  late final Directory work;
  late final Directory stubs;

  String get head =>
      (Process.runSync('git', [
                'rev-parse',
                'HEAD',
              ], workingDirectory: work.path).stdout
              as String)
          .trim();

  List<String> _log(String tool) {
    final f = File('${root.path}/log/$tool');
    return f.existsSync() ? f.readAsLinesSync() : const [];
  }

  List<String> get gcloudCalls => _log('gcloud');
  List<String> get xcrunCalls => _log('xcrun');
  List<String> get flutterCalls => _log('flutter');

  /// The commit whose count is [n]: build [n] in this repository.
  String shaOf(int n) =>
      (Process.runSync('git', [
                'rev-list',
                '--reverse',
                'HEAD',
              ], workingDirectory: work.path).stdout
              as String)
          .trim()
          .split('\n')[n - 1];

  /// [n] more commits, merged: origin/main is HEAD again, so a build runs.
  void advance(int n) {
    for (var i = 0; i < n; i++) {
      commit('change $i');
    }
    _git(['push', '-q', 'origin', 'main']);
    _git(['fetch', '-q', 'origin']);
  }

  /// A store tag (store-build-sentry.md §4), as the owner records one: here
  /// and on origin, or on origin only (another machine pushed it), or here
  /// only. [annotated] makes a different ref than a plain tag of the same
  /// commit — on origin, a tag that MOVED.
  void tag(
    String name,
    String sha, {
    bool local = true,
    bool remote = true,
    bool annotated = false,
  }) {
    _git([
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      'tag',
      if (annotated) ...['-a', '-m', name],
      name,
      sha,
    ]);
    if (remote) _git(['push', '-q', 'origin', 'refs/tags/$name']);
    if (!local) _git(['tag', '-d', name]);
  }

  /// The tags on origin: what the script itself pushed, if anything.
  String get originTags =>
      (Process.runSync('git', [
                'ls-remote',
                '--tags',
                'origin',
              ], workingDirectory: work.path).stdout
              as String)
          .trim();

  void commit(String message) {
    File(
      '${work.path}/mobile/HISTORY',
    ).writeAsStringSync('$message\n', mode: FileMode.append);
    _git(['add', '-A']);
    _git([
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      'commit',
      '-q',
      '-m',
      message,
    ]);
  }

  ProcessResult run(
    String platform,
    String flavour, {
    Map<String, String> env = const {},
  }) => Process.runSync(
    'bash',
    ['${work.path}/tool/release_build.sh', platform, flavour],
    environment: {
      'PATH': '${stubs.path}:${Platform.environment['PATH']}',
      'STUB_LOG': '${root.path}/log',
      'STUB_SDK': '${root.path}/sdk',
      'ANDROID_HOME': '',
      'ANDROID_SDK_ROOT': '',
      'ASC_KEY_ID': 'KEY123',
      'ASC_ISSUER_ID': 'issuer-uuid',
      ...env,
    },
  );

  /// Someone merges to main after this clone last fetched: the local
  /// `origin/main` is stale, HEAD still equals it.
  void advanceOrigin() {
    final other = '${root.path}/other';
    final cloned = Process.runSync('git', [
      'clone',
      '-q',
      '--branch',
      'main',
      '${root.path}/origin.git',
      other,
    ]);
    if (cloned.exitCode != 0) throw StateError('clone: ${cloned.stderr}');
    File(
      '$other/mobile/HISTORY',
    ).writeAsStringSync('merged\n', mode: FileMode.append);
    for (final a in [
      ['add', '-A'],
      ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '-m', 'm'],
      ['push', '-q', 'origin', 'HEAD:main'],
    ]) {
      final r = Process.runSync('git', a, workingDirectory: other);
      if (r.exitCode != 0) throw StateError('git $a: ${r.stderr}');
    }
  }

  void _git(List<String> args) {
    final r = Process.runSync('git', args, workingDirectory: work.path);
    if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
  }

  void _stub(String name, String body) {
    final f = File('${stubs.path}/$name')
      ..writeAsStringSync('#!/bin/sh\n$body');
    Process.runSync('chmod', ['+x', f.path]);
  }

  void dispose() => root.deleteSync(recursive: true);
}

const _id1 = '457fae7e-fcd2-3578-b5fd-bf2e8b893286';
const _id2 = 'e3c8b3ee-761e-6564-b5cf-899980f3b58d';
const _goodMap = '["MyHomePage","a","PlatformException","eK"]';

/// The printed `dart-symbol-map upload` commands: (marked copy, debug file).
List<(String, String)> _mapUploads(String o) {
  final lines = o.split('\n');
  return [
    for (var i = 0; i + 2 < lines.length; i++)
      if (lines[i].trimLeft().startsWith('sentry-cli dart-symbol-map upload'))
        (
          lines[i + 1].trim().replaceFirst(RegExp(r'\s*\\$'), ''),
          lines[i + 2].trim(),
        ),
  ];
}

/// A zip of [entries] (name → text), written by Python's zipfile.
void _writeZip(String path, Map<String, String> entries) {
  final r = Process.runSync('python3', [
    '-I',
    '-c',
    'import json, sys, zipfile\n'
        'with zipfile.ZipFile(sys.argv[1], "w") as z:\n'
        '    for k, v in json.loads(sys.argv[2]).items():\n'
        '        z.writestr(k, v)\n',
    path,
    jsonEncode(entries),
  ]);
  if (r.exitCode != 0) throw StateError('zip: ${r.stderr}');
}

/// The entry names of a zip (an AAB, an IPA).
List<String> _zipNames(File f) {
  final r = Process.runSync('python3', [
    '-I',
    '-c',
    'import sys, zipfile\n'
        'print("\\n".join(zipfile.ZipFile(sys.argv[1]).namelist()))\n',
    f.path,
  ]);
  if (r.exitCode != 0) throw StateError('unzip: ${r.stderr}');
  return (r.stdout as String).trim().split('\n');
}

/// `aapt2`, for the three questions tool/verify_android_backup.py asks. It
/// answers about the file it is GIVEN, in an APK's order: a bundle handed over
/// as it is has no AndroidManifest.xml at its root, and is an error here as it
/// is for the real one. STUB_BACKUP=silent prints a manifest that says nothing
/// about the copy; `broken` fails.
const _stubAapt2 = r'''#!/usr/bin/env python3
import os
import sys
import zipfile

which = os.environ.get('STUB_BACKUP', 'good')
if which == 'broken':
    sys.exit('error: the stub was asked to fail')
app = zipfile.ZipFile(sys.argv[-1])
package = app.read('resources.pb').decode()
RULES = 'res/xml/data_extraction_rules.xml'
android = 'A: http://schemas.android.com/apk/res/android:'
if sys.argv[1:4] == ['dump', 'xmltree', '--file']:
    app.getinfo(sys.argv[4])
    if sys.argv[4] == 'AndroidManifest.xml':
        print('  E: manifest (line=2)')
        print(f'    A: package="{package}" (Raw: "{package}")')
        print('      E: application (line=9)')
        if which == 'good':
            print(f'        {android}allowBackup(0x01010280)=false (Raw: "false")')
            print(f'        {android}dataExtractionRules(0x0101063e)='
                  '@xml/data_extraction_rules (Raw: "@xml/data_extraction_rules")')
    elif sys.argv[4] == RULES:
        print('E: data-extraction-rules (line=13)')
        for section in ('cloud-backup', 'device-transfer'):
            print(f'    E: {section} (line=14)')
            for place in ('root', 'file', 'database', 'sharedpref'):
                for domain in (place, f'device_{place}'):
                    print('        E: exclude (line=15)')
                    print(f'          A: domain="{domain}" (Raw: "{domain}")')
                    print('          A: path="." (Raw: ".")')
            print('        E: exclude (line=16)')
            print('          A: domain="external" (Raw: "external")')
            print('          A: path="." (Raw: ".")')
elif sys.argv[1:3] == ['dump', 'resources']:
    print('    resource 0x7f120000 xml/data_extraction_rules')
    print(f'      () (file) {RULES} type=protoXML')
''';

/// The files a build leaves for Sentry, written by the stub `flutter`:
/// `stub_outputs.py <android|ios> <map> <symbols folder> <flavour>`, run from
/// mobile/. STUB_MAP picks the map (good, none, odd, object, empty, space,
/// numbers); STUB_SYMBOLS=none writes no Android `.symbols`; STUB_NO_DSYM
/// leaves the iOS archive without its App dSYM; STUB_LEAK puts the map in the
/// artifact, `name` under its own name (other bytes), `copy` byte-identical
/// under another. Every AAB also gets R8's `…/obfuscation/proguard.map`, the
/// entry a match on the word « obfuscation » would wrongly refuse. A debug
/// file's first line is its debug ID, for the stub `sentry-cli`.
const _stubOutputs = r'''
import os
import sys
import uuid
import zipfile

kind, map_path, symbols, flavor = sys.argv[1:5]
env = os.environ
MAPS = {
    'good': '["MyHomePage","a","_MyHomePageState","b","PlatformException","eK"]',
    'odd': '["MyHomePage","a","PlatformException"]',
    'object': '{"MyHomePage":"a"}',
    'empty': '[]',
    'space': ' ["MyHomePage","a"]',
    'numbers': '[1,2]',
}
which = env.get('STUB_MAP', 'good')
if map_path and which != 'none':
    with open(map_path, 'w') as f:
        f.write(MAPS[which])


def debug_file(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(f'{uuid.uuid4()}\n')


def leak(z, folder):
    how = env.get('STUB_LEAK')
    if not how or not map_path or not os.path.exists(map_path):
        return
    if how == 'name':
        z.writestr(f'{folder}/obfuscation.map.json', '["Older","x"]')
    else:
        with open(map_path, 'rb') as f:
            z.writestr(f'{folder}/NOTICES.Z', f.read())


if kind == 'android':
    if env.get('STUB_SYMBOLS') != 'none':
        for abi in ('arm', 'arm64', 'x64'):
            debug_file(f'{symbols}/app.android-{abi}.symbols')
    aab = f'build/app/outputs/bundle/{flavor}Release/app-{flavor}-release.aab'
    if os.path.exists(aab):
        with zipfile.ZipFile(aab, 'a') as z:
            z.writestr('BUNDLE-METADATA/com.android.tools.build.obfuscation/'
                       'proguard.map', '# R8 mapping\n')
            # What the stub `aapt2` reads: which app this is, and its rules.
            z.writestr('base/resources.pb', {
                'consumer': 'com.myweli.app', 'pro': 'com.myweli.pro'}[flavor])
            z.writestr('base/res/xml/data_extraction_rules.xml', 'rules')
            leak(z, 'base/assets/flutter_assets')
else:
    debug_file(f'{symbols}/app.ios-arm64.symbols')
    if not env.get('STUB_NO_ARCHIVE') and not env.get('STUB_NO_DSYM'):
        debug_file('build/ios/archive/Runner.xcarchive/dSYMs/App.framework.dSYM/'
                   'Contents/Resources/DWARF/App')
    with zipfile.ZipFile('build/ios/ipa/MyWeli.ipa', 'w') as z:
        z.writestr('Payload/Runner.app/Info.plist', 'plist')
        leak(z, 'Payload/Runner.app/Frameworks/App.framework/flutter_assets')
''';
