# MyWeli (l'app cliente) — App Store Connect, formulaire par formulaire

| | |
|---|---|
| **Status** | **La version 0.0.1 (build 1007) est de nouveau en revue chez Apple** : envoyée le 2026-12-27 à 11:25 UTC (§11), refusée le même jour par une demande d'informations qui ne nomme aucun défaut, puis **répondue et renvoyée le 2026-12-28 à 07:38 UTC, avec le même build** (§12). État lu : « Waiting for Review », publication manuelle. Les notes de revue en place chez Apple sont celles du **§12** ; celles du §6 attendent toujours un nom de salon (décision 302). Textes écrits le 2026-12-04 d'après la spec [consumer-store-packet.md](consumer-store-packet.md) (approuvée le 2026-12-01, décisions 297 à 305) |
| **Owner** | le propriétaire : chaque saisie dans App Store Connect, et le code du compte de revue |
| **Last updated** | 2026-12-28 (**la réponse d'Apple, la nôtre et le renvoi, §12**) · 2026-12-27 (la fiche remplie, relue et envoyée en revue, §11 ; le build 1007 : fait, validé et reçu par Apple, étiqueté, §0 point 2) · 2026-12-26 (le bloc `SCREENSHOTS` des notes de revue, décision 429 ; les captures envoyées, §0 point 3 ; l'Apple ID de la fiche, §1 ; **la version de la fiche : 0.0.1, décision 462, §1** ; le texte de la fiche date du 2026-12-04) |
| **App** | « MyWeli », `com.myweli.app`, iPhone seulement (§8) |
| **BACKLOG** | B0.10, B3 |
| **Le dossier de MyWeli Pro** | [app-store-forms.md](app-store-forms.md). Deux apps, deux dossiers : ne rien recopier de l'un dans l'autre |
| **Tests** | `mobile/test/infra/app_store_forms_client_test.dart` (les textes et l'étiquette) · `consumer_site_links_test.dart` (les pages que l'app ouvre) · `ios_store_readiness_test.dart` (iPhone seulement) |

Un bloc de code est un texte à coller. INFERRED = déduit, pas lu. UNVERIFIED = illisible depuis le dépôt ;
le §10 dit qui peut le vérifier.

---

## 0 · Ce qui manque avant de soumettre

**La version est partie en revue le 2026-12-27** (§11), et de nouveau le 2026-12-28 (§12). Ce qui suit reste la liste d'avant l'envoi ; ce qui y manquait ce
jour-là est dit point par point.

1. **Des salons publics** (décision 164), et l'accord de l'un d'eux pour la revue (décision 302). **Pas fait à l'envoi :**
   l'API publique liste ce jour-là un seul salon, à Bingerville, sans acompte ; aucun accord n'est connu ici, et la
   décision 164 n'a pas de réponse.
2. **Le build client signé**, lu avec le §9, puis essayé sur un iPhone. **Ce n'est pas le build 1005 :** il dit
   0.0.2, le numéro de MyWeli Pro, et l'app cliente porte le sien, **0.0.1** (décisions 462 et 465, 2026-12-26,
   [store-version-per-app.md](store-version-per-app.md)). Le build à soumettre est le prochain, coupé après la fusion de ce
   changement ; le script relit dans l'IPA le numéro de version et le numéro de build avant de dire comment l'envoyer.
   **Fait le 2026-12-27 : le build 1007**, coupé par le propriétaire depuis `main` `f9389e3d`, après la fusion (#1036).
   Son IPA dit `com.myweli.app`, version 0.0.1, build 1007. Apple l'a validé, a reçu son envoi et l'a traité sans
   erreur (« BUILD-STATUS: VALID ») ; son étiquette `store/ios/consumer/1007` est faite
   ([store-version-per-app.md](store-version-per-app.md) §15). **La lecture du §9 est faite sur
   cette IPA le même jour**, tout est conforme (§9), et le build est rattaché à la version renommée (§1). **L'essai sur un iPhone
   est fait par le propriétaire le même jour, un quart d'heure après l'envoi** (§11). Ce point est fermé.
3. **Les captures d'écran** (lot B4) — **fait le 2026-12-26 : envoyées et relues, ce point est fermé** (la fin de ce
   point dit comment). iPhone seulement, aucune d'iPad. Leur plan est écrit et approuvé (2026-12-23,
   décisions 417 à 421) : [consumer-app-store-screenshots.md](consumer-app-store-screenshots.md). Elles devaient montrer de
   vrais salons publics, chacun avec son accord écrit, et attendre le point 1. Le 2026-12-24 le propriétaire a demandé
   des salons inventés pour le premier jeu : cette voie est le §19 du plan, approuvée le même jour (décisions 423 à 429),
   la source des photos comprise (décision 425, « Go ahead ») ; les deux dernières couvertures sont choisies le même jour. L'outil qui remplit
   le serveur local est construit et essayé sur ce Mac (§19.10 du plan). Un essai à blanc a eu lieu le 2026-12-25
   (§19.11 du plan) : les six cadres ont été capturés dans le simulateur, sur un serveur de ce Mac, pour essayer la
   marche à suivre. **La prise de vue a eu lieu le 2026-12-26** (§19.13 du plan), sur le mot du propriétaire : six
   cadres, pris depuis `main` `6dfde615`, sur un serveur de ce Mac, avec les six salons inventés et la vraie carte. Le
   propriétaire a validé le jeu le même jour (« Approve the set »). L'envoi attendait son accord. Le build 1005 (`main` `b46194ae`) est fait le 2026-12-26 et comparé au commit de
   la prise de vue : aucun fichier de l'app ne diffère, aucun cadre n'est repris (§19.14 du plan). **Les captures sont envoyées le même
   jour**, sur le mot du propriétaire (« Upload the frames ») : six à chacune des deux tailles (1206 × 2622, la seule
   qu'App Store Connect exige, et 1320 × 2868), dans l'ordre 01 → 06, sur la version en préparation, en français.
   Chacune est relue dans App Store Connect (nom du fichier, taille en octets, somme MD5, dimensions, état
   `COMPLETE`) et comparée au fichier validé : **douze sur douze** (§19.15 du plan). Rien d'autre n'est écrit sur la
   fiche, et rien n'est soumis. Pour les retirer : « Remove All » sur chaque jeu. Le build 1005 étant mis de côté
   (point 2), le commit du prochain build sera comparé de nouveau à celui de la prise de vue ; aucun cadre ne montre un
   numéro de version. **Comparé le 2026-12-27 :** du commit de la prise de vue (`6dfde615`) à celui du build 1007
   (`f9389e3d`), rien de ce dont l'app est faite ne diffère, sauf un commentaire dans le pubspec : aucun cadre n'est
   repris (§19.17 du plan).
4. **La politique de confidentialité en ligne** avec la phrase sur la commune trouvée par « Près de moi »
   (décision 300), **avant** de saisir l'étiquette du §5. *(La phrase était en ligne le 2026-12-23 ; l'étiquette est
   saisie et publiée le 2026-12-27, §11.)*

Le compte de revue est en production depuis le 2026-12-04 ([client-review-account.md](client-review-account.md) §16).

---

## 1 · La fiche de l'app

| Champ | Valeur |
|---|---|
| Fiche | « MyWeli », créée avant le 2026-10-05, état « Prepare for Submission ». Son Apple ID : **6805271863**, lu dans App Store Connect le 2026-12-26, à l'envoi des captures ; l'état lu ce jour-là est le même, et la version y porte encore « 1.0 ». **« Waiting for Review » depuis le 2026-12-27** (§11) |
| **Version** | la fiche dit « 1.0 ». **La renommer en « 0.0.1 »**, le numéro que l'app cliente porte dans les stores (décision 462 du 2026-12-26, qui remplace la 163 ; [store-version-per-app.md](store-version-per-app.md)) : App Store Connect ne propose à une version que les builds du même numéro. Ce numéro est la ligne `consumer:` de `mobile/store_versions.yaml`, et le test le compare à cette ligne. La ligne `version:` de `mobile/pubspec.yaml`, commune aux deux apps (0.0.2), ne sert plus aux builds de store. Les builds 978 et 1005, coupés avant ce changement, disent 0.0.2 : ils ne sont pas soumis. **Le build 1007 (2026-12-27) dit 0.0.1** et Apple l'a reçu : c'est celui à rattacher. **Fait le même jour par le propriétaire :** la version renommée, le build 1007 rattaché, relus dans App Store Connect |
| Langue principale | **Français** (fr-FR) |
| Identifiant de lot | `com.myweli.app` |
| Copyright | « 2026 Sadr Eddine Daher », comme Pro, jusqu'à l'immatriculation de la société |

---

## 2 · Textes de la fiche

Approuvés par le propriétaire le 2026-12-01 (décision 298). Apple compte les **mots-clés en octets**, le reste en
caractères.

| Champ | Limite | Texte | Caractères | Octets |
|---|---|---|---|---|
| **Nom** | 30 car. | `MyWeli` | 6 | 6 |
| **Sous-titre** | 30 car. | `Réservez votre salon de beauté` | 30 | 32 |
| **Texte promotionnel** | 170 car. | `Coiffure, barbier, onglerie, spa, massage : trouvez un salon à Abidjan, choisissez un créneau et envoyez votre demande en quelques secondes, sans appel.` | 152 | 154 |
| **Mots-clés** | **100 octets** | `coiffure,tresses,locks,barbier,onglerie,ongles,manucure,spa,massage,coiffeur,rendez-vous,Abidjan` | 96 | 96 |
| **Description** | 4000 car. | ci-dessous | 953 | 984 |

Les mots-clés ne répètent aucun mot du nom ni du sous-titre, qu'Apple indexe déjà, et ne nomment aucun concurrent
(2.3.7). « Nouveautés » n'existe pas pour une première version.

**Description** (coller telle quelle ; texte brut, l'App Store n'interprète pas le Markdown) :

```text
Trouvez un salon de beauté à Abidjan — coiffure, barbier, onglerie, spa, massage — et demandez votre rendez-vous en quelques secondes, sans appel.

RÉSERVEZ QUAND VOUS VOULEZ
Les créneaux affichés sont ceux du salon, en temps réel. Choisissez vos prestations, la personne qui s’occupera de vous si vous le souhaitez, et votre horaire. Le salon confirme votre demande, et vous en êtes prévenu.

COMPAREZ AVANT DE CHOISIR
Photos, réalisations avant/après, avis de clients venus au salon, équipe, tarifs en FCFA et position sur la carte : chaque salon se présente.

SUIVEZ VOS RENDEZ-VOUS
Vos réservations, leurs rappels et l’historique de vos visites, au même endroit. Reportez ou annulez selon les règles du salon.

PAYEZ COMME D’HABITUDE
Si le salon demande un acompte, vous le réglez directement au salon par Mobile Money, puis vous joignez la preuve dans l’app. MyWeli ne détient jamais votre argent.

SANS PUBLICITÉ
Aucune publicité, aucun profilage.
```

(953 caractères / 984 octets, 16 lignes.)

**Ce qui rend chaque phrase vraie**, à relire quand l'un de ces écrans change :

| Phrase | Dans l'app |
|---|---|
| « à Abidjan » | `LocalityProvider` ne liste que les communes d'Abidjan. Une autre ville, et le texte change |
| les cinq métiers | `salon_categories.dart` |
| « demandez », « Le salon confirme votre demande, et vous en êtes prévenu » | une réservation naît `pending` ; le serveur prévient quand le salon accepte (`bookingConfirmed`) |
| « Les créneaux affichés sont ceux du salon, en temps réel », « la personne qui s'occupera de vous » | la page de réservation, `booking_hub_screen.dart` |
| « Photos, réalisations avant/après, avis, équipe, tarifs en FCFA, carte : chaque salon se présente » | la page du salon, `provider_detail_screen.dart`. Chaque partie s'affiche quand le salon l'a remplie |
| « avis de clients venus au salon » | un avis demande un rendez-vous terminé |
| « leurs rappels » | 24 h et 2 h avant, en notification et dans « Actu » |
| « Reportez ou annulez selon les règles du salon » | « Reporter » et « Annuler le rendez-vous », `appointment_detail_screen.dart` |
| « vous joignez la preuve dans l'app », « MyWeli ne détient jamais votre argent » | `deposit_payment_sheet.dart` |
| « Aucune publicité, aucun profilage » | aucun SDK de publicité ni de mesure ; la politique le dit aussi |

**Volontairement absent :** toute invitation aux salons (« Vous êtes un salon ? »). MyWeli Pro sur iPhone ne crée
pas de compte, et un lien de la fiche vers une inscription est ce qu'Apple a refusé à Pro deux fois (3.1.1).

---

## 3 · Adresses et catégorie

| Champ | Valeur | Pourquoi |
|---|---|---|
| **URL d'assistance** (obligatoire) | `https://myweli.com/support` | ouverte par Profil → « Aide & Support » |
| **Politique de confidentialité** (obligatoire) | `https://myweli.com/politique-confidentialite` | liée par Profil → « À propos » et sous les boutons de connexion |
| URL marketing (facultative) | **vide** | comme Pro : la page d'accueil mène à l'inscription des salons en un geste |
| **Catégorie principale** | **Lifestyle** (« Style de vie ») | décision 299. Apple n'a pas de catégorie beauté |
| Catégorie secondaire | **aucune** | « Health & Fitness » promettrait de la santé |

---

## 4 · Classification par âge

Le même questionnaire que Pro ([app-store-forms.md](app-store-forms.md) §6), plus les deux questions dues avant le
2027-01-12. Répondre selon le libellé à l'écran ; si une question n'est pas dans ce tableau : **STOP**.

| Question | Réponse | Pourquoi |
|---|---|---|
| Parental Controls · Age Assurance | **No** · **No** | — |
| Unrestricted Web Access | **No** | aucune page web dans l'app ; les liens s'ouvrent dans le navigateur |
| **User-Generated Content** | **Yes** | des avis publics, avec texte et photos |
| Social Media · Social Media Disabled for Users Under 13 | **No** · **No** | aucun fil ; un avis reste sur la page du salon |
| Messaging and Chat | **No** | aucune messagerie entre utilisateurs |
| Advertising | **No** | aucune publicité |
| **Shared Location** | **No** | les coordonnées du client ne sont jamais envoyées, donc partagées avec personne |
| **Dating and Relationships** | **No** | — |
| Profanity or Crude Humor · Horror/Fear · Alcohol, Tobacco, or Drug Use | **None** | — |
| Medical or Treatment Information · Health or Wellness Topics | **None** · **No** | « Massage & bien-être » est une prestation vendue par un salon ; l'app ne donne aucun conseil |
| Sexualité ou nudité · Violence (toutes) | **None** | — |
| Gambling · Loot Boxes · Simulated Gambling · Contests | **No** · **No** · **None** · **None** | — |
| Made for Kids | **No** | — |
| Age Categories and Override | **Not Applicable** | ni les CGU ni la politique ne fixent d'âge minimum |

Résultat attendu : **4+** (INFERRED, Apple le calcule). Plus haut à cause des avis : l'accepter. **Lu le 2026-12-27, après la
saisie : 4+** (172 pays ; le Brésil, la Corée et le Vietnam ont leur propre classe, « 00+ » au Vietnam).

---

## 5 · Confidentialité de l'app (App Privacy)

**À saisir seulement quand la phrase de la décision 300 est en ligne** (§0, point 4). Ne rien reprendre de
l'étiquette de Pro : ce n'est pas la même app.

Les règles :

- **« Collecter »** = quitter le téléphone et être gardé au-delà de la requête. Nos journaux de requêtes gardent chaque
  adresse demandée 30 jours : ils comptent.
- **Les bibliothèques des autres comptent aussi.** Apple demande les pratiques des « third-party partners whose code you
  integrate into your app » ([App privacy details](https://developer.apple.com/app-store/app-privacy-details/), lu le
  2026-12-04). Google, Firebase et Sentry déclarent les leurs dans un fichier que l'app contient : le §5.4 les reprend.
- **Suivi (tracking) : aucun, pour toute ligne.** Pas de SDK de publicité, d'analyse ni d'attribution ;
  `NSPrivacyTracking = false`, chez nous comme dans les 35 fichiers de l'app.
- **Finalité : « App Functionality »**, et « Analytics » seulement là où Google le déclare pour ses propres bibliothèques.
  MyWeli ne mesure rien.

« Do you or your third-party partners collect data from this app? » → **Yes**.

**Saisie et publiée le 2026-12-27** (§11) : les dix-sept types relus sur la page et comparés à ces tableaux, aucun écart.

### 5.1 Données liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app cliente |
|---|---|---|---|---|---|---|
| Contact Info | **Name** | Oui | Oui | Non | App Functionality | le nom du compte, public sur un avis, lu par le salon où l'on réserve |
| Contact Info | **Email Address** | Oui | Oui | Non | App Functionality | l'adresse de connexion (une adresse relais avec Apple) |
| Contact Info | **Phone Number** | Oui | Oui | Non | App Functionality | demandé après toute connexion ; le salon où l'on réserve le lit sur ce rendez-vous, pour joindre le client (décision 297) |
| Financial Info | **Other Financial Info** | Oui | Oui | Non | App Functionality | le contenu de la preuve d'acompte : un transfert Mobile Money, avec son numéro et son montant |
| Location | **Coarse Location** | Oui | Oui | Non | App Functionality | la commune trouvée par « Près de moi », 30 jours dans les journaux de requêtes, sans le compte (décision 300) ; CARTO voit la zone de la carte. **« Lié » à cause de Google :** sa connexion peut estimer une région d'après l'adresse IP, contre la fraude |
| User Content | **Photos or Videos** | Oui | Oui | Non | App Functionality | photo de profil, photos d'avis, preuve d'acompte |
| User Content | **Other User Content** | Oui | Oui | Non | App Functionality | le texte et la note d'un avis, les notes d'une réservation, le motif d'un signalement |
| Identifiers | **User ID** | Oui | Oui | Non | App Functionality · Analytics | l'identifiant du compte, celui de Google ou d'Apple ; « Analytics » : la connexion Google |
| Identifiers | **Device ID** | Oui | Oui | Non | App Functionality · Analytics | le jeton de notification (FCM), l'identifiant d'installation de Firebase ; « Analytics » : la connexion Google |
| Purchases | **Purchase History** | Oui | Oui | Non | App Functionality | chaque réservation : salon, prestations, prix, acompte |
| Usage Data | **Other Usage Data** | Oui | Oui | Non | App Functionality · Analytics | les favoris et les notifications lues, gardés avec le compte ; « Analytics » : la connexion Google |
| Other Data | **Other Data Types** | Oui | Oui | Non | App Functionality · Analytics | la connexion Google et Firebase ; une empreinte de l'adresse IP, deux jours au plus, contre les tentatives de connexion répétées |

### 5.2 Données non liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app cliente |
|---|---|---|---|---|---|---|
| Search History | **Search History** | Oui | **Non** | Non | App Functionality | le texte cherché, 30 jours dans les journaux de requêtes, envoyé sans le compte |
| Usage Data | **Product Interaction** | Oui | **Non** | Non | App Functionality | les mêmes journaux gardent l'adresse de chaque salon ouvert et une ligne à chaque lancement (la version de l'app), sans le compte |
| Diagnostics | **Crash Data** | Oui | **Non** | Non | App Functionality | Sentry ; `beforeSend` retire l'utilisateur, le fil d'Ariane, la requête et les extras |
| Diagnostics | **Performance Data** | Oui | **Non** | Non | App Functionality | les blocages de l'app (app hangs) de Sentry |
| Diagnostics | **Other Diagnostic Data** | Oui | **Non** | Non | App Functionality · Analytics | Sentry ; Firebase et son module d'envoi, qui notent le modèle du téléphone et la version de leur code |

**Ce qui tient « non lié » :** la recherche et les pages de salon partent par le client sans session, sans coordonnées ni
en-tête, et un essai le lit à la sortie de l'app. Pour Sentry, `beforeSend` vaut pour les erreurs du code Dart ; ce que le SDK
natif met dans un plantage natif est UNVERIFIED (§10), comme pour l'étiquette publiée de Pro.

### 5.3 Non déclaré, et pourquoi

- **Precise Location :** les coordonnées ne quittent jamais le téléphone.
- **Physical Address :** jamais demandée.
- **Payment Info :** ni carte ni compte. Le transfert est dans « Other Financial Info ».
- **Health, Fitness, Contacts, Emails or Text Messages, Audio, Gameplay, Customer Support, Browsing History,
  Advertising Data, Sensitive Info :** rien.

### 5.4 Ce que déclarent les bibliothèques, et notre réponse

Lu le 2026-12-04 dans les 35 `PrivacyInfo.xcprivacy` de l'app cliente construite depuis `55bd8628` (non signée). Aucun ne déclare
de suivi. Les autres ne déclarent aucune collecte.

| Bibliothèque | Ce que son fichier déclare | Notre ligne |
|---|---|---|
| Google Sign-In | liés : Name, Email Address, Phone Number, Coarse Location (App Functionality) ; User ID, Other Data Types (App Functionality, Analytics) ; Device ID, Other Usage Data (Analytics) | §5.1 |
| Firebase Messaging | non liés : Device ID, Other Diagnostic Data (App Functionality) ; Other Data Types (Analytics) | §5.1, §5.2 |
| Firebase Installations · Google Data Transport | non lié : Other Diagnostic Data (Analytics) | §5.2 |
| Sentry | non liés : Crash Data, Performance Data, Other Diagnostic Data (App Functionality) | §5.2 |

Quand un type est lié chez l'un et pas chez l'autre, l'étiquette n'a qu'une ligne : « lié ». Le §9 relit ces fichiers dans
l'IPA signée et refuse tout type qui n'est pas ici.

**Décision 328, répondue le 2026-12-04 (« Yes, as recommended ») :** déclarer aussi ce que déclarent ces bibliothèques. Cela met
« Analytics » et une position « liée » sur la fiche publique, alors que MyWeli ne mesure rien : c'est Google qui le fait, à sa
connexion, et la politique le dit. L'autre choix était de s'en tenir à ce que fait notre code, comme l'étiquette publiée de
MyWeli Pro. Les favoris, l'empreinte de l'adresse IP et « Product Interaction » sont dans l'étiquette de toute façon : c'est nous.

---

## 6 · Informations pour la revue (App Review Information)

| Champ | Valeur |
|---|---|
| **Connexion requise** (Sign-in required) | **coché** |
| **Nom d'utilisateur** | `revue.client@myweli.test` |
| **Mot de passe** | le code à 6 chiffres `DEMO_CLIENT_CODE`. **Jamais dans le dépôt ni dans un chat** : le propriétaire le lit et le tape lui-même |
| Prénom, nom, téléphone, e-mail | ceux du propriétaire, comme pour Pro (téléphone avec l'indicatif) |
| Pièce jointe | aucune |

Le code se lit dans Secret Manager (console Google Cloud, projet `myweli`), ou dans une fenêtre Terminal du Mac, **pas
dans le panneau Terminal de Claude**, que Claude peut lire :

```
gcloud secrets versions access latest --secret=DEMO_CLIENT_CODE --project myweli
```

Le Terminal peut afficher un `%` après le code : il n'en fait pas partie.

**La page de la version affiche ce code en clair** (vu le 2026-12-27) : ne jamais faire ni partager de capture de cette
section.

**Il reste en place entre deux revues :** Google demande un accès qui marche toujours. Pour fermer le compte :
[client-review-account.md](client-review-account.md) §6.

**Ce qui est dans App Store Connect n'est pas le texte ci-dessous.** Depuis le 2026-12-28, les notes en place sont celles du
**§12**, écrites pour répondre à Apple ; du 27 au 28, c'était le texte ci-dessous avec deux phrases changées (§11). Aucune des
deux versions ne nomme de salon. À la prochaine soumission, partir de ce qu'App Store Connect affiche : il reprend en
principe les notes sur la version suivante (INFERRED). Il accepte de les enregistrer pendant « Waiting for Review ».

**Avant de coller les notes :**

1. le salon est public, il est d'accord, et **il ne demande pas d'acompte** : sinon, la réservation faite, l'app demande
   au relecteur un acompte à verser à ce salon, et lui laisse une réservation dont l'acompte est dû (décision 416) ;
2. remplacer `<SALON>` par son nom, tel qu'il s'affiche dans l'app, **dans App Store Connect, pas dans ce fichier** ;
3. se connecter avec ce compte sur le build de TestFlight, et faire le chemin des notes jusqu'au bout ;
4. relire le bloc `SCREENSHOTS` : il n'est vrai que si les captures de la fiche sont celles des salons inventés pour
   elles ([plan des captures](consumer-app-store-screenshots.md) §19) **et** si les salons que montre l'app sont de vrais
   salons publics (décision 164, §0 point 1).

**Notes** (à coller une fois `<SALON>` remplacé). Poids : **2 979 octets** (2 924 caractères) sur 4 000,
`<SALON>` compris :

```text
MyWeli is a booking app for beauty salons in Abidjan, Côte d'Ivoire (hair, barber, nails, spa, massage). The app is in French.

NO ACCOUNT NEEDED TO BROWSE
Salons, services, prices in FCFA, team, reviews and the map are all visible signed out. The tabs are « Accueil », « Carte », « Rendez-vous » and « Actu »; the profile is the person icon at the top right of « Accueil ».

SCREENSHOTS
The screenshots on the store page show demonstration salons made for them. The salons you will find in the app are real.

SIGN-IN (to book, keep favourites, see bookings)
Tap the person icon at the top right of « Accueil », then « Se connecter ». Enter the user name above under « Votre e-mail », tap « Continuer avec e-mail », enter the password above in « Code à 6 chiffres », tap « Se connecter ». The code is fixed and reusable; no e-mail is sent. This account cannot change its e-mail address or publish a review: the app answers « Compte de démonstration — cette action est désactivée. » Everything else works. « Continuer avec Apple » and « Continuer avec Google » open an ordinary account; the app then asks for a phone number, which the booked salon uses to reach the client. No SMS is sent.

BOOKING
Please book at <SALON>, which knows about the review, for a later day, at 9:00 or after. The booking shows « En attente » until the salon accepts it in its own app. Please cancel it afterwards: « Rendez-vous », the booking, « Annuler le rendez-vous ». A test booking left there is cancelled automatically, by the next morning in Abidjan (UTC) at the latest.

PAYMENTS
MyWeli sells nothing in the app. Some salons ask for a deposit for the service, paid outside the app directly to the salon by Mobile Money; MyWeli never handles the money. The client may attach a screenshot of the transfer as proof. These are services used in person, in the salon (guideline 3.1.3(e)). The salon above asks for no deposit.

USER CONTENT
Reviews come only from clients whose booking was completed. Each review has « Signaler »; MyWeli's team reads the reports and hides reviews that break the rules in our terms (myweli.com/cgu). There is no messaging between users, so there is nothing to block. Clients reach us from Profil > « Aide & Support ».

LOCATION
Location is asked only when the client taps « Près de moi », « Continuer » on the map, or the map's location button. The coordinates never leave the phone: the app picks the nearest commune itself and sends only the commune's name. The salons are all in Abidjan: from elsewhere, please refuse location, or the map opens on your own position, with no salon around it.

ACCOUNT DELETION
Profil (the person icon) > « Supprimer mon compte », then type SUPPRIMER and tap « Supprimer définitivement ». A future booking must be cancelled first. The review account can be deleted for real: signing in again with the same details opens a new one. Also at https://myweli.com/suppression-compte.
```

Chaque « … » de ces notes est comparé au bouton, au champ ou à l'onglet de l'app qui le porte. Renommé, il fait échouer l'essai.

Le bloc `SCREENSHOTS` est la phrase de la décision 429, approuvée par le propriétaire le 2026-12-26 (« Approve the
sentence »). L'essai le tient mot pour mot tant que les cadres des captures portent les salons inventés du plan (§19),
et il échoue aussi dans l'autre sens : des cadres pris sur de vrais salons, et le bloc resté là. Il ne voit ni les
images réellement envoyées à App Store Connect, ni si les salons de l'app sont publics.

---

## 7 · Conformité, prix, disponibilité

| Formulaire | Réponse | Pourquoi |
|---|---|---|
| **Conformité export** | répondue par le binaire : `ITSAppUsesNonExemptEncryption = false` | HTTPS du système seulement |
| **Droits sur le contenu** | « **Oui**, et j'ai les droits nécessaires » | contenu publié par les salons et les clients sous les CGU ; fonds de carte avec leur mention |
| **Prix** | **Gratuit** | aucun achat intégré |
| **Disponibilité** | **tous les pays possibles**, comme Pro (décision 303) | les salons sont à Abidjan, et la fiche le dit |
| **Apps iPhone sur Mac · Apple Vision Pro** | **décochés** | jamais essayé, comme Pro |
| **Statut de professionnel (DSA)** | celui du compte, déjà déclaré (app-store-forms §9.1) | **relu le 2026-12-27 pour cette app :** « non-trader », comme Pro ; rien n'est changé |
| **Chine continentale : Security Assessment** | **No** | la question vise la messagerie chiffrée de bout en bout et la diffusion de contenu fait par IA : l'app n'a ni l'une ni l'autre, ses boutons ouvrent WhatsApp |
| **Chine continentale : AI Generated or Synthetic Content** | **No** | aucun service d'IA dans l'app ni sur le serveur. **Une messagerie ou une fonction d'IA ajoutée plus tard change ces deux réponses d'abord** |
| **Publication** | **manuelle** | l'approbation ne doit rien publier seule |

---

## 8 · iPhone seulement (décision 162)

`TARGETED_DEVICE_FAMILY = 1` pour les six configurations de `com.myweli.app`, écrites par
`mobile/ios/tool/setup_flavours.rb` : aucune capture d'iPad, et aucune mise en page d'iPad jamais essayée devant un
relecteur. Une famille d'appareils s'ajoute plus tard ; livrée, elle ne se retire pas. App Review peut quand même ouvrir
l'app sur un iPad, en mode compatibilité (INFERRED) : il n'y a rien à faire.

---

## 9 · Vérifier l'IPA, avant tout envoi

Le build se fait comme celui de Pro (app-store-forms §11.2), avec la saveur cliente : `./tool/release_build.sh ios
consumer`.

```bash
cd "/Users/sadreddinedaher/beauty app/mobile"
IPA=build/ios/ipa/MyWeli-consumer.ipa
test -f "$IPA" && echo "IPA : $(stat -f '%Sm' "$IPA")" || echo "ÉCHEC : pas d’IPA, rien de ce qui suit ne compte"
unzip -p "$IPA" Payload/Runner.app/Info.plist | plutil -p - | grep -E -A3 'CFBundleIdentifier|CFBundleName|CFBundleShortVersionString|CFBundleVersion|CFBundleLocalizations|CFBundleDevelopmentRegion|CFBundleURLSchemes|UISupportedInterfaceOrientations"|UIDeviceFamily|UsageDescription|ITSAppUsesNonExempt'
unzip -l "$IPA" | grep -oE 'Payload/Runner\.app/[^/]+\.lproj/' | sort -u
unzip -l "$IPA" | grep -cE 'DKImagePickerController|DKPhotoGallery'
D=$(mktemp -d) && unzip -q "$IPA" -d "$D" && codesign -d --entitlements - "$D/Payload/Runner.app"
```

*Sans commentaire dans le bloc, exprès : le Terminal du Mac (zsh) ne les comprend pas, et une apostrophe dans l'un d'eux
arrêtait tout le reste sans rien dire.*

Puis les textes du binaire. Les phrases de MyWeli Pro n'y sont pas, celles de l'app cliente y sont, et `https://myweli.com` n'y
paraît que pour les cinq pages :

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
gone = ["Espace Pro", "/pro/dashboard", "Profil du salon", "Mes salons", "Utiliser ma position", "/pro/inscription", "S’inscrire", "FCFA par mois", "Fonctionnalité à venir"]
witnesses = ["/politique-confidentialite", "/cgu", "/mentions-legales", "/suppression-compte", "/support", "Près de moi", "Supprimer mon compte", "Réservation envoyée · en attente de confirmation du salon", "Compte de démonstration — cette action est désactivée."]
pages = {m.decode() for m in re.findall(rb"https://myweli\.com[/a-z-]*", b)}
bad = [p for p in gone if n(p)] + ["manque : " + p for p in witnesses if not n(p)]
bad += ["page de trop : " + p for p in sorted(pages - {"https://myweli.com" + w for w in witnesses if w.startswith("/")})]
print("ÉCHEC :", bad) if bad else print("OK :", len(gone), "phrases à 0,", len(witnesses), "témoins présents")
'
```

Enfin, ce que déclarent les bibliothèques (§5.4). Tout type absent de notre étiquette, ou déclaré « lié » ou « Analytics » sans
l'être chez nous, est refusé :

```bash
python3 - "$IPA" <<'FIN'
import plistlib, sys, zipfile
label = {
    "Name": "lié AppFunctionality",
    "EmailAddress": "lié AppFunctionality",
    "PhoneNumber": "lié AppFunctionality",
    "OtherFinancialInfo": "lié AppFunctionality",
    "CoarseLocation": "lié AppFunctionality",
    "PhotosorVideos": "lié AppFunctionality",
    "OtherUserContent": "lié AppFunctionality",
    "UserID": "lié AppFunctionality Analytics",
    "DeviceID": "lié AppFunctionality Analytics",
    "PurchaseHistory": "lié AppFunctionality",
    "OtherUsageData": "lié AppFunctionality Analytics",
    "OtherDataTypes": "lié AppFunctionality Analytics",
    "SearchHistory": "AppFunctionality",
    "ProductInteraction": "AppFunctionality",
    "CrashData": "AppFunctionality",
    "PerformanceData": "AppFunctionality",
    "OtherDiagnosticData": "AppFunctionality Analytics",
}
key = "NSPrivacyCollectedDataType"
bad, read = set(), 0
z = zipfile.ZipFile(sys.argv[1])
for name in z.namelist():
    if not name.endswith("PrivacyInfo.xcprivacy"): continue
    read += 1
    d = plistlib.loads(z.read(name))
    if d.get("NSPrivacyTracking") or d.get("NSPrivacyTrackingDomains"): bad.add("suivi : " + name)
    for t in d.get(key + "s") or []:
        kind = t[key].replace(key, "")
        if kind not in label: bad.add("non déclaré : " + kind); continue
        if t.get(key + "Tracking"): bad.add("suivi : " + kind)
        if t.get(key + "Linked") and "lié" not in label[kind].split(): bad.add("lié : " + kind)
        for p in t.get(key + "Purposes") or []:
            if p.replace(key + "Purpose", "") not in label[kind].split(): bad.add("finalité : " + kind + " " + p)
if read < 30: bad.add("trop peu de fichiers lus : " + str(read))
print("ÉCHEC :", sorted(bad)) if bad else print("OK :", read, "fichiers lus, tout est dans l’étiquette")
FIN
```

| Attendu | Valeur |
|---|---|
| `CFBundleIdentifier` · `CFBundleName` | `com.myweli.app` · `MyWeli` |
| `CFBundleShortVersionString` | le numéro de la version dans App Store Connect (§1) |
| `UIDeviceFamily` | **`[1]`** |
| `CFBundleLocalizations` · `CFBundleDevelopmentRegion` | `[fr]` · `fr` |
| dossiers de langue | `Base.lproj` et `fr.lproj`, aucun autre |
| orientations de l'iPhone | portrait seul |
| position, « pendant l'utilisation » | « MyWeli utilise votre position pour afficher les salons autour de vous sur la carte et trouver votre commune. » |
| position, « toujours » | présente, jamais demandée : Apple refuse l'envoi sans elle |
| appareil photo | « MyWeli utilise l’appareil photo pour vos photos d’avis, votre photo de profil et la photo de votre justificatif d’acompte. » |
| photos | « MyWeli accède à vos photos pour vos photos d’avis, votre photo de profil et votre justificatif d’acompte. » |
| calendrier | les deux clés, « MyWeli ajoute vos rendez-vous à votre calendrier. » |
| `CFBundleURLSchemes` | `com.googleusercontent.apps.731308991240-ah75c2bvv4ojfipa7crlj38n7rdg60fv`, celui de l'app cliente |
| `ITSAppUsesNonExemptEncryption` | `false` |
| DK… | **0** |
| textes du binaire | `OK : 9 phrases à 0, 9 témoins présents` |
| fichiers des bibliothèques | `OK : 35 fichiers lus, tout est dans l’étiquette` (le nombre peut bouger avec une mise à jour) |
| droits (entitlements) | `aps-environment = production`, `com.apple.developer.applesignin`, `get-task-allow = false` |
| icône | celle de l'app cliente, regardée sur l'iPhone |
| symboles Sentry | envoyés (`release_build.sh` imprime les commandes) |

**Ce qui a été vu le 2026-12-04,** sur des builds **non signés** (`flutter build ios --release --no-codesign`, avec les *defines*
de l'API, `--obfuscate`) ; rien n'a été envoyé :

- **l'app cliente** (`198df834`, puis `55bd8628`) **: `OK`** aux deux scripts, et toutes les valeurs du tableau, sauf les droits,
  l'icône et les symboles, qui demandent le build signé. Avant ce jour, `UIDeviceFamily` valait `[1, 2]` ;
- **MyWeli Pro : `ÉCHEC`** au script des textes, sur ses cinq phrases et sur la phrase de réservation qui manque ;
- **`ÉCHEC`** aussi sur un fichier tronqué, et sur le fichier de l'app cliente avec une sixième page du site et « Espace Pro »
  ajoutés à la fin ;
- **l'étiquette d'avant la revue : `ÉCHEC`** au script des bibliothèques, sur les types que Google, Firebase et Sentry déclarent.

Ce n'est pas la lecture qui compte : celle-là se fait sur l'IPA signée, avant l'envoi.

**La lecture qui compte, le 2026-12-27,** sur l'IPA **signée** du build 1007 : `com.myweli.app`, « MyWeli », 0.0.1, iPhone
seulement, `fr` ; les phrases d'autorisation du tableau ; DK… à 0 ; les droits du tableau ; `OK : 9 phrases à 0, 9 témoins
présents` ; `OK : 35 fichiers lus, tout est dans l’étiquette`. Les symboles et la table d'obfuscation sont envoyés à Sentry par
le propriétaire le même jour (10:41 à 10:44 UTC), et relus sur le serveur de Sentry. **Pas regardée : l'icône sur un iPhone.**

Un seul écart : on ne l'envoie pas.

---

## 10 · Pas vérifié, et comment le vérifier

| Quoi | Comment |
|---|---|
| ~~L'Apple ID de la fiche et son état~~ | lus le 2026-12-26 dans App Store Connect, à l'envoi des captures (§1) |
| ~~La classification qu'Apple calcule~~ | 4+, lu le 2026-12-27 (§4) |
| Ce que le SDK natif de Sentry met dans un plantage | un plantage natif sur un build d'essai, lu dans Sentry |
| Que les apps de réservation du métier sont dans « Lifestyle » | leurs fiches, à la saisie |
| ~~Le statut DSA pour cette app~~ | « non-trader », lu le 2026-12-27 (§7) |
| Que le code saisi dans la fiche est le bon | il a six chiffres ; il n'est pas comparé au secret. La connexion du propriétaire avec ce compte marche (§11) : le code marche ; que la fiche porte le même est déduit |
| ~~Que le build 1007 marche sur un iPhone~~ | essayé par le propriétaire le 2026-12-27 (§11) |
| ~~Que les notes de revue s'enregistrent pendant « Waiting for Review »~~ | oui, fait et relu le 2026-12-27 (§11). Qu'un relecteur déjà passé les lise : UNVERIFIED |
| Qu'Apple accepte la réponse du §12, sans moyen de bloquer une personne | sa prochaine réponse |
| Que le relecteur ouvre les deux enregistrements | rien ne le dit ; ils sont visibles dans le fil, relus après l'envoi |

---

## 11 · Saisie et envoi en revue (2026-12-27)

Tout est relu dans App Store Connect après rechargement de chaque page. « Saisi d'ici » : depuis la session de travail, dans
le navigateur où le propriétaire était connecté, sur son mot.

| Quoi | Par qui | Relu |
|---|---|---|
| Version renommée « 0.0.1 », build 1007 rattaché | le propriétaire | oui ; les douze captures y sont toujours, conformes |
| Publication manuelle | saisi d'ici (« Switch to manual ») | `MANUAL` |
| Sous-titre, texte promotionnel, description, mots-clés, URL d'assistance, copyright, nom d'utilisateur de revue | saisi d'ici (« Yes, fill it in ») | identiques aux textes approuvés, par somme de contrôle |
| Catégorie « Lifestyle » seule, droits sur le contenu, classification par âge | saisi d'ici | §3, §4, §7 ; 4+ |
| Gratuit ; 175 pays sur 175 ; Mac et Vision Pro décochés | saisi d'ici | « Available on App Release » |
| Étiquette de confidentialité et adresse de la politique | saisie d'ici, **publiée par le propriétaire** | 17 types sur 17 conformes au §5 ; la comparaison, vue rouge sur une ligne faussée exprès |
| Les deux questions sur la Chine continentale | saisi d'ici (« answer what is better ») | « Active », « Active » |
| Mot de passe de revue et coordonnées | **le propriétaire** | remplis, de la bonne forme |
| **« Add for Review »** | **le propriétaire** | un élément, version 0.0.1, build 1007, **« Waiting for Review », envoyé à 11:25 UTC** |

**Laissés vides à l'envoi :** l'URL marketing (§3), exprès, et les notes de revue (§6).

**Les notes, ajoutées le même jour** vers 12:19 UTC, sur le mot du propriétaire (« add the notes »), qui avait les deux
phrases sous les yeux. Celles du §6 disent que le salon « knows about the review », ce que personne n'a confirmé. La version
enregistrée est celle du §6, sauf deux phrases :

| §6 | Dans App Store Connect |
|---|---|
| `Please book at <SALON>, which knows about the review, for a later day, at 9:00 or after.` | `The app lists one public salon today. It is a real business, and a booking sends it a real request. If you test a booking, please choose a later day, at 9:00 or after.` |
| `The salon above asks for no deposit.` | `The salon listed today asks for no deposit.` |

3 065 octets sur 4 000. Relues après rechargement : identiques, par somme de contrôle ; la version est restée « Waiting for
Review », son heure d'envoi aussi. **À relire si l'un de ces faits change pendant la revue :** un autre salon devient public, ou
celui-là demande un acompte. **Au propriétaire :** prévenir ce salon qu'une demande au nom de « Test MyWeli » peut arriver, et
qu'elle sera annulée (décision 302).

**L'essai du build 1007, le même jour.** *Rapporté par le propriétaire :* le build est essayé sur son iPhone, la connexion avec
le compte de revue marche. *Lu dans les journaux du serveur, sans aucune donnée personnelle :* le build 978 ouvert à 11:39:48 UTC,
le 1007 à 11:40:06, une connexion par code e-mail acceptée à 11:40:49. **Ce qu'il a essayé au-delà n'est pas dit.**

**Une autre ouverture du build 1007, à 11:29:11 UTC,** trois minutes et demie après l'envoi : un appareil sans session, qui a
regardé la liste et la page du salon, sans se connecter. **Qui : UNVERIFIED.** Le relecteur est possible (un appareil
presque sûrement d'Apple avait ouvert le build 698 de Pro trois minutes après son envoi, BACKLOG B0.1), un autre testeur de
TestFlight aussi : les adresses que voit le serveur sont celles de Cloudflare et ne disent rien. Sentry a reçu des rapports de
ce build entre 11:32:18 et 11:32:33, sans aucun problème nouveau ; leur contenu n'est pas lisible avec l'accès de la session. De
l'envoi à 11:42 UTC, aucune réservation n'a été demandée.

**Pendant la revue,** les règles de MyWeli Pro (BACKLOG B0.1) valent ici aussi : pas de nouveau `DEMO_CLIENT_CODE`, rien de changé
devant `api.myweli.com`, les pages du site que l'app ouvre restent telles quelles, et une réponse le jour même à tout message
d'Apple. L'approbation ne publie rien : le propriétaire appuie sur « Release ».

---

## 12 · Apple demande des informations, la réponse et le renvoi (2026-12-27 et 28)

**Ce qu'Apple a répondu,** le 2026-12-27 à 20:22 UTC : version « Rejected », envoi « Unresolved Issues », règle 2.1, « Information
Needed - New App Submission ». **Aucun défaut n'est nommé.** Apple veut sept choses, dans une réponse **et** dans les notes de revue :

1. un enregistrement d'écran fait sur un vrai appareil : l'ouverture de l'app, un parcours courant, la création d'un compte, la
   connexion, la suppression du compte, le contenu écrit par les utilisateurs avec son signalement et son blocage, le contenu payant
   s'il y en a ;
2. le but de l'app et son public ;
3. comment accéder à ses fonctions principales ;
4. les services externes dont elle dépend ;
5. ce qui change d'une région à l'autre ;
6. les autorisations, si le secteur est réglementé ou le contenu protégé ;
7. ce qui s'achète dans l'app.

**Ce qui est fait, le 2026-12-28,** sur le « Signed in, send it » du propriétaire, qui avait approuvé le texte la veille
(« Approve the reply ») et reçu sa version finale avec les deux enregistrements :

| Quoi | Heure (UTC) | Relu |
|---|---|---|
| Notes de revue remplacées par le texte ci-dessous ; aucun autre champ ne change | vers 07:35 | identiques sur le serveur d'Apple, par somme de contrôle |
| Réponse envoyée, même texte, deux enregistrements joints | 07:37:38 | dans le fil, les deux fichiers avec leur taille exacte |
| **« Resubmit to App Review »** | **07:38:28** | **« Waiting for Review »** ; un élément, version 0.0.1, **build 1007**, `MANUAL` |

**Les deux enregistrements,** faits par le propriétaire sur son iPhone 17 Pro, iOS 27.2.1. Ils ne sont pas dans le dépôt : le premier
montre son adresse et son numéro. Réduits avant l'envoi (720 × 1566, sans son ni métadonnées).

| | Ce qu'il montre | Durée, poids |
|---|---|---|
| **A** | **le build 1007**, sur le vrai serveur : l'ouverture, un salon, connexion, déconnexion, reconnexion, une réservation et son annulation, la suppression du compte, puis la création d'un nouveau | 2 min 45 s, 8,0 Mo |
| **B** | **une version d'essai de la même app**, avec les salons d'exemple : un avis publié, puis « Signaler » sur l'avis d'une autre personne | 70 s, 2,7 Mo |

- **Pourquoi deux.** Le seul salon public n'a aucun avis : « Signaler » n'y est visible nulle part. La réponse dit ce qu'est B.
- **La carte de B** affiche « API KEY REQUIRED » : une version construite sans `CARTO_BASEMAPS_KEY` fait cela
  ([map-basemap-key.md](map-basemap-key.md)). Le build 1007 a la clé, et A montre la vraie carte. La réponse le dit aussi.
- **Ce que A a changé en production :** le compte client du propriétaire supprimé, puis recréé ; une demande de réservation chez le
  salon public, annulée dans la foulée.
- **La version d'essai remplace l'app de TestFlight** sur l'iPhone, parce qu'elle porte le même identifiant. Après B, remettre le 1007
  depuis TestFlight.

**L'ordre qui marche.** « Resubmit to App Review » reste gris tant que la version n'est pas modifiée. Enregistrer les notes, envoyer la
réponse avec ses pièces jointes, puis « Update Review » sur la page de la version : le bouton s'allume. La réponse accepte 4 000
caractères et plusieurs fichiers. Ouverte par son adresse directe, la page de l'envoi s'est affichée deux fois sans ses textes ni ses
boutons ; ouverte depuis la liste « App Review », elle les a.

**Le risque connu : bloquer une personne.** Apple cite un moyen de blocage. L'app cliente a « Signaler », les avis masqués et les
comptes suspendus ; un client ne peut pas en bloquer un autre. La réponse décrit ce qui existe et ne prétend rien de plus. Si Apple
l'exige, il faut un bouton, donc un nouveau build.

**Le texte en place,** dans la réponse et dans les notes. Poids : 3 565 octets (3 519 caractères) sur 4 000. Chaque bouton, champ
ou onglet qu'il cite est retrouvé dans le code le 2026-12-28 ; **aucun essai ne tient ce bloc**, contrairement à celui du §6.

```text
1. SCREEN RECORDINGS
Two are attached, made on an iPhone 17 Pro with iOS 27.2.1.
A: the submitted build, 0.0.1 (1007). Launch, browsing, a salon, signing in, out and in again, a booking and its cancellation, deleting the account, then creating a new one.
B: reviews and « Signaler » (report). The real salon has no review yet, so B uses the same app code with sample salons. That test version has no map key, so its small map reads « API KEY REQUIRED »; the submitted build shows the real map, as in A.

2. PURPOSE
MyWeli helps people in Abidjan, Côte d'Ivoire, find and book a beauty salon (hair, barber, nails, spa, massage). Usually they must call or message a salon to learn its prices and free times. MyWeli shows both and takes the request at any hour; the client then follows, moves or cancels the booking. The app is in French.

3. HOW TO USE IT
No setup or sample file is needed. Salons, services, prices, team, reviews and the map are open to all, signed out.
Sign in: person icon at the top right of « Accueil » > « Se connecter ». Type the user name from App Review Information under « Votre e-mail », tap « Continuer avec e-mail », type its password in « Code à 6 chiffres », tap « Se connecter ». The code is fixed; no e-mail is sent. This account cannot change its e-mail or publish a review; all else works.
Book: open the salon > « Réserver », choose a service and a time > « Confirmer » > « Confirmer la réservation ». It shows « En attente » until the salon accepts. The app lists one salon today, a real business that receives a real request: please choose a later day, at 9:00 or after, then cancel it in « Rendez-vous » > « Annuler le rendez-vous ».
Delete the account: person icon > « Supprimer mon compte », type SUPPRIMER, tap « Supprimer définitivement ». Cancel any future booking first. Signing in again reopens the review account.
Location is asked only when the client taps « Près de moi », « Continuer » on the map or the map's location button. The coordinates stay on the phone. Outside Abidjan, please refuse it, or the map opens with no salon around you.

4. EXTERNAL SERVICES
Google Cloud (server, database), Cloudflare (network, photos), Apple and Google (sign-in), Resend (sign-in codes by e-mail), Firebase Cloud Messaging (notifications), Sentry (error reports), CARTO and OpenStreetMap (map), Vercel (help and legal pages). No payment processor, no AI service. On a tap the app can open a maps app, the phone, WhatsApp or Wave (Mobile Money).

5. REGIONS
The app works the same in every region. Its salons are all in the Abidjan area, with prices in FCFA.

6. REGULATED INDUSTRY, PROTECTED MATERIAL
Neither: beauty services only, no medical care. Salons supply their own details and photos, and we approve each salon before it appears. The screenshots on the store page show demonstration salons made for them. The salons you will find in the app are real.

7. IN-APP PURCHASE
None: MyWeli sells nothing and has no paid content. A salon may ask for a deposit for a service given in person (3.1.3(e)); the client pays the salon directly, outside the app, and may attach a screenshot as proof. MyWeli never handles the money. Today's salon asks for none.

USER CONTENT
Only a client whose booking was completed can post a review. Every review has « Signaler ». Our team reads the reports, hides reviews that break our terms (myweli.com/cgu) and can suspend an abusive account, which then can no longer sign in. Users cannot message each other. Contact: Profil > « Aide & Support ».
```

**À relire si l'un de ces faits change pendant la revue :** un autre salon devient public, ou celui d'aujourd'hui demande un acompte.
Les règles de la fin du §11 valent toujours.
