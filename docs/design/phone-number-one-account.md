# One phone number on two accounts: what is true, what a number does, and the rule to hold

| | |
|---|---|
| **Module** | Cross-cutting foundation « identity & auth » ([MODULES.md](../MODULES.md)); `clients` for the two features that read a proven number. Backend (the account stores, one migration, the contract, the threat model); the admin console (one line on a client's page). **No change to the two apps or the website under the recommended answers.** |
| **Status** | **Signed off 2026-12-24: the seven answers as recommended (« Keep the plan », decisions 430–436; §0, « Your answers »).** Written 2026-12-24 on the owner's remark of the same day: « I noticed that two different accounts can have the same phone number, and I guess it is wrong ». Read the same day by an independent reviewer told to refute it: no blocker, fifteen findings, each checked in the code and folded in (§13). **The server (B22.1) is merged ([#1019](https://github.com/Zaslons/myweli/pull/1019), `e5e8a0df`) and in production since 2026-12-24, 22:59 UTC (revision `myweli-api-00079-r8v`), after the counts-only read of §9.2, each on the owner's word: §9.2 and §9.3 say what was read and what was run, §14 where the build differs from this text.** **The console's line (B22.2) is merged ([#1025](https://github.com/Zaslons/myweli/pull/1025), `1afa7550`) and the console is deployed with it since 2026-12-25, 13:20 UTC, each on the owner's word; the owner looked the same day: « it shows ». §15 says where the build differs and what was checked, §15.6 what was run after it; the one sentence it added is decision 453.** No production row was read; six counts were (§9.2). |
| **Owner** | the project owner: the answers of §0, each merge, the counts-only read, the production deploy, the console deploy |
| **Last updated** | 2026-12-25 |
| **PRD ref / phase** | FR-AUTH-001, FR-AUTH-002 (sign-in by phone code, dormant since the auth overhaul) · FR-AUTH-004 (the profile) · FR-APPT-008 (a salon-entered booking shown to its client, matched on a proven number) · V1 |
| **BACKLOG item** | Batch 22 (B22.1 to B22.4), decisions 430–436, and 453 (one sentence of the console's line, 2026-12-25); follows decision 28 (B8.2, « nothing now ») and decision 31 (B8.5, the Pro phone sign-in removed) |
| **ROADMAP entry** | [2026-12-24-phone-number-one-account-spec.md](../roadmap/entries/2026-12-24-phone-number-one-account-spec.md) (the plan) · [2026-12-24-phone-proven-one-account-server.md](../roadmap/entries/2026-12-24-phone-proven-one-account-server.md) (the server, B22.1) · [2026-12-25-console-phone-also-on.md](../roadmap/entries/2026-12-25-console-phone-also-on.md) (the console's line, B22.2) |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails · myweli-verification-guardrails · [BACKEND.md](../BACKEND.md) §3, §7 · [SYSTEM.md](SYSTEM.md) §12, §13 for the console line |
| **Related** | [auth-social-email.md](auth-social-email.md) §17 (the uniqueness dropped, on purpose) · [pro-auth-social.md](pro-auth-social.md) (the same for MyWeli Pro) · [product-questions-batch8.md](product-questions-batch8.md) §2.2, §2.5 (decisions 28 and 31) · [account-email-change.md](account-email-change.md) (B16.3: the same fault, for an e-mail address, repaired) · [client-phone-for-salon.md](client-phone-for-salon.md) (decision 297: the salon reads the number, marked not verified) · [appointment-auto-sync.md](appointment-auto-sync.md) · [clients-c1.md](clients-c1.md) (T49) · [admin-clients-page-erase.md](admin-clients-page-erase.md) (the console's Clients pages) · [auth-store-twins.md](auth-store-twins.md) (the two stores must agree) |
| **Read at** | `main` `b8f9f490` (2026-12-24) |
| **Governs** | `backend/lib/src/auth/auth_repository.dart` and `backend/lib/src/db/postgres_auth_repository.dart` (`verifyOtp`, `_findOrCreateByPhone`, `updateUser`) · `backend/lib/src/db/migrations.dart` (`0056`) · `docs/api/openapi.yaml` (`/auth/otp/verify`, `/me`, the admin client's page) · `docs/BACKEND.md` §7 (T34, a new T92) · `backend/test/infra/service_files_test.dart` (the tripwires of §3.5) · `backend/lib/src/admin/admin_user_service.dart` and `mobile/lib/screens/admin/widgets/admin_client_card.dart` (§3.4) · for the link of §3.4: `mobile/lib/providers/admin/admin_users_provider.dart` (`searchAllClients`), `mobile/lib/screens/admin/admin_user_detail_screen.dart`, `mobile/lib/screens/admin/admin_users_screen.dart`, `mobile/lib/core/utils/client_labels.dart` (§15) |

**The marks.** **[O]** observed on 2026-12-24: read in the code at `b8f9f490` at the place named, or seen
by the run or the request the line describes. **[I]** inferred from what was observed. **[U]** unverified:
§11 says who can check it. Nothing here was seen on a phone, and no production row was read: the six
counts of §9.2 were, later the same day, on the owner's word.

**Size.** Under the recommended answers: one backend pull request of medium size (two store functions,
one migration, the contract, tests on both stores), one counts-only read, one production deploy, then
one small console pull request. Under answer 1 (b) it becomes a large piece of work on five surfaces
(§3.6).

---

## 0. Questions for the owner

### What is true today, in plain words

1. **Yes, two accounts can hold the same phone number.** Two client accounts can. Two MyWeli Pro
   accounts can. A client account and a Pro account always could. **[O]**
2. **It was chosen, not an accident.** In July 2026 sign-in moved from a phone code to Google, Apple
   and an e-mail code, because an SMS to Côte d'Ivoire cost about 0,49 $. From that day the number
   stopped being the key to an account. It became a contact detail the person types, and the rule
   « one number, one account » was removed on purpose for clients and for Pros. Decision 28
   (October) confirmed it for Pros: « nothing now ». **[O]**
3. **Nobody can prove a number today.** With SMS and WhatsApp off, the server has no way to check that
   a typed number belongs to the person. Every number typed since July is stored as « not
   verified ». **[O]**
4. **A typed number opens nothing.** Nobody signs in with a number. And the server joins records by
   number only for a number that was **proven**: a booking a salon entered by hand appears in the
   client's app, and a salon's client file takes the number, only then. A typed number does neither.
   So two accounts with the same typed number do not see each other's bookings, and neither can enter
   the other. **[O]**
5. **What a typed number does do today:** the salon reads it on that client's bookings, marked « non
   vérifié » (decision 297); our console shows it, marked « Numéro non vérifié », and its Clients
   search lists every account that carries it; the website suggests a Pro's account number when
   they add a salon. **[O]**
6. **One real fault was found, and it is closed today.** The old « sign in by phone code » still
   exists on the server for clients, switched off. As written, a person who proves a number would be
   signed into an account that had only **typed** that number, someone else's included. I ran it in a
   test, on the store the tests use: it happens (§2.4). It cannot be reached in production today:
   the door answers « disabled » (seen on the live server) and no message can be sent. The same
   fault on the Pro side was removed in October (decision 31). **[O]**
7. **How many accounts share a number in production is not known.** That needs a read of production,
   which waits for your word (question 6). **[U]**

### The questions

1. **A typed number, not proven: may two accounts hold the same one?**
   - **(a) Yes, as today.** *Recommended.*
   - **(b) No: the server refuses a number that another account already holds.**

   Why (a). Refusing a typed number does not protect anyone, because a typed number opens nothing
   (fact 4). And it costs four things:
   - **It tells strangers who has an account.** Anyone signed in could type any number and learn
     from the refusal that this number is on MyWeli.
   - **It lets someone block a number.** Whoever types a number first keeps it, and the real holder
     cannot prove it is theirs while SMS is off. Our support would have to decide who is right with
     no proof.
   - **It refuses honest people.** One person who signed in with Google, then with Apple while
     hiding their address from us (Apple offers it), has two accounts and one phone. A mother and a
     daughter share a phone. Today both work.
   - **It blocks the door.** The app and the website do not let a client in without a number. A
     refused number means a person who cannot finish signing in, or who types a false number to get
     through, which is worse for the salon than a shared one.

   **What neither answer gives.** A salon counts a client's absences per account. A client with
   absences who opens a second account starts at zero there, whatever number they type. Answer (b)
   would not stop it: nothing checks that the number is theirs, so they would type another one. Only
   proven numbers can, and that is for the day SMS returns (§7).

   If you choose (b), §3.6 says what it takes: a refusal sentence in the app and on the website, a
   limit on tries, and a rule for the accounts that already share a number.

2. **A proven number belongs to one account.** The rule worth having is: once a number is **proven**
   (by a code received on that phone), it is proven for one account only. *Recommended: yes, and
   write it into the database now*, so that no future code can break it by mistake. It changes
   nothing anyone can see today, since nothing can prove a number. It needs the read of question 6
   before its deploy.

3. **The old sign-in by phone code (clients), switched off today.**
   - **(a) Repair its rule now, and keep it switched off.** *Recommended.* After the repair, proving
     a number opens only the account that already holds that number **as proven**. An account that
     only typed the number is never opened and never marked proven. If no account holds the number
     as proven, a new account is created, as today.
   - **(b) Remove it now**, as was done for Pros in October, and rebuild it the day SMS returns.
     No door is left to open: on the server, on the website (two addresses that pass a phone code
     on to the server and are closed only by the server's switch) and in the app (two screens no
     button leads to).
   - **(c) Leave it.** The switch stays the only protection.

   **What (a) does not do: it does not make that sign-in ready to switch on.** Every client account
   made since July holds its number as typed. Switched on after the repair, a client who signs in by
   phone would get a new, empty account, not their own. Nobody is harmed, but it is not what a
   client expects, and joining the two is a decision of §7. So under (a) it stays off until §7 is
   decided, and a test turns red if someone switches it on before (question 7).

   **Why (a) and not (b), when you chose removal for Pros.** A Pro's number never needed proving and
   nothing on the Pro side reads a proven number. For clients two features do (fact 4), so the rule
   « who holds this number as proven » must exist and be right whichever answer you give. (b) is
   the cleaner end, and about three times the work now: the server, the contract, the website and
   the app, and the server's tests, which create their test accounts through this sign-in (36 calls
   in 13 test files **[O]**). It would be rebuilt later in any case.

4. **MyWeli Pro accounts.** At sign-up the form asks « Téléphone du salon », « Le numéro que vos
   clients appellent ». It becomes the first salon's number, which the owner edits later in « Profil
   du salon ». A copy stays on the account; it cannot be edited (decision 28), and it is shown again
   in one place only, as the suggested number when the Pro adds a salon on the website.
   *Recommended: nothing changes, two Pro accounts may hold the same number.* Two associates give
   the same salon line; one person may hold two Pro accounts. No Pro number is ever « proven », and
   no Pro sign-in reads a number since October. It comes back with B8.2, the day SMS returns.

5. **The admin console.** Today « Clients » → search by number lists every account carrying it, each
   marked « Numéro non vérifié ». A client's page does not say that the number is also elsewhere.
   *Recommended: one line under the number on a client's page, when it applies:*

   > « Ce numéro figure aussi sur 1 autre compte client. » · « Ce numéro figure aussi sur 3 autres
   > comptes clients. »

   with a link « Voir ces comptes », which opens the Clients list searched on that number. It is for
   our team only. It makes a shared number something the console says, instead of something one
   notices. It also shows a banned person who came back under another address with the same number.
   Its own small console pull request, after the server. *Not recommended now:* the same for Pro
   accounts (a shared salon line is ordinary), and banning by number (anyone could get a number
   banned by typing it).

6. **The accounts that already share a number, and the read of production.** *Recommended: nothing
   stored is changed*, whatever the other answers: no number is removed, no account is merged, no
   one is written to. And **one counts-only read of production, on your word, before the server's
   deploy** (§9.2): how many numbers are on more than one client account, the same for Pro accounts,
   how many accounts hold a proven number, whether any number is proven on two accounts, and whether
   the fault of fact 6 ever fired (a proven number on an account that was made with Google, Apple or
   an e-mail code). The last two must be zero for question 2's rule to go in: the rule would
   otherwise lock the wrong account in as a number's holder. I expect zero for both (§2.5) but have
   not seen it. The read prints counts only: no number, no name, no address.

7. **For the day SMS or WhatsApp returns: what must be decided first, and how it cannot be
   forgotten.** Seven things are left for that day (§7). Among them: how a signed-in person proves
   their number; what happens to the typed copies of a number once someone proves it; **whether
   messages go only to proven numbers** (as written, a reminder would go to a typed number: a
   stranger's phone, paid by us **[O]**); and the invented numbers of the demo salon, which have the
   shape of real Ivorian numbers **[O]**. *Recommended: write them in the backlog, and make two
   tests turn red the day someone switches phone sign-in or message sending back on*, each with a
   message that points here. One of the two exists already for another reason; it gains this one.
   A sentence in a document is not a reminder; a red test is.

**If all seven are « as recommended »:** one server pull request (questions 2, 3, 7, and the count
the console needs), the read, the deploy on your word, then the console's line (question 5). Nothing
changes for a client or a salon. No new app build.

### Your answers (2026-12-24)

You first asked: « what do you think ? isn't it better to make a number unique from now ? analyse
the plus ans misuses ». The answer given to you, beyond question 1 above:

- **What « unique from now » would give:** cleaner data (a search by number returns one account); a
  small brake on a second account opened out of habit; fewer typed copies to sort out the day SMS
  returns.
- **What it would cost, beyond the four costs of question 1:**
  - It does not stop the person one wants to stop. A client with absences, or a banned one, types
    another number, since nothing checks it. And the trace is lost: today such a person tends to
    type their real number again, and the console's line of question 5 shows it on both accounts.
  - « From now » leaves the accounts that already share a number. The database cannot hold a rule
    its own rows break, so either the rule lives in the code only, or stored numbers are changed
    (question 6 says they are not).
  - A person who receives a number its previous holder left on an old account is refused for good.
    Operators hand unused prepaid numbers on again; the Ivorian rules were not checked. **[U]**
  - It does not close the fault of fact 6, which is about proven numbers: a typed number that is
    unique is still no proof of who holds the phone.
- **When the answer changes:** the day a code can be sent. Then whoever proves a number holds it,
  and its typed copies give way (§7, item 2).

You answered **« Keep the plan »**. That word answers question 1 directly. It is taken as your answer
to the other six too, as recommended, and that reading was said back to you the same day, before
the build started.

| # | Question | Your answer | Decision |
|---|---|---|---|
| 1 | A typed number on two accounts | **Yes, as today.** The server refuses no number because another account holds it. | 430 |
| 2 | A proven number belongs to one account, written into the database now | **Yes** (migration `0056`), after the read of question 6. | 431 |
| 3 | The clients' old sign-in by phone code | **Repaired, and kept switched off.** Not ready to switch on until §7 is decided. | 432 |
| 4 | MyWeli Pro accounts | **Nothing changes.** | 433 |
| 5 | The console's line on a client's page | **Yes**, in its own console pull request, after the server. | 434 |
| 6 | The accounts that already share a number | **Nothing stored is changed.** The counts-only read of production still waits for your word on the day. | 435 |
| 7 | The day SMS or WhatsApp returns | **Yes:** the seven decisions in the backlog (B22.3), and two tests that turn red on a switch-on. | 436 |

---

## 1. Goal & scope

**Goal.** Say exactly what a phone number is on a MyWeli account today, decide the rule, and close
the one path that would break it.

**The rule proposed.** A number is contact data that a person types. Typed numbers may repeat. A
number becomes a **key** only when proven, and a proven number is a key to **one** account. Nothing
that trusts a number may read a typed one.

**In scope.**
- Client accounts (`users`) and Pro accounts (`provider_users`), separately.
- The dormant client sign-in by phone code, on both stores (Postgres, and the in-memory twin the
  tests run on).
- The database rule for proven numbers.
- What the admin console says about a shared number.
- What is left for the day SMS or WhatsApp returns, and the tripwires.
- The alternative, a refusal of typed duplicates, described so the choice is informed (§3.6).

**Out of scope.**
- Proving a number (« vérifier mon numéro »), and sign-in by phone: they need a message channel,
  which waits for the company's registration (§7).
- An editable Pro account number (B8.2).
- The salon's own number: it belongs to the salon's page and may be anything the owner types.
- Any change to stored numbers.
- The two apps' unrouted phone screens and the website's two unused phone routes: they stay as they
  are under 3 (a), and are listed in §2.6.

---

## 2. What is true today

### 2.1 The two decisions that made it so

| Fact | Where | Mark |
|---|---|---|
| `0022_auth_social_email` makes `users.phone_number` nullable, **drops `users_phone_number_key`**, adds `phone_verified` (default false) and marks every account existing that day as proven (« Existing accounts proved their number via SMS-OTP ») | `backend/lib/src/db/migrations.dart:503-543` | [O] |
| `0023_provider_auth_social` **drops `provider_users_phone_number_key`**; the Pro number stays required, as « salon contact » | `migrations.dart:545-577` | [O] |
| The spec of the day says it in words: « phone is contact data, not identity; two accounts may share a contact number » | [auth-social-email.md](auth-social-email.md) §17 | [O] |
| Decision 28, B8.2: the Pro account phone, « nothing now », to be decided with phone sign-in's return | `docs/BACKLOG.md:138`, `:1172` | [O] |
| Both tables keep an ordinary, non-unique index on the number | `migrations.dart:532-533`, `:566-567` | [O] |

### 2.2 Client accounts: where a number is written

| Path | What it does | Where | Mark |
|---|---|---|---|
| `PATCH /me` (the app's phone step and « Modifier le profil »; the website's phone step, `/mon-compte` and the booking form) | Checks the **format** only (`invalid_phone`). Stores it. A changed number becomes not proven. **Nothing compares it with another account.** | `backend/routes/me/index.dart:52-56`, `:109-114`; `postgres_auth_repository.dart:581-616` | [O] |
| The same, seen: two accounts made by e-mail code store the same number, both not proven | a throwaway test on the in-memory store, §2.4, observation 1 | [O] |
| The store-review client account | Signs in with a fixed fictional number, stored not proven | `postgres_auth_repository.dart:619-657` | [O] |
| The sign-in by phone code (closed) | The only code that marks a number proven | `postgres_auth_repository.dart:692-720` | [O] |
| No error code for « number already used » exists | grep of `phone_taken`, `phone_in_use`, `phone_exists` over the repository: nothing; `PATCH /me` documents one 409, `email_change_requires_code` | `docs/api/openapi.yaml:540-611` | [O] |

The number is **required to get in**: the app blocks after sign-in until one is saved
(`mobile/lib/screens/auth/login_screen.dart:118-126`, « Sans numéro, la connexion est annulée. »),
the website does the same (`web/components/auth/LoginOptions.tsx:70-79`), and neither books without
one (`mobile/lib/screens/booking/booking_confirmation_screen.dart:191-210`). **[O]**

### 2.3 What reads a client's number

| Reader | Proven only? | Where | Mark |
|---|---|---|---|
| The client's booking list also returns the bookings a salon entered by hand with that number (FR-APPT-008) | **Yes.** The number is passed only when `phoneVerified`; it is read from the account, never from the request | `backend/routes/appointments/index.dart:107-116`; `postgres_appointment_repository.dart:105-126` | [O] |
| A booking made in the app or on the site never carries a number of its own, so that match reaches salon-entered bookings only | `booking_service.dart:315` (`clientPhone: null`), `:418` (the manual path) | [O] |
| A salon's client file takes the number of a client who booked in the app, at that client's **first** booking there | **Yes.** And only when no walk-in's file at that salon already holds the number; no code merges the two files (the one-time fill of `0024` did, once). The file's number is a copy: it is cleared when the account is erased, and **not** when the account changes its number (§7, item 6) | `backend/lib/src/clients/clients_service.dart:460-487`, `:684-714`; `migrations.dart:633-665` | [O] |
| The console's list of a client's ways in shows « phone » | **Yes** | `backend/lib/src/admin/admin_user_service.dart:418-423` | [O] |
| The salon reads the number on a booking of its client, for 30 days after the appointment | **No**, by decision 297: it is shown, marked not verified, and never copied into a key | `clients_service.dart:566-598` | [O] |
| The admin console: the Clients list, a client's page, and the list's search (« Nom ou téléphone… »), a substring match that returns every account carrying the text | **No**; each is marked « Numéro non vérifié » | `postgres_auth_repository.dart:816-860`; `mobile/lib/screens/admin/admin_users_screen.dart:211-212`; `mobile/lib/core/utils/client_labels.dart:15` | [O] |
| The console's « Trouver par e-mail », « Bannir », « Effacer le compte » | By address or by account, **never by number** | `backend/routes/admin/users/lookup.dart`; `backend/routes/admin/users/[id]/` | [O] |
| A booking's messages (confirmation, reminders by WhatsApp or SMS) | **No.** A salon-entered booking: the number the salon typed, which is the purpose. Any other booking: **the account's number, proven or not.** Off today: `MESSAGING_PROVIDER=disabled` | `backend/lib/src/messaging/booking_notifier.dart:158-166`; `infra/gcp/service.yaml:132-133` | [O] read, not run |
| The objection to promotional messages (`messaging_opt_out`) | Kept by number, not by account, so it would cover every account carrying the number. **Nothing writes it today**: its one writer has no caller | `migrations.dart:405-411`; `backend/lib/src/messaging/messaging_service.dart:34-37`, `:98-99` | [O] |

So for two client accounts with one **typed** number: neither sees the other's bookings, neither can
enter the other, a salon's file takes neither number, and the console lists both. **[O]** for each
line above; **[I]** for the sum.

`docs/BACKEND.md` §7, row T34, says « everything phone-trusting keys on `phone_verified` ». The
booking's messages do not (the table's line on messages). It is harmless while sending is off, and
it is one of the seven things of §7.

### 2.4 The dormant sign-in by phone code: the fault, observed

**The code.** `POST /auth/otp/verify` → `verifyOtp` → `_findOrCreateByPhone`:

```
SELECT * FROM users WHERE phone_number = @p LIMIT 1
→ found: if not proven, UPDATE … SET phone_verified = true; sign in as that account
→ not found: create an account holding the number as proven
```

No `phone_verified` condition and no order (`postgres_auth_repository.dart:692-720`). The in-memory
twin keeps one account per number in a map, the last writer (`auth_repository.dart:1043-1060`,
`:937-957`). **[O]**

**Seen, on the in-memory store** (a throwaway test, run on 2026-12-24, not committed; kept as
`phone_probe_test.dart.txt` in the session's notes folder):

| # | Setup | Result |
|---|---|---|
| 1 | A and B sign in by e-mail code; each saves the number X | both hold X, not proven |
| 2 | A (e-mail account) types X. Someone proves X by code | **signed in as A**, with A's address; A's number now proven |
| 3 | A then B type X. Someone proves X | signed in as **B**, the last to type it |
| 4 | H proves X (an account by phone). B then types X. H proves X again | **signed in as B**, not as H; **B and H both hold X as proven** |

Observation 4 is the worst case, in two ways. The person who really holds the phone lands in a
stranger's account, and can no longer reach their own by phone. And the typist's account, where the
typist is still signed in by e-mail, is now the proven holder of a number that is not theirs: the
salon-entered bookings made for that number appear in the typist's app, and salons' client files
attach the number to the typist (§2.3, lines 1 and 3). That is the leak T26 and T49 exist to
prevent. It also answers one open point: **this is the only path that turns a number nobody proved
into a proven one**, and so the only one by which two accounts come to hold the same number as
proven. **[O]** No other code sets the flag to true from false: grep of `backend/lib`,
`backend/routes` and `backend/tool`, and each writer of the `users` row read (`loginReserved` always
writes false; `loginWithSocial`, `verifyEmailOtp`, `changeEmail`, `setStatus` and `deleteUser` do
not touch the two columns; `0022` runs once).

**One writer puts the flag back as it read it.** On Postgres, `updateUser` reads the account, then
writes the number **and** the flag on every profile save, the ones that send no number included,
from that earlier read (`postgres_auth_repository.dart:587-611`). Two consequences. Today: a save of
the name that crosses a change of number puts the old number back. The same file describes this
exact crossing for the photo, and corrected it for the photo only (`:605-608`). And with the rule of
§3.3 in place and phone sign-in on: such a save could put back a proven number that another account
has proved in between, which the database would refuse with an error 500. With the door closed it
can only restore a pair the same account once held. **[O]** read, not run. §3.2 repairs it.

**On Postgres** the rule is the same with one difference: which account a shared number opens is
whatever row the database returns first, which nothing fixes. **[O]** read; **not run** on Postgres.

**Why it cannot be reached in production today.** Two locks, each observed:
- Both routes start with the switch: `AUTH_METHODS` without `phone` → `404 auth_method_disabled`
  (`backend/routes/auth/otp/request.dart:17-19`, `verify.dart:14-16`). The serving revision
  `myweli-api-00078-b64` has `AUTH_METHODS = google,apple,email` (read from the revision itself).
  On the live server, a `POST` with an empty body answers `404 {"error":"auth_method_disabled"}` on
  both routes; the controls answer differently (`400 invalid_email` on the e-mail route, which is
  open; `404 Route not found` on a path that does not exist). **[O]**
- `MESSAGING_PROVIDER = disabled` on the same revision: no code can be delivered, and the code is
  echoed in the answer only where `ENV` is `dev`. **[O]**

**What holds the first lock in place.** If `AUTH_METHODS` were unset, phone would be **on**: the
default set includes it (`backend/lib/src/auth/auth_methods.dart:9-21`). A test pins that the
production and staging files set it, to the same value
(`backend/test/infra/service_files_test.dart:397-404`). Nothing pins that the value leaves `phone`
out. **[O]**

**Precedents.** The Pro twin of this fault was T80: removed in October (decision 31, pull request
#685). The same shape for an **e-mail address** was B16.3: an address typed into a profile, never
proven, yet every sign-in found an account by it. It was repaired, not removed
([account-email-change.md](account-email-change.md)). **[O]**

### 2.5 Can two accounts hold the same number as proven today?

Not by any open path. **[I]**, from three observations: the accounts marked proven by `0022` held
unique numbers that day (the constraint was still there when the migration started); nothing open
writes `phone_verified = true` (§2.4); and a changed number always becomes not proven (§2.2).
Whether production holds any proven number at all is **[U]**: the consumer app's audit of November
says none can exist for an account made since July
([consumer-app-release-audit.md](consumer-app-release-audit.md), FR-APPT-008), and the accounts made
before were test accounts. The read of §9.2 settles it.

### 2.6 MyWeli Pro accounts

| Fact | Where | Mark |
|---|---|---|
| The number is asked once, at sign-up, as « Téléphone du salon », « Le numéro que vos clients appellent. » | `mobile/lib/screens/provider/android/pro_sign_up_screen.dart:705-717`; `web/components/pro/ProRegisterClient.tsx:195-203` | [O] |
| `POST /auth/provider/register` checks its format only, and stores it on the account | `backend/routes/auth/provider/register.dart:40`, `:64-66`; `postgres_provider_auth_repository.dart:259-290` | [O] |
| It becomes the first salon's number | `backend/lib/src/salon_provisioning_service.dart:150-155` | [O] |
| After that the account's copy is not editable. It is the suggested number of « Ajouter un salon » on the website, appears in the data export, and is the owner's phone on the console's salon pages | `web/components/pro/AddSalonClient.tsx:77-79`; `backend/lib/src/access/salon_directory_service.dart:173`; `backend/lib/src/access/salon_owner_contacts.dart:28-34` | [O] |
| **No code finds a Pro account by its number.** The Pro phone sign-in and its table are gone (T80, migration `0043`) | grep `WHERE … phone` in the Pro stores: nothing; `backend/test/contract/batch8_phone_signin_contract_test.dart` | [O] |
| An account with no address (made before July) has its number written in the address column of its team rows, which are unique per salon | `backend/lib/src/access/membership_service.dart:38`; `backend/lib/src/salon_provisioning_service.dart:183`; `backend/lib/src/access/salon_directory_service.dart:215` | [O] |
| There is no « proven » notion for a Pro number (no such column) | `migrations.dart:101-113`, `:545-577` | [O] |
| A team member's account holds the empty text as its number, so many Pro accounts « share » that | `postgres_provider_auth_repository.dart:312-319` | [O] |

**Leftovers of the client phone sign-in outside the server** **[O]**: two app screens no route
leads to (`mobile/lib/screens/auth/phone_login_screen.dart`, `otp_verify_screen.dart`;
`mobile/lib/core/router/app_router.dart:40-42` says they are kept for the day numbers are verified);
and two website routes that no page calls (`web/app/api/auth/request-otp/route.ts`,
`web/app/api/auth/verify/route.ts`; `web/lib/booking/client.ts:11-34`). Those two routes are public
addresses all the same: each passes whatever it receives on to the server's phone route and, on
success, sets the session. Only the server's switch closes them. One sentence in the app is
out of date: `provider_exists` reads « Un compte existe déjà pour **ce numéro**. Connectez-vous. »
in `mobile/lib/services/api/api_auth_service.dart:1107-1108`, while the two sign-up screens say
« pour cette identité » (§10, found, not fixed here).

---

## 3. The design

### 3.1 The rule (questions 1, 2 and 4)

| | Typed, not proven | Proven |
|---|---|---|
| **Client account** | Any valid number. May repeat. Opens nothing, joins nothing. Shown to the salon and to our team as not verified. | One account per number, held by the database. The only key the booking list and a salon's client file read. |
| **Pro account** | Any valid number. May repeat. Not a key to an account. | Does not exist. Decided with B8.2 (§7). |

### 3.2 The sign-in by phone code, repaired and still closed (question 3 (a))

After a correct code for the number X, in one transaction:

1. **The account that holds X as proven** → signed in as that account. There is at most one (§3.3).
2. **None** → a new account is created, holding X as proven, `auth_provider = 'phone'`. As today.
3. **Accounts that hold X only typed** are not read, not signed into, not marked, not cleared. They
   keep X as typed.
4. **Two correct codes for X at the same instant** → the database refuses the second account
   (`23505` on the index of §3.3); the transaction runs again, finds the first, and signs in as it.
   Same account, never an error 500. `verifyOtp` runs again today for a deadlock only; it must ask
   for the run-again on a refused duplicate too (`retriedTransaction(…, raced: true)`,
   `backend/lib/src/db/transaction_retry.dart`).
5. A banned holder is refused as today (`account_suspended`).

**A profile save no longer writes the flag from an earlier read** (§2.4). `updateUser` touches the
number only when one is sent, and the flag is worked out by the statement itself from the row it
updates: not proven when the number changes, left as it is otherwise. No profile save can then put
back a number, or a proven state, that the account no longer holds; and none can be refused by the
index. In effect for a person: a changed number is not proven; the same number sent again keeps its
state; a save without a number leaves both alone.

**Both stores follow it.** In the in-memory twin the map « number → account » becomes « number → the
account that **proved** it ». A typed number is not in it. Four places write that map today, each
with whichever account it holds, its own or not: `updateUser` (`auth_repository.dart:949-954`),
`loginReserved` (`:973`), `deleteUser` (`:993-996`) and `_addUser` (`:1063`, which also files the
store-review account, whose number is never proven). All four change. Its one reader by number is
`_findOrCreateByPhone` (`:1044`). **[O]**

**What this does not design: it is safe, and not ready to switch on.** Every client account made
since July holds its number as typed. A client who one day signs in by phone with that number gets
a second, empty account (rule 2), and that new account then holds the number as proven. Joining the
two is « prove my number » from inside the signed-in account, which is §7's first item. Until phone
sign-in is switched on nobody meets this, and §3.5 is what keeps it off until §7 is decided.

**The routes stay closed.** Nothing changes in `AUTH_METHODS`, in the two route files' gate, or in
the contract's paths.

### 3.3 The database rule (question 2)

Migration `0056_users_phone_proven_unique`:

```sql
CREATE UNIQUE INDEX IF NOT EXISTS users_phone_proven_key
  ON users (phone_number)
  WHERE phone_verified AND phone_number IS NOT NULL
```

- It fails if production holds a number proven on two accounts: each migration is one transaction,
  nothing catches its failure, and the server does not start (`migrations.dart:1691-1714`;
  `backend/lib/src/dependencies.dart:1648`; `backend/main.dart:12`). **[O]** The new revision then
  never serves, and the one before keeps the traffic. **[I]** Postgres's refusal names the duplicated
  value, so that failure would also write a phone number into the start-up log. The read of §9.2
  comes first so that this is known beforehand, not found at the deploy.
- It holds whichever account is proven today as the number's holder. If the fault of §2.4 ever
  fired in production, that could be the wrong account. The read's line 6 looks for exactly that.
- The repaired lookup (`… WHERE phone_number = @p AND phone_verified`) reads this index.
- Its rollback line, required by `backend/test/db/migration_reversibility_test.dart`:
  `// rollback-safe:`, with the condition written in it. The one write an older image could be
  refused is the faulty one of §2.4, on a route that configuration keeps closed; with phone sign-in
  on, an older image must not be rolled back to.
- **It is never dropped by hand.** A migration already recorded is not run again
  (`migrations.dart:1697-1701`), so a dropped index would not come back and nothing would say so.
  Rule 4 of §3.2 depends on it. Going back means serving the image before; the index stays.
- No column is added. No row is changed.
- `provider_users`: nothing.

### 3.4 The console's line (question 5)

**Server.** `GET /admin/users/{id}`: the `client` object gains `phoneAlsoOn`, the number of **other**
client accounts whose number is exactly this one; `0` when the account has no number. One indexed
count (`users_phone_number_idx`). Built key by key like the rest of that answer. Not in the list's
rows (a count per row for a mark the search already gives).

*(Since B22.5, 2026-12-25: the list's rows carry it too, and the list can be narrowed to the accounts
whose number is shared. The search gives a number's accounts only once the number is known; nothing
said **which** numbers are shared. Decisions 454–461,
[admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md).)*

**Console**, under the number on a client's page
(`mobile/lib/screens/admin/widgets/admin_client_card.dart`, `_phone`), below « Numéro non vérifié »
when that line shows:

| State | What shows |
|---|---|
| No number | « Pas de téléphone », as today; nothing more |
| `phoneAlsoOn` is 0, or absent (a server before this one) | nothing more |
| 1 | « Ce numéro figure aussi sur 1 autre compte client. » + « Voir ces comptes » |
| n > 1 | « Ce numéro figure aussi sur n autres comptes clients. » + « Voir ces comptes » |

« Voir ces comptes » opens « Clients », tab « Tous », with the search filled with the number: the
existing search, which lists them. The words live in `ClientLabels`. The link is a text button of at
least 48 px in height with its own label for screen readers; the line wraps at 200 % text; no colour
carries the meaning ([SYSTEM.md](SYSTEM.md) §13). Loading, failure and « not found » are the page's
own states: the count comes in the page's answer.

*(Since B22.6, 2026-12-25: in that sentence the count is glued to the word after it, so the line can
break before « comptes » and never between « 2 » and « autres » (SYSTEM.md §13.3). The page's images
did not change. [admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md)
§3.2, §15.1, point 8.)*

**Privacy.** The search puts its text in the request's address, which the host's log keeps for 30
days; the policy already says so for the console's search (decision 296, P1). The link adds nothing
new to that: it is the search a team member would type.

### 3.5 The tripwires (question 7)

In `backend/test/infra/service_files_test.dart`, on the production and the staging service files:

1. **New:** `AUTH_METHODS` does not contain `phone`. Today the test there asks only that it is set,
   and equal in both files (`:397-404`).
2. **Already there, for another reason:** `MESSAGING_PROVIDER` is `disabled` (`:385-395`, « SMS is
   explicitly disabled in both »; its message speaks of a failure at start-up). It gains a second
   message.

Each fails with a message that names this spec's §7 and says: decide these seven things, then
change this test in the same pull request. They are meant to be edited by the pull request that
brings SMS back. The event that turns them red is « someone switches the channel on »: with §7
undecided that is a defect, and with §7 decided the same pull request edits the test, in view of a
reviewer.

**What they cannot see:** a setting changed by hand on the cloud service, outside the files. The
daily production check is where that would be caught; adding the phone route's `404` to it is listed
in §10.

### 3.6 The alternative: refusing a typed number already on another account (question 1 (b))

Not recommended. Described so that the choice is made on the facts.

- **Server.** `PATCH /me` answers `409 phone_taken` when another client account holds the number.
  Held by a unique index on every number, proven or not, so that two saves at once cannot both pass.
  A limit of tries per account per day, since each try is a question « does this number have an
  account? ».
- **What the person reads**, under the field, in the app's phone step and « Modifier le profil »,
  and on the website's phone step, `/mon-compte` and the booking form:

  > « Ce numéro est déjà enregistré sur un autre compte. Utilisez un autre numéro, ou écrivez-nous :
  > support@myweli.com. »

- **Privacy.** That sentence confirms to anyone that the number has a MyWeli account. There is no
  wording that refuses without saying so. Accepting it is part of choosing (b).
- **Support.** « Écrivez-nous » means our team decides whose number it is, with no proof from either
  side. It needs a written rule (which evidence, who decides, what is logged).
- **The accounts that already share a number.** The index cannot be created while duplicates exist.
  One of three: every duplicate cleared except the oldest account's; every duplicate cleared for
  all, and each person asked again at their next sign-in; or the rule applied to new saves only,
  with a second column to exempt the old ones. Each changes stored data or adds a permanent
  exception.
- **Where it lands.** Server (`backend/routes/me/index.dart`, both stores, a migration);
  `docs/api/openapi.yaml`; the app (`login_screen.dart`, `edit_profile_screen.dart`,
  `api_auth_service.dart`, the mock); the website (`LoginOptions.tsx`, `AccountClient.tsx`,
  `BookingFlow.tsx`); and the words in one shared file read by tests on the three sides, as
  `docs/design/fixtures/deposit-refusals.json` is. Today no screen handles a 409 on the number: each
  would show its general failure sentence. **[O]**
- **Pros.** The same on `POST /auth/provider/register` would refuse a salon's sign-up because an
  associate gave the salon's line first. Not proposed under any answer.

---

## 4. API & contract

Under the recommended answers:

| Route | Change |
|---|---|
| `POST /auth/otp/verify` | Behaviour of §3.2. Same request, same answers, same codes. Its description says which account a proven number opens. Still `404 auth_method_disabled` |
| `PATCH /me` | No change in behaviour. The description of `phone` says: typed, not proven, may be on another account, opens nothing |
| `GET /admin/users/{id}` | `client.phoneAlsoOn` (integer ≥ 0) in the schema of the client's page |
| Everything on the Pro side | No change |

**No new error code. No new sentence in the apps or on the website.** `web/lib/api/schema.ts` is
regenerated from the contract (the admin schema only).

---

## 5. Data model

- `0056_users_phone_proven_unique` (§3.3). One partial unique index. No column, no backfill, no
  change to a row.
- Nothing stored is changed (question 6).
- `provider_users`, `salon_clients`, `appointments`, `messaging_opt_out`: untouched.

---

## 6. Architecture & patterns

Routes stay thin; the rule lives in the two stores behind `AuthRepository`, as `verifyOtp`'s
find-or-create does today and as `loginWithSocial`'s rules do. One contract test file states the
rule once and runs on both stores, as `account_email_contract.dart` does for addresses. The console
follows `models → service → provider → screen`: the field on the client model, the sentence in
`ClientLabels`, the line in the card.

---

## 7. Left for the day SMS or WhatsApp returns

Nothing here is built now. Each is a decision for that day's spec, and the tripwires of §3.5 are what
bring the reader here.

1. **Proving a number from inside an account** (« vérifier mon numéro »). It is how the accounts of
   today, which all hold a typed number, get a proven one. When the number is already proven on
   another account, a refusal is needed, with its code and its sentence. Saying so reveals nothing
   improper there: the person has just received the code on that phone.
2. **The typed copies of a number someone has just proven.** Cleared from the other accounts, as an
   address is (B16.3, `_takeUnproven`), or kept as typed. Clearing sends those people back to the
   phone step at their next sign-in.
3. **A number the operator gave to someone else.** The new holder proves it while the old account
   still holds it as proven. Who keeps it, and what the old account is told. T26 lists this as an
   accepted residual today.
4. **Messages only to proven numbers?** As written, the confirmation and the reminders of a booking
   made in the app or on the site go to the account's number whether proven or not (§2.3). Switched
   on like that, a client who typed a wrong or a borrowed number sends our paid messages, with a
   salon's name and an appointment's time, to a stranger.
5. **Sign-in by phone at all**, for clients and for Pros (B8.2, decision 31: « rebuilt on purpose,
   with the identity decided »). For clients it needs item 1 first: without it, a client of today
   who signs in by phone gets a second, empty account (§3.2). And **an account whose only way in is
   its phone must not change its number unproven**: `PATCH /me` lets any account change or clear its
   number, and under §3.2 such an account could then be opened by no sign-in. An address has this
   guard (`emailIsOnlySignIn`); a number has none. **[O]**
6. **A salon's client file keeps a number the account no longer holds.** The file copies a proven
   number at the client's first booking and is not told when the account changes it (§2.3). It then
   goes on taking the salon-entered bookings made for that number. So « one proven number, one
   account » will hold for accounts (§3.3) and not yet for the files. **[O]**
7. **The demo salon's invented numbers.** Each weekly reset writes salon-entered bookings into
   production with seven numbers shaped like real Ivorian ones, `+225 07 00 00 01 01` to `07`, two
   of them on bookings to come (`backend/lib/src/demo/demo_reset_service.dart:396-409`, `:458-593`).
   Nothing reserves them, unlike the store-review account's number, which is fictional by
   construction. With sending on, the reminders of those two bookings would go to those numbers;
   with proving on, whoever proves one would see the demo salon's bookings in their app. **[O]**

**And two repairs, which are not decisions** (found while building and by the code's review; §10
items 6 and 9, §14.5). The phone code's tries are counted after the code is compared, and the code
is consumed in another statement than its check: to be repaired the way the e-mail code's were
(B16.3 §5.3). And erasing an account that only typed a number must stop deleting that number's
pending code. Both before the path is opened.

**And one thing more to decide that day** (§14.5, point 2): whether a ban holds a number. Today a
ban is on an account. A holder that changes or clears its number leaves it free, and the next
correct code for it makes a new account.

## 8. Security & authz

- **Threat-model delta** ([BACKEND.md](../BACKEND.md) §7), in the server pull request:
  - **T92 (new)**: the client sign-in by phone code adopted an account that had only typed the
    number (S, I, E). Mitigation: §3.2 and §3.3, on both stores; the routes still closed.
  - **T34**: its last sentence corrected. « Everything phone-trusting keys on `phone_verified` » is
    true of the booking list and of the client files, not of the booking's messages (§7, item 4).
  - **T26, T49**: a line each, naming the index as what holds « one proven number, one account »
    for accounts, and saying that a salon's client file can still carry a number its account has
    left (§7, item 6).
- **No new surface, no new input.** `phoneAlsoOn` is behind the `/admin` gate, a count, never a list.
- **Enumeration.** Under (a) no answer of the server depends on whether another account holds a
  number, for anyone outside the console. That is the property question 1 keeps.
- **Nothing sensitive logged.** The two store functions log nothing; the tests use invented numbers.

---

## 9. Testing, the read, and the rollout

### 9.1 Tests (each new guard seen failing on purpose, on committed work, listed in the commit)

**The rule, once, on both stores** (`backend/test/auth/phone_proven_contract.dart`, run by the
in-memory suite and by `backend/test/db/`):

| Test | The break that must turn it red |
|---|---|
| A typed number is never opened: A types X; a correct code for X signs in as a **new** account; A is not proven, not signed in | restore the lookup without the proven condition |
| The proven holder is opened: H proves X; B types X; a correct code for X signs in as **H**; B stays not proven | the same break; and, in memory, restore « last writer wins » |
| Never two proven holders: after any order of « type » and « prove », at most one account holds X as proven | drop the index (Postgres); drop the map's rule (memory) |
| Two correct codes at once: one account, no error 500 (a forced race, as in `postgres_repositories_test.dart`) | remove the run-again |
| A changed number is not proven; the same number sent again keeps its state; a save without a number leaves the number and its state alone | make `updateUser` keep the flag on a change |
| A profile save that crosses a change of number does not put the old number, or its proven state, back; and is never an error 500 (a forced crossing on Postgres) | restore the write of the number and the flag from the earlier read |
| B changing its number does not disturb H's proven entry (the in-memory twin) | restore the unconditional removal |
| Two accounts may store the same typed number (the control for question 1 (a)) | add a refusal |
| The migration refuses a second proven holder inserted by hand | weaken the index's condition |

**Existing tests** that create accounts through `verifyOtp` (36 calls, 13 files) keep working where
they prove a number nobody typed. Those that rely on adoption (type, then prove, to obtain a proven
account) are rewritten to prove first. Two are known: `backend/test/auth/admin_clients_auth_contract.dart`
(`withCodes`, `:283-296`) and `backend/test/db/postgres_admin_clients_auth_test.dart` (`:609-632`).
Each such change is named in the pull request.

**The tripwires** (§3.5): each message seen red by editing a copy of the service file.

**The contract**: the admin client's page schema carries `phoneAlsoOn`.

**The console**: a widget test for the four states of §3.4, the link's target, 200 % text; goldens
regenerated on Linux if the card's image changes, each changed image looked at.

**Cross-suite guards to run before pushing**: the tests in `mobile/test` that read `../backend`
sources, and `web/tests/store-linked-pages.test.tsx`, which reads `mobile/lib`.

**What the tests cannot see:** production's rows (§9.2), and a setting changed by hand (§3.5).

### 9.2 The counts-only read, before the deploy (question 6)

On the owner's word. One read-only transaction, opened and rolled back, with a write attempted first
that must be refused (the pattern of the read of decision 287). Counts only; line 6 prints, beside
each count, one of five fixed words and nothing of a person:

```sql
BEGIN READ ONLY;
-- 1. client accounts: all | with a number | holding it as proven
SELECT count(*), count(phone_number), count(*) FILTER (WHERE phone_verified) FROM users;
-- 2. numbers on more than one client account: numbers | accounts concerned | the largest group
SELECT count(*), coalesce(sum(n), 0), coalesce(max(n), 0)
  FROM (SELECT count(*) AS n FROM users WHERE phone_number IS NOT NULL
         GROUP BY phone_number HAVING count(*) > 1) s;
-- 3. THE CONDITION OF 0056: numbers proven on more than one account. Must be 0.
SELECT count(*)
  FROM (SELECT 1 FROM users WHERE phone_verified AND phone_number IS NOT NULL
         GROUP BY phone_number HAVING count(*) > 1) s;
-- 4. proven with no number. Expected 0.
SELECT count(*) FROM users WHERE phone_verified AND phone_number IS NULL;
-- 5. Pro accounts, the empty number of team members left out: numbers | accounts | largest group
SELECT count(*), coalesce(sum(n), 0), coalesce(max(n), 0)
  FROM (SELECT count(*) AS n FROM provider_users WHERE phone_number <> ''
         GROUP BY phone_number HAVING count(*) > 1) s;
-- 6. THE FAULT'S TRACE: accounts holding a proven number, by the way they were made. Any row
--    other than 'phone' or '(none)' must be absent.
SELECT coalesce(auth_provider, '(none)'), count(*)
  FROM users WHERE phone_verified GROUP BY 1 ORDER BY 1;
ROLLBACK;
```

- **Lines 3 and 6 are the gate.** Line 3 at zero, and line 6 showing no account made by `google`,
  `apple` or `email` → the migration goes in as written. Otherwise the deploy does not happen; the
  finding comes back to the owner with a proposal, and nothing is changed meanwhile.
- **Why line 6.** The way an account was made is written once, at its creation, and never changed
  afterwards, except for the store-review account, whose number is always written not proven
  (`postgres_auth_repository.dart:176`, `:282`, `:639-645`, `:714`). **[O]** An account made by
  Google, Apple or an e-mail code can hold a proven number only if the fault of §2.4 marked it.
  Line 3 alone would not see that: the fault most often leaves one proven holder, the wrong one.
- **Line 1's third count above zero** is not a fault: those are accounts from before July 2026, or
  made by phone on a server where the door was open. They are the only accounts the two features of
  §2.3 work for today. Nothing is done to them.
- **Lines 2 and 5** answer the owner's remark with a number. They change nothing in the build.
- The two store-review accounts are in these counts; their numbers are fictional.

**As run, 2026-12-24, 22:42 UTC, on the owner's word « Run the read ».** The six statements above,
unchanged, inside `BEGIN READ ONLY … ROLLBACK`, through the Cloud SQL Auth Proxy on this machine with
the owner's own sign-in; the proxy was stopped afterwards and its port read free. The session was
read-only by default, and a write was tried first and **refused** (`UPDATE users SET id = id WHERE
false`). The database's address was never printed. The script was rehearsed first on a throwaway
local database (every migration; 13 client rows and 8 Pro rows, each count checked by hand; and a
control without the read-only session, where the write passes and the script refuses to read).

| Line | What | Read |
|---|---|---|
| 1 | client accounts: all, with a number, holding it as proven | 11, 7, **0** |
| 2 | numbers on more than one client account: numbers, accounts concerned, the largest group | 1, 3, 3 |
| 3 | **numbers proven on more than one account (the condition of `0056`)** | **0** |
| 4 | proven with no number | 0 |
| 5 | Pro accounts: numbers on more than one account, accounts concerned, the largest group | 1, 2, 2 |
| 6 | **accounts holding a proven number, by the way they were made** | **no row** |

- **Lines 3 and 6 pass.** No account holds a proven number, so the index of `0056` went in with
  nothing in it, and the fault of §2.4 never fired in production.
- **The owner's remark, in numbers:** one number is carried by three client accounts, and one by two
  MyWeli Pro accounts. Which accounts they are was not read: counts only. On the console, each of
  those three client pages is where the line of §3.4 shows (« … sur 2 autres comptes clients. »);
  nothing shows for the Pro accounts (decision 434).
- Nothing was changed. The counts are those of that minute.

### 9.3 The order

1. This spec, merged on the owner's word.
2. The server pull request (§3.2, §3.3, §3.5, the count of §3.4, the contract, the threat model).
3. The read of §9.2, on the owner's word; its counts written into this spec.
4. The production deploy, on the owner's word and the reviewer's approval. Read back: the migration
   in the boot log, `/health`, the two phone routes still `404 auth_method_disabled` with their
   controls, no error in the first hour.
5. The console pull request (§3.4), then the console's deploy, on the owner's word.
6. A records pull request: this spec's status, the roadmap entry green.

**Rollback.** Serve the image before; the index stays (§3.3). That image runs against it unchanged
while phone sign-in is closed: nothing it can then write is refused.

**As run.** Each step on the owner's own word.

| Step | What happened |
|---|---|
| 1 | The plan: [#1017](https://github.com/Zaslons/myweli/pull/1017), merged 2026-12-24, 20:35 UTC (`60b07e2e`), on « Merge 1017 ». |
| 2 | The server: [#1019](https://github.com/Zaslons/myweli/pull/1019), merged 2026-12-24, 22:16 UTC (`e5e8a0df`), on « Merge 1019 when green ». |
| 3 | The read: 2026-12-24, 22:42 UTC, on « Run the read » (§9.2, « As run »). The gate passed. |
| 4 | The deploy: run `51682208943` of `deploy-backend.yml` (`environment=production`, `image_tag=e5e8a0d`), started 22:57 UTC on « Deploy it now », approved 22:58 UTC through the production review on « Yes, approve it ». Its log names the image it shipped: `e5e8a0d`. Revision `myweli-api-00079-r8v`, created 22:59 UTC, takes 100 % of the traffic and serves another image than the revision before it. |
| 5 | The console's line: built (§15). Its pull request and the console's deploy each wait for the owner's word. |
| 6 | The records of steps 1 to 4: in the console's pull request, with this text. Those of step 5: a next records pull request. |

**Read back after the deploy:**
- **Health:** 200, three times at the deploy, and three times on 2026-12-25 at 07:38 UTC.
- **The two phone routes, still closed** (asked on 2026-12-25 at 07:40 UTC, not at the deploy): a
  `POST` with an empty body answers `404 {"error":"auth_method_disabled"}` on `/auth/otp/request`
  and on `/auth/otp/verify`. The controls answer differently: `400 {"error":"invalid_email"}` on
  `/auth/email/otp/request`, which is open, and `404 Route not found` on a path that does not exist.
  The revision carries `AUTH_METHODS=google,apple,email` and `MESSAGING_PROVIDER=disabled`.
- **Errors:** none. On 2026-12-25 at 07:38 UTC, eight and a half hours after the deploy, the same
  revision still took 100 %; it had answered 1,529 requests with 200 and 4 with 404 (a salon address
  that does not exist, two scans for a WordPress file, `/robots.txt`); no log line at ERROR or
  above; no 5xx on any revision. The daily production check ran green at 06:00 UTC, its first run
  since the deploy.
- **The migrations `0056` and `0057`: inferred, not read.** The server runs its migrations before
  it serves, nothing catches a failure there, and the revision is ready and answers. The server
  writes no log line for a migration, so « the migration in the boot log » of step 4 could not be
  read, and the database was not read again after the counts. How many stored notices `0057`
  rewrote, if any, is not known.
- **Not done:** no signed-in request, no account opened, the console not opened.
- **Rollback, as it stands:** `myweli-api-00078-b64`. The index of `0056` would stay; it is empty.

**No app build is needed**, and nothing changes on myweli.com.

---

## 10. Found while reading, not changed here

1. **A booking's messages would go to a number nobody proved** (§2.3, §7 item 4). Dormant while
   sending is off. Guarded by the second tripwire, which exists already and gains this reason.
2. **T34 says more than the code does** (§2.3). Corrected in the server pull request (§8).
3. **« Un compte existe déjà pour ce numéro. »** in the app's general table of sign-in sentences
   (`api_auth_service.dart:1107-1108`): out of date since identity stopped being the number. The two
   sign-up screens have their own correct sentence, so it shows only where a screen falls back to
   the table. A one-line fix for the next app pull request that touches the file.
4. **The daily production check does not ask the phone routes.** A `POST` on `/auth/otp/request`
   expecting `404 auth_method_disabled` would catch a setting changed by hand (§3.5). Small; its own
   step (B22.4).
5. **The two unrouted app screens and the two website routes** of the phone sign-in (§2.6): the
   routes are public addresses closed only by the server's switch. Once §3.2 is in, what they call
   is repaired. They wait for §7, or go under answer 3 (b).
6. **Deleting an account deletes any pending phone code for its number**
   (`postgres_auth_repository.dart`, `deleteUser`), another holder's included, and for an account
   that only typed the number too. First written here as harmless; **it is not, once the route is
   open** (§14.5, point 1): it cancels the holder's pending code and gives the number a new count of
   sends and tries. Dormant: no code exists while the route is closed. A repair to make before the
   path is opened (§7, B22.3).
7. **A save of the name that crosses a change of number puts the old number back**, today, on
   Postgres (§2.4). Rare: it needs two saves of one account within the same instant. Repaired in the
   server pull request, because the same statement is the one §3.2 changes.
8. **A salon's client file keeps a number its account has left** (§7, item 6), and **the demo
   salon's numbers are shaped like real ones** (§7, item 7). Both dormant; both written in the
   backlog for the day SMS returns.
9. **A phone code's five tries are not five when they arrive together, and one code can open two
   sessions** (found while building, 2026-12-24; `postgres_auth_repository.dart`, `_checkOtpIn` and
   `verifyOtp`). The check reads the tries left, compares, then writes « one fewer » in a second
   statement, with no lock on the row: wrong codes sent at the same instant are all compared against
   the same count. And a correct code is checked there, then consumed later in the sign-in's
   transaction: sent twice at once, it passes twice. Both sessions are of the same account: the
   code's row, which each sign-in deletes first, puts the two in line (§14.5, point 3). The e-mail
   code has neither weakness: it is checked and consumed in one transaction, its row locked (B16.3
   §5.3). **[O]**
   Dormant with the route; not changed here, because it is the code's own counting and not the rule
   of which account a number opens. Written in the backlog as a repair to make before the path is
   opened (B22.3).
10. **Nothing reads the proven state of a number outside the three places of §2.3**, which the
    build confirmed by listing every use of the flag in the server: the booking list, a salon's
    client file, and the console's row. **[O]**

---

## 11. Unverified, and who can check

| What | Who, how |
|---|---|
| ~~How many accounts share a number in production; whether any number is proven twice; whether any is proven at all~~ | **Read on 2026-12-24** (§9.2, « As run »): one number on three client accounts, one on two Pro accounts; none proven, so none proven twice |
| ~~The fault of §2.4 on Postgres (which account a shared number opens there)~~ | **Seen on 2026-12-24** (§14.3): with the old sign-in function put back on a copy of the commit, six tests go red on a local Postgres 16 (M02), as eight do on the in-memory store with its old code (M04) |
| Where the owner saw two accounts with one number (the console's Clients list is the likely place: it is the only screen that shows two accounts side by side) | The owner |
| That the console's « Clients » search by a full number returns the accounts of §3.4's count on real data. It lists the account the admin came from too, and any account whose number, name or address **contains** the text (§15.1) | Seen at the console's deploy, on the owner's own accounts: one of the three pages of §9.2 should say « … sur 2 autres comptes clients. », and its link should list three rows |
| That migrations `0056` and `0057` ran in production (§9.3, « As run »: inferred from a revision that is ready and answers) | A read of `schema_migrations`, on the owner's word; or the next counts-only read |

---

## 12. Definition of done

- [x] The owner's seven answers recorded here and in the backlog.
- [x] Server: `dart format`, `dart analyze --fatal-infos --fatal-warnings` at 0, the suite green on
      both stores; every guard of §9.1 seen red, each listed in the commit message (§14.3).
- [x] Contract, threat model and this spec updated in the same pull request as the code.
- [x] The read of §9.2 done before the deploy, line 3 at zero; written down here (§9.2, « As run »).
- [x] Deployed and read back (§9.3, « As run »), except the migration's own line, which the server
      does not log.
- [x] Console: `flutter analyze` at 0, tests green, changed goldens looked at (§15).
- [x] Console: the one sentence the build added, read and approved by the owner (decision 453).
- [x] Console: deployed on the owner's word (§15.6, « as run »), and looked at by the owner the
      same day: « it shows ».
- [x] Feature branches and pull requests; no push to `main`; authored as the owner.

---

## 13. The independent review (2026-12-24)

One reviewer, told to refute this spec and not to agree with it, read it against the code at
`b8f9f490` before the pull request was opened. Read-only: it ran no test and contacted no service.
**No blocker; seven points to fix and eight small ones.** Each was then read in the code by the
author before being taken. All fifteen are folded in:

| # | What the review found | Where it went |
|---|---|---|
| 1 | The read's gate could not see a number proven on the **wrong** account, which the index would then hold in place | §9.2, line 6; §3.3; question 6 |
| 2 | « No other code writes the proven flag » was false as written: a profile save writes it back from an earlier read, and could collide with the index | §2.4; §3.2 (the save repaired); §9.1 (its test); §10, item 7 |
| 3 | Question 3 hid what the repair leaves: safe, not ready to switch on; and an account whose only way in is its phone could lock itself out by changing its number | question 3; §3.2; §7, items 1 and 5 |
| 4 | A salon-entered booking's messages go to the number the salon typed; the demo salon writes numbers shaped like real ones; and the second tripwire exists already | §2.3; §7, item 7; §3.5; question 7 |
| 5 | A salon's client file is not merged by live code, and keeps a number its account has left | §2.3; §7, item 6; §8 |
| 6 | « The index can be dropped by hand » would lose the rule silently; no rollback marker was chosen; a failed build would print a number in the log | §3.3; §9.3 |
| 7 | The in-memory twin writes its map in four places, not two | §3.2 |
| 8 | The run-again on a refused duplicate must be asked for; it is not there today | §3.2, rule 4 |
| 9 | A Pro number is written in the team rows of an account with no address | §2.6; §3.1 |
| 10 | The website's two phone routes are public addresses, not unreachable | §2.6; §10, item 5; question 3 |
| 11 | The console says « Pas de téléphone », not « — » | §3.4 |
| 12 | Google and Apple give two accounts only when the addresses differ | question 1 |
| 13 | A salon counts absences per account: a second account starts at zero | question 1 |
| 14 | A Pro's account number **is** shown again, as the suggested number of « Ajouter un salon » | fact 5; question 4; §2.6 |
| 15 | Nothing writes the objection to promotional messages; the console's « phone » way in reads the proven flag | §2.3 |

**What the review confirmed** by reading: the two migrations and their order; that `PATCH /me` and
the Pro sign-up compare a number with no other account, on both stores; that the booking list's
match uses a proven number only and reaches salon-entered bookings only; that nothing between a
booking's message and the sender reads the proven flag; the two stores' sign-in by phone as §2.4
describes it, and that the four observations follow from the in-memory code; every line of §2.6;
the count of 36 calls in 13 test files; that a failing migration stops the server's start and
leaves no half-built index.

**What it could not check**, like the author: production's rows, and the live server's answers
(§2.4), which only the author's two requests saw.

---

## 14. The server as built (B22.1, 2026-12-24): where it differs from this text, and what was checked

Branch `feat/phone-proven-one-account`. Not deployed. No production row was read.

*(This section is the record of the build as it stood on 2026-12-24, before its merge. Since then:
merged, the counts read, deployed. §9.2 and §9.3, « As run ».)*

*(One guard named below was turned around on 2026-12-25 by B22.5. Fault M27 of §14.3, « the list
rows carry the count too », went red on a test that refused the count in a row of the list. The
list's rows now carry it, on purpose: the test requires it there and still refuses it in a ban's
answer. [admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §14.)*

**The commit ids named below.** They are those of the branch as it stood when each check ran. After
the plan was merged (2026-12-24, 20:35 UTC) the branch was rebased onto `main`, which gives every
commit a new id: `d8d86553` is `5509cff4`, `5aff1af1` is `70232b7e`, `4f2bb668` is `3fb60958`,
`4182f6b3` is `ed76fcea`. Each pair was compared after the rebase: no file differs under `backend/`,
`infra/`, `docs/api/`, `web/` or `mobile/lib/`; the 18 files that do differ are those of the one
commit `main` had gained meanwhile (documents, a screenshots tool, one app test). The runs below
were therefore not repeated on the new ids. What runs on them is the pull request's own checks.

### 14.1 Where the build differs from the text above

| # | This text said | What was built, and why |
|---|---|---|
| 1 | §3.2: in the in-memory twin the map « number → account » becomes « number → the account that proved it » | **The map is gone.** The one read by number looks through the accounts for the one that holds the number as proven. Four writers keeping a map in step is what produced the fault; with no map there is nothing to keep in step. That store serves the tests and a local run only. |
| 2 | §3.2: `updateUser` touches the number only when one is sent, and works the flag out from the row | The same, and the **name** too is no longer written from an earlier read: the save is one statement, with no read before it. A save for an account that no longer exists answers « not found » from the statement itself. |
| 3 | §3.2, rule 4: two correct codes at the same instant; the database refuses the second account, and the sign-in runs again | The run-again is as written. **What rule 4 describes is narrower than it reads** (§14.5, point 3): two real sign-ins for one number are put in line by the code's row, which each deletes first; the database refuses a second account only where that row is already gone for both. The same switch also runs again when the account that was read is erased before its session is written (`23503`): it is the shared rule's own (`retriedTransaction`). |
| 4 | §3.3: `CREATE UNIQUE INDEX` | As written, and not `CONCURRENTLY`: a migration is one transaction. Writes to `users` wait while the index is built. The table's size is line 1 of the read of §9.2. |
| 5 | §3.4: one indexed count | As written, and read on its own after the page's two pairs of reads, so the page never holds three connections at once (an instance has four). An account with no number costs no read: nine as before, ten with a number. |
| 6 | §3.5: `AUTH_METHODS` does not contain `phone` | The test reads the value through the server's own parser (`AuthMethods.parse`), so capitals and spaces do not hide it. |
| 7 | Not in this text | **`0057_notices_true_sentences_again` rides with this pull request.** It is the second run of the three notice corrections of decision 421 ([booking-notices-true-sentences.md](booking-notices-true-sentences.md) §13.4). The test written with `0055` fails in the pull request that adds the next migration until that migration is followed by it; `0056` is that next migration. Data only, the same list. **It runs at this server's deploy** and changes a notice only where the server before stored one of the three old texts after `0055` had passed. |
| 8 | §9.1: two existing tests rewritten | `admin_clients_auth_contract.dart`, « the line cannot be written… »: the phone code kept through a refused erase is still accepted, and now opens a **new** account, not the one that typed the number. `postgres_admin_clients_auth_test.dart`, « the phone sign-in waits on the account while the erase goes for its code »: made with an account that proved its number, the only one a phone code reads; it waits on the session's foreign key. No other test relied on the adoption: the whole suite ran. |
| 9 | §9.1: « the proven holder is opened », one test on both stores | One test more, in the database file only: the typer's row is written first, by hand. The shared test could not fail on Postgres under the old lookup, which returned the holder by the order of rows (§14.3, point 2). |

### 14.2 What was checked

- `dart format` and `dart analyze --fatal-infos --fatal-warnings`: nothing to report.
- The whole server suite with a local Postgres 16, on a database of its own: **4,292 passed, 6
  skipped, none failed** on `d8d86553`, and **4,293 passed, 6 skipped, none failed** on `4182f6b3`,
  the last commit that changes code or tests. The nine files of §14.3's control: 356 passed.
- The pull request's own checks on `4f2bb668`: the server's analysis and tests, its boot test, the
  site's lint, type check and build, its browser tests, the security scan, green.
- `web/lib/api/schema.ts` regenerated by the site's own script (`npm run gen:api`), 7 lines added
  and 2 removed, all in the three descriptions and the one new field. The eight site test files
  that read the server's sources, the contract or the app's: 353 passed.
- The app's test that reads `auth_repository.dart`, and the console's client-page model test: 51
  passed. Today's console reads the new answer unchanged: its model takes the keys it knows and
  ignores the others (read in `mobile/lib/models/admin_client.dart`; not run against this server).
- **Not concluded on this machine:** the site's type check stops on four errors about
  `@firebase/*`, in one file this change does not touch, with packages borrowed from another
  checkout that lacks them. The pull request's own check runs it.

### 14.3 Each guard, broken on purpose

On commit `4182f6b3`, in a clean copy of it (a separate checkout, never the work). Each fault below
was introduced alone. The harness refuses a fault whose text does not match the file, checks that the
copy is clean before and after each one, and reads the names of the failed tests from the runner. A
control ran first, with no fault: the nine test files concerned, 356 passed. Faults on the database
store ran against a local Postgres 16.

**44 faults: each applied, each compiled, each turned at least one test red** (139 test failures in
all, on 52 distinct tests).

| Fault, introduced alone | Tests red | Among them |
|---|---|---|
| M01 postgres: the lookup loses its proven condition | 5 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · and 3 more |
| M02 postgres: the old sign-in function, whole (adopts and marks a typer) | 6 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · and 4 more |
| M03 memory: the lookup loses its proven condition | 5 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · and 3 more |
| M04 memory: the old store, whole (a map number -> last writer) | 8 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · and 6 more |
| M05 postgres: no run-again on a refused duplicate | 1 | « another account proves the number while a sign-in is making its own the refused sign-in is run again and opens that… » |
| M06 postgres: no run-again at all in the phone sign-in | 2 | « another account proves the number while a sign-in is making its own the refused sign-in is run again and opens that… » · « an erase and a code sign-in at the same address the phone sign-in waits on the account while the erase goes for its… » |
| M07 postgres: the lookup passes over a banned holder | 1 | « a proven number is on one account a banned holder is refused, and no second account is made for its number » |
| M08 memory: the lookup passes over a banned holder | 1 | « a proven number is on one account a banned holder is refused, and no second account is made for its number » |
| M09 migration: the index is not unique | 4 | « the index of migration 0056 is there, unique, and over the proven numbers only » · « the index of migration 0056 a second proven holder is refused: inserted, or marked » · and 2 more |
| M10 migration: unique over every number, typed or proven | 13 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · and 11 more |
| M11 migration: 0056 is not in the list | 4 | « the index of migration 0056 is there, unique, and over the proven numbers only » · « the index of migration 0056 a second proven holder is refused: inserted, or marked » · and 2 more |
| M12 migration: the rollback line of 0056 is gone | 1 | « no migration narrows a table an older image already writes 0056_users_phone_proven_unique declares any narrowing co… » |
| M13 migration: 0057, the second run of the notice corrections, is gone | 1 | « the next migration to be added is followed by the same three statements, a second time » |
| M14 postgres: a changed number keeps its proven state | 1 | « a profile save and the proven state a changed number is not proven, a cleared one neither, and nothing a save does … » |
| M15 memory: a changed number keeps its proven state | 1 | « a profile save and the proven state a changed number is not proven, a cleared one neither, and nothing a save does … » |
| M16 postgres: the old profile save, whole (reads, then writes what it read) | 3 | « a profile save that crosses another write of the same account a save of the name does not put the old number, or it… » · « a profile save that crosses another write of the same account a save of the photo does not put the old number, or i… » · and 1 more |
| M17 postgres: a save without a number clears it | 4 | « a profile save and the proven state a save without a number leaves the number and its state alone; the same number … » · « a profile save that crosses another write of the same account a save of the name does not put the old number, or it… » · and 2 more |
| M18 postgres: a save without a name clears the name | 1 | « a profile save and the proven state a save of the name alone keeps the name of an account that has one, and an unkn… » |
| M19 memory: a typed number already on another account is refused | 9 | « a typed number opens nothing two accounts typed it: neither is opened, neither is marked » · « a typed number opens nothing two accounts may store the same typed number: nothing is refused, and each still holds… » · and 7 more |
| M20 postgres: the count includes the account itself | 2 | « othersWithPhone counts the OTHER accounts holding exactly the number, typed or proven, and never the account itself » · « othersWithPhone a number nobody holds, a longer one and a left one: not counted » |
| M21 postgres: the count is of proven holders only | 1 | « othersWithPhone counts the OTHER accounts holding exactly the number, typed or proven, and never the account itself » |
| M22 memory: the count includes the account itself | 5 | « othersWithPhone counts the OTHER accounts holding exactly the number, typed or proven, and never the account itself » · « othersWithPhone a number nobody holds, a longer one and a left one: not counted » · and 3 more |
| M23 memory: the count matches a longer number too | 2 | « othersWithPhone a number nobody holds, a longer one and a left one: not counted » · « « ce numéro figure aussi sur … »: the count on the page the OTHER accounts holding exactly this number, typed or pr… » |
| M24 admin: the page has no count | 7 | « a client's row exactly its eleven keys, on the list and on the page » · « « ce numéro figure aussi sur … »: the count on the page no number: 0. A number nobody else holds: 0 » · and 5 more |
| M25 admin: the count is asked for an account with no number too | 2 | « the page's bookings the same reads with 1 booking and with 20, and nine at most » · « « ce numéro figure aussi sur … »: the count on the page one read more for an account that holds a number, ten in al… » |
| M26 admin: the count is read beside two other reads (three at once) | 1 | « « ce numéro figure aussi sur … »: the count on the page one read more for an account that holds a number, ten in al… » |
| M27 admin: the list rows carry the count too | 3 | « a client's row exactly its eleven keys, on the list and on the page » · « « ce numéro figure aussi sur … »: the count on the page not in the list's rows, nor in the answer of a ban » · and 1 more |
| M28 contract: the page schema does not know the count | 3 | « the routes answer what the document says the list, the lookup, the ban and its lifting: every kind of account » · « the routes answer what the document says a client's page, empty and full: every booking has its `salon` and no `cli… » · and 1 more |
| M29 service files: phone sign-in switched on in production only | 2 | « channels staging must not have AUTH_METHODS is identical, and never unset » · « channels staging must not have sign-in by phone code is switched on in neither » |
| M30 service files: phone sign-in switched on in both, with capitals and spaces | 1 | « channels staging must not have sign-in by phone code is switched on in neither » |
| M31 service files: a messaging provider is set in production | 1 | « channels staging must not have SMS is explicitly disabled in both » |
| M32 memory: the count is of proven holders only | 3 | « othersWithPhone counts the OTHER accounts holding exactly the number, typed or proven, and never the account itself » · « « ce numéro figure aussi sur … »: the count on the page the OTHER accounts holding exactly this number, typed or pr… » · and 1 more |
| M33 memory: a save without a number clears it | 1 | « a profile save and the proven state a save without a number leaves the number and its state alone; the same number … » |
| M34 postgres: an account made by a phone code is not proven | 9 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a proven number is on one account the holder is opened, whoever typed the number since » · and 7 more |
| M35 memory: an account made by a phone code is not proven | 9 | « a typed number opens nothing a correct code for a number one account typed signs in as a NEW account; the typer is … » · « a proven number is on one account the holder is opened, whoever typed the number since » · and 7 more |
| M36 postgres: the same number sent again turns the proven state on | 2 | « a proven number is on one account whatever the order of typing and proving, one account holds it as proven, and it … » · « a profile save and the proven state a changed number is not proven, a cleared one neither, and nothing a save does … » |
| M37 memory: the same number sent again turns the proven state on | 2 | « a proven number is on one account whatever the order of typing and proving, one account holds it as proven, and it … » · « a profile save and the proven state a changed number is not proven, a cleared one neither, and nothing a save does … » |
| M38 admin: the count is asked without leaving this account out | 3 | « « ce numéro figure aussi sur … »: the count on the page no number: 0. A number nobody else holds: 0 » · « « ce numéro figure aussi sur … »: the count on the page the OTHER accounts holding exactly this number, typed or pr… » · and 1 more |
| M39 postgres: a number is stored with the spaces around it | 1 | « a profile save and the proven state a save without a number leaves the number and its state alone; the same number … » |
| M40 postgres: a save for an account that is gone does not answer « not found » | 1 | « a profile save and the proven state a save of the name alone keeps the name of an account that has one, and an unkn… » |
| M41 service files: phone sign-in switched on in staging only | 2 | « channels staging must not have AUTH_METHODS is identical, and never unset » · « channels staging must not have sign-in by phone code is switched on in neither » |
| M42 service files: a messaging provider is set in staging | 1 | « channels staging must not have SMS is explicitly disabled in both » |
| M43 service files: the sign-in switch is left unset in staging (every method on) | 2 | « channels staging must not have AUTH_METHODS is identical, and never unset » · « channels staging must not have sign-in by phone code is switched on in neither » |
| M44 service files: the sign-in switch is left unset in both (every method on) | 2 | « channels staging must not have AUTH_METHODS is identical, and never unset » · « channels staging must not have sign-in by phone code is switched on in neither » |

**What the first run taught** (on `d8d86553`, 31 faults, all red):

1. **One of those reds was no result.** « The count includes the account itself », on Postgres, was
   red because the fault's own SQL had a parameter with no type, not because a guard caught it.
   Rewritten as valid SQL (M20 above), it turns the two tests of the count red for their own reason.
2. **One test could not fail on Postgres under the old sign-in.** With the old function put back,
   « the holder is opened, whoever typed the number since » went red on the in-memory store and
   stayed green on Postgres: there, with the holder's row written before the typer's, a lookup by
   number alone returns the holder first, by the order of rows, so the old code looked right. A
   first repair (the holder saving its name afterwards) did not change that order and was dropped.
   The test added in `5aff1af1` writes the typer's row first, by hand, checks that the database does
   list it first, and goes red under both M01 and M02. The shared test still stays green on Postgres
   under those two faults, for the reason given; the order where the typer comes first is also the
   shared test « whatever the order of typing and proving… », red on both stores.
3. Thirteen faults were added after it (M32 to M44): the in-memory twins of four database faults,
   an account made by a phone code not being proven, the same number sent again turning the state
   on, the two switches in the staging file, and the sign-in switch left unset.
4. A second run, on `5aff1af1` (42 faults, all red), came before the code's review (§14.5). The
   table above is the third, on the commit that holds the review's corrections.

**The two messages of §3.5, read as they print** (M30, M31): « prod:
docs/design/phone-number-one-account.md §7 lists seven decisions to take first (BACKLOG B22.3),
among them who a message may be sent to and what happens to the accounts that only typed their
number. Take them, then change this test in the same pull request as the setting. What was switched
on: sign-in by phone code », and the same ending « message sending ».

**Not covered by a fault:** the words of the contract's three descriptions and of the threat model
(prose, read by no test); the two crossings of the database tests on the in-memory store, which has
no concurrency.

### 14.4 Not checked here

- **Production's rows.** The read of §9.2, on the owner's word, before the deploy. *(Done since:
  §9.2, « As run ».)*
- **The deploy.** Nothing is deployed; production still runs the old sign-in function behind its
  closed switch. *(Done since: §9.3, « As run ».)*
- **The second run of the notice corrections on real notices.** Its statements were tested with
  `0055` (`postgres_notices_true_sentences_test.dart`); how many notices it changes in production,
  if any, is not known from here.
- **A setting changed by hand on the cloud service** (§3.5, B22.4).

### 14.5 The independent review of the code (2026-12-24)

One reviewer, told to refute the change and not to agree with it, read the three commits at
`4f2bb668`. Read-only: it ran nothing. **It could not refute what the change does.** It found no path
where a typed number opens, links or marks an account; no other statement that can meet the new
index; the one-statement save equal to the old one for every input; the two stores in agreement; the
migration safe for its stated assumptions, and its rollback line true while the route is closed. It
found five smaller things. Each was read in the code by the author before being taken; the
corrections are commit `4182f6b3`, which changes no behaviour.

| # | What it found | What was done |
|---|---|---|
| 1 | Erasing an account deletes the pending code of its number even where it only typed that number (`deleteUser`, both stores). With the route open: type a number, delete the account, and the holder's pending code is cancelled and the number gets a new count of sends and tries. §10 item 6 called this harmless. | **Written down, not changed.** Tried first: with the delete limited to the account that proved the number, five tests of the erase fail on Postgres (B20.3): four of its lock order, which use that delete as the statement that waits, and the one that says both kinds of pending codes go. (The message of `4182f6b3` says « five tests of the erase's lock order »; this is the exact count.) No code exists while the route is closed. It goes with the repair of the code's own counting, before the path is opened (§7, B22.3; T92). A comment sits at the statement; §10 item 6 is corrected. |
| 2 | A ban does not hold the number. A holder that clears its number, before a ban or while its access token still lives after one (15 minutes at most), leaves it free, and the next correct code makes a new account. | Written down: a ban is on an account, not on a number. One thing more to decide for the day SMS returns (§7; T92). |
| 3 | « Two correct codes at the same instant » described a path two real sign-ins do not take: each deletes the code's row first, so that row puts them in line. The database refuses a second account only where the row is already gone for both. The forced test pinned the run-again, not its title. | Corrected: the comment in `verifyOtp`, the contract's sentence, T92, §10 item 9, §14.1 row 3, and the test's name and comment. |
| 4 | The contract said the routes are closed « unless `AUTH_METHODS` includes `phone` ». Unset, every method is on, phone included. | Corrected in both routes' descriptions (one of the two was there before this change); T92 names it. Both service files set the variable, and the test of §3.5 fails if either leaves it unset. |
| 5 | The erase-crossing test rewritten in `d8d86553` checked its outcome on one branch only. | The other branch is checked: when the erase is the one Postgres stops, the account is there and the sign-in opened it. |

**Not done by the review:** it ran no test and no service, and it did not read production.

---

## 15. The console's line as built (B22.2, 2026-12-25): what it adds to this text, and what was checked

Branch `feat/console-phone-also-on`, from `main` at `1fc38142`; pull request
[#1025](https://github.com/Zaslons/myweli/pull/1025), merged on 2026-12-25 (`1afa7550`). The
console is deployed with it since 13:20 UTC the same day, on the owner's word: §15.6 says what was
run. The server it reads has been in production since 2026-12-24 (§9.3).

**The commit ids named below.** They are those of the branch as it stood when each check ran. The
branch was then rebased onto `main`, which had gained two commits (the client app's booking store,
#1018; records, #1022), and that gives every commit a new id: `ccd4c0c2` is `987edb9b`, `7458f6a6`
is `b3e53f49`, `7cffbb53` is `acf9eb8f`. Each pair was compared after the rebase: the 28 files that
differ are those of `main`'s two commits, and none is a file of the console, one of its tests, or
a file those tests use. The faults of §15.3 were therefore not introduced again on the new ids. The
whole app suite was: §15.2.

The four states of §3.4 are built as written, with their two sentences and « Voir ces comptes ».

### 15.1 What the build adds to §3.4, and where it differs

| # | §3.4 says | The build | Why |
|---|---|---|---|
| 1 | The link has « its own label for screen readers ». No words are given. | It is heard as **« Voir ces comptes qui ont le même numéro »**. New with the build; **approved by the owner on 2026-12-25 (« Approve it », decision 453).** | « Voir ces comptes » alone says nothing in a list of links. The heard words begin with the words on screen, as « Voir le litige … » does (S47 of [admin-clients-page-erase.md](admin-clients-page-erase.md)): someone who speaks to their computer says what they see. |
| 2 | The link « opens Clients, tab Tous, with the search filled with the number ». | One request for the tab and the search together, page 1, whatever tab, search and page the list held; the list's rows leave before the request is made. When the list opens because of the link, it does not read a second time. | The first build read twice where no list was open under the page: the number went out twice. A test found it before the first commit. |
| 3 | Not said. | Where the list is: back to it when it is right under the page; otherwise the list takes the place of the pages open. A list further down the pages is kept, not made again. | The console's own way to a list (« Voir les clients » does the same). |
| 4 | Not said. | On arriving, the search field shows the number and takes the focus. A second press for the same number, from another visit of the page, puts the field back to the number too, whatever was typed in it meanwhile. | Every row has just left, so the focus has no row to go back to; the field holds what was asked. After an erase the focus still goes to « Rafraîchir », as before. |
| 5 | Not said. | The number goes into the list's own state, never into the console's address. | The console's address carries no search today; the browser's history would keep the number. What §3.4 says of the request's address is unchanged: it is the search a team member would type. |
| 6 | « The existing search, which lists them ». | **Not changed, and worth knowing:** the search looks for the text **inside** a name, a number or an address, and the count is of numbers **exactly** equal. So the list shows the account the admin came from as well, and would show an account whose number contains this one (`+2250700000001` contains `+225070000000`), or whose name or address contains those digits. « 1 autre compte client » leads to a list of two rows at least. | Decision 434 asked for the existing search. An exact search would be a change to the server's list. |
| 7 | « The line wraps at 200 % text ». | It does. And the page's two columns become one before « Voir ces comptes » would break inside a word: the card's measure asks about the link, which has no padding at its sides. The sentence's own words are not asked about: each is narrower than the shortest number with its copy button, and a test says so. | A short number at 200 % text is where the link is the widest thing that may not break. |
| 8 | « `phoneAlsoOn` is 0, or absent » → nothing more. | Also nothing more for a value that is not a whole number above zero: text, a negative number, a fraction, a number too large to be a count, `true`, a list, `null`. And for a blank number, whatever the count. A ban or a reactivation, whose answer carries no count, keeps the page's own. | A wrong answer must not draw a sentence, and must not take the page down. |
| 9 | Not said. | One press, one search: a second press in the same instant, before the page has left, is not taken. A press while another page is over this one is not taken either. | The reviewer's finding 2 (§15.5). |
| 10 | « A text button of at least 48 px in height ». | 48 dp from the console's theme for every text button; no padding at its sides, so it starts under the sentence's first letter. | |

**Not built, as decided:** nothing in the list's rows; nothing for MyWeli Pro accounts (decision 434).

### 15.2 What was checked

- `dart format` and `flutter analyze lib test`: nothing to report.
- The model, the list's store, the client's page and its accessibility tests: 151 passed. The
  fifteen other test files around the Clients list and a client's page, the console's two tests
  that read its source among them: 552 passed. Both on the last commit that changes code,
  `7458f6a6`.
- The whole app suite, on `7cffbb53`: **7,856 passed, 152 skipped, none failed**. And again after
  the rebase onto `main`, on the same code as `acf9eb8f`: **7,950 passed, 152 skipped, none
  failed** (the 94 more are `main`'s own new tests). The 152 skipped are the image comparisons,
  which run on Linux only: the pull request's own check runs them.
- The website's test that reads the app's source (`web/tests/store-linked-pages.test.tsx`): 195
  passed.
- **The images.** Two test fixtures gained the line, so two images changed. They were made on Linux
  by the goldens workflow on the branch (run `51749394445`, at `ccd4c0c2`), and looked at:
  `admin_client_page_narrow.png` (840 dp wide, text at 200 %: « Numéro non vérifié », the sentence
  for one other account on two lines, « Voir ces comptes » on one) and
  `admin_client_page_banned.png` (1440 dp wide: the sentence for three other accounts and the link,
  under the number). Of the run's 152 images, those two differ from the repository's and no other
  does; in each, the pixels that differ are inside the client's card, from the new line down. The
  commit after them (`7458f6a6`) changes nothing that is drawn; the pull request's own check
  compares all 152 again on Linux.

### 15.3 Each guard, broken on purpose

On commit `7cffbb53`, in a clean copy of it (a separate checkout, never the work). Each fault below
was introduced alone. The harness refuses a fault whose text does not match the file, checks that the
copy is clean before and after each one, and reads the names of the failed tests from the runner. A
control ran first, with no fault, on the seven test files concerned: 297 passed.

**41 faults: each applied, each compiled, each turned at least one test red** (156 test failures in
all, on 60 distinct tests).

A first round ran the same way on `ccd4c0c2`, before the review: 34 faults, each applied, each red
(119 test failures on 55 distinct tests). The round below is the whole list again on the corrected
code, with seven faults more for what the review changed.

| Fault, introduced alone | Tests red | Among them |
|---|---|---|
| M01 model: the count is not read | 30 | « a client’s page « ce numéro figure aussi sur … » a ban’s answer has no count: the page keeps its own » · « a client’s page « ce numéro figure aussi sur … » a fraction is not rounded into a count, and a number too large to be… » · and 28 more |
| M02 model: a count below zero is kept | 1 | « a client’s page « ce numéro figure aussi sur … » what is not a count is none: never a sentence about fewer than no ac… » |
| M03 model: a ban or a reactivation loses the count | 2 | « a client’s page « ce numéro figure aussi sur … » a ban’s answer has no count: the page keeps its own » · « « Ce numéro figure aussi sur … » after a ban, whose answer has no count, the line stays » |
| M04 model: two pages that differ by the count are equal | 1 | « a client’s page « ce numéro figure aussi sur … » two pages that differ by it alone are not the same page » |
| M05 words: one account is said in the plural | 3 | « the words the other accounts of a number: none says nothing; one; several » · « « Ce numéro figure aussi sur … » one other account: the sentence, then the link, under the number » · and 1 more |
| M06 words: no other account is said | 17 | « the ban active, and a date nobody can read: [] » · « the ban active, and the last ban never seen lifted: [Banni le 1 déc. 2026., Motif : Rendez-vous non honorés] » · and 15 more |
| M07 words: the link is heard as « Voir ces comptes » only | 4 | « heard: one first-level heading and its parts at the second; the card, its disputes, the bookings, then the bar, whose… » · « the words the other accounts of a number: none says nothing; one; several » · and 2 more |
| M08 card: what is said does not ask whether there is a number | 1 | « « Ce numéro figure aussi sur … » what is said is one rule, for the card and for its measure: nothing without a number… » |
| M09 card: the sentence above « Numéro non vérifié » | 2 | « heard: one first-level heading and its parts at the second; the card, its disputes, the bookings, then the bar, whose… » · « « Ce numéro figure aussi sur … » several, and nobody proved the number: under « Numéro non vérifié » » |
| M10 card: the link has no words of its own for a screen reader | 2 | « heard: one first-level heading and its parts at the second; the card, its disputes, the bookings, then the bar, whose… » · « « Ce numéro figure aussi sur … » the link is heard with what it leads to, and Tab reaches it after the number’s copy … » |
| M11 card: the link hands over the number as drawn, spaces included | 9 | « « Ce numéro figure aussi sur … » a list further down, with another client’s page between: that list is the one shown,… » · « « Ce numéro figure aussi sur … » a stored number the list would refuse to send (it holds an « @ »): the press moves n… » · and 7 more |
| M12 card: the link keeps the theme's padding at its sides | 3 | « the layout `holds`, no family named, as production builds it: the width asked is exactly what the card’s box leaves «… » · « the layout `holds`, the family pinned: the width asked is exactly what the card’s box leaves « Voir ces comptes », wh… » · and 1 more |
| M13 card: the measure does not ask the link | 3 | « the layout `holds`, no family named, as production builds it: the width asked is exactly what the card’s box leaves «… » · « the layout `holds`, the family pinned: the width asked is exactly what the card’s box leaves « Voir ces comptes », wh… » · and 1 more |
| M14 card: the measure asks the link with padding it does not have | 2 | « the layout `holds`, no family named, as production builds it: the width asked is exactly what the card’s box leaves «… » · « the layout `holds`, the family pinned: the width asked is exactly what the card’s box leaves « Voir ces comptes », wh… » |
| M15 measure: « no padding » is ignored | 2 | « the layout `holds`, no family named, as production builds it: the width asked is exactly what the card’s box leaves «… » · « the layout `holds`, the family pinned: the width asked is exactly what the card’s box leaves « Voir ces comptes », wh… » |
| M16 page: a press is taken while the page is not in front | 1 | « « Ce numéro figure aussi sur … » a press that arrives while another page is over this one moves nothing and searches … » |
| M17 page: a search the store refuses still leaves the page | 1 | « « Ce numéro figure aussi sur … » a stored number the list would refuse to send (it holds an « @ »): the press moves n… » |
| M18 page: the list always takes the place of the pages open | 1 | « « Ce numéro figure aussi sur … » …over a list that is itself over another page: what is under the list stays » |
| M19 page: the list is opened as it was, not searched | 9 | « « Ce numéro figure aussi sur … » a list further down, with another client’s page between: that list is the one shown,… » · « « Ce numéro figure aussi sur … » a stored number the list would refuse to send (it holds an « @ »): the press moves n… » · and 7 more |
| M20 store: the tab the list held is kept | 2 | « « Ce numéro figure aussi sur … » pressed over the list: back to it, « Tous », the number searched in ONE read, shown … » · « « Voir ces comptes » ONE read, of every status, at page 1, whatever tab, search and page the list held; its rows leav… » |
| M21 store: the tab, then the search: two reads | 5 | « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · and 3 more |
| M22 store: the rows and the page of the list as it was stay | 5 | « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · and 3 more |
| M23 store: a search with an « @ » is taken | 2 | « « Ce numéro figure aussi sur … » a stored number the list would refuse to send (it holds an « @ »): the press moves n… » · « « Voir ces comptes » nothing to search, or an « @ »: refused, nothing changes, and the list is told nothing » |
| M24 store: an empty search is taken | 1 | « « Voir ces comptes » nothing to search, or an « @ »: refused, nothing changes, and the list is told nothing » |
| M25 store: the search is not trimmed | 2 | « « Voir ces comptes » ONE read, of every status, at page 1, whatever tab, search and page the list held; its rows leav… » · « « Voir ces comptes » nothing to search, or an « @ »: refused, nothing changes, and the list is told nothing » |
| M26 store: the list is not told | 8 | « « Ce numéro figure aussi sur … » a list further down, with another client’s page between: that list is the one shown,… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · and 6 more |
| M27 store: the list is told for ever | 1 | « « Voir ces comptes » the list is told once; a plain search tells it nothing » |
| M28 store: the word survives the session's end | 1 | « « Voir ces comptes » the session ends before the list is in front: nothing is owed » |
| M29 list: it reads again on arriving, whatever brought the admin | 2 | « « Ce numéro figure aussi sur … » pressed twice in the same instant, with no list underneath: one search, the number s… » · « « Ce numéro figure aussi sur … » pressed with no list underneath: the list takes the place of the pages open, searche… » |
| M30 list: it asks « is it loading » instead of the store's word | 2 | « « Ce numéro figure aussi sur … » pressed twice in the same instant, with no list underneath: one search, the number s… » · « « Ce numéro figure aussi sur … » pressed with no list underneath: the list takes the place of the pages open, searche… » |
| M31 list: the search field is not given the focus | 5 | « « Ce numéro figure aussi sur … » a list further down, with another client’s page between: that list is the one shown,… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · and 3 more |
| M32 list: the focus goes to « Rafraîchir » instead | 5 | « « Ce numéro figure aussi sur … » a list further down, with another client’s page between: that list is the one shown,… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · and 3 more |
| M33 list: the refused address's sentence stays over the number | 2 | « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · « « Ce numéro figure aussi sur … » the list had refused an address typed in its field: the field shows the number, and … » |
| M34 list: after an erase the focus is no longer sent on | 7 | « erased 204: the list, read again, its bar, the focus on « Rafraîchir »; the row is gone » · « erased already gone: the list, read again, its bar, the focus on « Rafraîchir »; the row is gone » · and 5 more |
| M35 model: a fraction is rounded into a count | 1 | « a client’s page « ce numéro figure aussi sur … » a fraction is not rounded into a count, and a number too large to be… » |
| M36 model: a number too large to be a count is converted all the same | 1 | « a client’s page « ce numéro figure aussi sur … » a fraction is not rounded into a count, and a number too large to be… » |
| M37 words: what is heard does not begin with the words on screen | 4 | « heard: one first-level heading and its parts at the second; the card, its disputes, the bookings, then the bar, whose… » · « the words the other accounts of a number: none says nothing; one; several » · and 2 more |
| M38 card: a blank number counts as a number | 1 | « « Ce numéro figure aussi sur … » what is said is one rule, for the card and for its measure: nothing without a number… » |
| M39 page: a second press in the same instant is taken | 1 | « « Ce numéro figure aussi sur … » pressed twice in the same instant, with no list underneath: one search, the number s… » |
| M40 list: the field follows the tab and the search only, not each arrival | 2 | « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » |
| M41 list: an arrival is not counted | 2 | « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » · « « Ce numéro figure aussi sur … » asked again for the same number, from another visit of the page, with something else… » |

**Two lines no fault could turn red, said here and not counted above:**
- `isFinite` in the count's reading. It is there for the browser, where a number too large passes
  for a whole number; the tests run outside a browser, where it does not, so taking the word away
  changes nothing they can see.
- The line that lets « Voir ces comptes » be pressed again from the next frame on. No test can keep
  the page on screen after a press that was taken: the page always leaves. It is there so that a
  future change which keeps the page cannot leave a link that does nothing.

### 15.4 Not checked here

- **The console in a browser, on the real server.** It was not opened: it sits behind the owner's
  sign-in, and no test account exists. After the console's deploy, the owner's look: one of the
  three client accounts that share a number (§9.2) should say « Ce numéro figure aussi sur 2 autres
  comptes clients. », and its link should open « Clients », « Tous », with three rows.
- **A real screen reader, and a real voice-control tool.** The tests read the names the page gives
  to the browser; nobody listened to them.
- **Text at 200 % in a real browser.** The tests and one image draw it; no browser was zoomed.
- **A list of more than three rows for one number** (row 6 of §15.1): read in the server's code, not
  seen on data.

### 15.5 The independent review of the code (2026-12-25)

One reviewer, told to refute the change and not to agree with it, read the two commits at
`ccd4c0c2`. It read the code, ran single test files, and wrote its own throwaway tests outside the
repository. **It could not break what the change does** on any way into the page it tried: one
request for each way in (the list underneath, a list further down, from « Journal », from a salon's
page, by the address); no list left waiting for a read that never comes; nothing of the number in
the console's address, its history, a log, a message on screen, the screen reader's words or the
clipboard; the sentences right for 0, 1, 2, 3, a negative count, text, `true` and a missing key. It
found six smaller things. Each was read in the code by the author before being taken; the
corrections are commit `7458f6a6`.

| # | What it found | What was done |
|---|---|---|
| 1 | The list already applies « Tous » and the number (a first press), something else is typed in the search field and not sent, or an address is sent and refused; then « Voir ces comptes » is pressed again from another visit of the page. Nothing changes that the field follows, so it kept the other text, with the focus, over rows that were the number's. Seen in a test of its own. | **Corrected.** On each arrival from the link the field goes back to the applied search. Two tests, one for each text. |
| 2 | Two presses in the same instant, where no list is underneath: the page is still in front until the console has moved, so the number was sent twice. In real use it needs a double click across a frozen frame. | **Corrected.** One press, one search (§15.1, row 9). One test. |
| 3 | What a screen reader heard of the link, « Voir les comptes clients qui ont ce numéro », did not contain the words on screen, « Voir ces comptes ». The author had seen it too, while the review ran. | **Corrected** (§15.1, row 1): a new sentence, which the owner approved on 2026-12-25 (decision 453). A test says the heard words begin with the words on screen. |
| 4 | A count that is not a whole number: `1.9` was read as 1, and `1e999` took the whole page down. Only a wrong server sends either. | **Corrected.** Neither says anything now, and the page is read all the same. One test, on the values as JSON text. |
| 5 | A number stored blank, with a count of 1 or more: the sentence was drawn with a link that did nothing. The server refuses a blank number today. | **Corrected.** A blank number is no number: no sentence, no link. The card's own phone line for a blank number, which is from before this change, is left as it is. |
| 6 | The search finds text inside a value, the count is of exact numbers (row 6 of §15.1). | **Written down, not changed** (decision 434: the existing search). In §15.1, in the backlog and in the pull request, so the owner is not surprised by a list longer than the sentence's count. |

**Where the text said more than the code did,** each corrected: two comments in the list that
finding 1 made false; « in ONE read », true for one call and not for one press; a test named « that
list is the one shown », which did not compare the list with the one that was there (it does now);
and the two images, which were not committed yet when it read.

**One path it named and that is left as it is:** a press in the single frame after the session has
ended. The console then goes to the sign-in page; at the next sign-in, the Clients list shows that
search and its failure, with « Réessayer », where it would otherwise have read by itself. Pressing
« Réessayer » reads it.

**Not done by the review:** it did not run the tests that sweep the page's widths, it opened no
browser, and it did not read production.

### 15.6 After the build: the merge, the console's deploy and the owner's look, as run (2026-12-25)

All times UTC. Each step on the owner's own word, quoted.

| When | What | The owner's word |
|---|---|---|
| before the merge | The words a screen reader hears for the link are approved: decision 453 (commit `abc8ef1a`, documents only). `main` had gained #1024 (the screenshots' frame reader); it is merged into the branch with no conflict (`da30a6db`). A merge and not a second rebase, so that the commit ids this section names stay the ones on the branch. | « Approve it » |
| 13:04 | #1025 is merged by squash: `1afa7550` on `main`. Its tree is the tree of the head `da30a6db`, whose thirteen checks were green, the iOS build among them. The first merge request timed out before it reached GitHub; the pull request's state and head were read before it was sent again. | « Merge when green » |
| 13:06 | `deploy-admin.yml` is started on `main` (run 51789742266, `confirm=deploy`). It waits on the environment `admin-production`, whose only reviewer is the owner. | « Deploy the console » |
| 13:18 | The approval is sent through the API and read back: approved, by the owner's account, for `admin-production`. | « Yes, approve it » |
| 13:20 | The run ends in success. Its job took 114 seconds; the two deploys before it took 135 and 121. | |

**Read in the run's log.** The checkout took `1afa7550`. The build was `lib/main_admin.dart` with
`USE_API_BACKEND=true` and `API_BASE_URL=https://api.myweli.com`. 329 files, of which 2 were sent
and 327 were already there; then « Deployment complete ». The log holds three error lines, all from
the one step that is allowed to fail, in its own words: « A project with this name already
exists » (code 8000002).

**What that deploy carries.** The console's deploy before this one had built `ba1b973e`, on
2026-12-24. Between the two, #1025 is the only commit that changes the console's own files. Three
others change the client app's booking code (#1011, #1013, #1018); no file of the console's screens
or stores, nor its entry file, imports one of those files directly (shared code between them was
not followed further).

**Not read from a session: the live page.** `https://admin.myweli.com/` and its `main.dart.js`
answer a visitor with no session `302`, to the sign-in that stands in front of the console. That
the line is in what is served was therefore the owner's look, and only that.

**The owner's look, the same day: « it shows ».** Three things had been asked: the sentence
« Ce numéro figure aussi sur 2 autres comptes clients. » on the three accounts that share a number;
« Voir ces comptes » opening « Clients », « Tous », with three rows; nothing new on the other
clients' pages. The answer does not say which of the three were looked at.

**The server, read at 13:21:** health `200` twice; `myweli-api-00079-r8v` at 100 %, the revision of
§9.3.

**A question of the owner's after the look, not decided:** « maybe it would be good if it also
shows in the client list directly ? ». §3.4 left the list's rows out with one reason: « a count
per row for a mark the search already gives ». That reason holds only once the number is known.
The search lists the accounts of a number one types; nothing in the console says **which** numbers
are shared, short of opening each client's page, and that is what the look itself took: which three
accounts share a number had never been read (§9.2 read counts only). Showing it in the list is a
new question, with its own choices (the words of a mark in a row, a way to list only those
accounts, what the server's list answer gains): **no plan is written for it and nothing is built.**
