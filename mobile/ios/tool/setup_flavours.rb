#!/usr/bin/env ruby
# frozen_string_literal: true

# Give the iOS project the same two-flavour split Android already has.
#
#   consumer → com.myweli.app  "MyWeli"      (lib/main.dart)
#   pro      → com.myweli.pro  "MyWeli Pro"  (lib/main_pro.dart)
#
# Scripted rather than hand-edited: project.pbxproj is a UUID-keyed object
# graph, and an edit that looks right in a diff can yield a project Xcode opens
# happily but xcodebuild rejects. This uses the `xcodeproj` gem — the same
# library CocoaPods uses — so the result is structurally valid by construction.
#
# IDEMPOTENT: re-running is a no-op — every object is updated in place, found
# by its name, never deleted and recreated. That matters because CocoaPods
# rewrites parts of the project on every `pod install`, and because Flutter's
# own migrations add to what this script made (the schemes' « Run Prepare
# Flutter Framework Script » pre-action, `customLLDBInitFile`). Until B9.3 the
# header promised this and the script did not keep it: the Firebase phase got
# a new UUID on every run and both schemes were rewritten from scratch,
# dropping what Flutter had added (docs/design/hygiene-batch9.md §2.2). Held by
# `test/infra/setup_flavours_test.dart`, which runs it on a copy.
#
#   cd mobile/ios && ruby tool/setup_flavours.rb && pod install
#
# Design: docs/design/mobile-ios-flavours.md

# **This script writes non-ASCII and then cannot read it back.** The generated
# script phase below contains an em-dash, and `xcodeproj` regex-matches the
# project file on read — so on a machine whose locale is not UTF-8 (Ruby then
# defaults to US-ASCII) the second run dies with
# `invalid byte sequence in US-ASCII` inside the gem, pointing at a file this
# script itself produced. Measured 2026-08-22; `LANG=en_US.UTF-8` was the
# workaround, and this is the fix.
Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

require 'xcodeproj'
require 'fileutils'

# `google_client_id` is the flavour's **iOS OAuth client**, and it has to be
# here rather than in Info.plist because ONE Info.plist serves both apps.
#
# Until 2026-08-22 `com.myweli.pro` had no iOS client at all — verified against
# the Firebase API, not the checked-in plist — and Info.plist hardcoded the
# consumer's in two places. So the Pro app presented a Google button that
# authenticated as the consumer's client under the Pro bundle id, which Google
# rejects. Nothing failed loudly: `google_sign_in_ios` reads `CLIENT_ID` from
# the bundled `GoogleService-Info.plist` FIRST and only falls back to
# `GIDClientID`, so the fallback was simply wrong rather than absent.
#
# The reversed form is the OAuth redirect scheme, and it has NO such fallback —
# `CFBundleURLSchemes` must be in Info.plist, so it genuinely has to vary.
#
# **Purpose strings are per flavour too** (2026-09-24). One Info.plist served
# both apps with literal strings, so the Pro app asked for location « pour
# afficher les salons autour de vous sur la carte » — a consumer feature Pro
# does not have. Pro asks for location to place the salon's own pin and to find
# its commune. A purpose string that does not describe the use is a textbook
# App Review 5.1.1 rejection, and the Pro submission is the first one.
#
# **The consumer strings, 2026-11-23 (A1):** they named « côté salon, la galerie
# de votre établissement », which the client app does not have, and missed two
# real uses: the camera for the deposit proof (the deposit sheet offers it) and
# the position for « Près de moi », which finds the commune. Design:
# docs/design/consumer-app-truth.md §2.4.
#
# **`device_family`**: both apps are iPhone-only ('1') for their first release —
# an iPad declaration makes 13-inch iPad screenshots mandatory and puts an
# untested layout in front of App Review, and a device family, once shipped,
# cannot be withdrawn, only added. Written explicitly rather than inherited.
# Pro: docs/design/app-store-forms.md §1. The client app, '1,2' until 2026-12-04:
# decision 162, docs/design/consumer-store-packet.md §4.7.
FLAVOURS = {
  'consumer' => {
    bundle_id: 'com.myweli.app',
    display_name: 'MyWeli',
    google_client_id: '731308991240-ah75c2bvv4ojfipa7crlj38n7rdg60fv.apps.googleusercontent.com',
    app_icon: 'AppIcon',
    device_family: '1',
    location_usage: 'MyWeli utilise votre position pour afficher les salons autour de vous sur la carte et trouver votre commune.',
    camera_usage: 'MyWeli utilise l’appareil photo pour vos photos d’avis, votre photo de profil et la photo de votre justificatif d’acompte.',
    photos_usage: 'MyWeli accède à vos photos pour vos photos d’avis, votre photo de profil et votre justificatif d’acompte.',
    location_always_usage: 'MyWeli n’utilise votre position que pendant que vous utilisez l’app, pour afficher les salons autour de vous sur la carte et trouver votre commune.',
  },
  'pro'      => {
    bundle_id: 'com.myweli.pro',
    display_name: 'MyWeli Pro',
    google_client_id: '731308991240-o68qiuivc9ts8ablihabvts5bdel4j65.apps.googleusercontent.com',
    app_icon: 'AppIcon-pro',
    device_family: '1',
    location_usage: 'MyWeli Pro utilise votre position pour placer votre salon sur la carte et trouver votre commune.',
    camera_usage: 'MyWeli Pro utilise l’appareil photo pour la galerie de votre salon, vos photos avant/après, le logo du salon et les photos de votre équipe.',
    photos_usage: 'MyWeli Pro accède à vos photos pour la galerie de votre salon, vos photos avant/après, le logo du salon et les photos de votre équipe.',
    location_always_usage: 'MyWeli Pro n’utilise votre position que pendant que vous utilisez l’app, pour placer votre salon sur la carte et trouver votre commune.',
  },
}.freeze

# The Info.plist keys each purpose string lands in, via $(BUILD_SETTING).
#
# **`location_always_usage`** (2026-10-09): Apple's delivery scan for build
# 551 returned ITMS-90683 — NSLocationAlwaysAndWhenInUseUsageDescription
# missing. geolocator_apple compiles `requestAlwaysAuthorization` into the
# binary unless BYPASS_PERMISSION_LOCATION_ALWAYS is defined, and Apple flags
# the reference, not the call. The apps never ask for "Always": with
# NSLocationWhenInUseUsageDescription present, geolocator requests
# when-in-use only (PermissionHandler.m), so this string is never shown — and
# it therefore says exactly that, rather than inventing a background use.
PURPOSE_SETTINGS = {
  location_usage: 'LOCATION_USAGE_DESCRIPTION',
  camera_usage: 'CAMERA_USAGE_DESCRIPTION',
  photos_usage: 'PHOTO_LIBRARY_USAGE_DESCRIPTION',
  location_always_usage: 'LOCATION_ALWAYS_USAGE_DESCRIPTION',
}.freeze

# The redirect scheme is the client id reversed, always — derived rather than
# written twice, so the pair cannot drift.
def reversed_client_id(client_id)
  'com.googleusercontent.apps.' + client_id.sub('.apps.googleusercontent.com', '')
end

# Flutter's contract: <Action>-<flavour>. Run/Test/Analyze take Debug, the
# profile action takes Profile, archive takes Release.
BASES = %w[Debug Profile Release].freeze

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)

runner = project.targets.find { |t| t.name == 'Runner' } or abort 'no Runner target'
tests  = project.targets.find { |t| t.name == 'RunnerTests' }

# `owner` is the project or a target — both hold build_configurations, but only
# a target answers `.project`, so it is passed in rather than derived.
def clone_config(project, owner, base_name, new_name)
  return owner.build_configurations.find { |c| c.name == new_name } if
    owner.build_configurations.any? { |c| c.name == new_name }

  base = owner.build_configurations.find { |c| c.name == base_name }
  raise "missing base configuration #{base_name}" if base.nil?

  cfg = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
  cfg.name = new_name
  # Deep-copy so later edits to one flavour cannot reach through into another.
  cfg.build_settings = Marshal.load(Marshal.dump(base.build_settings))
  # Carry the xcconfig chain (Flutter's Generated.xcconfig + the Pods xcconfig).
  # Authoring settings from scratch instead would silently drop whatever Flutter
  # adds in a future release.
  cfg.base_configuration_reference = base.base_configuration_reference
  owner.build_configurations << cfg
  cfg
end

FLAVOURS.each do |flavour, meta|
  BASES.each do |base|
    name = "#{base}-#{flavour}"

    # Project level first: target configurations resolve against it.
    clone_config(project, project, base, name)

    cfg = clone_config(project, runner, base, name)
    cfg.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = meta[:bundle_id]
    # Info.plist reads $(APP_DISPLAY_NAME) — the analogue of Android's
    # resValue("string", "app_name", …).
    cfg.build_settings['APP_DISPLAY_NAME'] = meta[:display_name]
    # Info.plist reads $(GOOGLE_CLIENT_ID) and $(GOOGLE_REVERSED_CLIENT_ID).
    cfg.build_settings['GOOGLE_CLIENT_ID'] = meta[:google_client_id]
    cfg.build_settings['GOOGLE_REVERSED_CLIENT_ID'] =
      reversed_client_id(meta[:google_client_id])
    # **The Pro app shipped the CONSUMER icon until 2026-08-23.** There is one
    # `AppIcon` in the Flutter template and all nine configurations inherited it
    # through the Marshal deep-copy above — the same mechanism the deleted
    # display-name setting below rode in on. Two store listings wearing one icon
    # is also how an App Store 4.3 (duplicate apps) conversation starts. The art
    # was in the designer bundle the whole time; only the wiring was missing.
    cfg.build_settings['ASSETCATALOG_COMPILER_APPICON_NAME'] = meta[:app_icon]
    # Inert, misspelled, and it rides along in the Marshal deep-copy above:
    # the BUILT Runner.app/Info.plist reads `CFBundleDisplayName = MyWeli`, so
    # $(APP_DISPLAY_NAME) wins and this never applied. Removed so nobody has to
    # work that out again.
    cfg.build_settings.delete('INFOPLIST_KEY_CFBundleDisplayName')
    # Info.plist reads $(LOCATION_USAGE_DESCRIPTION) and its two siblings.
    PURPOSE_SETTINGS.each { |key, setting| cfg.build_settings[setting] = meta[key] }
    # At TARGET level, so it overrides the project-level '1,2' the Flutter
    # template carries — setting it only on the project configuration would
    # lose to nothing and win nothing.
    cfg.build_settings['TARGETED_DEVICE_FAMILY'] = meta[:device_family]

    next if tests.nil?

    # The test target needs matching configurations or each scheme's Test
    # action fails to resolve one. Its bundle id stays derived from the host.
    tcfg = clone_config(project, tests, base, name)
    tcfg.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = "#{meta[:bundle_id]}.RunnerTests"
    tcfg.build_settings['TEST_HOST'] =
      '$(BUILT_PRODUCTS_DIR)/Runner.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Runner'
  end
end

# The pre-existing configurations describe the flavourless build. Leave the
# bundle id alone there EXCEPT to retire the personal-namespace identifier,
# which was never published.
%w[Debug Profile Release].each do |base|
  cfg = runner.build_configurations.find { |c| c.name == base }
  next if cfg.nil?

  cfg.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.myweli.app'
  cfg.build_settings['APP_DISPLAY_NAME'] = 'MyWeli'
  # These describe the consumer build, so they take the consumer client. Left
  # unset, $(GOOGLE_CLIENT_ID) expands to EMPTY here — Google sign-in would
  # fail with no configuration at all, which is a worse failure than the one
  # this change fixes.
  cfg.build_settings['GOOGLE_CLIENT_ID'] = FLAVOURS['consumer'][:google_client_id]
  cfg.build_settings['GOOGLE_REVERSED_CLIENT_ID'] =
    reversed_client_id(FLAVOURS['consumer'][:google_client_id])
  # Same reasoning for the icon: these configurations build the consumer app, so
  # they take the consumer icon. Written explicitly rather than inherited, so the
  # value sits where the others do.
  cfg.build_settings['ASSETCATALOG_COMPILER_APPICON_NAME'] =
    FLAVOURS['consumer'][:app_icon]
  cfg.build_settings.delete('INFOPLIST_KEY_CFBundleDisplayName')
  # Unset, $(LOCATION_USAGE_DESCRIPTION) would expand to EMPTY in these
  # consumer builds — and an empty purpose string is a crash the moment the
  # permission is requested, not a rejection. Consumer values, explicitly.
  PURPOSE_SETTINGS.each do |key, setting|
    cfg.build_settings[setting] = FLAVOURS['consumer'][key]
  end
  cfg.build_settings['TARGETED_DEVICE_FAMILY'] = FLAVOURS['consumer'][:device_family]
end

# --- per-flavour xcconfig ---------------------------------------------------
# CocoaPods generates one xcconfig per build configuration
# (Pods-Runner.debug-consumer.xcconfig, …) but only wires it up when the
# configuration has no custom base config. Ours DO have one — Flutter's — so
# CocoaPods bows out with "did not set the base configuration", and without
# these files the pods are simply absent from every flavour build.
#
# So each flavour gets the same two-line file Flutter itself uses, pointing at
# its own Pods xcconfig. `#include?` (optional) matches Flutter's own style:
# the project must still open before the first `pod install`.
flutter_group = project.main_group.find_subpath('Flutter', true)

FLAVOURS.each_key do |flavour|
  BASES.each do |base|
    name = "#{base}-#{flavour}"
    path = File.expand_path("../Flutter/#{name}.xcconfig", __dir__)

    File.write(path, <<~XCCONFIG)
      // Generated by tool/setup_flavours.rb — see docs/design/mobile-ios-flavours.md
      #include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.#{base.downcase}-#{flavour}.xcconfig"
      #include "Generated.xcconfig"
    XCCONFIG

    # The `Flutter` group is VIRTUAL — it has no path of its own — so a
    # <group>-relative reference resolves against the project root (ios/), not
    # ios/Flutter/. The path must carry the folder, exactly as the stock
    # Flutter/Debug.xcconfig reference does. Getting this wrong yields
    # "Unable to open base configuration reference file" at build time, with
    # the project still opening fine in Xcode.
    rel = "Flutter/#{name}.xcconfig"
    # Drop any earlier reference that lacked the prefix, so a re-run repairs
    # rather than accumulates.
    flutter_group.files.select { |f| f.path == "#{name}.xcconfig" }.each(&:remove_from_project)

    ref = flutter_group.files.find { |f| f.path == rel } || flutter_group.new_file(rel)
    ref.path = rel
    ref.source_tree = '<group>'

    [project, runner].compact.each do |owner|
      cfg = owner.build_configurations.find { |c| c.name == name }
      cfg.base_configuration_reference = ref unless cfg.nil?
    end

    # RunnerTests needs its OWN file, not Runner's.
    #
    # It used to share the one above, and that file includes
    # Pods-Runner.<config>.xcconfig — a different target's. So `pod install`
    # warned, on all six configurations, that it "did not set the base
    # configuration" for RunnerTests, and the comment at the top of this script
    # claiming the test target resolves its configuration was simply false.
    # Nothing runs the native tests today, so it was latent rather than live —
    # which is exactly how it survived.
    next if tests.nil?

    tname = "#{name}-tests"
    File.write(File.expand_path("../Flutter/#{tname}.xcconfig", __dir__), <<~XCCONFIG)
      // Generated by tool/setup_flavours.rb — see docs/design/mobile-ios-flavours.md
      #include? "Pods/Target Support Files/Pods-RunnerTests/Pods-RunnerTests.#{base.downcase}-#{flavour}.xcconfig"
      #include "Generated.xcconfig"
    XCCONFIG

    trel = "Flutter/#{tname}.xcconfig"
    tref = flutter_group.files.find { |f| f.path == trel } || flutter_group.new_file(trel)
    tref.path = trel
    tref.source_tree = '<group>'

    tcfg = tests.build_configurations.find { |c| c.name == name }
    tcfg.base_configuration_reference = tref unless tcfg.nil?
  end
end

# --- deployment target -------------------------------------------------------
# The Podfile has said `platform :ios, '15.0'` all along while every one of the
# project's NINE build configurations said **13.0**. CocoaPods hid the split: it
# applies the Podfile platform to the POD targets and leaves the app target
# alone, so the mismatch never had to be resolved and the app built anyway.
#
# Flutter 3.44 adds Swift Package Manager integration, and SPM checks the APP
# target directly:
#
#   The package product 'firebase-core' requires minimum platform version 15.0
#   for the iOS platform, but this target supports 13.0
#
# So the Podfile was aspirational and the project was the truth. Set it here,
# where the rest of the project's configuration is already owned, so it applies
# to the flavour configurations too — those are CLONES of the base ones, and a
# value fixed only by hand in Xcode would be silently re-inherited on the next
# clone.
#
# 15.0 rather than a rounder number because it is what firebase-core and
# firebase-messaging actually demand, and it is what the Podfile already claimed.
DEPLOYMENT_TARGET = '15.0'

[runner, tests].compact.each do |target|
  target.build_configurations.each do |cfg|
    cfg.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = DEPLOYMENT_TARGET
  end
end
project.build_configurations.each do |cfg|
  cfg.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = DEPLOYMENT_TARGET
end

# --- privacy manifest --------------------------------------------------------
# `PrivacyInfo.xcprivacy` only counts if it is COPIED INTO THE BUNDLE. A file
# sitting in Runner/ that no target compiles is invisible to App Store review,
# and the failure mode is a rejection email rather than a build error — so it is
# wired here, next to the entitlements, instead of by hand in Xcode.
privacy_path = 'Runner/PrivacyInfo.xcprivacy'
privacy_ref = runner_group = project.main_group.find_subpath('Runner', true)
privacy_ref = runner_group.files.find { |f| f.path == 'PrivacyInfo.xcprivacy' } ||
              runner_group.new_file(privacy_path)
# `new_file` on a group WITH a path stores it group-relative; normalise either way.
privacy_ref.path = 'PrivacyInfo.xcprivacy'
privacy_ref.source_tree = '<group>'

resources = runner.resources_build_phase
unless resources.files_references.include?(privacy_ref)
  resources.add_file_reference(privacy_ref)
end

# --- language -----------------------------------------------------------------
# The App Store takes an app's « Languages » line from the *.lproj folders in
# its bundle. This one held only Base.lproj, and Base IS the project's
# development language — English, from the Flutter template. So App Store
# Connect read builds 569 and 577 as `locales = ["en"]` for apps that speak only
# French; `CFBundleLocalizations = [fr]` in Info.plist changes the system UI
# inside the app and nothing on the store page.
#
# Two changes, because either alone is a guess about what Apple reads:
#   1. French becomes the development language — Base.lproj then IS French
#      (and Info.plist's `$(DEVELOPMENT_LANGUAGE)` resolves to `fr`).
#   2. A real fr.lproj is copied into the bundle. It holds an InfoPlist.strings
#      that defines no key: a key there would override Info.plist, whose
#      purpose strings are per flavour (above) — one shared file cannot be.
# With only (1), the result rests on the store filing `Base` under the
# development language; with only (2), Base would still be English and the page
# would list two languages.
#
# The only oracle is `buildBundles.locales` on an uploaded build.
# Design: docs/design/ios-language-and-orientation.md
project.root_object.development_region = 'fr'
project.root_object.known_regions = %w[fr Base]

lang_group = project.main_group.find_subpath('Runner', true)
lang_strings = lang_group.children.find do |c|
  c.isa == 'PBXVariantGroup' && c.name == 'InfoPlist.strings'
end || lang_group.new_variant_group('InfoPlist.strings')
lang_fr = lang_strings.files.find { |f| f.path == 'fr.lproj/InfoPlist.strings' } ||
          lang_strings.new_file('fr.lproj/InfoPlist.strings')
# The shape Xcode itself writes for a localised file: named by its language,
# with a group-relative path.
lang_fr.name = 'fr'
lang_fr.path = 'fr.lproj/InfoPlist.strings'
lang_fr.source_tree = '<group>'

lang_resources = runner.resources_build_phase
unless lang_resources.files_references.include?(lang_strings)
  lang_resources.add_file_reference(lang_strings)
end

# --- APNs entitlements per configuration -------------------------------------
# Runner.entitlements existed for months with ZERO CODE_SIGN_ENTITLEMENTS
# references, so the built app carried no `aps-environment` and iOS never issued
# an APNs token. Every bit of Apple/Firebase setup would have looked correct and
# push would still have been dead.
#
# Debug/Profile -> development (sandbox APNs), Release -> production. That split
# is not cosmetic: a build signed `development` gets a SANDBOX token, and a
# production FCM send to it is silently dropped.
ENTITLEMENTS = {
  'Debug'   => 'Runner/Runner.entitlements',
  'Profile' => 'Runner/Runner.entitlements',
  'Release' => 'Runner/RunnerRelease.entitlements',
}.freeze

runner.build_configurations.each do |cfg|
  base = cfg.name.split('-').first
  path = ENTITLEMENTS[base]
  next if path.nil?

  cfg.build_settings['CODE_SIGN_ENTITLEMENTS'] = path
end

# --- Firebase config per flavour ---------------------------------------------
# `Firebase.initializeApp()` takes no options on iOS (firebase_bootstrap.dart:31),
# so it reads GoogleService-Info.plist FROM THE APP BUNDLE. Nothing puts it
# there by default, and the two flavours need different files — consumer and pro
# are separate Firebase apps with different bundle ids and API keys.
#
# A run-script phase copies the right one, keyed off $CONFIGURATION
# ("Debug-consumer" -> "consumer"). The flavourless configurations yield
# "Debug"/"Release", which match no directory, so the `-f` guard skips them —
# the same "only when the config is actually present" posture as the Android
# Gradle wiring, which keeps a fresh clone building before Firebase exists.
PHASE_NAME = 'Copy Firebase config (per flavour)'
PHASE_SCRIPT = <<~SH
  # Generated by tool/setup_flavours.rb — docs/design/mobile-ios-flavours.md
  FLAVOUR="${CONFIGURATION##*-}"
  SRC="${SRCROOT}/config/${FLAVOUR}/GoogleService-Info.plist"
  if [ -f "$SRC" ]; then
    cp "$SRC" "${BUILT_PRODUCTS_DIR}/${PRODUCT_NAME}.app/GoogleService-Info.plist"
    echo "note: Firebase config for flavour '${FLAVOUR}'"
  else
    echo "note: no Firebase config for '${FLAVOUR}' — skipping (push will be inert)"
  fi
SH
# Found by its name and updated IN PLACE, so it keeps its UUID and its place.
# Older runs could leave several (one per run, before B9.3): the first stays,
# the rest go. A new one is appended — it must run AFTER the app bundle exists.
phases = runner.build_phases.select do |ph|
  ph.respond_to?(:name) && ph.name == PHASE_NAME
end
phase = phases.shift
phases.each(&:remove_from_project)
if phase.nil?
  phase = project.new(Xcodeproj::Project::Object::PBXShellScriptBuildPhase)
  phase.name = PHASE_NAME
  runner.build_phases << phase
end
phase.shell_path = '/bin/sh'
phase.shell_script = PHASE_SCRIPT

project.save

# --- schemes ----------------------------------------------------------------
# Shared, so they are committed and every machine sees the same mapping.
schemes_dir = File.join(project_path, 'xcshareddata', 'xcschemes')
FileUtils.mkdir_p(schemes_dir)

# An existing scheme is loaded and only its configurations are set — what
# Flutter's migrations added to it (a pre-action, `customLLDBInitFile`) stays —
# and it is written only when a configuration was actually wrong. A missing
# one is created.
FLAVOURS.each_key do |flavour|
  path = File.join(schemes_dir, "#{flavour}.xcscheme")
  existing = File.exist?(path)
  scheme = existing ? Xcodeproj::XCScheme.new(path) : Xcodeproj::XCScheme.new
  unless existing
    scheme.add_build_target(runner)
    scheme.set_launch_target(runner)
    scheme.add_test_target(tests) unless tests.nil?
    scheme.build_action.parallelize_buildables = true
  end

  wanted = {
    scheme.launch_action  => "Debug-#{flavour}",
    scheme.test_action    => "Debug-#{flavour}",
    scheme.analyze_action => "Debug-#{flavour}",
    scheme.profile_action => "Profile-#{flavour}",
    scheme.archive_action => "Release-#{flavour}",
  }
  wrong = wanted.reject { |action, cfg| action.build_configuration == cfg }
  next if existing && wrong.empty?

  wrong.each { |action, cfg| action.build_configuration = cfg }
  scheme.save_as(project_path, flavour, true) # true = shared
end

puts "✓ configurations: #{runner.build_configurations.map(&:name).sort.join(', ')}"
puts "✓ schemes: #{FLAVOURS.keys.join(', ')} (+ Runner)"
puts
puts 'NEXT: run `pod install` in mobile/ios.'
puts 'CocoaPods writes one xcconfig per build configuration; without it the new'
puts 'ones fail with "Unable to open base configuration reference file".'
