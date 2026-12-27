# MyWeli Pro — App Store Connect, formulaire par formulaire

| | |
|---|---|
| **Status** | **Prêt à remplir, en attente de** : la facturation GCP (production arrêtée), l'état du salon démo en production, et **la voie compagnon** ([pro-companion-path.md](pro-companion-path.md), construite le 2026-10-05) — sa fusion, et son backend déployé en production **avant** la soumission. Rédigé 2026-09-24 ; **mis à jour 2026-10-05** : fiche App Store Connect vérifiée (Apple ID 6805272779, §0 #3, §3), décision 3.1.1 prise — voie (a), sur les deux apps (§2), Xcode 27 prêt (§0 #2), deux avis App Store Connect à traiter (§0 #6). **Mis à jour le 2026-10-22** (BACKLOG B9.1) : la facturation est rouverte (2026-10-06) et la production rétablie ; le salon démo vit en production (2026-10-11) ; la voie compagnon est fusionnée (#551) et en production ; le **build 587 (0.0.1) est soumis et en revue**, publication manuelle (BACKLOG B0.1). Ce qu'App Store Connect seul peut confirmer — l'issue de la déclaration DSA, ce que dit l'étiquette de confidentialité, l'avancement de la revue — se relit au lot 10. **Mis à jour le 2026-11-03** ([app-review-round-2.md](app-review-round-2.md), BACKLOG B0.16) : Apple a refusé le build 698 (2.3.4 et 3.1.1). Les §4, §5, §8, §11.3, §11.5, §11.6 et §13 portent les textes de la reprise. **Fusionné le 2026-11-03 (#731), le web relu en ligne ; le build 719 est construit, relu, envoyé, `VALID` et dans TestFlight (§11.3, §11.5). Le même soir, dans App Store Connect : le film plein écran, la description, le 719 rattaché à la version 0.0.1, qui passe de `REJECTED` à `PREPARE_FOR_SUBMISSION`, publication `MANUAL`, et les notes (§13.1), tel que c'était alors. La passe ciblée est réussie selon le propriétaire, sur son iPhone (§11.6).** **2026-11-04 : resoumise à 00:02:00 UTC avec le build 719, en revue (`WAITING_FOR_REVIEW`, publication `MANUAL`, selon l'API) ; le B0.1 s'applique. Reste ouvert : la décision d'Apple ; une connexion Apple réussie sur un iPad, non observée ; le déploiement du backend en production après la décision d'Apple, celui qui allume les clés Apple ; la publication à la main après approbation.** Clos plus tard le 2026-11-04 ([app-review-round-2.md](app-review-round-2.md) §12) : le « Production checks » planifié vert, `41838514759`, passé avant le déploiement de #730, donc le suivant est le premier sur le nouveau look ; et le relevé de documents, sur `main` en `bb59b7de`. (§13.1, spec §12.) *Selon le propriétaire, le 2026-11-04 :* la connexion démo et l'adresse sans compte sur iPad, sur un simulateur et un build de débogage, pas le 719 signé (§11.6) ; Media Manager vu et la réponse (§13.2) envoyée, sans ordre dit avec la soumission. Le backend n'est pas déployé. Le propriétaire a approuvé les trois textes le 2026-11-03 (décision 77), corrigé la description le même jour (décision 79), et délégué une clause des notes (décision 81). |
| **Portée** | L'app **MyWeli Pro** seule — `com.myweli.pro`, nom affiché « MyWeli Pro », iPhone uniquement. L'app cliente (`com.myweli.app`) a le sien depuis le 2026-12-04 : [app-store-forms-client.md](app-store-forms-client.md). |
| **Source** | L'audit App Store du 2026-09-24 (cinq lentilles, chaque constat bloquant/majeur revu par un vérificateur indépendant) et le commit `68fc33c` qui en corrige la partie code. |
| **Pendant Android** | [play-store-forms.md](play-store-forms.md) — même règle, même ton. |
| **Règle** | Chaque réponse est dérivée du code, du binaire ou de la politique publiée, jamais inventée. En cas de doute en saisissant : STOP, on vérifie. Aucun secret ici : le code démo se lit au moment de remplir (§8). |

Ordre conseillé dans App Store Connect : **fiche de l'app (§3) → Informations
sur l'app : catégorie, droits, classification (§5, §6, §9) → Tarifs et
disponibilité (§9) → Confidentialité de l'app (§7) → page de la version 0.0.1 :
captures, textes, build, informations pour la revue (§4, §8, §10)**. Les notes
de revue sont en anglais pour le relecteur, avec les libellés français de l'app
recopiés à l'identique.

---

## 0 · Où on en est — ce qui bloque la soumission aujourd'hui

Le binaire signé du 2026-08-29 (IPA 536) **n'est pas soumissible** : l'audit y a
trouvé deux SDK sans manifeste de confidentialité, une demande de position qui
décrit une fonction consommateur, une déclaration iPad jamais testée, des
sessions Sentry que la politique nie et des appels à payer sur myweli.com. Le
code est corrigé (§1) ; **il faut reconstruire** (§11). Ce qui reste bloquant :

| # | Bloquant | Nature | Ce qui le lève |
|---|---|---|---|
| 1 | ~~**Production arrêtée.** Compte de facturation fermé (facturation coupée au plus tard le 2026-09-16 10:30 UTC — le dernier contrôle vert date du 15) ; les deux bases Cloud SQL suspendues le 2026-09-23 06:23 UTC, motif `BILLING_ISSUE` — Google supprime une instance suspendue au bout de **90 jours** ; le workflow « Production checks » est rouge chaque jour du 2026-09-16 au 2026-09-24 ; `api.myweli.com/health` injoignable le 2026-09-24. Le binaire ne parle qu'à `https://api.myweli.com` (c'est voulu), donc le relecteur ne passe pas l'écran de connexion — rejet 2.1 assuré (« turn on your back-end service! »). Secret Manager refuse aussi (`BILLING_DISABLED`) : pas de nouveau build (`tool/release_build.sh` lit `MOBILE_SENTRY_DSN`) et pas de code démo lisible.~~ **Levé le 2026-10-06** : facturation rouverte, production rétablie ([LAUNCH.md](../LAUNCH.md) §6.2). | owner | Rétablir la facturation ; `/health` 200 ; « Production checks » vert. L'envoi à TestFlight **interne** peut précéder (il ne contacte pas l'API), la soumission non. |
| 2 | ~~**Machine de build.**~~ **Levé le 2026-10-05** : licence Xcode 27 acceptée, premier lancement fait (`xcodebuild -checkFirstLaunchStatus` → 0), build iOS non signé de Pro réussi sous Xcode 27 depuis le correctif du Podfile (§11.1). Une liste de comptes existe dans les réglages d'Xcode ; que ce soit l'équipe **5VWKJD956A** ne se voit que dans Xcode. | owner | Vérifier l'équipe dans Xcode → Réglages → Comptes avant le §11.2. |
| 3 | ~~**Fiche App Store Connect non vérifiée.** Le profil « iOS Team Store Provisioning Profile: com.myweli.pro » prouve que l'App ID existe dans le portail développeur, pas que la fiche App Store Connect existe. Rien dans le dépôt ne l'atteste ; sans fiche, l'envoi est refusé.~~ **Levé le 2026-10-05** : la fiche « MyWeli Pro » existe, relue en lecture seule dans App Store Connect (navigateur du propriétaire) — Apple ID **6805272779**, SKU `myweli-pro`, bundle `com.myweli.pro`, langue principale français, version iOS 1.0 « Prepare for Submission », aucun build dans TestFlight. Encore vides : catégorie, sous-titre, droits sur le contenu (§3). | owner | Fait. Reste à remplir les champs (§3, §4, §5, §9). |
| 4 | ~~**Salon démo en production non vérifié.** Le propriétaire a curé « Salon Démo MyWeli » vers le 2026-08-26/27, sans que l'environnement (staging ou prod) ni la capture du snapshot en prod soient consignés ; le logo réel doit encore être téléversé **puis le snapshot recapturé** (sinon la remise à zéro de 7 jours l'annule). | owner | Une fois la prod revenue, **avant que quoi que ce soit ne touche la base staging** : se connecter en démo, vérifier, logo, `POST /admin/demo/snapshot`, consigner date + environnement dans [backend-demo-review-account.md](backend-demo-review-account.md) §9.~~ **Levé le 2026-10-11** : le salon démo vit en **production** ; renommé **« Maison Nala »**, logo réel téléversé et snapshot recapturé par le propriétaire (journal prod : connexion démo depuis l'iPhone 10:29 UTC, téléversement + deux `PATCH /providers/provider_1787778426683705` 10:29–10:30, `POST /admin/demo/snapshot` **200** à 10:37) ; la connexion démo marche sur le build TestFlight 555. Détail : [backend-demo-review-account.md](backend-demo-review-account.md) §9. |
| 5 | ~~**Décision 3.1.1 ouverte** : le sélecteur d'offre et les incitations à choisir une offre sont encore dans l'app iOS (§2).~~ **Décidé le 2026-10-05** : voie (a) — app compagnon gratuite (3.1.3(f)) — sur **les deux** apps, iOS et Android, sans branche de plateforme (§2.4). Construite selon [pro-companion-path.md](pro-companion-path.md) le 2026-10-05 sur `feat/pro-companion-path` (backend, mobile, docs). La ligne SUBSCRIPTION des notes est en place (§8). **Fusionnée** (#551) **et en production** ; le build 587 la porte. | code + déploiement | La PR fusionnée ; le backend qui démarre l'essai à la première mise en ligne **déployé en production avant la soumission** : depuis « Accueil », le relecteur peut ouvrir « Configurer mon profil » et mettre son compte neuf en ligne. Sans ce backend, il lirait « …l’offre de votre salon n’est plus active. » pour une offre qui n'a jamais existé (spec §9.4). Feu vert du propriétaire pour la production. |
| 6 | **Deux avis dans App Store Connect** (relevés le 2026-10-05). **Classification : faite le 2026-10-06** (4+, nouvelles questions répondues, §6). **Statut de professionnel UE : déclaré le 2026-10-06** (option 1, coordonnées vérifiées par code, certificat de résidence téléversé — « In Review » chez Apple, §9.1). Prix (gratuit), disponibilité (Côte d'Ivoire seule) et exclusion Mac / Vision Pro faits le même jour (§9) ; disponibilité étendue à tous les pays possibles le 2026-11-10 (décision 108). | Apple | Attendre la décision d'Apple sur la déclaration DSA (Business → Compliance) ; répondre à toute demande de pièce. *2026-11-10, rapporté par le propriétaire :* la demande de pièce (une preuve de nom et d'adresse) est arrivée début octobre ; réponse le 2026-11-10, en attente d'un nouveau lien de téléversement (§9.1). *(2026-10-22 : l'issue ne se lit que dans App Store Connect — relue au lot 10.)* |

**Décision du propriétaire, 2026-09-24** : l'app Pro part **d'abord sur l'App
Store d'Apple** — TestFlight et la revue maintenant ; la **publication
publique** attend toujours que la production soit rétablie et stable
([LAUNCH.md](../LAUNCH.md) §3).

---

## 1 · Ce que l'audit a changé dans le binaire (commit `68fc33c`)

Tout ceci est dans le code et **n'existe dans aucun IPA** tant que le build du
§11 n'a pas été fait. Chaque point dit pourquoi, et comment il est vérifié —
en test, puis sur l'IPA (la seule chose qui voit un `$(SETTING)` résolu).

1. **`file_picker` 11.0.2 → 13.1.0 — la chaîne DK retirée (ITMS-91061).**
   *Pourquoi* : `file_picker` 11 liait DKImagePickerController et
   DKPhotoGallery, tous deux sur la liste Apple des SDK à manifeste
   obligatoire ; dans l'IPA 536 aucun des deux bundles ne portait de
   `PrivacyInfo.xcprivacy` (le `Package.swift` amont ne déclare pas la
   ressource, SwiftPM la laisse tomber ; DKPhotoGallery n'en a pas). Pour une
   **nouvelle** app, c'est un refus ITMS-91061. La 12.0.0 a retiré la chaîne
   DK ; `file_picker_darwin` déclare son manifeste comme ressource SwiftPM.
   L'appel KYC passe à `pickFile()` (la 12 a supprimé `FilePickerResult`),
   `compressionQuality: 30` gardé explicitement (la 10 avait mis le défaut à
   0). `package_info_plus` 9 → 10 (exigé par `file_picker` ≥ 12 via win32 6).
   *Vérifié* : `ios_store_readiness_test` « file_picker is past the DK chain
   (>= 12) » lit `pubspec.lock`. *À vérifier sur l'IPA* :
   `unzip -l … | grep -cE 'DKImagePickerController|DKPhotoGallery'` = **0**
   (§11). *À vérifier sur appareil* : choisir une image **et** un PDF dans
   Profil → « Vérification » — l'API a changé.
2. **Pro en iPhone uniquement** (`TARGETED_DEVICE_FAMILY = 1` au niveau
   *cible* des trois configurations Pro ; le consommateur restait `"1,2"`,
   écrit explicitement, et passe à `1` le 2026-12-04, décision 162). *Pourquoi* : `"1,2"` hérité du gabarit Flutter
   rendait obligatoires les captures iPad 13 pouces et faisait relire sur iPad
   une mise en page jamais testée ; une famille d'appareils livrée ne se
   retire pas, elle s'ajoute (rapports de développeurs, pas un texte Apple —
   UNVERIFIED comme règle). *Conséquence* : **aucune capture iPad**, seulement
   le jeu iPhone 6,9 pouces (§10). App Review peut encore lancer l'app sur iPad
   en mode compatibilité (INFERRED) : une colonne iPhone, rien à faire.
   *Vérifié* : deux tests de `ios_store_readiness_test` (le script écrit la
   famille depuis la table des saveurs ; chaque configuration Pro vaut 1, le
   consommateur `"1,2"`, puis `1` le 2026-12-04). *IPA* : `UIDeviceFamily => [1]`.
3. **Textes de permission par saveur.** Un seul `Info.plist` servait les deux
   apps avec des chaînes littérales : Pro demandait la position « pour
   afficher les salons autour de vous sur la carte », une fonction qu'il n'a
   pas — le rejet 5.1.1(ii) type. Désormais `$(LOCATION_USAGE_DESCRIPTION)`,
   `$(CAMERA_USAGE_DESCRIPTION)`, `$(PHOTO_LIBRARY_USAGE_DESCRIPTION)`, écrits
   par `mobile/ios/tool/setup_flavours.rb` ; textes consommateur inchangés mot
   pour mot. Textes Pro :
   - position : « MyWeli Pro utilise votre position pour placer votre salon
     sur la carte et trouver votre commune. »
   - appareil photo : « MyWeli Pro utilise l’appareil photo pour la galerie de
     votre salon, vos photos avant/après, le logo du salon et les photos de
     votre équipe. »
   - photos : « MyWeli Pro accède à vos photos pour la galerie de votre salon,
     vos photos avant/après, le logo du salon et les photos de votre équipe. »

   *Vérifié* : sept tests de `ios_store_readiness_test` (les trois clés lisent
   leur `$(…)`, le script les assigne dans la boucle, chaque configuration Pro
   décrit l'usage Pro de la position, chaque configuration définit les trois
   non vides — une chaîne vide est un plantage à la demande de permission, pas
   un rejet —, et les deux apps disent des choses différentes). *IPA* : les
   trois chaînes Pro dans `plutil -p`. Les chaînes calendrier restent
   partagées ; Pro ne demande jamais le calendrier (sans effet).
4. **`CFBundleLocalizations = [fr]`, et `CFBundleName` suit le nom affiché**
   (« MyWeli Pro » au lieu de « MyWeli »). *Pourquoi* : sans la
   localisation, l'interface système dans l'app (boutons des alertes de
   permission, sélecteur de documents) retombe en anglais à côté de textes
   français. *Vérifié* : « the app declares French ». `CFBundleDevelopmentRegion`
   reste `en` (non traité — §14). *2026-10-13 : traité — c'est ce `en` que
   lisait l'App Store ; la langue de développement du projet devient le
   français et le paquet reçoit un `fr.lproj`
   ([ios-language-and-orientation.md](ios-language-and-orientation.md)).*
5. **Sentry : sessions de santé de version OFF, suivi des blocages (app hangs)
   ON, les deux épinglés.** *Pourquoi* : le SDK envoyait une session à
   **chaque lancement** (défaut `enableAutoSessionTracking = true`) alors que
   la politique publiée dit que « les fonctions de Sentry qui compteraient les
   visites ou les sessions sont désactivées ». Un blocage est une défaillance,
   envoyé seulement quand il survient — dans la promesse « rien n'est envoyé
   quand rien n'a échoué ». *Conséquence pour l'étiquette* : **Diagnostics →
   Crash Data + Performance Data, non liés** ; **pas** Other Diagnostic Data
   (§7). *Coût* : le taux de sessions sans plantage disparaît (l'alerte prévue
   par [observability-error-reporting.md](observability-error-reporting.md)
   §8.3). *Vérifié* : `error_reporting_test` « no session is sent when nothing
   has failed — the policy says so » (deux assertions : sessions `false`,
   blocages `true`).
6. **Écran d'abonnement iOS : l'état de l'offre, jamais où ni comment payer.**
   `mobile/lib/core/config/store_policy.dart` (`hidesExternalPurchaseCopy`,
   vrai sur iOS) retire sur iOS toutes les phrases « … sur myweli.com »
   (« Votre offre se gère… », « Gérez votre offre… », « Réactivez votre
   offre… », « Activez votre offre… »), la ligne de ROI « Un seul rendez-vous
   manqué évité paie le mois. » et « Tarif personnalisé ». Les bannières d'état
   (essai, expirée, salon dépublié, « Vos données sont intactes. ») restent.
   Android et le web gardent tout le texte. *Vérifié* : cinq tests du groupe
   « iOS — the offer state, never where to pay (App Store 3.1.1) » de
   `pro_subscription_screen_test` (setup, grâce, expirée + dépubliée, expirée
   encore publiée, et un témoin Android qui garde le texte), plateforme forcée
   en iOS et remise dans un `finally`. **Le sélecteur d'offre et les autres
   incitations restent** : décision ouverte, §2.

   *2026-10-05 — dépassé par la voie compagnon (§2.4)* : le sélecteur, les
   phrases Android « … sur myweli.com » et `store_policy.dart` quittent l'app
   sur **les deux** plateformes — supprimés, pas conditionnés
   ([pro-companion-path.md](pro-companion-path.md) §5). Le compte ci-dessus
   était d'ailleurs faux : le groupe a **six** tests — cinq forcés en iOS et
   le témoin Android, qui ne l'est pas (relevé par l'audit du 2026-10-05) ;
   ils sont réécrits par cette voie, pas supprimés (spec §8).

**L'IPA 536 est donc périmé.** Le prochain numéro de build est le nombre de
commits de `main` au moment du build (> 536, monotone) — construire depuis
`main`, jamais depuis une branche (§14).

---

## 2 · Règle 3.1.1 — notre position, et la décision (prise le 2026-10-05)

### 2.1 Pourquoi c'est le point le plus risqué

MyWeli facture **le salon** pour le logiciel (offres Pro, Business, Réseau ;
essai de 3 mois, puis facturation manuelle confirmée par un admin). Une offre
**débloque des fonctions** — `hasLiveOffer()` conditionne la publication, la
réception de réservations et les invitations d'équipe ; les places dépendent
du palier. C'est exactement le cas de 3.1.1 (« If you want to unlock features
or functionality within your app… you must use in-app purchase »). Les
exceptions, vérifiées une à une par l'audit :

| Exception | Tient ? |
|---|---|
| 3.1.3(e) biens et services physiques | Non pour l'offre MyWeli (logiciel). **Oui pour les acomptes** des clients, payés au salon pour une prestation physique. |
| **3.1.3(f) app compagnon gratuite d'un outil web payant** | **Oui, à condition** qu'il n'y ait « no purchasing inside the app, or calls to action for purchase outside of the app ». *Lecture du 2026-10-05, trop large : voir la note du 2026-11-03 ci-dessous.* |
| 3.1.3(b) multiplateforme | Non : exige que les mêmes offres soient aussi vendues en achat intégré. |
| 3.1.3(c) entreprise | Non : les salons s'inscrivent eux-mêmes, rien n'est vendu à une organisation pour ses employés. |
| Exception de lien du storefront US | Non : ne couvre pas la Côte d'Ivoire, et un binaire est relu pour tous les storefronts. *(2026-11-10, décision 108 : l'app est aussi sur le storefront US ; l'exception ne couvre toujours que lui, et le même binaire sert tous les autres.)* |

> **2026-10-26 — ce que la revue a tranché en plus.** Apple a refusé la
> 0.0.1 sous **3.1.1** : l'inscription d'une entreprise **dans l'app** est un
> accès à un mécanisme d'achat externe (« Remove the account registration
> features for business and organizations »). 3.1.3(f) tient pour les achats,
> pas pour l'inscription : l'app Pro ne fait plus que connecter les salons
> (iOS et Android), l'inscription et l'ajout de salons restent sur le web
> ([pro-app-login-only.md](pro-app-login-only.md), BACKLOG B0.11).
> *2026-11-19 : vrai pour iOS seulement. L'app Android crée de nouveau le
> compte d'un salon (décision 116, [pro-android-signup.md](pro-android-signup.md)) ;
> l'app iPhone ne fait toujours que connecter, et son binaire n'en porte rien
> (§11.3, `gone_android_signup`).*
>
> **2026-11-03 — 3.1.3(f) ne couvre pas un outil de salon.** Le tableau ne cite
> que la fin de la règle. Son début réserve l'exception à un outil web « for VoIP,
> Cloud Storage, Email Services, or Web Hosting » (page d'Apple relue le
> 2026-11-03, datée du 16 octobre 2026). **La liste est fermée, et un outil de
> gestion de salon n'y figure pas.** Depuis quand elle est écrite ainsi n'est pas
> établi (UNVERIFIED : seule la page du jour a été lue). Apple n'a cité 3.1.3(f)
> dans aucun des deux refus, ni pour l'accepter ni pour l'écarter : nos notes l'ont
> invoquée sans recevoir de réponse, et ce silence ne prouve rien. Donc **plus aucun
> texte envoyé à Apple ne cite ce numéro** (décision du propriétaire) ; ce que fait
> l'app ne change pas : aucun achat, aucun appel à acheter ailleurs. Le modèle reste
> exposé (§2.1 : une offre achetée hors de l'app débloque des fonctions). Si Apple le
> conteste : masquer « Mon abonnement » ou ouvrir l'achat intégré (§2.4 (b)), une
> décision du propriétaire, à prendre à ce moment-là
> ([app-review-round-2.md](app-review-round-2.md) §13).

La question métier était ouverte depuis le début ([PRD.md](../PRD.md) OQ-3) ;
**tranchée le 2026-10-05** par le propriétaire : voie (a), sur les deux apps
(§2.4).

### 2.2 Ce qui est fait (commit `68fc33c`)

Sur iOS, l'écran « Mon abonnement » ne dit plus **où ni comment payer** (§1.6).
Les prix avaient déjà disparu le 2026-08-23.

### 2.3 Ce qui restait dans l'app iOS — l'objet de la décision

*2026-10-05 : l'inventaire qui fait foi est désormais
[pro-companion-path.md](pro-companion-path.md) §2.2 — chaque surface, état par
état, avec le texte exact **avant → après**, relevé par un audit en quatre
passes (un sceptique par passe, puis un critique d'exhaustivité) et relu dans
le code. Le tableau ci-dessous, relevé du 2026-09-24, est gardé pour
l'historique : il était incomplet — il ne nommait ni « Le changement d’offre
conserve votre période d’essai. », ni la carte « Ajouter un salon » (« Chaque
salon a sa propre offre et son propre essai. »), ni la phrase « … offre et
période d’essai. » de l'écran d'ajout de salon, ni les boutons « Aide &
Support » sous les états d'offre.*

| Où | Quoi |
|---|---|
| `pro_subscription_screen.dart` | le sélecteur de palier : « Choisir » / « Changer d’offre » sur les cartes Pro, Business, Réseau |
| `pro_onboarding_screen.dart` | l'étape « Choisissez votre offre » / « 3 mois offerts », et le snackbar « Choisissez votre offre avant la mise en ligne. » avec son action « Choisir » |
| `invite_member_sheet.dart` | « Choisir mon offre » / « Changer d’offre » sur `offer_required` / `seat_limit` |
| `add_salon_screen.dart`, `salon_picker_sheet.dart` | « Réservé à l’offre Réseau… », « Offre Réseau — un salon de plus dans votre compte » |

**L'enjeu monte avec nos propres notes** : elles demandent au relecteur de
tester la suppression sur un **compte Apple neuf** (§8), qui passe par
l'onboarding — donc par « Choisissez votre offre ».
*(Corrigé le 2026-10-05 : l'inscription ouvre « Accueil », pas l'onboarding
(§8). L'onboarding est facultatif et s'ouvre par la carte « Configurer mon
profil » ; c'est là que l'étape d'offre attendait le relecteur.)*

### 2.4 Les deux voies — **choisie le 2026-10-05 : (a), sur les deux apps**

**(a) App compagnon, sans choix d'offre sur iOS (recommandé).** Sur iOS
(même mécanisme `store_policy.dart`) : l'écran d'abonnement devient un état en
lecture seule (offre, statut, dates, places) ; l'étape d'offre de l'onboarding
et l'action « Choisir » du snackbar disparaissent ; sur `offer_required` /
`seat_limit`, un fait neutre sans bouton ni lien. Choisir une offre se fait sur
le web, **et l'app ne le dit jamais**. Coût : une PR mobile, ses tests iOS
forcés comme au §1.6. **Conséquence produit à trancher avec** : un salon qui
ne passe que par l'iPhone ne peut plus démarrer son essai depuis l'app, et
l'app ne peut pas lui dire où le faire — soit l'essai démarre automatiquement
côté serveur à la création du salon, soit l'activation passe par
l'accompagnement (support, web). Android et le web gardent le flux actuel.

**Décision du propriétaire, 2026-10-05** — (a), chaque option recommandée de
[pro-companion-path.md](pro-companion-path.md) §11, qui la spécifie :

- **Les deux apps, pas iOS seul.** L'app Pro cesse de proposer un choix
  d'offre sur iPhone **et** sur Android, sans branche de plateforme : la
  politique de paiements de Google Play a la même règle d'incitation pour les
  abonnements numériques (raison retenue par la spec, §11 Q3 ; le texte actuel de la politique Play n'a pas été relu — UNVERIFIED, comme le note [play-store-forms.md](play-store-forms.md) §3). Le sélecteur,
  les phrases Android « … sur myweli.com » et `store_policy.dart` sont
  **supprimés**, pas conditionnés — le paragraphe ci-dessus (« même mécanisme
  `store_policy.dart` », « Android … gardent le flux actuel ») est dépassé.
- **La conséquence produit est résolue côté serveur** : quand le salon n'a
  encore aucune offre, **l'essai de 3 mois démarre à sa première mise en ligne
  réussie** — ni à la création du salon (des jours d'essai brûlés pendant la
  configuration), ni par le support. Palier par défaut : Réseau si le
  propriétaire possède déjà un salon à offre Réseau en cours, sinon Pro. Un
  salon dont l'offre a expiré n'obtient jamais un second essai (spec §3.1).
  *2026-11-13 (B0.18, [salon-go-live-approval.md](salon-go-live-approval.md)
  §3.6) : la mise en ligne est désormais la validation de MyWeli. Le bouton
  de l'app (« Demander la mise en ligne », à partir du build qui porte l'app
  de B0.18) envoie une demande, qui ne démarre aucun essai ; l'essai démarre
  à la validation, avec le même palier par défaut et toujours un seul par
  salon. La phrase des notes « …when the salon goes live » reste vraie.*
- **Les invitations d'équipe** restent liées à une offre en cours ; l'app le
  dit par une phrase neutre (« Vous pourrez inviter votre équipe une fois
  votre salon en ligne. »), sans bouton.
- **Le web** reste le seul endroit où une offre se choisit — divergence
  assumée avec « le web suit le parcours de l'app » (spec §5).

Phrase à mettre dans les notes (§8, rubrique SUBSCRIPTION) **une fois (a)
livré** — *en place au §8 depuis le 2026-10-05, suivie d'une phrase sur
l'essai qui démarre à la mise en ligne* :

```text
MyWeli Pro is a free companion app to the MyWeli service for salons (guideline 3.1.3(f)). There is no purchasing in the app and no link to, or instruction about, purchasing elsewhere: Profil > « Mon abonnement » only shows the salon's current plan and its status.
```

*2026-11-03 : cette phrase est sortie des notes, elle a accompagné les builds 587 et
698. La rubrique SUBSCRIPTION du §8 ne cite plus de numéro de règle (§2.1).*

**(b) Achat intégré (IAP).** Vendre Pro / Business / Réseau en abonnements
auto-renouvelables : produits App Store Connect, accord « Paid Apps » avec
coordonnées bancaires et fiscales, validation serveur des reçus et des
notifications Apple, commission Apple, parité de prix avec le web. Des
semaines de travail et un modèle de facturation à refaire ; **pas pour la
v1**. Phrase correspondante, si (b) est choisi un jour :

```text
The Pro, Business and Réseau plans are auto-renewable subscriptions sold with In-App Purchase (Profil > « Mon abonnement »). The demo salon already has an active plan, so no purchase is needed to review the app.
```

**Ne jamais soumettre avec la ligne réservée** `[TO REPLACE BEFORE
SUBMITTING…]` du §8 : elle est là pour que l'oubli se voie. *2026-10-05 : elle
est remplacée par la phrase (a) (§8).*

---

## 3 · La fiche de l'app (Apps → « + » → Nouvelle app)

Rôle requis : Account Holder, Admin ou App Manager. **Créer la fiche tôt**
réserve le nom (sa disponibilité ne se connaît qu'à la création).

**La fiche existe — relue le 2026-10-05**, en lecture seule, dans App Store
Connect (navigateur du propriétaire). Ce qu'elle contient, face à ce que ce
dossier proposait :

| Champ | Dans App Store Connect (2026-10-05) | Proposé ici | Suite |
|---|---|---|---|
| **Apple ID** (adamId) | **6805272779** | — | sert au §11.5 et au §12.1 |
| Nom | « MyWeli Pro » | `MyWeli Pro — Gestion de salon` (§4) | le nom proposé reste **le choix du propriétaire**, à appliquer s'il le retient |
| Bundle ID | `com.myweli.pro` | `com.myweli.pro` | conforme |
| SKU | `myweli-pro` | `MYWELI-PRO-IOS` | **définitif** tel quel ; jamais affiché, sans conséquence |
| Langue principale | français | Français (fr-FR) | conforme |
| Catégorie | non renseignée | Business + Productivity (§5) | à remplir |
| Sous-titre | vide | `Agenda, clients, réservations` (§4) | à remplir |
| Droits sur le contenu | non renseignés | « Oui … et j'ai les droits nécessaires » (§9) | à remplir |
| Version | iOS **0.0.1**, « Prepare for Submission » (renommée de « 1.0 » le 2026-10-13, relue par l'API) | **0.0.1** (le binaire, §11.3 — la version de l'app passe de 1.0.0 à 0.0.1, décision du propriétaire le 2026-10-13, à partir du build 569) | la page s'appelait « 1.0 » : App Store Connect ne propose pour une version que les builds de même numéro, et 0.0.1 ≠ 1.0 quelle que soit sa normalisation. **Renommée « 0.0.1 » le 2026-10-13** avec l'accord du propriétaire ; reste à y choisir le build 569 (§13). Les builds 1.0.0 (≤ 565) restent dans TestFlight sous leur version. *2026-10-22 : le build **587** y est rattaché (2026-10-14, soir) et la version est **soumise, en revue**, publication manuelle (BACKLOG B0.1).* |
| TestFlight | aucun build | — | §11.5 — *2026-10-14, soir : build **587** (0.0.1) envoyé, traité `VALID`, lu comme français ; le groupe interne ne reçoit que le **587** ; ajouté à « Testeurs externes » ; **rattaché à la version 0.0.1 à la place du 581***. *2026-10-14, nuit : build **581** (0.0.1) envoyé, traité `VALID`, lu comme français ; le groupe interne ne reçoit que le **581** ; ajouté à « Testeurs externes » (disponible aussitôt ; les 569, 577 et 579 y restent) ; **rattaché à la version 0.0.1 à la place du 579***. *2026-10-13, soir : build **579** (0.0.1) envoyé, traité `VALID`, lu comme **français** par App Store Connect ; le groupe interne ne reçoit que le **579** ; ajouté à « Testeurs externes » (disponible aussitôt ; le 569 et le 577 y restent) ; **rattaché à la version 0.0.1***. *2026-10-13, après-midi : build **577** (0.0.1) envoyé, traité `VALID` ; le groupe interne ne reçoit que le **577** (il remplace le 569) ; ajouté à « Testeurs externes », où il est disponible aussitôt (la revue bêta de la 0.0.1 avait approuvé le 569 dans la journée ; le 569 y reste)*. *2026-10-13 : build **569** (**0.0.1**) envoyé, traité `VALID` ; le groupe interne ne reçoit que le **569** (il remplace le 565) ; ajouté au groupe externe « Testeurs externes » et **soumis à la revue bêta** (`WAITING_FOR_REVIEW`) — le 565, encore en attente de revue, y reste*. *2026-10-12, soir : build **565** envoyé, traité `VALID` ; le groupe interne ne reçoit que le **565** (il remplace le 560)*. *2026-10-12 : builds 551, 555 et **560** envoyés, traités `VALID` ; le groupe interne ne reçoit que le **560** (il remplace le 555)*. *2026-10-10 : builds 551 et 555 envoyés, traités `VALID` ; le groupe interne ne reçoit que le 555 (§11.6)* |

L'app consommateur « MyWeli » a aussi sa fiche (iOS 1.0, « Prepare for
Submission ») ; elle aura son propre dossier.

Le tableau qui suit est la saisie telle qu'elle était prévue avant la création
de la fiche, gardé pour l'historique :

| Champ | Valeur |
|---|---|
| Plateformes | **iOS** |
| Nom | `MyWeli Pro — Gestion de salon` (§4) |
| Langue principale | **Français** (fr-FR) — l'app ne parle que français (`supportedLocales: fr_FR`) |
| Identifiant de lot (Bundle ID) | **`com.myweli.pro`** — dans la liste (l'App ID existe, un profil App Store a été émis pour lui le 2026-08-29) |
| SKU | `MYWELI-PRO-IOS` (texte libre, jamais affiché, **définitif**) |
| Accès utilisateurs | Accès complet |

Ensuite, dans **Informations sur l'app** : **Copyright** « 2026 Sadr Eddine
Daher » — l'équipe de distribution est une personne physique (5VWKJD956A) ;
le vendeur affiché sera ce nom jusqu'à l'immatriculation de la société, et la
ligne se change avec une version ultérieure. Contrat de licence : **contrat
Apple standard**.

Après création, noter ici l'**Apple ID** de l'app (l'adamId, 10 chiffres) :
il sert à `altool --build-status` (§11) et à l'`updateUrl` iOS (§12).
*Apple ID : **6805272779** (relu dans App Store Connect le 2026-10-05).*

---

## 4 · Textes de la fiche — comptés au caractère et à l'octet

Recomptés le 2026-09-24 avec `python3` (`len(s)` et `len(s.encode())`) ; la
description, le 2026-11-20.
Apple compte les **mots-clés en octets** (é = 2 octets) et le reste en
caractères.

| Champ | Limite | Texte | Caractères | Octets UTF-8 |
|---|---|---|---|---|
| **Nom** | 30 car. | `MyWeli Pro — Gestion de salon` | 29 | 31 |
| ↳ repli si le tiret cadratin est refusé | 30 car. | `MyWeli Pro : gestion de salon` | 29 | 29 |
| **Sous-titre** | 30 car. | `Agenda, clients, réservations` | 29 | 30 |
| ↳ variante | 30 car. | `Agenda et clientèle du salon` | 28 | 29 |
| **Mots-clés** | **100 octets** | `coiffure,coiffeur,tresses,barbier,onglerie,spa,institut,beauté,planning,rendez-vous,acompte,abidjan` | 99 | **100** (pile la limite) |
| ↳ repli si le champ refuse | 100 octets | la même liste **sans** `,abidjan` | 91 | 92 |
| **Texte promotionnel** | 170 car. | `Recevez des réservations en ligne et tenez agenda, équipe et fichier clients au même endroit — pensé pour les salons de beauté de Côte d'Ivoire.` | 144 | 152 |
| **Description** | 4000 car. | ci-dessous | 1 228 | 1 273 |

Règles suivies pour les mots-clés : virgules sans espace ; aucun mot déjà
dans le nom ou le sous-titre (vérifié : intersection vide) ; aucune marque ni
nom de concurrent (2.3.7). Le texte promotionnel se modifie à tout moment sans
nouvelle revue. « Nouveautés » n'existe pas pour la première version.

**Description** — texte brut (l'App Store n'interprète pas le Markdown :
intertitres en capitales, une ligne vide entre les blocs). Reprise de la
description Play Pro. Elle ne dit **rien** des offres, abonnements ou prix
(3.1.1).

*2026-11-03, décision 4 de la reprise ([app-review-round-2.md](app-review-round-2.md)
§7), le texte du propriétaire :* « sur myweli.com » quitte la vitrine, et une phrase,
sans lien, dit à qui l'app s'adresse. Elle suit la première phrase : l'app ne dit
nulle part comment obtenir un compte, et c'est là qu'un salon lit ce qu'est l'app.
~~Ce texte n'est pas encore dans App Store Connect.~~ *2026-11-03 : il y est, avec les corrections de la décision 79, en fr-FR, relu à l'identique (§13.1).* *L'ancien : 996 caractères, 1 031
octets.* **Google Play garde l'ancien** : la décision ne porte que sur l'App Store, et sa fiche est
enregistrée dans la console. Les deux textes étaient identiques mot pour mot, et le test qui le
tenait admet désormais ces changements, et rien d'autre
([play-store-forms.md](play-store-forms.md) §1). Les reporter sur Play reste au choix du propriétaire.

*2026-11-03, décision 79 (« Correct both »), après la vérification indépendante :* deux corrections
du même texte. « Vue journée, semaine, et par membre d'équipe. » devient « Vue journée et par membre
d'équipe. » : le journal a une bande qui choisit un jour, et pas de vue semaine. « à domicile, » quitte
la dernière phrase : le mot est à 0 dans le binaire, et dans `mobile/lib` seulement dans un commentaire.
Aucun des deux refus ne les cite. *Avant ces corrections : 1 061 caractères, 1 102 octets.* **Google Play
garde toujours l'ancien** : il a maintenant quatre changements de retard, et le test admet ces quatre-là,
et rien d'autre. Le propriétaire n'a pas tranché pour Play. *2026-11-11, décision 113 : Play prend ce
texte, mot pour mot ([play-store-forms.md](play-store-forms.md) §1), et le test n'admet plus d'écart.
La console Play le reçoit à l'étape 7 d'[android-play-release.md](android-play-release.md).*
*2026-12-16, décision 339 : ce n'est plus vrai. Play a son propre texte, réécrit pour sa recherche
([play-store-forms.md](play-store-forms.md) §1) ; celui de l'App Store ne change pas.*

*2026-11-20, décision 152 (« Both stores », « Yes, as written ») :* un bloc « POUR VOTRE MÉTIER »
suit le premier paragraphe. Il nomme les cinq catégories de salon de l'app (`salon_categories.dart`,
la liste du serveur), plus « tresses » et « instituts de beauté ». Play cherche dans la description, et
elle ne nommait aucun métier hormis « salons de beauté » ; ici, les mots-clés ci-dessus nomment déjà
les métiers, et le bloc garde les deux stores sur un seul texte. **Pas encore dans App Store Connect** :
la description ne change qu'avec une nouvelle version, donc elle part avec la soumission de la 0.0.2.
*Avant : 1 039 caractères, 1 079 octets.*

```text
L'outil de gestion des salons de beauté de Côte d'Ivoire : recevez des réservations en ligne et pilotez votre activité au quotidien. MyWeli Pro s’adresse aux salons qui ont déjà un compte MyWeli et à leur équipe.

POUR VOTRE MÉTIER
Salons de coiffure et de tresses, barbiers, onglerie, instituts de beauté, spas, massage et bien-être : créez vos propres prestations, avec leurs tarifs et leurs durées.

VOTRE AGENDA, TENU TOUT SEUL
Les clients réservent sur vos créneaux réels ; vous ajoutez les rendez-vous pris au téléphone ou au comptoir en quelques gestes. Vue journée et par membre d'équipe.

VOTRE VITRINE EN LIGNE
Photos, avant/après, logo, prestations et tarifs, horaires avec modèles prêts à l'emploi : votre page publique se remplit depuis l'app.

VOTRE CLIENTÈLE, ENREGISTRÉE D'ELLE-MÊME
Chaque réservation crée ou retrouve la fiche client — historique de visites, notes, étiquettes.

VOS ACOMPTES, SANS INTERMÉDIAIRE
Le client paie l'acompte sur VOTRE Mobile Money et joint sa preuve ; vous confirmez. MyWeli ne touche jamais vos fonds.

VOTRE ÉQUIPE
Invitez manager, réception et collaborateurs, chacun avec les accès de son rôle.

Conçu pour les réalités d'ici : FCFA, communes, réseaux lents et petits téléphones.
```

(1 228 caractères / 1 273 octets, 21 lignes, sans la ligne vide finale.)

---

## 5 · Adresses et catégorie

| Champ | Valeur | Vérifié |
|---|---|---|
| **URL d'assistance** (obligatoire) | `https://myweli.com/support` — affiche support@myweli.com ; ouverte dans l'app par Profil → « Aide & Support ». *2026-11-03 : une des cinq pages sans lien vers l'espace des salons ([app-review-round-2.md](app-review-round-2.md) §5), en ligne depuis la fusion (#731), relue le jour même* | HTTP 200 le 2026-09-24 (le web est servi par Vercel, indépendamment de l'API) |
| **Politique de confidentialité** (obligatoire) | `https://myweli.com/politique-confidentialite` — liée dans l'app par Profil → « À propos ». *L'écran d'inscription qui la liait aussi a quitté l'app le 2026-10-26. 2026-11-03 : une des cinq pages sans lien vers l'espace des salons, en ligne depuis la fusion (#731), relue le jour même* | HTTP 200 le 2026-09-24 |
| URL marketing (facultative) | **vide** — décision du propriétaire du 2026-10-13 (§13.1). *Ne pas y mettre `https://myweli.com`, que ce dossier a proposé jusqu'au 2026-11-03 : la page d'accueil mène à l'inscription des salons, en un geste, depuis la fiche* | vide au 2026-10-13 ; *relue vide le 2026-11-03, après l'écriture de la description (§13.1)* |
| **Catégorie principale** | **Business** — « Économie et entreprise » (comme « Entreprise » sur Play) | — |
| Catégorie secondaire | **Productivity** — « Productivité » (facultative) | — |

**La boîte support@myweli.com est lue — vérifié le 2026-10-28** (BACKLOG, lot 10).
- **La page en ligne :** `/support` répond 200 et n'affiche qu'elle.
- **Le serveur de courrier :** le courrier de myweli.com est chez Microsoft 365. Son serveur accepte `support@` (`250`) et refuse une adresse inventée (`550 5.4.1`), le témoin.
- **Une personne :** l'e-mail d'essai du propriétaire y est arrivé, et il l'a lu (selon le propriétaire).

---

## 6 · Classification par âge — le questionnaire actuel

Le questionnaire Apple en vigueur (développé en 2025 : contrôles, capacités,
thèmes, médical, sexualité, violence, hasard). Répondre selon le libellé exact
à l'écran, dans l'esprit ci-dessous ; si une question n'est pas couverte :
STOP.

| Rubrique | Question | Réponse | Pourquoi |
|---|---|---|---|
| Contrôles in-app | Parental Controls | **No** | — |
| | Age Assurance | **No** | — |
| Capacités | Unrestricted Web Access | **No** | pas de WebView ; les liens s'ouvrent dans Safari (`external_link.dart`, `LaunchMode.externalApplication`) |
| | **User-Generated Content** | **Yes** | les salons publient photos et descriptions ; l'app montre les avis clients (texte, photos) — la « diffusion large de contenu créé par des utilisateurs » |
| | Social Media | **No** | — |
| | Messaging and Chat | **No** | aucune messagerie entre utilisateurs |
| | Advertising | **No** | aucune publicité |
| Thèmes matures | Profanity or Crude Humor · Horror/Fear · Alcohol, Tobacco, or Drug Use | **None** partout | — |
| Médical ou bien-être | Medical or Treatment Information | **None** | — |
| | Health or Wellness Topics | **No** | l'app gère un agenda et un catalogue ; elle ne donne aucun conseil de soin |
| Sexualité ou nudité | les trois | **None** | — |
| Violence | les quatre | **None** | — |
| Hasard | Gambling · Loot Boxes | **No** | — |
| | Simulated Gambling · Contests | **None** | — |
| — | Made for Kids | **No** | — |

Résultat attendu : **4+** (INFERRED — Apple le calcule ; s'il sort plus haut à
cause du contenu généré par les utilisateurs, l'accepter, ce n'est pas un
défaut).

**Saisi et enregistré le 2026-10-06** (questionnaire en 7 étapes, réponses
du tableau ci-dessus, propriétaire d'accord). Les deux nouvelles questions
« réseaux sociaux », lues à l'écran :

| Question (libellé Apple) | Réponse | Pourquoi |
|---|---|---|
| Social Media — « Redistribution, amplification, or interaction with user-generated content through a social feed or similar discovery method that visibly spreads content to many users. » | **No** | aucun fil social : l'app gère un salon |
| Social Media Disabled for Users Under 13 — « Users under 13 don't have access to social media capabilities… » | **No** | l'aide d'Apple : répondre **Yes** exige Social Media, User-Generated Content **et** Age Assurance à Yes ; sans fil social, la question ne s'applique pas |

Étape 7 : « Age Categories and Override » = **Not Applicable** (les CGU et la
politique de confidentialité ne fixent aucun âge minimum — vérifié dans
`web/app/cgu/page.tsx` et `web/app/politique-confidentialite/page.tsx`, ce
qu'Apple impose de refléter sinon) ; « Age Suitability URL » vide.
**Résultat : 4+** dans 172 pays ou régions, avec les équivalents locaux
Brésil « A6 », Corée « ALL », Vietnam « 00+ ».

*2026-11-10 :* deux nouveaux descripteurs d'Apple, « Shared Location » et
« Dating and Relationships », s'affichent dans le questionnaire à partir du
2026-11-16 et doivent être déclarés avant le 2027-01-12 ; toute mise à jour
soumise à partir du 2026-11-16, 0.0.2 comprise, y répond à la soumission
([annonce d'Apple](https://developer.apple.com/news/?id=yxkh08us)). Ce
tableau n'a pas encore leurs réponses : c'est le STOP ci-dessus (BACKLOG,
décision 108).

---

## 7 · Confidentialité de l'app (App Privacy) — l'étiquette Pro

Principes :

- **« Collecter »** au sens d'Apple = transmis hors de l'appareil et conservé
  au-delà de la requête. Les sous-traitants comptent (« you or your
  third-party partners ») : Sentry et Firebase sont couverts ci-dessous.
- **Suivi (tracking) : aucun, pour toute ligne.** Aucun SDK de publicité,
  d'analytics ou d'attribution ; `NSPrivacyTracking = false` dans
  `PrivacyInfo.xcprivacy`. Pas d'invite ATT.
- **Finalité : « App Functionality » partout** — authentifier, faire
  fonctionner, prévenir la fraude (le KYC), limiter les plantages (Sentry).
  Le tableau de bord admin compte des lignes opérationnelles
  (`backend/lib/src/admin/analytics_service.dart`) sans événement de
  comportement : **pas** la finalité « Analytics » — décision prise ici, même
  réponse que Play.
- **Les données des clients des salons** que le pro saisit (nom, téléphone,
  notes) sont déclarées sous **Contact Info** et **User Content** : c'est
  l'app qui les collecte, même si elles ne concernent pas l'utilisateur.

« Do you or your third-party partners collect data from this app? » → **Yes**.

### 7.1 Données liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app Pro |
|---|---|---|---|---|---|---|
| Contact Info | **Name** | Oui | Oui | Non | App Functionality | nom du pro (Apple, Google, « Profil du salon » — l'inscription est sur le web depuis le 2026-10-26) ; noms des clients saisis par le salon (fiche client, réservation manuelle) |
| Contact Info | **Email Address** | Oui | Oui | Non | App Functionality | e-mail de connexion ; e-mail des membres invités |
| Contact Info | **Phone Number** | Oui | Oui | Non | App Functionality | « Téléphone du salon », WhatsApp, téléphones des clients saisis par le salon |
| Contact Info | **Physical Address** | Oui | Oui | Non | App Functionality | adresse du salon, saisie dans « Profil du salon » (publiée sur sa page) |
| Location | **Precise Location** | Oui | Oui | Non | App Functionality | le point du salon (« Utiliser ma position ») — latitude/longitude envoyées et **publiques** |
| Financial Info | **Other Financial Info** | Oui | Oui | Non | App Functionality | le numéro **Mobile Money de réception** des acomptes (« Numéro Mobile Money », paramètres d'acompte) — publié sur la page du salon |
| User Content | **Photos or Videos** | Oui | Oui | Non | App Functionality | galerie, logo, avant/après, photos d'équipe (publiques) ; images KYC (privées) |
| User Content | **Other User Content** | Oui | Oui | Non | App Functionality | prestations et tarifs, descriptions, horaires, notes clients, notes de réservation |
| Identifiers | **User ID** | Oui | Oui | Non | App Functionality | identifiant du compte (le `sub` du jeton) |
| Identifiers | **Device ID** | Oui | Oui | Non | App Functionality | le jeton push FCM (`device_tokens`) |
| Other Data | **Other Data Types** | Oui | Oui | Non | App Functionality | pièces KYC — pièce d'identité, photo du visage, RCCM, justificatif d'adresse : stockage privé, jamais publiées, lues par un admin seulement |

### 7.2 Données non liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app Pro |
|---|---|---|---|---|---|---|
| Diagnostics | **Crash Data** | Oui | **Non** | Non | App Functionality | Sentry ; `beforeSend` retire utilisateur, fil d'Ariane, requête et extras ; `sendDefaultPii = false` ; aucun `setUser` |
| Diagnostics | **Performance Data** | Oui | **Non** | Non | App Functionality | les événements de blocage (app hangs) de Sentry, envoyés seulement quand un blocage survient |

**« Non lié » tient à `beforeSend`** (`mobile/lib/core/observability/error_reporting.dart`) :
affaiblir le nettoyage oblige à changer ces deux lignes. Le modèle et la
version d'OS voyagent **à l'intérieur** des événements de plantage/blocage,
déjà déclarés.

### 7.3 Non déclaré — et pourquoi

- **Other Diagnostic Data** : non — les sessions de santé de version sont
  coupées depuis `68fc33c` (§1.5) ; rien d'autre ne part hors défaillance.
- **Purchase History** : **non**. L'utilisateur Pro n'achète rien dans l'app ;
  l'appel de réservation manuelle envoie des identifiants de prestations, le
  nom et le téléphone du client, et **le serveur calcule le prix**. Ce sont les
  données des clients du salon, déjà déclarées en Contact Info et User Content.
  (Le vérificateur de l'audit a rejeté la ligne « Purchase History,
  prudente » proposée par la première lentille, pour ces raisons.)
- **Payment Info** : non — aucune carte, aucun compte bancaire ; le numéro
  Mobile Money est celui où le salon *reçoit*, d'où Other Financial Info.
- **Sensitive Info** : non — la liste Apple (origine, religion, biométrie…)
  ne contient pas les pièces d'identité ; elles sont en Other Data Types (+
  Photos). La photo du visage n'est traitée par aucun procédé biométrique.
- **Coarse Location** : non — « Près de moi » choisit la commune la plus
  proche **sur l'appareil** ; seule la commune part, dans l'adresse.
- Health, Fitness, Credit Info, Contacts (aucun accès au carnet), Emails or
  Text Messages, Audio, Gameplay, Customer Support (le support se fait hors
  app), Browsing History, Search History (le serveur ne journalise que le
  chemin, jamais la requête), Product Interaction, Advertising Data, Other
  Usage Data, Environment Scanning, Hands, Head : **non**.

> **2026-10-28 — la raison donnée pour « Search History » est fausse**
> (BACKLOG B0.15, trouvé par B0.10). Notre serveur ne journalise que le
> chemin. Mais les journaux de requêtes de **Cloud Run** gardent l'URL
> entière, chaîne de requête comprise, pendant 30 jours (lu dans Cloud
> Logging). Le texte d'une recherche de clients (`?query=`) y figure donc.
> La réponse publiée n'est pas changée ici : c'est la décision 55, exclure
> ces entrées des journaux ou déclarer « Search History ».

> **2026-11-13 — décision 144 : « Search History » est déclaré.** Exclure
> ces entrées ne suffirait plus : le serveur garde aussi le texte cherché
> dans « Clients » dans `provider_audit_log` (action `clients.list`), **sans
> durée fixée**, lié au compte qui cherche (`actor_account_id`), y compris
> après la suppression du compte. C'est voulu : c'est le journal d'accès aux
> fiches clients (T39, T46 ; [clients-c1.md](clients-c1.md) ;
> `backend/lib/src/clients/clients_service.dart:96-104`,
> `backend/lib/src/db/migrations.dart:616-624`). L'exclusion de la décision
> 55 devient facultative (pour les journaux seuls).
> *(2026-11-30 : la durée est fixée depuis — le texte cherché est effacé du
> journal au bout de 90 jours, et le journal d'un salon dont le propriétaire
> est parti est supprimé avec le salon, 90 jours après ; B0.24, décisions 153
> et 157, play-store-forms §4. L'étiquette d'Apple ne demande pas de durée :
> la déclaration ci-dessous ne change pas, le texte restant au-delà de la
> requête.)*
>
> **Ce qu'on déclare**, App Store Connect → App Privacy → **Search History** :
> - **Collecté : oui** — le texte part au serveur et y reste au-delà de la
>   requête.
> - **Lié à l'utilisateur : oui** — chaque ligne du journal porte le compte
>   qui a cherché.
> - **Suivi : non** — aucun partage, aucune publicité.
> - **Finalité : « App Functionality » seule.** La définition d'Apple de
>   cette finalité cite « prevent fraud, implement security measures » à
>   côté du fonctionnement de l'app (définition non relue dans cette
>   session) : elle couvre la recherche elle-même et le journal d'accès, qui
>   sert à savoir qui a consulté quel client. Ni « Analytics » (aucune
>   mesure de comportement) ni « Other Purposes ». C'est la règle du §7
>   (« App Functionality » partout). Play, dont les catégories séparent les
>   deux, ajoute « Prévention des fraudes, sécurité et conformité »
>   (play-store-forms §4, B0.23).
>
> **L'étape du propriétaire** : la saisir, puis publier l'étiquette.
> **UNVERIFIED** : qu'une réponse App Privacy se modifie et se publie sans
> nouveau build ; on le saura en le faisant. Une fois publiée et relue, une
> ligne « Search History » rejoint le §7.1 et quitte la liste « non »
> ci-dessus, et `mobile/test/infra/play_store_forms_test.dart` passe à 14
> types, avec « Search History » → « Historique des recherches via une
> appli » dans `toPlay`, dans la même PR. D'ici là, les tableaux décrivent
> l'étiquette publiée, qui dit encore « non ».

> **2026-12-04 — ce que déclarent les bibliothèques n'a jamais été repris ici.** Google Sign-In, Firebase et Sentry déclarent leurs
> propres données dans des fichiers que l'app contient (lu dans l'app cliente, qui a les mêmes versions) : Coarse Location et
> Other Usage Data liés, Other Data Types avec « Analytics », Other Diagnostic Data. L'étiquette publiée de Pro ne les a pas, ni
> « Product Interaction », ni l'empreinte de l'adresse IP ([app-store-forms-client.md](app-store-forms-client.md) §5.4). **Rien n'est changé dans App Store
> Connect :** la décision 328, répondue « oui » le 2026-12-04 pour l'app cliente, vaut aussi pour la prochaine version de Pro.

L'étiquette de l'app **cliente** est différente (sa position ne quitte pas
l'appareil) : [app-store-forms-client.md](app-store-forms-client.md) §5. Ne pas la dériver de ce tableau.

> **Relu dans le site le 2026-10-28** (BACKLOG, lot 10 ; le propriétaire
> connecté, lu par les données de la page elle-même). L'étiquette publiée
> correspond **exactement** aux §7.1 et §7.2 :
> - **13 types de données, tous « App Functionality ».** Crash Data et
>   Performance Data sont « non liés », les 11 autres « liés ».
> - **Aucune ligne de suivi.**
> - **La politique de confidentialité** est
>   `https://myweli.com/politique-confidentialite`.
> - **Publiée le 2026-10-14 à 19:27 UTC.**

---

## 8 · Informations pour la revue (App Review Information)

| Champ | Valeur |
|---|---|
| **Connexion requise** (Sign-in required) | **coché** |
| **Nom d'utilisateur** | `revue@myweli.test` |
| **Mot de passe** | le code à 6 chiffres `DEMO_PROVIDER_CODE` — **jamais dans ce repo ni dans le chat**, lu sur ton poste au moment de remplir (voir ci-dessous) |
| Prénom / Nom | ceux du propriétaire |
| Téléphone | au format international avec l'indicatif (`+225 …` ou `+33 …`) — le champ refuse les chiffres seuls |
| E-mail | celui du propriétaire |
| Pièce jointe | aucune. *2026-11-03 : le compte démo refuse la suppression et les notes ne renvoient plus vers un autre compte ; joindre un enregistrement d'une vraie suppression reste au choix du propriétaire ([app-review-round-2.md](app-review-round-2.md) §13, §16)* |

```bash
gcloud secrets versions access latest --secret=DEMO_PROVIDER_CODE --project myweli
```

Avant de coller : **se connecter avec ce code** sur le build TestFlight contre
la production (§11.6). Apple exige un compte démo qui « must not expire » :
**ne jamais faire tourner le code** tant qu'une version est en revue ou que des
mises à jour sont attendues. Si Secret Manager ne répond pas (facturation), il
n'y a pas d'autre source connue du code — UNVERIFIED qu'une copie existe
ailleurs ; si le secret a été perdu avec le projet, il faut en frapper un
nouveau et redéployer.

**Verrou de suppression du compte démo — vérifié en production : le 2026-10-14.**

*Le contrôle, tel qu'il a été fait.* Déploiement en production avec l'accord
explicite du propriétaire, le 2026-10-14 à 01:06 UTC (run `38493842296`,
image `3d88d0e` construite par la fusion de #585) ; la révision qui sert
100 % du trafic, `myweli-api-00037-zzq`, porte l'empreinte
`sha256:8f185f6b…` de cette image — la veille c'était `df5a1213…` ;
`api.myweli.com/health` répond 200. Puis, à 01:09 UTC, **l'essai dans l'app**,
sur le compte démo, dans le simulateur (build de débogage contre la
production) : cinq rendez-vous confirmés à venir étaient en place — avec
eux, même l'ancien code aurait refusé sans rien supprimer —, « Supprimer mon
compte » → `SUPPRIMER` → « Supprimer définitivement », une fois. **L'app a
répondu « Compte de démonstration — cette action est désactivée. »** ; le
compte est resté connecté, « Accueil » et les cinq rendez-vous du jour sont
inchangés. *Non vérifié en production* : qu'un compte ordinaire se supprime
toujours (seuls les tests le montrent ; l'essai demande un compte neuf, donc
le propriétaire — §10.1, point 6, de la spec).

**2026-10-26 — un seul bloc : celui du build renvoyé.** Apple a refusé la
0.0.1 (587) sous 3.1.1 : « Remove the account registration features for
business and organizations » (BACKLOG B0.11,
[pro-app-login-only.md](pro-app-login-only.md)). Les notes changent avec
l'app, et partent des notes amendées — le verrou du compte démo est vérifié
en production depuis le 2026-10-14 (la ligne ci-dessus), elles étaient donc
déjà les bonnes. Deux passages diffèrent d'elles : ACCOUNT DELETION ne
demande plus de créer un compte **dans l'app** (le compte de test se crée
sur myweli.com, puis se supprime dans l'app) ; et la dernière rubrique,
SALON ACCOUNTS, remplace le paragraphe « Créer un compte » → « Inscription
Pro » : l'app connecte seulement, « S’inscrire sur myweli.com » ouvre
l'inscription web dans le navigateur, une identité sans compte lit la
phrase de l'app, les invités rejoignent leur salon. Le lien vers le site
est dit franchement : le propriétaire le garde en connaissance de cause
(décision 42). App Store Connect reçoit ce bloc quand le propriétaire remplit
ses coordonnées et le code démo (§13.1) — l'API refuse de remplacer les
notes sans eux (409). *2026-10-26 : en place* — les coordonnées et le
code démo étant remplis, l'API a remplacé les notes par ce bloc, relu
à l'identique (3 853 octets). La Play Console ne parlait pas d'inscription : son
texte ne change pas ([play-store-forms.md](play-store-forms.md) §2).

**2026-11-03 — le bloc de la reprise, approuvé par le propriétaire le jour même (décision 77).** Apple a
refusé le 698 (2.3.4 et 3.1.1) : « remove features, account registration links, and
any other links to your site… ». Le paragraphe ci-dessus devient l'histoire : le lien
gardé par la décision 42 est retiré ([app-review-round-2.md](app-review-round-2.md)
§4, §6). Quatre passages changent, rien d'autre :

- **SUBSCRIPTION** ne cite plus 3.1.3(f), dont la liste est fermée (§2.1), et dit
  « no button, link or instruction to buy or register elsewhere », puisqu'Apple tient
  un lien d'inscription pour un accès à un mécanisme d'achat. Les notes du 698 se
  contredisaient sur ce point.
- **ACCOUNT DELETION** n'envoie plus le relecteur s'inscrire sur le site pour tester
  une suppression. *Vrai dans le code et les tests, non vu en production : la phrase
  « Any other account is deleted at that step » repose sur ce que dit le « Non vérifié
  en production » plus haut, et la passe ciblée (§11.6) ne le couvre pas.*
- **SALON ACCOUNTS** dit ce qui est : plus d'inscription ni de lien, une seule mention
  que les comptes se créent sur le site, sans lien ni consigne, et les seules pages
  que l'app ouvre.
- **USER CONTENT** nomme « Signaler » sous « Avis », le chemin que ce binaire a (#678,
  déjà dans le 698), à côté de celui de l'app cliente, que le relecteur ne peut pas atteindre.
  *2026-11-03 : « Signaler » ne s'affiche que sur un avis ; le §11.6 lit si le compte démo en a un, et le
  propriétaire décide si la phrase reste. Lu le même jour, selon le propriétaire : aucun avis. Il a délégué
  le choix : la phrase reste, avec une clause de plus (décision 81, ci-dessous).*

**« and those pages carry no link to salon registration » n'est vrai qu'une fois le web en
ligne et relu** (spec §12, étape 2) : la phrase dit ce que ces pages portent, pas que
le site est hors d'atteinte. Le logo ramène toujours à l'accueil, et « Mon compte » mène en
un geste à la connexion des clients, qui crée un compte client et dont le pied de page garde
le groupe des salons. D'où « salon registration », et non « registration link » : relevé par
la revue le 2026-11-03 sur un build de la branche (spec §5, §13). Rien n'est collé avant ce relevé.

*Relu en ligne le 2026-11-03, après la fusion, à 22:37:15 UTC, avec un user agent d'iPad* : sur les
cinq pages, 0 occurrence de `/professionnels`, `/pro/inscription`, `/pro/connexion`,
`/pro/salons/nouveau` et « facturation » ; `/` en garde 4, 1, 1 et `/connexion` 2, 1, 1, les témoins.
L'inscription d'un salon est à deux gestes de ces pages, jamais un (84 atterrissages à un geste sur 84,
135 parcours à deux gestes sur 135). **Les limites** : Safari réel seulement sur `/support` et `/cgu`,
les trois autres lues brutes et rendues sous Chromium, un seul nœud du réseau joignable (`lhr1`). `%2F`
ou `%5C` tapés à la main ramenaient alors les liens ; #732 l'a fermé la même nuit ; sa lecture rendue est faite le 2026-11-04 : Safari réel pour une seule adresse, `/support%2F`, et Chromium pour les 20 graphies (#733 ; spec §5.1, §12, §13). La condition de cette phrase est levée ;
~~rien n'est collé pour autant : le film passe d'abord (point 22 du §13)~~ *le film est en place et les notes sont écrites, le soir du 2026-11-03 (§13.1)*.

Approuvés tels quels par le propriétaire le 2026-11-03, après en avoir été informé (spec §16) :

- **La première phrase** garde « the separate MyWeli app and myweli.com ». Elle décrit
  le service. Mais l'app consommateur n'était pas publiée au dernier relevé (§3 : « Prepare for
  Submission » ; décision 51) et la production n'avait pas de salon public le 2026-10-28.
  Même chose pour « customers report reviews from the MyWeli app » (USER CONTENT). Ces
  deux phrases sont là depuis la première soumission, et aucun des deux refus ne les cite.
- **« A new salon's free trial starts automatically when the salon goes live »** vaut
  pour un salon qui n'a pas choisi d'offre sur le web : la décision 68 fait partir l'essai
  du premier choix d'offre, s'il y en a un. La phrase simplifie, et elle dit vrai de l'app.

**2026-11-03 — une clause de plus (décision 81).** Selon le propriétaire, « Avis » n'a aucun avis sur le
salon démo (§11.6). Le §11.6 lui réservait la décision, et il l'a déléguée : « there was no review , so do
what is better ». Claude a gardé la phrase, qui reste vraie de l'app, et ajouté une clause, pour que le
relecteur sache pourquoi il ne voit pas « Signaler » sur ce compte ; le propriétaire a reçu le texte exact
de la clause. Ancien : `« Signaler » under « Avis », customers report`. Nouveau : `« Signaler » under
« Avis » (not visible on the demo salon, which has no reviews), customers report`. **Les notes diffèrent de
la formulation approuvée par la décision 77 par cette clause seulement.**

La ligne datée ci-dessus reste : `mobile/test/infra/app_review_notes_test.dart`
la lit, et n'autorise un bloc « coller tel quel » qui promet le verrou que
si elle est datée. *Le test ne voit pas la production : il lit la ligne.*

**Notes** (coller tel quel — le build de la reprise, 2026-11-03 ; **formulation approuvée par le propriétaire le 2026-11-03 (décision 77), une clause ajoutée le même jour (décision 81) ; web relu en ligne le même jour ; écrites dans App Store Connect le soir même et relues à l'identique (§13.1)**). Poids : **3 991 octets**
(3 926 caractères), 31 lignes — sous la limite de 4 000. Compté par script sur le
texte exact du bloc, sans le saut de ligne final ; le test le recompte à
chaque CI et échoue si ce paragraphe ment.
*Historique : 3 476 octets (notes en vigueur, 2026-10-11) ; 3 648 (notes
amendées, 2026-10-13, le verrou) ; 3 853 le 2026-10-26 — les notes amendées,
ACCOUNT DELETION et SALON ACCOUNTS réécrites pour 3.1.1 ; 3 937 le 2026-11-03 —
SUBSCRIPTION, USER CONTENT, ACCOUNT DELETION et SALON ACCOUNTS réécrites pour le deuxième refus, le
poids juste du texte approuvé (décision 77 ; 3 872 caractères) ; 3 991 le même jour — la clause de la
décision 81 dans USER CONTENT, 54 caractères, rien d'autre.
Les anciens blocs sont retirés : celui-ci les remplace.*

```text
MyWeli Pro is the business app for beauty salons in Côte d'Ivoire (French UI). Salon owners and their staff manage their agenda, clients, services, photos and opening hours; their customers book through the separate MyWeli app and myweli.com.

HOW TO SIGN IN (demo account)
The app signs in with an e-mail address and a 6-digit code, not a password. The demo account uses a FIXED code that does not expire, so the Password field above contains that 6-digit code.
1. On the « Espace Pro » screen, type revue@myweli.test in the « Votre e-mail » field.
2. Tap « Continuer avec e-mail ». No e-mail is sent: the .test domain cannot receive mail, and the fixed code replaces the one normally e-mailed.
3. Type the code from the Password field in « Code à 6 chiffres », then tap « Se connecter ».
You land on « Maison Nala », a complete demo salon: agenda with bookings, manual bookings, clients, services, photos, availability, journal and data export all work. The « Profil » icon at the top right of the « Accueil » screen opens the account menu.

Three actions are deliberately disabled for this shared demo account and say so on screen (« Compte de démonstration — cette action est désactivée. »): publishing the salon publicly, inviting team members by e-mail (it would send e-mail to third parties), and deleting the account (later reviews use it).

PAYMENTS
No payment of any kind happens in the app. A salon may ask its customers for a booking deposit; the customer pays it directly to the salon's own Mobile Money account, outside the app, for an in-person beauty service, and the salon confirms it in the app. MyWeli never holds or moves money.

SUBSCRIPTION
MyWeli Pro is a free app for salons that already have a MyWeli account. There is no purchasing in the app and no button, link or instruction to buy or register elsewhere: Profil > « Mon abonnement » only shows the salon's current plan and its status. A new salon's free trial starts automatically when the salon goes live; nothing is chosen or bought in the app.

IDENTITY DOCUMENTS (Profil > « Vérification »)
Uploading identity documents is optional. It is needed only to switch on customer deposits, so that deposits go only to verified salons. The documents are stored privately, never published, and read only by a MyWeli administrator.

USER CONTENT
Customer reviews shown under « Avis » are moderated by MyWeli: a salon reports a review with « Signaler » under « Avis » (not visible on the demo salon, which has no reviews), customers report reviews from the MyWeli app, administrators can hide a review or suspend a salon, and a salon reaches support from Profil > « Aide & Support ».

LOCATION
Location is requested only when the owner taps « Utiliser ma position » (Profil > « Profil du salon ») or « Près de moi » in the commune list, to place the salon's pin on the map or find its commune. The pin is the salon's public business address.

ACCOUNT DELETION
Profil > « Supprimer mon compte », then type SUPPRIMER to confirm. The shared demo account cannot be deleted: after the SUPPRIMER confirmation, the app answers « Compte de démonstration — cette action est désactivée. » and you stay signed in. Any other account is deleted at that step; if it has upcoming appointments, the app first asks to finish or cancel them.

SALON ACCOUNTS
The app only signs in to existing salon accounts, with an e-mail code, Apple or Google. It has no registration, no registration link and no way to add a salon; salon accounts are created outside the app, on the MyWeli website. An identity with no account is told « Aucun compte MyWeli Pro n’est associé à cette adresse. » Team members invited by their salon join it from the sign-in screen. The app opens our website only for its support and legal pages (Profil > « Aide & Support » and « À propos »), and those pages carry no link to salon registration. Please use the demo account above to see a populated salon.
```

Libellés relus dans le code le 2026-09-24, et **le 2026-11-03 sur la branche de la reprise
(fusionnée dans #731), après le retrait du lien** : `pro_login_screen.dart`
(« Espace Pro », « Votre e-mail », « Continuer avec e-mail », « Code à 6
chiffres », « Se connecter » ; *2026-10-26* : la
phrase sans compte, la constante `kNoProAccountMessage` ; *le « S’inscrire sur myweli.com » de cette date a quitté l'écran le 2026-11-03*), `dashboard_screen.dart` (« Accueil », icône
« Profil »), `pro_profile_screen.dart` (« Profil du salon », « Vérification »,
« Mon abonnement », « Aide & Support », « À propos », « Supprimer mon compte », mot
`SUPPRIMER`), `pro_salon_profile_screen.dart` (« Utiliser ma position »),
`commune_picker_sheet.dart` (« Près de moi »), `reviews_screen.dart` (« Avis »).
**Si un libellé change, ces notes changent dans la même PR.** *2026-10-13 :
la phrase « Compte de démonstration — cette action est désactivée. » est la
constante `demoAccountLockedMessage` (`team_error_messages.dart`) ; le test
cité plus haut tient les deux blocs à cette constante.* *2026-11-03 : ce test
tient aussi les étapes de connexion aux mots de l'écran, et refuse 3.1.3(f) et toute
consigne d'inscription dans ce qui part chez Apple.*

**Corrigé le 2026-10-05** (critique d'exhaustivité de l'audit de la voie
compagnon, puis relu dans le code) :

- *Apple et Google* : la note disait qu'ils « create a new, empty salon
  account (onboarding) ». Faux : les deux routes sont **de connexion
  seulement** (`backend/routes/auth/provider/apple.dart`, `google.dart` —
  « LOGIN-ONLY ») ; une identité inconnue revient en `provider_not_found`, et
  l'écran de connexion propose alors « Créer un compte » → `/pro/register`
  (`pro_login_screen.dart`), le formulaire « Inscription Pro »
  (`pro_register_screen.dart` : nom, type, téléphone et adresse de
  l'entreprise exigés avant « S’inscrire avec Apple » / « S’inscrire avec
  Google »), qui ouvre ensuite « Accueil », pas l'onboarding. *2026-10-26 :
  ce formulaire a quitté l'app — Apple a refusé la 0.0.1 sous 3.1.1 pour
  lui ([pro-app-login-only.md](pro-app-login-only.md)).*
- *Refus démo* : la phrase « Compte de démonstration — cette action est
  désactivée. » que la note promet **n'existait dans aucune surface de
  l'app** — un refus démo affichait « Une erreur est survenue. » (publication)
  ou « Une erreur est survenue. Réessayez. » (invitation). Elle est
  **implémentée sur cette branche** ([pro-companion-path.md](pro-companion-path.md)
  §2.2) ; la voir à l'écran sur le build TestFlight avant de soumettre
  (§11.6).

Pourquoi la rubrique ACCOUNT DELETION est écrite ainsi (2026-10-13) — celle
des **notes amendées**, vraie une fois le verrou en production : **le
serveur refuse la suppression à l'identité démo** — 403 `demo_account_locked`
sur `DELETE /me/provider`, évalué avant le contrôle des rendez-vous à venir,
donc la même réponse sept jours sur sept
([demo-account-deletion-lock.md](demo-account-deletion-lock.md)). L'entrée
« Supprimer mon compte » reste visible pour le compte démo : le relecteur
doit voir que la suppression existe (5.1.1(v)). Le refus arrive après la
confirmation `SUPPRIMER`, avec la phrase que la note cite, et le relecteur
reste connecté. La suppression de bout en bout se teste sur un compte neuf —
*depuis le 2026-10-26 créé sur myweli.com, l'app ne créant plus de compte
(3.1.1)* — et la dernière phrase vaut
pour ce compte-là : un compte ordinaire qui a des rendez-vous à venir doit
d'abord les terminer ou les annuler. *2026-11-03 : les notes ne demandent plus ce
compte neuf au relecteur (ci-dessus) ; l'essai reste le nôtre, à faire avant la
0.0.2.*

*Avant ce verrou, et tant qu'il n'est pas en production* : la suppression
n'est pas verrouillée pour l'identité démo, et la remise à zéro hebdomadaire
ne crée des rendez-vous à venir qu'à J+1 et J+2
(`backend/lib/src/demo/demo_reset_service.dart`) — environ cinq jours sur
sept rien n'arrête une suppression du compte démo, et les autres jours le
compte peut annuler ces deux rendez-vous lui-même. C'est pourquoi les notes
en vigueur se bornent à demander de ne pas le supprimer.

Pourquoi la rubrique IDENTITY DOCUMENTS : 5.1.1(ix) veut que les apps qui
demandent des données sensibles soient soumises par une personne morale ;
l'équipe est une personne physique et la société n'est pas encore
immatriculée. Le KYC est facultatif et ne sert qu'aux acomptes — c'est ce que
la note dit au relecteur (risque assumé, §14). *2026-11-03 : risque inchangé. Ni
le refus du 587 ni celui du 698 ne cite 5.1.1(ix), ce qui ne prouve rien ; le repli
reste celui de B0.6 : masquer le KYC et les acomptes sur iOS si Apple le cite.*

---

## 9 · Conformité, tarif, disponibilité

| Formulaire | Réponse | Pourquoi |
|---|---|---|
| **Conformité export** | **déjà répondue par le binaire** : `ITSAppUsesNonExemptEncryption = false` (`Info.plist`, présent dans l'IPA) | HTTPS/TLS du système uniquement, plus un SHA-256 pour le nonce Apple ; App Store Connect ne pose pas la question à l'envoi ; aucune déclaration de chiffrement française à fournir |
| **Droits sur le contenu** | « **Oui**, l'app contient, affiche ou accède à du contenu tiers, **et j'ai les droits nécessaires** » — **relu par l'API le 2026-10-28** (`USES_THIRD_PARTY_CONTENT`) | contenu publié par les salons et les clients sous les CGU (`/cgu`) ; tuiles de carte OSM/CARTO avec attribution |
| **Prix** | **Gratuit** — **fait le 2026-10-06** (pays de base États-Unis, 0,00 $, 175 pays) ; **relu par l'API le 2026-10-28** (prix manuel 0,0 aux États-Unis) | aucun achat intégré (aucune dépendance StoreKit) |
| **Disponibilité** | **Tous les pays possibles — décision 108 du propriétaire, le 2026-11-10**, réglée par lui dans App Store Connect après la sortie de 0.0.1 ; elle remplace « Côte d'Ivoire uniquement » (fait le 2026-10-06, relu par l'API le 2026-10-28 : la CIV seule `available`, les 174 autres non) et l'ordre « d'abord la CI » (décision du propriétaire, 2026-10-06). **Lu ici le 2026-11-10 vers 16 h 50 UTC, recherche publique d'Apple seulement** (`itunes.apple.com/lookup?id=6805272779&country=…`) : la version 0.0.1 est renvoyée sur `ci`, `us`, `gb`, `ca`, `sn`, `cm`, `ng`, `gh`, `ke`, `za`, `ma`, `tn`, `ae`, `br`, `jp`, `ru` et `cn` ; rien sur `fr` ni `de`. App Store Connect lui-même n'a pas été lu ici. **L'UE** (27 storefronts) n'apparaît qu'une fois le statut de professionnel vérifié (§9.1) ; c'est la raison la plus probable du vide sur `fr` et `de` : le 2026-10-28, l'API montrait déjà `TRADER_STATUS_NOT_PROVIDED` sur ces 27 pays (BACKLOG, lot 10), et, relue à 21 h 18 UTC, la recherche ne renvoie rien sur `fr`, `de` ni `it`, mais renvoie 0.0.1 sur `no`, `is` et `ch`, ce qui correspond à une porte propre à l'UE comme le DSA (INFERRED ; App Store Connect non lu). **La Chine** : la recherche renvoie l'app sur `cn`, et `apps.apple.com/cn/app/myweli-pro/id6805272779` répond 200 ; selon l'aide d'Apple, le MIIT exige un numéro de dépôt ICP pour *certaines* apps, et sans numéro l'app porte le statut « ICP Filing Number Missing » (« ICP Filing Number Invalid » s'il ne correspond pas au dépôt du MIIT) et n'est pas disponible en Chine continentale, ce numéro partant en revue avec la version suivante ; que MyWeli Pro en ait besoin, et qu'un téléchargement réel y soit possible, n'a pas été vérifié (UNVERIFIED). **Le Togo** n'a pas de storefront App Store, bien qu'il soit dans la vague 1 de [multi-pays](../modules/multi-pays.md). | L'ancien motif ne tient plus, et deux de ses phrases sont corrigées le 2026-11-10. **D'après le code**, « un salon d'un autre pays ne peut pas choisir sa localité ni être publié » n'est vrai qu'à moitié : il ne peut toujours pas choisir sa propre localité (l'arbre ne contient que 11 localités, toutes sous Abidjan : ses dix communes et Bingerville), **mais il peut aujourd'hui être publié sur le site**, en choisissant l'une d'elles. La zone est facultative à l'inscription (`backend/routes/auth/provider/register.dart`, `web/components/pro/ProRegisterClient.tsx`) ; un salon inscrit sans zone est créé « Abidjan / CI / XOF » (`backend/lib/src/providers_repository.dart`) ; un numéro de n'importe quel pays est accepté (l'API ne vérifie que sa forme internationale, plus 10 chiffres pour le +225 ; le site y ajoute le contrôle de longueur possible de libphonenumber) ; et rien dans la publication ne regarde le pays : côté lieu, elle ne vérifie qu'une de ces localités et une épingle n'importe où, le reste de la porte (description, adresse, 3 services, 3 photos, horaires, une offre en cours ou un premier essai) ne dit rien du lieu (`salon_provisioning_service.dart`, `provider_catalog_service.dart`). Un tel salon apparaît donc à Abidjan, à l'heure d'Abidjan et en FCFA. Une vraie garde est une modification du code, avec sa spec d'abord (BACKLOG, décision 108). **D'après l'aide d'Apple** (« Manage availability for your app on the App Store »), « en retirer un après la sortie prive ses salons de l'app » exagère : retirer un pays retire l'app de ce storefront, mais ceux qui l'y ont déjà téléchargée continuent de recevoir ses mises à jour et peuvent la retélécharger depuis leurs achats, tant que le contrat requis avec Apple reste actif ; un nouvel employé avec un compte Apple de ce pays ne pourrait plus l'installer. Toujours vrai : changer la liste ne demande ni build ni revue ; le storefront CIV a le français par défaut. Les testeurs TestFlight ne sont pas concernés. |
| **Apps iPhone et iPad sur Mac (Apple silicon)** | **décoché le 2026-10-06** | jamais testé ; le profil rend l'app éligible par défaut |
| **Apple Vision Pro** | **décoché le 2026-10-06** | idem (le profil liste iOS, xrOS, visionOS) |
| **Publication de la version** | **« Publier manuellement cette version »** | l'approbation ne doit pas publier : la sortie publique attend la production rétablie et stable (§0) |
| Publication progressive | sans objet pour la première version (0.0.1) | elle s'applique aux **mises à jour** (utilisateurs en mise à jour automatique) ; à activer dès la version suivante ([LAUNCH.md](../LAUNCH.md) §6.2) |

### 9.1 Statut de professionnel UE (DSA) — décision du propriétaire

Le 2026-10-05, App Store Connect affiche : le statut de professionnel
(*trader status*, Digital Services Act) doit être fourni pour soumettre de
nouvelles apps **distribuées dans l'UE**. Deux options :

1. **Déclarer le statut de professionnel.** Apple publie alors une adresse, un
   téléphone et un e-mail sur la fiche de l'app dans les storefronts UE.
   L'équipe de distribution étant une personne physique (5VWKJD956A, §3), ce
   seraient les coordonnées du propriétaire (INFERRED).
2. **Ne pas distribuer dans l'UE** : garder les storefronts UE exclus dans
   *Tarifs et disponibilité* — ce que la ligne « Disponibilité » ci-dessus
   prévoyait (Côte d'Ivoire uniquement) jusqu'à la décision 108 du
   2026-11-10 (tous les pays possibles) ; depuis, l'UE reste absente de la
   recherche publique, très probablement tant que le statut n'est pas vérifié
   (INFERRED ; App Store Connect non lu, §9).

**Décision du propriétaire, 2026-10-06 : l'option 1, professionnel.** La
réponse vaut pour **tout le compte développeur** (les deux apps). Saisi le
2026-10-06 dans Business → « Complete Compliance Requirements » : l'adresse
est celle du compte Apple, l'e-mail et le téléphone sont ceux du propriétaire
(choisis par lui, en sachant qu'ils s'affichent sur les fiches UE). L'e-mail
puis le téléphone ont été **vérifiés par code**. L'étape « Identification
Documents » — des pièces d'identité, qu'aucun agent ne manipule — a été faite
par le propriétaire le 2026-10-06 (un certificat de résidence). **Constaté le
même jour dans Business → Compliance : « Digital Services Act », 27 pays ou
régions, « In Review »**, et le bandeau rouge a disparu. Reste la décision
d'Apple ; une demande de pièce complémentaire arriverait par e-mail.

*2026-11-10, rapporté par le propriétaire :* cette demande est arrivée début
octobre (une preuve de nom et d'adresse, à téléverser par un lien sécurisé) ; le
propriétaire a répondu le 2026-11-10 et attend un nouveau lien, l'ancien ayant
expiré. Depuis la décision 108, c'est très probablement ce qui tient l'UE hors des
storefronts (INFERRED : voir §9, « Disponibilité »).

---

## 10 · Captures d'écran

> **Remplacé le 2026-10-13 par [pro-app-store-screenshots.md](pro-app-store-screenshots.md).**
> Apple exige désormais le jeu **« iPhone with Dynamic Island (medium
> display) » — 1206 × 2622** (page de spécifications relue le 2026-10-12) ; un
> jeu 6,9 pouces seul ne remplit plus la case obligatoire. Les 8 captures
> légendées sont faites, dans les deux tailles (1206 × 2622 et 1320 × 2868),
> par `tool/app_store_screenshots/compose.py`. Le texte ci-dessous est
> l'ancien plan, gardé pour l'historique.
>
> **2026-10-13, soir : validées par le propriétaire et téléversées** (§13.1).
> Et la dernière phrase de cet ancien plan — « aperçus vidéo : facultatifs,
> non prévus » — ne tient plus : le propriétaire en veut un, placé avant les
> captures. Le film recommandé est **validé par le propriétaire le
> 2026-10-13** : [pro-app-preview.md](pro-app-preview.md).
>
> **2026-11-03 : Apple a refusé le film cadré sous 2.3.4** (« Includes framing
> around the video screen capture of the app. »). Le propriétaire a choisi la coupe
> plein écran des mêmes prises (§13.1). Les 16 captures ne changent pas : 2.3.3
> autorise leur cadre, 2.3.4 parle des aperçus.

~~L'app est iPhone uniquement (§1.2) : **aucun jeu iPad**. Un seul jeu, **6,9
pouces**, portrait, **1320 × 2868** (ou 1290 × 2796 ; 1260 × 2736 est aussi
accepté) ; Apple en dérive les tailles plus petites.~~ **1 à 10** images, JPEG ou
PNG, **sans canal alpha ni transparence**.

**Sur le salon démo « Maison Nala »** (logo réel et snapshot recapturé le 2026-10-11, §0 #4),
un jour où l'agenda est rempli. Ordre proposé :

1. « Accueil » — le tableau de bord du jour.
2. L'agenda, vue journée, avec des rendez-vous.
3. Nouvelle réservation manuelle (prestations choisies, client).
4. Une fiche client (historique, notes).
5. Les prestations (catalogue, tarifs en FCFA).
6. Les disponibilités (horaires, modèles).
7. Photos / avant-après.
8. L'aperçu de la page publique.

**À ne pas montrer** : « Mon abonnement » et tout écran d'offre (§2), l'écran
KYC, un message « Compte de démonstration — … », une alerte système.

**Capture depuis le simulateur** (après la licence Xcode, §11) — la
production doit répondre :

```bash
open -a Simulator
xcrun simctl list devices available | grep "Pro Max"     # classe iPhone 17 Pro Max (16 Pro Max convient aussi) : 1320 × 2868
SIM="iPhone 17 Pro Max"                                   # le nom exact tel que listé ci-dessus
xcrun simctl boot "$SIM"
cd "/Users/sadreddinedaher/beauty app/mobile"
flutter run --flavor pro -t lib/main_pro.dart -d "$SIM" \
  --dart-define=USE_API_BACKEND=true --dart-define=API_BASE_URL=https://api.myweli.com
# connecté en revue@myweli.test, sur chaque écran :
xcrun simctl status_bar booted override --time 9:41 --dataNetwork wifi --wifiBars 3 \
  --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl io booted screenshot ~/Desktop/pro-01-accueil.png
sips -g pixelWidth -g pixelHeight -g hasAlpha ~/Desktop/pro-01-accueil.png   # 1320 × 2868, hasAlpha: no
# si hasAlpha: yes → un JPEG n'a pas de canal alpha :
sips -s format jpeg -s formatOptions 90 ~/Desktop/pro-01-accueil.png --out ~/Desktop/pro-01-accueil.jpg
```

Le build de débogage n'affiche pas de bandeau DEBUG
(`debugShowCheckedModeBanner: false` dans `main_pro.dart`). Mettre le
simulateur en français (Réglages → Général → Langue) pour que rien d'anglais
n'apparaisse. Aperçus vidéo : facultatifs, non prévus.

---

## 11 · Build et envoi — les commandes, dans l'ordre

Pré-requis : facturation GCP rétablie (le script lit `MOBILE_SENTRY_DSN` dans
Secret Manager et s'arrête sinon — ne **pas** contourner en construisant sans
DSN), la PR de ce dossier fusionnée, `main` à jour et arbre propre.
*2026-10-05 : la PR de ce dossier (#550) est fusionnée — squash `f6ffb585`.
S'y ajoutent la PR de la voie compagnon ([pro-companion-path.md](pro-companion-path.md),
construite le 2026-10-05) fusionnée, et son backend **déployé en production avant l'envoi en
revue** (feu vert du propriétaire). Depuis « Accueil », le relecteur peut
ouvrir « Configurer mon profil » et mettre son compte neuf en ligne. Sans ce
backend, la publication serait refusée (409 `missing: ['offer']`) et il
lirait « …l’offre de votre salon n’est plus active. » pour une offre qui n'a
jamais existé (spec §9.4).*
*2026-10-22 : ces pré-requis sont remplis — facturation rouverte le
2026-10-06, voie compagnon fusionnée (#551) et en production. Le build 587
a été construit puis soumis (§11.5).*

### 11.1 La machine

```bash
sudo xcodebuild -license accept
sudo xcodebuild -runFirstLaunch
xcodebuild -version            # attendu : Xcode 27.0, Build version 27A266a
flutter doctor -v
```

**Constaté le 2026-10-05** : Flutter 3.44.9 construit avec Xcode 27, à une
condition. Xcode 27 traite une cible de déploiement inférieure à iOS 15 comme
une **erreur** (Xcode 26, celui de la CI, n'en fait qu'un avertissement), et le
`Flutter.podspec` généré dit 13.0 — une cible que `podhelper` ne corrige pas,
puisqu'elle est Flutter lui-même. Le `post_install` du Podfile supprime ce
réglage, qui hérite alors du 15.0 du projet Pods ; épinglé par
`mobile/test/infra/ios_store_readiness_test.dart`, car la CI ne voit pas
l'échec. *Depuis Flutter 3.47.0* (2026-11-11, mobile-flutter-3.47-upgrade.md
§3.6), `podhelper` génère lui-même un `Flutter.podspec` à 15.0 et retire les
cibles sous 15 de chaque pod ; le `post_install` reste comme garde pour un pod
encore sous 15. Le binaire non signé de ce jour (`flutter build ios --release
--flavor pro --target lib/main_pro.dart --no-codesign`) a été lu :
`UIDeviceFamily` `[1]`, les trois phrases d'autorisation Pro résolues, aucune
`$(…)` restante, `CFBundleLocalizations` `[fr]`, `MinimumOSVersion` 15.0,
aucun DKImagePickerController / DKPhotoGallery / SwiftyGif /
TOCropViewController, et un `PrivacyInfo.xcprivacy` dans chacun des 32
bundles de ressources ainsi que dans Flutter et Sentry. Ce binaire n'est
**pas** envoyable (ni DSN, ni numéro de build, ni signature) : seul le
§11.2 produit l'IPA.

**Pas de repli sur l'IPA 536** : il est périmé (§1). Dans Xcode → Réglages → Comptes, l'équipe **SADR EDDINE DAHER
(5VWKJD956A)** doit être connectée : la signature « Cloud Managed Apple
Distribution » passe par ce compte (seule une identité de développement est
dans le trousseau).

### 11.2 Le build

```bash
cd "/Users/sadreddinedaher/beauty app"
git checkout main && git pull --ff-only
export ASC_KEY_ID=<KEY_ID> ASC_ISSUER_ID=<ISSUER_ID>    # la clé d'API du §11.4
./tool/release_build.sh ios pro
# → mobile/build/ios/ipa/MyWeli-pro.ipa (et DistributionSummary-pro.plist)
# → mobile/build/ios/archive/Runner-pro-<N>.xcarchive
```

*Depuis B9.2 (2026-10-25) :* le script **refuse** un arbre qui n'est pas
propre ou un HEAD qui n'est pas `origin/main` (il le récupère d'abord), et,
pour iOS, l'absence d'`ASC_KEY_ID` / `ASC_ISSUER_ID` — avant de lire le moindre
secret. Après le build, il **range l'archive** par saveur et par build,
**valide l'IPA** auprès d'App Store Connect (`altool --validate-app`) — un
refus arrête tout — puis imprime l'envoi des symboles (Dart **et** dSYM de
l'archive), l'association des commits de la version (`set-commits`) et la
commande d'envoi.

Le script choisit `lib/main_pro.dart` (`--target`), injecte le DSN sans
l'afficher, numérote le build au nombre de commits, obfusque et écrit les
symboles Dart dans `mobile/build/symbols/pro/`.

*Depuis le 2026-12-26 (décisions 462 à 465,
[store-version-per-app.md](store-version-per-app.md)) :* **chaque app porte son
propre numéro de version.** Le script le lit dans `mobile/store_versions.yaml`
(une ligne par app, « consumer: X.Y.Z » et « pro: X.Y.Z », rien après le
numéro), avant tout secret, et **refuse** de construire si le fichier manque
ou si une ligne est mal formée. Il ne se rabat jamais sur la ligne `version:`
de `pubspec.yaml`, commune aux deux apps, qui ne sert plus qu'aux builds
locaux et à la CI. Il passe ce numéro au build (`--build-name`), s'en sert
pour le nom de la version Sentry, puis **relit dans l'IPA** (ou dans le bundle
Android) le numéro de version et le numéro de build
(`tool/store_artifact_version.py`) : s'ils ne sont pas ceux demandés, le
fichier est renommé `.refused` et rien n'est imprimé ensuite.

**Pour monter une version :** une petite PR qui change la ligne de l'app dans
`mobile/store_versions.yaml`, et le dossier de la fiche qui la nomme (pour
l'app cliente, [app-store-forms-client.md](app-store-forms-client.md) §1,
tenu par un test). Une version qu'Apple a approuvée n'accepte plus de build :
le prochain build App Store de MyWeli Pro demande donc `pro: 0.0.3` d'abord
(0.0.2 y est approuvée).

~~**Tout de suite après** — copier l'archive sous `Runner-pro-$N.xcarchive`~~ :
le script le fait depuis B9.2.

**Jamais** Produit → Archiver dans Xcode sur le schéma `pro` :
`Flutter/Generated.xcconfig` contient les entrées du **dernier** `flutter
build` (aujourd'hui `FLUTTER_TARGET=lib/main.dart`, `FLAVOR=consumer`), donc
Xcode compilerait l'app **consommateur** sous l'identité Pro.

**La signature passe par le compte Apple ouvert dans Xcode** (constaté le
2026-10-10). L'export de l'IPA a échoué deux fois en « No Accounts » / « No
signing certificate » : la session du compte dans Xcode avait expiré. La clé
d'API du §11.4 ne remplace pas ce compte : avec son rôle **App Manager**,
Apple refuse la signature gérée dans le cloud (« Cloud signing permission
error ») — il faudrait le rôle Admin, et on ne l'élargit pas pour ça. Le
remède : Xcode → Réglages → Comptes → le compte → « Download Manual
Profiles », puis relancer le script.

### 11.3 Vérifier l'IPA — avant tout envoi

```bash
cd "/Users/sadreddinedaher/beauty app/mobile"
IPA=build/ios/ipa/MyWeli-pro.ipa
unzip -p "$IPA" Payload/Runner.app/Info.plist | plutil -p - | grep -E -A3 \
  'CFBundleIdentifier|CFBundleName|CFBundleShortVersionString|CFBundleVersion|CFBundleLocalizations|CFBundleDevelopmentRegion|UISupportedInterfaceOrientations"|UIDeviceFamily|NSLocationWhenInUse|NSCameraUsage|NSPhotoLibraryUsage|ITSAppUsesNonExempt'
unzip -l "$IPA" | grep -oE 'Payload/Runner\.app/[^/]+\.lproj/' | sort -u
unzip -l "$IPA" | grep -c PrivacyInfo.xcprivacy
unzip -l "$IPA" | grep -cE 'DKImagePickerController|DKPhotoGallery'
unzip -l "$IPA" | grep -i 'file_picker' | grep PrivacyInfo
unzip -p "$IPA" Payload/Runner.app/Frameworks/App.framework/App | LC_ALL=C grep -a -c '/pro/dashboard'
D=$(mktemp -d) && unzip -q "$IPA" -d "$D" && codesign -d --entitlements - "$D/Payload/Runner.app"
```

Dans l'ordre : `Base.lproj` et `fr.lproj`, rien d'autre ; plus de 30 ; **0** ; une ligne ; plus de 0, c'est l'app Pro. *Ces notes étaient
des commentaires dans le bloc jusqu'au 2026-12-04 : le Terminal du Mac (zsh) ne les comprend pas, et l'apostrophe de « rien
d'autre » arrêtait la suite sans rien dire.*

*Ajouté le 2026-10-05 — la voie compagnon, vérifiée dans le binaire*
([pro-companion-path.md](pro-companion-path.md) §8, qui explique la liste, les
trois encodages et ce qui n'y figure pas exprès). Aucune phrase retirée ne doit
y être, et chaque nouvelle phrase doit y être : ces témoins prouvent que le
fichier contient bien le texte de l'app.

```bash
unzip -p "$IPA" Payload/Runner.app/Frameworks/App.framework/App | python3 -c '
import sys
b = sys.stdin.buffer.read()
def n(p):
    found = set()
    for e in ("utf-8", "utf-16-le", "latin-1"):
        try: found.add(p.encode(e))
        except UnicodeEncodeError: pass
    return sum(b.count(x) for x in found)
gone = ["Choisir mon offre", "Changer d’offre", "Choisissez votre offre", "mois offerts", "Tarif personnalisé", "Réactivez votre offre", "Activez votre offre", "Passez à l’offre", "activer votre offre", "se gère depuis votre espace", "Le changement d’offre", "Votre salon reste gratuit", "Chaque salon a sa propre offre", "Contactez-nous", "Paiement à jour", "Choix impossible", "/mois", "Sur devis", "Nous contacter", "FCFA par mois", "Abonnement Mensuel", "3,500"]
new = ["Pas encore d’offre active", "Votre offre démarre à la mise en ligne", "Période de grâce jusqu’au", "La mise en ligne est indisponible", "Compte de démonstration — cette action est désactivée.", "Vous pourrez inviter votre équipe", "Les invitations sont indisponibles", "L’ajout de salons", "Nombre maximal de salons atteint."]
bad = [p for p in gone if n(p)] + [p for p in new if not n(p)]
print("ÉCHEC :", bad) if bad else print("OK :", len(gone), "phrases à 0,", len(new), "témoins présents")
'
```

Le script a été vérifié le 2026-10-05 sur le binaire du build non signé de
18:03 : il affiche `OK`. Il a aussi été vu échouer dans les deux sens : avec
« Changer d’offre » ajouté en UTF-16, puis sur un fichier tronqué où les
témoins manquent.

*Ajouté le 2026-11-03 — la connexion seule, vérifiée dans le binaire*
([app-review-round-2.md](app-review-round-2.md) §6, BACKLOG B0.11, B0.16). **La liste
de B0.11 ne figurait pas ici, et elle attendait le lien** : le relevé du 698 (§11.5)
exigeait « S’inscrire sur myweli.com » et `/pro/inscription` **présents**. Ils passent
du côté des phrases à 0. Les cinq chemins que l'app ouvre sont des témoins : si l'un
manque, c'est le fichier qui n'est pas le bon.

```bash
unzip -p "$IPA" Payload/Runner.app/Frameworks/App.framework/App | python3 -c '
import re, sys
b = sys.stdin.buffer.read()
def n(p):
    found = set()
    for e in ("utf-8", "utf-16-le", "latin-1"):
        try: found.add(p.encode(e))
        except UnicodeEncodeError: pass
    return sum(b.count(x) for x in found)
gone_b011 = ["Inscription Pro", "S’inscrire avec", "Ajouter un salon", "Inscrivez-vous", "Créez votre compte", "Compte introuvable. Créez"]
gone_round2 = ["S’inscrire sur myweli.com", "S’inscrire", "S\x27inscrire", "Pas encore de compte", "/pro/inscription", "/pro/connexion", "/pro/salons/nouveau", "/professionnels"]
gone_android_signup = ["Créer le compte de mon salon", "Créer mon compte", "Votre identité de connexion", "Elle vous servira à vous connecter à votre espace pro.", "Utiliser une autre adresse", "Nom de l’entreprise", "Type d’entreprise", "Salon de beauté", "Institut de manucure", "Téléphone du salon", "Commune (optionnel)", "Ex : Salon de Beauté Marie", "Le numéro que vos clients appellent.", "Rue, quartier, repère", "120 caractères au plus.", "Choisissez le type d’entreprise.", "Vous aviez déjà un compte MyWeli Pro", "Cette adresse a reçu une invitation.", "Créer plutôt mon propre salon", "Ce code n’est plus valable.", "Vérifiez les informations du salon", "Un compte existe déjà pour cette identité.", "Choisissez une commune dans la liste.", "En créant votre compte professionnel", "/pro/register", "/auth/provider/register"]
witnesses_round2 = ["Aucun compte MyWeli Pro n’est associé à cette adresse", "/politique-confidentialite", "/cgu", "/mentions-legales", "/suppression-compte", "/support"]
pages = {m.decode() for m in re.findall(rb"https://myweli\.com[/a-z-]*", b)}
bad = [p for p in gone_b011 + gone_round2 + gone_android_signup if n(p)] + ["manque : " + p for p in witnesses_round2 if not n(p)]
bad += ["page de trop : " + p for p in sorted(pages - {"https://myweli.com" + w for w in witnesses_round2 if w.startswith("/")})]
print("ÉCHEC :", bad) if bad else print("OK :", len(gone_b011) + len(gone_round2) + len(gone_android_signup), "phrases à 0,", len(witnesses_round2), "témoins présents")
'
```

Vérifié le 2026-11-03, avec ses deux sens :

- **`OK`** sur le binaire d'un build **non signé** de la branche de la reprise : `flutter build ios --release
  --no-codesign --flavor pro`, avec les *defines* de l'API, `--obfuscate`, depuis une copie privée de
  `0e9d52a4` ; rien de signé ni d'envoyé. Le script de la voie compagnon y affiche aussi `OK`. `myweli.com`
  y paraît sept fois : les cinq pages, une fois chacune, et l'API deux fois.
- **`ÉCHEC`** sur le binaire du 587, le seul resté sur ce Mac (le 698 n'y est plus) : les six phrases de
  B0.11, « S’inscrire », « Pas encore de compte », et la phrase sans compte qui manque.
- **`ÉCHEC`** sur des fichiers écrits exprès : le lien en UTF-16, `/pro/inscription`, l'apostrophe droite, une
  sixième page du site, et un fichier tronqué où les témoins manquent.
- **Après la revue du 2026-11-03**, `/pro/salons/nouveau` rejoint la liste : c'est la page qui crée un salon, et un
  lien vers elle, résolu depuis `AppConfig.supportUrl`, passait les tests et ce script. Lu sur un instantané AOT
  *product* de `main_pro.dart`, pas sur un build iOS : `OK : 14 phrases à 0, 6 témoins présents` sur la branche, et
  `ÉCHEC : ['/pro/salons/nouveau']` quand ce lien y est compilé.

*Ajouté le 2026-11-18 — l'inscription Android, absente du binaire iOS*
([pro-android-signup.md](pro-android-signup.md) §2.6, §8.3 ; B0.17 PR B). L'app Android inscrit de
nouveau les salons ; l'app iOS ne doit rien en porter. `gone_android_signup` en est la liste : les 24
phrases que seul le code Android dit, puis `/pro/register` et `/auth/provider/register`. Le premier
chemin vit dans le code Android ; le second est l'appel d'inscription du service partagé, que le code de
l'app iOS contient sans jamais l'appeler, et que seul le binaire peut montrer retiré. Le compte attendu
passe donc de **14 à 40 phrases à 0** ; les builds jusqu'au 781 (avant B0.17) ont été lus avec l'ancienne
liste. `mobile/test/support/android_sign_up_copy.dart` tient la même liste pour les tests du code
(`app_review_notes_test` vérifie que les deux sont égales).

**Ce n'était pas l'IPA signée. La lecture qui compte est faite, le 2026-11-03, sur l'IPA du build 719**
(§11.5), depuis `713114a5` : **0.0.1 (719)**, `com.myweli.pro`, `CFBundleName` `MyWeli Pro`, `UIDeviceFamily`
`[1]`, `CFBundleLocalizations` `[fr]`, `CFBundleDevelopmentRegion` `fr`, `Base.lproj` et `fr.lproj` seuls,
portrait seul sur iPhone, `ITSAppUsesNonExemptEncryption` `false`, DK **0**, 35 manifestes de
confidentialité, celui de `file_picker` présent, voie compagnon `OK : 22 phrases à 0, 9 témoins présents`,
connexion seule `OK : 14 phrases à 0, 6 témoins présents`, droits `aps-environment` production,
`applesignin` `Default`, `get-task-allow` `false`, `beta-reports-active` `true`. La clé d'app CARTO une
occurrence et le DSN Sentry mobile deux, comparés sans les afficher.

| Attendu | Valeur |
|---|---|
| `CFBundleIdentifier` | `com.myweli.pro` |
| `CFBundleName` | `MyWeli Pro` |
| `CFBundleShortVersionString` / `CFBundleVersion` | **`0.0.1`** (depuis le build 569 ; `1.0.0` jusqu'au 565) / **≥ 581** |
| `UIDeviceFamily` | **`[1]`** |
| `CFBundleLocalizations` | **`[fr]`** |
| `CFBundleDevelopmentRegion` | **`fr`** (depuis le build 579 ; `en` jusqu'au 577) |
| dossiers de langue à la racine de `Runner.app` | **`Base.lproj` et `fr.lproj`**, aucun autre |
| `UISupportedInterfaceOrientations` (la clé iPhone, sans `~ipad`) | **`[UIInterfaceOrientationPortrait]`** |
| `NSLocationWhenInUseUsageDescription` | « MyWeli Pro utilise votre position pour placer votre salon sur la carte et trouver votre commune. » |
| caméra / photos | les deux textes Pro du §1.3 |
| `ITSAppUsesNonExemptEncryption` | `false` |
| DK… | **0** occurrence |
| phrases de la voie compagnon | `OK : 22 phrases à 0, 9 témoins présents` |
| phrases de la connexion seule (2026-11-03 ; avec l'inscription Android, 2026-11-18) | `OK : 40 phrases à 0, 6 témoins présents` (14 jusqu'au build 781) |
| droits (entitlements) | `aps-environment = production`, `com.apple.developer.applesignin`, `get-task-allow = false`, `beta-reports-active = true` |

Un seul écart : on ne l'envoie pas.

### 11.4 L'identifiant d'envoi (une fois)

L'audit avait classé « aucun identifiant d'envoi sur ce Mac » en bloquant ;
**réfuté** : le compte Apple connecté dans Xcode peut envoyer. On retient
pourtant une clé d'API, qui n'oblige pas à passer par Xcode :

1. App Store Connect → Utilisateurs et accès → Intégrations → **App Store
   Connect API**. Si c'est la première fois, l'**Account Holder** clique
   « Demander l'accès ».
2. **Clés d'équipe** → Générer une clé, accès **App Manager**. Noter le **Key
   ID** et l'**Issuer ID** (en haut de la page). Télécharger
   `AuthKey_<KEY_ID>.p8` — **téléchargeable une seule fois**.
3. Ranger, jamais dans le repo :

```bash
mkdir -p ~/.appstoreconnect/private_keys
mv ~/Downloads/AuthKey_<KEY_ID>.p8 ~/.appstoreconnect/private_keys/
chmod 600 ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8
```

Le `.p8` déjà présent dans `~/Downloads` (2026-08-06) est, selon toute
vraisemblance, la **clé APNs** créée pour Firebase, pas une clé d'API App Store
Connect (INFERRED) : ne pas l'utiliser ici ; le ranger ailleurs en `chmod 600`.

### 11.5 Valider, envoyer, suivre

*Ajouté le 2026-12-15 ([store-build-sentry.md](store-build-sentry.md)) :*
`release_build.sh` se lance avec
`SENTRY_CLI=~/.local/sentry-cli/node_modules/@sentry/cli-darwin/bin/sentry-cli`.
Il écrit la table d'obfuscation Dart. Avant la validation, il refuse l'IPA
(renommée `.refused`) si la table manque, est mal formée ou se trouve dans
l'IPA, ou si l'archive n'a pas le dSYM d'`App`. Il imprime ensuite l'envoi de
la table pour ce dSYM, et un `set-commits` qui part du précédent tag
`store/ios/<saveur>/*`. Une fois l'envoi accepté, le `git tag` et le
`git push` imprimés l'enregistrent, sur le oui du propriétaire.

*Depuis B9.2, la validation est faite par `release_build.sh`, et la commande
d'envoi n'est imprimée qu'après elle.* À la main, pour mémoire :

```bash
cd "/Users/sadreddinedaher/beauty app/mobile"
xcrun altool --validate-app build/ios/ipa/MyWeli-pro.ipa --api-key <KEY_ID> --api-issuer <ISSUER_ID>
xcrun altool --upload-package build/ios/ipa/MyWeli-pro.ipa --api-key <KEY_ID> --api-issuer <ISSUER_ID> --wait --show-progress
xcrun altool --build-status --delivery-id <DELIVERY_UUID_IMPRIMÉ_PAR_L_ENVOI> \
  --api-key <KEY_ID> --api-issuer <ISSUER_ID>
```

**Une fois le build traité, lire la langue qu'Apple y a vue** — c'est la
ligne « Langues » de la fiche, et rien de local ne la montre :
`GET /v1/builds/<id>?include=buildBundles`, attribut `locales`. Attendu :
**`["fr"]`**. Les builds 569 et 577 donnent `["en"]`
([ios-language-and-orientation.md](ios-language-and-orientation.md) §8.3). Une
autre valeur : on ne soumet pas ce build. **Le build 579 donne `["fr"]`** (lu
le 2026-10-13, et le 577 relu au même moment : `["en"]`).

*Corrigé le 2026-10-09 :* `--build-status` exige `--delivery-id` (ou
`--bundle-short-version-string` avec `--apple-id`/`--bundle-version`) ; la
forme précédente échouait (`Expected delivery ID argument is missing`). Clé
d'API créée le 2026-10-09 : équipe, rôle **App Manager**, nom
`myweli-ci-upload`, Key ID `SRP86N339X`, Issuer ID
`c83c2a4a-ebe8-43df-879c-c31bffbe692b` (identifiants, pas des secrets — le
`.p8` reste dans `~/.appstoreconnect/private_keys/`). Build 551 : validé,
envoyé (delivery `b953e22a-f2c3-41be-8570-25ec41a62524`), traité `VALID` en
deux minutes — puis l'e-mail **ITMS-90683** (texte « Always » manquant, voir
§1) : corrigé, build suivant. **Build 555** (#559, le texte « Always » par
saveur) : IPA relue au §11.3 (la clé
`NSLocationAlwaysAndWhenInUseUsageDescription` présente), validé, envoyé le
2026-10-10 (delivery `47f7ae26-c09c-430c-8c64-cba9af151085`), traité
`VALID`, conformité export déjà répondue (`usesNonExemptEncryption` faux).
~~C'est le build à soumettre~~ — remplacé par le 560 (ci-dessous) ; le 551
reste dans TestFlight, jamais soumis.

**Build 560** (2026-10-12, depuis `main` après #562–#567 ; le numéro compte les
commits, d'où 560 et non 556) : la carte (clé CARTO, #563), l'animation
d'ouverture « MyWeli Pro » (#564), la photo de couverture du salon (#565) et
la correction des déconnexions au redémarrage (#562). IPA relue au §11.3 :
1.0.0 (560), iPhone seul, `fr`, les textes de position dont « Always »,
entitlements de production, l'asset `myweli_loader_mixed_pro.json` présent,
35 manifestes de confidentialité ; la **clé d'app CARTO est dans le binaire**
(une occurrence dans `App.framework/App`, comparée sans l'afficher), la clé
web n'y est pas, un témoin inventé non plus. Validé, envoyé, traité `VALID`
(build `d7279396-17f1-402b-b76c-566cd3a7c4fa`), archive rangée en
`Runner-pro-560.xcarchive`. ~~C'est le build à soumettre~~ — remplacé par le
565 (ci-dessous) après les retours du propriétaire sur l'iPhone : l'animation
se fermait avant la fin, et la page salon n'avait pas de carte.

**Build 565** (2026-10-12 au soir, depuis `main` à `75503243`, après #569 et
#570) : l'animation d'ouverture joue **un tour complet du logo** puis marque
une pause avant l'app (#569), la page salon montre **une carte de
l'adresse** dans « Contact » et « Voir sur la carte » remarche (#570), les
crédits de la carte du profil Pro s'ouvrent en feuille, hors du bouton « Me
localiser ». IPA relue au §11.3 : 1.0.0 (565), `com.myweli.pro`, iPhone seul,
`fr`, les textes de position dont « Always », `ITSAppUsesNonExemptEncryption`
faux, entitlements de production (`aps-environment` production,
`get-task-allow` faux, `beta-reports-active` vrai), l'asset
`myweli_loader_mixed_pro.json` présent, 35 manifestes de confidentialité ; la
clé d'app CARTO dans le binaire (une occurrence, comparée sans l'afficher), la
clé web absente, un témoin absent. `altool --validate-app` réussi, envoyé
(delivery `10b428cf-76e5-4ccd-a805-277e54bb802f`), traité `VALID`, état bêta
`READY_FOR_BETA_TESTING` ; archive rangée en `Runner-pro-565.xcarchive`.
~~C'est le build à soumettre~~ — remplacé par le 569 (ci-dessous).

**Build 569** (2026-10-13, depuis `main` à `79bfcf1f`, après #573, #574 et
#575) — **version 0.0.1** (décision du propriétaire ; 1.0.0 jusqu'au 565) :
« Nouveau » au lieu de « ★ 0.0 · 0 avis » (#573), les quatre défauts
d'affichage vus au tournage — la date « Dernière », le numéro brut,
« Réessayer », les cartes de l'accueil — et « Client sans numéro », sans
interrupteur SMS (#574). Avant l'envoi, une revue contradictoire de tout ce
qui a changé depuis le 565 (quatre relecteurs, un sceptique par domaine, un
critique d'exhaustivité) : **aucun bloquant** ; les défauts confirmés sont
listés pour le build suivant. IPA relue au §11.3 : **0.0.1 (569)**,
`com.myweli.pro`, iPhone seul, `fr`, les textes de position dont « Always »,
`ITSAppUsesNonExemptEncryption` faux, entitlements de production
(`aps-environment` production, `get-task-allow` faux, `beta-reports-active`
vrai, Sign in with Apple), l'asset `myweli_loader_mixed_pro.json` présent, 35
manifestes de confidentialité, la voie compagnon `OK : 22 phrases à 0, 9
témoins présents` ; la clé d'app CARTO dans le binaire (une occurrence,
comparée sans l'afficher), la clé web absente, un témoin inventé absent ;
« Client sans numéro » présent, « (walk-in) » absent. `altool
--validate-app` réussi — **Apple accepte 0.0.1** après des builds 1.0.0, rien
n'ayant été publié —, envoyé, traité `VALID` (build
`cc4f9bf5-471f-4ced-8a77-ad7a02ccb56d`) ; « What to Test » fr-FR repris du
565 ; symboles Dart et natifs relus dans la liste du serveur Sentry ;
archive rangée en `Runner-pro-569.xcarchive`. ~~C'est le build à soumettre~~
— remplacé par le 577 (ci-dessous) ; la page est renommée « 0.0.1 » (§3).

**Build 577** (2026-10-13, depuis `main` à `d2fb12c6`, après #577 à #582) :
les correctifs de [amounts-that-fit.md](amounts-that-fit.md) — un montant ne
se coupe plus au milieu de son nombre (fiche client, accueil, résumé des
visites choisissent leur forme en mesurant), une seule espace avant « FCFA »,
le numéro d'un client sur une ligne, « dernière à l’instant », et côté
client le compte d'avis après un renvoi. Six PR fusionnées une à une, chacune
à jour de `main` et verte ; l'arbre de `main` est identique, à l'octet, à
celui que la CI a testé. IPA relue au §11.3 : **0.0.1 (577)**,
`com.myweli.pro`, iPhone seul, `fr`, textes de position et d'appareil photo,
`ITSAppUsesNonExemptEncryption` faux, entitlements de production, 35
manifestes de confidentialité, voie compagnon `OK : 22 phrases à 0, 9 témoins
présents`, clé d'app CARTO une fois (comparée sans l'afficher), clé web et
témoin inventé absents, « à l’instant » présent, « (walk-in) » absent.
`altool --validate-app` réussi, envoyé, traité `VALID` (build
`c2c7ff22-448f-48a5-9d35-17db8f7e4c82`) ; « What to Test » fr-FR repris du
569 ; symboles Dart et natifs relus dans la liste du serveur Sentry ; archive
rangée en `Runner-pro-577.xcarchive`. ~~C'est le build le plus récent~~ —
remplacé par le 579 (ci-dessous) : trois décisions du §13.1 touchaient le
binaire ou le serveur (la langue lue par App Store Connect, le paysage, la
suppression du compte démo).

**Build 579** (2026-10-13, soir, depuis `main` à `6850fabe`, après #584) : la
langue de développement du projet iOS passe au français, le paquet reçoit un
`fr.lproj`, et l'iPhone ne déclare plus que le portrait
([ios-language-and-orientation.md](ios-language-and-orientation.md)). IPA
relue au §11.3 : **0.0.1 (579)**, `com.myweli.pro`, iPhone seul,
`CFBundleDevelopmentRegion = fr`, `Base.lproj` et `fr.lproj` à la racine et
aucun autre dossier de langue, `UISupportedInterfaceOrientations =
[Portrait]`, `CFBundleLocalizations = [fr]`, les quatre textes de permission
Pro, `ITSAppUsesNonExemptEncryption` faux, entitlements de production
(`aps-environment = production`, Sign in with Apple, `get-task-allow` faux),
35 manifestes de confidentialité, voie compagnon `OK : 22 phrases à 0, 9
témoins présents`, clé d'app CARTO une fois (comparée sans l'afficher), clé
web et témoin inventé absents. `altool --validate-app` réussi, envoyé, traité
`VALID` (build `e2cf7828-c501-469f-8429-2cfa3fc1e656`). **Lu par l'API une
fois traité : `buildBundles.locales = ["fr"]`** — la fiche dira « Langues :
français » ; le 577, relu au même moment, dit toujours `["en"]`. « What to
Test » fr-FR repris du 577 ; « Équipe MyWeli » ne contient plus que le 579 ;
ajouté à « Testeurs externes » et soumis à la revue bêta — disponible
aussitôt (`IN_BETA_TESTING`) ; symboles Dart et dSYM natifs relus dans la
liste du serveur Sentry ; archive rangée en `Runner-pro-579.xcarchive`.
**Rattaché à la version 0.0.1** (relu par l'API). ~~C'est le candidat à la
soumission~~ — remplacé par le 581 (ci-dessous) : le propriétaire a choisi de
corriger d'abord le rafraîchissement de « Ma journée »
([pro-app-preview.md](pro-app-preview.md) §9, décision 2). Le refus de
suppression du compte démo, lui, ne demande pas de build : l'app affiche déjà
la phrase, il ne manque que le serveur
([demo-account-deletion-lock.md](demo-account-deletion-lock.md) — fusionné le
2026-10-13 (#585), **déployé en production le 2026-10-14 et vu répondre dans
l'app** — §8).

**Build 581** (2026-10-14, nuit, depuis `main` à `322bd799`, après #587) :
« Ma journée » affiche un rendez-vous dès qu'il est créé, sans geste
([pro-journal-shows-new-booking.md](pro-journal-shows-new-booking.md)). IPA
relue au §11.3 : **0.0.1 (581)**, `com.myweli.pro`, iPhone seul,
`CFBundleDevelopmentRegion = fr`, `Base.lproj` et `fr.lproj` seuls à la
racine, portrait seul, `CFBundleLocalizations = [fr]`,
`ITSAppUsesNonExemptEncryption` faux, entitlements de production, 35
manifestes de confidentialité, voie compagnon `OK : 22 phrases à 0, 9 témoins
présents`, clé d'app CARTO une fois (comparée sans l'afficher), clé web et
témoin inventé absents. `altool --validate-app` réussi, envoyé, traité `VALID`
(build `d4fb054c-3c3c-424c-86f8-5e069a42b608`) ; **`buildBundles.locales =
["fr"]`**. « What to Test » fr-FR repris du 579 ; « Équipe MyWeli » ne
contient plus que le 581 ; ajouté à « Testeurs externes » et soumis à la revue
bêta — `IN_BETA_TESTING` aussitôt ; symboles Dart et dSYM natifs relus dans la
liste du serveur Sentry ; archive rangée en `Runner-pro-581.xcarchive`.
**Rattaché à la version 0.0.1 à la place du 579** (relu par l'API).

**Le correctif vu fonctionner, sur le simulateur** — pas sur l'IPA, mais sur
un build de débogage du même commit (`322bd799`), contre la production, sur
le salon démo : un rendez-vous créé le samedi 17 depuis une journée vide est
dans « Ma journée » environ 1,25 s après l'appui sur « Créer le
rendez-vous », pendant que le formulaire se retire, sans aucun geste ; la
pastille du jour apparaît avec lui ; « Rendez-vous créé » reste environ
2,8 s ; aucun chargement plein écran. La veille, sur le build précédent, le
même geste laissait la liste inchangée jusqu'au « tirer pour actualiser »
(vu en préparant la journée du film). Il en reste un rendez-vous d'essai,
« Essai Fix », le 17 à 10:00 sur le salon démo — la remise à zéro
hebdomadaire l'effacera.

~~C'est le candidat à la soumission~~ — remplacé par le 587 (ci-dessous).

**Build 587** (2026-10-14, soir, depuis `main` à `e105aabd`, après #592) :
les chiffres de l'accueil disent « Revenus prévus » et l'écran « Revenus »
dit « Total réalisé » sur « Rendez-vous terminés »
([provider-dashboard-stats.md](provider-dashboard-stats.md),
[provider-earnings.md](provider-earnings.md)). IPA relue au §11.3 : **0.0.1
(587)**, français, portrait seul, entitlements de production, 35 manifestes,
voie compagnon `OK`, les trois nouvelles formules présentes dans le binaire
et « encaissés » absent, clé d'app CARTO une fois (comparée sans l'afficher),
clé web absente. *L'étape séparée `altool --validate-app` n'a pas tourné* :
une substitution de processus mal lue a cassé la chaîne de commandes ; l'envoi
a validé lui-même et le traitement a rendu **`VALID`** (build
`0535c30e-33a1-4f3b-9902-e0a9c38ee328`), **`buildBundles.locales = ["fr"]`**.
« What to Test » repris du 581 ; « Équipe MyWeli » ne contient plus que le
587 ; « Testeurs externes » le reçoit (`IN_BETA_TESTING`) ; symboles relus
sur le serveur Sentry ; archive `Runner-pro-587.xcarchive`. **Rattaché à la
version 0.0.1 à la place du 581** (relu par l'API). **C'est le candidat à la
soumission**, sous réserve des vérifications sur l'iPhone (§11.6).
*2026-10-22 : **soumis**, en revue, publication manuelle (BACKLOG B0.1) ;
les vérifications sur l'iPhone restent dues (BACKLOG B0.2).*
***Refusé*** *(revue du 2026-10-19, guideline 3.1.1 : l'inscription
d'entreprises dans l'app) — remplacé par le 698, ci-dessous.*

**Build 698** (2026-10-26, depuis `main` à `54b02dac`, après #711) : la
nouvelle soumission de 0.0.1 après le refus 3.1.1 — l'app Pro connecte les
salons, elle ne les inscrit plus ([pro-app-login-only.md](pro-app-login-only.md),
BACKLOG B0.11) — avec tous les correctifs de l'app depuis le 587 (lots 1 à
9). Construit par `release_build.sh` ; IPA relue au §11.3 : **0.0.1 (698)**,
`com.myweli.pro`, français, portrait seul sur iPhone, aucun
`UIBackgroundModes` (B0.9), entitlements de production, 35 manifestes, voie
compagnon `OK` (22 phrases à 0, 9 témoins), B0.11 `OK` (7 phrases à 0 ;
« S’inscrire sur myweli.com », la phrase « Aucun compte MyWeli Pro… » et
`/pro/inscription` présents). `altool --validate-app` réussi ; envoyé à
13:49 UTC (delivery `5363b385-3659-469d-968c-2421a396a8c7`, qui est aussi
l'identifiant du build), traité **`VALID`** en trois minutes,
**`buildBundles.locales = ["fr"]`**, chiffrement non exempt `false`.
« Équipe MyWeli » ne contient plus que le 698 (le 587 retiré, relu par
l'API), `IN_BETA_TESTING` ; son « What to Test » fr-FR est réécrit —
l'inscription passe par « S’inscrire sur myweli.com », là où celui du 587
disait « Créer un compte ». **Pas** ajouté à « Testeurs externes »
(`READY_FOR_BETA_SUBMISSION`). Symboles et 20 commits sur Sentry (§12) ;
archive `Runner-pro-698.xcarchive`. **C'est le candidat à la soumission**,
après les vérifications sur l'iPhone (§11.6, BACKLOG B0.2) : le rattacher
à la version 0.0.1 à la place du 587, coller les notes du §8, envoyer la
réponse du §13.2, soumettre (étapes du propriétaire, BACKLOG B0.3).
**2026-10-26, soir — resoumis.** Relu par l'API : le 698 est **rattaché à la
version 0.0.1** à la place du 587 (rattaché par l'API sur l'accord du
propriétaire) ; les **notes du §8** (3 853 octets) collées par l'API et
relues à l'identique ; puis **resoumis par le propriétaire à 23:33 UTC** — la
même soumission `45ed9726-1418-435b-b3e2-76726422c5d3` passe de
`UNRESOLVED_ISSUES` à **`WAITING_FOR_REVIEW`**, son élément
`READY_FOR_REVIEW`, la version 0.0.1 `WAITING_FOR_REVIEW` avec le 698,
publication **manuelle**. *Selon le propriétaire, non observable d'ici* :
les vérifications du §11.6 sur le 698, passées avant la soumission, et la
réponse du §13.2 envoyée dans le fil du refus.
***Refusé*** *(revue du 2026-11-03, iPad Air 11 pouces M3, guidelines 2.3.4 et 3.1.1 :
le film cadré, et « S’inscrire sur myweli.com » sur l'écran de connexion) — la reprise
suit.*

**Build 719** (2026-11-03, depuis `main` à `713114a5`, après #731) : le candidat à la nouvelle
soumission de 0.0.1 après le deuxième refus — le lien quitte la connexion, les cinq pages
perdent les liens des salons ([app-review-round-2.md](app-review-round-2.md) §4, §5). Il porte
aussi ce que `main` a reçu depuis le 698 : B9.13 et B9.14 (qui récrivent la connexion, la reprise
de session et la déconnexion, et n'avaient jamais tourné dans un build signé) et B0.14. Construit
à 22:30 UTC par `release_build.sh` ; le numéro est `git rev-list --count HEAD`, lu dans l'IPA. IPA
relue au §11.3, listes du 2026-11-03 comprises : **0.0.1 (719)**, `com.myweli.pro`, iPhone seul,
français, portrait seul sur iPhone, entitlements de production, 35 manifestes, voie compagnon `OK`
(22 phrases à 0, 9 témoins), connexion seule `OK` (14 phrases à 0, 6 témoins), clé d'app CARTO
une fois et DSN Sentry mobile deux fois (comparés sans les afficher). `git diff 54b02dac 713114a5`
sur `mobile/ios`, `mobile/android`, `mobile/pubspec.yaml`, `mobile/pubspec.lock` et `mobile/assets` :
**vide**. `altool --validate-app` réussi ; envoi lancé à 22:38:32 UTC (delivery
`4eb50f72-f6d1-4ca2-ad6a-e5e544fdb25f`, qui est aussi l'identifiant du build), `UPLOAD SUCCEEDED`,
`uploadedDate` 22:47:07 UTC, traité **`VALID`**, **`buildBundles.locales = ["fr"]`**, chiffrement non
exempt `false`. *`altool` a journalisé des connexions refusées par l'API d'Apple (-1004) pendant
l'attente : l'état final est celui lu ensuite par l'API.* « Équipe MyWeli » ne contient plus que le
719 (le 698 retiré), `IN_BETA_TESTING` ; son « What to Test » fr-FR est écrit depuis le bloc
ci-dessous, 1 010 caractères, relu à l'identique. **Pas** ajouté à « Testeurs externes »
(`READY_FOR_BETA_SUBMISSION`). Symboles et release sur Sentry (§12) ; archive
`Runner-pro-719.xcarchive`. **C'est le candidat à la soumission**, après la passe ciblée (§11.6).
*Sur le feu vert du propriétaire, « Merge, build, upload », qui lui a été décrit ainsi : fusionner, lire les
cinq pages en ligne, construire, vérifier dans le build que le lien est parti, envoyer à TestFlight pour la
passe. Les symboles Sentry ont suivi la procédure, par Claude : ce feu vert ne les nommait pas.*
~~**Pas rattaché**~~ **Rattaché le soir même** (204 ; relu : `4eb50f72-f6d1-4ca2-ad6a-e5e544fdb25f`) : la
version 0.0.1 passe de `REJECTED` à `PREPARE_FOR_SUBMISSION`, publication `MANUAL`. La soumission
`45ed9726-1418-435b-b3e2-76726422c5d3` lisait `UNRESOLVED_ISSUES`, son élément `REJECTED`, tel que c'était
alors. Le film, la description, le rattachement et les notes ont suivi le « my
results passed » du propriétaire, après que Claude lui a annoncé qu'il ferait exactement cela si les résultats
passaient (§13.1). **Le 2026-11-04, lu par l'API à 00:18 UTC : `WAITING_FOR_REVIEW`, soumise à 00:02:00 UTC par
un compte utilisateur (§13.1).** **Selon le propriétaire, le 2026-11-04** ([app-review-round-2.md](app-review-round-2.md) §12) : le passage
sur iPad, sur un simulateur et un build de débogage (§11.6) ; Media Manager vu et la réponse (§13.2) envoyée, sans ordre dit avec la soumission. **Aucun
déploiement du backend** (décision 47).

**Le build qui suit le 719 : ce diff ne sera plus vide** (relevé le 2026-11-04, c'est attendu). Depuis
`713114a5`, `main` a reçu les cinq montées de Dependabot réunies en une (`chore/deps-five-mobile-bumps`,
à la place de #692 à #696), puis flutter_local_notifications 22.3.3 (Dependabot a repris #693 pour cette
version, le verrou refait sur Flutter 3.44.9) : `mobile/pubspec.yaml` et `mobile/pubspec.lock` changent,
sept paquets (geolocator 14.1.2, flutter_local_notifications 22.3.3 avec son `_linux` 8.0.2 et son
`_platform_interface` 12.2.0, package_info_plus 10.2.2, app_settings 9.0.1, lottie 3.6.1) ;
`mobile/ios`, `mobile/android` et `mobile/assets` ne changent pas. *Dans le code du paquet, 22.3.3 ne
change que le Java d'Android (l'heure des notifications répétées, au changement d'heure) : aucun fichier
Dart, iOS ou macOS, et l'app ne programme aucune notification.* Si Apple refuse encore, ou pour la
0.0.2, le relevé de ce build-là nomme ces deux fichiers au lieu de « vide », et sa passe ajoute le
regard du §11.6.

**What to Test** (fr-FR, coller tel quel — remplace celui du 698, qui parlait de
l'inscription ; un `PATCH` si le texte existe déjà à la création du build) :

```text
Ce build remplace le 698 pour la revue de la 0.0.1. L'écran de connexion ne propose plus que de se connecter : Google, Apple ou e-mail.

À vérifier sur ce build, contre la production, dans cet ordre :
1. Le compte démo, exactement comme le disent les notes de revue : on arrive sur « Maison Nala ».
2. L'écran de connexion et l'étape du code ne portent aucun lien. Une adresse sans compte, qui reçoit vraiment le code, lit « Aucun compte MyWeli Pro n’est associé à cette adresse », sans bouton ajouté.
3. Fermer l'app, attendre plus de 15 minutes, la rouvrir : toujours connecté, et tout se charge. Puis la laisser en arrière-plan plus de 15 minutes, revenir et ouvrir « Clients » : toujours connecté, et la liste se charge.
4. Fermer l'app et la rouvrir : toujours connecté. Se déconnecter : retour à la connexion. Rouvrir : toujours déconnecté. Se reconnecter : « Maison Nala » se recharge.
5. Une fois sur iPad, en mode compatibilité iPhone : les points 1 et 2, et toucher une fois « Continuer avec Apple ».
```

*Écrit dans App Store Connect pour le 719 le 2026-11-03 (1 010 caractères), relu à l'identique : ce
bloc reste tel quel. Ce que le propriétaire ajoute à la passe est au §11.6, hors de ce bloc.*

**Build 781** (2026-11-14, depuis `main` à `29daa5ed`, la montée #797) — **version 0.0.2** (décisions
111, 119 et 134 : la 0.0.1 est publiée, et Apple ne prend plus de build d'une version publiée). Il porte
ce que `main` a reçu depuis le 719, dont l'app Pro de B0.18 (#792), Flutter 3.47.9 (#758) et l'ajout de
plusieurs photos à la fois (#786). Construit vers 19 h 13 UTC par `release_build.sh` dans la copie
principale, propre et à `origin/main` ; le numéro est `git rev-list --count HEAD`, lu dans l'IPA. IPA
relue au §11.3 avec les commandes de ce paragraphe, d'abord rejouées sur le 719 (mêmes résultats que le
2026-11-03) : **0.0.2 (781)**, `com.myweli.pro` ; l'`Info.plist` ne diffère du 719 que par
`CFBundleShortVersionString` et `CFBundleVersion` ; `Base` et `fr` seuls ; 35 manifestes ;
DKImagePickerController 0 ; entitlements de production (`aps-environment` production, Sign in with
Apple, `get-task-allow` faux, `beta-reports-active` vrai) ; voie compagnon `OK` (22 phrases à 0,
9 témoins), connexion seule `OK` (14 phrases à 0, 6 témoins) ; « Demander la mise en ligne » et « En
cours de validation » présents, « Mettre mon profil en ligne » aussi, voulu (l'app ne le montre qu'avec
un serveur d'avant B0.18 ; la production a B0.18 depuis le 13 novembre) ; `/pro/register` et
`/auth/provider/register` absents ; clé d'app CARTO une fois et DSN Sentry mobile deux fois (comparés
sans les afficher), comme le 719. Le moteur de `Flutter.framework` est `89c39edfdfae`, celui de 3.47.9
(le 719 : `5a2a6a42cce6`), `MinimumOSVersion` 15.0 (le 719 : 13.0). `git diff 713114a5 29daa5ed` sur
`mobile/ios`, `mobile/android`, `mobile/pubspec.yaml`, `mobile/pubspec.lock` et `mobile/assets` : **six
fichiers, pas vide**, comme annoncé ci-dessus — `pubspec.yaml` (la version, Flutter
`>=3.47.9 <3.48.0`, geolocator 14.1.2, lottie 3.8.2, cupertino_icons 2.0.0, firebase_core 4.15.2,
firebase_messaging 16.7.1, flutter_local_notifications 22.3.3, app_settings 9.0.1, package_info_plus
10.2.2), `pubspec.lock`, le `Podfile` (un commentaire), le `Podfile.lock` et les deux
`Package.resolved` ; `mobile/android` et `mobile/assets` inchangés. `altool --validate-app` : « VERIFY
SUCCEEDED with no errors », donc pas d'ITMS-90208 (O2 de
[mobile-flutter-3.47-upgrade.md](mobile-flutter-3.47-upgrade.md)). IPA de 27 700 855 octets, archive
`Runner-pro-781.xcarchive`. ~~**Pas envoyé**~~ *(envoyé le 2026-11-17 : le paragraphe suivant)* : l'envoi à App Store Connect, puis les symboles et la
release Sentry (§12), attendent le oui du propriétaire ; la soumission aussi, avec les deux questions
de classification par âge, la déclaration « Search History », les « Nouveautés » et le « What to Test ».
La passe du §11.6 sur ce build est aussi la première de Flutter 3.47.9 sur un appareil.

**Le 781 envoyé, le 2026-11-17**, sur le « Yes, upload build 781 » du propriétaire : delivery
`49d2d967-39b6-4b6e-9ac3-51e32f9a4ee6`, qui est aussi l'identifiant du build, `uploadedDate` 23:06:55 UTC.
Relu par l'API : traité **`VALID`**, **`buildBundles.locales = ["fr"]`**, chiffrement non exempt `false`,
iOS 15.0 au minimum. *`altool` a journalisé des connexions refusées (-1004) pendant l'attente, comme pour
le 719 : l'état final est celui lu ensuite par l'API.* Sentry (§12) : les symboles qui manquaient,
envoyés ; le serveur liste les cinq identifiants de débogage iOS (App, Runner, Flutter, add_2_calendar,
objective_c) ; la release `com.myweli.pro@0.0.2+781`, créée avec ses commits jusqu'à `29daa5ed`. Puis, sur
le « Yes, as written » du propriétaire : le « What to Test » fr-FR écrit depuis le bloc ci-dessous
(2 708 caractères), relu à l'identique ; « Équipe MyWeli » ne contient plus que le 781 (le 719 retiré),
`IN_BETA_TESTING` ; **pas** ajouté à « Testeurs externes » (`READY_FOR_BETA_SUBMISSION`). **Pas soumis** :
la passe du §11.6 sur un iPhone d'abord (le propriétaire : « later »), puis les deux questions de
classification par âge, la déclaration « Search History » et les « Nouveautés ». *2026-11-20 : et la
description du §4, qui gagne le bloc « POUR VOTRE MÉTIER » (décision 152).*

**What to Test du 781** (fr-FR, approuvé par le propriétaire le 2026-11-17 ; remplace celui du 719) :

```text
Ce build est la 0.0.2 (781), sur Flutter 3.47.9. Profil → « À propos » : « Version 0.0.2 (781) ». Contre la production, dans cet ordre.

Nouveau dans la 0.0.2
1. Ouverture : « MyWeli Pro », un tour complet du logo, puis l’app. Le chargeur (listes, tirer pour actualiser) joue sans saut.
2. VoiceOver : le titre de chaque écran est annoncé comme en-tête.
3. Compte neuf : sur myweli.com/pro/inscription, s’inscrire avec Apple (« Masquer mon adresse e-mail »), puis « Continuer avec Apple » dans l’app → « Accueil ». Remplir la fiche, le point sur la carte, 3 prestations, les horaires. « Acompte & annulation » : activer, enregistrer, puis désactiver, enregistrer.
4. Galerie : Photos du salon → « Ajouter » → « Galerie » → 4 photos d’un coup : « Envoi 2 sur 4… », puis « 4 photos ajoutées. ».
5. KYC : Profil → « Vérification » → une image, puis un PDF.
6. « Demander la mise en ligne » : « Demande envoyée. Nous vous préviendrons de la décision. », puis « En cours de validation » et « Demande envoyée le … ». Le salon reste un brouillon ; « Mon abonnement » : « Pas encore d’offre active ».
7. Console, « Salons à valider » : refuser avec « Salon de test ». Sur l’iPhone, la notification « Mise en ligne de … refusée » ; dans l’app, « Mise en ligne refusée », « Ce salon est un salon de test : il ne sera pas mis en ligne. », et plus de bouton. Un e-mail de MyWeli arrive aussi, par l’adresse masquée.
8. Supprimer ce compte : Profil → « Supprimer mon compte » → SUPPRIMER.

Compte démo
9. Le bouton de mise en ligne porte l’état du salon (aucun s’il est en ligne). Équipe → « Inviter un membre » → « Envoyer l’invitation » : « Compte de démonstration — cette action est désactivée. »
10. Push, l’app fermée : réserver chez « Maison Nala » sur myweli.com avec un compte client ; toucher la notification ouvre le rendez-vous. Puis annuler la réservation.
11. Tourner le téléphone : l’app reste en portrait.
12. Un numéro de 9 chiffres (par ex. un nouveau client) : « Le numéro doit comporter 10 chiffres après +225. » ; 10 chiffres passent.
13. En mode avion : « Exporter mes données » s’arrête sur « Export interrompu… » ; « Tout marquer comme lu » : les notifications redeviennent non lues, « Pas de connexion. Réessayez. ».
14. Lancer l’app en mode avion : « Chargement impossible », puis réessayer avec le réseau.
15. Clients → un client → « Appeler », et « Aperçu de ma page » → « Appeler » : l’appel s’ouvre.
16. Comme sur le 698 : rester connecté plus de 15 min, les alertes de position et de photos, les cartes, « Ma journée », la fiche client.
17. Changer de salon hors ligne puis en ligne, retirer puis réinviter un membre : il faut deux salons et une équipe en ligne ; sinon, noter « non testé ».
```

*Écrit dans App Store Connect pour le 781 le 2026-11-17 (2 708 caractères), relu à l'identique.*

*2026-12-25 : le point 10 est impossible tel quel, comme le point 8 du 960 (plus bas).*

**Build 960** (2026-12-18, depuis `main` à `c3b7d1c3`, après #987), sur le « do ios and android » du
propriétaire — **version 0.0.2**, le même commit que l'Android 960 du test interne. Premier build iPhone
depuis le 781 : il porte les trois corrections des testeurs ([tester-findings-fixes.md](tester-findings-fixes.md))
et tout ce que `main` a reçu entre les deux. Construit avec `SENTRY_CLI`
([store-build-sentry.md](store-build-sentry.md)). IPA de 28 624 662 octets, archive
`Runner-pro-960.xcarchive`, relue au §11.3 : **0.0.2 (960)**, `com.myweli.pro`, iPhone seul, `fr` seul,
portrait ; 35 manifestes ; DKImagePickerController 0 ; entitlements de production ; voie compagnon `OK`
(22 phrases à 0, 9 témoins), connexion seule `OK` (40 phrases à 0, 6 témoins) ; clé CARTO une fois, DSN
Sentry deux fois, sans les afficher. `altool --validate-app` : « VERIFY SUCCEEDED ». **Envoyé** : reçu à
12:59:53 UTC, build `532a5e4a-5840-4eb8-8940-57b55d0fb3d2`, relu par l'API : **`VALID`**, `locales = ["fr"]`,
chiffrement non exempt `false`. Sentry : les cinq identifiants de débogage iOS et la carte des noms listés
par le serveur ; les commits depuis le 781, dont Sentry garde les 100 plus récents sur 179. Étiquette
`store/ios/pro/960` poussée et relue. Puis, sur le « Yes, as written » du propriétaire : le « What to Test »
ci-dessous écrit et relu à l'identique ; le 960 ajouté à « Équipe MyWeli », où le 781 reste ;
`IN_BETA_TESTING`. **Rien n'est envoyé à la revue d'Apple.** Reste au propriétaire : la passe sur un iPhone.

**What to Test du 960** (fr-FR, approuvé par le propriétaire le 2026-12-18) :

```text
Ce build est la 0.0.2 (960), le même code que l’Android 960 du test interne. Profil → « À propos » : « Version 0.0.2 (960) ». Contre la production, avec le compte démo, dans cet ordre.

Nouveau depuis le 781
1. Accueil → « Revenus » : « Jour », « Mois », « Année », « Période précédente » et « Période suivante », « Comparer à », le panier moyen et les rendez-vous terminés. Toucher un collaborateur, une prestation ou un canal ouvre son détail.
2. Un numéro de téléphone (Clients → nouveau client) : une lettre ne s’écrit pas ; coller « +225 07 07 12 34 56 » garde les chiffres ; 9 chiffres → « Le numéro doit comporter 10 chiffres après +225. ».
3. Profil du salon → « Rechercher une commune » : la liste reste au-dessus du clavier.
4. Profil → « À propos » → « Politique de confidentialité », puis « Conditions d’utilisation » : la page s’ouvre par-dessus l’app ; « OK » ramène à l’écran tel qu’il était.
5. VoiceOver : chaque bouton dit son nom, y compris ceux qui n’ont qu’une icône.
6. Un client au nom long : son nom n’est jamais coupé dans la liste des clients, sa fiche et le journal du jour.
7. Profil → « Déconnexion », puis se reconnecter avec le compte démo.

Avec un compte client
8. Réserver chez « Maison Nala » sur myweli.com avec un compte client : la notification arrive. Dans le rendez-vous, la carte « Numéro du compte client » : « Appeler » ouvre l’appel, « WhatsApp » ouvre la conversation. Puis annuler la réservation.

Comme sur le 781
9. Tourner le téléphone : l’app reste en portrait. Lancer l’app en mode avion : « Chargement impossible », puis réessayer avec le réseau.
```

*Écrit dans App Store Connect pour le 960 le 2026-12-18 (1 598 caractères), relu à l'identique.*

**Le point 8 ne peut pas se faire (trouvé le 2026-12-22, pendant la passe).** « Maison Nala » est le salon
de démonstration : un brouillon pour toujours, dont le serveur refuse la mise en ligne
([backend-demo-review-account.md](backend-demo-review-account.md)). Sa page sur myweli.com répond 404, donc
personne ne peut y réserver. Le texte ci-dessus reste celui que TestFlight affiche : le changer là-bas se fait
sur le oui du propriétaire. **Pour le prochain build**, écrire à la place : « Dans un rendez-vous du compte
démo : « Appeler » ouvre l'appel, « WhatsApp » ouvre la conversation. » L'arrivée d'une notification et la
carte « Numéro du compte client » demandent un salon public : à essayer sur le premier.

**La passe sur l'iPhone, le 2026-12-22** (rapportée par le propriétaire) : les points 1 à 9 vont bien, le 8
remplacé comme ci-dessus. Au point 9, sans réseau, « Réessayer » montrait le squelette très longtemps :
[network-time-limits.md](network-time-limits.md) ; le prochain build le corrige.

*Un envoi peut sembler fait sans l'être* : la validation crée déjà un
enregistrement d'envoi, qui reste `AWAITING_UPLOAD` tant que rien n'est
parti, et la liste des builds reste vide jusque-là. C'est
`GET /v1/apps/<id>/buildUploads` qui le dit (`state`), et
`~/Library/Logs/ContentDelivery/com.apple.itunes.altool/` qui montre ce que
l'`altool` local a fait (`validateApp` ou un envoi).

Syntaxe relue dans l'aide de l'`altool` local (version 27.0.5) :
`--upload-package` est la forme de ses exemples ; `--upload-app -f` existe
encore. **Repli** : l'app **Transporter** (Mac App Store), connexion avec le
compte Apple, glisser l'IPA, « Livrer ». Le traitement prend en général moins
de 24 h ; au-delà, Apple indique un problème. Un e-mail arrive à la fin.

### 11.6 TestFlight interne, puis l'appareil

App Store Connect → l'app → **TestFlight** : le build apparaît, conformité
export déjà répondue. Créer un **groupe interne** (jusqu'à 100 utilisateurs
App Store Connect, **sans revue**), s'y ajouter, installer via l'app
TestFlight sur un iPhone réglé en français. Les builds expirent au bout de 90
jours.

**La passe ciblée — pour le build de la reprise (décision 5 du 2026-11-03).** Elle
remplace, **pour ce build seulement**, la liste plus bas et celle d'après le 587
(BACKLOG B0.2), qui restent dues pour la 0.0.2. Sur le build qui part en revue (le **719**, §11.5), installé
par TestFlight sur un vrai iPhone, contre la production. Profil → « À propos » doit afficher
« Version 0.0.1 (<BUILD>) », ici 719. Pourquoi ces cinq-là :
[app-review-round-2.md](app-review-round-2.md) §11. Le propriétaire rapporte les résultats, et ils sont
datés ici : rien dans ce dépôt n'observe un appareil.

**Résultats du 2026-11-03, selon le propriétaire** : « my results passed », sur son iPhone, build signé
719. C'est un rapport d'ensemble, non détaillé : les cases 1 à 4 ne sont donc pas cochées une à une, comme pour
le 698 plus bas. « Continuer avec Apple » sur cet iPhone a affiché « Aucun compte MyWeli Pro… ». Son point 5 a
tourné sur un iPhone, pas sur un iPad : la case 5 reste non cochée (le relevé suit la liste). *2026-11-04 : cochée, avec sa limite, pour le passage sur simulateur ; le relevé suit la liste.*

- [ ] **1 · La connexion démo, exactement comme les notes le disent** (§8) : sur « Espace
      Pro », `revue@myweli.test` dans « Votre e-mail », « Continuer avec e-mail », le code
      dans « Code à 6 chiffres », « Se connecter ». L'app ouvre « Maison Nala ».
- [ ] **2 · Aucun lien sur la connexion** : ni sur la première étape, ni sur celle du code. Avec
      une adresse sans compte **qui reçoit vraiment le code** (la phrase n'arrive qu'une fois le
      code vérifié), ou une identité Google ou Apple sans compte : la phrase « Aucun compte
      MyWeli Pro n’est associé à cette adresse. … », et rien de plus à toucher que les
      commandes de l'étape.
- [ ] **3 · Une session laissée plus de 15 minutes, à froid puis à chaud** (la vie du jeton
      d'accès, `backend/lib/src/auth/tokens.dart:16`). **Deux attentes, pas une** : le jeton ne se
      rafraîchit qu'à la première requête refusée (`RefreshingHttpClient.send`), donc chaque passage
      consomme l'expiration dont l'autre a besoin.
      - **À froid** (décision 78) : tuer l'app, attendre plus de 15 minutes, la rouvrir. « Maison
        Nala » s'ouvre, connecté, et se charge. C'est le démarrage qui lance plusieurs requêtes à la
        fois : la course vue en production le 2026-10-11.
      - **À chaud** : la laisser en arrière-plan plus de 15 minutes, revenir, ouvrir « Clients »
        depuis « Accueil ». La liste se charge, toujours connecté. Ce geste compte : le seul retour
        dans l'app n'envoie aucune requête au serveur, et ne prouverait rien.

      Ce que ce point prouve : le rafraîchissement silencieux après expiration, dans un build
      signé. `main_pro.dart` ne monte pas l'`AuthProvider` du client. De B9.13, il atteint
      `RefreshingHttpClient` et `AccountScope`, `notifications_provider.dart` et
      `provider_provider.dart` (tous deux montés par `main_pro.dart`), `api_auth_service.dart` et
      `session_ended_notice.dart`. *Corrigé le 2026-11-03 : cette phrase disait « que le code
      partagé (`RefreshingHttpClient`, `AccountScope`) », trop étroit.*
- [ ] **4 · Redémarrage, déconnexion, reconnexion** : tuer l'app et la rouvrir : la session est
      restaurée. Se déconnecter : l'écran de connexion. Rouvrir : toujours déconnecté. Se
      reconnecter : « Maison Nala » se recharge (décision 78 : l'entrée dans une session après
      une sortie, dans le même processus, n'était pas jouée).
- [x] **5 · Un passage sur iPad**, puisque les deux refus nomment un iPad Air : les points 1
      et 2, en mode de compatibilité iPhone, et toucher une fois « Continuer avec Apple »
      (décision 78 ; le B0.1 note qu'un appareil, très probablement celui d'Apple, y a eu l'erreur
      1000 sur le 698, et le B0.14 change cette phrase). Noter ce qui vient : une connexion, « Aucun
      compte MyWeli Pro… », ou « Connexion Apple impossible sur cet appareil. Vérifiez dans Réglages
      qu’un compte Apple est connecté, puis réessayez. » Annuler la feuille d'Apple n'affiche rien, et
      c'est normal : aller au bout. **Sur un simulateur si le propriétaire n'a pas
      d'iPad** : l'IPA et TestFlight ne s'y installent pas, c'est donc un build de débogage
      contre la production, la commande des captures. Le propriétaire le lance depuis
      `mobile/`, ou le demande à Claude, sur un simulateur iPad :

      ```bash
      flutter run --flavor pro -t lib/main_pro.dart -d "<le simulateur iPad>" \
        --dart-define=USE_API_BACKEND=true --dart-define=API_BASE_URL=https://api.myweli.com
      ```

      Un simulateur prouve la mise en page, pas le build signé, donc noter lequel a servi. La
      phrase « works on build <BUILD> » du §13.3 demande le build signé, sur un appareil connecté
      à un compte Apple.

**Le point 5, relevé du 2026-11-03.** *Selon le propriétaire :* son passage a eu lieu sur un iPhone, pas sur un
iPad. *Observé par Claude vers 23:43 UTC*, sur un simulateur iPad Air 11 pouces (M3), l'appareil de la revue
d'Apple : un build de **débogage** de la saveur pro depuis `713114a5` (`com.myweli.pro`, `UIDeviceFamily` [1],
donc le mode de compatibilité iPhone). L'écran de connexion ne montre aucun lien, y compris en défilant jusqu'au
bout. Un toucher sur « Continuer avec Apple » ouvre le dialogue système d'Apple « Sign in to your Apple Account » ;
le fermer affiche la phrase entière « Connexion Apple impossible sur cet appareil. Vérifiez dans Réglages qu’un
compte Apple est connecté, puis réessayez. », sans rien à toucher. (Le point 5 dit qu'annuler la feuille d'Apple
n'affiche rien ; fermer ce dialogue-ci a affiché la phrase.) **Ce que cela ne montre pas** : ce n'est pas le build
signé, donc une connexion Apple réussie sur un iPad reste non observée.

**Le point 5, relevé du 2026-11-04.** *Selon le propriétaire*, sur ce simulateur et ce build de débogage, pas le 719 signé : « demo sign-in on the iPad passed, Maison Nala loaded, and I received the code on another email and when entered it said aucun compte myweli... ». *Observé par Claude à 00:04 UTC*, sur ce simulateur, l'écran sans compte : la phrase entière « Aucun compte MyWeli Pro n’est associé à cette adresse. Si votre salon vous a invité, connectez-vous avec l’adresse qui a reçu l’invitation. », avec seulement « Se connecter », « Renvoyer le code » et « Changer d’e-mail » à côté : rien sur l'inscription. **Sa limite reste** : un simulateur prouve la mise en page, pas le build signé. Une connexion Apple réussie sur un iPad reste non observée : le build signé a tourné sur l'iPhone du propriétaire, où il a donné « Aucun compte MyWeli Pro… », et le simulateur n'a pas de compte Apple. La case 5 est cochée pour cela, et pour rien de plus.

**Deux ajouts pour le propriétaire (2026-11-03), hors du bloc « What to Test »** du §11.5, déjà écrit dans
App Store Connect et relu à l'identique. Ils se rapportent ici, datés, comme le reste :

- [x] **Au point 1, ouvrir « Accueil > Avis » sur le compte démo** et rapporter s'il y a un avis. Les
      notes (§8, USER CONTENT) nomment « Signaler », qui ne s'affiche que sur un avis, et le §14 tient
      que le salon démo n'en a probablement pas. **Cette lecture décide si la phrase reste, et cette
      décision appartient au propriétaire** : s'il n'y a aucun avis, elle reste vraie de l'app, mais le
      relecteur ne la verra pas sur ce compte. Le bloc des notes ne change pas sans lui (décision 77).
      *2026-11-03, selon le propriétaire : aucun avis. Ses mots : « there was no review , so do what is
      better ». La phrase reste, avec une clause (décision 81, §8).*
- [x] **Lire la bio du profil Instagram** et rapporter si elle renvoie à l'inscription des salons. Le
      pied de page des cinq pages garde ce lien (spec §5) : c'est un geste de plus depuis ces pages,
      hors de notre site. *2026-11-03, selon le propriétaire : elle n'y renvoie pas.*

**Ce que cette passe ne voit pas, par choix du propriétaire** : un compte Apple neuf, le push
réel, le KYC, le pivotement, la vraie suppression d'un compte. Ils restent à la 0.0.2.

**Ce qu'elle ne voit pas non plus, sans que le propriétaire l'ait choisi** (relevé le 2026-11-03) : une
session que le serveur refuse (seuls les tests de widgets la couvrent, et un appareil ne peut
pas la provoquer à peu de frais), et un deuxième compte sur le même téléphone.

**Au build qui suit le 719, un regard de plus**, quelle que soit sa liste (relevé le 2026-11-04). C'est
le premier à porter lottie 3.6.1 (3.5.1 jusqu'au 719, §11.5). Sur un vrai iPhone, regarder une fois
l'animation d'ouverture Pro (`myweli_loader_mixed_pro.json`, `pro_splash_screen.dart`) et `BrandLoader`
(le `mark_loader` des chargements et du tirer-pour-rafraîchir) : ils jouent comme sur le 719, sans saut
ni trait manquant. *Hors appareil, à la revue de cette montée :* les sept animations de l'app rendues
image par image sous 3.5.1 et 3.6.1, 2 365 images, 0 différence. Cela ne remplace pas ce regard : rien
dans ce dépôt n'observe un appareil. Il se rapporte ici, daté, comme le reste.

**La liste complète** (celle des builds jusqu'au 698, et de la 0.0.2), sur l'appareil, contre la
production :

*2026-10-26 : le propriétaire indique avoir passé cette liste sur le
**698** avant de le resoumettre. Les cases ci-dessous ne sont pas cochées
une à une : leurs résultats n'ont pas été transmis, et rien dans ce dépôt ne
les observe.*

*Fait le 2026-10-10, par l'API App Store Connect (la clé du §11.4) :* groupe
interne **« Équipe MyWeli »**, `hasAccessToAllBuilds` **faux** — il ne
contient que le **build 555**, pour qu'on teste exactement ce qui sera
soumis (chaque nouveau build s'y ajoute à la main, ou par l'API). Testeur :
le propriétaire (l'utilisateur App Store Connect Account Holder), état
`INVITED` à la création — l'invitation part par e-mail. Le « What to Test »
du 555 (fr-FR) résume la liste ci-dessous. Relu après coup par l'API : un
build (555), un testeur. *2026-10-12 :* le **560** remplace le 555 dans le
groupe (relu : un seul build, 560), avec son « What to Test » en français —
la liste ci-dessous plus les quatre corrections du 560 (animation, rester
connecté après 15 min, carte, couverture Maison Nala, lien de
notification). *2026-10-12, soir :* le **565** remplace le 560 (relu : un
seul build, 565). Son « What to Test » fr-FR existait déjà à la création du
build — un `POST` aurait répondu 409 —, il a donc été modifié par `PATCH` :
le tour complet du logo, la carte de l'aperçu et le choix d'apps de cartes,
la carte du profil et ses crédits, rester connecté, la connexion démo, le
compte neuf Apple. Les quatre cases ci-dessous, avant « Faire pivoter »,
reprennent ce qui est propre au 565. *2026-10-26 :* le **698** remplace le
587 (relu : un seul build, 698) ; son « What to Test » fr-FR existait déjà à
la création du build et a été réécrit par `PATCH` — l'inscription sur
myweli.com, plus de « Créer un compte ». *2026-11-03 :* le **719** remplace le
698 (relu : un seul build, 719, `IN_BETA_TESTING` ; pas dans « Testeurs externes »,
`READY_FOR_BETA_SUBMISSION`) ; son « What to Test » fr-FR est celui du §11.5, 1 010 caractères, relu à
l'identique. Fait par Claude, sur le feu vert du propriétaire (§11.5). *2026-11-17 :* le **781**
remplace le 719 (relu : un seul build, 781, `IN_BETA_TESTING` ; pas dans « Testeurs externes ») ; son
« What to Test » fr-FR est celui du 781 au §11.5, 2 708 caractères, relu à l'identique. Fait par Claude,
sur le « Yes, as written » du propriétaire. La passe sur l'iPhone n'a pas encore eu lieu.

- [ ] **Connexion démo** : `revue@myweli.test` + le code, exactement comme les
      notes du §8 le décrivent — c'est aussi le test « le code n'a pas expiré ».
- [ ] **Sign in with Apple** : un compte neuf (4.8 ; jamais exercé par
      un build signé). *Corrigé le 2026-10-05 : pas directement — « Continuer
      avec Apple » sur une identité neuve propose « Créer un compte » →
      « Inscription Pro » → « S’inscrire avec Apple » → « Accueil » (§8).*
      **Depuis le 2026-10-26 (3.1.1, B0.11), le compte se crée sur le web** :
      dans l'app, « S’inscrire sur myweli.com » **ouvre le navigateur** sur
      `/pro/inscription` (le vérifier) ; s'y inscrire avec Apple (ou Google, ou
      un e-mail si Apple n'y est pas proposé) ; revenir dans l'app,
      « Continuer avec Apple » → « Accueil ». Avant l'inscription, la même
      identité lit « Aucun compte MyWeli Pro n’est associé à cette
      adresse. … » sans bouton.
      **Depuis le 2026-11-03, plus rien dans l'app ne mène au site** (B0.16) : le
      lien ci-dessus est retiré. Le compte se crée en allant soi-même sur
      `/pro/inscription`, puis on revient dans l'app.
      Ce compte neuf sert aux quatre cases suivantes, **dans cet ordre** ;
      puis **le supprimer** (Profil → « Supprimer mon compte » → `SUPPRIMER`) :
      la suppression aboutit.
- [ ] **Onboarding sans étape d'offre** (compte neuf) : « Configurer mon
      profil » → la liste n'a **aucune** étape « Choisissez votre offre » /
      « 3 mois offerts », et « N étapes sur M » ne la compte pas
      ([pro-companion-path.md](pro-companion-path.md) §2.2).
- [ ] **« Mon abonnement » en lecture seule** (compte neuf, avant la mise en
      ligne) : « Pas encore d’offre active » / « Votre offre démarre à la mise
      en ligne de votre salon. », et rien d'autre — aucune carte, aucun
      bouton.
- [ ] **Feuille d'invitation neutre** (compte neuf, **avant** la mise en
      ligne — après, l'invitation partirait vraiment) : Profil → « Équipe » →
      « Inviter un membre » → saisir une adresse à vous dans « E-mail du
      membre » → « Continuer » → choisir « Manager » → « Envoyer
      l’invitation ». La phrase n'apparaît qu'à ce moment, quand le serveur
      refuse : « Vous pourrez inviter votre équipe une fois votre salon en
      ligne. », sans bouton ajouté (ni « Choisir mon offre », ni « Changer
      d’offre ») — la feuille garde ses propres boutons.
- [ ] **Mise en ligne du compte neuf, de bout en bout** — exige le backend de
      la voie compagnon **déployé en production** (§0 #5) : fiche, point sur
      la carte, ≥ 3 prestations, ≥ 3 photos, horaires → « Mettre mon profil
      en ligne » → le salon passe en ligne, et « Mon abonnement » affiche
      « Essai gratuit — 89 jours restants » / « Offre Pro · se termine le
      {date} », la jauge « {used} / {cap} places » et « Vos données ne sont
      jamais bloquées. », sans carte ni bouton. *89, pas 90* : le serveur
      fixe la fin de l'essai à la publication + 90 jours, et l'app compte les
      jours entiers restants, arrondis vers le bas — une lecture une seconde
      plus tard donne 89 (90 seulement si l'horloge du téléphone retarde sur
      celle du serveur). Le salon est
      alors public sur myweli.com jusqu'à la suppression du compte (INFERRED :
      c'est ce que fait une publication) — d'où la suppression juste après.
      *2026-11-13, sur un build qui porte l'app de B0.18 (la 0.0.2 selon la
      décision 134, sauf si son repli est pris) :* le bouton est « Demander
      la mise en ligne ». L'appui affiche « Demande envoyée. Nous vous
      préviendrons de la décision. », puis la bannière « En cours de
      validation » et « Demande envoyée le {date} » ; le salon reste un
      brouillon, et « Mon abonnement » reste « Pas encore d’offre active ».
      Rien n'est public, et aucun essai ne démarre, avant la décision dans
      la console (« Salons à valider »). Un salon de test y est refusé avec
      `test_salon` ([salon-go-live-approval.md](salon-go-live-approval.md)
      §9.3) : l'app affiche alors « Mise en ligne refusée », le motif, et
      plus de bouton.
- [ ] **Refus démo à l'écran** (compte démo) : Profil → « Équipe » →
      « Inviter un membre » → une adresse à vous → « Continuer » →
      « Manager » → « Envoyer l’invitation » ; et « Mettre mon profil en
      ligne » si le bouton est actif. Les deux affichent alors « Compte de
      démonstration — cette action est désactivée. », sans bouton ajouté —
      la phrase que les notes promettent (§8). *2026-11-13, sur un build qui
      porte l'app de B0.18 :* le bouton porte le nom de l'état du salon démo
      (« Demander la mise en ligne », « Renvoyer pour validation » ou
      « Remettre en ligne ») ; un salon démo en ligne n'en a aucun.
- [ ] **Invite de position** : Profil → « Profil du salon » → « Utiliser ma
      position » → l'alerte affiche le texte Pro du §1.3, boutons en français.
- [ ] **Appareil photo / photos** : Photos du salon → alerte avec le texte Pro.
- [ ] **KYC** : Profil → « Vérification » → choisir une image **et** un PDF
      (API `file_picker` changée) ; l'envoi passe sous 5 Mo.
- [ ] **Push** : un vrai événement Pro (réservation sur un salon de test publié)
      arrive sur l'install TestFlight — preuve à la fois de l'`aps-environment`
      de production et de la clé APNs dans Firebase, jamais attestée.
- [ ] **Push, l'app tuée** (B0.9, décision 7 — le mode d'arrière-plan
      `remote-notification` est retiré) : l'app fermée du sélecteur d'apps,
      une réservation arrive en notification, et **le tap ouvre le rendez-vous**
      (pas seulement l'app). Puis l'app en arrière-plan : même chose.
- [ ] **« Mon abonnement »** : aucune mention de myweli.com, ni ligne de ROI,
      ni « Tarif personnalisé » ; et selon la voie choisie au §2.4, pas de
      sélecteur. *2026-10-05, voie (a) — sur le compte démo* : « Offre Pro
      active » / « Jusqu’au {date} », la jauge « {used} / {cap} places » et
      la ligne « Vos données ne sont jamais bloquées. », **rien d'autre** —
      ni carte d'offre, ni « Choisir » / « Changer d’offre », ni « 3 mois
      offerts », ni bouton « Aide & Support »
      ([pro-companion-path.md](pro-companion-path.md) §2.2 ; l'état « Pro »
      tient à la capture et à la remise à zéro démo, spec §3.3).
- [ ] **Ouverture** (Pro, appli fermée) : « MyWeli Pro », le logo, puis
      **un tour complet** du logo et une courte pause avant l'app — rien ne
      se coupe en route (#569).
- [ ] **Carte de l'aperçu** : Profil → « Configurer mon profil » → « Aperçu
      de ma page » → « Contact » : une carte avec les rues et le repère du
      salon ; la toucher ouvre le choix d'apps de cartes (#570).
- [ ] **Carte du profil** : Profil → « Profil du salon » : la carte affiche
      les rues ; le « i » ouvre les crédits en feuille, pleine largeur, et
      n'est pas caché par « Me localiser ».
- [ ] **Rester connecté** : fermer l'app plus de 15 min, la rouvrir → toujours
      connecté ; le journal de production montre alors un
      `auth_refresh … outcome=rotated` (ou `grace`), pas de `reused`.
- [ ] **Version** : Profil → « À propos » affiche « Version 0.0.1 (587) » — ou le numéro du build installé.
- [ ] **Chiffres** (587, #592) : l'accueil dit « Revenus prévus » ; Analyses → « Revenus » dit « Total réalisé » et « Rendez-vous terminés ».
- [ ] **« Ma journée »** (581, #587) : Rendez-vous → « Nouveau » ou une ligne « Libre » → créer un rendez-vous → il est dans la liste au retour, sans tirer pour actualiser ; l'accueil compte un rendez-vous de plus.
- [ ] **Fiche client** (569, #574) : Clients → un client → la tuile
      « Dernière » lit « 13 oct. 2026 » (jamais un mot coupé), le numéro est
      groupé (« +225 07 … »), les quatre tuiles ont la même hauteur ; avec un
      texte agrandi (Réglages → Accessibilité → Affichage et taille du
      texte), elles passent en 2 × 2.
- [ ] **Photo lente** (569, #574) : Réglages → Développeur → Network Link
      Conditioner → « 100% Loss », activer, puis ouvrir une page avec des
      photos (Profil → Photos du salon) : après une douzaine de secondes, un
      fond clair cache le chargeur, avec « Réessayer » (ou l'icône seule dans
      une petite vignette) ; aucun mot coupé. Désactiver, toucher
      « Réessayer » : la photo arrive.
- [ ] **Accueil** (569, #574) : les deux cartes de chaque rangée de chiffres
      ont la même hauteur, même quand « Ce mois » passe à la ligne.
- [ ] **« Nouveau »** (569, #573) : l'Aperçu d'un salon sans avis affiche
      « Nouveau », jamais « 0.0 · 0 avis » ; pas de carte « Vos rendez-vous
      ici — Connectez-vous… ».
- [ ] **Réservation au comptoir** (569, #574) : « Client sans numéro », et
      aucun interrupteur SMS.
- [ ] Faire pivoter le téléphone : **à partir du build 579,
      l'app reste en portrait**
      ([ios-language-and-orientation.md](ios-language-and-orientation.md)) —
      non observé sur le simulateur, à voir ici. Sur le 577 et avant, le
      paysage est encore permis : noter ce qui casse.

Si un point échoue : on corrige, on reconstruit (le numéro monte tout seul),
on renvoie. Rien n'est soumis sur un build non vérifié.

---

## 12 · Une fois la fiche créée et le build envoyé

1. **`updateUrl` iOS** — la mise à jour forcée reste inerte sur iOS tant
   qu'elle est vide ([LAUNCH.md](../LAUNCH.md) §5.3). Dans la console admin
   (prod rétablie), plateforme Pro iOS :
   `https://apps.apple.com/app/id6805272779` (Apple ID relu le 2026-10-05, §3).
   *Fait le 2026-11-10, après la publication (BACKLOG B0.5) : enregistré dans
   la console admin, les deux seuils à 0 ; relu par `api.myweli.com`,
   `build=-1` répond `update_required` avec ce lien (`ok` avant), `build=0`
   et `build=719` répondent `ok`.*
2. **Symboles Sentry** — sans eux, les plantages du premier build TestFlight
   arrivent mais restent illisibles. Le jeton est dans Secret Manager ;
   `sentry-cli` est installé depuis le 2026-10-10 hors de Homebrew (dont le
   téléchargement échouait) — `~/.local/sentry-cli/node_modules/.bin/sentry-cli`,
   par `npm --prefix ~/.local/sentry-cli install @sentry/cli
   @sentry/cli-darwin` :

   ```bash
   brew install getsentry/tools/sentry-cli
   cd "/Users/sadreddinedaher/beauty app"
   SENTRY_AUTH_TOKEN="$(gcloud secrets versions access latest --secret=SENTRY_AUTH_TOKEN --project=myweli)" \
     sentry-cli debug-files upload --include-sources -o myweli -p myweli-app \
       mobile/build/symbols/pro "mobile/build/ios/archive/Runner-pro-<N>.xcarchive/dSYMs"
   ```

   Les symboles Dart (`build/symbols/pro`) **et** les dSYM natifs de
   l'archive rangée au §11.2 — la commande imprimée par le script n'envoie que
   les premiers. Vérifier **côté serveur** :
   `GET /api/0/projects/myweli/myweli-app/files/dsyms/` liste les nouveaux
   debug IDs (la note du script ne compte que les entrées Android). Ne pas
   bloquer TestFlight sur cette étape.
   *Build 719, 2026-11-03, par Claude, selon cette procédure :* symboles envoyés ; le serveur liste les 6 identifiants de débogage
   sur les 6 que l'envoi a nommés. Release `com.myweli.pro@0.0.1+719` créée, `set-commits` avec
   `Zaslons/myweli@713114a56d1a`.
   *Build 698, 2026-10-26 :* symboles Dart et dSYM natifs de
   `Runner-pro-698.xcarchive` envoyés (10 fichiers manquants), puis les cinq
   identifiants relus un par un dans la liste du serveur : `Runner`
   (`0c0a82aa…`), `App` (`0c7143a3-9a3e…`, celui des symboles Dart aussi),
   `Flutter` (`4c4c4467…`, déjà présent), `add_2_calendar` (`656d5c5d…`),
   `objective_c` (`93db733e…`). Release `com.myweli.pro@0.0.1+698` créée et
   `set-commits` accepté : le serveur liste **20 commits**, le dernier
   `54b02dac` — l'intégration GitHub de Sentry connaît `Zaslons/myweli`
   depuis le 2026-08-12.
   *Build 565, 2026-10-12 :* symboles Dart (2 fichiers manquants envoyés) et
   dSYM natifs (2 envoyés) ; relus dans la liste du serveur : `Runner`
   (`691b934c…`), `App` (`0c7143a3-47bf-01e0…`) et le paquet source Dart.
   Attention : `?query=<debug ID>` sur cette route répond une liste **vide**
   même pour un fichier présent — lire la liste (`?per_page=…`), pas le
   filtre.
   *Build 560, 2026-10-12 :* symboles Dart et dSYM natifs envoyés, `Runner`
   (`a00e3585…`) relu côté serveur.
   *Build 555, 2026-10-10 :* les symboles Dart étaient déjà sur le serveur
   (même identifiant que le 551, code Dart inchangé), mais **cinq des six
   dSYM natifs manquaient** — envoyer seulement `build/symbols/pro` les
   aurait laissés dehors. Les six sont maintenant listés par l'API ci-dessus
   (`Runner` 75aa8dd8…, `App` 0c7143a3…, `Flutter` 4c4c4467…, vérifiés un
   par un).
3. **Consigner** ici et dans [LAUNCH.md](../LAUNCH.md) §6.2 : Apple ID de
   l'app, numéro de build envoyé, date, résultat des vérifications du §11.6.
   *0.0.1, build 719 — publiée le 2026-11-10.* *Selon le propriétaire :*
   Apple a approuvé le build 719, puis la version a été publiée à la main
   le 2026-11-10, sur la seule boutique de Côte d'Ivoire. *Lu ici, données
   publiques seulement :* `itunes.apple.com/lookup?id=6805272779&country=ci`
   renvoie MyWeli Pro, `com.myweli.pro`, version 0.0.1,
   `currentVersionReleaseDate` 2026-11-10T00:22:17Z ; la même requête sur
   `fr` ne renvoie rien (le témoin : une seule boutique) ;
   `apps.apple.com/ci/app/id6805272779` répond 200, « MyWeli Pro ».
   L'approbation elle-même n'a pas été lue ici. Le point 1 (`updateUrl`)
   a été fait le même jour (BACKLOG B0.5). *Plus tard le même jour :* le
   propriétaire a ouvert tous les pays possibles (décision 108, §9) ; la
   recherche publique renvoie alors l'app aussi sur `us`, `gb`, `sn`, `ng`
   et d'autres, toujours rien sur `fr`.

---

## 13 · La liste du propriétaire, d'aujourd'hui à « Soumettre pour la revue »

*Mise à jour le 2026-10-05 : points 1, 7 et 8 annotés ; points 6 et 9
ajoutés (la liste est renumérotée, aucun renvoi extérieur ne cite ses
numéros).*

1. [x] **Trancher 3.1.1** (§2.4, recommandé : (a)) → la PR mobile qui retire
       le choix d'offre sur iOS, avec ses tests iOS forcés. **Tranché le
       2026-10-05 : (a), sur les deux apps** (§2.4) ; la PR est **construite
       le 2026-10-05** — backend, mobile et docs, tests sur les deux
       plateformes ([pro-companion-path.md](pro-companion-path.md)) ; sa
       fusion est le point 5, son déploiement le point 6.
2. [x] **Rétablir la facturation GCP.** Puis : Cloud SQL et Cloud Run servent
       (`/health` 200), « Production checks » vert, `DEMO_PROVIDER_CODE`
       lisible et monté sur la révision servie. *Fait : facturation rouverte
       le 2026-10-06, production rétablie ; la connexion démo a marché sur le
       build 555 le 2026-10-11 (§0 #4).*
3. [x] **Avant que quoi que ce soit ne touche la base staging** : établir où
       vit le salon démo curé (prod ? staging ?) — se connecter en démo contre
       la prod ; s'il n'existe qu'en staging, le recréer en prod par l'app.
       *2026-10-05 : le recréer ne demande plus aucun choix d'offre dans
       l'app. Sa ligne d'offre Pro est créée par la **capture du snapshot**
       (point 4) : `POST /admin/demo/snapshot` crée la ligne si elle manque,
       épingle `tier = pro` et `paidUntil = maintenant + 30 jours`, comme
       chaque remise à zéro hebdomadaire ensuite. « Mon abonnement » affiche
       donc « Offre Pro active » dès la capture
       ([backend-demo-review-account.md](backend-demo-review-account.md) §6.2,
       §9).* *Fait le 2026-10-11 : il vit en production (§0 #4).*
4. [x] **Salon démo** : prestations, photos, horaires, agenda ; « Publier » et
       « Inviter » répondent 403 `demo_account_locked` ; téléverser le **vrai
       logo** ; **recapturer le snapshot** (`POST /admin/demo/snapshot`) ;
       consigner date + environnement dans
       [backend-demo-review-account.md](backend-demo-review-account.md) §9.
       *2026-10-05 : et « Mon abonnement » affiche « Offre Pro active »
       (§11.6).* *Fait le 2026-10-11 : « Maison Nala », logo réel, snapshot
       recapturé (§0 #4).*
5. [x] Fusionner la PR de l'audit (et celle du point 1) ; CI vert sur `main`.
       *2026-10-05 : la PR de l'audit (#550) est fusionnée — squash
       `f6ffb585` ; reste celle du point 1.* *Celle du point 1 (#551) est
       fusionnée le 2026-10-06.*
6. [x] **Déployer en production le backend de la voie compagnon** (feu vert
       du propriétaire, après le point 2) **avant la soumission** : l'essai qui
       démarre à la première mise en ligne et les verrous démo doivent tourner
       quand le relecteur crée son compte neuf. Depuis « Accueil », il peut
       ouvrir « Configurer mon profil » et mettre ce salon en ligne ; sans ce
       backend, il lirait « …l’offre de votre salon n’est plus active. » pour
       une offre qui n'a jamais existé (spec §9.3–9.4). *Fait avant la
       soumission : le déploiement de production du 2026-10-07 part d'un
       `main` qui contient #551.*
7. [ ] **Licence Xcode**, `runFirstLaunch`, `xcodebuild -version`,
       `flutter doctor -v`, compte Xcode connecté (§11.1). *2026-10-05 :
       licence et premier lancement faits, build iOS non signé de Pro réussi
       sous Xcode 27 (§0 #2, §11.1) ; reste à voir l'équipe 5VWKJD956A dans
       Xcode → Réglages → Comptes.*
8. [x] **App Store Connect** : vérifier ou créer la fiche (§3) ; noter l'Apple
       ID ici. **Fiche vérifiée le 2026-10-05 — Apple ID 6805272779** (§3).
9. [x] **Les deux avis App Store Connect** (§0 #6). *Fait le 2026-10-06 :*
       la classification (4+, nouvelles questions consignées, §6), le statut
       de professionnel UE déclaré, ses coordonnées vérifiées et le
       certificat de résidence téléversé — « In Review » chez Apple (§9.1),
       le prix, la disponibilité et l'exclusion Mac / Vision Pro (§9).
10. [x] **Clé d'API** App Store Connect (§11.4) — ou installer Transporter.
       *Fait le 2026-10-09 : `SRP86N339X`, équipe, App Manager.*
11. [x] **Build** `./tool/release_build.sh ios pro` depuis `main` ; ranger
       l'archive ; **vérifier l'IPA** (§11.3). *Build 555, 2026-10-10 ;
       archive rangée en `Runner-pro-555.xcarchive`. Puis 560 et **565**
       (2026-10-12), archive `Runner-pro-565.xcarchive`.*
12. [x] **Valider, envoyer**, attendre le traitement (§11.5). *555 `VALID` ; 560 `VALID` ; 565 `VALID` (2026-10-12) ; 569 `VALID` (2026-10-13, 0.0.1) ; 577 `VALID` (2026-10-13) ; 579 `VALID` (2026-10-13, soir) ; 581 `VALID` (2026-10-14) ; 587 `VALID` (2026-10-14, soir) ; 698 `VALID` (2026-10-26) ; **719 `VALID`** (2026-11-03), le plus récent — lu comme français.*
13. [ ] **TestFlight interne** et toutes les cases du §11.6. *Groupe et
       invitation faits le 2026-10-10 ; les vérifications sur l'appareil
       restent au propriétaire.* *2026-11-03, pour le 719 : la passe ciblée tient lieu
       de ces cases (décision 75) ; rapportée par le propriétaire sur son iPhone, sans
       résultat rapporté pour son passage sur iPad (§11.6).* *2026-11-04, selon le propriétaire :
       le passage sur iPad, sur un simulateur et un build de débogage, pas le 719 signé (§11.6) ;
       une connexion Apple réussie sur un iPad reste non observée.*
14. [x] **Symboles Sentry** (§12.2). *Dart et natifs, builds 555, 560, 565, 569, 577, 579, 581, 587 et 698 ; 719 : symboles envoyés, 6 identifiants sur 6 relus (§12).*
15. [x] **Captures** sur le salon démo — *8 captures légendées, 1206 × 2622 (obligatoire) et 1320 × 2868, faites le 2026-10-13 ([pro-app-store-screenshots.md](pro-app-store-screenshots.md)) ; **validées par le propriétaire et téléversées le 2026-10-13** — 16 images, traitées, dans l'ordre (§13.1).*
16. [x] **Remplir App Store Connect** : informations sur l'app (§3, §5, §6,
       §9), tarifs et disponibilité — Côte d'Ivoire seule (tous les pays possibles
       depuis le 2026-11-10, décision 108), Mac et Vision Pro
       décochés (§9), confidentialité (§7), page 0.0.1 — captures, texte
       promotionnel, description, mots-clés, URL, copyright, **build**,
       publication **manuelle** (§4, §9, §10), informations pour la revue avec
       le code lu à ce moment-là et la **ligne SUBSCRIPTION remplacée** (§8).
       *2026-10-05 : la ligne est remplacée dans le dossier — coller les notes
       du §8 telles quelles ; le nom « MyWeli Pro — Gestion de salon » si le
       propriétaire le retient (§3) ; la version est **renommée « 0.0.1 »**
       depuis le 2026-10-13 (accord du propriétaire ; relue par l'API :
       `0.0.1`, « Prepare for Submission », aucun build rattaché) — reste à
       vérifier que le build 569 s'y rattache (§3). **À corriger en
       remplissant la page** : la publication y est encore « après
       approbation », pas manuelle (§9).* *2026-10-13, soir : **rempli par
       l'API, avec l'accord du propriétaire**, tout ce qui pouvait l'être —
       le détail, champ par champ, au §13.1. La publication est **manuelle**,
       le build 579 est rattaché. **Restent au propriétaire, dans le site** :
       l'étiquette de confidentialité (§7), la déclaration des droits sur le
       contenu (§9), le mot de passe démo et ses coordonnées dans les
       informations pour la revue (§8).* *2026-10-22 : la version est
       **soumise** — App Store Connect n'en accepte pas sans ces champs ; ce
       qu'ils disent se relit au lot 10.*
17. [x] **`updateUrl` iOS** dans la console admin (§12.1) — *2026-11-10, relu.*
18. [x] **Porte d'entrée Cloudflare** : ne pas lancer la phase A pendant une
       revue ; si elle a été déployée avant, vérifier qu'un client non
       navigateur (l'app) n'est pas mis au défi par Browser Integrity Check /
       Bot Fight Mode sur `api.myweli.com`
       ([infra-cloudflare-front-door.md](infra-cloudflare-front-door.md)).
       *2026-10-22 : la porte est en ligne depuis le 2026-10-07, avant la
       soumission ; la connexion démo du build 555 l'a traversée le
       2026-10-11 (§0 #4) — l'app n'est pas mise au défi.*
19. [ ] **Le jour même** : connexion démo sur le build TestFlight contre la
       prod, « Production checks » vert. *2026-10-22 : le jour de la
       soumission et ces deux essais ne sont pas consignés ici — à relire au
       lot 10.* *2026-11-03, pour le 719 : la connexion démo sur TestFlight n'est connue que
       par le rapport du propriétaire (§11.6). Le dernier « Production checks » planifié
       est vert à 13:16 UTC sur `4e78e485`, avant la fusion, et le ticket #549 est fermé ;
       aucun passage vert n'est observé après `713114a5`.* *2026-11-04, relu à 00:40 UTC : toujours ce passage, donc aucun vert planifié après `713114a5` ni `7a2c7e15`.*
20. [x] **Soumettre pour la revue.** Ne plus toucher au code démo tant que la
       version est en revue. *Soumis : le build 587 est en revue, publication
       manuelle (BACKLOG B0.1).* **2026-10-25 : Apple a refusé le 0.0.1
       (build 587)** ; le motif suit. Le prochain envoi est **un nouveau build
       de la 0.0.1**, avec toutes les corrections depuis le 587 (BACKLOG,
       décision 1) — pas de 0.0.2 avant. **2026-11-03 : Apple a refusé le build 698**
       (2.3.4 et 3.1.1) ; voir le point 22. **2026-11-04 : de nouveau `WAITING_FOR_REVIEW`,
       soumise à 00:02:00 UTC avec le 719, selon l'API (§13.1) : ne plus toucher au code démo.**
21. [ ] Après approbation : **ne pas publier** avant que [LAUNCH.md](../LAUNCH.md)
       §3 le permette (production rétablie et stable) — la publication est
       manuelle (§9).
22. [ ] **La reprise après le deuxième refus (2026-11-03).** Dans l'ordre de
       [app-review-round-2.md](app-review-round-2.md) §12.
       *Fait le 2026-11-03, sur le feu vert du propriétaire :* la PR fusionnée (#731), le web relu en
       ligne ; le build 719, l'IPA relue (§11.3), l'envoi, `VALID` ; **TestFlight** (« Équipe MyWeli » ne
       contient que le 719, « What to Test » écrit et relu, pas dans « Testeurs externes »). *Par Claude,
       selon la procédure :* **les symboles Sentry** (§11.5, §11.6, §12). *Selon le propriétaire :* la passe
       ciblée, sur son iPhone, et les deux ajouts (§11.6). *Le soir même, après son « my results passed », comme
       Claude le lui avait annoncé :* **le film dans les deux emplacements, l'affiche relue sur les deux, la
       description (§4), le rattachement du 719, les notes (§8)** (§13.1). Aucun refus d'App Store Connect
       (spec §13).
       **Le 2026-11-04, lu par l'API : « Add for Review » est fait, `WAITING_FOR_REVIEW`, soumise à 00:02:00 UTC
       par un compte utilisateur (§13.1).** *Selon le propriétaire, le 2026-11-04 :* le passage sur iPad (la connexion démo
       et l'adresse sans compte, sur un simulateur et un build de débogage, §11.6) ; « I checked Media Manager and sent the reply » :
       la lecture de **« View All Sizes in Media Manager »** (une vue du site, sans équivalent API consigné) et la réponse (§13.2,
       avec 719). Rien d'ici ne les observe. Le propriétaire n'a pas dit si Media Manager vient avant ou après la soumission : aucun
       ordre n'est donné, et la case reste non cochée, puisqu'elle dit « dans l'ordre ». **La lecture rendue de #732 est faite pour une
       adresse, `/support%2F`** (spec §5.1). **Reste ouvert :** la décision d'Apple ; une connexion Apple réussie sur un iPad ; le déploiement du backend en production après la décision d'Apple,
       celui qui allume les clés Apple ; la publication à la main après approbation. **Clos plus tard le 2026-11-04 (spec §12) :** le « Production checks » planifié vert,
       `41838514759`, passé avant le déploiement de #730, donc le suivant est le premier sur le nouveau look ; et le relevé de documents, sur `main` en `bb59b7de`.

### 13.1 Ce qu'App Store Connect contient au 2026-10-13 — et ce qu'il reste à y écrire

**Écrit le 2026-10-13 au soir, par l'API, avec l'accord du propriétaire**
(« tout comme recommandé ; les captures sont validées ») — puis **chaque
valeur relue par une seconde requête et comparée au texte de ce dossier**
(17 valeurs, toutes identiques ; aucun secret ni coordonnée écrit ni
affiché). Le matin, la fiche était une coquille : la colonne « Avant » le
garde. « Propriétaire » : un secret, une déclaration ou un geste que lui seul
fait ; « site » : seulement dans le site App Store Connect.

*2026-11-03, le soir, pour la reprise : le film, la description, le build et les notes sont écrits et relus
(dernière colonne des lignes ci-dessous). Ils ont suivi le « my results passed » du propriétaire, après que Claude
lui a annoncé qu'il ferait exactement cela si les résultats passaient. Rien n'était envoyé ni resoumis à ce relevé.
Le relevé du 2026-11-04 est à la ligne « Soumettre pour la revue ».*

| Champ | Avant (matin) | Maintenant | Reste |
|---|---|---|---|
| Nom | « MyWeli Pro » | **« MyWeli Pro »** — gardé, décision du propriétaire | — |
| Sous-titre | vide | `Agenda, clients, réservations` | — |
| URL de la politique de confidentialité | vide | `https://myweli.com/politique-confidentialite` (200 le jour même) | — |
| Catégories | vides | Business, puis Productivity | — |
| Droits sur le contenu | vide | **vide** | **propriétaire** — c'est une déclaration (§9) |
| Classification d'âge | remplie, 4+ | inchangée | — |
| Prix, disponibilité | gratuit, Côte d'Ivoire seule | inchangés | ~~à relire dans le site : l'API affiche `CANNOT_SELL` sur les 175 pays, sens inconnu avant une première sortie~~ *2026-10-28 :* relu par l'API (BACKLOG, lot 10) ; *2026-11-10 :* tous les pays possibles (décision 108, §9) |
| Confidentialité de l'app (l'étiquette) | illisible par l'API | **illisible par l'API** — **relue dans le site le 2026-10-28 : identique au §7**, publiée le 2026-10-14 | — |
| Captures 1206 × 2622 et 1320 × 2868 | aucun jeu | **8 + 8**, toutes `COMPLETE`, dans l'ordre 01 → 08 ; dimensions, taille et somme MD5 de chaque fichier comparées aux fichiers validés | — |
| Texte promotionnel, description, mots-clés | vides | ceux du §4 (144, 996 et 99 caractères — 100 octets pour les mots-clés) | *2026-11-03 :* ~~la description est à remplacer~~ **la description est remplacée** par celle du §4 (1 039 caractères, corrigée par la décision 79), en fr-FR, relue à l'identique. Inchangés : mots-clés, texte promotionnel, URL d'assistance, URL marketing (vide), langue |
| URL d'assistance | vide | `https://myweli.com/support` (200 le jour même) | — la boîte `support@myweli.com` est lue (vérifié le 2026-10-28, §5) |
| URL marketing (facultative) | vide | **vide** — décision du propriétaire | *2026-11-03 :* le laisser vide, et le regarder en modifiant la page (§5) ; relue vide le soir même |
| Copyright | vide | `2026 Sadr Eddine Daher` (§3) | — |
| Publication de la version | **après approbation** | **manuelle** (`MANUAL`) | — |
| Informations pour la revue | n'existaient pas | créées : connexion requise, identifiant `revue@myweli.test`, **les notes en vigueur du §8** (3 476 octets) | **propriétaire** : le mot de passe démo et les coordonnées de contact — vides, et l'assistant ne les écrit pas — *2026-10-14 : le verrou du compte démo est vérifié en production ; ce sont **les notes amendées** du §8 qui doivent remplacer celles-ci, et l'API refuse de le faire sans les coordonnées de contact (§8)* — *2026-10-26 : coordonnées et code démo remplis ; les notes du §8 pour le build renvoyé (3 853 octets) collées par l'API et relues à l'identique* — *2026-11-03 : ~~à remplacer par le bloc du §8 (3 937 octets, le poids du texte approuvé par la décision 77)~~ **le bloc du §8 est écrit et relu à l'identique** : 3 991 octets, 3 926 caractères, 31 lignes, avec la clause de la décision 81. Champs démo et contact inchangés, comparés par empreinte : mot de passe rempli, contact rempli, connexion requise, identifiant `revue@myweli.test`* |
| Build rattaché | aucun | **587** (0.0.1), lu comme français (§11.5) — il remplace le 581 depuis le 2026-10-14 au soir ; **698** depuis le 2026-10-26 (rattaché par l'API, relu) ; **719** depuis le 2026-11-03 | ~~les vérifications sur l'iPhone (§11.6)~~ — faites sur le 698, selon le propriétaire (2026-10-26) — *2026-11-03 : le 698 est refusé ; **le 719** (§11.5) est rattaché à sa place, après la passe ciblée rapportée par le propriétaire (§11.6) et le film : 204, relu `4eb50f72-f6d1-4ca2-ad6a-e5e544fdb25f`. La version passe de `REJECTED` à `PREPARE_FOR_SUBMISSION`, publication `MANUAL`* |
| Aperçu vidéo (facultatif) | aucun | **le film choisi par le propriétaire** (version 2, coupe 1, 28,7 s — [pro-app-preview.md](pro-app-preview.md) §0), **téléversé le 2026-10-14** dans les deux emplacements iPhone, traité par Apple, placé avant les captures (`APP_PREVIEW`, `ACTIVE`, lu par la nouvelle API) ; l'image d'affiche demandée à 25 s (`00:00:25:00`) — Apple avait d'abord ignoré le temps envoyé au téléversement et pris son défaut de 5 s ; corrigé, l'image était encore en cours de génération au dernier relevé. *Depuis le 2026-11-03 : la coupe plein écran (dernière colonne)* | ~~regarder l'affiche dans le site ; sinon « Edit Poster Frame » à 25 s~~ — **2026-11-03 : Apple a refusé ce film sous 2.3.4.** **Remplacé le 2026-11-03, en place à 23:49 UTC, dans les deux emplacements** (`IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE` et `..._LARGE_PROFILE`), par la coupe plein écran `candidate-full-bleed/preview-full-bleed.mp4` ([pro-app-preview.md](pro-app-preview.md) §0.6) : nouveaux aperçus `17000019-5a03-88cb-8118-40e21663fe37` (`IPHONE_67`) et `f3000019-5a03-88cb-8114-ec9980fce3b8` (`IPHONE_61`), fichier `myweli-pro-film-full-bleed.mp4`, 14 309 442 octets, sha256 `b34bac54…` vérifiée avant l'envoi, `sourceFileChecksum` `543d367a6caf1b1069d0cd62e2246177` relu sur les deux et égal au md5 du fichier local, `assetDeliveryState` et `videoDeliveryState` `COMPLETE`. **L'affiche** : Apple a ignoré le temps envoyé à la réservation et au commit, et posé `00:00:05:01` ; un `PATCH` après le traitement a posé `00:00:13:00`, relu sur les deux. Les films cadrés `eb0e26ae-48f9-4bbf-b8e4-0f9d65c7a041` et `95da9952-95f5-4680-9419-5796e69fc420` sont supprimés (204), seulement une fois les deux nouveaux `COMPLETE`. Les `/placements` de la localisation lisent 2 `APP_PREVIEW` `ACTIVE` et 16 `APP_SCREENSHOT` `ACTIVE`. Route : les ressources `appPreviews` dépréciées, qui ont fonctionné. **Chaque taille devait être lue dans « View All Sizes in Media Manager » avant « Add for Review »**, une vue du site sans équivalent API consigné, donc qui s'en charge la lit dans le site : une copie cadrée oubliée répète le refus. **Cette lecture, selon le propriétaire, le 2026-11-04 : « I checked Media Manager », sans dire si elle vient avant ou après la soumission : aucun ordre n'est donné, et rien d'ici ne l'observe.** *Lu par l'API le 2026-11-04 : `IPHONE_67` ne contient que `17000019-5a03-88cb-8118-40e21663fe37`, `IPHONE_61` que `f3000019-5a03-88cb-8114-ec9980fce3b8`, et les deux films cadrés répondent 404. Cela ne remplace pas la vue de Media Manager.* *2026-11-03 : il n'y avait aucun précédent consigné pour remplacer le film, poser l'affiche ou modifier la description sur une version `REJECTED` dont la soumission reste ouverte. C'est réglé : Apple a tout accepté (spec §13).* Risque accepté par le propriétaire : la carte de fin et « Total » |
| « Soumettre pour la revue » | — | — | propriétaire — **fait** (587 en revue, refusé sous 3.1.1) ; **698 resoumis le 2026-10-26 à 23:33 UTC**, `WAITING_FOR_REVIEW` (relu par l'API) ; **refusé le 2026-11-03** sous 2.3.4 et 3.1.1 ; *le 2026-11-03, la soumission `45ed9726-1418-435b-b3e2-76726422c5d3` lisait `UNRESOLVED_ISSUES`, son élément `REJECTED`, tel que c'était alors* ; **le 2026-11-04, lu par l'API, deux fois, la seconde à 00:18 UTC, par la revue de Claude : version `ce5cb759-b202-4c15-94cf-3040180a711f`, `appStoreState` et `appVersionState` `WAITING_FOR_REVIEW`, publication `MANUAL` ; soumission `WAITING_FOR_REVIEW`, `submittedDate` 2026-11-04T00:02:00.35Z, `submittedByActor` de type `USER` (pas une clé d'API), `lastUpdatedByActor` `APPLE`, son élément `READY_FOR_REVIEW`.** Illisible par l'API : si la réponse a été envoyée, et quelle personne a soumis. *Lu plus tôt par Claude, à 00:05 UTC : soumission `WAITING_FOR_REVIEW`, `submittedDate` 2026-11-04T00:02:00.35Z, élément `READY_FOR_REVIEW` ; version 0.0.1 `WAITING_FOR_REVIEW`, publication `MANUAL`, le build 719 rattaché ; le film, la description et les notes toujours tels qu'écrits.* |

**Les captures, vues par les deux API.** Elles ont été envoyées par les
ressources `appScreenshotSets` / `appScreenshots`, qu'Apple déclare
dépréciées depuis l'API 4.5.1 au profit de la bibliothèque de ressources
(*App Asset Library*) — elles fonctionnent. Relu par la nouvelle API
(`/placements` de la localisation) : **8 placements `APP_SCREENSHOT` dans
`IPHONE_DYNAMIC_ISLAND_MEDIUM_PROFILE`** — le jeu obligatoire — **et 8 dans
`IPHONE_DYNAMIC_ISLAND_LARGE_PROFILE`**, tous `ACTIVE`. C'est aussi ce qui
établit la correspondance `APP_IPHONE_61` → écran moyen (1206 × 2622) et
`APP_IPHONE_67` → grand écran (1320 × 2868), qu'aucune page d'Apple n'écrit.
Un prochain envoi devrait passer par la bibliothèque.

**Trois décisions touchent le binaire ou le serveur, donc le build à
soumettre** — *prises par le propriétaire le 2026-10-13 : les trois, comme
recommandé. La langue et le portrait sont construits
([ios-language-and-orientation.md](ios-language-and-orientation.md)) ; le
refus de suppression du compte démo a sa propre PR.* Telles qu'elles étaient
posées :

1. **La langue.** App Store Connect lit les builds 569 et 577 comme
   *anglais* : `CFBundleDevelopmentRegion` vaut `en` et le paquet ne contient
   que `Base.lproj`, bien que `CFBundleLocalizations` dise `fr`. La fiche
   afficherait « Langues : anglais » pour une app en français. Le corriger
   demande un changement du projet Xcode et un nouveau build ; l'effet ne se
   lit qu'après l'envoi (§14 le croyait « sans effet visible »).
2. **Le paysage.** `Info.plist` autorise les deux orientations paysage sur
   iPhone ; rien n'y a jamais été essayé. Verrouiller en portrait, ou
   accepter des écrans serrés si le relecteur tourne le téléphone.
3. **La suppression du compte démo.** L'app propose la suppression de compte
   (exigée par 5.1.1(v)) ; seuls des rendez-vous à venir la bloquent. Un
   relecteur qui l'essaie sur le compte partagé le détruit. Un refus côté
   serveur pour l'identité démo est un changement backend et un déploiement
   en production.

**Restent aussi au propriétaire** : les réponses à confirmer pour l'étiquette
de confidentialité ; les notes du §8 (telles quelles — ce sont celles sous
lesquelles la revue bêta a approuvé le 569 — ou amendées) — *2026-10-13 : le
§8 porte désormais deux blocs. « Les notes en vigueur » sont celles-là, et
ce sont elles qu'App Store Connect contient ; « les notes amendées » disent
que le compte démo ne peut pas être supprimé, et ne se collent **qu'une fois
la ligne « Verrou de suppression du compte démo — vérifié en production »
du §8 datée**, c'est-à-dire après le déploiement du backend et l'essai de
[demo-account-deletion-lock.md](demo-account-deletion-lock.md) §10.1* ; la boîte
`support@myweli.com`, seul contact de la page d'assistance, à confirmer
comme lue (*fait le 2026-10-28, §5*) ; la politique de confidentialité, qui ne nomme Cloudflare que
pour le stockage alors que l'API passe par lui depuis le 2026-10-07 ; les
vérifications sur l'iPhone du §11.6 sur le build retenu.

---

### 13.2 La réponse au deuxième refus, 2.3.4 et 3.1.1 (Resolution Center) — envoyée par le propriétaire, selon lui (2026-11-04)

Du 2026-11-03 ([app-review-round-2.md](app-review-round-2.md) §6), formulation approuvée
le jour même (décision 77). Le propriétaire l'envoie lui-même : le fil n'a pas d'API. En
anglais, dans le fil du refus de la soumission `45ed9726…`.

*2026-11-04 : la version est `WAITING_FOR_REVIEW` selon l'API (§13.1). **Envoyée, selon le propriétaire** : « I checked Media Manager and
sent the reply ». C'est le bloc ci-dessous, avec 719. Rien d'ici ne l'observe : le fil n'a pas d'API.*

**Tout cela doit être vrai avant l'envoi** : *rempli au 2026-11-04, chaque ligne ci-dessous. Le propriétaire n'a pas dit si Media Manager vient
avant ou après la soumission : aucun ordre n'est donné.*

- le build `<BUILD>` est attaché à la version 0.0.1, et son IPA est relue (§11.3) : sans lien
  ni `/pro/inscription` ; *fait le 2026-11-03 : IPA du 719 relue, 719 attaché et relu (§13.1)* ;
- le web est en ligne et relu avec un user agent d'iPad : les cinq pages sans les trois chemins
  (spec §12, étape 2) ; *fait le 2026-11-03, à 22:37:15 UTC (§8), avec ses limites* ;
- le film plein écran est dans **les deux** emplacements iPhone, lus dans « View All Sizes in
  Media Manager » (§13.1) ; *les deux emplacements : fait le 2026-11-03, relus par l'API. La lecture
  dans Media Manager : faite, selon le propriétaire (2026-11-04)* ;
- les notes du §8 sont collées et relues : la dernière phrase de la réponse y renvoie ; *fait le
  2026-11-03 : écrites et relues à l'identique, 3 991 octets (§13.1)* ;
- `<BUILD>` est remplacé par le numéro lu dans l'IPA : *719, le build attaché ; le texte a été remis au
  propriétaire avec ce numéro le 2026-11-03 ; envoyé, selon lui (2026-11-04)*.

**La réponse** (à envoyer telle quelle, `<BUILD>` remplacé) :

```text
Hello,

Thank you for reviewing MyWeli Pro (submission 45ed9726-1418-435b-b3e2-76726422c5d3). Build <BUILD> of version 0.0.1 is attached.

Guideline 3.1.1: we removed « S’inscrire sur myweli.com » from the sign-in screen. The app now has no registration feature and no registration link. A person without an account reads « Aucun compte MyWeli Pro n’est associé à cette adresse. », with no button or link to sign up. The app opens our website only for its support and legal pages (Profil > « Aide & Support » and « À propos »), and those pages no longer carry a link to salon registration.

Guideline 2.3.4: we replaced the app preview in both iPhone sizes. It now uses only full-screen video captures of the app, with no framing around them, plus text and touch overlays, and an end frame saying that a MyWeli Pro account is required.

The App Review notes describe how accounts work in the app.

Thank you,
Sadreddine Daher
```

*« an end frame » est dit franchement : la carte de fin (2,5 s sur fond papier) n'est pas une
capture, et le propriétaire l'a acceptée en connaissance de cause (spec §13). Le cacher
reviendrait à espérer que le relecteur ne la voie pas.*

#### La réponse au premier refus (3.1.1, 2026-10-26) — envoyée, gardée pour l'histoire

Brouillon du 2026-10-26 ([pro-app-login-only.md](pro-app-login-only.md)
§8). En anglais, dans le fil du refus, **une fois le nouveau build attaché à
la version 0.0.1** (remplacer `<BUILD>`). Il dit franchement le lien vers le
site : le cacher reviendrait à espérer que le relecteur ne le voie pas.
*2026-11-03 : ne plus l'envoyer. Il décrit ce lien, et cite 3.1.3(f).*

```text
Hello,

Thank you for reviewing MyWeli Pro (submission 45ed9726-1418-435b-b3e2-76726422c5d3).

We have removed the account registration features for businesses from the app, on iOS and Android:
- the in-app sign-up form (« Inscription Pro ») and the buttons that opened it (« Créer un compte », « S’inscrire ») are gone;
- an existing account can no longer create an additional salon in the app (« Ajouter un salon » is gone).

MyWeli Pro now only signs in to salon accounts that already exist, with an e-mail code, Apple or Google. Salons create their account on our website; the sign-in screen has one link, « S’inscrire sur myweli.com », which opens that page in Safari. The app contains no purchasing, no pricing and no choice of plan (guideline 3.1.3(f)).

Build <BUILD> of version 0.0.1 is attached, and the App Review notes describe the demo account and these changes.

Thank you,
Sadreddine Daher
```

*Envoyée le 2026-10-26 avec `<BUILD>` = 698, selon le propriétaire* — le
fil du Resolution Center n'a pas d'API : rien d'ici ne l'observe.
*2026-11-19 : son « on iOS and Android » n'est plus vrai pour Android. L'app
Android crée de nouveau le compte d'un salon (décision 116,
[pro-android-signup.md](pro-android-signup.md)) ; l'app iPhone, celle
qu'Apple relit, ne crée toujours aucun compte.*

*Si le relecteur objecte au lien* : le retirer est un seul widget
(`AuthSwitchPrompt` de `pro_login_screen.dart`) et une ligne d'essai ; le
reste de B0.11 tient sans lui. *2026-11-03 : il a objecté, et c'est fait. Le décompte était
faux : un widget, trois imports, un getter, un fichier orphelin, un commentaire faux, quatre
fichiers de tests et une image de référence ([app-review-round-2.md](app-review-round-2.md) §2).*

### 13.3 La réponse prête si la revue cite « Se connecter avec Apple »

**Ce qui s'est passé** (BACKLOG B0.1, relu le 2026-10-28 dans Sentry et Cloud
Logging). Le 2026-10-26 entre 23:36 et 23:39 UTC, trois minutes après la
nouvelle soumission, un iPhone très probablement d'Apple (Cupertino, heure du
Pacifique, noyau iOS de développement) a ouvert le build 698 : deux « Se
connecter avec Apple » ont échoué **sur l'appareil**, erreur iOS 1000, sans
aucune requête `/auth/provider/apple` au serveur ; il s'est ensuite connecté au
compte démo par code e-mail. Rien de notre côté ne produit cette erreur : le
build porte le droit `applesignin`, la production accepte `apple`, et la
connexion Apple du propriétaire sur 698 a atteint le serveur avec un jeton
accepté. Sa cause habituelle — aucun compte Apple connecté sur l'appareil —
est une déduction : l'événement n'en dit pas plus.

**Ce qui change** (B0.14, construit le 2026-10-28) : sur cette
erreur, les deux apps disent « Connexion Apple impossible sur cet appareil.
Vérifiez dans Réglages qu’un compte Apple est connecté, puis réessayez. »
([apple-signin-error-1000.md](apple-signin-error-1000.md)). Le build 698 n'en
avait rien. *2026-11-03 : B0.14 prévoyait la 0.0.2, mais il est sur `main`, et le script ne
construit que `main` : **le build de la reprise de la 0.0.1 le porte**. La réponse ci-dessous
décrit donc ce build-là, et non plus le 698.*

À envoyer **seulement si** Apple cite la connexion Apple, en anglais, dans le
fil. **Avant** :

- relire les journaux autour de l'heure qu'Apple donne — la
phrase sur le serveur n'est vraie que si aucune requête `/auth/provider/apple`
n'y figure ;
- **essayer « Continuer avec Apple » sur ce build**, sur un appareil connecté à un compte
Apple : « works on build <BUILD> » n'est vrai qu'après cet essai. La passe ciblée (§11.6) ne le
couvre que si son point 5 se joue sur le build signé, sur un appareil connecté à un compte Apple ;
*2026-11-03, selon le propriétaire : sur son iPhone, build signé 719, « Continuer avec Apple » a affiché
« Aucun compte MyWeli Pro… ». Sur un iPad, une connexion Apple réussie reste non observée (§11.6)* ;
- remplacer `<BUILD>` par le numéro lu dans l'IPA.

```text
Hello,

Thank you for testing Sign in with Apple in MyWeli Pro.

The message « Connexion Apple impossible sur cet appareil. Vérifiez dans Réglages qu’un compte Apple est connecté, puis réessayez. » appears when iOS itself returns an error before the app receives any credential (ASAuthorizationError 1000, "unknown"). Our server received no Sign in with Apple request from the review device. This error usually occurs when the device is not signed in to an Apple Account in Settings.

Sign in with Apple works on build <BUILD> on a device signed in to an Apple Account. MyWeli Pro only signs in to salon accounts that already exist, so an Apple Account that is not linked to a salon then sees « Aucun compte MyWeli Pro n’est associé à cette adresse », which is expected. To see a populated salon, please use the demo account in the App Review notes (revue@myweli.test, e-mail code).

Could you please try again on a device signed in to an Apple Account?

Thank you,
Sadreddine Daher
```

## 14 · Points ouverts et mineurs connus, non corrigés

| Point | Nature | Risque / suite |
|---|---|---|
| **1.2 — pas de « Signaler » dans « Avis » côté Pro.** `POST /reviews/{id}/report` répond 403 à tout rôle autre que `user` (`backend/routes/reviews/[id]/report.dart`). | code | Faible (le salon démo n'a probablement pas d'avis) ; atténué par la rubrique USER CONTENT des notes. Suite : autoriser le salon à signaler les avis de son propre salon + « Signaler » sur la tuile. **Corrigé** (#678, lot 6) : Propriétaire et Gérant signalent, la file admin marque « Signalé par le salon » ; en production, et **dans l'app depuis le 698** (`git show 54b02dac:mobile/lib/screens/provider/reviews/reviews_screen.dart`, relu le 2026-11-03), non « avec 0.0.2 » comme cette ligne le disait. La rubrique USER CONTENT le nomme depuis la reprise. *2026-11-03 : selon le propriétaire, le salon démo n'a aucun avis ; la phrase reste, avec une clause (décision 81, §8).* |
| **5.1.1(v) — Sign in with Apple : jetons non révoqués** à la suppression (Apple : « should » appeler `/auth/revoke`). | code + clé owner | Rarement testé en revue. Suite : capter l'`authorizationCode`, l'échanger côté serveur (clé privée Sign in with Apple, portail), révoquer à la suppression. Peut suivre le lancement. **Construit** (#679, lot 6) et en production — **inactif** tant que la clé `.p8` n'existe pas (étape du propriétaire, DEPLOYMENT.md phase C). |
| **Suppression du propriétaire : le salon garde ses coordonnées** (téléphone, WhatsApp, numéro Mobile Money, adresse) en brouillon (`provider_account_service.dart`). | décision | Divulgué par la politique et `/suppression-compte`. Suite : effacer ces champs à la suppression, garder l'historique. **Corrigé** (#677, lot 6) : effacés à la suppression, le nom et l'historique gardés ; en production. |
| **Politique de confidentialité** : pas la phrase « nos sous-traitants offrent une protection équivalente » (5.1.1(i)) ; dit « Profil → Exporter mes données » là où l'app Pro dit « Mes données ». | web (texte légal) | Une phrase + aligner le libellé (`web/app/politique-confidentialite/page.tsx`). **Corrigé** (#709, B0.4, en ligne le 2026-10-26, relu) : la phrase de protection équivalente, « Profil → Mes données » côté Pro — et ce que la relecture a trouvé en plus : depuis le 2026-10-07, Google Cloud ne voit plus que l'adresse de Cloudflare. |
| **Mode d'arrière-plan `remote-notification` inutilisé** (`UIBackgroundModes`) : le backend n'envoie jamais `content-available`. | code, optionnel | Rarement rejeté. Le retirer puis revérifier sur appareil qu'une notification arrive app tuée/en arrière-plan et que le tap route. **Retiré** (B0.9, décision 7, 2026-10-25 — #708) pour le build renvoyé : le serveur n'envoie jamais de poussée silencieuse et le gestionnaire d'arrière-plan est vide (relu, et épinglé des deux côtés) ; la vérification sur l'appareil est au §11.6. |
| ~~**Paysage non verrouillé sur iPhone** (`UISupportedInterfaceOrientations`, aucun `setPreferredOrientations`).~~ | ~~décision~~ | **Tranché et construit le 2026-10-13** : portrait seul sur iPhone, pour les deux apps (un seul `Info.plist`) ; l'iPad garde ses quatre orientations ([ios-language-and-orientation.md](ios-language-and-orientation.md)). ~~Reste ouvert : **Android**, dont le manifeste ne fixe aucune orientation.~~ **Android : portrait** depuis #682 (lot 7, B7.9) ; part avec 0.0.2. |
| **Identité démo non recréée si elle est perdue.** ~~La suppression n'est pas verrouillée ; les rendez-vous à venir de la remise à zéro n'existent qu'à J+1/J+2.~~ **Suppression verrouillée côté serveur, construit le 2026-10-13** — 403 `demo_account_locked` sur `DELETE /me/provider` ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)) — ~~**pas encore déployé en production**~~ (déployé le 2026-10-14, voir la fin de la ligne) : tant qu'il ne l'était pas, un relecteur peut encore détruire le compte, et ce sont les notes en vigueur du §8 qui se collent, pas les notes amendées (la ligne datée du §8 en décide). | code + déploiement (accord du propriétaire) | Une fois déployé et vérifié (spec §10.1), il ne reste que la perte hors produit — une opération en base, une restauration. Dans ce cas : recréer par l'app + recapturer. Faire recréer l'identité par la remise à zéro n'est pas construit ; observé le 2026-10-13 sur les dépôts en mémoire : elle continue de restaurer le salon orphelin et ne recrée rien. **Déployé en production et vu répondre dans l'app le 2026-10-14** (§8). |
| **`tool/release_build.sh` exige Secret Manager** (`MOBILE_SENTRY_DSN`). | owner | ~~Aucun build tant que la facturation est fermée.~~ *(2026-10-22 : facturation rouverte le 2026-10-06 ; le script construit.)* Prendre le DSN dans la console Sentry et construire à la main enfreindrait la règle « personne ne manipule le DSN » : décision, pas défaut. |
| **L'archive Xcode n'est pas rangée par saveur** : `build/ios/archive/Runner.xcarchive` est écrasée par le build suivant (celle du 2026-08-29 est aujourd'hui l'archive **consommateur**). | code | Contourné à la main au §11.2. Suite : que le script la renomme en `Runner-$FLAVOUR.xcarchive` et imprime les dSYM dans la commande Sentry. |
| **5.1.1(ix) — KYC et compte développeur individuel.** Pièce d'identité + photo du visage, vendeur = personne physique, société non immatriculée (`infra/legal/registration-manifest.json`). | décision | Majeur maintenu par l'audit, appliqué de façon inégale par Apple. Atténué par la rubrique IDENTITY DOCUMENTS. Si rejet : masquer le KYC et les acomptes sur iOS jusqu'au compte Organisation. Type d'adhésion à confirmer (developer.apple.com → Membership). **2026-11-03 : risque inchangé**, non cité par les deux refus, et non traité par la reprise ; compte individuel (BACKLOG B0.6, repli décidé). |
| Numéro de build = nombre de commits de **n'importe quelle** `HEAD` : un build de branche peut griller un numéro. | code, optionnel | Construire depuis `main` (§11.2). |
| ~~`CFBundleDevelopmentRegion` reste `en`.~~ | ~~code, optionnel~~ | **L'attente était fausse** : App Store Connect lisait les builds 569 et 577 comme anglais (`buildBundles.locales = ["en"]`). **Corrigé le 2026-10-13** — langue de développement `fr` et un `fr.lproj` dans le paquet ([ios-language-and-orientation.md](ios-language-and-orientation.md)) ; l'effet se lit sur le prochain build envoyé (§11.5). |
| ~~Le dialogue de suppression dit « Votre salon sera retiré de MyWeli » même à un membre d'équipe.~~ | ~~code~~ | **Corrigé** (#682, lot 7, B7.3) : la phrase suit « le compte possède un salon » ; le web en ligne, l'app avec 0.0.2. |
| Taux de sessions sans plantage perdu (sessions Sentry coupées). | assumé | L'alerte « crash-free sessions » de l'observabilité doit être revue (plantages et blocages restent signalés). *Suivi : BACKLOG B0.7 (trois alertes d'incident).* |

---

## 15 · Liens

- Le deuxième refus (2.3.4, 3.1.1, 2026-11-03) : [app-review-round-2.md](app-review-round-2.md).
- La voie compagnon (décision du 2026-10-05 ; sa lecture de 3.1.3(f) est corrigée au §2.1) :
  [pro-companion-path.md](pro-companion-path.md) — l'inventaire avant → après,
  le contrat serveur, les tests.
- Android : [play-store-forms.md](play-store-forms.md) — la table Pro de
  sécurité des données a été alignée sur le §7 le 2026-09-24.
- Compte démo : [backend-demo-review-account.md](backend-demo-review-account.md).
- Chaîne de signature et d'envoi : [mobile-store-submission.md](mobile-store-submission.md)
  (son §4 est remplacé, pour Pro, par le §7 ici).
- Saveurs iOS : [mobile-ios-flavours.md](mobile-ios-flavours.md).
- Portes de lancement : [LAUNCH.md](../LAUNCH.md) §3 et §6.2.
