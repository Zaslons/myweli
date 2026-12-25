# Network time limits — nothing waits for ever, and a save never lies

| | |
|---|---|
| **Status** | **Approved 2026-12-22** (« Yes, all three steps », decisions 384–387). Step 1 merged (§12, #999), step 2 merged and live in production (§13, #1001, rev `myweli-api-00075-kpd`), step 3 merged and live on `myweli.com` (§14, #1002). The console carries step 1 since 2026-12-22, 22:37 UTC. **Left: the next build of each phone app, then the device checks of §10** |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-25 (what is live, §9 and §10) |
| **PRD ref / phase** | Performance and offline tolerance (ROADMAP Part 6) · V1 |
| **Module** | Platform: MyWeli, MyWeli Pro, the admin console, the website, the backend |
| **Origin** | The owner's iPhone check of build 960, 2026-12-22: in plane mode « Réessayer » showed the skeleton « for a very long time ». Then: « analyze if it needs such limit in other parts too » |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails · myweli-web-guardrails · myweli-verification-guardrails |
| **Builds on** | [android-http3-transport.md](android-http3-transport.md) (the one shared client) · [write-idempotency.md](write-idempotency.md) (the key that makes a save safe to repeat) · [session-refresh.md](session-refresh.md) · [backend-session-end.md](backend-session-end.md) · [app-failure-messages.md](app-failure-messages.md) · [web-consumer-network-failure.md](web-consumer-network-failure.md) |

## 1. Goal & scope

**The goal.** When the network does not answer, the person knows within 15 seconds and can try
again. When a *save* gets no answer, the app never says that it failed if the server may have done it.

**In scope:** a limit on every request of the two apps, the admin console and the website; the
sentence for a save without an answer; session renewal; the server's own calls to outside services.

**Out of scope:** working offline (a cache of the last figures); a new network stack for the iPhone
(Q5 of the HTTP/3 spec); sending photos in pieces; everything §2.3 lists as « leave as it is ».

## 2. What is true today

Read in the code on 2026-12-22 (`main` at `702a06ca`), in 30 days of production logs, and with the
probe of §2.4. What is not measured says so.

### 2.1 Where nothing limits the wait

| # | Where | What happens today | What the person sees | Verdict |
|---|---|---|---|---|
| 1 | **Both apps and the console, every read and every save.** `buildPlatformClient() => IOClient()` and the Cronet client carry no limit (`mobile/lib/core/net/platform_clients_io.dart`); `AppConstants.apiTimeout` (30 s) is declared and **read by nothing** | The phone's own limit decides. An address that cannot be reached took **75.0 s** to fail (measured, `dart:io` on the Mac). A server that accepts and then says nothing was still being waited for when the 20 s probe ended | The skeleton, or a button that spins | **Fix** |
| 2 | **Session renewal** (`RefreshingHttpClient._exchange`). All requests share one renewal, so one that hangs holds them all | Same wait. And if the server renewed but its answer was lost, the phone keeps the **old** renewal token. The server accepts that one again for **30 s** only (`kRefreshReuseGrace`); later, it treats it as stolen and ends the session | A long wait, then possibly signed out for no reason | **Fix** (§5.3) |
| 3 | **Sending a photo or a document** to storage (`api_image_upload_service.dart`, `api_pro_kyc_service.dart`, the deposit screenshot) | No limit | The progress bar stops | **Fix**, by size |
| 4 | **Photos on screen.** The 12 s limit covers the *start* of the answer only (`TimeoutCacheManager`) | A photo that stops halfway waits for ever (case 4 of the probe) | The shimmer never ends | **Fix**, comes with n° 1 |
| 5 | **Map tiles** (`carto_basemap_layer.dart`) | No limit | A grey square | **Fix**, comes with n° 1 |
| 6 | **The website, browser → our web server.** `send()` in `web/lib/api/network.ts`, and `web/lib/pro/upload.ts` | The browser's own limit | The skeleton, or a button that spins | **Fix** |
| 7 | **The website, web server → API.** `lib/bff.ts`, `lib/bff-pro.ts`, `lib/auth-bff.ts`, the nine routes that call `fetch` themselves, `lib/api/client.ts` | Node waits 300 s for an answer to start ([undici](https://undici.nodejs.org/GettingStarted)); a function may run 300 s ([Vercel](https://vercel.com/docs/functions/limitations)) | Same | **Fix** |
| 8 | **The server → the website's rebuild** (`HttpSiteRebuildNotifier`), *waited for* inside the request: approve, suspend and restore a salon, « Remettre en ligne », the deletion of a Pro account whose salon is online | **Every time, about 8 s:** the five admin actions that sent one in 30 days took 7.7, 8.2, 8.5, 8.6 and 8.7 s. The one that skipped it (« cooldown ») is not among the requests over 2 s | A button that spins 8 s | **Fix, seen in production** |
| 9 | **The server → Google's and Apple's public keys**, at sign-in (`jwks_cache.dart`) | No limit. Kept once read, so rarely asked | A sign-in that hangs | **Fix** |
| 10 | **The server → e-mail** (Resend), waited for when a code is asked | No limit. 0.25 s at worst this week | « Recevoir le code » spins | **Fix** |
| 11 | **The server → storage** (check, copy, delete), waited for when a deposit, a photo, a review photo, a logo or a KYC file is saved | No limit | The save spins | **Fix** |
| 12 | **The server → push** (FCM and its token), SMS, WhatsApp | No limit. A booking does not wait for them (`unawaited`), but the reminder job does | Nothing; one hung call would hold up the other reminders | **Fix**, small |

### 2.2 A second problem: saves that can be made twice

A limit makes « no answer » more frequent, so what follows it must be right. Today every save
without an answer says « Pas de connexion. Réessayez. », even if the server did it.

| Kind of save | Which | A second try today |
|---|---|---|
| **Protected by a key** | Book, book for a client, add a note, invite a member | Safe: the app asks again by itself and the server replays its first answer |
| **Same result twice** | Every edit (salon, hours, deposit rule, photos, preferences, role, tags), favourites, « lu », the deposit screenshot, a review, putting a salon online | Safe |
| **Refused the second time** | Accept, refuse, complete, no-show, cancel (the booking has already moved: `invalid_state`), add a client (`client_exists`, their own card), delete (`not_found`) | Harmless, but the person reads an error about something that worked |
| **Done twice** | **Add a service, add a team profile** (`createService`, `createArtist`: the server creates again, with no check) | **A duplicate in the salon's list** |

The console already does it right for money: « Le paiement a peut-être été enregistré : vérifiez
dans le Journal avant de recommencer. »

### 2.3 Already limited, or better left alone

| Where | Why nothing changes |
|---|---|
| The version check at opening (1.5 s), the session at MyWeli Pro's opening (1.5 s), signing out (5 s on the apps and the website), removing the phone's push token (5 s), the re-read after a review (10 s) | Already bounded, and shorter than the new limits: the shorter one wins |
| Location (the permission and the position) | Already bounded, on its own terms |
| The Google and Apple sign-in windows | The person is busy in them; a limit would close a window in use |
| The website's middleware (2 s) | Already bounded |
| Pictures in the admin console | The browser loads them by itself, outside our code |
| The server: Apple tokens (5 s), account erasure (5 s), KYC deletes, rate limits (2 s), keys of saves (2 s), migrations | Already bounded |
| The server's database, 15 s to connect and 5 min per query (the library's defaults) | A pool-wide query limit is refused on purpose (`postgres_rate_limiter.dart`): it would also cut the wait for the schema lock. **Seen:** Google restarted the database for maintenance on 5 and 7 December, for about two minutes each time; reads then took 15 to 26 s and failed. The app's 15 s limit covers what the person sees |
| Cloud Run's 300 s and Cloudflare's front door | They are the outer walls. The nightly jobs need the room, and every caller will now give up long before |

### 2.4 The probe: which kind of limit works

Five ways to limit a request, against a local server and an address nobody answers, all set to 3 s,
stopped at 20 s (`dart:io`, `http` 1.6.0, 2026-12-22).

| Way | Cannot connect | Connected, no answer | Stops halfway | Slow, 2 s | Slow but moving, 4.5 s |
|---|---|---|---|---|---|
| Today: nothing | still waiting | still waiting | still waiting | OK | OK |
| The library's « abort » alone | **still waiting** | 3.0 s | 3.0 s | OK | **cut, wrongly** |
| `connectionTimeout` alone | 3.0 s | **still waiting** | **still waiting** | OK | OK |
| A limit on the start of the answer (the photos today) | 3.0 s | 3.0 s | **still waiting** | OK | OK |
| **Proposed: a limit on the start, and one on silence** | 3.0 s | 3.0 s | 3.0 s | OK | OK |

Only the last way ends every dead wait **and** lets a slow answer that still moves arrive.

### 2.5 The room we have

One week on the production server (15 to 22 December): 9,013 reads, 99 % under **0.10 s**, the
slowest **0.55 s**. The slowest save from the apps and the website: **0.25 s** (70 saves; the console's are in n° 8). The largest answer: **14 KB**. So a
limit of 15 s leaves more than 14 s to the network alone.

## 3. The rule

**Two limits per request: the time until the answer starts, and the longest silence once it has
started.** A slow answer that keeps coming is never cut.

**Whoever waits gives up last.** The server gives up on an outside service first, then the web
server on the API, then the phone or the browser. Otherwise the person reads « no answer » about
something still being done. A booking can carry a deposit screenshot that the server checks in
storage, so storage gets 10 s, under the 12 s and the 15 s above it.

| Request | Phone and console, browser | Web server → API | Silence |
|---|---|---|---|
| A read | **15 s** | 12 s | 15 s |
| A save protected by a key | **15 s, asked again once by itself** (30 s in all) | 12 s | 15 s |
| Any other save, a sign-in, a code | **30 s** | 25 s | 15 s |
| Session renewal | **10 s, answer included, asked again once at once** (20 s in all, inside the 30 s) | 5 s, asked again once | none: the 10 s cover it all |
| A photo or a file sent | **30 s + 1 s per 40 KB** (300 KB: 38 s · 2.4 MB: 91 s · 5 MB: 158 s) | — (goes straight to storage) | 15 s |
| A photo shown | 12 s, as today | — | 15 s, new |
| A map tile | 15 s | — | 15 s |

| Server → outside | Limit | When it is reached |
|---|---|---|
| Google's and Apple's keys | 5 s | The keys already held stay in use; without any, the sign-in is refused, as today |
| E-mail | 10 s | As a failed send today |
| Storage | 5 s per call, 10 s per request | « storage_unavailable », as today |
| Push, SMS, WhatsApp | 10 s | Counted as failed; the next person's is sent |
| The website's rebuild | **2 s of waiting**; the call itself is left to finish | The action answers; the log line says it was sent without waiting for the answer |

## 4. What the person sees

### 4.1 A read
Nothing new: the same screens, sooner. « Chargement impossible » (or the screen's own title), « Pas
de connexion. Réessayez. » and « Réessayer », after 15 s at most instead of a minute or more. In
plane mode with nothing else connected it stays immediate.

### 4.2 A save
| Case | What is said |
|---|---|
| Protected by a key | Nothing: the app asks again by itself. If there is still no answer: « Pas de connexion. Réessayez. », and « Réessayer » stays safe |
| Any other save, the phone could not connect | « Pas de connexion. Réessayez. », as today |
| Any other save, **the limit was reached** | **New:** « Pas de réponse. C'est peut-être enregistré : vérifiez avant de réessayer. » On a booking, the page is read again behind it, so the status on screen is the true one |
| A sign-in, or a code asked for | « Pas de connexion. Réessayez. », as today: there is nothing to go and check |
| « Paiement reçu » in the console | Its own sentence, as today |
| Done twice today (service, profile) | They get a key (§5.4) and move to the first line |

One rule for every save without a key, not a list of screens: the sentence is true for all of them,
and nobody has to remember to add the next one.

What was typed is always kept. The button works again as soon as the limit is reached.

### 4.3 Edge cases
- **The answer comes after the limit.** It is dropped: it changes nothing on screen, and the next
  read tells the truth.
- **The phone is locked during a request.** On return, the limit may already be over: the screen
  shows its error and « Réessayer », never an endless skeleton.
- **The session must be renewed first.** Worst case for a read: 15 + 20 + 15 s. It needs a network
  that answers, dies, then answers again.
- **A very slow but working line** (2G): the answer starts within 15 s or it does not. After that
  only silence counts.
- **A hotel or airport login page:** already handled as an unreadable answer; the limit covers the
  page that never comes.
- **200 % text, screen readers:** no new component; the new sentence goes through the existing
  message, announced as today.

## 5. How it is built

### 5.1 One place for the apps and the console
`_SharedClient.send` (`mobile/lib/core/net/app_http_transport.dart`) is the one door for every
request, photos and map included. It asks a pure function, `NetworkLimits.forRequest(request)`,
which reads the method, the path, the presence of `Idempotency-Key` and the size of the body, and
returns the two limits. No service changes its calls.

- The request is sent with the library's « abort », so the phone closes the connection when it gives
  up (`http` 1.6.0 on the iPhone and in the console; `cronet_http` 1.10.1 on Android: both support it).
- The abort does not work while connecting (§2.4), so the limit also races the call, and
  `HttpClient.connectionTimeout` (15 s) cleans up behind it on the iPhone.
- `AppConstants.apiTimeout`, and the three comments that say nothing reads it, go.

### 5.2 « No answer » is told apart from « no connection »
A save that reaches its limit comes back as a made-up `504 {"error":"no_answer"}`, the way
`session_unavailable` already does. `sendIdempotent` already treats a 504 as a lost answer and asks
again; `errorFromResponse` gives the new sentence, **before** a service's own wording. A read that
reaches its limit stays `null`.

**The code stays `network` in both cases; only the sentence changes.** Four places decide on that
code: the payment sentence of the console (`markSubscriptionPaid`), « may have landed » at sign-up
(`_mayHaveLanded`), the second try of a notification marked as read (`_persist`), and changing
salon. A new code would have switched the first three off in silence. A test holds each one.

### 5.3 Session renewal
On no answer, the app asks again **once, at once**, with the same token. Both tries end within 20 s,
inside the server's 30 s, so a lost answer no longer costs the session. The server's rule does not
change, and neither does « one renewal at a time ».

*What stays:* if both answers are lost **and** the server renewed, the next try is refused and the
person signs in again, as today. In 30 days the server saw 65 renewals, 19 repeats accepted inside
the 30 s, and **1 session ended for a late repeat** (24 November). Whether a lost answer caused that
one is not known.

### 5.4 The server
- Each outside call gets its limit from one file of constants. All go through the existing « failed »
  branches: no new error reaches the apps.
- The rebuild: wait 2 s at most, do not cancel the call, keep the log words `sent / FAILED / skipped`
  that the alert reads. **To check on the real service before the deploy:** that a rebuild still
  starts when nobody waits for Vercel's answer.
- `POST …/services` and `POST …/artists` accept `Idempotency-Key`, as the four others do (same
  table, no migration). The app and the website send one.

### 5.5 The website
- `send()` and `sendIdempotent()` in `lib/api/network.ts` take the limits of §3. At the limit, a read
  gives status 0, which every page already handles; a save gives 504, which `sendIdempotent` already
  asks again.
- `writeFailureMessage()` (one function, used in 23 places) says the new sentence for a 504.
- One helper for the web server's calls (`lib/bff.ts`, `lib/bff-pro.ts`, `lib/auth-bff.ts`, the nine
  routes). At the limit: 502 for a read, 504 for a save.
- The public pages (`lib/api/client.ts`) get 12 s. A build that cannot read the API still fails
  closed, as today.

## 6. Security
- **Renewal tokens:** the second try sends the same token to the same server inside the existing
  30 s. The detection of a stolen token is unchanged (T-rows of `docs/BACKEND.md` §7 untouched).
- **Keys on two more routes:** scoped to the account and the route, as the four others.
- **Less to abuse:** a caller can no longer hold a server request open through a slow outside service.
- Nothing new is logged; the limit's log line carries the kind of request, never an address or a body.

## 7. Performance
- No extra request in the normal case, and no cost at opening.
- Publishing, suspending and restoring a salon: from about 8 s to about 2 s.
- The limits are constants in one file per project, so a change is one line.

## 8. Tests
Each one is watched failing first (the change removed), and the record goes in the pull request.

- **The limits:** one test per line of §3, and a control: a slow answer that keeps moving is not cut.
- **The five bad networks of §2.4**, against a real local server, with short limits. The server must
  not hold back its pieces: the first version of the probe did, and gave a false result.
- **Every request goes through the door:** a source test fails if a new `http.Client()` or `IOClient()`
  appears outside `core/net`.
- **Saves:** a limit on a keyed save asks again once and only once, with the same key; on another
  save it gives the new sentence, and a booking is read again; what was typed is kept. The four
  places of §5.2 still work.
- **Renewal:** a lost answer is asked again within the 30 s and the person stays signed in; two lost
  answers keep the session on the phone; ten requests at once still make one renewal.
- **Security, negative:** a repeat after 30 s still ends the session; a key of one account never
  replays for another on the two new routes.
- **The order of §3:** a test compares the numbers of the three projects, so nobody can make the
  server wait longer than the phone.
- **The server:** an outside service that never answers, for each line of its table.
- **On the devices:** iPhone and Galaxy, plane mode with Wi-Fi left on, then a Wi-Fi without internet.

## 9. Order of work
| Step | What | Reaches people |
|---|---|---|
| **1** | The apps and the console: §5.1, §5.2, §5.3. After the console's open pull request (#998), which works on the same payment screen | The next build of each app; ~~the console's next deploy~~ the console, live since 2026-12-22 at 22:37 UTC (`c6e0ee96`, run 51187757914) |
| **2** | The server: §5.4 | A production deploy, on the owner's yes |
| **3** | The website: §5.5, and the two new keys on the app and the website | ~~On merge~~ live since 2026-12-22 at 20:59 UTC (#1002, `09973910`); the app's part in the next build |

Each step is one pull request and is safe alone, in this order. Build 960 stays online: nothing here
is broken enough to hurry a build. **Way back:** the previous build, server revision or web deploy.

**The risk that matters most:** cutting a line that is slow but works. On one Orange
fibre line the iPhone connects « slowly » (HTTP/3 spec, R6), and **how slowly was never measured**.
Hence 15 s rather than 10 s, and a check on that network before the numbers are called final.

## 10. Done means
- [x] §3's numbers in code, §8's tests green and each watched failing. *(#999, #1001, #1002.)*
- [ ] In plane mode with Wi-Fi on, « Réessayer » ends within 15 s on the iPhone and on the Galaxy.
- [ ] Suspending a salon answers in under 3 s in production, and the site still rebuilds. *(2026-12-25: waits
      for the next approval or suspension of a salon.)*
- [x] `docs/api/openapi.yaml` names the key on the two routes; `docs/BACKEND.md` and `docs/WEB.md`
      state the rule « whoever waits gives up last ».
- [x] BACKLOG batch, roadmap entry, this status updated.

## 11. Questions for the owner — answered 2026-12-22: « Yes, all three steps »
All four as recommended: decisions **384** (Q1), **385** (Q2), **386** (Q3), **387** (Q4) in
[BACKLOG.md](../BACKLOG.md) §2.

| # | Question | Recommended |
|---|---|---|
| **Q1** | The waiting times: 15 s to load, 30 s to save? | **Yes.** 10 s would feel faster but could cut a slow line that works |
| **Q2** | The new sentence: « Pas de réponse. C'est peut-être enregistré : vérifiez avant de réessayer. »? | **Yes**, for every save without a key that reached its limit |
| **Q3** | Protect « add a service » and « add a team profile » against duplicates? | **Yes**, with step 2 |
| **Q4** | All three steps, or the apps only? | **All three**, one after the other |

## 12. Building step 1: what the code taught
- **`NetworkLimits.forRequest` and `sendWithinLimits`** are in `mobile/lib/core/net/network_limits.dart`;
  the shared client calls them. Giving up throws `NoAnswerException`, which knows whether a save was
  out. `answerOf` (`refreshing_http_client.dart`) turns it into the 504 of §5.2, for the session client
  and for the account service, which had its own copy of « nothing answered ».
- **Three POSTs are reads:** asking for the right to send a photo, the console's search by e-mail, and
  the renewal. They change nothing a person could check.
- **Two screens said nothing at all when a save failed**, so the new sentence would never have shown:
  « Accepter », « Rejeter », « Marquer comme terminé » and « Marquer comme absent » on a booking's page
  in MyWeli Pro, and « Créer la fiche » in the invitation sheet. Both now say why. On the booking's
  page the pressed button spins and the others wait, so a second press cannot be refused for the first.
- **Read again behind the message, after any failure**, not only a missing answer: a refusal often
  means that somebody else moved the booking. The client's page, the salon's page and « Ma journée »
  do it; a read that fails too changes nothing on screen, and an older answer never replaces a newer one.
- **A photo's upload keeps its own words** (« Échec de l'envoi. Réessayez. »): sending it again is safe.
- **Cronet, measured on 2026-12-22** by a throwaway app holding this very file, on an Android 16
  emulator with `cronet_http` 1.10.1, limits shortened to 3 s: an address nobody answers at, a server
  that never answers and an answer that stops halfway are each given up at 3.0 to 3.1 s; an answer that
  takes 2 s, and one that keeps moving for 7 s, arrive whole; the server sees the line closed; a 300 KB
  upload arrives with its method, headers and body. `dart:io` gives the same answers there. That was
  plain HTTP/1.1 to a local server: **not** HTTP/3, not the real API, not a real phone.
- **Not verified: any device.** Plane mode, a Wi-Fi without internet and HTTP/3 on a real network are the
  device checks of §8, on the next build of each app.

## 13. Building step 2: what the server taught
- **One file, two tools.** `backend/lib/src/net/outside_limits.dart` holds the numbers of §3,
  `LimitedClient` (one call: connection, answer and body included; at the limit the line is hung up) and
  `SharedLimit` (several calls for the same person, one limit). `BACKEND.md` §4.1 is the rule.
- **A limit per call was not enough.** Three claimed photos at 5 s each, or a person's four phones, one
  after the other, went past the phone's own limit. They share one now. When it runs out, a claim is
  refused with `storage_unavailable` and **nothing is deleted**, so the same request can be sent again; a
  hang in the clean-up, after every copy has landed, is still a success.
- **A timer rings up to 1 ms early.** It drops the fractions of a millisecond, so after a call given up on
  the shared limit could still show 0.7 ms, and one more call started. Harmless, and found by CI on this
  very change. Once a call is given up on, the time is now up.
- **And one shared limit was too short for many photos.** Read in production on 2026-12-22: a photo
  costs about 1.15 s (check, copy, delete). The server accepts 20 in one save, one after the other: 23 s,
  so 10 s would have refused them on every try. It now works on four at a time, which fits. Today's app
  and website send one new photo per save, so nobody was going to meet it; found by re-reading this step
  against the production log.
- **The salon's app and its browsers are told at once**, no longer one after the other.
- **The rebuild (§5.4).** The person waits 2 s at most; the call goes on. The log now says:

  | Line | Means | Alert |
  |---|---|---|
  | `sent … status=201` | Vercel answered within 2 s, or a request that left late got its answer | no |
  | `sent … status=unanswered` | the whole request is out, Vercel had not answered at 2 s | no |
  | `answered … status=201` | the late answer to the line above | no |
  | `unanswered … error=<type>` | the line broke after the request was out | no |
  | `FAILED … error=not_sent_in_time` | 2 s passed and the request had not left | **yes** |
  | `FAILED … status=404` | Vercel refused it: no build starts | **yes** |
  | `FAILED … error=<type>` | the request could not be made | **yes** |

- **Two defects found in that file, both fixed.** A hook that Vercel refused (a 4xx) was logged `sent`, so
  the alert could not hear it. And the failure line printed the exception, whose text ends with the hook's
  address, which is a secret. The 30 days of production logs kept on 2026-12-22 held neither case.
- **The two keys.** `POST …/services` and `POST …/artists` go through the same helper as the four others:
  same table, no migration, the key bound to the account. Without a key nothing changes, so the apps and
  the website already out keep working. They send one with step 3.
- **Not solved, on purpose.** A failed read of Google's or Apple's keys still waits 5 minutes before the
  next one on that instance, as before. Notices to several members of a salon still leave one after the
  other. Neither is waited for by a person beyond §3's numbers.
- **To check on the real service** (Cloud Run gives no processor between two requests): after the deploy,
  the next suspension or validation must show `sent`, **and a deployment that starts in Vercel**. The line
  `answered` may come late, or never: it is written only if the instance is still awake.

## 14. Building step 3: what the website taught
- **One file of numbers, two doors.** `web/lib/network-limits.ts` holds both columns of §3. The browser
  goes through `send()`, our web server through `ApiTime` and `askApi` (`web/lib/api-call.ts`). The limits
  are read from the request itself, so no screen has one to remember. `WEB.md` §3 is the rule.
- **One time for one person's request.** The call, a renewal of the session and the second call share the
  same 12 or 25 s. Three limits in a row would have outlasted the browser. A renewal whose line breaks is
  asked again too, as in the app: its answer is just as lost.
- **504 has one meaning in the browser: a save that may be there.** A gateway's 504 about a read, a
  sign-in, a code or the right to send a photo becomes status 0 in `send()`. A connection that breaks at
  once stays « Pas de connexion »: only the limit leaves a doubt.
- **The sentence without network changed.** [web-consumer-network-failure.md](web-consumer-network-failure.md)
  §3.1 had kept each screen's « … a échoué. Réessayez. » when nothing answered. The table of §4.2 is one
  rule for every save, so they now say « Pas de connexion. Réessayez. », as the app does. A real refusal
  keeps the screen's own words.
- **What is read again after the doubt:** a booking, on the client's page, the salon's page and the
  agenda. And the salon's photos: the next save sends the whole list, so one built on the old list would
  have removed the photo that was saved after all.
- **Found on the way, fixed.** On a client's card, a tag, a note or a deletion that failed said nothing at
  all. They say it now.
- **The two keys** go out from the website (the catalogue, and « Créer une fiche » in the two team dialogs)
  and from the app (`ProServiceProvider`, `ProArtistProvider`). In the app a profile's hours are kept by
  day number, which JSON refuses as a key: they are turned into text for the comparison only.
- **Found by the browser tests, before any merge.** Chrome gives a « 204, nothing to say » an empty body,
  where Node gives none, and a `Response` refuses to be rebuilt with a 204 and a body. Each heart and each
  account deletion worked, then said « Pas de connexion ». An empty body is now none, on every status. No
  unit test could see it: they run in Node. One now gives itself Chrome's answer.
- **Order: the server first, deployed and not only merged.** The website goes live with its merge, and it now
  asks a service or a profile again by itself. A server that does not know the key would make two. The same
  holds for the app's next build. (The rule of [write-idempotency.md](write-idempotency.md) §11.)
- **The public pages** are given up at 12 s but not cancelled. React merges the identical reads of one page
  only while a request carries no way to cancel it.
- **Seen on the built site** (`next build`, then `next start`, against an API that never answers, then one
  that stops halfway): a read 12.0 s, a save under a key 12.0 s, any other save 25.0 s, each line hung up
  (6 opened, 6 closed); the home page and a salon's page still come from the cache in 0.1 s. Control, the
  same six requests with an API that answers: 0.1 s each.
- **Not checked:** the longest time Vercel lets one of our functions run. The repo sets none. If it is
  under 25 s, Vercel answers 504 first, and the person reads the same sentence.
