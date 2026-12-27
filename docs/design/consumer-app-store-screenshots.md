# MyWeli (client) — App Store screenshots

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-23**: « Approve as recommended », on the five questions of §0 (decisions 417–421). The answer was given in the session that started this one, and relayed here. It was not a word to merge, to build or to shoot. **The tool's code and its guards were built on 2026-12-23**, on the owner's « Build the code PR » (§14 step 2; §18 says where the build differs from this spec). The spec's own PR (#1007) was merged on 2026-12-23 at 19:58 UTC, on the owner's « Merge both » (`539c3558`), and the code PR (#1010) at 20:49 UTC on the same word (`d07ffeb9`). **The route changed on 2026-12-24:** the owner said « I think we can use the not real salons ». §19 writes up that route (R3: six salons invented for the shoot, on a server on this Mac) and asks seven questions (decisions 423–429); **§19 was approved the same day** (« yes approved »): decisions 423, 424 and 426 to 429 as recommended. On the photos (decision 425) the owner prefers free-to-use pictures from the internet to generated ones and pointed to the earlier sample salons' pictures; §19.5 says what those four files are. On the owner's « search if we have more pictures », this Mac was searched the same day: five free-licence photographs from Unsplash are in Downloads, each with its page (§19.5). The question was asked again on that footing and **answered the same day: « Go ahead »** (decision 425): the five photographs are the pictures of four salons, and were copied into the shoot's folder. For the two covers still missing the owner then offered: « if you want we can also generate more pictures on chat gpt, you just give me the prompts and I generate them »; a short list of free-licence photographs and two prompts were given to them (§19.5). **The owner picked the free photographs the same day** (« Use the free photos », then « Download both »): the two first choices were downloaded with Unsplash's own button, looked at at full size and recorded as the covers of the nail salon and of the massage studio (§19.5). **The tool that fills the local server was built the same day**, on that « Go ahead », and tried on a development server on this Mac (§19.10). §19's own PR (#1014) was merged on 2026-12-24 at 18:06 UTC, on the owner's « Merge 1014 » (`952a7f3a`), and the tool's PR (#1015) at 18:56 UTC, on the owner's « Merge 1015 » (`527e0cec`). **The dry run was done on 2026-12-25**, on the owner's « Start the dry run » (§19.11): the client app was built from `main` and run in the simulator against a server on this Mac, the six frames were captured and composed, and the frame reader was run on them. None of those images is a store image. It found two of the frame reader's rules wrong, a small written card in one cover, and steps the procedure lacked; the rules are corrected and the dry run recorded on the owner's « Open the PR » of the same day; that PR (#1024) was merged that day at 12:26 UTC, on the owner's « Merge 1024 » (`07e61da7`). **The two refusals the dry run recommended were built the same day**, on the owner's « Build them » (§19.12): the frame reader refuses the line of a session the server ended, and the whole address line of a seeded salon that begins like Maison Nala's. A second reading of the two found that frame 05's address was looked for across lines, where two lines of another salon's page could make it: it is now read in one line. That PR (#1026) was merged the same day at 14:35 UTC, on the owner's « Merge 1026 » (`696d7e40`). **The owner answered on 2026-12-25** (§0): « I approve but we will submit the latest build of course ». The three pictures stay as they are, frame 05 keeps the word « WhatsApp », and the build submitted is the latest one. **The shoot was done on 2026-12-26**, on the owner's « Start the shoot » (§19.13): told that the latest version of the app is that day's `main` and asked « Start the shoot from today's main, with the map key read for it? », they said yes. The six frames were captured from `main` `6dfde615` against a server on this Mac, composed in both sizes and read green by the frame reader; frame 06 has the real map. **The owner signed the set off the same day** (§0): shown the overview and the six frames and asked « Do you approve these six frames as the set to upload? », they answered « Approve the set ». That word is not the upload, which waits for its own yes. **The sentence of decision 429 was approved the same day** (« Approve the sentence ») and is written into the review notes of the listing's forms (§19.7); nothing is pasted into App Store Connect. **The build was cut the same day and compared** (§19.14): asked when to upload, the owner answered « After the build », then cut build 1005 from `main` `b46194ae`. No file of the app differs from the commit the frames were shot from, so no frame is shot again. **The twelve frames were uploaded the same day** (§19.15), on the owner's « Upload the frames »: six at each size, in file-name order, on the version in preparation. Each was read back in App Store Connect and agrees with the approved file. Nothing is submitted. **Build 1005 is set aside the same day** (decision 465, [store-version-per-app.md](store-version-per-app.md)): the client app's first release is 0.0.1 and build 1005 says 0.0.2, so the build to submit is the next one, and its commit is compared with the shoot's again (§19.16). **Build 1007 is that build (2026-12-27):** the owner cut it from `main` `f9389e3d`, after the version change was merged (#1036). It says 0.0.1; Apple validated it, took its upload and processed it as valid; its tag `store/ios/consumer/1007` is made. From the shoot's commit to it, nothing the app is built from differs but a comment in the pubspec: no frame is shot again (§19.17). Until 2026-12-25 no screenshot of the app had been taken and the app had not been built or run. Still true: nothing was uploaded but the twelve frames, no console was opened but App Store Connect for that upload and its read-back (§19.15), no file was downloaded but those two photographs, the map key was read once into a build command and never printed, and nobody signed in anywhere but on a local server, with addresses that exist only in its database |
| **Owner** | the project owner: the answers of §0, each production write of the shoot, the review account's code, the sign-off on the overview, every upload |
| **Last updated** | 2026-12-27 |
| **App** | « MyWeli », `com.myweli.app`, iPhone only (decision 162), French only |
| **PRD ref / phase** | Store release of the V1 client app · V1 |
| **BACKLOG item** | B0.10 · [consumer-app-release-audit.md](consumer-app-release-audit.md) §7 row B4 · decisions 417–421 (answered 2026-12-23) · decisions 423–429 (asked and answered 2026-12-24; of 425, the last two covers were picked the same day) · waits on decision 164 (open) |
| **ROADMAP entry** | [2026-12-23-consumer-app-store-screenshots-spec.md](../roadmap/entries/2026-12-23-consumer-app-store-screenshots-spec.md) · the tool of route R3: [2026-12-24-consumer-app-store-screenshots-shoot-tool.md](../roadmap/entries/2026-12-24-consumer-app-store-screenshots-shoot-tool.md) · the dry run: [2026-12-25-consumer-app-store-screenshots-dry-run.md](../roadmap/entries/2026-12-25-consumer-app-store-screenshots-dry-run.md) · the reader's two extra refusals: [2026-12-25-client-screenshots-reader-two-refusals.md](../roadmap/entries/2026-12-25-client-screenshots-reader-two-refusals.md) · the owner's answers of 2026-12-25: [2026-12-25-client-screenshots-owner-answers.md](../roadmap/entries/2026-12-25-client-screenshots-owner-answers.md) · the shoot: [2026-12-26-client-screenshots-shoot.md](../roadmap/entries/2026-12-26-client-screenshots-shoot.md) · the build compared, the frames uploaded: [2026-12-26-client-screenshots-build-and-upload.md](../roadmap/entries/2026-12-26-client-screenshots-build-and-upload.md) · build 1007, the one that carries 0.0.1: [2026-12-27-client-build-1007.md](../roadmap/entries/2026-12-27-client-build-1007.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails |
| **Model** | [pro-app-store-screenshots.md](pro-app-store-screenshots.md) (Pro's set) · [pro-screenshot-shoot-fixes.md](pro-screenshot-shoot-fixes.md) (what that shoot found) |
| **Related** | [app-store-forms-client.md](app-store-forms-client.md) §0 item 3, §2, §6, §8 · [consumer-store-packet.md](consumer-store-packet.md) · [client-review-account.md](client-review-account.md) · [client-book-then-deposit.md](client-book-then-deposit.md) (decision 416) · [SYSTEM.md](SYSTEM.md) §1, §3, §17 |
| **Read at** | `main` `c10966f6`, which is also the tag `store/ios/consumer/978` [O: `git ls-remote --tags origin`]. By `tool/release_build.sh`'s rule a tag of that name records an upload the store accepted [I]; that build 978 is on TestFlight was not seen from here [U] |
| **Governs** | `tool/app_store_screenshots/compose.py` (one parameter, §9) · `tool/app_store_screenshots/screens-client.json` · `tool/app_store_screenshots/check_frames.py` and `swift/ReadText.swift` · `tool/app_store_screenshots/tests/` · `mobile/test/infra/app_store_screenshots_client_test.dart` (§11, §18) · `tool/app_store_screenshots/shoot/` (`salons.json`, `photos.json`, `seed.py`; §19.10) |

**How to read the marks.** Every statement of fact carries one:

- **[O]** observed on 2026-12-23, and the sentence or its section says how: read in the code at
  `c10966f6`, read on Apple's page, read in production's public list, or measured with the tool's fonts;
- **[I]** inferred from what was observed;
- **[U]** unverified: it cannot be known from this repository, or not before the shoot. §12 says who can
  check it, and how.

`m/` = `mobile/lib/`, `be/` = `backend/lib/src/`.

---

## 0. Questions for the owner

### After the shoot of 2026-12-26 (§19.13): the owner's look — signed off the same day; then the upload

The six frames exist, in `build/app-store/client/`, a folder git ignores. The owner was asked to look
at `overview.png` and at each frame, and to say whether this is the set to upload.

**Answered on 2026-12-26.** Shown the overview, the six frames and the three points below, and asked
« Do you approve these six frames as the set to upload? », with « Change frame 06 » as the other
choice, the owner answered **« Approve the set »**. It is read as step 14 of §10.5, the sign-off on
the overview, and as frame 06 kept as shot. It is not read as the yes of step 15: the same message
told them that the upload and decision 429's sentence each wait for their own word. Nothing was
uploaded then.

**The order, asked the same day.** Asked « When should the six frames be uploaded to App Store
Connect? », with « Upload now » as the other choice, the owner answered **« After the build »**. They
cut the build that day and it was compared (§19.14): no frame is shot again.

**The upload, the same day.** Told the result of the comparison and asked « Shall I upload the twelve
frames to App Store Connect now? », with « Not yet » as the other choice, the owner answered
**« Upload the frames »**. Six frames were uploaded at each of the two sizes and read back: twelve of
twelve agree with the approved files (§19.15). Nothing is submitted.

The three things they were given for that look:

1. **Frame 06's map is dim.** When a pin is tapped the app moves the map onto it and darkens the map
   behind the salon's sheet: one pin and the edges of two others are in view, not six [O]. It is what
   the app shows, and the dry run's frame was framed the same way. *Recommended: keep; the caption's
   second line is about the sheet's two buttons.* The other way is the bright map with its six pins and
   no sheet, which changes that line and the reader's rule for the frame. — ✅ **Kept (2026-12-26).**
2. **The frames are from `main` `6dfde615`, not from a tag** (point 7 below): when the build is cut,
   its commit is compared with that one. — ✅ **Compared (2026-12-26):** build 1005 is cut from `main`
   `b46194ae`; no file of the app differs; no frame is shot again (§19.14). **Compared again
   (2026-12-27):** build 1005 is set aside, and build 1007, which carries 0.0.1, is cut from `main`
   `f9389e3d`; nothing the app is built from differs but a comment in the pubspec; no frame is shot
   again (§19.17).
3. **Decision 429's sentence** is still to approve before the upload (point 6 below). — ✅ **Approved
   (2026-12-26):** « Approve the sentence »; written into the forms the same day (§19.7).

### After the dry run of 2026-12-25 (§19.11): four answered that day, the rest open

**Answered on 2026-12-25.** The owner was asked: « Approve the four « keep » recommendations (three
pictures, « WhatsApp »)? ». Their answer: « I approve but we will submit the latest build of course ».
It is read as a yes to points 1 to 4, each kept as recommended, and as the answer to a point put in
the same message, which build is submitted (point 7). It is not read as a word on decision 429's
sentence, which was in that message and not in the question [I]. The photo record
(`tool/app_store_screenshots/shoot/photos.json`) says « kept » for each of the three pictures.

1. **Maison Nala's cover holds a small written card** (§19.11): in Persian, a wish of success, not a
   brand and not a name. It is in frame 02 and, smaller, in frame 01. *Recommended: keep. Or a cropped
   copy of the photograph, or the spare picture.* — ✅ **Kept (2026-12-25).**
2. **Institut Kéwa's cover:** labels on its boxes read at the cover's size, on the salon's own page,
   which is in none of the six frames. The record said the spare would take its place if one reads.
   *Recommended: keep, since nothing of it is in the set.* — ✅ **Kept (2026-12-25):** the record's
   rule is set aside for this picture, on the owner's word.
3. **The nail photograph,** asked on 2026-12-24: at the cover's size, a leaf shape on
   the bottle and no word. *Recommended: keep.* — ✅ **Kept (2026-12-25).**
4. **Frame 05 shows the word « WhatsApp »,** on one of the app's own buttons, beside a plain speech
   bubble and not that company's logo (§19.11). §7 meant to frame it out « when the layout allows »:
   it does not, with « Reporter » and « Annuler le rendez-vous » in view. *Recommended: keep. The
   other way is a frame 05 taken higher on the page, which loses the two buttons its caption is
   about.* — ✅ **Kept (2026-12-25).**

Still open. Each is the owner's word, and none is taken for them.

5. **The dry run's database** is stopped and kept on this Mac. *It is removed on the owner's yes;* the
   shoot does not need it. *2026-12-26:* the shoot made a database of its own, stopped and kept the
   same way (§19.13); it too is removed only on the owner's yes.
6. **From 2026-12-24:** the wording of the review notes' sentence (decision 429, §19.7). ✅ **Approved
   on 2026-12-26: « Approve the sentence »;** it is written into the forms (§19.7). *The map
   key (decision 428) was read on 2026-12-26 and the shoot was done that day, both on the owner's
   « Start the shoot » (§19.13).*
7. **The build.** Answered on 2026-12-25: « we will submit the latest build of course ». The shoot
   runs the commit of the build that is submitted (§10.1 step 3). The only tag of the client app
   today is `store/ios/consumer/978` (`c10966f6`, 2026-12-23) [O: `git tag -l`]. Since that commit
   `main` has changed 15 files under `mobile/lib` that are not the admin console's, the screen of
   frame 05 among them (`appointment_detail_screen.dart`, in PRs #1011 and #1018; the booking store
   under it, in #1013 too) [O: `git diff --name-only`, `git log`]. So the build that will be submitted
   is not cut yet. **Changed on 2026-12-26.** Asked which build, the owner wrote: « 1. the latest
   build, version of the app, ». They were told that the latest version of the app is that day's
   `main`; that the shoot could run from it without waiting for the build; and that the commit shot
   from would be recorded and compared with the build's when it is cut. Asked « Start the shoot from
   today's main, with the map key read for it? », they answered **« Start the shoot »**. The frames
   are from `main` `6dfde615` (§19.13). *Open:* the owner cuts the build; then
   `git diff 6dfde615 store/ios/consumer/<n> -- mobile/` is read, and a frame whose screen changed is
   shot again.
   ✅ **Done on 2026-12-26 (§19.14).** The owner cut build 1005 from `main` `b46194ae`. Its tag does
   not exist yet (it is made once Apple has accepted the upload of the build), so the comparison was
   read against the commit the build number names: `git diff 6dfde615 b46194ae -- mobile/` lists one
   file, a test. No frame is shot again.

### Asked on 2026-12-24: the route changes to invented salons (§19) — all seven answered; the last two covers picked the same day

On 2026-12-24 the owner said: « I think we can use the not real salons ». §19 writes that route up. It
asked for the owner's yes before anything is made, as §4.2 requires, with seven questions.

**Answered the same day.** The owner: « yes approved, but for the pictures , long ago we had fake salons with free for use pictures from the internet, and it was used to see how the app will look ». Taken as:

- **Questions 1, 2, 4, 5, 6 and 7: approved as recommended** (decisions 423, 424, 426, 427, 428, 429).
  No name was struck from the six.
- **Question 3, the photos: not as recommended.** The owner prefers free-to-use pictures from the
  internet to generated ones, and points to the pictures of the earlier sample salons. Those were looked
  at the same day (§19.5): they cannot be the set's pictures. The owner then said: « the one that is a
  screenshot, is a screenshot you took before from our own app , and search if we have more pictures ».
  The search found five free-licence photographs on this Mac (§19.5). The question was asked again
  below, with the owner's idea as the recommendation, and **answered the same day: « Go ahead »**.
- This is a sign-off on §19. Each step after it still waits for its own word, as the owner was told
  when the questions were asked: the build of §19.8, the pictures, the dry run, the shoot.

1. **The route** (decision 423; §19.1). The first set is shot on a server on this Mac, with six salons
   invented for the shoot, and nothing written in production. *Recommended: yes, as you said; the real
   salons of decision 417 stay the plan for a later version's set.* What it costs: the images show
   salons nobody can book, and the submission still waits for public salons. ✅ **Approved.**
2. **The six salons** (decision 424; §19.3): their names, communes, services and prices. *Recommended:
   approve the table, and strike any name you know as a real business in Abidjan.* One web search for
   each name found none; a search does not see a salon that lives only on social networks. ✅ **Approved,
   with no name struck.**
3. **The photos** (decision 425; §19.5) — **asked again after the owner's answers; answered below.** Six pictures
   are in frame, one cover for each salon, not eighteen. On the owner's « search if we have more
   pictures », this Mac was searched: five photographs downloaded from Unsplash are in Downloads, and
   each one's page says « Free to use under the Unsplash License » (§19.5). *Recommended: those five as
   the covers of four salons, and two more found the same way for the nail salon and the massage studio.
   The assistant brings a short list; the owner picks; each file is downloaded on the owner's yes.* It
   costs nothing. The four files of the earlier sample salons are left aside: none has a recorded
   source, and one has a phone screen's buttons on it. The other way: generated pictures, as first
   recommended. ✅ **Answered (2026-12-24): « Go ahead »**, to the question « Go ahead with these five
   pictures? ». What those words covered was written to the owner with the question: the five are
   copied from Downloads into the shoot's folder; a short list comes for the two missing covers; the
   tool of §19.8 is built, as its own PR; the download of the two picks, the dry run and the shoot each
   still wait. The same hour the owner added: « if you want we can also generate more pictures on chat
   gpt, you just give me the prompts and I generate them ». **What was left was a pick, not a question:**
   for the nail salon and for the massage studio, a free-licence photograph of the short list or a
   picture the owner generates from the prompt given (§19.5). **Picked the same day:** « Use the free
   photos », then « Download both »; the two first choices are downloaded and recorded (§19.5). The
   twelve plain images were in the
   recommendation and not in the question: §19.5 says so, and the owner is told.
4. **Ratings and reviews** (decision 426; §19.4). *Recommended: none invented. Every salon shows
   « Nouveau », as a new salon does in production.* ✅ **Approved.**
5. **A deposit frame, now that an invented salon could ask for a deposit?** (decision 427; §8.)
   *Recommended: no. The six approved frames first; the « Acompte » lines of the page « Confirmer » can
   be added the same way later.* ✅ **Approved.**
6. **The map** (decision 428; §19.6). Frame 06 needs MyWeli's map key, read from the production
   project's secrets into the build command and never printed, as for MyWeli Pro's shoot. *Recommended:
   yes, on the day, on your word. Without it the set is frames 01 to 05.* ✅ **Approved. The key is
   still read only on the day, on the owner's word then.**
7. **One sentence in the review notes** (decision 429; §19.7) saying that the screenshots show
   demonstration salons. *Recommended: yes.* ✅ **Approved. The sentence's wording is shown to the owner
   before it is written into the listing's forms.** *Wording approved on 2026-12-26 and written the same
   day (§19.7).*

### Asked on 2026-12-23 — answered

**All five are answered: « Approve as recommended »** (the owner, 2026-12-23, after reading the five
questions and their recommendations; said in the session that started this one, and relayed here). Each
recommendation below is now the decision.

What that answer is not: a word to merge this PR, a word to build, or a word to shoot. The shoot waits
for the salons of decision 164, which is still open, and each of its production steps waits for its own
yes (§10).

The questions as they were asked, each with its one recommendation:

1. **What do the screenshots photograph?** (decision 417; §4.) Production's public list holds one salon
   today, and it has no review and asks for no deposit. This spec did not decide: it laid out the routes.
   *Recommended: real public salons, in production, each with its written agreement, shot once the salons
   of decision 164 are live.* The submission waits for those salons anyway. If your answer to decision
   164 leaves the frames thin, or no salon agrees, the fallback is a server on this Mac with salons
   invented for the shoot and photos we hold the rights to. Never the app's sample salons as they are:
   their photos have no recorded origin.

   ✅ **Answered: as recommended.** Route R1, with that fallback and that refusal.
2. **A frame for the deposit?** (decision 418; §8.) *Recommended: none in the first set.* The
   description's paragraph carries it. Come back to it when a public salon that asks for a deposit agrees
   to appear, and then show the « Acompte » lines of the page « Confirmer », not the window with the
   salon's Mobile Money number and « Payer avec Wave ».

   ✅ **Answered: as recommended.** No deposit frame in the first set.
3. **The set, its order and the French captions** (decision 419; §5, §6). *Recommended: approve the six
   frames 01 to 06 as written.* Frames 07 to 09 join the set only when production holds what they show.

   ✅ **Answered: as recommended.** Frames 01 to 06 and their captions, as written.
4. **People and numbers in frame** (decision 420; §7). *Recommended: no phone number in any frame; a team
   member's first name only on the page of a salon that agreed in writing; no review written by a real
   client.*

   ✅ **Answered: as recommended.** It follows that no frame shows « Avis » while every review is a real
   client's (§5.3, frame 07).
5. **Two sentences the server writes in « Actu »** (decision 421; §16 F1 and F2), found while reading for
   frame 09: « Acompte reçu : 0 FCFA » at a salon that asks for none, and « Votre acompte sera
   remboursé » after a refusal. *Recommended: fix both in their own small PR, with its own short spec.*
   Not part of this lot; frame 09 waits for it.

   ✅ **Answered: as recommended.** Its short spec is written apart from this one, on its own branch.
   Nothing of that fix is in this PR.

---

## 1. Goal & scope

**What:** the French screenshots of the client app for its App Store listing: which screens, in which
order, in which state, under which caption, on which data, and how the shoot is run and checked.

**Why:** screenshots are the third of the four things missing before the client app can be submitted
([app-store-forms-client.md](app-store-forms-client.md) §0). The listing texts and the privacy policy are
written and approved; the screenshots had no plan.

**In scope:**

- what Apple requires today, and the sizes we upload (§2);
- what can be photographed, and the routes to it (§3, §4);
- the frames, their captions, and the sentence of the description each one supports (§5, §6);
- what must never be in frame (§7), and the deposit question (§8);
- what the Pro tool gives as it is and what must change for a second app (§9);
- the shoot, its checks, the guards worth building, and what stays unverified (§10 to §12).

**Out of scope:**

- taking, composing or uploading anything: that is the shoot, after sign-off, each step on the owner's
  yes;
- an App Preview film; an iPad set (decision 162); any other language;
- **Google Play's half of lot B4** (phone screenshots at 1080 × 1920, the 512 icon and the 1024 × 500
  banner, [play-store-forms.md](play-store-forms.md) §8.1). The same captures can feed it, but
  `play_screenshots.py` and `feature_graphic.py` are written for Pro only [O]. It is §16 F5;
- fixing the defects this reading found (§16).

**Fit.** No app code, no API, no data model. One parameter in a Python tool, one JSON file, one Dart
test that reads documents. Template sections 3 (API), 4 (data model) and 7 (performance) do not apply:
nothing runs in the product.

---

## 2. What Apple requires (read 2026-12-23)

Read in a browser on 2026-12-23, between 16:17 and 16:23 UTC, on four pages of developer.apple.com: the
screenshot specifications, the App Review Guidelines (section 2.3), « App Store asset best practices
and resources », and « Marketing Resources and Identity Guidelines ». A fifth, « Manage your App Store
assets », was read for the upload. All of this section is [O] unless marked.

**Sizes**

- The page still names one required iPhone size: at least one screenshot for « iPhone with Dynamic
  Island (medium display) ». That slot takes **1206 × 2622** or 1179 × 2556, portrait. This is what the
  Pro spec found on 2026-10-12; it has not changed.
- The large-display slot takes 1260 × 2736, 1290 × 2796 or **1320 × 2868**.
- 1 to 10 screenshots per size, in `.jpeg`, `.jpg` or `.png`, with no alpha channel and no transparency.
- The page also says that screenshots at the highest required resolution are enough, and that App Store
  Connect scales them down for smaller sizes. Whether a large set alone would fill the required medium
  slot is [U]; we do not rely on it.
- **New since the Pro shoot: « iPhone Duo ».** Two more sizes (1398 × 2034 for the outer display,
  2007 × 2853 for the inner one). The page says they become required in April 2027 for any app built
  with the iOS 27.1 SDK or later. This Mac has Xcode 27.0 and the iOS 27.0 SDK (`xcodebuild -version`,
  `-showsdks`) [O], so nothing asks for them today. It concerns both apps; it is §16 F4.

**We upload two sizes: 1206 × 2622 in the required slot and 1320 × 2868 in the large one**, as Pro did.
Both come from one capture run at 1206 × 2622: the frame scales the capture down into a card 960 px wide
at 1320 and 877 px wide at 1206, so neither size enlarges a pixel [O: `compose.py`, `L["card_w"]`]. No
iPad set, no iPhone Duo set.

**Content** (section 2.3, paraphrased)

- 2.3: the listing, screenshots included, must reflect the app's core experience accurately.
- 2.3.1(a): promoting content or services the app does not actually offer is grounds for removal.
- 2.3.3: screenshots show the app in use, not merely title art, a sign-in page or a splash screen. Text
  and image overlays are allowed, so a captioned frame is.
- 2.3.7: screenshots carry no price or terms that do not belong there. [I] This aims at the app's own
  price; a service's price inside a captured screen is the app in use. No caption carries a price.
- **2.3.9:** we must hold the rights to everything shown, and « you should display fictional account
  information instead of data from a real person ». The marketing guidelines repeat both.
- 2.3.10: no name, icon or image of another mobile platform.
- The asset page adds: no specific pricing, discount or web address; no claim that cannot be verified;
  short text that adds to the image. Up to three portrait screenshots can appear in search results, so
  the first three frames carry the listing.
- Status bar (marketing guidelines): full network, full Wi-Fi, full battery. 9:41 is a convention.

**Upload.** Screenshots now live in an « Asset Library »; they are placed on the version page (« Product
Page Information ») or in « Media Manager », and submitted while the version is in « Prepare for
Submission », « Rejected », « Metadata Rejected », « Developer Rejected » or « Invalid Binary ». [I] So a
released set changes with a later version, not on the spot. The steps are read on the page the day of the
upload: the console has changed since Pro's.

---

## 3. What there is to photograph today

**Production's public list** — `GET https://api.myweli.com/providers`, read 2026-12-23 at 16:17 UTC, no
account [O]:

- `total: 1`. The salon is « Malia Hair », commune Bingerville, city Abidjan, `status: active`,
  `verified: false`.
- It has three services (from 1 000 to 10 000 FCFA), one team member (a first name, « Coiffeuse », no
  photo), three gallery photos and a logo, opening hours from Monday to Saturday.
- `reviewCount: 0`, so the app draws « Nouveau » in place of a rating (`m/widgets/common/app_rating.dart:140`).
- `depositRequired: false`.
- Its page prints a phone number and offers WhatsApp. The number is not written here.
- Whether it has before/after pairs was not read: that list answers 401 without a session [U]. Whether
  it is a business that has agreed to anything is the owner's knowledge [U].

**What one salon makes of each screen** (read in the code [O]; never seen on a device with this data [U]):

| Screen | With one public salon |
|---|---|
| « Accueil » | « À la une » is the first three salons of the list, and « Près de vous » is the same list read again, filtered by commune (`m/services/api/api_provider_service.dart:137-151`). The same salon appears twice. Nothing sorts by distance |
| « Salons & Barbiers » | the count reads « 1 salon »; four of the five categories show « Aucun salon dans cette catégorie » |
| « Carte » | one pin on a map of all Abidjan |
| The salon's page | « Nouveau », three services, one team member without a photo, « Pas encore d’avis. » |
| « Réserver » | complete: services, « Spécialiste », real time slots |
| « Mes rendez-vous », « Rendez-vous » | complete, once a booking exists |
| The deposit window | cannot open: no public salon asks for a deposit |

**Other sources of salons, all read in the code [O]:**

- **The app's sample salons.** Without `USE_API_BACKEND` the app runs on in-app samples
  (`m/core/config/app_config.dart:33`): « Salon Excellence », « Beauté Divine », « Spa Relax » and
  « Barber Shop Pro », rated 4,5 to 4,8 with 89 to 203 reviews (`m/services/mock/mock_data.dart:343-520`).
  A release build on samples needs `ALLOW_MOCK_RELEASE`, whose comment names « a store screenshot pass »
  as a use (`app_config.dart:35-42`).
- **The server's development seed.** A server started with no `ENV` seeds four other invented salons
  (`be/providers_repository.dart:721`), and only there: its own guard calls them « fictional salons with
  invented ratings » (`be/db/migrations.dart:1774-1783`; the lines moved since 2026-12-23). It writes
  them into an empty Postgres database too, not only in memory (`be/dependencies.dart:1660-1668`) [O,
  read 2026-12-24].
- **« Maison Nala »,** the demo salon Pro's set was shot on. A client can never see it: the list leaves
  drafts out (`be/db/postgres_providers_repository.dart:107`), its page answers 404
  (`backend/routes/providers/[id]/index.dart:34-36`), a booking there is refused
  (`be/appointments/booking_service.dart:178-182`), and the demo account cannot publish it
  (`be/salon_provisioning_service.dart:253-259`).
- **Staging** does not exist: `infra/gcp/staging.state` reads `absent`.

---

## 4. The first question: what to photograph (decision 417 — answered: R1; the owner asked for R3 on 2026-12-24, §19)

**This spec did not decide. The owner did, on 2026-12-23: R1,** as §4.2 recommended, with its fallback.
The routes as they were laid out: four exist; a fifth is closed.

| Route | What it shows | What it costs | What it waits on |
|---|---|---|---|
| **R1 — real public salons,** in production, on the build to be submitted | the app exactly as a person will find it: real names, photos, prices, hours and map pins | one written agreement for each salon in frame; two test bookings and two cancellations at one salon, each of which tells that salon; frames that age when a salon leaves or changes its photos [I] | decision 164 and its salons being live, with photos; the salon of decision 302 agreeing to one more thing |
| **R2 — the app's sample salons,** as they are | the real screens with invented salons, ratings and reviews; bookings in every state; a Wave deposit | nothing to wait for. But the photos have no recorded origin, and one is a phone screenshot of another app (§4.1) | nothing |
| **R3 — a server on this Mac, with salons invented for the shoot** | the real screens, running the same code as the store build (the app talks to a server, not to samples), with invented salons | new salons to write, with names checked against Abidjan's real businesses, photos we hold the rights to, and phone numbers that can belong to nobody; a local server and MyWeli Pro beside it to accept a booking | the content being made; nothing outside |
| **R4 — a salon of ours made public in production** | a real page in the real app | it is an invented salon shown to real clients. Refused for the review salon on 2026-12-01 (decision 302, option (c)) | — |
| ~~R5 — « Maison Nala »~~ | — | closed: the server refuses it at four places (§3) | — |

### 4.1 Each route against Guideline 2.3 and against the listing's own sentences

**R1.**

- 2.3 and 2.3.1: nothing is claimed that the app does not offer; the reviewer opens the app and finds the
  salons of the screenshots [I].
- 2.3.9, rights: the terms give MyWeli no right to reuse a salon's page in its own advertising. A salon
  only warrants that it may publish its information (`web/app/cgu/page.tsx:94`) [O]. So each salon in
  frame says yes in writing, and says the photos are its own (§10.2).
- 2.3.9, real persons: the account in frame is the review account, « Test MyWeli », which is fictional by
  construction, and none of it prints on the six frames (§7) [O]. A team member's first name and a
  client's review are data of real persons: decision 420 keeps a first name to the salons that agreed in
  writing, and a real client's review out of every frame.
- The listing's sentences: every caption is true of what is in frame. What production does not hold is
  not shown: no review frame while no salon has a review, no deposit frame while none asks for one. The
  description says « chaque salon se présente », and its own table already notes that each part shows
  only when the salon filled it in.
- Its weakness is thin content. With fewer than four salons that have a cover photo, « Accueil » shows
  the same salon twice and « Carte » shows a near-empty map (§3). §5.2 gives the floor for each frame.

**R2.**

- The screens are the app's own, and 2.3.9 asks for fictional account data. No Apple text read today
  refuses sample content as such [O].
- But here the invented content is the catalogue itself. A screenshot reading « 4,8 (89 avis) » shows a
  volume of salons and reviews that MyWeli does not have. [I] That can be read against 2.3.1(a), and it is
  what this project already called false: the home « stories » were switched off because « Beauté
  Divine » is a salon « that does not exist » and showing it is « a false offer (App Store 2.3.1) »
  (`m/core/config/feature_flags.dart:14-29`) [O]. R2 puts that same name in the store.
- Rights: the four photos came with the first commit (2026-06-20), with no source or licence recorded
  anywhere in the repository [O: `git log`, and a search of `docs/`]. `beaute_divine_photo.png` shows a
  back arrow, « ••• » and a visual-search button: a screenshot of another app [O: the image was opened].
  [web-swiss-cards.md](web-swiss-cards.md) §9 (« Before the merge », step 1) already set that one aside
  as « a phone screenshot », and marked its own pictures made with the three others « photos de
  démonstration, jamais publiées » [O]. They are 680 to 864 px wide; a cover would be enlarged.
- The sample screens are not all what the store build shows. The samples' « Actu » holds « Rappel de
  rendez-vous » and « Donnez votre avis » (`m/services/mock/mock_notification_service.dart:42,51`); the
  server writes « Rappel », and sends no review invitation (`be/messaging/booking_notifier.dart:121-131`)
  [O].
- Whether a sample name, or the sample Wave number, belongs to a real business or person in Abidjan was
  not searched [U].

**R3.** The same question as R2 on 2.3.1, without R2's defects: the photos are ours, the names are
checked, the numbers cannot ring, and the texts are the server's. The captions would claim features only,
never a catalogue. It still shows salons nobody can book.

**R4.** Against 2.3.1 in the app itself, not only in the listing.

### 4.2 Recommendation — approved on 2026-12-23

**R1.** Three reasons:

1. It is the only route in which every frame is true without an argument.
2. It adds no wait of its own. The submission already waits for public salons (decisions 51 and 164) and
   for one salon to agree to the review (decision 302). R1 asks that same salon for one more yes.
3. The reviewer, and then every person who installs the app, finds what the images showed.

**What would change it:**

- **Decision 164 answered with very few salons**, or salons without a cover photo. Frames 01 and 06 then
  leave the set, and it opens on the salon's page, the booking and the bookings (§5.2). If even those
  look thin, R3.
- **No salon agrees** to appear. R3.
- **Store images needed before any salon is public**, for example if Play's closed test starts first
  (decision 161, open). [I] Play asks for screenshots before a listing can go to testers; not re-read
  today. R3, replaced by R1 at a later version.
- **Never R2 as it is,** whatever the answer: the photos' rights are unknown.

If it comes to R3, it gets its own short section here before anything is made, and the owner's yes on
it: the salons, the source and licence of each photo, the name check.

**2026-12-24: it came to R3,** on the owner's own word and for none of the three reasons above. §19 is
that section.

---

## 5. The set, in upload order

Written for R1. Under R3 the frames, states and captions are the same; only the data differs.

### 5.1 The six frames

Paths start at a cold launch: the opening animation (`m/screens/splash/`) ends on « Accueil », signed
in or not (`splash_screen.dart:73-74`) [O]. Frames 01, 02, 03 and 06 are shot
**signed out**: browsing and choosing a time need no account (`m/screens/booking/booking_hub_screen.dart:459-467`)
[O], so no account detail can be in them, and they write nothing in production.

| # | Screen (file) | Path from launch | State to capture |
|---|---|---|---|
| **01** | « Accueil » (`m/screens/home/home_screen.dart`) | none: the launch ends there | signed out. Top of the screen: the search pill « Rechercher un salon… », the commune pill, the chips « Tous », « Coiffure », « Barbier », « Onglerie », « Spa », « Massage », the row « À la une » and the start of « Près de vous ». Every card in frame has its photo loaded. No « Une nouvelle version est disponible » line |
| **02** | the salon's page (`m/screens/providers/provider_detail_screen.dart`) | « Accueil » → the card of the salon that agreed → « N services • Voir les tarifs » | signed out. Top of the page: cover photo, name, rating or « Nouveau », then « Services » **opened** (it is closed by default, `:66`) with each service's name, duration and price in FCFA; the bar « Appeler » · « Réserver » at the bottom. « Contact » and its phone number stay below the frame. Signed out, the card « Vos rendez-vous ici » is absent (`:467-469`) |
| **03** | « Réserver » (`m/screens/booking/booking_hub_screen.dart`) | the salon's page → « Réserver » → tick one or two services → « Spécialiste » → « Pas de préférence » → « Date et heure » → the date row, a later weekday → one time | signed out. « Services » and « Spécialiste » closed on their values, « Date et heure » open with the times of the day and one chosen; « Total », « Durée » and « Confirmer » at the bottom. The line « Spécialiste optionnel (…) » is gone once a choice is made (`:988-993`). **« Confirmer » is never tapped for this frame:** signed out, it opens the sign-in |
| **04** | « Mes rendez-vous » (`m/screens/appointments/my_bookings_screen.dart`) | tab « Rendez-vous » | signed in as the review account, after the two bookings of §10.4. Tab « À venir »: one booking « Confirmé », one « En attente », each with the salon's photo, the date, the time and the total |
| **05** | « Rendez-vous » (`m/screens/appointments/appointment_detail_screen.dart`) | « Mes rendez-vous » → the « Confirmé » booking | scrolled so that « Reporter » and « Annuler le rendez-vous » are in frame, with « Le salon » (« Itinéraire », « Appeler », « Voir le salon ») above them. No dialog open; neither button tapped |
| **06** | « Carte » (`m/screens/map/map_screen.dart`) | tab « Carte », opened a second time → a pin | signed out. The map of Abidjan with its pins and the sheet of one salon: photo, name, rating, « Voir le salon », « Y aller ». Real map tiles, never « API KEY REQUIRED ». No location line: on an iPhone it is shown once only (`:245-249`), so the second opening has none, and « Continuer » is never tapped |

**Seen on 2026-12-25, in the dry run** (§19.11 holds the table of what each frame held): frame 01 shows
three chips and half of a fourth, not six; frame 03's path has one step this table does not say, since
a ticked service opens « Spécialiste » by itself; in frame 05 the salon's name is above the frame, and
« WhatsApp » is a fourth button of « Le salon »; in frame 06 the map is darkened behind the sheet.

The order follows a first visit: find, compare, book, follow. The first three are what search results
show.

### 5.2 The floor for each frame

A frame is shot only when production holds what makes it worth showing [I]:

| Frame | Floor | Below it |
|---|---|---|
| 01 | four public salons with a cover photo | it leaves the first three, or the set: the same salon would show twice |
| 02 | the salon agreed (§10.2); a cover photo; three services or more | another salon, or R3 |
| 03 | the same salon; times free on a later weekday | another day |
| 04, 05 | the same salon accepts one test booking in MyWeli Pro | 04 with « En attente » alone; 05 on that booking, whose page still has « Annuler le rendez-vous » (`appointment_detail_screen.dart:392-394`) |
| 06 | five pins in view | it leaves the set |

With fewer than four salons the set is 02, 03, 04, 05: still a true story, opening on the salon's page.

### 5.3 Frames that wait

| # | Screen | Waits on |
|---|---|---|
| 07 | the salon's page, at « Équipe » and « Avis » | **not shot as written:** decision 420 keeps a real client's review out of every frame, and every review is a real client's. A frame of « Équipe » alone would wait for a salon with a team and its written yes, and for a caption of its own |
| 08 | « Salons & Barbiers », a category chosen | a category and commune with three salons or more: « 1 salon » is not a frame |
| 09 | « Actu » (its title reads « Notifications ») | the fix of the two sentences of §16 F1 and F2 (decision 421), specified and built apart from this spec, then live |
| 10 | the deposit | decision 418: not in the first set (§8) |

### 5.4 Not shown, and why

- **The sign-in, the splash, « Profil », « Modifier le profil »:** §7.
- **Before/after pairs:** no public salon is known to have any [U]; the description carries them.
- **Reviews:** production holds none today [O].
- **Reminders:** they exist only in « Actu » and as notifications; frame 09 waits.

---

## 6. Captions

French, in the brand's voice ([SYSTEM.md](SYSTEM.md) §17): vouvoiement, plain, a typographic apostrophe.
Two hand-set lines each, a plain space before « : » and « ? », as on Pro's set. No price, no figure, no
other company's name, no promise about speed of confirmation, and no « près de vous »: the app does not
sort by distance (§3).

| # | Headline | Subline | The sentence of the description it supports |
|---|---|---|---|
| 01 | Trouvez votre salon / de beauté à Abidjan. | Coiffure, barbier, onglerie, / spa et massage. | « Trouvez un salon de beauté à Abidjan — coiffure, barbier, onglerie, spa, massage — […] » |
| 02 | Comparez avant / de choisir. | Photos, prestations et tarifs en FCFA : / chaque salon se présente. | « Photos, […] tarifs en FCFA et position sur la carte : chaque salon se présente. » |
| 03 | Réservez sans appel, / quand vous voulez. | Choisissez vos prestations et votre horaire : / le salon confirme votre demande. | « Les créneaux affichés sont ceux du salon, en temps réel. Choisissez vos prestations, […] et votre horaire. Le salon confirme votre demande […] » |
| 04 | Vos rendez-vous, / au même endroit. | À venir, passés ou annulés : / l’état de chaque demande. | « Vos réservations, leurs rappels et l’historique de vos visites, au même endroit. » |
| 05 | Un empêchement ? / Reportez ou annulez. | Depuis votre rendez-vous, / selon les règles du salon. | « Reportez ou annulez selon les règles du salon. » |
| 06 | Les salons d’Abidjan, / sur la carte. | Ouvrez la page d’un salon / ou lancez l’itinéraire. | « […] position sur la carte […] » |

For the frames that wait:

| # | Headline | Subline | Supports |
|---|---|---|---|
| 07 | L’équipe et les avis, / avant de réserver. | Seuls les clients venus au salon / peuvent laisser un avis. | « avis de clients venus au salon, équipe » |
| 08 | Cherchez par salon, / prestation ou commune. | Triez les résultats ou gardez / les salons disponibles aujourd’hui. | the first sentence |
| 09 | Le salon répond, / vous êtes prévenu. | Sa confirmation, puis un rappel / la veille et deux heures avant. | « Le salon confirme votre demande, et vous en êtes prévenu. » · « leurs rappels » |
| 10 | L’acompte se règle / directement au salon. | MyWeli ne détient jamais / votre argent. | « MyWeli ne détient jamais votre argent. » |

Frame 07's caption is for a frame that shows « Avis ». Since decision 420 it is not used as it stands
(§5.3): a frame of « Équipe » alone gets its own caption, measured like these.

**What makes each caption true, in the frame itself** (read in the code [O]):

| # | In frame |
|---|---|
| 01 | the five chips are the five trades (`chipLabel`, `m/core/constants/salon_categories.dart:52-84`); each card prints its city (`m/widgets/provider/provider_card.dart:301`), and every commune of the picker is Abidjan's |
| 02 | the cover photo; each service's price through `Formatters` (« 15 000 FCFA », or a range) |
| 03 | « Services », « Date et heure » and its times; a booking is born `pending` and the salon accepts it (`be/appointments/booking_service.dart:308`). « Sans appel »: no call is made on the way; « Appeler » is on the salon's page, not here |
| 04 | the tabs « À venir », « Passés », « Annulés » (`my_bookings_screen.dart:99-101`); each card's chip |
| 05 | the buttons « Reporter » and « Annuler le rendez-vous » (`appointment_detail_screen.dart:383,394`). « Selon les règles du salon »: the cancel dialog states the salon's rule |
| 06 | « Voir le salon » and « Y aller » on the sheet (`map_screen.dart:588,606`) |

**Measured** with the tool's own functions and fonts (`fit_headline`, `wrap_subline`) [O]: all ten fit at
the full 88 px in both sizes. The widest headline line is 1 097 px of 1 128 (frame 08), the widest
subline line 909 px of 1 000 (frame 03).

---

## 7. What must never be in frame

| Never | Where the app would show it | How the shoot keeps it out |
|---|---|---|
| **A real client's name or phone number** | a review's author on the salon's page; nowhere on frames 01 to 06 [O: no account field is read in the six screens' files] | no review frame (decision 420). The bookings of frames 04 and 05 belong to the review account |
| **The review account's e-mail address** | « Modifier le profil » (`m/screens/profile/edit_profile_screen.dart:327-379`) and the code step of the sign-in (`m/screens/auth/login_screen.dart:476`), nowhere else [O] | neither screen is a frame; no capture is taken between « Se connecter » and « Accueil » |
| **The review account's name and number** (« Test MyWeli », a US number reserved for fiction, `be/auth/demo_client_seam.dart:49-54`) | « Profil »; the page « Confirmer », under « Le salon pourra vous joindre au » | neither is a frame |
| **A permission prompt** | location, only after « Continuer » or « Me localiser » on the map; notifications, only after « Activer » on MyWeli's own sheet, which is offered after a booking; calendar, after « Ajouter au calendrier » | « Continuer », « Me localiser » and « Ajouter au calendrier » are never tapped; the notifications sheet is answered « Plus tard », and no capture is taken while it is open |
| **The sign-in screen, the splash** (2.3.3) | « Connexion » / « Bienvenue »; the opening animation | no capture before « Accueil » has settled |
| **A salon's phone number or Mobile Money number** | « Contact » on the salon's page prints it in full (`provider_detail_screen.dart:766`); the deposit window prints the Mobile Money number | frame 02 stops above « Contact »; no deposit window (§8). If one ever shows, it is covered by the tool's `masks` bar, measured on the capture, as on Pro's client card |
| **A team member's name without the salon's yes** | « Équipe » on the salon's page; « Spécialiste » on a booking | frame 03 uses « Pas de préférence »; the agreement of §10.2 covers the names on that salon's page |
| **Another company's mark** (2.3.9, 2.3.10) | « Payer avec Wave »; « WhatsApp » buttons | no deposit window; frame 05 is framed without « WhatsApp » when the layout allows, and the word is read on the overview before sign-off. *2026-12-25: the layout does not allow it (§19.11); the word is in frame 05, and it is put to the owner (§0). 2026-12-25: kept, on the owner's « I approve ».* |
| **A sample or seeded salon** (under R1) | a build made without `USE_API_BACKEND` shows the samples and looks perfectly healthy | §10.3 step 3, and the frame reader of §11 |
| **Anything unfinished** | « API KEY REQUIRED » on map tiles; « Code (dev) : … » on the sign-in; « BUILD MISCONFIGURED »; a spinner, a skeleton, a snackbar, « Réessayer » on a photo; « Heures affichées : heure du salon (…) », which shows when the phone's clock is not Abidjan's (`m/widgets/common/salon_time_hint.dart`) | each capture is taken twice, two seconds apart, and kept only if the two are identical; then looked at |

---

*2026-12-25, two more refusals for the frame reader (§19.12):* « Votre session a expiré », the bar the
app shows when a sign-in left on the simulator is refused; and « Zone 4, Marcory, Abidjan » on one
line, the address of a salon the development server seeds, which begins like Maison Nala's. The
address frame 05 is known by is read in one line since that day.

## 8. The deposit window (decision 418 — answered: no frame in the first set)

**The facts [O].**

- Since decision 416 the booking is made first and the deposit asked after: « Confirmer la réservation »
  books, then the window opens with « Créneau réservé. Il reste l’acompte à régler au salon. » and
  « Plus tard » (`m/widgets/booking/deposit_payment_sheet.dart:31,431`).
- The window prints the salon's Mobile Money number in full, with « Copier », and « Payer avec Wave » when
  the salon's operator is Wave (`:354-386`).
- No public salon asks for a deposit today (§3). So in production the window cannot open at all.
- To open it, the review account would have to book for real at a real salon that asks for one. That
  leaves that salon a booking whose deposit is due: what the review notes take care to avoid
  ([app-store-forms-client.md](app-store-forms-client.md) §6, « Avant de coller les notes », point 1).
- The page before it, « Confirmer », shows the deposit without any booking: « Acompte (30%) », « Solde à
  régler au salon », « L’acompte se règle juste après, directement au salon. »
  (`m/screens/booking/booking_confirmation_screen.dart:44,580,592`). It also shows the client's own
  number.

**The choices.**

| | What | For | Against |
|---|---|---|---|
| **(a)** | no deposit frame in the first set | nothing to stage; nothing a reviewer cannot reach at the review salon, which asks for none; the description's paragraph « PAYEZ COMME D’HABITUDE » says it | the set does not show what sets MyWeli apart for salons that ask for a deposit |
| (b) | frame 10 on the page « Confirmer », with its « Acompte » lines | no booking is made; no Mobile Money number; no other company's mark | needs a public salon that asks for a deposit and agrees; the client's number must be covered |
| (c) | the window itself, the number covered | the screen people will meet | a real booking with a deposit due; « Payer avec Wave » is another company's mark (2.3.9) [I]; a payment button in a store image invites a question about 3.1.1, even though 3.1.3(e) answers it [I] |

**Recommended, and approved on 2026-12-23: (a).** What would change it: a public salon that asks for a deposit agrees to appear, and
you want the deposit shown. Then (b), as frame 10, with the caption of §6. Never (c) with the number
visible.

---

## 9. The frame and the tool

**The frame is Pro's, unchanged**, so the two listings look like one company's ([pro-app-store-screenshots.md](pro-app-store-screenshots.md) §5):
`surface` background, the black mark, a Poppins Medium headline in `textPrimary`, an Inter subline in
`textSecondary`, the capture in a rounded card with a `border` outline and a soft shadow. Colours are
read by name from `m/core/theme/colors.dart`. Text is ink (`textPrimary` `#1A1A1A`), never the brand
black, which the mark keeps ([SYSTEM.md](SYSTEM.md) §1). The apps use system fonts ([SYSTEM.md](SYSTEM.md)
§22); Poppins and Inter are the brand book's, for marketing, and both are committed with their OFL
licences.

**Reused as it is [O]:** `frame()`, `tokens()`, `fit_headline()`, `wrap_subline()`, `raw_card()` (it
refuses a capture that is not 1206 × 2622 or has transparent pixels, and paints `masks`), `save_checked()`
(it re-opens each file and refuses anything but the exact size in RGB with no transparency),
`overview()`, the layout table, the two output sizes, `fonts/`, and the mark it reads from
`mobile/assets/brand/myweli_mark_black.svg` (`compose.py:38`), which is the
brand's mark and not Pro's.

**Must change:**

1. **The file names.** `compose.py:266` wrote `pro-<id>-<name>.png` whatever the app. The prefix becomes
   a key of the screens file (`"prefix"`), `pro` when absent, so Pro's names do not move. *Built (§18).*
2. **A second screens file,** `screens-client.json`, passed with the existing `--screens`. It carries two
   more keys per frame, which `compose.py` ignores and the guard of §11 reads: `supports` (the sentence of
   the description) and `labels` (the app's labels that must be in frame, each with its file).
3. **The docstring and the usage line** say « MyWeli Pro ».

**Must not change:** `frame()`, `tokens()` and the layout table. The App Preview tool loads this file
(`tool/app_store_preview/brand.py:27`), one of its tests compares its frames with these pixel for pixel
(`tests/test_frames.py:109`), and its mutation list patches a line of `tokens()` by its exact text
(`tests/mutations.py:490`). The change stays inside `main()`, and that tool's tests are run after it.
They are not in CI: no workflow names either tool [O].

**Not touched here:** `play_screenshots.py` and `feature_graphic.py` read `screens.json`, write `pro-`
names, use Pro's icon and the title « MyWeli Pro » [O]. They are Play's half (§16 F5).

---

## 10. The shoot

The spec is signed off (2026-12-23); that is not a word to shoot. Every step that reads a secret, signs in or writes in
production waits for the owner's yes, given that day for that step.

### 10.1 Before the day

1. Decision 417 is answered: done (R1, 2026-12-23). Still to hold: decision 164 is answered, which it is
   not today, and its salons are live.
2. The tool change and the guards of §11 are merged.
3. The build to be submitted exists, with its tag `store/ios/consumer/<n>`. The shoot runs that commit:
   `git diff store/ios/consumer/<n> HEAD -- mobile/` prints nothing, or the tag is checked out.
   *2026-12-25, the owner: « we will submit the latest build of course ». That build is not cut yet
   (§0 point 7): the shoot waited for its tag.* *2026-12-26, on the owner's « Start the shoot »: it
   was shot from `main` `6dfde615` instead, and that commit is compared with the build's when the
   build is cut (§0 point 7, §19.13).* *Compared on 2026-12-26 with build 1005 (`b46194ae`): no file of
   the app differs (§19.14).*
4. **A dry look**, signed out, reads only: frames 01, 02, 03 and 06 on the simulator, to find what is
   wrong on real data while a build can still fix it. Pro's shoot found seven display defects on the day,
   and two frames had to be shot again on a later build
   ([pro-screenshot-shoot-fixes.md](pro-screenshot-shoot-fixes.md)). Things already seen in the code, to
   look at then: every card says « Abidjan », never the commune; the time zone line of §7; a long salon
   name in the header.

### 10.2 The salon's yes

One message from the owner to each salon in frame, kept with the salon's files. A draft, for the owner to
put in their own words:

> Bonjour. MyWeli sera bientôt sur l’App Store. Nous aimerions montrer la page de votre salon dans les
> images de la fiche de l’app : son nom, ses photos, ses prestations et leurs prix, et les prénoms de
> l’équipe tels qu’ils s’affichent dans l’app. Aucun numéro de téléphone n’y figurera. Pour ces images,
> nous ferons deux réservations d’essai chez vous, au nom de « Test MyWeli », annulées le jour même ;
> l’une sera à accepter dans MyWeli Pro. Êtes-vous d’accord ? Pouvez-vous aussi nous confirmer que les
> photos de votre page sont bien les vôtres ? Vous pourrez nous demander de retirer ces images : elles
> seront remplacées à la mise à jour suivante de l’app.

The last sentence rests on §2's reading of when a set can change [I].

### 10.3 Device, build, status bar

- **The simulator, not a phone.** « iPhone 17 Pro » gives 1206 × 2622 exactly; one exists on this Mac
  (`xcrun simctl list`, 2026-12-23) [O]. A real iPhone gives its own size and its own status bar; it
  stays the place where the build was tried.

1. Simulator « iPhone 17 Pro », language French, region Côte d'Ivoire.
2. A debug build of the client app from the tagged commit, against production, with three of the store
   build's five settings (`tool/release_build.sh:349-353`) **written out one by one on the command
   line**: `USE_API_BACKEND=true`, `API_BASE_URL=https://api.myweli.com`, and `CARTO_BASEMAPS_KEY`, read
   from Secret Manager into the command and never printed. Sentry's two are left out: the shoot sends no
   report. An unquoted shell variable holding several settings is one argument in zsh: the build
   succeeds, runs on samples, and looks fine.
3. **Prove it is production.** The names on « Accueil » are the names `GET /providers` returns in the
   same minute; none of the seven sample or seed names is on screen (four samples and four seeds, « Beauté
   Divine » in both). The control: the same command
   without the settings shows « Salon Excellence ».
4. `xcrun simctl status_bar <sim> override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3
   --cellularMode active --cellularBars 4 --batteryState discharging --batteryLevel 100` (Pro's line:
   « charged » draws a bolt). **In French the status bar then prints « 09:41 »** [O: the dry run of
   2026-12-25, §19.11], and that is what the frame reader asks for.

### 10.4 The captures

5. **Signed out:** frames 01, 02, 03, then « Carte » once (the location line shows; it is left alone),
   back to « Accueil », « Carte » again, frame 06. Reads only.
6. **The owner signs in** as the review account and types the code. The assistant never reads or types
   it. No capture until « Accueil » is back.
7. **Two bookings at the salon that agreed,** each on the owner's yes, the salon warned that day: both
   for a later day, at 9:00 or after. MyWeli's notifications sheet is answered « Plus tard ». The salon
   accepts the first one in MyWeli Pro.
8. Frames 04 and 05.
9. **Cleaning up.** Both bookings are cancelled in the app (« Annuler le rendez-vous »), which tells the
   salon, and « Annulés » is read to see them there. What stays: two cancelled bookings under « Test
   MyWeli » in that salon's history; nothing removes them [I]. The net under this step: the server
   cancels any booking of the review account three hours after it was made, between 7:00 and 21:00
   ([client-review-account.md](client-review-account.md) §5.6). So frames 04 and 05 are shot within three
   hours of step 7.
10. Each capture: wait for photos and spinners, `xcrun simctl io <sim> screenshot
    build/app-store/client/raw/client-0N-<name>.png`, again two seconds later, compare the two files, keep
    one, look at it.

### 10.5 Composing, checking, uploading

11. `python3 tool/app_store_screenshots/compose.py --screens tool/app_store_screenshots/screens-client.json
    --raw build/app-store/client/raw --out build/app-store/client` writes `1206x2622/`, `1320x2868/` and
    `overview.png`, and stops on any file that is not the exact size, in RGB, without transparency.
12. The frame reader of §11 runs on the captures and on the composed files:
    `python3 tool/app_store_screenshots/check_frames.py --raw build/app-store/client/raw --frames
    build/app-store/client --json build/app-store/client/read.json`. Every line must be green; the file it
    writes goes in the record.
13. The SHA-256 and the MD5 of every file are written in this spec's record of the shoot.
14. The owner looks at `overview.png` and at each frame at full size, and signs off.
15. The upload, on the owner's yes: both sizes, in file-name order. Then a read of App Store Connect:
    each image processed, in order, with the dimensions, the size in bytes and the checksum of the
    approved file. Pro's upload was read back that way, on MD5
    ([app-store-forms.md](app-store-forms.md) §13.1) [O]; that the console still reports MD5 is [I].
    *Done on 2026-12-26 (§19.15): twelve of twelve agree, and the console does report an MD5 [O].*
16. [app-store-forms-client.md](app-store-forms-client.md) §0 item 3 is closed, and this spec's status
    says what was uploaded. *Done on 2026-12-26.*

---

## 11. Tests and guards

Each is built to fail on the defect it names, and is watched failing before it is trusted; the commit
says which were seen red.

| Guard | Where it runs | It goes red when |
|---|---|---|
| **G1 — the captions hold.** A Dart test, `mobile/test/infra/app_store_screenshots_client_test.dart`, reads `screens-client.json` | CI, with the mobile suite | a frame's `supports` sentence is no longer in the description of `app-store-forms-client.md`, word for word; a label of its `labels` is no longer in the Dart file named, comments removed; a caption holds a digit, « gratuit », « n°1 », « meilleur », « près de vous », « Android », « Google Play », « Wave », « Orange », « SMS », « WhatsApp » or « remboursé »; a line ends on « à », « de », « du », « le », « la », « et », « ou »; an apostrophe is straight; the ids are not `01`, `02`, … in order. As built, also: a caption is not §6's, word for word; a capture is not named after its frame; the list of what is never in frame loses a line, names words the app no longer shows, or misses a sample or seeded salon (§18) |
| **G2 — the tool's own run-time refusals** (they exist): size, RGB, no transparency, a headline or subline that does not fit. One more: two captures that are the same picture, compared on pixels | every composition, by construction | a capture has another size or an alpha channel; a caption is too wide; a frame was shot twice under two names |
| **G3 — unit tests for the tool,** in a new folder `tool/app_store_screenshots/tests/` (the tool has none today [O]), on synthetic captures: the prefix comes from the screens file; Pro's file still gives `pro-01-agenda.png` | by hand, before a shoot, their run written in the record. Not in CI: no workflow runs the Python tools today [O] | the client change moves Pro's names, or the prefix is ignored |
| **G4 — the frame reader.** A small Swift script (`swift/ReadText.swift`) reads the text of each capture and of each composed frame with the system's text recognition, and a Python check (`check_frames.py`) compares it with the lists of `screens-client.json` | by hand, at step 12 | it reads « @ », `myweli.test`, « Test MyWeli », a « + » followed by eight digits or more, a number in the local form (`07 00 00 01 01`), « API KEY REQUIRED », « Code (dev) », « BUILD MISCONFIGURED », « Bienvenue », « Autoriser », « Voir les salons autour de vous », « Heures affichées », « Réessayer », « Une nouvelle version est disponible », or one of the seven sample and seed salon names; or it does not read « 09:41 », the clock as a phone in French prints it; or it does not read the frame's own `labels` in the capture; or, under R3, it does not read the name of the salon the frame is taken on (frames 01 to 04) or its address (frame 05); or, on a composed frame, it does not read the frame's own caption (the control) |
| **G5 — the build is production's** | by hand, §10.3 step 3, with its control | the names on screen are not the names the server returns |
| **G6 — the checksums** | by hand, steps 13 and 15 | a file in App Store Connect is not the approved one |

What each of these cannot see, and what covers it:

- **G1** reads words, not pixels: a label that exists in the code may not be in the capture. G4 reads the
  capture; the owner's look is the last word.
- **G4** is text recognition: it can miss small text and text over a photo. It is tried first on images
  with each forbidden string planted, and a miss there is written down: §18.3 holds the trial of
  2026-12-23 and its misses. It never replaces looking at the picture.
- **G3, G4, G5 and G6 run only when someone runs them.** They are steps of §10, numbered, so a shoot
  cannot be called done without them; the record of the shoot holds their output.
- **For route R3, G1, G3 and G4 gained rules** on 2026-12-24: the six salons, the tool that writes
  them, and the salon a frame is taken on. §19.10 lists them, with what each cannot see.
- **Two of G4's rules could not hold on a real capture,** and no test said so: each test built its page
  from the rule it was judged by. The dry run of 2026-12-25 found both. G3 now also tries the rules on
  what the reader read that day, kept as a file (§19.11). That file is one day's reading: it cannot see
  a screen the app has changed since.
- **G4 gained two refusals on 2026-12-25,** and G1 the rule that keeps the second one true (§19.12):
  an address the server seeds, or one of the app's samples, that would pass for an address a frame
  asks for must have its whole line refused. The address a frame is known by is read in one line since
  that day. §19.12 says what these rules cannot see.
- **The review notes say what the frames show** (decision 429, 2026-12-26). The forms' test,
  `mobile/test/infra/app_store_forms_client_test.dart`, runs in CI: while the frames of
  `screens-client.json` name invented salons, the block « SCREENSHOTS » must be in the notes once, word
  for word; the day they name other salons, it must be gone (§19.7). It cannot see the images that are
  in App Store Connect, nor a frame that names no salon (05 and 06 today).
- **Nothing** can check from the repository that a salon agreed. The record holds the date of each yes.

---

## 12. What stays unverified until the shoot

| What | How it is checked, and by whom |
|---|---|
| How real salons render: a long name, a tall or dark cover, a service list longer than the frame | the dry look (§10.1) |
| That `simctl status_bar` and `simctl io screenshot` behave on Xcode 27 as they did for Pro's shoot | the first capture |
| That the second opening of « Carte » has no location line on the simulator | step 5; read in the code only |
| That the simulator's clock zone does not bring the line « Heures affichées » (it follows the Mac's) | the dry look; if it shows, the Mac is set to Abidjan's time for the shoot, by the owner |
| What fits in frame 05 with both buttons in view | the dry look; §6 holds only if they are in frame |
| That a debug build draws what the store build draws | one frame compared by eye with the TestFlight build on the owner's iPhone, by the owner |
| That App Store Connect asks only for the medium size for this app, and how its new « Asset Library » upload goes | the version page, on the day, by the owner |
| That the console still reports an MD5 for each file | step 15 |
| That the text recognition reads our frames reliably | G4's own trial on planted strings |
| Whether the one public salon is a business that would agree, and whether it has before/after pairs | the owner |
| Whether any sample or seed name is a real business in Abidjan | a search, only if R3 reuses a name |
| The iPhone Duo sizes: whether a later Xcode makes them due for our builds in April 2027 | Apple's page, re-read before the first build made with an iOS 27.1 SDK |

**After the dry run of 2026-12-25** (§19.11), under route R3. *Settled:* `simctl status_bar` and
`simctl io screenshot` work on Xcode 27; « Heures affichées » did not show, this Mac's clock being on
GMT; what fits in frame 05 with both buttons in view; the text recognition read the clock, every label
and every name it is asked for, in the six captures and in both composed sizes. *Not settled:* the
second opening of « Carte », since the map's question never showed on that simulator; that a debug
build draws what the store build draws. The other rows are not R3's, or wait for the day.

**After the shoot of 2026-12-26** (§19.13). *Settled:* on an app just installed, the first opening of
« Carte » shows a card, « Voir les salons autour de vous ? », and the second does not; the map draws
with its key. *Not settled:* that a debug build draws what the store build draws; the two rows about
App Store Connect, which wait for the upload. *Settled since (§19.14):* the build that was cut, 1005,
changes no screen of a frame. *Settled by the upload (§19.15):* App Store Connect asks only for the
medium size and takes the large one as an optional set; the page's « Upload » fills the same two sets
as Pro's upload did; the console reports an MD5 for each file.

---

## 13. Security & privacy

- **Secrets.** The CARTO key is read from Secret Manager into the build command and never printed; the
  review account's code is read and typed by the owner alone, never in a chat or in a panel the assistant
  can read ([app-store-forms-client.md](app-store-forms-client.md) §6). Neither goes into a file.
- **Production.** The shoot's reads are a signed-out client's. Its writes are one sign-in (which resets
  the review account's name, phone and photo, by design), two bookings and two cancellations, each on a
  yes. The account's limits apply (10 bookings an hour).
- **Persons.** No real client's data in any frame; a salon's page, a team member's first name and the
  salon's photos only with the written yes of §10.2. Raw captures stay in `build/`, which is not
  committed.
- No authorization, no new surface, no threat-model row: nothing is added to the product.

---

## 14. Rollout

1. **The spec's PR (#1007):** the spec, with the owner's answers of 2026-12-23 recorded. It was to be
   merged only on the owner's own word, which those answers were not. **Merged on 2026-12-23 at 19:58
   UTC** on the owner's « Merge both » (`539c3558`).
2. **Then, on the owner's word, one code PR:** the prefix in `compose.py`, `screens-client.json`, G1,
   G3 and G4. It does not wait for the salons, and nothing in it touches production. **Built on
   2026-12-23** on the owner's « Build the code PR » (§18), as PR #1010. It was stacked on the spec's PR
   and rebased onto `main` after that merge. **Merged on 2026-12-23 at 20:49 UTC** on the same
   « Merge both » (`d07ffeb9`), 13 checks of 13 green on its head `4bcac2a8`.
3. **Route R3, asked for on 2026-12-24** (§19): this section, approved the same day except the
   photos' source, answered later that day (« Go ahead »). Then, each on the owner's word: one PR with
   the six salons, the photos' manifest, the seeding tool and its guards (§19.8) — **built on
   2026-12-24** on that « Go ahead », as PR #1015 (§19.10). This section's own PR (#1014) was merged
   that day at 18:06 UTC, on the owner's « Merge 1014 » (`952a7f3a`), 12 checks of 12 green on its head
   `2e66464b`; PR #1015 was merged at 18:56 UTC, on the owner's « Merge 1015 » (`527e0cec`), 13 checks
   of 13 green on its head `b66ab976`;
   the last two covers, picked and recorded the same day (§19.5); a dry run, **done on 2026-12-25** on
   the owner's « Start the dry run » (§19.11), with the corrections it called for in one PR (#1024), on
   the owner's « Open the PR », merged that day at 12:26 UTC on the owner's « Merge 1024 »
   (`07e61da7`), 13 checks of 13 green on its head `5f90d502`; the two refusals it recommended, built
   the same day on the owner's « Build them » (§19.12), in PR #1026, merged that day at 14:35 UTC on
   the owner's « Merge 1026 » (`696d7e40`), 13 checks of 13 green on its head `4701194b`; the shoot,
   **done on 2026-12-26** on the owner's « Start the shoot », from `main` `6dfde615` and not from a
   tag (§0 point 7, §19.13); the owner's sign-off on the overview, given the same day (« Approve the
   set »); decision 429's sentence, approved and written into the forms the same day (« Approve the
   sentence », §19.7); the build, cut by the owner the same day and compared (build
   1005, no frame shot again, §19.14); the upload, on the owner's « Upload the frames » the same day,
   read back (§19.15). The upload writes to App Store Connect, on a version in preparation that is not
   public. None of it touches the server or its data.
4. **Route R1, for a later version's set, on the owner's word:** the dry look, then the shoot, when
   §10.1 holds.
5. **V1 only.** No screen behind a flag is shown; the home « stories » stay off.

---

## 15. Definition of done

For this spec:

- [x] Apple's pages re-read, dated (§2); production's public list re-read, dated (§3).
- [x] Every frame names a real screen, its path and its state; every caption measured (§5, §6).
- [x] Indexed in [README.md](README.md); cross-linked from [app-store-forms-client.md](app-store-forms-client.md)
      §0 item 3 and from the audit's row B4; a roadmap entry; decisions 417–421 in the BACKLOG.
- [x] The owner's answers to §0: « Approve as recommended », 2026-12-23.

For the shoot, later:

- [x] The code PR merged (#1010, `d07ffeb9`, 2026-12-23). Each guard was seen red that day (§18.4).
- [x] Route R3's tool merged (#1015, `527e0cec`, 2026-12-24), after the route's own text (#1014,
      `952a7f3a`). Each of its guards was seen red that day (§19.10).
- [x] Route R3's dry run (2026-12-25, §19.11). The two rules of G4 it found wrong are corrected, and
      what the reader read that day is kept as a test.
- [x] The owner's word on the three pictures of §0 and on « WhatsApp » in frame 05: kept (2026-12-25,
      « I approve »).
- [ ] The owner's word on the dry run's database, and on the shoot's.
- [x] The build is cut (build 1005, `main` `b46194ae`; the owner, 2026-12-26) and its commit is
      compared with the shoot's, `6dfde615`: no file of the app differs, no frame is shot again
      (§19.14).
- [x] ~~The build's tag, `store/ios/consumer/1005`~~: not owed. Build 1005 is set aside and was not
      uploaded with the script's tool from this Mac (§19.17); a tag records an upload.
- [x] **The next client build** (0.0.1, decision 465): build 1007, cut by the owner on 2026-12-27 from
      `main` `f9389e3d`, after the version change was merged (#1036). Its commit is compared with the
      shoot's `6dfde615`: no frame is shot again. Apple validated it and took its upload, and its tag
      `store/ios/consumer/1007` is made (§19.17). Build 1005 is not submitted. If a later build is the
      one submitted, the comparison is read again against it.
- [x] G3 and G4 run again on the day (2026-12-26, §19.13): G3's 158 tests pass; G4 is green on 18
      images of 18, and was seen red that day on two controls.
- [ ] Each salon's yes, dated. The dry look done, its findings fixed or accepted.
- [x] Each frame captured twice and compared; both sizes composed; G4 and G5 passed and recorded
      (2026-12-26, §19.13). G6's first half is done, the checksums of the files; its second half is
      the read-back after the upload *(done on 2026-12-26, §19.15)*.
- [x] The owner's sign-off on the overview (2026-12-26: « Approve the set », §0).
- [x] Decision 429's sentence: its wording approved by the owner, written into the review notes, and
      held by the forms' test, seen red on eighteen faults (2026-12-26, §19.7).
- [x] The upload, on the owner's yes (« Upload the frames », 2026-12-26), and the read-back: twelve
      of twelve agree with the approved files (§19.15).
- [ ] The bookings of the shoot cancelled, and read as cancelled.
- [x] [app-store-forms-client.md](app-store-forms-client.md) §0 updated: its item 3 is closed
      (2026-12-26).

---

## 16. Found while reading, not fixed here

Each was read in the code at `c10966f6`; none was seen on a device.

- **F1. « Acompte reçu : 0 FCFA » at a salon that asks for no deposit.** A booking stores
  `depositAmount: 0.0` when the salon asks for none (`be/appointments/booking_service.dart:292-294,310`),
  the notifier adds the figure whenever it is not null (`be/messaging/booking_notifier.dart:162,173`), and
  the confirmation's text prints it (`be/messaging/messaging_models.dart:57-60`). The salon's acceptance
  sends it (`backend/routes/appointments/[id]/accept.dart:28-30`). « Actu » cuts a text at two lines, so
  part of it may not show [I].
- **F2. « Votre acompte sera remboursé. »** after a salon refuses a booking
  (`messaging_models.dart:73-75`, sent by `backend/routes/appointments/[id]/reject.dart:30`). MyWeli
  refunds nothing; the app's own cancel sentence was corrected for that reason (B12.11). A search of
  `docs/` finds no record of this one.

  F1 and F2 are decision 421, answered on 2026-12-23: to be fixed in their own small PR, with its own
  short spec, written apart from this one. Neither was fixed when this spec was approved. **Since then:**
  both are fixed by [booking-notices-true-sentences.md](booking-notices-true-sentences.md), PR #1008,
  merged on 2026-12-23 at 19:24 UTC (`0ff91275`) [O: read on GitHub]. Whether production serves the new
  sentences was not read from here [U].
- **F3. Amounts in these texts have no thousands space** (« 7500 FCFA », `booking_notifier.dart:184-187`),
  where the app writes « 7 500 FCFA ».
- **F4. iPhone Duo screenshots** become required in April 2027 for a build made with the iOS 27.1 SDK or
  later (§2). Both apps; a frame of another shape.
- **F5. Play's half of lot B4** for the client app: phone screenshots, the icon, the banner, and the two
  scripts that are Pro's only (§9).
- **F6. The comment on `ALLOW_MOCK_RELEASE`** names « a store screenshot pass » as a use
  (`app_config.dart:35-42`). With decision 417 answered R1, the comment says something this project
  decided against, and should lose those words.
- **F7. [client-review-account.md](client-review-account.md) §12** says production's one public salon is
  « test », in Adjamé (read 2026-12-03). On 2026-12-23 it is « Malia Hair », in Bingerville. A dated
  statement, not a defect.
- **F8. « À la une » and « Près de vous » read the same list** (§3). Known in the code as a later slice;
  it is why frame 01 has a floor.

---

## 17. Open questions

No question of this spec is open. The point put to the owner with the shoot's overview, frame 06 as
shot with its map dim behind the sheet, was answered the same day: « Approve the set » (§0). The seven of 2026-12-24 (decisions 423 to 429) and the five of
2026-12-23 are answered. The wording of decision 429's sentence (§19.7) was approved on 2026-12-26
(« Approve the sentence ») and is written into the listing's forms. The two covers that were still
to pick were picked on 2026-12-24 (§19.5). One point of that pick was shown to the owner the same hour:
a printed leaf on the bottle of the nail photograph; the dry run looks at it at the cover's size. It is kept, with the two other pictures of §0 and the word « WhatsApp », on the owner's « I approve » of 2026-12-25. Decision 164 (how many salons, and where, before the app is submitted) is
still open and is not this spec's. §12 and §19.9 list what only the dry run and the shoot can settle.

---

## 18. As built (2026-12-23): where the code differs from this spec

The code of §14 step 2 was built on 2026-12-23, after the approval. This section is the record of what
was built that the sections above do not say, or say differently. Where the two disagree, this section
is the later one. No screenshot of the app was taken to build it: every image below is synthetic.

### 18.1 What was built

| File | What it is |
|---|---|
| `tool/app_store_screenshots/compose.py` | the prefix read from the screens file; two frames made from the same capture refused. `frame()`, `tokens()` and the layout are untouched |
| `tool/app_store_screenshots/screens-client.json` | frames 01 to 06: `client-01-accueil`, `client-02-salon`, `client-03-reserver`, `client-04-mes-rendez-vous`, `client-05-rendez-vous`, `client-06-carte` |
| `tool/app_store_screenshots/check_frames.py`, `swift/ReadText.swift` | G4 |
| `tool/app_store_screenshots/tests/` | G3, the tests of G4, and `mutations.py` |
| `mobile/test/infra/app_store_screenshots_client_test.dart` | G1 |

MyWeli Pro's set was composed twice from the same eight synthetic captures, with the composer as it was
at `837b3480` and with the new one: 17 files, the same names, the same SHA-256 [O]. The App Preview
tool's tests that load the composer pass (`tests.test_brand`, `tests.test_frames`, 43 tests) [O].

### 18.2 Where it differs

1. **G4 reads each capture as well as each composed frame.** §11 said « each composed frame ». A composed
   frame shows its capture at about three quarters of its size, under rounded corners, and the reader
   missed things there that it read on the capture (§18.3). Each capture is read as the composer will use
   it, with its masks painted. Step 12 of §10.5 has the command.
2. **G4 has a control.** On a composed frame the reader must read the frame's own caption. A reader that
   cannot read the words we put there ourselves proves nothing by finding nothing else. On a capture,
   the control is the clock and the labels.
3. **G4's list is longer than §11's.** A phone number in the local form, with or without spaces
   (`07 00 00 01 01`, `0700000101`): the app itself prints a number as `+225 07 00 00 01 01`
   (`m/core/utils/formatters.dart:74`), but a salon may write one in its own text; « Une nouvelle version est disponible », the update line; « Voir
   les salons autour de vous », the map's question about the position, because §5.1 wants frame 06
   without it. And the sample and seed names are **seven**, not eight: four samples and four seeds, with
   « Beauté Divine » in both.
4. **The screens file has three more keys** than §9 named: `prefix`, `always` (the clock) and `never`
   (what G4 looks for). The composer reads `prefix` only.
5. **Twin captures are compared on pixels,** not as files (§11, G2). The simulator's file and a re-saved
   copy of it have different bytes and the same picture.
6. **G1 holds more than §11 listed.** The captions of the file are the table of §6, word for word: **§6
   is now read by a test, so a caption is changed in both places or the test is red.** Each capture is
   named after its frame. The list of what is never in frame is written a second time in the test, so a
   line deleted from the file is seen; each of its lines that is the app's own wording is still in the
   file named; every sample salon (`m/services/mock/mock_data.dart`) and every salon the development
   server seeds (`be/providers_repository.dart`) is on it; the two phone patterns find six numbers and
   leave prices, dates and slot times alone.
7. **G3 covers each of the composer's sixteen refusals,** not only the prefix. Fourteen were there
   before, and had no test.
8. **Not built:** frames 07 to 10 (they wait, §5.3), and anything for Google Play (§16, F5).

### 18.3 The trial of the frame reader, and what it missed

Tried on 2026-12-23 on this Mac (macOS 26.6.2, Xcode 27.0), on synthetic captures with every string of
the list planted. `tests/test_reader.py` is the part of the trial that is kept and run again.

**What it found [O].** On the capture: every string of the list and both forms of phone number, set as
the smallest of the app's text styles (11 px in `m/core/theme/text_styles.dart`, drawn 33 px on the
capture, in `textTertiary` on `background`);
and, in harder places, white text over a salon's photo, text of 24 px, faint text (`#D0D0D0`), white and
grey text on black, and text towards the card's bottom corners. On the composed frames, in both sizes:
every string at body size (14 px), and their own captions. A set with nothing wrong is green on all 18
images; a set with one phone number planted in one capture, or with two captures swapped, is red.

**What it missed [O]. Each is the reason for a choice above, or stays a limit:**

| Missed | Where | What was done |
|---|---|---|
| « Réessayer » at the app's smallest size | composed frame, the 6.3-inch size only | the captures are read too (§18.2, 1) |
| text of 18 px and of 24 px | composed frame, one size each | the same. Both are smaller than anything the app draws |
| « Beauté Divine », white, over a photo | composed frame, the 6.9-inch size only | the same |
| text under the card's rounded bottom corners | composed frame, one size or both | the same |
| the final full stop of a caption, the space before « : » | composed frame, one size and not the other | strings are compared on their words, not on their punctuation |
| the space in « API KEY REQUIRED », grey on black at 28 px (read « APIKEY REQUIRED ») | **the capture** | a space dropped inside a string is forgiven |
| one letter of « Barber King » near the bottom-right corner (read « Barber Kino ») | **the capture** | **nothing: a string read with a wrong letter is not found.** The check does not guess at near-misses. For a sample salon, G5 (§10.3 step 3) is the guard that does not depend on reading |

**Not tried [U]:** a real capture of the app, since none may be taken before the shoot; a salon's real
photo; a face or a logo, which text recognition never reads. The reader's answers can change with the
system's version: the trial is run again on the day, on the machine of the shoot.

### 18.4 Each guard, seen red

`python3 tool/app_store_screenshots/tests/mutations.py` breaks one thing at a time on a committed tree
and requires the test named beside it to fail, by name. They cover the sixteen refusals of the composer,
each rule of `check_frames.py`, the real reader from end to end, and each test of G1, including the
other end of each comparison: the spec's §6, the listing's description, the app's own labels, the sample
and seed lists.

- **First run, on `7202891f`: 77 of 79 watched red** [O]. The two that stayed green were worth the run.
  One mutation was not a defect: the caption chosen still fitted at full size. The other showed a test
  passing for another reason than its name: an accent the reader drops is also forgiven as a dropped
  space, so the rule that removes accents was never exercised. It matters the other way round, when the
  reader puts an accent the list does not have; a test now holds both directions.
- **Second run, on `611202eb`: 80 of 80 watched red** [O].
- **Third run, on `12d7685e`,** the head that first held this section: 80 of 80 [O].

These are the ids the three commits of PR #1010 had before the branch was rebased onto `main`, after
the merges of PR #1008 (the server's sentences; none of the files read here) and of PR #1007. None of
them is in `main`'s history.

- **Fourth run, on `4bcac2a8`,** the rebased head that was merged: 80 of 80, the working tree clean
  after it [O]. `main`'s tree after the merge is that head's tree [O: the two tree ids compared].

**Not watched, said plainly:** `check_frames.py`'s « cannot compile the text reader » (no file was found
that makes a correct source fail to compile); anything a picture holds that is not text. On a machine
that is not a Mac, the reader's tests are skipped and say so.

### 18.5 Where each guard runs

G1 runs in CI with the mobile suite (`flutter test`, `.github/workflows/ci.yml`) [O]. G3, G4 and the
mutation run are by hand: no workflow runs the Python tools [O], and G4 needs macOS. They are steps of
§10.5; until the shoot, nothing runs them on its own.

---

## 19. Route R3: salons invented for the shoot (decision 423 — approved by the owner on 2026-12-24; the photos of 19.5 answered the same day, the last two covers picked that day too)

**What changed.** On 2026-12-24 the owner said: « I think we can use the not real salons ». That is
route R3 of §4 for the first set, in place of R1. §4.2 asks that R3 gets its own section and the owner's
yes on it **before anything is made**: the salons, the source and licence of each photo, the name check.
This is that section. **The owner approved it the same day** (« yes approved »), except the photos'
source (19.5), which they answered later that day (« Go ahead »). The tool of 19.8 was then built and
tried (19.10), and the last two covers were picked, downloaded and recorded (19.5). The app was not
built or run, and nothing was shot.

It is R3 and not R2. The app's sample salons as they are stay refused (§4.2): their photos have no
recorded origin, and one is a screenshot of another app.

### 19.1 What R3 is, and what it does not do

- A copy of MyWeli's server runs on this Mac, in its development mode, with a database of its own. Six
  salons invented for the shoot are created in it through the same routes a salon uses. The client app,
  built from the commit of the build to be submitted, talks to that server.
- **Nothing is written in production:** no salon, no account, no booking. No salon is asked for
  anything, and nobody is told anything.
- **It makes the images ready earlier. It does not make the app ready to submit:** the submission still
  waits for public salons (decisions 51 and 164) and for one salon's yes to the review (decision 302).
- **What it costs, said once** (§4.1, R3): the images show salons nobody can book. The person who
  installs the app finds production's real list, one salon when it was read on 2026-12-23. 19.7 says how
  the set stays honest about that.
- R1 is not dropped. When public salons exist and agree, a later version's set can be shot as §10 says.

### 19.2 What stays as approved, and what changes

| | Under R3 |
|---|---|
| The six frames, their order, their paths and states (§5.1), their captions (decision 419, §6), the frame, both sizes, the file names | unchanged |
| No phone number in any frame; no real client's review (decision 420) | unchanged. There is no real person at all: 19.3 and 19.4 |
| No deposit frame in the first set (decision 418) | unchanged (decision 427, approved 2026-12-24) |
| Everything of §7 | unchanged. The sample and seeded salons stay forbidden: the local server holds four of them at its first start (19.6 step 3) |
| The floors of §5.2 | met by construction: six salons with a cover photo, six pins |
| The salon's yes (§10.2) | not needed: no real salon is in frame |
| The build (§10.3) | the same commit rule; the server's address is this Mac's |
| Who signs in (§10.4 step 6) | the assistant, with an account that exists only in the local database (19.6 step 7). The review account is not used, and its code is still never read or typed |
| The bookings and their cancellation (§10.4 steps 7 and 9) | local. No salon is warned, because none exists |
| Composing, the frame reader, the checksums, the owner's sign-off on the overview, the upload on the owner's yes and its read-back (§10.5) | unchanged |

### 19.3 The six salons (decision 424 — approved 2026-12-24, no name struck)

One for each chip of « Accueil », and three in one commune so that « Près de vous » is not a single card
if the commune pill filters [U: its default was not seen on a device].

| # | Name | Chip | Commune | Services, with the prices proposed (FCFA) | In the set |
|---|---|---|---|---|---|
| 1 | **Maison Nala** | Coiffure | Marcory (« Zone 4, Marcory ») | Coupe femme 10 000 · Coupe homme 5 000 · Brushing 7 000 · Tresses 15 000–25 000 · Soin Capillaire 8 000 | first card of 01; frames 02, 03 and 05; the « Confirmé » booking of 04 |
| 2 | **Atelier Tilé** | Coiffure | Cocody | Tresses 12 000–30 000 · Tissage 10 000 · Coiffure enfant 5 000 | 01, 06 |
| 3 | **Barbier Mivo** | Barbier | Plateau | Coupe homme 3 000 · Barbe 2 000 · Coupe + barbe 4 500 | 01, 06 |
| 4 | **Onglerie Zaïa** | Onglerie | Treichville | Manucure 5 000 · Vernis semi-permanent 8 000 · Pédicure 7 000 | the « En attente » booking of 04; 06 |
| 5 | **Institut Kéwa** | Spa | Cocody | Soin du visage 15 000 · Gommage corps 12 000 · Épilation jambes 8 000 | 01 (« Près de vous »), 06 |
| 6 | **Studio Yafa** | Massage | Cocody | Massage relaxant 60 min 20 000 · Massage du dos 30 min 12 000 · Massage aux pierres chaudes 25 000 | 06 |

- **« Maison Nala » is the invented salon of MyWeli Pro's set,** with the address and the five services
  that set already shows ([pro-app-store-screenshots.md](pro-app-store-screenshots.md) §6a) [O]. The two
  apps then tell one story. Its prices are the ones MyWeli Pro's store images show, in the frame « Vos
  prestations » (read on 2026-12-24 in the marketing folder's copy of that set) [O]. **Two were corrected
  after the owner's approval, to match:** Coupe homme 5 000 (the table said 3 000) and Brushing 7 000
  (it said 5 000). The owner is told with this change.
  The production demo salon itself is not touched or read: this is a second, local salon of the same
  name.
- **The name check.** One web search for each of the six names with « Abidjan », on 2026-12-24: no
  business of that name was found [O]. A search of that kind does not see a salon that lives only on
  Facebook, Instagram or Maps [U]. The owner knows the city: question 424 asked them to strike any name
  that is a real business, and they struck none (2026-12-24). No trademark register was searched [U].
- **Every other detail is invented and plain:** a description of one sentence, opening hours from
  Monday to Saturday, 9:00 to 18:00, a pin inside the commune, an address that names a quarter and no
  street number.
- **Phone numbers.** The server asks every salon for one (`backend/routes/auth/provider/register.dart`)
  and only checks its length, ten digits after « +225 » (`be/validators.dart:7-22`) [O]. The six are
  `+225 00 00 00 01 01` to `06`. Ivorian mobile numbers begin with 01, 05 or 07 and fixed lines with 21,
  25 or 27, so a number beginning with 00 should belong to nobody [I: the regulator's numbering plan was
  not read]. None is ever in frame (frame 02 stops above « Contact »; the frame reader reports any phone
  number), and « Appeler » is never tapped.
- **The team.** Maison Nala gets two team members, first names « Aminata » and « Ismaël », without a
  photo, so that « Spécialiste » exists on frame 03, which stays on « Pas de préférence ». They are
  invented too, so nothing is at stake if a frame shows one. The five other salons get none; the server
  does not ask for a team (`be/salon_provisioning_service.dart:188-224`) [O].

### 19.4 What is not invented (decision 426 — approved 2026-12-24)

- **No rating and no review.** Every salon shows « Nouveau », and its page « Pas encore d’avis. », as a
  new salon does in production. An invented « 4,8 (89 avis) » is the thing §4.1 called a false offer,
  and it is what the four seeded salons carry.
- **No « Vérifié » badge:** none of the six goes through the identity check.
- **No deposit:** none of the six asks for one (decision 427, approved 2026-12-24).

### 19.5 The photos (decision 425 — answered on 2026-12-24: « Go ahead »; the last two covers picked the same day)

**How many are in frame: six.** Every screen of the set draws a salon's first photo, its cover: the
cards of « Accueil » (`m/widgets/provider/provider_card.dart:193-195`), the top of the salon's page
(`m/screens/providers/provider_detail_screen.dart:229-236`), the map's sheet
(`m/screens/map/map_screen.dart:479-481`), the bookings (`m/widgets/booking/appointment_card.dart:74-75`)
[O]. The strip « Photos » of the salon's page sits below « Contact »
(`m/screens/providers/provider_detail_screen.dart:893`) [O], and frame 02 stops above « Équipe ». So the
set shows one picture for each salon, at most.

**How many the server asks: eighteen.** It publishes a salon only with three photos or more
(`be/salon_provisioning_service.dart:214-215`) [O]. The twelve that are not covers are never
photographed. *Proposed:* they are plain images made on this Mac, with no picture in them. If a later
frame shows the strip « Photos », they are replaced first.

No team photo, no before/after pair. Maison Nala's logo exists and was drawn for the demo
(`docs/design/assets/demo-salon/maison-nala-logo.png`) [O]; the five others have none.

**The pictures of the earlier sample salons** (the owner's answer of 2026-12-24). They are the four
files of `mobile/assets/images/providers/`, in the repository since its first commit (`75a28d88`,
2026-06-20) and still shipped in the app for its sample mode [O]. Looked at on 2026-12-24; what kind of
picture each one is, is a reading of the picture [I]:

| File | Size | What it shows |
|---|---|---|
| `beaute_divine_photo.png` | 735 × 674 | a screenshot of a phone's screen: a back arrow, a « ••• » menu and a round search button with brackets are on the picture [O]. It cannot be a cover as it is |
| `salon_excellence_photo.png` | 720 × 1080 | what looks like a photograph of a real salon's room |
| `spa_relax_photo.png` | 864 × 1080 | what looks like a designer's computer drawing of a treatment room |
| `barber_shop_pro_photo.png` | 680 × 1080 | what looks like a designer's computer drawing of a salon |

- **Nothing records where they come from:** no note in the commit, in the code or in the documents, and
  no source field inside the files [O]. That they were free to use is the owner's recollection; it
  cannot be checked from here [U].
- **Where the screenshot was taken.** The owner says it was taken earlier from MyWeli's own app
  (2026-12-24). That could not be confirmed. No screen of the apps draws a search button with brackets,
  in the first commit or today: no such icon is in the code or among the image files [O]. The early
  prototype's screenshots of January 2026, kept in the marketing folder, show no such screen [O]. The
  sessions kept on this Mac begin on 2026-07-26, after the file, so none shows how it was made [O].
  Whichever app it was, the buttons are part of the picture, and the photograph under them has no
  recorded source.
- **If one is a real salon's room,** it would stand in the store as the picture of an invented salon:
  the thing 19.7 says this set does not do.
- **Three pictures at most for six covers.** Frame 01 alone needs four salons with a cover (§5.2).
- **They are small:** 680 to 864 px wide, where a cover fills the screen's width, 960 px in the composed
  frame (`tool/app_store_screenshots/compose.py`, `card_w`) [O]. They would be enlarged.

**More pictures, searched for on 2026-12-24** (the owner: « search if we have more pictures »).

- **The repository,** every branch and tag: no other picture of a salon was ever added [O].
- **The marketing folder** (`~/Desktop/MyWeli Marketing`): copies of the same four files; two pictures
  made by an image generator for the reels, each with a person's face, with a note of how they were
  made kept beside them [O]; screenshots.
- **Downloads:** six photographs downloaded from Unsplash, three on 2026-08-26 and three on 2026-10-19.
  Unsplash names a file by its author and the photo's id, so each one's page was found and read
  (2026-12-24, by a subagent of this session, not opened again by hand) [O]. Five fit a salon; the sixth
  is a notebook and a pen.

| File in `~/Downloads` (its SHA-256 begins) | Size | Author, page, published | Licence line on the page | What it shows | Cover of |
|---|---|---|---|---|---|
| `benyamin-bohlouli-vSZbEjCSDRw-unsplash.jpg` (`3bc39e06eabfd299`) | 5472 × 3649 | Benyamin Bohlouli, `unsplash.com/photos/vSZbEjCSDRw`, 2021-10-08 | « Free to use under the Unsplash License » | a salon's room: mirrors, tables, chairs; nobody in it, no brand in view | Maison Nala |
| `mohamed-b-O1W2ZYGxFPA-unsplash.jpg` (`3792ce14ca351dcd`) | 1920 × 2400 | Mohamed B., `unsplash.com/photos/O1W2ZYGxFPA`, 2025-09-14 | the same | two hands braiding hair, close; no face | Atelier Tilé |
| `salah-regouane-MRCdF3qUbp0-unsplash.jpg` (`f884c243ec2fa4b8`) | 1920 × 2880 | Salah Regouane, `unsplash.com/photos/MRCdF3qUbp0`, 2021-10-26 | the same | a barber's hands and clipper at a client's hairline; the side of the head in shadow, no face that can be recognised [I] | Barbier Mivo |
| `daniel-W2IZ8ZA4w7I-unsplash.jpg` (`034c3a1418a8e806`) | 3587 × 5380 | Daniel, `unsplash.com/photos/W2IZ8ZA4w7I`, 2023-09-24 | the same | shelves of care products and plants; small printed labels on the boxes | Institut Kéwa, if no label can be read at the cover's size [U] |
| `giorgio-trovato-gI9rvJK61L8-unsplash.jpg` (`80c8e1a474d81d3b`) | 5760 × 3840 | Giorgio Trovato, `unsplash.com/photos/gI9rvJK61L8`, 2021-07-15 | the same | care products out of focus, salon chairs in a round mirror; nobody, no label readable | a spare, or Institut Kéwa |

- **Also in Downloads, and not for covers:** three portraits of a client in a salon made by an image
  generator, a face each, with no note of how each was made; two drawings of a café, for another
  project.
- **Nothing by name** on the Desktop, in Documents, in Pictures or in iCloud Drive [O].
- **Not searched:** the Photos library, the phone, the online accounts (Canva, the image generators),
  and production's storage, where Maison Nala's own photos are. The search in Downloads was by file
  name: its 482 pictures were not opened one by one, so a salon's picture saved under a camera's name
  would not be seen [U].

**What this changes.** The owner's recollection holds for these five: they are free to use, and the
source of each can be shown. Four salons have a cover. Two have none yet: Onglerie Zaïa (nails) and
Studio Yafa (massage).

- Two of the five show a person's hands, and one of those the side of a client's head, in shadow:
  nobody who can be recognised [I]. The licence says nothing about people.
- The two tall pictures are cut by the app to the cover's shape, from their middle (`BoxFit.cover`,
  `m/widgets/provider/provider_card.dart:193-198`) [O]. How they look there is [U] until seen.

So the four sample files are left aside, and the covers come from free-licence pictures whose page can
be shown: the five above, and two to find the same way.

**Where the six can come from.**

| Source | For | Against |
|---|---|---|
| **(c) Free-licence pictures of a salon's room or work, with no face in them,** from a site that publishes its licence | the owner's idea; it costs nothing; each picture's page names its author and can be written down. Unsplash's and Pexels' licence pages, read on 2026-12-24 by a subagent of this session and not opened again by hand [O]: free for commercial use, no permission and no credit needed | neither licence speaks of a logo, a brand or a private place seen in a picture: the six are chosen with none in view. Pexels forbids using a picture as part of a business name or a trade mark; a cover is not one [I]. The same picture can be on someone else's page. Unsplash's paid collection, « Unsplash+ », is under another licence, not read: it is left out |
| (a) Made for the shoot by an image generator, with no recognisable face: interiors, hands, hair seen from behind, tools | no real person, place or business; the origin of each file is known and can be written down the day it is made; ready in a day | they are not photographs of anything; a generated picture can look generated, so each is looked at before it is kept; the generator's terms on commercial use were not read [U]; it spends credits on the owner's account |
| (b) Photographs the owner holds the rights to: their own, or a photographer's, with a written licence | the most natural pictures | slower; any person in them is real and must agree (2.3.9) |
| The four sample files, or Maison Nala's present photos | already there | no recorded source. Maison Nala's are « found online »; the licence is the owner's statement and the source of each is still owed ([pro-app-store-screenshots.md](pro-app-store-screenshots.md) §6, « Photos ») [O] |

*Recommended now: (c).* The five pictures already in Downloads, as the table above assigns them, and
two more from Unsplash for the nail salon and the massage studio, landscape and 1,600 px wide or more.
The assistant brings a short list with each picture's address; the owner picks; each file is downloaded
on the owner's yes. On the owner's yes too, the five are copied from Downloads into the shoot's folder;
until then nothing is moved. The licence page is read again that day. (a), the first recommendation,
stays the other way.

**Answered on 2026-12-24.** Asked « Go ahead with these five pictures? », the owner answered:
« Go ahead ». What those words covered was written to them with the question: the five are copied
from Downloads into the shoot's folder; a short list comes for the two missing covers; the tool of
19.8 is built, as its own PR; the download of the two picks, the dry run and the shoot each still
wait.

- **The five were copied the same day** into the marketing folder, `02 Store visuals (App Store &
  Play)/App Store - Client/Shoot photos (invented salons)/`. Each copy was compared with its original
  byte for byte; the originals stay in Downloads [O]. A note of where each comes from is beside them.
  Five rows were added to that folder's index, and a copy of the index as it was is kept beside it
  [O]. The index's own note of how many files the folder holds was not brought up to date.
- **What is recorded of each** is `tool/app_store_screenshots/shoot/photos.json`: the file's name, its
  SHA-256, its size, the author, the page, the licence line the page showed and the day it was read,
  where the file was found, what it shows, and the salon it is the cover of. Four are covers; the
  fifth (Giorgio Trovato's) is the spare, and is given to no salon.
- **Where the file was found, and no more.** Each is in Downloads under the name Unsplash gives a
  download, with a file date of 2026-08-26 or 2026-10-19 [O]. Who downloaded it, and from which page,
  is not recorded anywhere. That each file is the photograph of the page named rests on its name, which
  carries the page's id [I]; the checksum says only that the file has not changed since.
- **The twelve plain images were not named in that question.** They are « Proposed » above, and the
  recommendation the question rested on names them (BACKLOG, decision 425); the owner's two words do
  not. The tool makes them: one flat colour, `#E8E2DA`, 1600 × 1200, recorded in the manifest. They
  are never in frame. The owner is told with this change; a « no » costs one entry of the manifest and
  another source for twelve files.
- **The owner's offer, the same hour:** « if you want we can also generate more pictures on chat gpt,
  you just give me the prompts and I generate them ». So source (a) is open again for the two covers
  that are missing, with the owner making the pictures. The manifest takes either kind: a photograph
  with its author, its page, the licence line and the day it was read; or a generated picture with the
  tool, the whole prompt and the day it was made. Without one or the other the tool has no source for
  the file and stops (19.10).

**The two covers that were still to pick** (Onglerie Zaïa, Studio Yafa), as put to the owner: for
each, a free-licence photograph or a picture the owner generates. The pick is further down (« Picked on
2026-12-24 »).

| Salon | Free-licence photograph, first choice | Second | Or generated |
|---|---|---|---|
| **Onglerie Zaïa** | `unsplash.com/photos/DzMmp0uewcg`, Iwaria Inc., 2022-06-20: two dark-skinned hands, one painting the other's nails with a pale polish, on white; no face; the bottle in hand shows no brand at the page's size [I] | `unsplash.com/photos/GV6HYWXhmvE`, Roman Derrick Okello, 2023-03-02: a dark-skinned hand with pale pink nails resting on blue jeans; no face, no brand | the first prompt below |
| **Studio Yafa** | `unsplash.com/photos/SMwCQZWayj0`, engin akyurt, 2020-09-17: a therapist's dark-skinned hands placing black stones on a client's back, white orchids beside; no face. The client's skin is fair | `unsplash.com/photos/oAvwAKFiU7Q`, Jakub Klucký, 2025-04-22: an empty treatment room, a table with white linen, white shelves; nobody; small objects on the shelves, none readable at the page's size [I] | the second prompt below |

- Each of the four pages was opened by hand on 2026-12-24: the author, the date and the line « Free to
  use under the Unsplash License » are as written here [O]. Eight more were read by a subagent of this
  session and are in the session's hand-over note, not here.
- **Not checked at that point:** each picture at its full size, for a small brand or a printed word.
  That is done the day a file is downloaded, before it is kept: for the two picked, see « Picked on
  2026-12-24 » below. Whether the people whose hands or back are shown agreed
  to the photograph: the licence does not say [U].
- **The two prompts**, as given to the owner. If a picture made with one is kept, the manifest records
  the prompt that made it, word for word, the tool's name and the day.

  > *Onglerie Zaïa.* Photograph, landscape 3:2, of a manicure in a small, bright nail salon in Abidjan. Close view of two pairs of hands on a clean, pale table: a nail technician with dark brown skin paints the nails of a client with dark brown skin in a soft nude-pink polish. Behind them, softly out of focus, a few plain polish bottles with no label and a small white towel. Natural daylight from a window, warm neutral colours (cream, sand, soft terracotta). Realistic documentary style, natural skin texture, shallow depth of field. No face in the picture. No text, no letters, no logo, no brand name, no label on any bottle, no watermark, no phone, no screen. The hands are in the centre, with free space around them, so that the picture can be cropped to a wide strip or to a square.

  > *Studio Yafa.* Photograph, landscape 3:2, of a calm massage room in a small wellness studio in Abidjan. A massage table with folded cream towels, a small wooden side table with a plain bowl and two smooth dark stones, a green plant, a woven wall hanging, soft daylight through a linen curtain. Warm neutral colours (cream, sand, wood, soft terracotta). Nobody in the room. Realistic interior photograph, natural light, eye level, slightly wide lens. No people, no face. No text, no letters, no logo, no brand name, no label on any bottle, no watermark, no screen. The table is in the centre, with free space around it, so that the picture can be cropped to a wide strip or to a square.

- **What to look at before a generated picture is kept:** every hand (five fingers, nails where nails
  are), and any shape that reads as letters. What the generator's terms say about using its pictures
  in a store listing was not read [U]; the owner makes them on their own account.

**Picked on 2026-12-24.** Asked « Which do you want for the two missing covers? », the owner answered:
« Use the free photos ». Asked « Download the two first-choice photographs from Unsplash into the
shoot's folder? », with the two file names, their pages, and the note that their sizes were not known
before the download, the owner answered: « Download both ».

- **The two files.** `iwaria-inc-DzMmp0uewcg-unsplash.jpg` (Iwaria Inc., 5568 × 3712, 1,821,920 bytes)
  is the cover of Onglerie Zaïa. `engin-akyurt-SMwCQZWayj0-unsplash.jpg` (engin akyurt, 5622 × 3748,
  4,105,022 bytes) is the cover of Studio Yafa. Each one's page was read again at the download and says
  « Free to use under the Unsplash License » [O]. Their checksums are in the manifest. Copies are in
  the shoot's folder, with the note of where each comes from and two rows in that folder's index [O].
- **How they were downloaded.** Unsplash's download address answers a script with a page that checks
  the browser (« Checking your browser before accessing unsplash.com »), and not with the photograph
  [O]. That check was not worked around: the two small pages it sent were deleted, and each photograph
  was downloaded with the site's own « Download free » button, in the browser on this Mac. They arrived
  in Downloads under the names Unsplash gives, and were copied from there; the originals stay in
  Downloads [O].
- **Looked at, at full size, before being kept** [O]:
  - *The nail photograph.* No face. The bottle in hand carries a printed black leaf and, under it, the
    tops of a few letters that the thumb hides: no word reads, and whose mark it is is not known [U].
    The other nails wear an older olive polish, and flakes of it lie on the table: at full size the
    picture is less neat than at the page's. The owner was shown the picture, and the bottle at full
    size, the same hour. It is kept as the cover on the footing of Institut Kéwa's: looked at at the
    cover's size during the dry run; if the leaf reads as a brand there, or if the owner prefers, the
    second choice of the table above takes its place. *Looked at on 2026-12-25 (19.11): a leaf shape,
    mostly behind the thumb, and no word. The owner's keep or swap is still open.*
  - *The massage photograph.* No brand and no printed word: the therapist's shirt is plain, and so is
    the linen. No face: the client's head is turned away, under a white flower. The client's skin is
    fair, as said to the owner before the pick.
- **What it changes.** Every salon has its cover, and the manifest names none as missing.
  `seed.py check` says « 6 salons and 7 pictures: nothing to say »; `seed.py photos` took the seven
  real files, each compared with its recorded bytes, and made the twelve plain images [O]. The seventh
  picture is the spare. Nothing was served to an app: that is the dry run's.
- **Still not checked** [U]: whether the people whose hands or back are shown agreed to the
  photograph. The licence does not say.
- **After the dry run of 2026-12-25** (19.11) [O]: Maison Nala's cover holds a small written card that
  this section did not notice; Institut Kéwa's labels read at the cover's size, on a page that is in
  none of the six frames; the nail photograph's leaf carries no word. Each is put to the owner (§0),
  the manifest says what was seen, and no picture is changed.

**The record, whatever the source.** A manifest in the repository names every file with its SHA-256, its
source, the date, and either the tool and the full prompt, or the author, the page's address, the
licence and the day its page was read. The twelve plain images are named in it as made on this Mac.
The files themselves stay out of the repository, in the marketing folder. The seeding tool refuses a
photo whose checksum is not in the manifest.

**How they reach the app.** With no storage configured, the development server accepts any address for
a photo (`be/storage/storage_service.dart:143-157`) [O], and nothing can be uploaded to it. A file server
on this Mac, bound to this Mac only, serves the folder, and each salon's photos are given by address.
That the app draws them like any other photo is [I] until seen.

### 19.6 The local server, the build and the shoot

Each step is local. The only ones that reach outside this Mac are named at the end.

1. **A database of its own:** Postgres in Docker on its own port, as the README's local recipe does
   (`backend/README.md`, « Running the funnel e2e locally ») [O]. Ports are checked free first: other
   sessions share this Mac.
2. **The server in development mode, listening on this Mac only,** with a local admin and none of
   production's keys. In that mode e-mail, SMS and push only write to the log
   (`be/dependencies.dart:505-516`, `:1335`, `:1405`) [O]: nothing is sent to anyone.
   **Found on 2026-12-24, when the tool was tried:** built as the README says (`dart_frog build`), the
   server listens on every network interface (`backend/build/bin/server.dart`,
   `InternetAddress.anyIPv6`; seen with `lsof`: `*:8911`) [O], and that generated file reads no setting
   for it [O]. A development server returns the sign-in code to whoever asks for one, so any device on
   the same network could have signed in as any salon's owner or any client; the admin has a password.
   A server stood that way for about two minutes that day, holding the four sample salons and nothing
   else; nothing was written to it [O]. So, before the server is started, that one line of the
   generated, git-ignored file is changed to `InternetAddress.loopbackIPv4`. The server's source is not
   touched. And the seeding tool refuses a server that answers on any of this Mac's network addresses,
   however it was started (19.10).
3. **The four seeded salons are hidden first.** A development server inserts « Beauté Divine »,
   « Élégance Coiffure », « Barber King » and « Nails & Co », with invented ratings, into an empty
   database (`be/dependencies.dart:1660-1668`, `be/db/migrations.dart:1774-1790`) [O]. They are suspended
   through the admin route (`backend/routes/admin/providers/[id]/suspend.dart`), which takes them out of
   the list (`be/db/postgres_providers_repository.dart:107`) [O]. All four are already in the frame
   reader's list. The tool knows them by their ids, `provider1` to `provider4`; a salon in the list
   that is neither one of those nor one of the six stops it before anyone signs in.
4. **The six salons are created by a seeding tool** (19.8), through the routes a salon and an admin use:
   register, profile and pin, services, photos, opening hours, publish, then the admin's approval. The
   tool refuses any address that is not this Mac's, and refuses a server that does not say it is in
   development mode.
5. **The order of « Accueil ».** The list is sorted on « featured », then rating, then id
   (`be/db/postgres_providers_repository.dart:68`) [O]. With no rating, the three first are set with the
   admin's « feature » route (`backend/routes/admin/providers/[id]/feature.dart`): Maison Nala, Atelier
   Tilé, Barbier Mivo.
6. **The build:** a debug build of the client app from the commit of the build to be submitted (§10.1
   step 3), with `USE_API_BACKEND=true`, the local server's address as `API_BASE_URL`, and
   `CARTO_BASEMAPS_KEY` (decision 428: read on the day, on the owner's word), each written out on the command line. A debug build does not
   show « BUILD MISCONFIGURED » for a local address (`m/core/config/app_config.dart:57-67`), and the
   « debug » ribbon is off (`m/main.dart:205`) [O].
7. **Prove where the app reads.** The names on « Accueil » are the six, and `GET /providers` on the local
   server returns exactly those six. The control: the local server is stopped, and « Accueil » shows its
   error state; started again, the six come back. This replaces §10.3 step 3.
8. **Frames 01, 02, 03 and 06, signed out,** as §10.4 step 5. *Corrected on 2026-12-25 (19.11):* the
   app is launched once before the first capture. A sign-in left on the simulator by an earlier build
   or run is refused by a new server, and the first launch then shows « Votre session a expiré.
   Reconnectez-vous. » once. *Since 2026-12-25 the reader refuses that line too (19.12); this step
   stays.* For frame 03, a ticked service opens « Spécialiste » by itself: a second
   service means opening « Services » again; once a time is chosen, the screen is scrolled back to its
   top.
9. **The assistant signs in** with an e-mail address that exists only in the local database, in the
   `.test` domain. In development mode the server returns the code and the sign-in screen prints it,
   « Code (dev) : … » (`be/boot_config.dart:246`, `m/screens/auth/login_screen.dart:490-493`) [O]. No
   capture is taken on that screen; the frame reader refuses « Code (dev) » and « Bienvenue ».
   *Corrected on 2026-12-25 (19.11):* a new account is then asked for a phone number, and the screen
   says the sign-in is cancelled without one. An invented number of the salons' family is given,
   `+225 00 00 00 02 01`;
   no capture is taken on that screen either, and the frame reader reports any phone number.
10. **Two bookings, made in the app:** one at Maison Nala, one at Onglerie Zaïa, both on a later weekday
    at 9:00 or after. The notifications sheet is answered « Plus tard ». Maison Nala's is accepted with
    the salon's own session (`backend/routes/appointments/[id]/accept.dart`); MyWeli Pro is not needed,
    since it is not in frame. The tool does it, `seed.py accept --salon maison-nala`, and only when
    exactly one booking waits there. *Seen on 2026-12-25 (19.11):* a page « Confirmer la réservation »
    comes before each booking is made, and the notifications sheet came once.
11. **Frames 04 and 05,** then §10.4 step 10 for every capture, and §10.5 as written. Frame 05 is the
    « Confirmé » booking, Maison Nala's: the frame reader knows it by the salon's address (19.11).
12. **After:** the server and the file server are stopped. The local database is removed on the owner's
    yes; it holds nothing but the shoot.

**What still leaves this Mac during the shoot.**

- The map's tiles come from CARTO, with MyWeli's key (decision 428). Without it frame 06 reads « API KEY
  REQUIRED ».
- With `USE_API_BACKEND=true` the app starts Firebase with the real project's settings
  (`m/core/push/firebase_bootstrap.dart:24-31`) [O]. « Plus tard » means no push token is asked for [I].
  Nothing of it reaches MyWeli's server or database.
- The legal links open `myweli.com`. None is tapped.

### 19.7 Against Guideline 2.3, again

- **2.3.1.** The captions claim features and never a catalogue (§6). No rating, review or badge is
  invented (19.4). Six salons, one for each chip, is the smallest set that fills the screens; it is not
  a claim about how many salons MyWeli has [I].
- **2.3.9.** Apple asks for fictional account data in screenshots. Here the salons are fictional too,
  and no real person or business is shown.
- **The reviewer.** They open the app and find production's list, not these six. *Approved on 2026-12-24
  (decision 429):* one sentence in the review notes saying that the screenshots show demonstration
  salons. It costs nothing and removes the surprise. No Apple text read on 2026-12-23 requires it [O].
  *Wording proposed to the owner on 2026-12-24:* a block « SCREENSHOTS » in the notes, « The
  screenshots on the store page show demonstration salons made for them. The salons you will find in
  the app are real. » The second sentence is true only once public salons exist, which the
  submission waits for anyway (decision 164).
  ✅ **Approved on 2026-12-26.** Shown the sentence again and asked « Do you approve this sentence for
  the review notes (decision 429)? », with « Change the wording » as the other choice, the owner
  answered **« Approve the sentence »**. *Written the same day* into
  [app-store-forms-client.md](app-store-forms-client.md) §6, after the section on what is visible
  signed out. The notes weigh 2 979 bytes of 4 000 (2 845 before: the block adds 134, not the 150
  estimated). §6 of the forms gains a fourth thing to read before pasting: the block is true only if
  the frames uploaded are the invented salons' and the app's salons are real public ones. Nothing is
  pasted into App Store Connect.
  *The guard.* The forms' test (`mobile/test/infra/app_store_forms_client_test.dart`, in CI) reads
  the salons each frame names in `screens-client.json` and the invented salons of
  `shoot/salons.json`. While the frames name invented salons, the block must be in the pasted notes
  exactly once, as a paragraph of its own, word for word. The day the frames are shot on other
  salons (route R1), the block must be gone: left there, it would tell the reviewer something false.
  Frames that mix the two are refused.
  *Seen red on the commit, eighteen faults, each undone after:* the block taken out; its heading
  misspelled, or lengthened; « demonstration » reworded; « are real » reworded; a sentence added to
  it; its second sentence dropped; the block written twice, in a row or apart; the block moved
  under the pasted text; its heading joined to the paragraph above; every frame naming another
  salon with the block left there, as it is, reworded, or without its heading; one frame naming
  another salon; no frame naming a salon; a salon renamed in the invented salons' file only; that
  file's list renamed. *And one control seen green:* every frame naming another salon **and** the
  block gone, which is the world of route R1.
  *The first run found the test itself wrong.* Written to match the block from blank line to blank
  line, it stayed green with the block written twice in a row: the two share the blank line between
  them, and were counted as one. The heading is now counted on its own, and every fault was run
  again on the corrected test.
  *What the guard cannot see:* the images that are in App Store Connect, which are uploaded by hand;
  a frame that names no salon (05 and 06 today); whether the app's salons are real ones on the day
  of the submission (decision 164). The fourth point of the forms' §6 is the hand check for those.
- **What R3 does not answer:** whether a store page whose images show six salons, for an app that opens
  on one, reads as fair to the person who installs it. That is the owner's call, and it is the reason
  R1 stays the plan for a later version.

### 19.8 What is built next, on the owner's word, in one PR

**Built on 2026-12-24,** on the owner's « Go ahead » (19.10 says what, and where it differs from the
list below). One line of it was not built that day: the sentence of decision 429, whose wording waited for
the owner. It was approved and written on 2026-12-26 (19.7).

Nothing in the app and nothing in the server changes.

- `tool/app_store_screenshots/shoot/salons.json`: the six salons, as approved.
- `tool/app_store_screenshots/shoot/photos.json`: the manifest of 19.5.
- `tool/app_store_screenshots/shoot/seed.py`: the seeding tool of 19.6, with its tests.
- The sentence of decision 429 in the review notes of
  [app-store-forms-client.md](app-store-forms-client.md), its wording shown to the owner first.
  *Written on 2026-12-26 (19.7).*
- `screens-client.json`: the salon's name on each frame that shows one (« Maison Nala » on 02 and 05).
- **Guards, each to be seen red before it counts** (§11's rule):
  - G1, in CI: none of the six names is on the forbidden list; each salon has what the server's go-live
    gate asks; each commune is one the server knows; each phone number is one of the six of 19.3.
  - G3, by hand: the seeding tool refuses an address that is not this Mac's, a server that is not in
    development mode, and a photo that is not in the manifest.
  - G4, by hand: the frame reader also requires the expected salon's name on the frames that show one.

Then, each on the owner's word: the six pictures, a dry run of the whole procedure (done on
2026-12-25, 19.11), the shoot.

### 19.9 Not verified until it is tried

- **Settled by the try of 2026-12-24** (19.10), on the server's side only: the routes take the six
  salons as the file writes them; with the four sample salons hidden the list is exactly the six, in
  the file's order; a salon made this way carries no rating, no review, no badge and no deposit; a
  Monday at Maison Nala has seventeen slots, from 9:00 to 17:00, and a Sunday none [O].
- That the app draws photos served by this Mac, and how a card looks without a logo. The app's
  `Info.plist` has no exception for plain http [O]. **Settled on 2026-12-25 (19.11):** a debug build
  draws them with no change to the app, and a card without a logo looks right [O].
- How each cover is cut by the app, and whether a small label on Institut Kéwa's picture can be read
  at the cover's size. **Settled on 2026-12-25:** the labels read, on the salon's own page, which is in
  no frame; the cut of the three covers that are in frame is in the dry run's images. What follows is
  the owner's word (§0, 19.11) [O].
- The commune pill's default on « Accueil », and what « Près de vous » holds with it. **Settled on
  2026-12-25:** « Toutes les communes », and the six [O].
- Whether « Spécialiste » shows on « Réserver » for a salon with two team members and no photo as §5.1
  describes. **Settled on 2026-12-25:** it does [O].
- **The line « Heures affichées : heure du salon (…) »** (§7). It shows when the phone's clock is not
  Abidjan's, and the simulator takes this Mac's clock. **On 2026-12-25 it did not show:** this Mac's
  clock was on GMT, Abidjan's [O]. If the zone changes before the shoot, the ways out are a time zone
  given to the app's process, or this Mac's time zone set to Abidjan for the hour of the shoot, on the
  owner's yes [U].
- That a development server on this Mac, a debug build and the store build show the same screens for
  the same data [I]. The store build was tried on an iPhone; the shoot is on the simulator, as §10.3
  already accepts. **Not settled by the dry run:** it ran a debug build only. **Nor by the shoot of 2026-12-26,** a
  debug build too (19.13).

### 19.10 As built (2026-12-24): the tool, what it refuses, and what the try showed

Built on the owner's « Go ahead » (19.5). Where this section and 19.8 disagree, this one is the later.
No screenshot of the app was taken to build it, and the app was not built or run.

**What was built**, all under `tool/app_store_screenshots/`:

- `shoot/salons.json`: the six salons, in the order of « Accueil ». Names, chips, communes, services
  and prices are 19.3's table, word for word. The rest is « invented and plain », as 19.3 says: one
  sentence of description, a quarter for an address, a pin, a duration for each service, the six
  numbers, an owner's address in `@shoot.myweli.test`.
  - *The pins.* Each was looked up on OpenStreetMap on 2026-12-24. Five fall in the quarter their
    address names; Barbier Mivo's falls on a boulevard of Le Plateau, where that map names no quarter
    [O]. None was seen on the app's map.
  - *The durations.* Maison Nala's five are the ones read on MyWeli Pro's store images. 19.3's table
    gives two more, for the massages. The others are invented. In the file « Massage relaxant
    60 min » is the service « Massage relaxant », lasting 60 minutes: the server keeps a duration
    apart from the name, and a screen that prints both would say it twice [I].
- `shoot/photos.json`: the manifest of 19.5. Seven photographs since the pick of 2026-12-24 (five
  when the tool was built, with the two salons then without a cover named in it), and the one plain
  image.
- `shoot/seed.py`: `check` (the two files, offline), `photos` (check the pictures and make the plain
  images in a folder of their own), `serve` (that folder, to this Mac only), `seed` (hide the four
  sample salons and write the six), `accept` (the one booking that waits at a salon). The local admin
  is read from the environment, never from the command line. No code and no token is printed.
- `screens-client.json` names the salon of frames 02 and 05, and `check_frames.py` asks for it.
  *Changed on 2026-12-25:* frame 05 does not show that name; 19.11 says what is asked now.
- **Not built then:** the sentence of decision 429. *Written on 2026-12-26, on the owner's
  « Approve the sentence » (19.7).*

**It could not run until the last two covers were picked, on purpose.** With a cover missing,
`seed.py check` ends with one sentence for each salon without one, and no other command does anything
[O]; a test holds that, on a copy. Since the pick of 2026-12-24 (19.5) the committed files pass:
« 6 salons and 7 pictures: nothing to say » [O], and a test holds that too.

**What the tool refuses.** Each line has a test in `tests/test_seed.py`.

- An address that is not this Mac's own: only `127.0.0.1`, `::1` and `localhost` are taken, in plain
  `http`, with a port, without a user name, a path or a query; and `localhost` only if it leads to
  this Mac. A proxy named in the environment is not used. A redirect is not followed.
- A server that does not answer « dev » on `/health`, or that returns no sign-in code. Production's
  own `/health` says « prod » [O: its public page, read on 2026-12-24]. That production returns no
  code is read in the server's code and was not tried [I]. Staging was not asked.
- A server, or a pictures' server, that also answers on one of this Mac's network addresses (19.6
  step 2). An answer counts only if it is that server's own: on this Mac a network tool accepts every
  connection made to its own address and then says nothing, so a bare connection proves nothing [O].
- A picture that is not in the manifest, or whose bytes are not the recorded ones. The eighteen are
  fetched from the address the salons will carry and compared before anything is written. A plain
  image is checked by its size and its one colour, whatever wrote the file.
- A database that holds a live salon it does not know. Only the server's own four sample salons are
  hidden, by their ids.
- A salon already there with other services or another team than the file's. Run a second time, the
  tool adds nothing.
- At the end it reads the list back as the app will: exactly the six, in the file's order, each with
  its cover first, no rating, no review, no badge, no deposit. Anything else ends the run in red.
- `accept` accepts only when exactly one booking waits at that salon, and never creates a salon.

**The try, on a real development server on this Mac (2026-12-24)** [O, all of it]:

- *How.* A Postgres 16 made for the try, in Docker, kept in memory, on `127.0.0.1:5544`. The server
  built from this checkout and started with seven settings and none of production's: the database's
  address, a signing secret made for the try, `ENV=dev`, a port, the sign-in methods, a local admin
  and its password, both made for the try and never printed. It listened on `127.0.0.1:8911` (19.6
  step 2). The pictures were served by `seed.py serve` on `127.0.0.1:8912`. As the committed files
  lacked two covers that day, the try used a copy of the two files with a stand-in picture for those
  two salons; the copies were outside the repository. The try was not run again with the two real
  covers: the next run against a server is the dry run's (done on 2026-12-25, 19.11).
- *First run.* Eighteen pictures fetched and compared; the four sample salons hidden; six salons
  created and live; the list read back. Exit 0.
- *Read apart from the tool,* `GET /providers`: six salons, in the order Maison Nala, Atelier Tilé,
  Barbier Mivo, Onglerie Zaïa, Institut Kéwa, Studio Yafa; the categories salon, salon, barber, nails,
  spa, massage; each commune right; the first three featured; rating 0 with 0 reviews; not verified;
  no deposit; services, prices and durations as the file; Maison Nala's team « Aminata » and
  « Ismaël »; hours Monday to Saturday, 9:00 to 18:00. `GET /availability` at Maison Nala: seventeen
  slots on a Monday, 9:00 to 17:00, none on a Sunday.
- *Second run.* Each salon « found », the counts unchanged. Exit 0.
- *Refusals, each tried against that server, each exit 1.* Six addresses that are not this Mac's own
  (a home network's, production's, production's name behind a local-looking prefix, a name that
  begins with « localhost », an address with a path, `0.0.0.0`), for the server and for the pictures.
  One byte changed in a served picture, then put back: red, then green. The pictures served on every
  interface. A second server started as the README says, on every interface: refused by `seed` and by
  `accept`. A live salon the file does not know: the list's hash was the same before and after. A
  wrong admin password. A service's price changed in the file.
- *`accept`.* With no booking: refused. With one, made as a client whose address exists only in that
  database: « confirmed ». Asked again: refused.
- *Nothing left this Mac.* For each approval the server's log says the push was not delivered, the
  in-app line was written, and the e-mail failed for want of a route.
- *After.* The two servers stopped, the database's container gone, their ports closed. Another
  session's database on this Mac was not touched.
- *What the try was not:* the app was not built or run, no screen was seen, no real cover was used
  for the two salons that have none, and production was not read or written.

**Where it differs from 19.8.**

- *One line is missing:* decision 429's sentence. *Written on 2026-12-26 (19.7).*
- *G1 does more than listed.* The six salons are compared with 19.3's table word for word: names,
  chips, communes, Maison Nala's address, services, prices, the two durations, the six numbers, the
  team. Each kind of salon is one the server registers, and its chip is the one the app draws for the
  category the server gives it. No salon carries a field the file has no place for. Each cover is a
  recorded picture, and the salons without one are the two the manifest names. The tool's own
  constants are read against the server's source: the sample salons' ids, the go-live numbers, the
  communes, the three local names, the one address it listens on; and each route it calls still has
  its file, which names the verb.
- *G3 does more than listed:* the refusals above, of which 19.8 named three.
- *G3's tests speak to a stand-in,* written to answer as the real server did during the try. They
  prove the tool, not the server. A route the server moves is seen by G1 and by the next dry run.
- *A net under every test of the tool:* a connection to anything but this Mac fails the test. The
  mutation run breaks each refusal in turn, and one of the addresses tried is production's.
- *`accept`* was not in 19.8; it is step 10 of 19.6.

**Each guard, seen red.**

`python3 tool/app_store_screenshots/tests/mutations.py` (§18.4) gained two groups, `seed` and `salons`,
and three faults in its group `check`. Every refusal of `seed.py` is counted and silenced in turn, as
the composer's are: one added there without a test is an error.

- **Run on `33bf22af`,** the commit that holds the tool: **227 of 227 mutations watched red**, the
  working tree clean after it [O]. 80 are the earlier ones (§18.4). 147 are new: the 32 refusals of
  `seed.py`, 73 named faults in the tool, 3 in the frame reader's new rule, and 39 in G1's new group,
  with the other end of each comparison: 19.3's table, the server's source, the app's chips, the
  manifest.
- **A run in which nothing stays green deserves a second look,** so fifteen of the new faults were
  run again, one by one, to read why the test failed [O]. Each failed where the fault is: the proxy's
  answer came back in place of the server's; the sign-in code was found in what was printed; the
  route's file was not found; the list came back empty where one sentence was due. Two end in an error
  and not in a failed assertion, and that is the fault showing too: an address of every interface is
  stopped by the tests' own net, and « any answer counts » ends the test at the tool's own refusal.
- **One guard no text mutation reaches,** tried by hand: a picture file put in `shoot/` turns G1 red,
  and green again once it is removed [O].
- **Run again on `af1cfee0`,** the head that first held this section: 227 of 227 again, the tree clean
  after it [O].
- **Run on `3003fdad`,** after the last two covers were recorded (19.5): **230 of 230 mutations
  watched red**, the tree clean after it [O]. Three faults came with the pick: a salon loses its cover
  and the manifest does not name it; the manifest names as missing a cover that is there; the manifest
  no longer gives the nail photograph to its salon. Three were changed with it: the count of licence
  lines, the salon that takes the spare, and the test that watches « a salon without a cover is not
  said so », which now works on a copy. Those six were run again one by one, and each failed for its
  own reason [O].
- **Not run again on the head that was merged** (`b66ab976`; PR #1015, `527e0cec` on `main`). Between
  `3003fdad` and that head no file changes under `tool/`, `mobile/`, `backend/` or `web/` [O: `git diff
  --stat 3003fdad b66ab976`]: the commits after it are documents and merges of `main`. On that head the
  tool's suite (141 tests), the tool's own check on the committed files and G1 passed on this Mac, and
  G1 passed in CI [O].

**Not watched, said plainly:** the order of the checks before the first write (below), and what §18.4
already lists.

**Where each runs.** G1 in CI, with the mobile suite. G3, G4 and the mutation run by hand, as §18.5
says of the rest of the tool: no workflow runs the Python tools.

**What none of it can see, said plainly.**

- Whether a name is a real business; whether a photograph's page still says what the manifest
  records; whether the people in a photograph agreed.
- What the app draws. A green run says what the server holds.
- A salon that is in the database and not in the list: a draft, or one that is suspended. The tool
  reads the list the app reads.
- A live salon that carries one of the six names and belongs to someone else. The tool would create
  its own beside it, and the read-back at the end would refuse the list, after the writing. On a
  database made for the shoot there is none.
- The order of the checks before the first write. A test asserts that nothing was written when a
  check fails; no mutation moves a block of code.

### 19.11 The dry run (2026-12-25): what was run, what each frame held, and the rules it changed

Run on the owner's « Start the dry run »: the whole procedure of 19.6, without the map key and without
its last steps. No image of it is a store image, and none was uploaded. Where this section and an
earlier one disagree, this one is the later. Everything here was seen that day [O], unless a line is
marked otherwise.

**How it was run.**

- *The checkout.* `main` at `1fc38142`, with no file of it changed.
- *The database.* Postgres 16 in Docker, on `127.0.0.1:5544`, in a container made for the run.
- *The server.* Built from that checkout as 19.6 step 2 says, the one generated line changed to
  `InternetAddress.loopbackIPv4`, and started in development mode with a local admin and none of
  production's keys. `lsof` showed it on `127.0.0.1:8911` and nowhere else; asked on this Mac's two
  network addresses, it did not answer.
- *The salons.* `seed.py check`: « 6 salons and 7 pictures: nothing to say ». `seed.py photos`: seven
  photographs checked, twelve plain images made. `seed.py serve` on `127.0.0.1:8912`. `seed.py seed`:
  eighteen pictures fetched and compared, the four sample salons hidden, six salons created and live,
  the first three featured, the list read back; exit 0 at the first run. **It is the first run with
  the two covers picked on 2026-12-24,** which the try of 19.10 did not have. Read apart from the tool,
  `GET /providers` gave the six in the file's order, each with its cover at an address of this Mac, no
  rating, no review, not verified.
- *The app.* `flutter build ios --simulator --debug --flavor consumer --target lib/main.dart`, with
  `USE_API_BACKEND=true` and `API_BASE_URL=http://127.0.0.1:8911`, each written out on the command
  line. **No map key was read or given, and no Sentry setting.** The local address is in the built
  app; an address that was not given is not.
- *The simulator.* « iPhone 17 Pro », iOS 26.2, already set to French and Côte d'Ivoire. This session
  started it and shut it down again. It held a debug build of the client app from October 2026, and
  the run's build was installed over it (see « Where the steps were short »).
- *The captures,* from 07:23 to 07:30 UTC: each taken twice, two seconds apart, and the two files
  compared. The map's two differed once, its tiles still arriving; taken again, they were the same.
- *After.* Both servers stopped and their ports closed; the status bar's override cleared; no tracked
  file changed. **The database's container is stopped and kept:** it holds the six salons, the four
  hidden samples, one test client and two bookings. It is removed on the owner's yes (19.6 step 12).
  Another session's database on this Mac was not touched.
- *Where the files are.* The six captures, the twelve composed frames, the overview and the reader's
  record are in `build/app-store/client-dry-run/`, a folder git ignores.

**What the frame reader said, and the two rules that were wrong.**

- **Red on 18 images of 18: « 9:41 » is not read.** The status bar is set with `--time 9:41` (§10.3
  step 4) and, in French, prints « 09:41 ». The reader looks for whole words, and « 9:41 » is not a
  whole word of « 09:41 ». The rule was written from the convention and never tried on a capture.
  MyWeli Pro's own tool already said « 09:41 » of its captures (`feature_graphic.py:30`,
  `play_screenshots.py:12`).
- **With a copy of the frames file that asks for « 09:41 »,** kept outside the repository: 12 images
  green of 18. The six others were frame 05's three, « the salon « Maison Nala » is not read », and
  frame 06's three, « API KEY REQUIRED ».
- **Frame 05's red was the rule's fault.** With « Reporter » and « Annuler le rendez-vous » in view, as
  §5.1 asks, the salon's name is above the frame: the page is longer than the screen. What « Le salon »
  shows there is the salon's address, « Zone 4, Marcory ».
- **Frame 06's red was right.** No key was given, and every tile says so. The reader found it in the
  capture and in both composed sizes.
- **Why nothing said so before.** Every test of the reader's rules built its page from the frames file
  itself. A rule the app cannot satisfy was green there, and would have stopped the shoot at its last
  step.

**What changed, built on 2026-12-25 on the owner's « Open the PR ».**

- `screens-client.json` asks for « 09:41 ». A capture whose clock reads « 9:41 », the hour on one
  digit, is now red: a test holds it. The device is meant to be in French (§10.3 step 1).
- **The salon's name is asked where it was read,** in the capture and in both composed sizes:
  « Maison Nala » on frames 01, 02 and 03; « Maison Nala » and « Onglerie Zaïa » on frame 04, one for
  each booking. 19.8 asked for « the salon's name on each frame that shows one » and named 02 and 05;
  of those two, only 02 shows it.
- **Frame 05 asks for its salon's address,** « Zone 4, Marcory », with a new key, `addresses`. It was
  read in all three images of that frame. The pending booking's page has the same two labels and
  Onglerie Zaïa's address, so the address is what tells the two bookings apart. G1 holds that address
  to `shoot/salons.json`, and checks that no other of the six shares it. *Since 2026-12-25 the address
  is read in one line: 19.12, point 3.*
- **What the address rule cannot see** [O: a second reading of the fix, below]: a salon whose address
  begins with the same words. One exists among the server's own samples: « Nails & Co » is at
  « Zone 4, Marcory, Abidjan » (`backend/lib/src/providers_repository.dart`), and the reader would
  take the page of a booking there for frame 05. The procedure does not reach it: `seed.py` hides the
  four samples before the client's account exists, and frame 04 of the same set names each booking's
  salon. No rule closes it. *Closed by a rule on 2026-12-25: 19.12.*
- **« WhatsApp » is in frame 05, and cannot be framed out** [O]. The two buttons are the last things on
  the page: the screen's code has one scrolling column and no fixed bar, and the capture shows the
  page at its end. With both in view, « Le salon » and its four buttons are in the frame, whatever the
  reader asks. The button carries a plain speech bubble, not that company's logo. §7 said « when the
  layout allows »; it is the owner's word (§0). *Kept on 2026-12-25 (§0).*
- **Frame 06 asks for no salon.** §5.1 does not say whose pin is tapped; that day it was Onglerie
  Zaïa's.
- **A reading kept as a test,** `tests/fixtures/dry-run-2026-12-25.json`: what the reader read in the
  18 images, without this Mac's file paths. The clock, the salon rules and the list of what is never
  in frame are tried on it. The labels are not: they are the app's own words, G1 already ties each to
  the code that draws it, and a label renamed in the app would turn the test red for a reading that is
  only older. If that test is red and the rule is right, the reading is too old: the dry run is run
  again and a new file is made from its record, the lines read for each image, without the paths. A
  reading taken with the map's key no longer holds « API KEY REQUIRED », and the test that looks for
  it in frame 06 changes with it. A rule is never loosened to fit a reading.
- **The corrected reader on the same 18 images:** 15 green; the three reds are frame 06's missing key.
  It read the same lines as on the first pass.
- **The control, on real pictures:** with Onglerie Zaïa's own page put in frame 02's place, that frame
  is red in the capture and in both sizes, « the salon « Maison Nala » is not read », and for nothing
  else. That page's picture is kept with the dry run's images; its reading is not, so the control is
  not in the repository's tests.
- **The pictures' record** (`shoot/photos.json`) says what was seen of three covers (below). No picture
  is changed.
- **Each guard, seen red** [O], one fault at a time, in a separate clean checkout. On the fix's
  commit: 246 faults of 246, and the tree clean after it.
- **A second reading of the fix,** by a reviewer told to refute it [O]. It found no defect in the
  rules. It found the two limits written above, the address rule's and the button's word, and four
  gaps in how the rules are watched: two tests went red by an error where they should fail on an
  assertion; the loop that tries the clock on the real reading was never seen red by itself; and three
  assertions had no fault of their own. The commit after the fix closes the four: 250 faults in the
  list. On that commit the two groups whose files it touches were run again: 85 of 85. The files of
  the other groups are the same in both commits.
- **Then `main` moved,** by two commits (`d3b20f28`), and the branch was moved onto it [O]. The files
  under `tool/` and the Dart guard are the same byte for byte after the move, and no file that a fault
  changes was changed by those two commits. One file the guard reads was: the booking page, where
  nothing a frame shows changes. The tool's 148 tests and the Dart guard were run again on the moved
  branch, and pass. The faults were not all run again there. The two commits are `d672b73f` and
  `dd3aee3d` on the branch of PR #1024.
- **Twice a step of the fault runs waited for minutes,** on a stalled connection of the package check
  that `flutter test` makes; other sessions' tests waited behind it the first time. Each step came
  out red like the others. The fault list would do better to skip that check: not changed here.
  *Changed on 2026-12-25: 19.12.*
- **Not built, and recommended before the shoot,** two rules for the list of what is never in frame:
  « Votre session a expiré », which step 8 of 19.6 now avoids by launching the app once first; and the
  sample's address line, « Zone 4, Marcory, Abidjan ». A rule would hold each better than a step.
  Each is a new rule, with its own trial of the reader, so both are left for the owner's word.
  *Built on 2026-12-25, on the owner's « Build them »: 19.12.*

**What each frame held.**

| # | In frame on 2026-12-25 | Against §5.1 |
|---|---|---|
| 01 | the search pill; the commune pill, « Toutes les communes »; the chips « Tous », « Coiffure », « Barbier » and half of « Onglerie »; « À la une » with Maison Nala's card and the edge of Atelier Tilé's; the start of « Près de vous », Maison Nala first; the four tabs | §5.1 lists six chips: three and a half fit. Each card says « Abidjan », not its commune, and « Nouveau » |
| 02 | the cover; « Maison Nala », « Abidjan », « Nouveau »; « Services » opened on four of the five services, the fifth, « Soin Capillaire », under the bottom bar; « Appeler » · « Réserver » | the price of « Tresses », « 15 000 – 25 000 FCFA », takes two lines. « Équipe » (Aminata, Ismaël, their initials) and « Contact » are below the frame |
| 03 | « Maison Nala », « Zone 4, Marcory »; « Services », 2 services; « Spécialiste », « Pas de préférence »; « Date et heure » opened on mardi 29 décembre 2026, the times from 09:00 to 14:30, 10:00 chosen; « Total », 17 000 FCFA; « Durée: 1h 45min »; « Confirmer » | as §5.1, once the screen is scrolled back to its top (below) |
| 04 | « À venir », « Passés », « Annulés »; Maison Nala, « Confirmé », 29/12/2026, 10:00, 10 000 FCFA; Onglerie Zaïa, « En attente », 30/12/2026, 14:00, 8 000 FCFA; both cards whole, each with its photo | as §5.1 |
| 05 | « Date », « Heure », « Ajouter au calendrier »; « Prestations », Coupe femme; « Le salon » with « Zone 4, Marcory », « Itinéraire », « Appeler », « WhatsApp », « Voir le salon »; « Paiement »; « Reporter »; « Annuler le rendez-vous » | the salon's name is above the frame. The frame's top edge cuts the card's title, « Le rendez-vous ». « WhatsApp » is a fourth button, which §5.1 does not list: the server gave each of the six a WhatsApp line, its phone number |
| 06 | the map, the commune pill, the pins, and Onglerie Zaïa's sheet: photo, name, « Nouveau », « Abidjan », « Voir le salon », « Y aller » | without the key every tile reads « API KEY REQUIRED ». A tap on a pin moves the map and darkens it behind the sheet. The nail salon's pin and the massage studio's carry a plain shop icon, which the code does on purpose (`m/core/constants/salon_categories.dart`) |

Of the six covers, three are drawn in these frames: Maison Nala's (01, 02, 04), Atelier Tilé's (the
edge of a card in 01) and Onglerie Zaïa's (04, and 06 since its pin was the one tapped). Barbier
Mivo's, Institut Kéwa's and Studio Yafa's are in none: on the map a salon is a pin.

**Where the steps were short.** 19.6 and §5.1's paths are corrected where they stand, each with this
date.

1. *An older sign-in on the simulator.* The first launch showed « Votre session a expiré.
   Reconnectez-vous. »: the October build had left a sign-in, the local server refused it, and the app
   dropped it. The line went away and did not come back. The shoot's server will be a new one again,
   and the simulator now holds the dry run's sign-in: the same line is due at the shoot's first
   launch. The app is launched once before the first capture.
2. *Frame 03's path.* Ticking one service closes « Services » and opens « Spécialiste » by itself; a
   second service means opening « Services » again. « Spécialiste » shows « Pas de préférence »,
   « Aminata » and « Ismaël ». Once a time is chosen the screen scrolls down, and is scrolled back to
   its top for the capture.
3. *A phone number at the sign-in.* After the code, a new account is asked for a phone number, « Sans
   numéro, la connexion est annulée. ». `+225 00 00 00 02 01` was given, of the same family as the
   salons' six (19.3). The keyboard covered « Continuer » until the screen was scrolled. No capture is
   taken on that screen.
4. *The bookings.* A page « Confirmer la réservation » comes between « Confirmer » and the booking.
   The notifications sheet came once, at the first booking, and was answered « Plus tard ».
   `seed.py accept --salon maison-nala`: « the booking is confirmed ».
5. *The clock,* above.

**Settled, of §12 and of 19.9.**

- A debug build draws pictures served in plain http by this Mac, with no change to the app: the
  pictures' server logged the app's own requests, and every cover in frame was drawn.
- A card without a logo looks right.
- The commune pill's default is « Toutes les communes », and with it « Près de vous » lists the six.
- « Spécialiste » shows for Maison Nala's two team members without a photo. It also shows for a salon
  with no team.
- « Heures affichées » did not show: this Mac's clock was on GMT, which is Abidjan's. If the Mac's
  zone changes before the shoot, the line comes back.
- `simctl status_bar` and `simctl io screenshot` work on Xcode 27. The captures are 1206 × 2622, and
  the composer takes them as they are.
- What fits in frame 05 with both buttons in view: the table above.
- The rule of two captures is not a formality: it caught the map before its tiles had settled.
- 19.6 step 7's control: with the local server stopped, « Accueil » showed « Chargement impossible —
  Pas de connexion. Réessayez. », while « À la une » kept its last list; started again, the lists came
  back, and `GET /providers` gave the six.
- The server's log of the run: no exception and no answer in the 500s. For each of the six approvals, the push was not delivered,
  the in-app line was written, and the e-mail failed for want of a route.

**Not settled.**

- *The map with its key:* its tiles, and how the map reads once darkened behind the sheet. It waits
  for the day (decision 428).
- *The map's question about the position.* It never showed, not even at the first opening. On this
  simulator the older install had probably already counted it as shown [I]. §5.1's rule stays: « Carte »
  is opened twice, and the reader refuses the line.
- *A first launch on a simulator that never held the app.*
- *That a debug build draws what the store build draws* (§12).
- *What left this Mac was not measured.* The app asked CARTO for tiles without a key: the tiles' own
  text shows it. It starts Firebase with the real project's settings (19.6). It was built with the
  local server's address and no other, so nothing of the run reached MyWeli's server [I].

**Three pictures, for the owner's eye.** Each stays as it is until the owner says. *The owner said on
2026-12-25: each is kept (§0).*

- **Maison Nala's cover holds a small card,** at the lower left, under a paper flower. It is written
  in Persian, a wish of success, as the assistant reads it; it is not a brand and not a name. It was
  not noticed when the picture was recorded (19.5). It is in frame 02, where the cover is large, and
  smaller in frame 01's first card. At the store image's size its writing does not read as words [I:
  looked at, not measured]. *Recommended: keep. The other ways: a cropped copy of the photograph, which
  the licence allows and which is recorded as a new file; or the spare picture.*
- **Institut Kéwa's cover,** on the salon's own page, at the cover's size: « BATH BOMB », « RECHARGE »,
  « ORGANIC WHITE SAGE » and « PALO SANTO » read on the boxes, and a small maker's mark shows. The
  record said the spare would take its place if a label reads (19.5). It has not been swapped: that
  page is in none of the six frames, and no capture draws this picture. *Recommended: keep, since
  nothing of it is in the set; the spare if the owner prefers a record without an exception.*
- **The nail photograph,** asked on 2026-12-24 and answered on 2026-12-25 with the two others. At the cover's size, on the
  salon's own page: a dark leaf shape on the bottle, mostly behind the thumb, and no word. In the set
  it is a thumbnail, in frame 04 and in frame 06. *Recommended: keep.*

**Seen in the app in passing.** Not fixed here, and each is to be checked before it is called a
defect.

- « Durée: », « Services: » and « Total: » carry no space before the colon; French asks for one. They
  are in frames 03 and 04.
- The checkboxes of the services and the hearts of the favourites are given as not enabled by the
  simulator's accessibility reading, though they work. Not tried with VoiceOver.
- On the phone-number step the keyboard covered « Continuer ».
- In « Services », a price sits in the middle of its row, and a long one takes two lines.

**What the dry run was not.** No production read or write. No console. No secret read: not the map
key, not the review account's code. Nothing uploaded. No final capture. The store build was not tried.

### 19.12 Two more refusals for the frame reader, and its address rule read in one line (2026-12-25, on the owner's « Build them »)

19.11 ended on two rules it recommended and did not build. PR #1024 was merged on 2026-12-25 at
12:26 UTC, on the owner's « Merge 1024 » (`07e61da7`), 13 checks of 13 green on its head `5f90d502`.
The owner was then asked whether to build the two rules, and answered « Build them ». Both are in
PR #1026, with a third change that a second reading of them called for (point 3). Nothing changes
in the app or in the server, and no image is made.

**1. « Votre session a expiré ».** It joins the strings never in frame (`never.text`).

- *What it is.* « Votre session a expiré. Reconnectez-vous. », with a button « Se connecter », in the
  app's message bar, for ten seconds (`m/widgets/common/session_ended_notice.dart`). On a page that
  needs an account the sign-in opens over it with the same sentence; that screen was already refused,
  by « Bienvenue ».
- *Why a rule.* 19.6 step 8 launches the app once before the first capture. A step can be skipped,
  and a capture taken in those ten seconds is a frame with an error on it.
- *Held to the app's words.* G1 ties the string to `m/core/constants/failure_messages.dart`, like the
  others: the app rewording its sentence turns G1 red.
- *How it is looked for.* Across the lines of an image, in the order the reader gives them, like every
  string of that list: the sentence can wrap. The button's own words are not refused: « Se connecter »
  is also what « Profil » says to someone signed out.
- *Tried on the real reader* [O]: the bar drawn as the app's theme has it, white on ink at body size,
  in three layouts. On one line, its button below. Wrapped after « expiré. », its button beside.
  Wrapped between « a » and « expiré », its button beside. It was found in the capture and in both
  composed sizes each time: the reader gave the sentence's two lines one after the other, and the
  button after them. The control: the same bar with another message is green.

**2. « Zone 4, Marcory, Abidjan », when one line holds all of it.** A new list, `never.lines`.

- *What it closes.* The limit written in 19.11. Frame 05 is known by « Zone 4, Marcory », and the
  reader finds those words in the address of « Nails & Co », a salon the development server seeds. A
  booking there passed for Maison Nala's. It is now red: « Zone 4, Marcory, Abidjan » is read (the
  address of a salon the development server seeds, which begins like Maison Nala's).
- *Why one line at a time.* The reader ignores punctuation, and the other strings are looked for
  across lines. On the map, « Zone 4 », « Marcory » and « Abidjan » can be three place names read one
  under the other: looked for across lines they make that address, and the shoot stops on a frame with
  nothing wrong. Tests hold both sides: Maison Nala's own line with « Abidjan » under it is green, and
  so are the three names on the map.
- *Held to the server's words.* G1 ties the line to `backend/lib/src/providers_repository.dart`.
- *The general rule,* in G1, in CI. It reads every address the server seeds and every address the
  app's sample data writes. One that would be taken for an address a frame asks for must have its
  whole line in `never.lines`. And no line of that list may be found in the address of one of the six
  salons: the reader could not tell them apart. Today one address is in the first case, the one
  above; the sample « Marcory, Zone 4 » is not, its words are in another order.
- *Tried on the real reader* [O]: the whole line is found in the capture and in both sizes. The three
  names one under the other, with « Zone 4, Marcory » alone, are green.

**3. The address a frame is known by is read in one line** [O: found by the second reading, below].

- *The hole.* The app draws a salon's address, then « commune, ville » under it when the address does
  not name the commune (`m/core/utils/salon_place.dart`). The rule of 19.11 looked for the address
  across lines. A salon at « Rue du Canal, Zone 4 », in Marcory, is drawn « Rue du Canal, Zone 4 »
  over « Marcory, Abidjan »: read across the two lines, that is « Zone 4, Marcory », and its booking
  passed for Maison Nala's. No line holds the address, so the refusal of point 2 could not see it.
  No seeded or sample salon is in that case today.
- *The change.* `addresses` is read in one line. That page is now red: « the salon's address « Zone 4,
  Marcory » is not read in the capture ». Maison Nala's address names its commune: it is drawn on one
  line, and was read so in the three images of the dry run.
- *The seeded line of point 2 still needs its refusal:* « Zone 4, Marcory » is read inside that one
  line.

**The reader with the three changes, on the dry run's 18 images** [O]: 15 green, and the three reds
are frame 06's missing key, as before; frame 05 is green in its three images. Neither refused string
is in that day's reading. A fault holds the test that says so: with « Zone 4, Marcory » put in the new
list, it is red.

**What these rules cannot see.**

- *A word of the refused line that the reader gets wrong.* « Zone 4, Marcory, Abidian » is not
  refused, and frame 05's own rule is satisfied by the start of that line. The dry run's reading holds
  « Abidian » once in 25 readings of the word, on the map, in one composed size. Each of a frame's
  three images is judged alone, so all three would have to misread it. The same holds for every
  string (§18.3).
- *The address on two lines.* A line refused whole is not found if the app wraps it. On the booking's
  page it should not: « Zone 4, Marcory » was read on 0.28 of the picture's width, from 0.08, and the
  longer line would take about 0.44 [I: from the dry run's reading; that page was not drawn with the
  longer line]. A longer seeded address could wrap, and G1 would still be green on its entry.
- *The app's own bar.* The trial draws a look-alike. The bar was seen on 2026-12-25 and no picture of
  it was kept. If the reader gave the button between the two halves of a wrapped sentence, the
  sentence would not be found; it did not in the three layouts tried.
- *An address the code builds.* G1 reads the addresses written as text in the server's seed list and
  in the app's sample data. It is red on one written in a way it cannot read. One handed over as a
  variable is not read.
- *G1 compares more strictly than the reader:* it does not forgive a space the reader dropped, nor an
  accent that is not one of French. The addresses it compares are this repository's own.
- *Another server.* The seeds are the development server's. The shoot uses that server and no other
  (19.6).

Step 8 of 19.6 stays. The refusal of point 1 is a second net under it.

**The fault list** no longer asks for the packages at each Dart fault (`--no-pub`). The check it makes
before the first fault has fetched them. 19.11 said it would do better so.

**A second reading of the change,** by a reviewer told to refute it [O]. It found no defect in the two
refusals and no false alarm: the dry run's reading, Maison Nala's own page and the map stay green. It
found the hole of point 3, and it found gaps in how the rules were watched:

- one of the new faults broke the wrong one of two identical lines of the reader, and its test stayed
  green: the first run below shows it. Each line has its own fault now;
- four assertions had no fault: the count of seeded addresses, the refused line's tie to the server's
  file, the premise that the seeded line passes for the frame's own address, and a control that could
  not fail apart from its test. Each has one; the control is now a test of its own, on the bar's
  button. One is still without: that G1 read at least one sample address, which only guards against
  a field that changed its name;
- a fault said it moved a sample salon and moved a sample account's address;
- one test showed the seeded line beside Maison Nala's own, where it meant the seeded line alone;
- G1 read a sample address only when written in single quotes on one line. It now reads the other
  forms, or is red;
- the rows planted for the real reader filled the picture to its edge: one more string would have
  failed on the drawing and not on a reading. They now close up as the list grows.

It also found the first three limits written above.

**Each guard, seen red** [O], one fault at a time, in a separate clean checkout.

- *On the first commit,* `3c001e3a`: 269 faults of 270, and the tree clean after it. The one green was
  the fault aimed at the wrong line.
- *On the commit that answers the second reading,* `a5d45b1d`: 277 faults of 277, and the tree clean
  after it. Six of the faults on G1's address rule and on its ties to the code were then applied by
  hand, one at a time: each fails on the assertion its label names.
- The list holds 277 faults, 27 of them new: 12 on the reader's judgment, 4 on the real reader, 5 on
  G1's list and its ties to the code, 6 on G1's rule for the addresses.

**Then `main` moved,** by one commit (`1afa7550`, PR #1025), and the branch was moved onto it [O]. The
files under `tool/` and the Dart guard are the same byte for byte after the move, and that commit
changed no file that a fault changes. On the moved branch the tool's 158 tests, G1 with five other
tests of its folder (133 tests in six files) and the backend's merge-queue test were run again, and
pass. The faults were not all run again there. The two commits are `90b0c08a` and `f08a08d2` on the
branch of PR #1026.

**Merged** on 2026-12-25 at 14:35 UTC, on the owner's « Merge 1026 » (`696d7e40`) [O]. `main`'s tree is
the tree of the PR's head `4701194b`, where 13 checks of 13 were green, and the message carries no
attribution line. The faults were not run again on that head: from `a5d45b1d`, where 277 of 277 were
seen red, the files under `tool/` and the Dart guard are the same byte for byte. `main`'s CI on
`696d7e40` is green, ten jobs of ten. Its iOS build found no macOS machine on two tries, and no step
started; the same tree had passed that build on the PR's head.

### 19.13 The shoot (2026-12-26): what was run, what each frame holds, and the rule it changed

Run on the owner's « Start the shoot » (§0 point 7 has the question that word answered). It covers the
shoot from that day's `main` and the reading of the map key (decision 428). It does not cover the
upload, decision 429's sentence, a pull request, or removing a database. Where this section and an
earlier one disagree, this one is the later. Everything here was seen that day [O], unless a line is
marked otherwise.

**The rule it changed.** §10.1 step 3 had the shoot run the tag of the build that is submitted. This
shoot ran `main` at `6dfde615`, the latest version of the app that day; a build cut from it would be
numbered 1004. When the owner cuts the build, `git diff 6dfde615 store/ios/consumer/<n> -- mobile/`
is read: if it changes a screen that is in a frame, that frame is shot again; if not, these frames
stand.

**How it was run.**

- *The checkout.* `main` at `6dfde615`, with no tracked file changed, before the builds and after.
- *G3 on the day.* The tool's 158 tests pass.
- *The database.* Postgres 16 in Docker, on `127.0.0.1:5545`, in a container made for the shoot
  (`myweli-shoot2-pg`). The dry run's container was not started.
- *The server.* Built from that checkout as 19.6 step 2 says, the one generated line changed to
  `InternetAddress.loopbackIPv4`, and started in development mode with a local admin whose values were
  made for the shoot, and none of production's keys. `/health` answered `"env":"dev"`. `lsof` showed it
  on `127.0.0.1:8911` and nowhere else; asked on this Mac's two network addresses, it did not answer.
  Before the seed its list was the four sample salons.
- *The salons.* `seed.py check`: « 6 salons and 7 pictures: nothing to say ». `seed.py photos`: seven
  photographs checked, twelve plain images made. `seed.py serve` on `127.0.0.1:8912`. `seed.py seed`:
  eighteen pictures fetched and compared, the four sample salons hidden, six salons created and live,
  the first three featured, the list read back; exit 0 at the first run. Read apart from the tool,
  `GET /providers` gave the six in the file's order, with no rating, no review and no deposit.
- *The build.* A debug build of the client flavour for the simulator, with three defines each written
  out: `USE_API_BACKEND=true`, `API_BASE_URL=http://127.0.0.1:8911` and `CARTO_BASEMAPS_KEY`. A script
  read the key from the production project's Secret Manager into the build command, checked its shape
  as `tool/release_build.sh` does, and printed nothing of it but its length. The build's log holds the
  key on no line. The built app holds the local address. No Sentry define. It is `com.myweli.app`
  0.0.2, « MyWeli ».
- *The simulator.* « iPhone 17 Pro », iOS 26.2, French, Côte d'Ivoire. The dry run's build was removed
  from it first. The status bar was set as §10.3 says and reads « 09:41 ».
- *G5, where the app reads.* At the first launch « Accueil » showed the six. With the server stopped
  and the app started again it showed « Chargement impossible », « Pas de connexion. Réessayez. »;
  with the server started again, « Réessayer » brought the six back.
- *The captures.* Frame 01 is from the third launch. Each frame was captured twice, two seconds apart:
  the two files are the same bytes for all six. Each is 1206 × 2622.
- *The account and the bookings.* A `.test` address that exists only in the local database; the code
  is the one a development server prints on the screen; the number is `+225 00 00 00 02 01`. No
  capture was taken on those screens. Two bookings were made in the app, each through the page
  « Confirmer la réservation »; the notifications sheet got « Plus tard ». `seed.py accept` confirmed
  Maison Nala's.
- *The composition.* Twelve frames and `overview.png`. Each frame is RGB with no transparency, six at
  1206 × 2622 and six at 1320 × 2868.
- *G4, the frame reader.* 18 images of 18 green. **Seen red the same day, on two controls:** with
  frame 01 replaced by the first launch's capture, it is red on the three images, « Votre session a
  expiré » is read; with frame 01 replaced by the capture taken with the server stopped, it is red on
  the three images, « À la une » and « Maison Nala » are not read and « Réessayer » is.
- *Against the dry run's captures,* which the owner looked at on 2026-12-25. Frames 01 to 05: every
  pixel is the same. Frame 06: 24 % of its pixels differ, all in the map's area. Between the dry run's commit
  (`1fc38142`) and this one, 42 files under `mobile/` changed, the page of frame 05 among them
  (`appointment_detail_screen.dart`): its capture is the same.
- *After.* The two servers are stopped and their ports free. The shoot's container is stopped and
  kept. The status bar's override is cleared and the simulator shut down. The app stays installed on
  it, with its local sign-in.

**What each frame holds.**

| Frame | In the capture |
|---|---|
| 01 to 05 | what the dry run's held, line for line (19.11) |
| 06 | the map drawn by CARTO with MyWeli's key: Treichville and the lagoon, « BLOCKAUSS », « BIAFRA », « MARCORY RÉSIDENTIEL », « ZONE 3 », « Boulevard Félix Houphouët Boigny (FHB) »; Onglerie Zaïa's pin in the middle, the barber's pin cut by the left edge and the edge of a third at the right; the map darkened behind the sheet; on the sheet, the photo, « Onglerie Zaïa », « Nouveau », « Abidjan », « Voir le salon », « Y aller » |

**What the shoot found.**

- *Frame 06 is dim,* and holds one whole pin: §0 put it to the owner, who kept it as shot
  (« Approve the set », the same day). The bright map with the six
  pins is kept beside the set (`extra/map-with-key-no-sheet.png`), as a picture to look at and not as
  a frame.
- *Removing the app does not remove its sign-in.* The first launch after the reinstall showed « Votre
  session a expiré. Reconnectez-vous. »: the dry run's sign-in was still on the simulator [I: the
  keychain outlives the app]. It is the line G4 refuses since 19.12, and the first control above is
  that capture.
- *The first opening of « Carte »* on a newly installed app shows a card, « Voir les salons autour de
  vous ? Autorisez la localisation pour centrer la carte sur votre position. », with « Continuer ».
  It was left unanswered; the second opening has no card. The dry run never saw it (§12).
- *The map's corner* holds an « i » and the map library's own logo, bottom left. Both are under the
  sheet in frame 06.
- *The reader missed a chip on a control:* on the capture taken with the server stopped, « Barbier »
  is drawn and was not read. A miss on a label a frame asks for makes a red, never a green.
- *The server's log* holds twelve lines that say « failed », all `error=unroutable`: the notices a
  salon's creation sends, with no e-mail channel on this Mac.

**What left this Mac was not measured.** The app asked CARTO for tiles, with MyWeli's key in each
address, over https. It starts Firebase with the real project's settings (19.6); no notification
permission was asked for. No legal link was tapped. The server, the photos and the database are on
`127.0.0.1`.

**Not verified.** That the store build draws what this debug build drew [U]. That the build the owner
will cut changes no screen of a frame: it does not exist yet [U] *(settled the same day: it changes
none, §19.14)*. A first launch on a phone that
never had the app [U]. What App Store Connect asks for and reports on the day of the upload [U] *(read on the day:
§19.15)*.

**Signed off by the owner on 2026-12-26** (§0): the set approved is the twelve frames of the table
below, as these checksums name them. The upload was done the same day, on its own yes (§19.15).

**The files,** in `build/app-store/client/`, which git ignores. `checksums.txt` there holds the same
lines, and `read.json` what the reader read.

| File | SHA-256 | MD5 |
|---|---|---|
| `raw/client-01-accueil.png` | `16cb5017f8e900e42019fefce2433b3ad15d44284a5b613126c92c3bf8fd8ea5` | `2c18c899d9d2daf76f0c97e3bbb5678d` |
| `raw/client-02-salon.png` | `8127dc5f034466336d4fdcf9c475cef81d5d0fc4ef002c8db8316950299e8870` | `b7f21328860c7dc421d42ecfd61926e9` |
| `raw/client-03-reserver.png` | `ddc33a3e9da97f2714144b5cf40ebe9865be90c6ad8f7e841eb5bd39b7c24cff` | `ff1f3efaf8c3c7d41385204557c566e2` |
| `raw/client-04-mes-rendez-vous.png` | `323ea0a31112d4366dcba89cc2f36666645bc52d4d6454137f60b51ad48af293` | `0e2fc98f9be0a3936cc03b154356011a` |
| `raw/client-05-rendez-vous.png` | `561ee2c41082be6b3c5a4fab8dafb2a646f23c813e717773c89c8902e70ad01f` | `e0ca73b29960d56335c6c387f48f4c9a` |
| `raw/client-06-carte.png` | `bff64880a9c0d583ddefa4a6e9a054732344798f96f1916863b419d4fcbb92c8` | `04fd9e8d2a63dcf5060dafbb2fc99bba` |
| `1206x2622/client-01-accueil.png` | `90586a00a9493a9cebe13687a509b7b9f375121285a245e6c511fd93ca0441e4` | `fd53012767eac1eff6aa1ea643f28c36` |
| `1206x2622/client-02-salon.png` | `cdbfec8f03fe9e5a7a1328dcc3f838818f66e3fde2005fc7192dec8cfc19fc34` | `16ce35e335a08fec14df698cd1e20d9c` |
| `1206x2622/client-03-reserver.png` | `03fed20cf2bdd007904bc89225a77340f1f34433a6c6d709de776d05e8b3c976` | `ee5c10e6d14ccd5f0a33449cd0db8c48` |
| `1206x2622/client-04-mes-rendez-vous.png` | `a782bc032c0cea2f0ae7a136558ae28848aa7692c05a65749bdaf38bd6ee773f` | `a70f3b5de0a2fe1947c732edf3bcd946` |
| `1206x2622/client-05-rendez-vous.png` | `bc79547b48108bead8890517281ad932f53dfad82c0a4e3ecfcaf538171e52fc` | `cbceac476d421eb9da7a6f2dd196f45d` |
| `1206x2622/client-06-carte.png` | `960a40a63eefad89546bd94a148dafcf59abcbd2425bdc2c558c6c50ef7bc212` | `45c1ff25467aaa0bbfc390b3dff91044` |
| `1320x2868/client-01-accueil.png` | `8e98eeceb3ee60ad553edd911b467fbd62637a2438279e3f6e0283c1aed70afc` | `9745fed5fb589694b8095e3ba48bbb91` |
| `1320x2868/client-02-salon.png` | `8b91504c2eb2e8f21b14b5b3311e919d04882ebb363322fdf056a51b487c078a` | `e584cc392aa20b32b201cb99161b97f7` |
| `1320x2868/client-03-reserver.png` | `73e23f9831d3e0ccd89905cb86a107738e463e13913379c2d83d32ac169d4c6e` | `fe3528eb224431a80beed9fd88b043aa` |
| `1320x2868/client-04-mes-rendez-vous.png` | `016ab7b32bac86f3e5539326ff066008b20fdb605f80f53537a71b07fb13ca57` | `50d0a035ce11f6a4c95c05665515a8d2` |
| `1320x2868/client-05-rendez-vous.png` | `10e8dd70ebafc30bbaae2a47949471ce6f955e548b2b4b663974f78d82117989` | `f7893d65f7d8ef0a994eb9f80937bc44` |
| `1320x2868/client-06-carte.png` | `a5cab2f348b7b91d160d838b2715998bb84040c847ed327d1acb8d26b9d895ee` | `83685148b36ef14a4ca0eac4d1f04308` |
| `overview.png` | `9505fd61565880ff2f25a2e7f2bc509da6e5de5a0a254e43efa8edf0b93b83b3` | `fca144381360a91a1174d8f417cc7f1c` |

### 19.14 The build (2026-12-26): build 1005, compared with the commit the frames were shot from

**The order.** Asked « When should the six frames be uploaded to App Store Connect? », with « Upload
now » as the other choice, the owner answered **« After the build »**. It was the recommendation: if
the comparison showed a changed screen, that frame would be shot again, and an upload made first would
be replaced and read back a second time.

**The first try was refused, because the instruction given to the owner was incomplete.** They were
told « from a clean and up-to-date `main`: `./tool/release_build.sh ios consumer` », and nothing more.
They ran it in the folder of the session that writes this spec: a worktree still on the merged branch
of #1034, with the files of `main` and another commit. The script refused (« HEAD is …, origin/main is
… ») before reading any secret; nothing was built. A store build is cut in the main checkout, with the
two App Store Connect identifiers and the path of `sentry-cli` set in the same shell:
[app-store-forms.md](app-store-forms.md) §11.2 and §11.4, [store-build-sentry.md](store-build-sentry.md).
The owner was then given that whole sequence, and where each identifier is found.

**What was cut,** read in the main checkout on the owner's « I've cut the build » [O]:

- the checkout is on `main` at `b46194ae`, its tree clean;
- `mobile/build/ios/ipa/MyWeli-consumer.ipa`, written at 11:42 UTC, 28 204 989 bytes;
- its `Info.plist` says `com.myweli.app`, « MyWeli », version `0.0.2`, build `1005`;
- `mobile/build/ios/archive/Runner-consumer-1005.xcarchive`, written the same minute;
- 1005 is the number of commits of `main` up to `b46194ae` (`git rev-list --count`), which is how the
  script numbers a build.

**The comparison** [O]. The tag `store/ios/consumer/1005` does not exist: the script prints the two
commands, and the owner runs them once Apple has accepted the upload of the build. So the comparison
was read against the commit instead of the tag. Between `6dfde615`, which the frames were shot from,
and `b46194ae` there is one commit, the merge of #1034. `git diff --name-only 6dfde615 b46194ae --
mobile/` lists one file, `mobile/test/infra/app_store_forms_client_test.dart`. Nothing differs under
`mobile/lib`, `mobile/ios` or `mobile/assets`, nor in the pubspec. **No frame is shot again.**

**Not verified.** What the script printed: it ran in the owner's Terminal, and whether Apple
validated the file was not read here [U]. Whether the build is uploaded to App Store Connect [U]. That
this file draws what the debug build of the shoot drew: it was installed nowhere from here [U]. That
1005 is the build that will be submitted: if a later one is, the comparison is read again against it.
The check of the file in [app-store-forms-client.md](app-store-forms-client.md) §9 belongs to the
listing's lot and was not run here.

**Still to do:** the build's tag, which is the owner's. The upload of the twelve frames and its
read-back followed the same day, on the owner's word (§19.15).

### 19.15 The upload (2026-12-26): twelve frames, each read back

**The yes.** Told that build 1005 changes no screen of a frame, and asked « Shall I upload the twelve
frames to App Store Connect now? », with « Not yet » as the other choice, the owner answered
**« Upload the frames »**. The same message told them the steps: the frames at each of the two sizes,
in file-name order, then the read-back.

**Where.** App Store Connect, the app « MyWeli » (Apple ID 6805271863, read that day), its only
version, in preparation, in French. The page labels that version « 1.0 »: the owner had been told
« the page of version 0.0.2 », and was told of the difference before the first file was sent. The
frames belong to the version whatever its label; renaming it is decision 163, in the listing's lot,
and was left alone.

**How.** In the session's browser pane. The owner was already signed in there, from reading the two
identifiers of the build earlier that day: no sign-in was made and nothing was typed. A new tab was
opened and theirs was left as it was. Before the first file, the twelve files were read again on
disk: sizes, dimensions and both checksums as in §19.13 [O]. Each file was then given, one at a time
and in file-name order, to the file input of the page's own « Upload »; the page sent each one at
once.

- **Medium size**, 1206 × 2622: the version page, « App Previews and Screenshots », the set « iPhone
  with Dynamic Island (medium display) ». The page says it is for 6.1-inch and 6.3-inch displays; in
  Media Manager it is the only set under « Required ». On the first file a notice opened: the
  medium-size frames are used for every iPhone size and language chosen in Media Manager, unless
  others are added there. It has one button, « OK », which was clicked.
- **Large size**, 1320 × 2868: Media Manager, under « Optional », the set « iPhone with Dynamic Island
  (large display) », for 6.5-inch, 6.7-inch and 6.9-inch displays. Before the upload it showed the
  medium frames greyed, as « Using Existing Assets ». While the six files went in, the medium set's
  count stayed at 6 and this one went from 0 to 6.

**The read-back** [O]. After the last file the page was loaded again, and the answer to its own
request for the screenshot sets of the French page was read: two sets, `APP_IPHONE_61` with six
screenshots and `APP_IPHONE_67` with six. For each screenshot it gives the file name, the size in
bytes, a checksum (`sourceFileChecksum`, an MD5), the width and the height, and a state. A script
compared the twelve lines with the files on disk, read again (size, MD5 computed again, dimensions
from the PNG header, file-name order), and with the MD5 written at the shoot: **twelve of twelve
agree, in order, each `COMPLETE`, no error, no warning.** The script was then seen red on six faults
made on purpose: one digit of a checksum, one byte of a size, one file not processed, two frames at
the same place, one frame missing, a medium file in the large set. Both sets were also looked at on
the page: six frames each, in order 01 → 06.

| Size | # | File | Bytes | MD5 recorded with the upload | Dimensions | State |
|---|---|---|---|---|---|---|
| medium | 1 | `client-01-accueil.png` | 748 261 | `fd53012767eac1eff6aa1ea643f28c36` | 1206 × 2622 | `COMPLETE` |
| medium | 2 | `client-02-salon.png` | 913 830 | `16ce35e335a08fec14df698cd1e20d9c` | 1206 × 2622 | `COMPLETE` |
| medium | 3 | `client-03-reserver.png` | 288 318 | `ee5c10e6d14ccd5f0a33449cd0db8c48` | 1206 × 2622 | `COMPLETE` |
| medium | 4 | `client-04-mes-rendez-vous.png` | 356 241 | `a70f3b5de0a2fe1947c732edf3bcd946` | 1206 × 2622 | `COMPLETE` |
| medium | 5 | `client-05-rendez-vous.png` | 232 804 | `cbceac476d421eb9da7a6f2dd196f45d` | 1206 × 2622 | `COMPLETE` |
| medium | 6 | `client-06-carte.png` | 520 016 | `45c1ff25467aaa0bbfc390b3dff91044` | 1206 × 2622 | `COMPLETE` |
| large | 1 | `client-01-accueil.png` | 868 570 | `9745fed5fb589694b8095e3ba48bbb91` | 1320 × 2868 | `COMPLETE` |
| large | 2 | `client-02-salon.png` | 1 065 806 | `e584cc392aa20b32b201cb99161b97f7` | 1320 × 2868 | `COMPLETE` |
| large | 3 | `client-03-reserver.png` | 323 558 | `fe3528eb224431a80beed9fd88b043aa` | 1320 × 2868 | `COMPLETE` |
| large | 4 | `client-04-mes-rendez-vous.png` | 405 752 | `50d0a035ce11f6a4c95c05665515a8d2` | 1320 × 2868 | `COMPLETE` |
| large | 5 | `client-05-rendez-vous.png` | 258 484 | `f7893d65f7d8ef0a994eb9f80937bc44` | 1320 × 2868 | `COMPLETE` |
| large | 6 | `client-06-carte.png` | 591 917 | `83685148b36ef14a4ca0eac4d1f04308` | 1320 × 2868 | `COMPLETE` |

**What the checksum proves, and what it does not.** It is the MD5 recorded with the upload, and it is
the approved file's: the right file went to each place, in order, and Apple processed each one. That
Apple computes it again on its side is [I]. The pictures Apple will serve are its own copies, made
from these files; they were seen as thumbnails, not compared pixel by pixel.

**Not touched.** No text field: promotional text, description, keywords, the two addresses and the
copyright were read empty after the upload, as before. Not the version's label, the build, the review
information or the release option. « Save » never became active and was not clicked; « Add for
Review » was not clicked. Nothing is submitted, and nothing is public: the version is in
preparation.

**Seen on the page, and left to the listing's lot** ([app-store-forms-client.md](app-store-forms-client.md)):

- the version is labelled « 1.0 » (decision 163: rename it to the build's number);
- the release option reads « Automatically release this version », where the forms ask for a manual
  release;
- « Sign-in required » is ticked, as the forms ask, and its fields are empty;
- no build is attached. Whether build 1005 is uploaded to Apple was not read: TestFlight was not
  opened;
- two notices about distribution in mainland China, one on a security assessment and one on a
  declaration about content made by AI, each with 31 January 2027 as the date for existing apps. They
  matter if the app is sold there (decision 108);
- a new optional set, « iPhone Duo », and a section « Header and Search Results » that takes a header
  image. Neither has a plan here.

**§12's two rows are settled** [O]: App Store Connect asks only for the medium size and takes the
large one as an optional set, scaled from the medium one otherwise; the page's « Upload » fills the
same two sets that Pro's upload filled; the console reports an MD5 for each file.

**To undo.** « Remove All » on each set, or one image at a time. Nothing else was written.

**Not verified.** How the frames look on the store page: nothing is public [U]. That Apple checks the
checksum on its side [I]. Whether build 1005 is uploaded [U].

### 19.16 Build 1005 is set aside (2026-12-26): the frames stay, the next build is compared again

**Why.** Build 1005 says 0.0.2 inside: both apps took their version from one line of the pubspec,
raised for MyWeli Pro's second release. The owner asked « why can't we release the app with the
version as 0.0.1 ? » and approved the plan the same day (« Approve as recommended », decisions 462 to
465): each app carries its own number, the client app's first release is 0.0.1, and build 1005 is not
submitted ([store-version-per-app.md](store-version-per-app.md)).

**The frames stay.** None of the six shows a version number: the reader's record of the shoot
(`read.json`) holds no text shaped like one [O]. What was uploaded on 2026-12-26 (§19.15) is not
touched.

**What is owed.** The owner cuts the next client build after the version change is merged. Its commit
is then compared with the shoot's, `6dfde615`, as §19.14 did for build 1005. The change itself adds,
under `mobile/`, one file the app does not hold (`store_versions.yaml`), a comment on the pubspec's
version line and tests: no screen. A frame is shot again only if a file that draws a screen differs.
*(Done on 2026-12-27, with build 1007: §19.17.)*

**Build 1005's tag.** If the build was uploaded and Apple accepted it, the tag
`store/ios/consumer/1005` is still made: a tag records an upload, and the next build's commits are
counted from it. If it was never uploaded, no tag.
*(2026-12-27: its day has no upload log on this Mac, §19.17. No tag is made.)*

### 19.17 Build 1007 (2026-12-27): the build that carries 0.0.1, compared, uploaded and tagged

Read on the owner's « I've cut the build », then on the end of their Terminal, which they pasted after
the upload, then on their « Make the tag ». It covers the build, its comparison with the shoot's
commit, Apple's answers and the tag. It does not cover the listing: no page of App Store Connect was
opened, and no build is attached to the version. Everything here was seen on 2026-12-27 [O], unless a
line is marked otherwise.

**The hand-over.** After #1036 was merged (`f9389e3d`, 2026-12-26 at 21:05 UTC), the owner was given
the runbook's whole sequence for their own Terminal, as §19.14 learned: the main folder, `git checkout
main && git pull --ff-only`, the two App Store Connect identifiers, then the script with the path of
`sentry-cli` ([app-store-forms.md](app-store-forms.md) §11.2). What the session could check
beforehand was said with it: the main checkout clean and two commits behind, the key file and
`sentry-cli` present, a `gcloud` account set, and the number the build would take, 1007.

**What was cut,** read in the main checkout, where no file was changed:

- the checkout is on `main` at `f9389e3d`, its tree clean; 1007 is the number of commits up to it;
- the client app's IPA in the build folder, written at 09:06 UTC, 28 205 001 bytes. It took the place
  of build 1005's file, which had the same name;
- its `Info.plist` says `com.myweli.app`, « MyWeli », version `0.0.1`, build `1007`, iPhone only;
- the reader the script runs, `tool/store_artifact_version.py` (the same bytes as on `main`), accepts
  0.0.1 and 1007. It refuses 0.0.2 and 1007 (« the IPA holds version 0.0.1, not 0.0.2 ») and 0.0.1 and
  1005 (« the IPA holds build 1007, not 1005 »);
- the app's code holds `api.myweli.com`, and not the address of the shoot's local server;
- `mobile/store_versions.yaml` is not in the IPA; a file that is in it was found by the same search;
- the archive `Runner-consumer-1007.xcarchive`, written the same minute. The archives of builds 978
  and 1005 are still beside it.

**The comparison.** Between `6dfde615`, which the frames were shot from, and `f9389e3d` there are
three commits: the merges of #1034, #1035 and #1036. `git diff --name-only 6dfde615 f9389e3d --
mobile/` lists four files: `mobile/pubspec.yaml`, `mobile/store_versions.yaml` and two tests. The
pubspec is the same once its comments are removed: what changed is the comment at the end of its
version line. Nothing differs under `mobile/lib`, `mobile/ios`, `mobile/android` or `mobile/assets`,
nor in the lock file. Outside `mobile/` and `docs/`, the two files of the release script differ.
**No frame is shot again.** The shoot's debug build said 0.0.2 and this build says 0.0.1; no frame
shows a version (§19.16).

**Apple's answers.**

- *The validation.* The script's output was in the owner's Terminal and was not read. The validation
  tool keeps its own log on this Mac, one file per run, in the user's
  `Library/Logs/ContentDelivery/com.apple.itunes.altool/`. The run that began at 09:06:44 UTC ends at
  09:08:24 with « No errors validating archive at 'build/ios/ipa/MyWeli-consumer.ipa'. », for
  `com.myweli.app`, short version 0.0.1, bundle version 1007, and `"warnings" : [ ]`. The logs of the
  validations of builds 960, 978 and 1005 hold the same sentence; the logs of the two earlier uploads
  hold « No errors uploading » instead. No log of a refused validation exists on this Mac, so what a
  refusal leaves there was not seen: the passing sentence was looked for, not the absence of an error.
  These logs hold the two identifiers and session tokens. They were read through a filter that counts
  phrases and prints matched lines with identifiers hidden; none was printed.
- *The upload,* by the owner, with the command the script prints. The end of their Terminal, pasted
  into the session: « UPLOAD SUCCEEDED with no errors », `BUILD-STATUS: VALID`,
  `BUNDLE-SHORT-VERSION-STRING: 0.0.1`, `BUNDLE-VERSION: 1007`, `BUILD-AUDIENCE-TYPE:
  APP_STORE_ELIGIBLE`, `IMPORT-STATUS: VALID`, `IS-ON-APP-STORE-CONNECT: true`, uploaded at 09:20 UTC,
  then « No errors uploading archive ». The tool's log of that run, 09:18:46 to 09:22:24 UTC, holds the
  same lines, for `com.myweli.app`; the bytes transferred, 28 205 001, are the IPA's size, and the IPA
  had not changed since 09:06.
- **So Apple accepts a 0.0.1 for an app whose earlier builds say 0.0.2:** at the validation, at the
  upload and after processing. It was the open point of
  [store-version-per-app.md](store-version-per-app.md) §12; its §15 has the same reading.

**The tag.** Asked « Shall I make and push the tag store/ios/consumer/1007? », with « I'll do it » as
the other choice, the owner answered **« Make the tag »**. `store/ios/consumer/1007` points at
`f9389e3d`. It is a plain tag like build 978's, made with the two commands the script prints, and
pushed at 09:41 UTC. Read back with `git ls-remote`: the same commit. Its number is the commit count
of its commit, which the script requires of a store tag. From build 978's tag to it there are 29
commits. Pushing it started no workflow.

**Build 1005.** Its day, 2026-12-26, has a validation log and no upload log: it was not uploaded with
the script's tool from this Mac. TestFlight's list was not read [U]. No tag is made for it (§19.16).

**Not verified.** The build's row in App Store Connect: no page was opened [U]. That this file draws
what the shoot's debug build drew: it was installed nowhere from here [U]. Whether the Sentry commands
the script printed were run: they need the owner's token [U]. That 1007 is the build that will be
submitted: if a later one is, the comparison is read again against it.

**Still to do,** each on the owner's word: the Sentry commands; and, in the listing's lot, the version
renamed « 1.0 » → 0.0.1 and build 1007 attached to it
([app-store-forms-client.md](app-store-forms-client.md) §0 point 2 and §1).

**Later the same day: all done, and build 1007 is the one submitted.** The Sentry commands were run by the
owner; the version was renamed and the build attached; the twelve frames were read back again on that
version, twelve of twelve; and the owner sent it to App Review at 11:25 UTC
([app-store-forms-client.md](app-store-forms-client.md) §11). No frame has to be compared again. The
review notes were empty at that moment; they were added the same day, around 12:19 UTC, with decision
429's sentence, which says that the screenshots show demonstration salons.
