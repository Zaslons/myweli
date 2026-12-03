# App Pro — un compte qui sort emporte son salon : la déconnexion, la suppression, l'accès retiré, la session refusée — spec

| | |
|---|---|
| **Statut** | **Construit le 2026-10-25** sur `feat/pro-signout-reset` (empilée sur #701). Validé le même jour — Q1 = **(a)** les gardes dans cette PR ; Q2 = **(a)** la connexion, avec « Votre session a expiré. Reconnectez-vous. » (§8). Ce qui a été vu : §11. **Complété le 2026-12-02** par la session elle-même (§12, #952), puis par les écrans (§13), sur `fix/pro-screens-late-answers` |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-02 (§12, §13) |
| **PRD ref / phase** | FR-AUTH-003 (session, déconnexion) · FR-AUTH-005 (suppression) · accès d'équipe R3/R4 (rôles) · V1 |
| **Module** | app Pro — `ProAuthProvider`, les magasins montés dans `main_pro.dart` |
| **Origine** | [consumer-account-scope.md](consumer-account-scope.md) §8, Q2 = (a) : « le jumeau Pro dans une PR à lui » · BACKLOG **B9.14** |
| **Base** | `feat/consumer-signout-reset` (#701, rebasée sur `main`) : elle apporte `AccountScope` / `AccountScoped`, le numéro de compte, l'annonce de `RefreshingHttpClient` et `NotificationsProvider` déjà remis à zéro par compte. |
| **Skills checked** | myweli-dev-guardrails ✓ · aucun changement serveur, ni web |

## 1. Le constat — relu sur le vrai chemin de code, et prouvé

**Prouvé par un essai jetable** (le vrai `ProAuthProvider`, le vrai
`DashboardScreen`, les doublures) : la propriétaire de « Salon Excellence »
se connecte, l'Accueil montre ses deux cartes « Revenus prévus » ; elle se
déconnecte ; **la réceptionniste du même salon** se connecte sur le même
téléphone : l'Accueil montre **les deux cartes « Revenus prévus » de la
propriétaire, à chaque image, sans jamais relire** (`loading=false`). La
réception n'a pas `finances.view` ; le serveur ne lui envoie pas ces
chiffres — c'est l'app qui les garde :

- `ProDashboardProvider.loadDashboardStats` (`pro_dashboard_provider.dart:67-73`)
  rend ce qu'il tient quand l'id du salon est le même — et c'est le même
  salon.
- L'écran montre la carte sur la seule donnée (`dashboard_screen.dart:334`,
  `if (stats.hasRevenue)`), pas sur le rôle.
- Personne ne vide rien : `ProAuthProvider.logout()`
  (`pro_auth_provider.dart:1081-1110`) remet à zéro ses propres champs et
  **n'appelle pas `ProSalonScope.resetAll()`** ; aucune connexion non plus
  (`_login` :831, `_bridgedLogin` :877, `acceptPendingInvitation` :919, la
  reprise :775).

Toutes les sorties passent par `logout()` : le bouton
(`pro_profile_screen.dart:356`), la suppression (:429, après
`deleteProviderAccount`), l'accès retiré (`_signOutRevoked` :446), la
porte expirée (`endExpiredRejoin` :622). Un seul endroit à corriger pour les
sorties, quatre pour les entrées.

**Ce que garde le compte précédent** (lu, magasin par magasin) :

| Magasin | Portée | Après la sortie |
|---|---|---|
| Les 16 magasins par salon de `main_pro.dart` (accueil, rendez-vous, journée, clients, services, employés, disponibilité, revenus, avis, profil du salon, acompte, configuration, photos, avant/après, abonnement, équipe) | le salon | tout ce qu'ils tenaient ; quatre rendent leur cache sans relire pour le même salon (accueil, disponibilité, avis, services) |
| Le fil des notifications (la cloche) | le compte | ses notifications — l'essai : 4 restées après la sortie |
| `ProKycProvider` (la vérification) | le compte | **les pièces d'identité** envoyées, le statut, le motif d'un refus |
| `ProviderProvider` (« Aperçu de ma page ») | — | la page du salon précédent ; **jamais montrée** : l'aperçu attend sa propre lecture derrière un squelette (`salon_preview_screen.dart:60-90`) |

**Les réponses en route.** Treize des seize magasins par salon écrivent ce
qui répond, même après une remise à zéro : seuls l'accueil, les clients et
la journée ont une garde. `loadEarnings` (`pro_earnings_provider.dart:25-57`)
en est l'exemple : lancé pour A, répondu après la sortie, il remet les
revenus de A dans le magasin — que l'écran de B garde affichés pendant sa
propre lecture (F1 garde les données pendant un rechargement). **Le même trou
existe aujourd'hui au changement de salon** (« Mes salons ») : une réponse du
salon 1 tombe sous le nom du salon 2.

**La session refusée ne sort de rien** : #701 fait annoncer par
`RefreshingHttpClient` la session qu'il efface ; celle du Pro
(`myweli_provider_session`) n'est écoutée par personne. L'app Pro reste
« connectée », chaque écran en erreur, jusqu'au redémarrage — seule la porte
de réadhésion a sa sortie (`endExpiredRejoin`).

## 2. Ce qui change

### 2.1 Un changement de compte remet tout à zéro

`ProAuthProvider` fait passer chaque changement de `_provider` par un seul
endroit (`_setProvider`, le jumeau de `AuthProvider._setUser`). Quand l'id
du compte change — la reprise, chaque connexion, chaque sortie — dans le même
bloc synchrone, avant la notification :

- `ProSalonScope.resetAll()` — un autre compte, c'est un autre salon ou un
  autre rôle ;
- `AccountScope.resetAll()` — ce qui est du compte : la cloche (déjà
  `AccountScoped` depuis #701) et `ProKycProvider` (le devient), inscrits
  dans `main_pro.dart` par `AccountScope.track`.

`ProviderProvider` et `LocalityProvider` ne sont pas inscrits : publics, et
l'aperçu ne montre que ce qu'il vient de lire. `main_pro.dart` gagne
`proAppProviders(auth)`, comme `consumerAppProviders`, pour que les essais
montent le vrai câblage.

La porte de réadhésion garde son ordre (remise à zéro PUIS les cartes,
`_enterRejoin`) : la remise à zéro de la connexion a lieu avant la
vérification d'adhésion qui ouvre la porte.

### 2.2 Les réponses en route n'appartiennent plus à personne (Q1)

**Proposé (Q1 a)** : chacun des treize magasins sans garde tient un numéro
de salon, avancé par `resetForSalonSwitch` ; chaque lecture et écriture le
relève avant d'attendre et **n'écrit rien** s'il a bougé — l'idiome de #701.
Les trois magasins déjà gardés sont relus pour vérifier que leur garde
avance bien à la remise à zéro. (`ProAuthProvider`, qui n'est pas un magasin,
n'avait pas reçu la garde : §12.) Cela ferme aussi le trou du changement de
salon, qui n'est pas né de cette PR mais vit au même endroit.
`ProKycProvider` reçoit la même garde, au niveau du compte.

### 2.3 La session refusée devient une sortie (Q2)

- `AuthServiceInterface` gagne `Stream<void> get providerSessionEnded` : la
  session **Pro** a pris fin sans déconnexion. `ApiAuthService` relaie
  l'annonce de `_providerSessionStore` et oublie son `_currentProvider` ;
  `MockAuthService.expireProviderSession()` la simule.
- `ProAuthProvider` l'écoute : connecté, il sort (`logout()` — la
  désinscription du téléphone échoue sans session, elle est déjà « au mieux »)
  et va à `/pro/login`. Entendue pendant une sortie, c'est la même sortie ;
  pendant une sortie qui échoue, le compte sort quand même — comme #701.
- **Ce que la personne voit — proposé (Q2 a)** : l'écran de connexion, avec
  **« Votre session a expiré. Reconnectez-vous. »** (la phrase de l'app
  cliente, `kSessionEndedMessage`) à la place où s'affiche « accès retiré » —
  un `InlineFeedback` d'information, consommé une fois
  (`consumeSessionEndedNotice`). Tout écran Pro demande une session : il n'y
  a pas d'« écran public » où rester.
- `endExpiredRejoin` garde sa propre sortie (elle vérifie que la session
  stockée a vraiment disparu) ; l'annonce y arrive d'ordinaire avant elle,
  et la trouve alors déjà sortie.

## 3. Les états et cas limites

- **Propriétaire → réception du même salon** : l'Accueil relit, sans les
  cartes d'argent ; rien de la propriétaire à aucune image (l'essai du §6).
- **Un salon → un autre compte d'un autre salon** : les seize magasins vides,
  chaque écran relit pour son salon.
- **Le même compte se reconnecte** : tout est relu.
- **Une lecture partie sous A répond après** : rien (Q1 a).
- **L'accès retiré** (`_signOutRevoked`) : inchangé — sa bannière « accès
  retiré », plus la remise à zéro.
- **La suppression refusée** (rendez-vous à venir, compte de démonstration) :
  rien ne sort, rien n'est vidé.
- **La session refusée pendant la porte de réadhésion** : la sortie, la
  phrase ; plus de cartes.
- **Une notification touchée pendant la sortie** : inchangé, hors périmètre
  (comme #701 §9).

## 4. Le contrat

Aucun changement serveur ni d'`openapi.yaml`.

## 5. La sécurité

- Ferme **une fuite de capacité dans l'app** : les revenus d'une
  propriétaire affichés à une réceptionniste qui n'a pas `finances.view` —
  le serveur ne les lui envoie pas, l'app les gardait. Et les pièces
  d'identité de la vérification d'un compte au compte suivant.
- Le serveur reste l'autorité ; rien ne bouge au modèle de menace du serveur.

## 6. Les tests (rouges d'abord)

- **Le widget** (`test/widget/pro_account_switch_test.dart`), sur le vrai
  câblage `proAppProviders` : la propriétaire voit « Revenus prévus » ; elle
  se déconnecte par le bouton du Profil ; la réceptionniste du même salon se
  connecte, sa lecture **tenue** : à chaque image, aucune carte « Revenus
  prévus », rien de la cloche de la propriétaire ; puis la lecture répond.
  Et un autre salon : rien du premier sur l'Accueil ni dans « Clients ».
- **`ProAuthProvider`** : la remise à zéro (les deux portées) à chaque
  entrée et chaque sortie, pas pour le même compte, avant la notification ;
  la session refusée (sortie, `/pro/login`, la phrase une fois ; pendant une
  sortie ; ignorée sans compte) ; l'ordre de la porte de réadhésion tenu.
- **Les magasins** (Q1 a) : pour chacun des quatorze, une lecture et une
  écriture parties avant la remise à zéro n'écrivent rien après ; la remise
  à zéro de `ProKycProvider`.
- **Les services** : `ApiAuthService.providerSessionEnded` relaie la session
  Pro, pas celle du client, et oublie `_currentProvider` ; la doublure.
- **Les mutations**, sur le travail commis : chaque déclencheur, chaque
  `track`, chaque garde, l'annonce, le filtre, la phrase.

## 7. Les mots

- **« Votre session a expiré. Reconnectez-vous. »** — la même phrase que
  l'app cliente (#701 §7), une seule constante.

## 8. Questions au propriétaire

- **Q1 — les réponses en route dans les treize magasins par salon.**
  - **(a) Dans cette PR (recommandé).** Sans elles, la remise à zéro est la
    moitié d'une correction : une lecture lancée sous la propriétaire
    remplit le magasin juste après. Environ cinquante méthodes, une garde
    chacune, et le changement de salon est fermé du même coup.
  - (b) La remise à zéro maintenant, les gardes dans une PR à part.
- **Q2 — la session Pro refusée.**
  - **(a) La connexion, avec « Votre session a expiré. Reconnectez-vous. »
    (recommandé).**
  - (b) La connexion sans un mot, comme la porte de réadhésion expirée
    aujourd'hui.

## 9. Hors périmètre — noté

- Le tampon des notifications touchées (comme #701 §9).
- Le renvoi d'une requête sous une autre session (#701 §9) : vrai aussi pour
  la session Pro.

## 10. Definition of done

- [x] `flutter analyze` = 0 · format propre · la suite verte.
- [x] Chaque garde vue rouge par mutation sur le travail commis (§6).
- [x] Ce spec « construit » (§11), le BACKLOG (B9.14), une entrée dans
  `docs/roadmap/entries/`, l'index `docs/design/README.md`.
- [x] Branche de fonctionnalité, PR ouverte pour revue ; aucune attribution
  à Claude.

## 11. Construite (2026-10-25) — ce qui a été vu

Sur `feat/pro-signout-reset`, empilée sur #701 (`feat/consumer-signout-reset`,
rebasée sur `main`). Le mécanisme est celui du §2 ; voici ce que la
construction a trouvé en plus, chaque point lu sur le vrai chemin de code.

1. **Le constat du §1 était juste mais incomplet sur les gardes.** Seul
   l'accueil était entièrement gardé. Les clients ne l'étaient que pour les
   relectures de la fiche (`_cardRequest`) : la liste, « Voir plus »,
   l'ajout, la fiche elle-même et ses écritures ne l'étaient pas. La journée
   ne l'était que pour ses lectures : ses gestes (`_act`) ne l'étaient pas.
   Les gardes vont donc dans **quinze** magasins, plus la vérification.
2. **La journée a son propre numéro.** Son `_request` avance à chaque
   lecture : s'en servir pour les gestes aurait jeté le succès d'un
   « Accepter » dès qu'une relecture partait dans le même salon. Un essai le
   tient : l'acceptation reste annoncée aux autres magasins malgré une
   relecture lancée pendant qu'elle était en route.
3. **Deux écritures destructrices arrêtées.** `addPhoto` et `addPair`
   construisent la liste qu'ils enregistrent APRÈS l'envoi du fichier, depuis
   `_photos` / `_pairs`. Un changement de compte pendant l'envoi : la liste
   aurait été celle du compte suivant — vide — plus une photo, et elle
   aurait **remplacé sur le serveur toute la galerie (ou les avant/après) du
   salon précédent**. La garde après l'envoi l'empêche ; deux essais
   vérifient que rien n'est enregistré.
4. **La pièce d'identité de A n'entre plus dans le dossier de B.**
   `addDocument` répondu après la connexion de B l'ajoutait au jeu de B, qui
   l'aurait envoyé avec son « Envoyer ».
5. **La remise à zéro des clients oubliait la fiche ouverte** (`_card`,
   `_visits`, leurs ids, l'état de chargement) : elle l'oublie.
6. **`ProSalonScope.resetAll` consigne et passe un magasin qui lève**, comme
   `bookingCreated` et `bookingChanged` à côté de lui. Trouvé par un essai :
   un magasin d'un essai précédent, déjà éliminé, levait dans la remise à
   zéro d'une connexion — et la connexion échouait. Dans l'app les magasins
   vivent autant qu'elle ; mais une connexion ne doit pas dépendre de ce
   qu'un magasin fait de sa remise à zéro.
7. **La progression d'un envoi se tait** après la remise à zéro (photo
   d'employé, galerie, avant/après).
8. **Une sortie qui échoue pendant un refus sort quand même** — le jumeau du
   défaut trouvé par la relecture de #701 : le refus entendu pendant une
   « Déconnexion » est gardé, et réglé à sa fin.

**Les essais** — `pro_account_switch_test.dart` (le widget, sur
`proAppProviders` : la propriétaire voit ses deux « Revenus prévus » et le
badge de sa cloche ; elle sort ; la réceptionniste du même salon entre,
l'accueil et la cloche TENUS : à chaque image, ni carte d'argent ni badge ;
puis ses propres chiffres, sans argent ; la session refusée : la connexion,
la phrase, plus rien du salon ; « Déconnexion » ne parle pas de session ;
le câblage lu sur la vraie liste). **Rouge d'abord pour la bonne raison** :
« frame 1: the receptionist is shown the owner's revenue », le constat de la
sonde. `pro_account_scope_test.dart` (chaque entrée — reprise, e-mail,
~~inscription~~ (partie avec B0.11, voir la note du 2026-10-28), invitation acceptée depuis la connexion — et chaque sortie
remet les deux portées à zéro ; un changement de salon seulement la sienne ;
le même compte rien ; avant la notification ; un magasin qui lève n'arrête
ni les autres ni la sortie ; la session refusée, pendant une sortie, pendant
une sortie qui échoue). `pro_late_answers_test.dart` (**chaque** lecture et
écriture gardée, chaque point d'attente des méthodes qui en ont plusieurs,
**deux fois** : une réponse, puis une exception — les `catch` écrivent une
erreur aussi ; chaque ligne des remises à zéro de la vérification et des
clients, dans un état où son champ n'est pas déjà au repos).
`session_ended_test.dart` (la session Pro annoncée par
`ApiAuthService.providerSessionEnded`, pas celle du client, et l'inverse ;
la doublure).

**Ce que la passe de mutations a trouvé dans mes essais** : le premier
critère comptait les notifications. Une garde retirée APRÈS l'attente
laissait la réponse de A s'écrire — données, erreur — pendant que le
`finally` gardé, lui, se taisait : rien n'était dit, tout était écrit, et la
prochaine reconstruction l'aurait montré. L'essai compare maintenant
l'**empreinte** de chaque magasin (tout ce qu'il montre) juste après la
remise à zéro et après la réponse ; la mutation qui avait survécu est rouge.

**Ce qu'aucune mutation ne peut voir, dit plutôt que caché** :
`_cardProviderId` remis à null (la fiche est nulle, `bookingCreated` sort
avant de le lire) et `_cardErrorCode` remis à null (`cardNotFound` demande
aussi `cardError`, que la remise à zéro vide) — de l'hygiène, gardée, non
épinglée. Et une garde a été **retirée** : celle du `catch` extérieur de
`updatePhone`, qui ne fait que répondre — elle n'écrivait rien à protéger. `ProviderProvider` n'est pas inscrit : l'aperçu attend sa
propre lecture derrière un squelette.

**Vérifié** :
- La suite de l'app : **3 024 essais verts**, 58 sautés (les photos, Linux seulement) ; `flutter analyze` à 0, le format propre.
- **Les mutations, sur le travail commis** : chaque garde générée depuis les
  sources (chaque `if (scope != _scope) return`, chaque `finally` gardé,
  chaque avance du numéro), chaque ligne des remises à zéro de la
  vérification et des clients, chaque entrée et sortie de
  `ProAuthProvider`, la remise à zéro après la notification, le même compte,
  le report pendant une sortie et son règlement, la phrase, le retour à la
  connexion, `resetAll` qui lève, chaque `track` de `main_pro.dart`, le
  filtre et l'oubli d'`ApiAuthService`, la doublure. **205 au premier
  passage, 199 rouges.** Les six survivantes, chacune lue : quatre essais
  trop faibles (la progression de la seconde photo d'une paire ; « Voir
  plus » et les visites de la fiche répondus par ce que la remise à zéro
  laisse déjà ; un changement de numéro qui redemandait les visites du
  client de A), renforcés ; la garde inutile du `catch` d'`updatePhone`,
  retirée ; `_cardErrorCode`, inobservable (ci-dessus). Repassées : **203
  rouges sur 204**, la survivante étant celle-là.
- Les photos : aucune ne bouge — `goldens.yml` lancé sur la branche (run
  40240846353) a redessiné les 58 sur Linux et `git status` n'a rien listé.
  (Une PR empilée n'a pas la CI de `main` ; elle tournera au reciblage.)

**Non vérifié** : sur un téléphone, une vraie session Pro refusée par la
production.

> **2026-10-28 — rebasée sur `main`** (après B9.9 #706/#707, B0.11 #711 et
> le lot 0), derrière #701.
> - **Les 24 conflits des magasins du salon** avaient tous la même forme :
>   `main` avait passé la signature en `SalonId`, cette PR ajoutait dessous
>   `final scope = _scope;`. Les deux sont gardés, par un script qui
>   vérifiait cette forme exacte avant chaque résolution.
> - **`pro_auth_provider.dart`** :
>   - `_login` est supprimé, comme sur `main` : son seul appelant,
>     l'inscription, a quitté l'app avec B0.11 ;
>   - `_clearSession()` ne remet plus `_canAddSalon` à zéro (le champ est
>     parti avec « Ajouter un salon ») et vide tout ce que vidait `main` ;
>   - `_setProvider` reste le seul endroit qui change le compte.
> - **Les tests :**
>   - les 63 identifiants de salon des nouveaux tests sont des `SalonId` ;
>   - « une inscription remet les deux à zéro » est supprimé : ce chemin
>     d'entrée n'existe plus ;
>   - analyse à 0, et les 257 tests des fichiers touchés par #701 et #704
>     passent.

## 12. La session elle-même (2026-12-02) — la réponse demandée par une personne n'arrive pas chez la suivante

**Origine** : la relecture indépendante de #950
([backend-session-end.md](backend-session-end.md) §16.5). #950 a rendu
inoffensives les réponses en retard sur les **jetons** et la session
**stockée** ; celles que `ProAuthProvider` garde **en mémoire** restaient.

### 12.1 Le constat — prouvé avant toute correction

`refreshMembership()` partage la lecture en route (`_membershipRefresh`), et la
déconnexion ne la lâchait pas. Awa se déconnecte, sa lecture `GET /me/provider`
encore en route ; Binta se connecte sur le même téléphone :

- **sa connexion rejoint la lecture d'Awa**, et prend son salon, son rôle et
  son horloge, puis les garde dans SA session stockée. Prouvé avec les services
  de production (`ApiAuthService`, `ApiProService`,
  `pro_auth_next_session_test.dart`) : `salon-a` à l'écran et dans la session ;
- **un refus en retard déconnecte Binta**. La vérification d'un 403 lancée par
  Awa, répondue « plus membre », sortait le compte connecté à ce moment-là ;
- « Mes salons » : la liste d'Awa s'affichait, et celle de Binta n'était pas
  demandée (`_loadingSalons` restait levé) ;
- le « Rejoindre » d'Awa encore en route **suspendait** les vérifications
  d'adhésion de Binta : son accès retiré n'était pas décidé ;
- un changement de salon répondu en retard mettait Binta dans le salon d'Awa.

Le serveur refuse ce qui n'est pas à Binta : le mal est un mauvais salon à
l'écran et dans la session gardée, et une déconnexion. **Quand cela peut
arriver** (lu dans le code, pas observé chez quelqu'un) : quand l'app reste
utilisable pendant une lecture (démarrage avec le salon gardé, 403, changement
de salon, profil enregistré), sur un réseau assez lent pour que la réponse
arrive après la connexion suivante. L'écran « Impossible de charger votre
salon », lui, retient « Déconnexion » tant que sa lecture est en route.

### 12.2 Ce qui change

- **Un numéro de compte** dans `ProAuthProvider` (`_account`), avancé par
  `_setProvider` à chaque changement de compte : l'idiome du §2.2. Tout ce qui
  attend — le serveur ou le stockage du téléphone — le relève avant et le
  compare après. S'il a bougé : aucun champ, aucune copie gardée, aucune
  déconnexion, aucune navigation, aucune question posée sous le nom du suivant.
- **Ce que le compte précédent a encore en route est lâché** dans le même bloc :
  la lecture partagée, la vérification d'un 403, la décision « plus membre », le
  chargement de « Mes salons », le « Rejoindre ». Les lectures du suivant partent
  tout de suite, et la fin en retard d'une lecture d'Awa ne libère pas la place
  de celle de Binta.
- **Ce que la session tenait du compte précédent est oublié là aussi**, et plus
  à la déconnexion : une déconnexion peut échouer (le stockage du téléphone
  refuse) et laisser la page de connexion à l'écran. Le suivant entrait alors
  avec le salon choisi par Awa, ou sur sa page « Invitations ».
- **Les trois entrées** (la connexion, l'invitation acceptée depuis la
  connexion, l'inscription Android) passent par `_enter`, et répondent
  « entrée » seulement si le compte qui est entré est encore là.
- **Ce que l'écran entend** : un changement de salon dont le compte est parti
  répond « refusé », jamais « changé » ; « Mes salons » n'écrit plus dans une
  feuille fermée ; une **notification touchée** dont le changement de salon
  répond après le départ n'ouvre plus rien, ni le rendez-vous, ni « Accueil »
  (`PushMessageHandler.account`).

| Attente | Après la réponse, si le compte a changé |
|---|---|
| `_refreshMembership`, `checkMembershipAlive` (la lecture, la sélection abandonnée, la relecture, « Mes salons ») | rien |
| `_decideOnRevoked`, `_membershipCameBack`, `_enterRejoin` (les invitations, la revérification, les quatre écritures de la porte) | ni porte, ni déconnexion, ni navigation |
| `acceptRejoin`, `completeRejoin`, `leaveEmptiedRejoin`, `endExpiredRejoin`, `acceptInvitation` | la porte du suivant reste la sienne |
| `loadMySalons`, `rereadMySalons`, `rereadMembership` | rien, et rien de redemandé |
| `switchSalonOutcome` (la lecture, la sélection, les trois copies) | « refusé » |
| `_loadCurrentProvider` (le compte, les quatre copies, la lecture) | rien |
| `_cacheShape` | les copies suivantes ne s'écrivent pas |

### 12.3 Ce qui ne change pas

Dans un même compte, rien : `completeRejoin` attend la lecture partie avant
l'acceptation puis redemande, `rereadMembership` et `rereadMySalons` relisent
après celle qui est en route, `salonLoading` dit toujours l'attente du compte
connecté, et les règles de [pro-rejoin-gate.md](pro-rejoin-gate.md) tiennent
(ses essais passent sans une retouche). Aucun changement serveur, aucun texte.

### 12.4 Les essais

- `pro_auth_late_answers_test.dart` — **chaque point d'attente**, retenu
  pendant qu'Awa se déconnecte, et quatre suites : personne ; Binta connectée,
  dans un autre de ses salons ; Binta en train de se connecter ; Binta retenue
  sur « Invitations » elle aussi. L'essai compare **tout** ce que la session
  montre, garde, demande et remet à zéro, avant et après la réponse. Puis les
  lectures de Binta elle-même : parties tout de suite, et une seule à la fois.
- `pro_auth_next_session_test.dart` — le scénario du §12.1 sur les services de
  production.
- `pro_auth_load_test.dart`, `salon_picker_sheet_test.dart` — les deux points
  voisins.
- **Vus rouges contre le code de `main`** (`c86ee454`) : 272. Les autres cas
  décrivent ce que `main` faisait déjà bien, presque tous « personne ne se
  connecte après elle ».
- **Les mutations, sur le travail commis** : chaque garde, chaque condition,
  chaque place lâchée, le relais des notifications — **66 rouges sur 70**.
  Les quatre autres, dites plutôt que cachées, ne se voient nulle part : effacer
  `_market`, `_keptFacts` et la validation à côté de ce qui les cache déjà (ils
  ne répondent que pour le salon où la session agit), et la garde entre la
  lecture de `_keptFacts` et la suivante. De l'hygiène, gardée.
- **Une relecture indépendante**, chargée de la réfuter : aucun trou atteignable
  dans le fournisseur par une sortie et une entrée normales. Elle a trouvé une
  régression de cette PR (les copies du téléphone relues toutes ensemble : un
  stockage qui échoue à la dernière perdait aussi le rôle et l'horloge),
  corrigée, son essai vu rouge ; la déconnexion qui échoue et la notification
  touchée (§12.2), corrigées ; et des essais qui ne pouvaient pas échouer,
  refaits.

### 12.5 Restes — fermés au §13

Les trois défauts que cette relecture avait laissés, dans des écrans —
« Supprimer mon compte », la carte d'invitation de l'accueil, « Mes salons »
fermé à la main — sont corrigés au §13, avec les autres écrans qui avaient la
même forme.

## 13. Les écrans (2026-12-02) — une réponse se dit à qui l'a demandée, une page ne ferme qu'elle-même

**Origine** : les restes du §12.5, puis la lecture de tous les écrans Pro pour
la même forme : une attente sur le serveur, puis une déconnexion, une navigation
ou un message du `ScaffoldMessenger` de l'app — qui, eux, survivent à la page.
**Chaque défaut ci-dessous a été reproduit par un essai rouge avant d'être
corrigé.** Aucun changement serveur, aucun texte nouveau.

### 13.1 « Supprimer mon compte »

Awa confirme, le serveur tarde, aucun signe d'attente ; elle touche
« Déconnexion », Binta se connecte. La réponse d'Awa arrive :

- **acceptée, elle déconnectait Binta** (`logout()` sans regarder qui est là) ;
- **et elle effaçait la session gardée de Binta** — un second étage, que la
  relecture du §12 n'avait pas vu : `ApiProService.deleteProviderAccount`
  oubliait la session *stockée à ce moment-là*. Corriger l'écran seul aurait
  laissé Binta « connectée » jusqu'à sa première requête ;
- **refusée, elle disait à Binta** de « terminer ou annuler ses rendez-vous ».

Ce qui change :

- `ProAuthProvider.deleteAccount()` relève le numéro de compte (§12.2) et rend
  `null` quand quelqu'un d'autre est entré : ni sortie, ni navigation, ni
  message. **Refusée après « Déconnexion », et personne d'autre entré, elle se
  dit** sur la page de connexion : se taire lui aurait fait croire son compte
  supprimé ;
- `RefreshingHttpClient.forget(since:)` n'oublie que la session sous laquelle
  la suppression a été demandée ;
- **le bouton dit qu'il travaille** et ne se touche pas deux fois
  (`isDeletingAccount`, le jumeau de `isSigningOut`) — dans la session et pas
  dans l'écran : « Profil » fermé puis rouvert le dit encore. **« Déconnexion »
  reste ouverte** : une requête lente ne retient personne. Le bouton de la
  personne suivante est libre tout de suite, et la fin en retard de la requête
  d'Awa ne libère pas le sien.

### 13.2 Ce qu'une réponse dit, et à qui

**La règle** : le résultat se dit à la personne qui a demandé, et à personne
d'autre. `mounted` n'est donc pas la garde : la carte partie de la liste, la page
quittée, la personne est toujours là. `ProAuthProvider.account` se relève avant
l'attente, et `someoneElseSince` répond après : vrai dès que quelqu'un est entré
depuis — même reparti, et même si c'est elle (une nouvelle connexion est une
nouvelle session, §12.2). **Déconnectée sans personne après elle, elle est
celle qui regarde la connexion** : un refus se dit encore, comme avant (un accès
qu'elle croit révoqué, un compte qu'elle croit supprimé).

| Écran | Ce que la personne suivante lisait |
|---|---|
| Une invitation sur « Accueil » / « Journée » — « Rejoindre », « Refuser » | « Invitation impossible à accepter. », **alors que la personne avait rejoint** |
| « Équipe » — le rôle, l'accès, l'invitation renvoyée | « Accès révoqué. », « Action impossible. » |
| « Photos », « Avant / Après » — ajouter, supprimer, la couverture, « Annuler » | « Échec de l'envoi », « Photo supprimée » avec son « Annuler » |
| « Vérification » — un document | « Échec de l'envoi du document » |
| « Avis » — « Signaler » | « Merci. Notre équipe va examiner cet avis. » |

Trouvés au même endroit, pour une seule personne :

- **« Rejoindre » pendant un changement de salon disait « impossible »** : le
  magasin rendait « rien » une fois remis à zéro, et « Mes salons » n'était pas
  relu. Il rend maintenant ce que le serveur a répondu ;
- **« Invitations » (Profil) se taisait** si on la quittait avant la réponse,
  quand la carte de l'accueil le disait. Elle le dit aussi ;
- sur la porte de réadhésion, la session refusée par le serveur pendant la
  dernière vérification, puis quelqu'un d'autre connecté : le motif se disait à
  cette personne.

### 13.3 Une page ne ferme qu'elle-même

`Navigator.pop` ferme **ce qui est au-dessus**, pas la page qui l'appelle. Une
feuille fermée à la main, une page quittée par « Retour », restent dans l'arbre
le temps de glisser dehors : `mounted` y est vrai, et la fermeture attendue
après la réponse fermait **la page du dessous** — la dernière comprise, où
go_router échoue. **Une seule personne suffit.**

- **« Mes salons »** et les trois actions d'**« Équipe »** fermaient sans rien
  regarder : à tout moment après la fermeture à la main ;
- **neuf pages et feuilles** (quinze fermetures) ne regardaient que `mounted` :
  le temps de la transition (≈ 300 ms) — une réservation (accepter, rejeter,
  terminé, absent), une réservation créée, le profil du salon, un service, un
  employé, les heures d'un jour, un client ajouté, des tags, une invitation.

`popOwnRoute(context)` (`core/utils/pop_own_route.dart`) ferme la page ou la
feuille de `context` **si elle est encore au-dessus**, et rien sinon : une
notification ouverte par-dessus pendant l'attente n'est plus fermée non plus. La
feuille « Numéro » d'un client regardait si elle était encore là, pas si elle
était au-dessus : elle fermait la page du dessus. Elle reste maintenant dessous,
avec le motif d'un refus.

**« Mes salons » fermé à la main n'annule pas le changement**, et il finit où il
a toujours fini : sur `/pro/dashboard` (« Accueil ») du nouveau salon, ou
`/pro/staff` pour un collaborateur. La feuille y va elle-même, ouverte ou fermée ; « Accueil » et
« Profil » n'ont plus rien à faire après elle. *Laisser la page en place a été
construit d'abord, et la relecture l'a réfuté* : une page ouverte entre-temps
lisait le salon quitté — ses magasins sont vidés, elle ne charge qu'en s'ouvrant,
et « Photos » restait sur son squelette ; et ce qu'on y aurait saisi se serait
enregistré dans l'autre salon. Le choix se fait dans la feuille et plus dans la
ligne touchée : une longue liste ne garde pas les lignes hors de l'écran, et la
feuille serait restée ouverte. Le même salon touché deux fois n'est demandé
qu'une : la seconde réponse emportait la page ouverte depuis la première.

**Les feuilles d'« Équipe »** lisaient le contexte de la page dans leur
constructeur : reconstruites en partant avec elle, elles échouaient. Lu avant.

### 13.4 « Photos » et « Avant / Après » — la liste qu'on a lue

**Enregistrer une photo envoie toute la liste.** Or la question « Supprimer cette
photo ? », le choix d'une image et « Annuler » (10 s à l'écran) attendent une
personne, pas le serveur : le salon peut changer pendant ce temps. Une seule
personne suffit. La liste en main est alors vide, ou celle de l'autre salon, et
l'app l'envoyait au premier :

| Le geste | Ce que l'app envoyait au premier salon | Le serveur d'aujourd'hui |
|---|---|---|
| une image choisie | cette seule image | **accepte** : la galerie est remplacée |
| « Supprimer la photo » | la liste de l'autre salon moins une — vide s'il n'en a qu'une | une liste vide, il **accepte** ; les photos d'un autre salon, il les refuse |
| « Annuler » | la seule photo supprimée | refuse : une photo supprimée n'est plus la sienne ([upload-resave-stale-pending.md](upload-resave-stale-pending.md) §11.1) |

La colonne du serveur est lue dans son code (`updateGallery`, `promoteNewUrls`),
pas essayée en production. Si c'est déjà arrivé à un salon : pas cherché.

`ProGalleryProvider` et `ProBeforeAfterProvider` savent maintenant **pour quel
salon** leur liste a été lue (`_loadedFor`), et **chaque enregistrement** — huit —
est refusé pour un autre. La personne lit « Suppression impossible. »,
« Restauration impossible. » ou « Échec de l'envoi » ; la personne suivante, qui
touche l'« Annuler » d'une autre, rien.

**La photo à supprimer se lit avant la question, et se retrouve après** : le geste
tenait un numéro de ligne. Une suppression précédente qui répondait pendant la
question décalait la liste, et **c'est la photo d'après qui partait** ; la liste
vidée, l'écran échouait sans un mot.

### 13.5 Ce qui a été lu

Tous les écrans de `screens/provider/` (sauf `features/`, V2, cachés) et les
widgets que l'app Pro monte. Ce qui n'est pas dans les tableaux ci-dessus :

| Lu | Pourquoi rien à changer |
|---|---|
| « Déconnexion » (Profil, « Impossible de charger votre salon », la porte) | l'attente EST la sortie, partagée (`logout()`) ; personne n'entre entre sa fin et `/pro/login` |
| La connexion, l'inscription Android, le démarrage | `mounted`, et la session répond « entrée » seulement si le compte est encore là (§12.2) |
| « Configuration », la mise en ligne (`_goLive`) | `mounted`, et le salon comparé après la réponse |
| « Journée », rendez-vous, « Disponibilité » (la liste), « Acompte », « Mes données », « Notifications » | un message porté par `context` après `mounted` : la page partie, rien. La feuille de « Journée » se ferme avant la requête |
| Le fil des notifications, « Tout marquer comme lu » | `mounted`, et seulement si la page est au-dessus |
| Revenus, « Aperçu », abonnement, calendrier, « Avis » (la lecture) | des lectures : elles n'écrivent que leur propre page |
| `openExternalUrl`, `callPhone`, l'itinéraire | le téléphone répond, pas le serveur |
| Une notification touchée | fermée au §12.2 |

`mounted` garde bien contre la personne suivante : sortir remplace toutes les
pages, et personne ne se connecte pendant une transition de 300 ms. Il ne garde
pas contre la page du dessous (§13.3).

### 13.6 Les essais

- `pro_screens_late_answers_test.dart` — 155 essais, avec les vrais magasins de
  l'app, deux vrais comptes des doublures et une réponse retenue. **Quinze
  gestes**, chacun accepté et refusé, dans trois suites : la personne suivante est
  entrée ; la personne est ailleurs dans l'app ; elle est sortie et personne n'est
  entré. Puis le bouton qui travaille, la feuille fermée à la main, la page
  quittée, « Mes salons », « Annuler ».
- `pro_rejoin_gate_test.dart` (la porte), `session_sign_out_test.dart` (la session
  gardée), `pro_late_answers_test.dart` (les huit enregistrements ; ses essais
  existants lisent maintenant la liste avant d'enregistrer, et vérifient que
  l'envoi a bien été tenté).
- **Vus rouges contre le code de `main`** (`180eac6f`), chacun lancé seul : 103. Les
  autres décrivent ce que `main` faisait déjà bien — la même personne entend, la
  page se ferme.
- **Les mutations, sur le travail commis** : chaque garde, chaque condition, chaque
  fermeture ramenée à `Navigator.pop` — **95 rouges sur 95**. Le premier passage en
  laissait vertes : chacune a donné un essai (« Renvoyer l'invitation », une
  déconnexion qui échoue, une seconde déconnexion, « Annuler » touché sur la liste
  même) ou du code en moins.
- **Une relecture indépendante, en deux passes**, chargée de réfuter, avec ses
  propres essais. La première : trois régressions de cette PR (un refus tu après
  « Déconnexion », une page restée sur son squelette après « Mes salons », une
  longue liste qui gardait la feuille ouverte), trois trous restants, une phrase
  fausse (la galerie remplacée par « Annuler », que le serveur refuse). La seconde,
  sur les corrections de la première : deux régressions de plus (« Annuler »
  remettait la mauvaise photo, la feuille « Numéro » perdait son refus) et le salon
  touché deux fois. Tout est corrigé, sauf ce que le §13.7 liste.
- `flutter test` : 5 489 verts ; `flutter analyze` : 0.

### 13.7 Restes

- ~~**L'app cliente a la même forme** pour « Supprimer mon compte », reproduite aux
  deux étages (`AuthProvider.deleteAccount` déconnecte la personne suivante,
  `ApiAuthService.deleteAccount` efface sa session gardée) : une autre app, une
  autre PR.~~ **Fait le 2026-12-03** :
  [consumer-account-scope.md](consumer-account-scope.md) §12, avec les autres écrans
  de l'app cliente. Une différence y est écrite, qui n'existe pas ici : là-bas, une
  page survit à son compte (§12.0).
- **« Configuration » ouverte depuis un avis de MyWeli sur un autre salon**, dont
  le changement est refusé ou hors ligne : elle va à « Accueil » même si une autre
  page s'est ouverte par-dessus, et cette page part avec elle. Antérieur ;
  personne n'est déconnecté, rien n'est perdu côté serveur.
- **Des écrans quittés avant la réponse se taisent**, un refus compris : un
  service, un employé, une réservation (créée ou traitée), le profil du salon, les
  heures d'un jour, « Acompte », un client ajouté, une invitation de l'équipe, les
  actions de « Journée », et « Mes salons » fermé à la main puis refusé. La règle du
  §13.2 voudrait qu'un refus s'y dise aussi. Antérieur, et une autre décision (où
  le dire, et avec quels mots).
- **Un collaborateur de deux salons qui change depuis son onglet « Profil »** y
  reste, et « Journée » garde son squelette : `/pro/staff` garde ses onglets, et la
  journée ne charge qu'en s'ouvrant. Antérieur, lu par la relecture.
- **« Mes salons » couverte par une autre page** pendant le changement : la page
  part, la feuille reste ouverte sur « Accueil ». Comme avant.
- **« Annuler » après une suppression de photo est refusé par le serveur de
  production** — connu, avec sa propre décision de sécurité
  ([upload-resave-stale-pending.md](upload-resave-stale-pending.md) §11.1).
- **Non vérifié** : sur un vrai téléphone. Rien n'arrive chez les gens avant la
  prochaine version de MyWeli Pro.
