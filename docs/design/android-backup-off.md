# Android stops copying the apps' data — design spec

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-27** (« Approve as recommended », §11). **Built the same day**, on the branch `fix/android-backup-off`; ships with the next Android build of each app |
| **Owner** | the project owner: each store build, each upload |
| **Last updated** | 2026-12-27 |
| **Apps** | « MyWeli », `com.myweli.app` · « MyWeli Pro », `com.myweli.pro`. Android only |
| **PRD ref / phase** | Store release of the V1 apps · V1 |
| **BACKLOG item** | B0.30, found by B0.10's device pass ([#1043](https://github.com/Zaslons/myweli/pull/1043)) · decisions 485–488 |
| **ROADMAP entry** | written with the build (§9) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails |

**[O]** observed on 2026-12-27, and the sentence says where. **[I]** inferred from what was read; nobody has
seen it happen. **[U]** not verifiable from here; the sentence says who can.

## 0. In one page

Android keeps a copy of each app's data on the person's Google account, and puts it back at the next
install. It can also copy an app from an old phone to a new one. Neither of our apps says no, so both are
copied.

For us the copy does harm and no good:

- the saved session comes back **without its key**, which never leaves the phone. It cannot be opened, so
  the person signs in again anyway;
- the apps' small memories come back too: « we already asked about notifications ». **A salon that
  installs MyWeli Pro again on Android 13 or later is then never asked, and is told that its
  notifications are blocked** [I, §2.2]. It could miss the notice of a new booking.

**The plan:** both apps say no, to the copy on Google and to the copy from phone to phone. Everything that
matters is on our server. A check reads the finished app, on every pull request and at every store build.

**The cost:** one line in the shared manifest, one small rules file, one check and its tests. It ships with
the next Android build of each app. No server change, no screen change, no iPhone change.

## 1. Goal and scope

**Goal.** A new install of either app starts empty, on every phone where Android lets us decide it.

**In scope:** the shared `mobile/android/app/src/main/AndroidManifest.xml`; one file in `res/xml/`; the
check on the built app; its place in CI and in `tool/release_build.sh`.

**Out of scope:** the iPhone (another system, another key store); cutting or uploading a build; moving a
session to a new phone (Google's Block Store does that; nobody asked for it).

## 2. The problem, proven

### 2.1 What Android does

- Neither app says anything. **[O]** Read in the two bundles made for the stores, client 1012 and Pro 960:
  no `allowBackup`, no `dataExtractionRules`, no `fullBackupContent`. Both target Android 16.
- Silence means yes. **[O]** « The default value is true » ([Auto Backup](https://developer.android.com/identity/data/autobackup),
  page of 2026-12-15).
- The copy comes back before the app is first opened. **[O]** Tried on an Android 16 emulator with a
  release build of `main` (`cb6187b8`), for the copy on Google and the copy from phone to phone, through
  Android's own test transport. Files placed by hand in the app's folders all came back in both cases; the
  same files in the cache and « no backup » folders did not.

### 2.2 What comes back

| File on the phone | What it holds | What it does after a restore |
|---|---|---|
| `FlutterSecureStorage.xml`, `FlutterSecureKeyStorage.xml` | the session, encrypted, and its key, itself locked by a key of the phone's Android Keystore | The Keystore's key is not in the copy. The library cannot open the session: it erases it and starts again (`resetOnError`, on by default in 11.2.0). **[O]** on the owner's Galaxy |
| `io.flutter.plugins.firebase.messaging.permissions.xml` | « this app has asked for notifications » (`notification_permission_requested`) | **[I]** On Android 13+, a new install has no permission, and this note makes the library answer « refused for good » (`resolveNotificationAuthorizationStatus`, firebase_messaging 16.7.1). Both apps then show « blocked » and send the person to the phone's settings, though Android would still show its question |
| `FlutterSharedPreferences.xml` | our own settings, below | below |

Our own settings (`shared_preferences`, all of them outside the mock services):

| Key | App | After a restore |
|---|---|---|
| `myweli_push_asked` | Pro (the client reads its old value once) | **[I]** Pro's dashboard never offers notifications (`maybePromptOnce` returns at once) |
| `myweli_push_offer_count`, `myweli_push_offer_at` | client | **[I]** fewer offers after a booking, or none |
| `location_explained` | written by both, read by the client's map | **[I]** the map does not offer to use the position; « Me localiser » still works |
| `myweli_selected_commune_v1` | client | the chosen commune comes back. **The one useful thing** |
| `myweli_seen_story_ids_v1` | client | stories already seen stay marked as seen |
| `update_nudge_dismissed_<build>` | both | a closed « new version » line stays closed for that build |

The index of the image cache (a database) and Firebase's own files come back as well. The images themselves do
not: they are in the cache folder. **[I]** they are loaded again.

### 2.3 What the library asks for

`flutter_secure_storage` 11.2.0, README, « Disabling Auto Backup »: set `android:allowBackup="false"`,
because a restore causes « Failed to unwrap key ». That is the message seen on the Galaxy. **[O]**

## 3. The change

**One line is not enough.** For an app that targets Android 12 or later, « on devices from some device
manufacturers », `allowBackup="false"` stops the copy on Google but not the copy from phone to phone
(same Google page). **[O]** Android's own source says it more firmly: for a phone-to-phone copy it ignores
the setting for every such app (`BackupEligibilityRules.isAppBackupAllowed`, read in Android 12 and 16).

| The copy | Android 7 to 11 | Android 12 and later |
|---|---|---|
| on Google | `allowBackup="false"` | `allowBackup="false"` |
| from phone to phone | `allowBackup="false"` | **`dataExtractionRules`**, with everything excluded |
| from Android to iPhone (Android 16 QPR2) | does not exist | off with `allowBackup="false"` (Android 16 source) |

So the manifest's `<application>` gets two attributes:

```xml
android:allowBackup="false"
android:dataExtractionRules="@xml/data_extraction_rules"
```

and `res/xml/data_extraction_rules.xml` excludes the **nine** places Android knows, in both of its
sections, `cloud-backup` and `device-transfer`: `root`, `file`, `database`, `sharedpref`, `external`, and
the four `device_…` ones.

- **Nine, because « root » does not cover the others.** Android walks each place on its own
  (`BackupAgent.onFullBackup`, Android 16). **[O]** Tried: with `root` alone, the copy still carries the
  session files, the settings and the databases off the phone. The same app then drops them at the
  restore; another reader of that copy would not.
- **`cloud-backup` too**, though `allowBackup` already covers it: a section left out means « copy
  everything », so the file must not depend on the other line.
- **No `fullBackupContent`.** It is the rules file of Android 11 and earlier. There, `allowBackup="false"`
  stops the copy and the restore, both ways (`AppBackupUtils`, `TarBackupReader`, Android 11). A second
  file would say nothing more.

## 4. What a person loses

**Updating the app loses nothing.** The copy is only read at a new install. A person who is signed in stays
signed in. **[O]** tried in both apps (§8).

**After a new install, or on a new phone:**

| | MyWeli | MyWeli Pro |
|---|---|---|
| Signing in again | already the case today | already the case today |
| Really lost | the chosen commune, and which stories were seen | nothing that matters |
| Won | notifications and position are offered again | notifications are offered again |

Bookings, favourites, reviews, the salon's page, its diary and its photos are on our server. They do not
move.

**It is also better for privacy:** the app's data no longer sits on Google's servers. No published text
of ours speaks of these copies, so no page changes. **[O]** searched in `web/lib`, `web/app` and
`web/components`.

## 5. What happens to what already exists

- **Copies already on Google.** The new build refuses them: Android checks `allowBackup` again before a
  restore, « in case the backup happened […] from the version of the app where these rules were not
  enforced » (Android 16 source, same rule in 11). A copy from an old phone meets the new app's
  exclusions at the restore. **[O]** both tried, in both apps (§8). The old copy itself stays with Google until Google
  removes it, or the person does. **[U]** when.
- **Phones that keep an old build** go on being copied until they update. That does no harm: a new
  install always gets the newest build.
- **Phones already restored with the « already asked » note** stay as they are. The app cannot tell a
  restored note from a true one. Pro's « Notifications » page keeps the way to the settings. MyWeli Pro
  has been public on Google Play since 2026-12-22, so there can be few.

## 6. The check on the built app

`tool/verify_android_backup.py <app.apk | app.aab>`, beside `verify_android_tls.py`. (The draft said a
shell script; reading nested rules is safer in Python, which the other two store checks already use.) It
reads the **merged** manifest and the **packed** rules file with Google's `aapt2`, so it also sees
what a library adds. It accepts only:

1. `allowBackup` present and false; no `fullBackupContent`, no `backupAgent`;
2. `dataExtractionRules` present, and the file it names inside the app;
3. in that file, `cloud-backup` and `device-transfer`, each excluding all nine places whole, with no
   `include`, and no other section.

Refused = exit 1. Nothing to judge (no `aapt2`, another app, an unreadable file) = exit 2, never a pass.

**Where it runs:** in CI on the client's release APK, on every pull request; and in
`tool/release_build.sh` on the bundle of **either** app, before anything says how to send it. A refused
bundle is renamed, as for the other checks there. CI does not build Pro, so without the second place Pro
would be read by hand. `aapt2` reads a store bundle once its parts are put back in an APK's order:
**[O]** done on 1012 and 960: both are refused.

**The release Mac sets no `ANDROID_HOME`** **[O]**, and the sibling checks look nowhere else. So this one
also reads `sdk.dir` in `mobile/android/local.properties`, which Flutter writes at each build. Without it,
the next store build would have been refused for want of a tool.

## 7. Security and performance

Less data leaves the phone; no new surface, no new permission, no secret. No effect on start-up or size beyond a file under 2 KB.

## 8. Testing

**The check's verdicts**, on readings saved from real builds, on every pull request
(`backend/test/infra/android_backup_test.dart`, 54 tests): the good app of each flavour, one fault at a
time, and every way to have nothing to judge. **Its two places:** CI's step, in the same file; the store
script, run for real in `mobile/test/infra/release_build_test.dart` (7 tests more).

**Real release builds, read by the check on 2026-12-27:**

| Build | Verdict |
|---|---|
| The change: APK and store bundle of each app (4 files) | accepted |
| `main` as it was: client APK, Pro APK, and the store bundles 1012 and 960 | refused |
| The change with `allowBackup` alone; the change with `root` alone | refused, each for its own reason |
| The change, with MyWeli Pro's **own** manifest switching the copy back on; the shared one is untouched | refused: « allowBackup is true » |

**On the emulator (Android 16), 2026-12-27.** The same files placed by hand each time; read after the
install and before the first opening.

| The build that is copied → the build that receives | Copy on Google | From phone to phone |
|---|---|---|
| today's client → today's client (the control) | everything comes back | everything comes back |
| today's Pro → today's Pro (the control) | everything comes back | everything comes back |
| the new client → the new client | no copy (« Backup is not allowed ») | the copy is empty, refused; nothing comes back |
| the new Pro → the new Pro | no copy | the copy is empty, refused; nothing comes back |
| today's client → the new client (an old copy) | nothing comes back | nothing comes back |
| today's Pro → the new Pro (an old copy) | nothing comes back | nothing comes back |
| `allowBackup` alone → the same | not tried | **everything comes back**: this is why the rules file exists |
| `root` alone → the same | not tried | a copy is made; nothing comes back |
| `root` alone → today's client, to see what that copy held | not tried | session files, settings and databases |

**An update** of today's build to the new one keeps every file, byte for byte, in both apps.

*A trap for whoever tries this again:* the restore that Android runs at an install follows the rules of the
copy on Google, even for a phone-to-phone copy. The first tries here did that, and `allowBackup` alone
looked enough. The phone-to-phone restore has to be asked for (`bmgr restore <set> <package>`).

**Each guard seen red:** 55 faults put one at a time into the committed files, each caught by the test written for
it, with a control that stays green: 40 in the check (each rule, each of the nine places, each way to have
nothing to judge, both kinds of app file), 8 in CI's step, 7 in the store script. The first run caught 54:
a refusal that did not stop the store script went unnoticed, because the script stopped later on another
error. The test now asks that the refusal be the script's last word. The bad builds of the table above are
seven more, on real apps.

**Not covered:** Android 11 and earlier (no such emulator on this Mac: read in the source only), and a
maker's own copying app, such as Samsung's Smart Switch. **[U]** The owner can check the first build on the
Galaxy: uninstall, install from Google Play, and MyWeli must ask its questions again. The effect on the
notification question (§2.2) stays **[I]**: the files are seen to come back, the question was not watched.

## 9. Rollout

One pull request, with one roadmap entry (🟡). It ships with the next Android build of each app; nothing is
cut or uploaded here. Going back is removing the two attributes.

## 10. Definition of done

- [x] The owner's answers recorded (§11).
- [x] Manifest, rules file, check, tests; every guard seen red (§8).
- [x] A release build of each app read by the check; the emulator's tries written here (§8).
- [ ] Pull request open, checks green, not merged.

## 11. The owner's answers

**2026-12-27: « Approve as recommended ».** All four are the recommended answer. Decisions 485 to 488.

| # | Question | Decided | The other way, not taken |
|---|---|---|---|
| 485 | Switch the copy on Google off, in both apps? | **Yes.** It never saves a sign-in, and it brings back wrong memories | Keep it for the commune and the stories only, and leave out the rest. More rules to keep right, for two small comforts |
| 486 | Also refuse the copy from an old phone to a new one? | **Yes.** It has the same defect | Leave it: a salon that changes phone may never be offered notifications |
| 487 | Do nothing for the old copies and the phones already restored (§5)? | **Yes, nothing.** The new build refuses the old copies by itself | Ask everybody about notifications once more, at the next update |
| 488 | Should the store build script refuse an app where the copy is on? | **Yes.** It is the only automatic check that reads MyWeli Pro | Keep CI's check alone, and read Pro by hand at each build |
