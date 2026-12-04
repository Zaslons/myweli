import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What App Review sees in the Pro binary, pinned where a grep can see it.
///
/// ## Why this file exists
///
/// The 2026-09-24 App Store audit of the Pro app (docs/design/app-store-forms.md
/// §1) found three things the signed IPA of 2026-08-29 got wrong, none of which
/// any test could have caught, because CI never builds iOS:
///
/// 1. **One Info.plist, literal purpose strings, two apps.** The Pro app asked
///    for location « pour afficher les salons autour de vous sur la carte » —
///    a consumer feature Pro does not have. Pro uses location to place the
///    salon's own pin. A purpose string that does not describe the use is the
///    textbook 5.1.1 rejection.
/// 2. **Pro declared iPad** (`TARGETED_DEVICE_FAMILY = "1,2"` inherited from
///    the Flutter template), which makes 13-inch iPad screenshots mandatory and
///    reviews an untested layout on iPad. A device family, once shipped, can be
///    added to but never withdrawn — so the first release goes iPhone-only.
/// 3. **file_picker 11.x linked DKImagePickerController and DKPhotoGallery**,
///    both on Apple's required-privacy-manifest list, and neither bundle carried
///    a manifest in the IPA: an ITMS-91061 refusal for a new app. 12.0.0 removed
///    that dependency chain.
///
/// The per-flavour values are written by `ios/tool/setup_flavours.rb`, so the
/// script and the generated project are both pinned: the script is the source,
/// the project is what Xcode builds. The built artifact is checked by hand at
/// release time (`plutil -p` on the IPA's Info.plist) — the only thing that
/// sees a resolved `$(SETTING)`.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final pbxproj = File(
    'ios/Runner.xcodeproj/project.pbxproj',
  ).readAsStringSync();

  /// Comments stripped: two guards in this repo have matched a string that
  /// existed only in a comment, and the script's comments name every setting.
  final script = File('ios/tool/setup_flavours.rb')
      .readAsStringSync()
      .split('\n')
      .map((l) => l.trimLeft().startsWith('#') ? '' : l)
      .join('\n');

  /// Every Runner-target build configuration, keyed by name, for [bundleId].
  /// Test-target configurations carry `<bundle>.RunnerTests` and are excluded
  /// by the exact `;` after the id.
  Map<String, String> runnerConfigs(String bundleId) {
    final out = <String, String>{};
    final block = RegExp(
      r'/\* ([A-Za-z-]+) \*/ = \{\s*isa = XCBuildConfiguration;(.*?)\n\t\t\};',
      dotAll: true,
    );
    for (final m in block.allMatches(pbxproj)) {
      final body = m.group(2)!;
      if (body.contains('PRODUCT_BUNDLE_IDENTIFIER = $bundleId;')) {
        out[m.group(1)!] = body;
      }
    }
    return out;
  }

  String? setting(String body, String key) =>
      RegExp('\\b$key = ("?)(.*?)\\1;').firstMatch(body)?.group(2);

  const purposeKeys = {
    'NSLocationWhenInUseUsageDescription': 'LOCATION_USAGE_DESCRIPTION',
    'NSCameraUsageDescription': 'CAMERA_USAGE_DESCRIPTION',
    'NSPhotoLibraryUsageDescription': 'PHOTO_LIBRARY_USAGE_DESCRIPTION',
    // ITMS-90683 on build 551 (2026-10-09): geolocator_apple references
    // requestAlwaysAuthorization, so Apple requires this key even though the
    // apps only ever request when-in-use.
    'NSLocationAlwaysAndWhenInUseUsageDescription':
        'LOCATION_ALWAYS_USAGE_DESCRIPTION',
  };

  group('purpose strings are per flavour', () {
    for (final e in purposeKeys.entries) {
      test('Info.plist reads ${e.key} from \$(${e.value})', () {
        expect(
          plist,
          contains('<key>${e.key}</key>\n\t<string>\$(${e.value})</string>'),
          reason:
              'a literal here is ONE string for two apps — how Pro came to '
              'ask for location to show "salons around you" on a map it '
              'does not have',
        );
      });
    }

    test('the script assigns them from the flavour table, in the loop', () {
      // The value must be `meta[key]`, which only the per-flavour loop has;
      // a hard-coded assignment would give both apps the same string again.
      expect(
        script,
        contains(
          'PURPOSE_SETTINGS.each { |key, setting| '
          'cfg.build_settings[setting] = meta[key] }',
        ),
      );
    });

    test('every Pro configuration describes the PRO use of location', () {
      final pro = runnerConfigs('com.myweli.pro');
      expect(
        pro.keys,
        unorderedEquals(['Debug-pro', 'Profile-pro', 'Release-pro']),
      );
      for (final MapEntry(key: name, value: body) in pro.entries) {
        final loc = setting(body, 'LOCATION_USAGE_DESCRIPTION');
        expect(loc, isNotNull, reason: '$name has no location string');
        expect(
          loc,
          contains('placer votre salon'),
          reason: '$name must say why PRO asks: the salon pin',
        );
        expect(
          loc,
          isNot(contains('salons autour de vous')),
          reason: '$name carries the consumer wording — the defect itself',
        );
      }
    });

    test('every consumer configuration describes the CLIENT app\'s uses', () {
      // A1 (docs/design/consumer-app-truth.md §2.4): the camera and photos
      // strings named « côté salon, la galerie de votre établissement », a
      // feature the client app does not have, and missed two real uses: the
      // camera for the deposit proof, and the position for « Près de moi »,
      // which finds the commune. The same 5.1.1(ii) shape Pro was fixed for.
      final consumer = runnerConfigs('com.myweli.app');
      expect(consumer.length, 6, reason: '6 consumer configurations');
      for (final MapEntry(key: name, value: body) in consumer.entries) {
        for (final key in const [
          'CAMERA_USAGE_DESCRIPTION',
          'PHOTO_LIBRARY_USAGE_DESCRIPTION',
        ]) {
          final v = setting(body, key);
          expect(v, contains('justificatif d’acompte'), reason: '$name $key');
          expect(v, isNot(contains('galerie')), reason: '$name $key');
          expect(v, isNot(contains('côté salon')), reason: '$name $key');
        }
        for (final key in const [
          'LOCATION_USAGE_DESCRIPTION',
          'LOCATION_ALWAYS_USAGE_DESCRIPTION',
        ]) {
          expect(
            setting(body, key),
            contains('trouver votre commune'),
            reason: '$name $key must name « Près de moi »',
          );
        }
      }
    });

    test('every configuration defines all three, non-empty', () {
      // An empty purpose string is not a rejection, it is a crash the moment
      // the permission is requested — which is why the flavourless Debug /
      // Profile / Release configurations get the consumer values explicitly.
      final all = {
        ...runnerConfigs('com.myweli.pro'),
        ...runnerConfigs('com.myweli.app'),
      };
      expect(all.length, 9, reason: '3 pro + 6 consumer configurations');
      for (final MapEntry(key: name, value: body) in all.entries) {
        for (final key in purposeKeys.values) {
          final v = setting(body, key);
          expect(v, isNotNull, reason: '$name does not set $key');
          expect(v!.trim(), isNotEmpty, reason: '$name sets $key empty');
        }
      }
    });

    test('and the two apps say different things', () {
      final pro = runnerConfigs('com.myweli.pro')['Release-pro']!;
      final consumer = runnerConfigs('com.myweli.app')['Release-consumer']!;
      for (final key in purposeKeys.values) {
        expect(
          setting(pro, key),
          isNot(setting(consumer, key)),
          reason: 'Pro and consumer share $key again',
        );
      }
    });
  });

  test('the "Always" location text says the apps never use it', () {
    // The apps never request Always (NSLocationWhenInUseUsageDescription is
    // present, so geolocator asks for when-in-use only). A purpose string
    // that invented a background use would be its own 5.1.1 problem.
    for (final bundle in const ['com.myweli.pro', 'com.myweli.app']) {
      for (final MapEntry(key: name, value: body) in runnerConfigs(
        bundle,
      ).entries) {
        expect(
          setting(body, 'LOCATION_ALWAYS_USAGE_DESCRIPTION'),
          contains('que pendant que vous utilisez l’app'),
          reason: '$name: the Always text must say it is only while in use',
        );
      }
    }
  });

  // Pro since 2026-09-24; the client app since 2026-12-04 (decision 162,
  // docs/design/consumer-store-packet.md §4.7).
  group('both apps are iPhone-only for their first release', () {
    test('the script writes the device family from the flavour table', () {
      expect(
        script,
        contains(
          "cfg.build_settings['TARGETED_DEVICE_FAMILY'] = meta[:device_family]",
        ),
      );
      for (final flavour in ['consumer', 'pro']) {
        final table = RegExp(
          "'$flavour'\\s*=>\\s*\\{(.*?)\\}",
          dotAll: true,
        ).firstMatch(script)?.group(1);
        expect(table, contains("device_family: '1',"), reason: flavour);
      }
    });

    test('every configuration of both apps is 1 (iPhone)', () {
      // The client app has six: Debug, Profile, Release and their « -consumer »
      // twins. Pro has its three.
      for (final (bundleId, count) in [
        ('com.myweli.app', 6),
        ('com.myweli.pro', 3),
      ]) {
        final configs = runnerConfigs(bundleId);
        expect(configs, hasLength(count), reason: bundleId);
        for (final MapEntry(key: name, value: body) in configs.entries) {
          expect(
            setting(body, 'TARGETED_DEVICE_FAMILY'),
            '1',
            reason:
                '$name ($bundleId) declares iPad: 13-inch iPad screenshots '
                'become mandatory and the choice cannot be withdrawn once '
                'shipped',
          );
        }
      }
    });
  });

  test('the app declares French, the only language it speaks', () {
    // Without it, system UI inside the app (permission-alert buttons, the
    // document picker) falls back to English next to French purpose strings.
    expect(
      plist,
      contains(
        '<key>CFBundleLocalizations</key>\n\t<array>\n\t\t<string>fr</string>',
      ),
    );
  });

  // B0.9 (decision 7, docs/BACKLOG.md). The server sends `notification`
  // pushes only — never `content-available`, never a data-only message
  // (`fcm_v1_push_provider_test.dart` pins it) — and the background handler
  // is empty, so `remote-notification` asked iOS for a power the app never
  // used. A notification still arrives with the app killed: iOS shows it, and
  // the tap reaches `getInitialMessage`.
  test('no background mode the app does not use', () {
    expect(plist, isNot(contains('UIBackgroundModes')));
    expect(plist, isNot(contains('remote-notification')));
  });

  // docs/design/ios-language-and-orientation.md. App Store Connect read builds
  // 569 and 577 as `locales = ["en"]`: the bundle held only Base.lproj, and
  // Base is the project's development language — English by default. The
  // « Languages » line comes from the *.lproj folders, so `CFBundleLocalizations`
  // above was never enough. What Apple reads is only visible on an uploaded
  // build (`buildBundles.locales`); these pin the two causes.
  group('the App Store reads the app as French', () {
    test('French is the development language, and the only known one', () {
      expect(
        RegExp(r'\bdevelopmentRegion = (\w+);').firstMatch(pbxproj)?.group(1),
        'fr',
      );
      final regions = RegExp(r'knownRegions = \((.*?)\);', dotAll: true)
          .firstMatch(pbxproj)!
          .group(1)!
          .split(',')
          .map((r) => r.trim())
          .where((r) => r.isNotEmpty);
      expect(regions, unorderedEquals(['fr', 'Base']));
    });

    test('Info.plist takes its development region from the project', () {
      // A literal here would hide a wrong `developmentRegion`: the built
      // Info.plist would say one thing and Base.lproj mean another.
      expect(
        plist,
        contains(
          '<key>CFBundleDevelopmentRegion</key>\n'
          '\t<string>\$(DEVELOPMENT_LANGUAGE)</string>',
        ),
      );
    });

    test('fr.lproj exists AND the Runner target copies it', () {
      // A folder on disk that no target copies is not in the bundle — the
      // PrivacyInfo.xcprivacy lesson. Followed link by link: file reference
      // → variant group → build file → the Runner target's Resources phase.
      expect(
        File('ios/Runner/fr.lproj/InfoPlist.strings').existsSync(),
        isTrue,
      );

      final ref = RegExp(
        r'(\w{24}) /\* fr \*/ = \{isa = PBXFileReference;[^}]*'
        r'path = fr\.lproj/InfoPlist\.strings;',
      ).firstMatch(pbxproj);
      expect(ref, isNotNull, reason: 'no file reference to fr.lproj');

      final variants = RegExp(
        r'(\w{24}) /\* InfoPlist\.strings \*/ = \{\s*'
        r'isa = PBXVariantGroup;\s*children = \((.*?)\);',
        dotAll: true,
      ).firstMatch(pbxproj);
      expect(variants, isNotNull, reason: 'no InfoPlist.strings variant group');
      expect(variants!.group(2), contains(ref!.group(1)));

      final buildFile = RegExp(
        r'(\w{24}) /\* InfoPlist\.strings in Resources \*/ = '
        '\\{isa = PBXBuildFile; fileRef = ${variants.group(1)} ',
      ).firstMatch(pbxproj);
      expect(buildFile, isNotNull, reason: 'the variant group is not built');

      // The Runner target's phase is the one that holds the storyboards;
      // RunnerTests has a Resources phase too, and it is empty.
      final phases = RegExp(
        r'isa = PBXResourcesBuildPhase;.*?files = \((.*?)\);',
        dotAll: true,
      ).allMatches(pbxproj).map((m) => m.group(1)!);
      final runnerPhase = phases.singleWhere(
        (files) => files.contains('Main.storyboard in Resources'),
      );
      expect(runnerPhase, contains(buildFile!.group(1)));
    });

    test('the strings file defines no key', () {
      // A key here would silently override Info.plist — whose purpose strings
      // are per flavour, which one shared file cannot be.
      final strings = File(
        'ios/Runner/fr.lproj/InfoPlist.strings',
      ).readAsStringSync().replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '');
      expect(strings.trim(), isEmpty);
    });

    test('Runner holds no language folder but Base and fr', () {
      // An en.lproj would put English back on the store page.
      final folders = Directory('ios/Runner')
          .listSync()
          .whereType<Directory>()
          .map((d) => d.uri.pathSegments.lastWhere((s) => s.isNotEmpty))
          .where((name) => name.endsWith('.lproj'));
      expect(folders, unorderedEquals(['Base.lproj', 'fr.lproj']));
    });
  });

  group('iPhone is portrait-only', () {
    // No screen of either app was ever tried in landscape; a reviewer who
    // turns the phone must not be the first. docs/design/
    // ios-language-and-orientation.md §1.
    List<String> orientations(String key) {
      final array = RegExp(
        '<key>${RegExp.escape(key)}</key>\\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist)!.group(1)!;
      return RegExp(
        r'<string>(.*?)</string>',
      ).allMatches(array).map((m) => m.group(1)!).toList();
    }

    test('the iPhone list is portrait and nothing else', () {
      expect(orientations('UISupportedInterfaceOrientations'), [
        'UIInterfaceOrientationPortrait',
      ]);
    });

    test('the iPad list keeps all four', () {
      // The control: the two keys are read apart. iPad multitasking requires
      // every orientation unless the app declares UIRequiresFullScreen. No app
      // of ours declares iPad today (both are iPhone-only); the list is ready
      // for the day one does, and harmless until then.
      expect(
        orientations('UISupportedInterfaceOrientations~ipad'),
        unorderedEquals([
          'UIInterfaceOrientationPortrait',
          'UIInterfaceOrientationPortraitUpsideDown',
          'UIInterfaceOrientationLandscapeLeft',
          'UIInterfaceOrientationLandscapeRight',
        ]),
      );
    });
  });

  test('the SwiftPM lockfiles no longer pin the DK chain', () {
    // Removing file_picker <12 took DKImagePickerController (and its DKCamera,
    // DKPhotoGallery, SwiftyGif, TOCropViewController) out of the graph, but
    // the committed Package.resolved files still pinned them — and Xcode
    // crashed resolving that (« INTERNAL ERROR: Uncaught exception » in
    // IDESwiftPackageCore, CI run of 2026-09-24). Both copies are checked:
    // Xcode reads the workspace one, `flutter build` the project one.
    for (final path in const [
      'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
      'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
    ]) {
      final resolved = File(path).readAsStringSync().toLowerCase();
      for (final dk in const [
        'dkimagepickercontroller',
        'dkphotogallery',
        'dkcamera',
        'swiftygif',
        'tocropviewcontroller',
      ]) {
        expect(resolved, isNot(contains('"$dk"')), reason: '$path pins $dk');
      }
      // SDWebImage stays: flutter_image_compress_common declares it.
      expect(resolved, contains('"sdwebimage"'), reason: path);
    }
  });

  test('no pod target stays below iOS 15 (Xcode 27 refuses to build it)', () {
    // Up to Flutter 3.44.9 the generated Flutter.podspec said 13.0 and
    // podhelper skipped the Flutter target itself, so on Xcode 27 every iOS
    // build failed with « The iOS deployment target 'IPHONEOS_DEPLOYMENT_TARGET'
    // is set to 13.0 » — an error there, a warning on the Xcode 26 CI runs.
    // Flutter 3.47 fixes that inside podhelper; the Podfile's hook stays as the
    // guard for any pod below 15, and CI still cannot see the failure, which
    // is why the Podfile is pinned here.
    final podfile = File('ios/Podfile')
        .readAsStringSync()
        .split('\n')
        .map((l) => l.trimLeft().startsWith('#') ? '' : l)
        .join('\n');
    expect(podfile, contains("platform :ios, '15.0'"));
    final postInstall = RegExp(
      r'post_install do \|installer\|(.*)\nend',
      dotAll: true,
    ).firstMatch(podfile)?.group(1);
    expect(postInstall, isNotNull, reason: 'the post_install hook is gone');
    expect(
      postInstall,
      contains("Gem::Version.new(ios) < Gem::Version.new('15.0')"),
    );
    expect(
      postInstall,
      contains("config.build_settings.delete('IPHONEOS_DEPLOYMENT_TARGET')"),
      reason: 'a pod target below 15.0 must inherit the project 15.0',
    );
  });

  test('file_picker is past the DK chain (>= 12)', () {
    final lock = File('pubspec.lock').readAsStringSync();
    final m = RegExp(
      r'\n  file_picker:\n(?:    .*\n)*?    version: "(\d+)\.',
    ).firstMatch(lock);
    expect(m, isNotNull, reason: 'file_picker is no longer locked');
    expect(
      int.parse(m!.group(1)!),
      greaterThanOrEqualTo(12),
      reason:
          'file_picker <12 links DKImagePickerController + DKPhotoGallery on '
          'iOS; both need a privacy manifest the IPA did not carry (ITMS-91061)',
    );
  });
}
