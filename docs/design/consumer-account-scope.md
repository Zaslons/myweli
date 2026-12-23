# App cliente — un compte qui sort emporte ses données : la déconnexion, la suppression, la session refusée — spec

| | |
|---|---|
| **Statut** | **Construit le 2026-10-25** sur `feat/consumer-signout-reset` — empilée sur F1 (#699) puis, F1 et F2 fusionnés, rebasée sur `main` (`dfdc4178`) le même jour. Validé le même jour — Q1 = **(a)** la personne reste où elle est, seul un écran du compte part vers la connexion ; Q2 = **(a)** le jumeau Pro dans une PR à lui (§8). Ce qui a été vu : §11 · **Complété le 2026-12-03** (§12) : les écrans — une réponse se dit à qui l'a demandée, une page ne ferme qu'elle-même · **et le même jour (§13, décision 315)** : quelqu'un d'autre qui se connecte par-dessus la page d'une personne arrive à l'Accueil |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-03 |
| **PRD ref / phase** | FR-AUTH-003 (session, « explicit logout ») · FR-AUTH-005 (suppression du compte) · V1 |
| **Module** | app cliente — l'authentification et l'état des écrans (`AuthProvider`, les fournisseurs montés dans `main.dart`) |
| **Origine** | [hygiene-batch9.md](hygiene-batch9.md) §14 (PR F1) : « Les fournisseurs de l'app cliente ne sont pas vidés à la déconnexion […] Hors de B9.8 ; proposé à part. » · BACKLOG **B9.13** |
| **Base** | `feat/batch9-components` (PR F1, `365a79b0`) : F1 réécrit les mêmes fournisseurs (`listError`, la sélection gardée vers B) ; cette PR s'empile dessus. |
| **Skills checked** | myweli-dev-guardrails ✓ · aucun changement serveur, ni web |

## 1. Le constat — relu sur le vrai chemin de code (`365a79b0`)

**Les fournisseurs vivent toute l'app.** `main.dart:129-141` crée
`AppointmentProvider`, `FavoritesProvider`, `MessagingProvider`,
`NotificationsProvider`, `NotificationPreferencesProvider` (et
`ProviderProvider`, `LocalityProvider`) une fois, au-dessus de
`MaterialApp.router`. Rien ne les recrée quand le compte change.

**Les trois façons de sortir d'un compte, et ce que chacune vide :**

| Sortie | Où | Ce qui est vidé |
|---|---|---|
| « Déconnexion » | `profile_screen.dart:163-176` → `AuthProvider.logout()` | les favoris seuls (`clearFavorites()`), **avant** la déconnexion — vidés même quand elle échoue |
| « Supprimer mon compte » | `profile_screen.dart:200-212` → `AuthProvider.deleteAccount()` | les favoris seuls |
| La session refusée par le serveur | `refreshing_http_client.dart:131-135` (le jeton de renouvellement révoqué, expiré, réutilisé, ou le compte supprimé ailleurs) | **rien, et le compte reste affiché** — voir plus bas |

**Ce qui reste du compte A quand B se connecte sur le même téléphone**
(chaque ligne lue dans le fournisseur, puis chez qui la lit) :

| Fournisseur | Ce qu'il garde de A | Où B le voit |
|---|---|---|
| `AppointmentProvider` | `appointments`, `selectedAppointment`, `error`/`errorCode`/`listError`, la clé d'envoi `_bookingKey` | « Mes rendez-vous » (trois onglets), la bande « Derniers rendez-vous » de l'Accueil, le détail d'un rendez-vous, et **« Donner mon avis » sur la page d'un salon** (`provider_detail_screen.dart:1061` lit `latestCompletedAppointment`) — jusqu'à la réponse de B |
| `NotificationsProvider` | la liste, `loadFailed`, les « lu » en cours (`_writing`, `_confirmedDuringLoad`, `_loadsOut`) | la liste des notifications, « Tout marquer comme lu » |
| `NotificationPreferencesProvider` | les préférences de A, `loadedPrefs` | « Préférences » : les interrupteurs de A une image, puis tant que la lecture de B n'a pas répondu |
| `FavoritesProvider` | vidé — mais une lecture de A encore en route s'y écrit après | les cœurs, « Mes favoris » |
| `MessagingProvider` | `outbox` : les confirmations envoyées pour les rendez-vous de A (numéro, salon, heure) | personne ne l'affiche aujourd'hui ; la donnée est là |
| `ProviderProvider` | `_starsByVisit` : les étoiles que A a données, par rendez-vous | jamais (les ids de rendez-vous de A ne sont pas ceux de B) ; la donnée est là |
| `AuthProvider` lui-même | `updateErrorCode`, `emailDevCode` ; **un envoi de photo de profil en cours** | une photo envoyée par A et finie après la connexion de B est enregistrée **sur le profil de B** (`uploadAvatar` → `updateUser` → `PATCH /me` sous le jeton de B) |

**Les réponses en route.** Vider ne suffit pas : une lecture partie sous A
(3G lente) qui répond après la déconnexion écrit les données de A dans le
fournisseur vidé. `loadAppointments` (`appointment_provider.dart:108`)
affecte la liste sans regarder qui l'a demandée ; `bookAppointment`
**ajoute** le rendez-vous créé (`:171`) à la liste en place — celle de B
si B a déjà lu la sienne, et elle y reste jusqu'au prochain chargement.

**La session refusée ne sort de rien.** Quand le serveur refuse le
renouvellement, `RefreshingHttpClient._exchange` efface la session stockée
(`:134`) et rend le 401 d'origine. Mais `AuthProvider._user` et
`ApiAuthService._currentUser` (`api_auth_service.dart:354-356`, un cache en
mémoire) gardent A : le Profil affiche A, et chaque lecture du compte
répond « Non connecté » (`api_appointment_service.dart:211-213` — la session
n'a plus de jeton) ou « Veuillez vous reconnecter. », jusqu'au redémarrage
de l'app. Personne ne remet rien à zéro, parce que personne ne sait.

## 2. Ce qui change

### 2.1 Un seul contrat, comme `ProSalonScope`

Le précédent de la maison est `core/access/pro_salon_scope.dart` : chaque
magasin d'un salon implémente `SalonScoped.resetForSalonSwitch()`, s'inscrit
dans `main_pro.dart` par `ProSalonScope.track(...)`, et
`ProAuthProvider.switchSalon` appelle `ProSalonScope.resetAll()`. L'app
cliente reçoit son jumeau, au niveau du **compte** :

- `core/access/account_scope.dart` : `abstract class AccountScoped { void
  resetForAccountChange(); }` et `AccountScope.track(...)` /
  `AccountScope.resetAll()` (références faibles, comme le jumeau).
- `main.dart` : chaque fournisseur du compte est créé par
  `AccountScope.track(...)` — `AppointmentProvider`, `NotificationsProvider`,
  `NotificationPreferencesProvider`, `FavoritesProvider`, `MessagingProvider`,
  `ProviderProvider`. **Pas** `LocalityProvider` (les communes, les mêmes pour
  tous).
- `resetAll()` **continue quand un magasin lève** (consigné par `AppLogger`,
  comme `ProSalonScope.bookingCreated`) : une sortie de compte qui
  s'arrêterait au troisième magasin laisserait les trois suivants à A.

**Ce que chaque magasin oublie** (retour à « pas encore demandé », puis une
notification) :

| Magasin | Remis à zéro | Gardé |
|---|---|---|
| `AppointmentProvider` | la liste, la sélection et son id, `isLoading`, les trois erreurs, la clé d'envoi (`settle()`) | — |
| `NotificationsProvider` | la liste, `loadFailed`, `error`, `isLoading`, les « lu » en cours, le compteur des lectures | — |
| `NotificationPreferencesProvider` | les préférences (valeurs par défaut), `loaded`, `loadFailed`, `saving`, `error`, `isLoading` | — |
| `FavoritesProvider` | ce que fait `clearFavorites()` aujourd'hui, plus `isLoading` | — (`clearFavorites` disparaît : la remise à zéro le remplace) |
| `MessagingProvider` | `outbox` | — |
| `ProviderProvider` | `_starsByVisit` seulement — **sans notification** (rien à l'écran ne les lit) | **tout le reste** : les salons, le salon ouvert, la commune choisie, le tri — publics, et les vider blanchirait l'Accueil sous la personne |
| `AuthProvider` (le sien) | `updateErrorCode`, `emailDevCode` | `error`/`otpErrorCode` : ce sont ceux de la connexion en cours |

**Ce qui n'est pas du compte et reste** : les histoires vues
(`StorySeenService`, des stories publiques), « déjà demandé la permission
des notifications » (`push_registration.dart:22`), la commune choisie —
trois réglages de l'appareil, pas de la personne.

### 2.2 Un seul déclencheur : le compte change

`AuthProvider` fait passer **chaque** changement de `_user` par un seul
endroit. Quand l'id du compte change — A → personne, personne → B, A → B —
`AccountScope.resetAll()` est appelé **dans le même bloc synchrone**, avant
la notification : aucune image ne voit le nouveau compte avec les données de
l'ancien. Les chemins :

- « Déconnexion » réussie ; une déconnexion qui échoue (le coffre du
  téléphone refuse) laisse A connecté **et** ses données — aujourd'hui elle
  vidait les favoris d'un compte encore connecté.
- « Supprimer mon compte » réussie ; refusée, rien ne bouge.
- La session refusée (§2.4).
- Toute connexion (Google, Apple, e-mail, téléphone) — d'un autre compte, ou
  du même : ce qui a pu tomber entre deux (une lecture de personne échouée)
  repart de zéro.
- La reprise au démarrage (personne → A) : rien n'est encore chargé, la
  remise à zéro ne coûte rien.

Le même compte (`updateUser`, la photo, le téléphone) ne remet rien à zéro.

Les écrans n'appellent plus rien à la main : `profile_screen.dart` perd ses
deux `clearFavorites()`.

### 2.3 Les réponses en route n'appartiennent plus à personne

Chaque magasin tient un **numéro de compte** (un entier, incrémenté par sa
remise à zéro). Une lecture ou une écriture le relève avant d'attendre ; à
la réponse, s'il a changé, **elle n'écrit rien** — ni données, ni erreur, ni
`isLoading` (une lecture de B peut être en cours). C'est la garde que F1 a
mise à `loadAppointmentById` (`_selectedId != id`), étendue au compte.

Une écriture déjà partie reste faite sur le compte de A — c'est juste, c'est
le sien ; seul son effet local est jeté.

**La photo de profil.** `uploadAvatar` revérifie le compte entre l'envoi du
fichier et le `PATCH /me` : une photo de A finie après la sortie n'est
enregistrée sur personne.

### 2.4 La session refusée devient une sortie

- `RefreshingHttpClient` **annonce** chaque session qu'il efface (le
  renouvellement refusé, une session sans jeton de renouvellement, une
  réponse illisible ou sans la nouvelle paire), par un flux statique qui
  porte l'identité de la session — la clé même de son vol unique
  (`_inflight`). Une panne de transport garde la session et n'annonce rien,
  comme aujourd'hui.
  > **Depuis F3 (2026-12-02), seul un 401 au renouvellement met fin à la
  > session** : une réponse illisible ou sans la nouvelle paire, un 429 ou un
  > 5xx la gardent et n'annoncent rien
  > ([backend-session-end.md](backend-session-end.md) §16).
- `AuthServiceInterface` gagne `Stream<void> get sessionEnded` : la session
  du client a pris fin **sans** déconnexion. `ApiAuthService` relaie
  l'annonce de **sa** session (pas celle du Pro, qui a sa clé) et oublie son
  `_currentUser`. `MockAuthService` peut la simuler (une couture de test) —
  les doublures savent échouer comme le serveur.
- `AuthProvider` l'écoute : connecté, le compte prend fin — `_user` à
  personne, la remise à zéro (§2.2), et un avis « session refusée » pour
  l'écran (§2.5). Déjà sorti, rien.

**Ce qu'elle ne fait pas** : désinscrire le téléphone des notifications —
l'appel demande une session vivante. Le jeton passe au prochain compte qui
se connecte ici (`ON CONFLICT (token) DO UPDATE SET user_id`,
`postgres_device_token_repository.dart:22`) ; d'ici là, une notification de A
peut encore arriver sur ce téléphone — celui dont A se servait.

### 2.5 Ce que la personne voit (Q1 = a)

> **Précisé par la décision 213 (A3, 2026-11-24 —
> [consumer-signin-push.md](consumer-signin-push.md) §2.7).** La connexion
> s'ouvre désormais PAR-DESSUS l'écran du compte, et y revient ; « Fermer »
> ramène à l'écran le plus proche qui sait se montrer déconnecté (l'Accueil
> s'il n'y en a pas). Les écrans du compte sont devenus quatre :
> `/appointment/…`, `/booking/confirm`, `/profile/notifications`,
> `/profile/data` — « Rendez-vous », « Actu » et « Modifier le profil »
> dessinent leur propre page déconnectée. L'avis lit enfin le DERNIER écran de
> la pile (`router.state`) : l'adresse de la configuration ignorait les écrans
> ouverts par `push`, c'est-à-dire tous les écrans du compte. Après
> « Déconnexion » et une suppression, l'Accueil (décision 208). **Pour la même
> personne : quelqu'un d'autre qui se connecte arrive à l'Accueil (décision 315,
> [§13](#13-quelquun-dautre-se-connecte-par-dessus--laccueil-2026-12-03-décision-315)).**
> Le texte ci-dessous est celui de la décision Q1 = a, avant A3.

- **« Déconnexion » et « Supprimer mon compte »** : rien ne change à l'écran
  (la confirmation, puis la connexion ; « Compte supprimé » pour la
  suppression).
- **La session refusée — proposé (Q1 a)** : la personne reste où elle est.
  - Une barre (`AppSnackBar`, info) : **« Votre session a expiré.
    Reconnectez-vous. »**, avec l'action **« Se connecter »** →
    `/login?returnTo=<ici>`.
  - Sur un écran du compte — `/bookings`, `/appointment/…`,
    `/notifications`, `/profile/edit`, `/profile/data`,
    `/profile/notifications`, `/booking/confirm` — l'app va à
    `/login?returnTo=<cet écran>` avec la même barre : c'est ce que « Mes
    rendez-vous » fait déjà pour une personne non connectée
    (`my_bookings_screen.dart:45-52`). Une réservation en cours sur
    `/booking/confirm` reprend, ses paramètres dans `returnTo`, après la
    connexion.
  - Ailleurs (Accueil, salons, carte, Profil, « À propos ») l'écran se
    redessine en invité, comme il le fait déjà.
  - Un seul endroit l'écoute : un widget à la racine (`MaterialApp.builder`,
    sous le `ScaffoldMessenger`), pas chaque écran.

Le cas réel le plus probable : l'app rouverte après longtemps, la session
morte ; la première lecture du compte (la bande de l'Accueil) la découvre —
l'Accueil reste, la barre le dit.

## 3. Les états et cas limites

- **Une lecture en route à la sortie** (« Mes rendez-vous » sur 3G, puis
  Profil → Déconnexion) : sa réponse tombe dans le vide.
- **Une réservation en route à la sortie** : faite sur le compte de A, elle
  n'est pas ajoutée à la liste de B.
- **Deux annonces de fin** (deux services refusés ensemble) : une sortie,
  une barre — la seconde trouve le compte déjà sorti.
- **La fin pendant une « Déconnexion »** : la déconnexion finit, l'annonce
  ne trouve plus de compte ; pas de barre.
- **La fin pendant un envoi de réservation** : le `POST` a reçu un 401, il
  n'a rien créé ; la personne se reconnecte et revient sur l'écran de
  confirmation ; la clé d'envoi est neuve.
- **A se reconnecte** : tout est relu, rien de l'ancienne session ne
  s'affiche en attendant.
- **Un magasin lève dans sa remise à zéro** : consigné, les autres sont
  remis à zéro quand même ; la sortie n'échoue pas.
- **Une notification touchée pendant la déconnexion** (le tampon de
  `PushMessageHandler`, rejoué à la connexion) : inchangé, hors périmètre
  (§9).

## 4. Le contrat

Aucun changement serveur, ni d'`openapi.yaml`. La garde « portée par
compte » des clés d'envoi existe déjà côté serveur
([write-idempotency.md](write-idempotency.md)) ; la clé neuve après une
sortie est une hygiène, pas une correction.

## 5. La sécurité

- **Ferme une divulgation sur l'appareil** : les rendez-vous, notifications,
  préférences et favoris d'un compte affichés à un autre sur le même
  téléphone (MASVS-STORAGE, en mémoire) — et **une écriture d'un compte sur
  un autre** (la photo de profil).
- Le serveur reste l'autorité : un « Donner mon avis » sur le rendez-vous de
  A envoyé sous B est refusé par lui ; c'est l'affichage qui mentait.
- Rien n'est consigné du compte ; l'annonce ne porte que l'identité de la
  session (`'secure:myweli_session'`), pas un jeton.
- Pas de nouvelle ligne au modèle de menace du serveur (BACKEND.md §7) :
  aucune frontière serveur ne bouge.

## 6. Les tests (rouges d'abord)

**Unitaires**, un groupe par magasin :
- la remise à zéro ramène chaque champ du tableau §2.1 à « pas encore
  demandé » et notifie ;
- une lecture partie avant la remise à zéro qui répond après n'écrit rien
  (données, erreur, `isLoading`) — et une lecture de B partie entre les deux
  garde son `isLoading` ;
- une écriture partie avant : son effet local est jeté
  (`bookAppointment` n'ajoute rien, `markRead` ne repasse rien à lu…).

**`AccountScope`** : `track`/`resetAll`, la référence faible, un magasin qui
lève n'arrête pas les autres.

**`AuthProvider`** : la remise à zéro une fois par sortie (déconnexion,
suppression, fin de session), et à la connexion ; jamais pour une
déconnexion échouée, une suppression refusée, `updateUser` ; **avant** la
notification (un écouteur qui lit les magasins à la notification les trouve
vides) ; la photo finie après la sortie n'appelle pas `updateUser`.

**`RefreshingHttpClient` / `ApiAuthService`** : un renouvellement refusé
annonce la session (sur chacun de ses chemins d'effacement) ; un succès ou
une panne de transport, non ; `ApiAuthService.sessionEnded` relaie la
sienne, pas celle du Pro, et oublie `_currentUser`.

**Le câblage** : une épingle de source sur `main.dart` — chaque fournisseur
du tableau §2.1 est créé par `AccountScope.track`, `LocalityProvider` non.

**Le widget demandé** (`test/widget/account_switch_test.dart`) : A connecté,
son rendez-vous affiché dans « Mes rendez-vous » et sur l'Accueil ; Profil →
Déconnexion → connexion de B avec sa lecture **tenue** : à chaque image
pompée, le rendez-vous de A n'est nulle part (Accueil, « Mes rendez-vous »,
le détail de son id) ; la lecture de B échoue → toujours rien de A ; elle
répond → celui de B. Et la session refusée : la barre, et un écran du compte
qui part vers la connexion avec son `returnTo`.

**Les mutations**, sur le travail commis : chaque remise à zéro retirée (une
par magasin), chaque garde de numéro retirée (une par lecture et écriture
gardée), le déclencheur retiré de chaque sortie, la remise à zéro après la
notification au lieu d'avant, `resetAll` qui s'arrête à un magasin qui
lève, l'annonce retirée, le filtre de session de `ApiAuthService`, la
revérification de la photo, chaque `track` retiré de `main.dart`.

## 7. Les mots

- **« Votre session a expiré. Reconnectez-vous. »** — la barre de la session
  refusée (ce qui s'est passé → ce qu'il faut faire, §17). « Expiré » couvre
  le cas courant ; une session révoquée ou un compte supprimé ailleurs la
  reçoivent aussi : la personne n'a qu'une chose à faire.
- **« Se connecter »** — son action, le verbe du bouton du Profil.

## 8. Questions au propriétaire

- **Q1 — la session refusée : où va la personne ?**
  - **(a) Elle reste où elle est (recommandé).** La barre et son « Se
    connecter » ; seul un écran du compte part vers la connexion, avec son
    `returnTo`. Une personne qui regardait un salon n'en est pas arrachée —
    et l'écran de connexion atteint par `go` n'a pas de retour (§9).
  - (b) Toujours vers la connexion, avec `returnTo`, comme le bouton.
  - (c) Sans un mot : l'app passe en invité.
- **Q2 — la même faille côté Pro.** Lu dans le code, non vérifié à l'écran :
  `ProAuthProvider.logout()` (`pro_auth_provider.dart:1081-1110`) ne remet
  pas les magasins par salon à zéro, aucune connexion Pro non plus, et le
  fil des notifications Pro (`main_pro.dart:163-170`, du compte) n'est
  jamais vidé. **(a) À part, une PR à elle (recommandé)** — la tâche est
  l'app cliente, et le contrat construit ici (`AccountScoped`) servira tel
  quel ; (b) dans cette PR.

## 9. Hors périmètre — noté

- **Le Pro** (Q2).
- **L'écran de connexion atteint par `go` n'a pas de retour** : après
  « Déconnexion », la personne ne peut que se reconnecter ou quitter l'app
  (le démarrage suivant va à l'Accueil en invité). C'est vrai aujourd'hui du
  bouton et de « Mes rendez-vous » ; Q1 (a) ne l'étend pas.
- **Le tampon des notifications touchées** (`PushMessageHandler`) : une
  notification de A touchée pendant la déconnexion est rejouée à la
  connexion de B ; le serveur refuse son rendez-vous, l'écran dit
  « introuvable ». Le vider à la remise à zéro casserait la reprise au
  démarrage (personne → A), qui est son rôle.
- **Le renvoi sous une autre session** : `RefreshingHttpClient.send` rejoue
  une requête qui a reçu un 401 avec le jeton stocké s'il a changé
  (`:61-63`) — si A est sorti et B entré pendant ce vol, la requête de A
  repart sous B. Il faut que le jeton de A expire pendant la requête **et**
  qu'une connexion entière tienne dans ce vol ; la garde du §2.3 jette déjà
  la réponse. Noté, pas traité.
- **La doublure des rendez-vous ignore le compte**
  (`MockAppointmentService.getUserAppointments` rend tout) : en démo, B voit
  les rendez-vous semés, quels qu'ils soient. Fidélité de la doublure, pas
  cette faille ; le test du §6 utilise sa propre doublure.

## 10. Definition of done

- [x] `flutter analyze` = 0 · format propre · la suite verte.
- [x] Chaque garde vue rouge par mutation sur le travail commis (§6, §11).
- [x] Ce spec « construit » (§11), le BACKLOG (B9.13), une entrée dans
  `docs/roadmap/entries/`, l'index `docs/design/README.md`.
- [x] Branche de fonctionnalité, PR ouverte pour revue ; aucune attribution
  à Claude.

## 11. Construite (2026-10-25) — ce qui a été vu

Sur `feat/consumer-signout-reset`, empilée sur F1 (#699, `ed65106b`), puis rebasée sur `main` une fois F1 et F2 (#700) fusionnés — la suite y est verte (2 850 essais). Le
mécanisme est celui du §2, avec quatre écarts, chacun trouvé en chemin :

1. **Un refus entendu pendant une suppression qui échoue sort quand même
   du compte.** Le §3 disait « une sortie, pas de barre » pour une annonce
   entendue pendant une « Déconnexion ». C'est vrai de la déconnexion, qui
   finit toujours ; pas d'une suppression dont la PROPRE requête est celle
   que le serveur refuse : elle échoue (« Veuillez vous reconnecter. »), et
   l'app restait connectée sans session — le défaut même de cette PR, trouvé
   par la relecture du correctif. L'annonce est gardée pendant la sortie et
   réglée à sa fin (`_doneLeaving`) : connecté encore, le compte prend fin,
   avec la barre.
2. **`updateUser` est gardé, pas seulement la photo.** Une modification du
   profil partie sous A et revenue après la déconnexion remettait A dans
   `AuthProvider` — connecté, sans session. Même garde que la photo : le
   compte au départ, le compte à l'arrivée.
3. **Une session illisible n'est pas annoncée.** Le §2.4 le promettait ;
   `send` lit le jeton avant de demander un échange, et un stockage illisible
   n'a pas de jeton — la branche est inatteignable. Annoncés : le
   renouvellement refusé, l'absence de jeton de renouvellement, une réponse
   illisible ou sans la nouvelle paire.
4. **`ProviderProvider` oublie sans notifier** (rien à l'écran ne lit ces
   étoiles ; reconstruire chaque liste de salons pour rien coûte sur un
   téléphone modeste).

**Ce qui a dû changer dans deux essais existants**, et pourquoi ce n'est
pas un affaiblissement :
- `consumer_avatar_test.dart` envoyait la photo AVANT que la session soit
  relue (le constructeur lance la lecture sans l'attendre) : une photo de
  personne. La garde du §2.3 la refuse — comme elle doit. Les deux essais
  attendent maintenant la session, ce que fait le seul écran qui l'envoie.
- Les quatre doublures mocktail d'`AuthServiceInterface` répondent
  `sessionEnded` (un flux vide).

**Les essais** — `account_scope_test.dart` (le contrat ; chaque sortie,
chaque connexion, jamais une déconnexion échouée, une suppression refusée ni
le même compte ; la remise à zéro AVANT la notification ; la session
refusée, pendant une déconnexion, pendant une suppression qui échoue ; la
photo et la modification revenues trop tard), `account_scope_stores_test.dart`
(chaque champ du tableau §2.1 dans un scénario où il n'est pas déjà à sa
valeur de repos, chaque lecture et écriture gardée, la clé d'envoi neuve),
`session_ended_test.dart` (chaque chemin d'effacement annonce, ni le succès
ni la panne de transport ; `ApiAuthService` relaie la sienne et oublie son
compte, pas celle du Pro ; la doublure), `account_switch_test.dart` (le
widget demandé : A, « Déconnexion » par le bouton, B dont les lectures sont
TENUES — à chaque image, rien de A sur l'Accueil, « Mes rendez-vous » ni le
détail de son id ; puis les lectures de B échouent, puis répondent ; la
session refusée sur l'Accueil et sur « Mes rendez-vous » ; « Déconnexion »
ne parle pas de session ; le câblage lu sur la vraie liste de `main.dart` ;
chaque préfixe des écrans du compte est une route de l'app).

**Une vérification qui ne voyait rien, d'abord** : la vérification de
l'Accueil passait AVANT le correctif — la bande « Derniers rendez-vous » est
sous « À la une », hors de la zone construite d'un écran de 600 px. L'essai
pose maintenant un écran de 3 000 px et, d'abord, montre la bande de A **à
A** : le témoin sans lequel « rien de A » ne prouve rien. Il est alors
devenu rouge pour la bonne raison (« Accueil, frame 1: account B is shown
A's booking »).

**Ce qu'aucune mutation ne peut voir, dit plutôt que caché** :
`_writing` et `_confirmedDuringLoad` vidés (des ids de notifications de A,
qu'aucune liste de B ne contient), `_selectedId` remis à null (la garde du
compte le couvre déjà), `_currentUserId` des favoris (la liste vide
relit de toute façon). Hygiène, gardée, non épinglée.

**Vérifié** :
- La suite de l'app : **2 840 essais verts**, 58 sautés (les photos, Linux
  seulement) ; `flutter analyze` à 0, le format propre.
- **83 mutations, toutes vues rouges** sur le travail commis, aucune par une
  erreur de compilation, chaque restauration vérifiée octet par octet : la
  portée (une qui lève, une qui s'arrête au premier), chaque déclencheur
  (déconnexion, suppression, chaque connexion, la session refusée, sa barre,
  le report pendant une sortie et son règlement), la remise à zéro APRÈS la
  notification, le même compte qui remettrait à zéro, chaque champ de chaque
  remise à zéro, chaque garde de numéro de compte (14), la photo et la
  modification, chaque chemin d'annonce du client HTTP, le filtre et l'oubli
  d'`ApiAuthService`, la doublure, la barre (jamais partie, restée, action
  morte, dite à chaque notification), chaque préfixe des écrans du compte,
  chaque `track` de `main.dart`. **Une ne se voyait que dans l'essai
  unitaire** — la sélection gardée : dans le widget, A n'avait jamais ouvert
  son détail. A l'ouvre maintenant avant de se déconnecter, et elle est
  rouge dans les deux.
- Les photos : aucune ne bouge — `goldens.yml` lancé sur la branche (run
  40230156717) a redessiné les 58 sur Linux et `git status` n'a rien
  listé. Attendu : la barre n'apparaît que sur une session refusée, la
  remise à zéro n'a pas de pixel. (Une PR empilée n'a pas la CI de `main` ;
  elle tournera au reciblage.)

**Non vérifié** : sur un téléphone, une session réellement refusée par le
serveur de production (il faudrait révoquer un jeton de renouvellement réel).

> **2026-10-28 — rebasée sur `main`** (après B9.9 #706/#707, B0.11 #711 et
> le lot 0).
> - **Un seul conflit :** `favorites_provider.dart`. Le compteur de compte
>   de cette PR se trouvait à côté de la liste, devenue `List<SalonId>` ;
>   les deux sont gardés.
> - **Une correction dans les tests :** les quatre réservations de
>   `account_scope_stores_test` et `account_switch_test` nomment leur salon
>   en `SalonId`, comme le reste de la suite.
> - **Aucun autre changement :** analyse à 0 ; les tests des fichiers
>   touchés passent.

## 12. Les écrans (2026-12-03) — une réponse se dit à qui l'a demandée, une page ne ferme qu'elle-même

**Origine** : le reste du §13.7 de [pro-account-scope.md](pro-account-scope.md)
(« Supprimer mon compte », la même forme dans l'app cliente), puis la lecture de
tous les écrans de cette app pour la même forme : une attente sur le serveur, puis
une déconnexion, une navigation, une fermeture ou un message du
`ScaffoldMessenger` de l'app. **Chaque défaut ci-dessous a été reproduit par un
essai rouge avant d'être corrigé.** Aucun changement serveur, aucun texte nouveau.
Arrive chez les gens avec la prochaine version de l'app cliente.

### 12.0 Ce que cette app a de différent de MyWeli Pro : une page survit à son compte

Dans MyWeli Pro, sortir d'un compte remplace toutes les pages. Ici, la session
refusée par le serveur **laisse la page en place** : la connexion s'ouvre par-dessus
et y revient ([consumer-signin-push.md](consumer-signin-push.md) §2.7), pour la
personne qui se connecte *(depuis le §13, écrit le même jour : pour la même personne ;
quelqu'un d'autre arrive à l'Accueil)*. Deux conséquences :

- **`mounted` est vrai pour la personne suivante** : il ne garde ni d'elle, ni de la
  page du dessous ;
- **le cas ordinaire est la même personne qui revient**, et ce qu'elle avait demandé
  avant est toujours à elle. La règle de MyWeli Pro (une nouvelle connexion est une
  nouvelle session, donc quelqu'un d'autre) est fausse ici : *elle a été construite
  d'abord, et la relecture l'a réfutée* — une réservation acceptée pendant qu'Awa se
  reconnectait n'était dite à personne, et son bouton en faisait une seconde.

`AuthProvider` a donc deux numéros :

| | Bouge quand | Sert à |
|---|---|---|
| `person` | **quelqu'un d'autre** se connecte que la dernière personne connectée | `someoneElseSince(asked)` : ce qu'un écran dit et fait d'une réponse |
| `account` | la session change : une sortie, une entrée, la même personne de retour | ce qui montre « occupé », et ce que les magasins tiennent |

Relevé avant l'attente, comparé après. **Sortie sans personne après elle, elle est
celle qui regarde** : elle apprend encore un refus. Quelqu'un d'autre venu puis
reparti compte.

Ce que la personne suivante recevait demande une requête encore en route pendant
toute une connexion : rare. Ce qu'elle recevait alors ne l'était pas (une page fermée,
la capture du paiement d'une autre, ses coordonnées).

### 12.1 « Supprimer mon compte »

Awa confirme, le serveur tarde, aucun signe d'attente ; elle touche
« Déconnexion », Binta se connecte. La réponse d'Awa arrive :

- **acceptée, elle déconnectait Binta** (`AuthProvider.deleteAccount` faisait
  `_setUser(null)` sans regarder qui est là) ;
- **et elle effaçait la session gardée de Binta**, et ce que le service retenait
  d'elle (`ApiAuthService.deleteAccount`) ;
- **refusée, personne ne le disait à Awa** : la page partie, l'écran se taisait, et
  le motif restait dans `AuthProvider.error`, que le formulaire de connexion
  affiche sous lui. Elle pouvait croire son compte supprimé ;
- **acceptée pendant une « Déconnexion » encore en route** (elle attend le serveur,
  10 s au plus, depuis F3) : le compte sortait tout de suite, quelqu'un pouvait
  entrer, et la fin de la déconnexion sortait cette personne-là.

Ce qui change :

- `deleteAccount()` rend `null` quand quelqu'un d'autre est entré : ni sortie, ni
  navigation, ni message. Sinon, ce qu'il en est (`AccountDeletion`) : le motif d'un
  refus, ou rien ; et si c'est la suppression qui l'a fait sortir. **Le résultat se
  dit à la personne où qu'elle soit** : ailleurs dans l'app, ou sortie sans personne
  après elle. « Accueil » (décision 208) seulement si la suppression l'a fait
  sortir : sortie d'elle-même, elle est déjà où elle est allée depuis ;
- **reconnectée avant la réponse** : le compte parti, la session qu'elle vient
  d'ouvrir est partie avec ; elle est déconnectée, même si le stockage du téléphone
  refuse, et l'apprend. Refusée, elle reste ;
- **une « Déconnexion » demandée entre-temps finit d'abord**, et une seule à la
  fois : personne n'entre avant, et le dernier mot est celui du compte, pas celui de
  la sortie ;
- `RefreshingHttpClient.forget(since:)`, fait pour MyWeli Pro, sert ici aussi ; il
  dit maintenant s'il a oublié quelque chose, et le service ne laisse partir ce qu'il
  retenait qu'à ce moment-là ;
- **la ligne dit qu'elle travaille** et ne se touche pas deux fois
  (`isDeletingAccount`, `SettingsTile.isLoading` : le chargement à la place du
  chevron). « Profil » fermé puis rouvert le dit encore. **« Déconnexion » reste
  ouverte** : une requête lente ne retient personne. La ligne de la personne
  suivante est libre tout de suite, et la fin en retard d'Awa ne libère pas la
  sienne ;
- **la question elle-même** survit à son compte : « SUPPRIMER » tapé par Awa et
  confirmé par Binta ne demande plus rien. « Annuler le rendez-vous ? » et « Reporter »
  de même.

### 12.2 Ce qui se dit sur le message de l'app

Le `ScaffoldMessenger` est celui de l'app entière : la page partie, il parle encore.

| Écran | Ce que la personne suivante lisait |
|---|---|
| Un avis — « Signaler » (la page du salon, « Les avis ») | « Merci. Notre équipe va examiner cet avis. » |
| Le cœur — la page du salon, une carte, une ligne | « Ajouté aux favoris », **avec un « Annuler » qui aurait touché à ses favoris à elle** |
| Le cœur d'une personne non connectée, posé après sa connexion | « Une erreur est survenue », **alors que le salon avait été ajouté** |

« Annuler » n'est offert qu'au compte qui a touché, et **se vérifie encore au moment
où on le touche** : quand un lecteur d'écran est allumé, la barre attend qu'on la touche,
et peut survivre au compte ([SYSTEM.md](SYSTEM.md) §15).

Les trois cœurs étaient trois copies ; ils appellent maintenant `tapHeart`
(`heart_after_sign_in.dart`), qui dit **ce qui a été fait** : un cœur dessiné vide avant
que les favoris soient lus, sur un salon qui en était un, le retirait en disant
« Ajouté aux favoris ». `FavoritesProvider.addIfMissing` rend ce que le serveur a
répondu, et plus « échec » dès que le compte a changé.

### 12.3 Les pages et les feuilles

**Pour la personne suivante, connectée par-dessus la page** (elle n'y revient plus depuis
le §13 ; ces gardes tiennent encore pendant l'étape du numéro de la connexion) :

| Écran | Ce qu'elle recevait |
|---|---|
| Un rendez-vous — « Annuler » | la page fermée, « Rendez-vous annulé » |
| Un rendez-vous — « Reporter » | « Rendez-vous reporté » |
| Un rendez-vous — **« Voir ma capture »** | **la capture du paiement d'une autre**, en grand |
| « Confirmer » une réservation | emmenée sur « Rendez-vous », et le message de confirmation préparé **avec son numéro** |
| « Donner mon avis », l'acompte | « Merci pour votre avis », « Acompte envoyé » |
| « Modifier le profil », la photo | « Erreur lors de la mise à jour », la photo d'une autre qui monte sur la sienne |
| « Préférences » | « Impossible d'enregistrer » |

**Une feuille s'en va quand quelqu'un d'autre se connecte par-dessus elle**, qu'une
requête soit en route ou non (`CloseForSomeoneElse`) : ce qu'Awa a écrit, la capture
qu'elle vient de joindre ne sont pas à lire, ni à envoyer, par Binta. Awa de retour la
retrouve, avec ce qu'elle a écrit.

**Une seule personne suffit** :

- **`Navigator.pop` ferme ce qui est au-dessus, pas la page qui l'appelle.**
  « Annuler » un rendez-vous, « Modifier le profil », « Changer d'adresse e-mail »,
  « Donner mon avis » et l'acompte fermaient la page ouverte entre-temps, ou celle du
  dessous pendant que la leur glissait dehors (≈ 300 ms). Une page utilise
  `popOwnRoute` ; une feuille, `closeOwnSheet`, qui la retire **aussi de sous une autre
  page** : `popOwnRoute` l'y laissait, et on la retrouvait en train de tourner pour
  toujours ;
- **un rendez-vous annulé pendant qu'une autre page le recouvre** est annulé quand on y
  revient : son « Annuler le rendez-vous » y était encore ;
- **« Voir ma capture » s'ouvrait par-dessus une autre page.** Elle ne s'ouvre plus
  que sur la sienne, et l'offre des notifications après une réservation non plus ;
- **« Modifier le profil », la session terminée pendant l'enregistrement** (entendue par
  une autre requête) : la barre « Votre session a expiré. Reconnectez-vous. », avec son
  « Se connecter », était remplacée aussitôt par « Erreur lors de la mise à jour ». Elle
  reste.

Dans `AuthProvider`, la fin d'une requête de la personne précédente ne touche plus
`isLoading`, `isUploadingAvatar` ni la progression : elle rendait son bouton à la
personne suivante au milieu de sa propre requête.

### 12.4 « Confirmer » : une réservation, pas deux

**Trouvé en lisant les mêmes lignes, et une seule personne suffit.** Une réservation
faite règle sa clé d'envoi ([write-idempotency.md](write-idempotency.md)) : toute
réservation demandée ensuite est une autre, que rien n'arrête. Trois chemins y menaient :

- **le bouton était rendu dès la réponse**, pendant que l'app enregistrait le téléphone
  pour ses notifications (là où elles sont permises) : un aller-retour avec le serveur,
  sans limite de temps, avant d'aller sur « Rendez-vous ». Un second toucher, une
  seconde réservation ;
- **la feuille de l'acompte fermée à la main** pendant la requête : la réservation se
  faisait en silence, et « Payer l'acompte » était libre ;
- **la page quittée avant la réponse** : en silence aussi, et l'on recommençait.

Et l'inverse, avec l'acompte : **refusée parce que sa session finissait**, le motif
s'écrivait dans la feuille, la connexion s'ouvrait aussitôt par-dessus, et « Fermer »
fermait le tout. Elle avait payé le salon, et croyait avoir réservé.

Le serveur refuse la seconde si personne d'autre n'est libre à cette heure
(`slot_unavailable`) ; avec « Sans préférence » et un autre employé libre, il
l'accepte. *Lu dans `booking_service.dart`, pas essayé en production ; si c'est déjà
arrivé à quelqu'un : pas cherché.*

Maintenant :

- le bouton reste occupé **jusqu'à ce que la page parte**, et revient après un refus ;
- l'enregistrement du téléphone part sans être attendu
  (`PushRegistration._registerMeanwhile`) : un serveur qui ne répond pas ne retient
  personne ;
- la feuille de l'acompte ne réserve plus : elle s'ouvre **après** la réservation
  (décision 416, [client-book-then-deposit.md](client-book-then-deposit.md)), sur
  cette page seulement et pour la personne qui a réservé. Fermée à la main pendant
  que la capture part, elle laisse l'envoi à la page, qui l'attend et dit ce qu'il
  en est. Un refus de la réservation arrive donc avant tout paiement ;
- **ce qu'il en est se dit où que soit la personne**, acceptée ou refusée : les phrases
  nomment la réservation, elles se lisent sur une autre page. Refusée à quelqu'un qui
  n'est plus connecté, la barre garde « Se connecter » : elle prend la place de celle qui
  disait la session finie ;
- la connexion ouverte par-dessus, parce que la session vient de finir, n'est pas
  retirée : la page attend qu'elle se ferme (`SignInGate.whenClosed`) ;
- **la note écrite par Awa s'en va quand quelqu'un d'autre se connecte par-dessus** :
  elle serait partie au salon avec la réservation de Binta. Le bouton de Binta est libre
  tout de suite, et la réponse en retard d'Awa ne libère pas le sien.

### 12.5 « Mes données »

L'export se fait de deux lectures (les rendez-vous, les favoris), puis du compte
relevé au départ. La personne suivante connectée par-dessus la page, la lecture en
retard finissait le fichier de la première : **son nom, son e-mail et son numéro, avec
les rendez-vous de l'autre**, à l'écran et sous « Copier ». La session se compare
maintenant avant de faire le fichier. Quelqu'un est là : la page relit d'elle-même.
Personne : elle dit ce qu'elle dit ouverte sans compte, avec « Réessayer ».

**Et le fichier déjà à l'écran** restait pendant que la page relisait pour la personne
suivante, « Copier » compris, pour de bon si sa lecture échouait. Il s'en va d'abord.

### 12.6 Ce qui a été lu

Tous les écrans de `screens/` hors `provider/` et `admin/`, et les widgets que
`main.dart` monte. Ce qui n'est pas dans les tableaux ci-dessus :

| Lu | Pourquoi rien à changer |
|---|---|
| « Déconnexion » (Profil) | l'attente EST la sortie, partagée (`logout()`) ; personne n'entre avant sa fin |
| La connexion (Google, Apple, e-mail, le numéro) | « Fermer » et le retour attendent la fin de la requête ; elle ferme sa propre page (`_leave`) et répond à qui l'a ouverte |
| La confirmation sans compte, le cœur, « Signaler », « Modifier le profil » d'une personne non connectée | l'attente est une personne, pas le serveur, et la porte (`SignInGate`) n'ouvre rien par-dessus |
| `SessionEndedNotice` | ne ferme que des écrans du compte, un par un, en relisant la page du dessus |
| « Actu » — « lu », « Tout marquer comme lu » | `mounted`, et seulement si la page est au-dessus ; sortie du compte, la liste s'en va |
| « Préférences » — « Activer les notifications » | la réponse est celle du téléphone, pas du compte |
| « Rendez-vous », l'Accueil, les salons, « Les avis » (la lecture), les créneaux | des lectures : elles n'écrivent que leur propre page |
| La carte — le cœur de la feuille | une annonce portée par la feuille après `mounted` ; rien sur le message de l'app |
| La carte ouverte sur un salon | le salon est déjà en main quand on vient de sa page ; sinon, une lecture publique, dite à la personne qui l'a ouverte |
| « Confirmer », la page recouverte par une autre avant la réponse | `go('/bookings')` quand même : la laisser dessous, c'est la retrouver avec un « Confirmer » qui réserverait encore |
| Les stories, l'ouverture, « À propos », les liens, l'itinéraire, le calendrier, Wave | le téléphone répond, pas le serveur |
| Une notification touchée | [§9](#9-hors-périmètre--noté), inchangé |
| `phone_login_screen`, `otp_verify_screen` | sans route depuis la connexion par e-mail (gardés pour le SMS) ; **à relire s'ils reviennent** |

### 12.7 Les essais

- `client_screens_late_answers_test.dart` — les vrais magasins de l'app, deux vrais
  comptes des doublures et une réponse retenue. Chaque geste, accepté et refusé : la
  personne est sortie et la suivante est entrée ; la suivante est entrée par-dessus la
  page ; **la même s'est reconnectée par-dessus la page** ; la personne est sortie et
  personne n'est entré ; elle est ailleurs dans l'app. Puis la ligne qui travaille, les
  deux sorties ensemble, les pages et les feuilles qui se ferment, « Confirmer »,
  « Mes données ».
- `session_sign_out_test.dart` (la session gardée, et ce que le service retient),
  `account_scope_test.dart` (`someoneElseSince`, cas par cas) et
  `account_delete_test.dart` (ce que `deleteAccount` rend : leurs essais lisaient un oui
  ou un non, et un motif dans `error`), `auth_provider_email_change_test.dart`,
  `push_offer_test.dart` (l'enregistrement qui ne répond jamais), `sign_out_busy_test.dart`
  (deux sorties n'en font qu'une).
- **Vus rouges contre le code de `main`** (`188242c5`) : 104, chacun lu pour sa raison.
  Un seul ne décrit pas un défaut de `main` (comment le téléphone oublie la session
  rouverte avant une suppression). Les autres essais décrivent ce que `main` faisait déjà
  bien — la même personne entend, la page se ferme.
- **Les mutations, sur le travail commis** : chaque garde, chaque condition, chaque
  fermeture ramenée à `Navigator.pop` — **127 rouges sur 127**. Les passages précédents
  en avaient laissé dix-huit vertes : chacune a donné un essai (la question fermée sans
  réponse, deux suppressions à la fois, les boutons de la connexion pendant un
  enregistrement en route…) ou du code en moins. Une n'avait été rouge que parce que
  l'essai lui-même était cassé : le lanceur refuse maintenant de partir si le travail
  commis n'est pas vert.
- **Une relecture indépendante, en deux passes**, chargée de réfuter, avec ses propres
  essais.
  - La première : deux régressions de cette PR (la même personne de retour prise pour une
    autre — d'où `person`, §12.0 —, et « Changer d'adresse e-mail » qui disait avoir
    échoué), une feuille recouverte qui tournait pour toujours, les deux autres chemins
    vers une seconde réservation, l'« Annuler » d'un cœur touché par quelqu'un d'autre.
  - La seconde, sur ces corrections : le fichier de « Mes données » et la note de
    « Confirmer » laissés à la personne suivante, l'acompte refusé jamais dit, les
    questions répondues par une autre.
  - Tout est corrigé, sauf ce que le §12.8 liste.
- `flutter test` : 5 552 verts, 115 sautés (les photos, Linux seulement) ; `flutter analyze` : 0.

### 12.8 Restes

- **Des pages quittées avant la réponse se taisent**, un refus compris : annuler ou
  reporter un rendez-vous, un avis, l'acompte d'un rendez-vous déjà pris (leur feuille
  fermée à la main), « Modifier le profil ». La règle du §12.0 voudrait qu'un refus s'y
  dise aussi ; c'est la décision déjà notée pour MyWeli Pro (où le dire, et avec quels
  mots — « Une erreur est survenue. » sur une autre page semble parler d'elle).
- ~~**Ce qu'une page montre déjà, quand quelqu'un d'autre se connecte par-dessus** : « Voir
  ma capture » ouverte en grand y est encore à son retour, et un rendez-vous d'Awa laisse
  une page « introuvable » à Binta.~~ **Répondu par le propriétaire le même jour : l'Accueil
  (décision 315, §13).**
- **La clé d'envoi d'une réservation est neuve après une reconnexion**, même de la même
  personne : une réponse perdue sur le réseau, la session finie entre-temps, et
  « Confirmer » de nouveau ne se reconnaissent pas. Trois choses à la fois ; les clés
  différentes sont prouvées, deux réservations non.
- **L'image qu'on choisissait pour une feuille** reste ouverte, seule, quand la feuille
  s'en va d'en dessous ; ce qu'on y choisit ne va nulle part.
- **« Changer d'adresse e-mail » recouverte par une autre page** au moment où elle
  réussit : c'est dit, mais en y revenant on retrouve le code déjà utilisé.
- ~~**Une barre avec une action ne s'en va plus toute seule, dans les deux apps**
  (« Annuler », « Se connecter »).~~ **Fait le 2026-12-03** : elle tient les 3, 6 ou 10 s
  de SYSTEM.md §15, et attend la personne quand un lecteur d'écran ou un contacteur est
  allumé. Ce n'était pas une version récente de Flutter : la règle de §15 a été écrite sur
  une version (3.38.6) qui faisait déjà rester ces barres. Elle n'avait jamais été vraie.
- **« Signaler » ou un cœur refusé parce qu'une autre requête a vu la session finir** :
  leur échec remplace « Votre session a expiré · Se connecter ». Y retoucher ouvre la
  connexion.
- **Non vérifié** : sur un vrai téléphone. Rien n'arrive chez les gens avant la
  prochaine version de l'app cliente.

## 13. Quelqu'un d'autre se connecte par-dessus : l'Accueil (2026-12-03, décision 315)

**La question** (§12.8) : la session finit sous la page d'Awa, la connexion s'ouvre
par-dessus, et c'est Binta qui se connecte. La décision 213 la ramenait sur la page
d'Awa. **Réponse du propriétaire : « Yes, go to Accueil »**. Elle précise la décision
213, qui reste entière pour Awa.

### 13.1 La règle

**Les pages ouvertes pendant la session d'Awa sont les siennes. Quand quelqu'un d'autre se
connecte, elles s'en vont, toutes. La personne est sur la page qu'elle a ouverte depuis, ou
à l'Accueil.**

| Qui se connecte | Par-dessus | Arrive |
|---|---|---|
| Awa de nouveau | sa page | sur sa page, avec ce qu'elle y avait écrit (décision 213) |
| **quelqu'un d'autre** | une page ouverte avant la fin de la session d'Awa | **à l'Accueil** |
| quelqu'un d'autre | une page ouverte **depuis** : la sienne, ouverte sans compte | sur cette page ; « Confirmer », le cœur, « Signaler » continuent (décisions 204 et 205) ; « Retour » mène à l'Accueil, plus à ce qu'Awa avait laissé dessous |
| n'importe qui | une page ouverte après « Déconnexion », ou sans que personne ait jamais été connecté | sur cette page : « Déconnexion » mène déjà à l'Accueil (décision 208) |

- **Quel que soit le chemin vers la connexion** : ouverte d'elle-même sur un écran du
  compte, la barre « Votre session a expiré », le « Se connecter » de la page, un cœur.
- **« Quelqu'un d'autre » est celui du §12.0** (`person`) : quelqu'un entré puis reparti
  compte aussi. Deux comptes d'une même personne sont deux personnes : l'app ne peut pas
  le savoir.
- **La page d'Awa ne se voit pas en passant** : elle s'en va avec la connexion, pas après.
- **La barre « Votre session a expiré » s'en va dès que quelqu'un se connecte**, Awa
  comprise : elle parlait de la session d'avant. Restée là, son « Se connecter » ouvrait la
  connexion par-dessus quelqu'un de connecté, et menait une autre personne sur une page
  ouverte depuis. Celui d'une réservation refusée (§12.4) n'ouvre plus rien si quelqu'un est
  connecté.
- **Pas d'autre phrase** : la personne vient de se connecter, l'Accueil est à elle.

### 13.2 Ce que la personne avait demandé avant de se connecter

Binta, sans compte, touche quelque chose sur une page qu'Awa avait laissée ouverte, puis
se connecte. Elle arrive à l'Accueil :

- **un cœur est posé quand même**, et dit (« Ajouté aux favoris », décision 205) : il n'a
  pas besoin de la page, et rien ne montrerait qu'il n'a pas été posé ;
- « Confirmer » et « Signaler » s'arrêtent là : rien n'est réservé ni signalé, et cela se
  voit. Elle choisit de nouveau.

### 13.3 Comment

- `SessionEndedNotice` apprend la fin de la session et connaît le routeur : il retient
  **les pages ouvertes à ce moment-là** (leur clé dans la pile) et de qui elles sont. Une
  session qui finit sous la connexion (l'étape du numéro) n'en retient aucune : la page du
  dessous n'est pas à cette personne.
- La connexion, avant de se fermer, lui demande de les fermer (`closeSomeoneElses`). S'il y
  en a, la pile est refaite sans elles et sans la connexion : l'Accueil, puis les pages
  ouvertes depuis, **telles quelles** (`GoRouter.restore`). Sinon, la connexion se ferme
  comme avant.
- **Qui l'avait ouverte est répondu à l'image suivante**, ces pages parties : « Confirmer »,
  « Signaler », « Modifier le profil » demandent déjà si leur page est encore là, et
  s'arrêtent. Répondu tout de suite, « Confirmer » ouvrait la confirmation par-dessus
  l'Accueil. Répondu une fois la connexion glissée dehors (≈ 300 ms), la page de la personne
  attendait, et « Confirmer » touché de nouveau en ouvrait deux.
- **Les gardes du §12 restent** : pendant l'étape du numéro, la personne suivante est déjà
  connectée et les pages d'Awa encore dessous.

### 13.4 Hors périmètre

- **La personne suivante qui ne se connecte pas** : « Fermer » mène à l'écran le plus
  proche qui sait se montrer déconnecté (décision 213), inchangé. Sans compte, elle peut
  revenir en arrière sur les pages d'Awa, qui se montrent déconnectées.
- **Une feuille ouverte sur l'Accueil même** (le choix de la commune, une annonce) y reste :
  elle ne tient rien d'une personne.
- **MyWeli Pro** : une sortie y remplace déjà toutes les pages.
- **Le site** : la connexion y est une page à part, à la place de la précédente ; rien
  n'y reste ouvert dessous. La page où elle revient n'a pas été relue ici.

### 13.5 Les essais

- `sign_in_by_someone_else_test.dart` : les vraies routes de l'app, ses vrais magasins et le
  vrai écran de connexion, rempli comme une personne le fait, regardé image par image. Chaque
  sorte de page, pour quelqu'un d'autre et pour Awa ; ce qui reste sous une page ouverte
  depuis ; la barre ; ce qui avait été demandé avant ; l'étape du numéro ; une notification
  qui attendait.
- **Vus rouges contre le code de `main`** (`1a7651e5`) : 22 sur 37. Les autres disent ce que
  `main` faisait déjà bien (Awa revient sur sa page, la page ouverte depuis est gardée) et
  que la règle ne devait pas casser.
- **Les mutations, sur le travail commis** : **26 rouges sur 26**. Les passages précédents en avaient
  laissé huit vertes : elles ont donné des essais, ou du code en moins.
- **Une relecture indépendante, en deux passes**, chargée de réfuter, avec ses propres essais.
  - La première, sur une version qui allait seulement à l'Accueil : « Retour », depuis la
    page de Binta, menait à la capture du paiement d'Awa, ou à son signalement en cours, que
    « Signaler » envoyait dans la session de Binta ; la barre restait. D'où la règle
    d'aujourd'hui : toutes ses pages s'en vont.
  - La seconde, sur cette règle : « Confirmer » attendait que la connexion ait glissé dehors,
    et s'ouvrait en double. Corrigé, comme le « Se connecter » d'une réservation refusée.
- `flutter test` : 5 604 verts (#955 comprise), 115 sautés (les photos, Linux seulement) ; `flutter analyze` : 0.
- **Non vérifié** : sur un vrai téléphone. Rien n'arrive chez les gens avant la prochaine
  version de l'app cliente.
