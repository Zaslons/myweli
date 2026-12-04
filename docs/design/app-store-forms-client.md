# MyWeli (l'app cliente) — App Store Connect, formulaire par formulaire

| | |
|---|---|
| **Status** | **Textes prêts, rien n'est saisi.** Écrit le 2026-12-04 d'après la spec [consumer-store-packet.md](consumer-store-packet.md) (approuvée le 2026-12-01, décisions 297 à 305). **Les notes de revue attendent un nom :** celui du salon où le relecteur réserve (§6, décision 302). Rien de ce dossier n'est à saisir avant les salons publics (décision 164) et le feu vert du propriétaire |
| **Owner** | le propriétaire : chaque saisie dans App Store Connect, et le code du compte de revue |
| **Last updated** | 2026-12-04 |
| **App** | « MyWeli », `com.myweli.app`, iPhone seulement (§8) |
| **BACKLOG** | B0.10, B3 |
| **Le dossier de MyWeli Pro** | [app-store-forms.md](app-store-forms.md). Deux apps, deux dossiers : ne rien recopier de l'un dans l'autre |
| **Tests** | `mobile/test/infra/app_store_forms_client_test.dart` (les textes et l'étiquette) · `consumer_site_links_test.dart` (les pages que l'app ouvre) · `ios_store_readiness_test.dart` (iPhone seulement) |

Un bloc de code est un texte à coller. INFERRED = déduit, pas lu. UNVERIFIED = illisible depuis le dépôt ;
le §10 dit qui peut le vérifier.

---

## 0 · Ce qui manque avant de soumettre

1. **Des salons publics** (décision 164), et l'accord de l'un d'eux pour la revue (décision 302).
2. **Le build client signé**, lu avec le §9, puis essayé sur un iPhone.
3. **Les captures d'écran** (lot B4) : iPhone seulement, aucune d'iPad.
4. **La politique de confidentialité en ligne** avec la phrase sur la commune trouvée par « Près de moi »
   (décision 300), **avant** de saisir l'étiquette du §5.

Le compte de revue est en production depuis le 2026-12-04 ([client-review-account.md](client-review-account.md) §16).

---

## 1 · La fiche de l'app

| Champ | Valeur |
|---|---|
| Fiche | « MyWeli », créée avant le 2026-10-05, état « Prepare for Submission ». Son Apple ID (10 chiffres) n'est noté nulle part : **le lire et l'écrire ici** à la première étape dans la console (UNVERIFIED) |
| **Version** | la fiche dit « 1.0 ». **La renommer au numéro du binaire** (décision 163) : App Store Connect ne propose à une version que les builds du même numéro. `mobile/pubspec.yaml` dit 0.0.2 le 2026-12-04 |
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
| « demandez », « Le salon confirme votre demande, et vous en êtes prévenu » | une réservation naît `pending` ; le serveur prévient quand le salon accepte (`bookingAccepted`) |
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
| **Shared Location** | **No** | la position du client n'est jamais envoyée, donc partagée avec personne |
| **Dating and Relationships** | **No** | — |
| Profanity or Crude Humor · Horror/Fear · Alcohol, Tobacco, or Drug Use | **None** | — |
| Medical or Treatment Information · Health or Wellness Topics | **None** · **No** | « Massage & bien-être » est une prestation vendue par un salon ; l'app ne donne aucun conseil |
| Sexualité ou nudité · Violence (toutes) | **None** | — |
| Gambling · Loot Boxes · Simulated Gambling · Contests | **No** · **No** · **None** · **None** | — |
| Made for Kids | **No** | — |
| Age Categories and Override | **Not Applicable** | ni les CGU ni la politique ne fixent d'âge minimum |

Résultat attendu : **4+** (INFERRED, Apple le calcule). Plus haut à cause des avis : l'accepter.

---

## 5 · Confidentialité de l'app (App Privacy)

**À saisir seulement quand la phrase de la décision 300 est en ligne** (§0, point 4). Ne rien reprendre de
l'étiquette de Pro : ce n'est pas la même app.

Les règles :

- **« Collecter »** = quitter le téléphone et être gardé au-delà de la requête. Les prestataires comptent.
- **Suivi (tracking) : aucun, pour toute ligne.** Pas de SDK de publicité, d'analyse ni d'attribution ;
  `NSPrivacyTracking = false`.
- **Finalité : « App Functionality » partout.**

« Do you or your third-party partners collect data from this app? » → **Yes**.

### 5.1 Données liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app cliente |
|---|---|---|---|---|---|---|
| Contact Info | **Name** | Oui | Oui | Non | App Functionality | le nom du compte, public sur un avis, lu par le salon où l'on réserve |
| Contact Info | **Email Address** | Oui | Oui | Non | App Functionality | l'adresse de connexion (une adresse relais avec Apple) |
| Contact Info | **Phone Number** | Oui | Oui | Non | App Functionality | demandé après toute connexion ; le salon où l'on réserve le lit sur ce rendez-vous, pour joindre le client (décision 297) |
| Financial Info | **Other Financial Info** | Oui | Oui | Non | App Functionality | le contenu de la preuve d'acompte : un transfert Mobile Money, avec son numéro et son montant |
| User Content | **Photos or Videos** | Oui | Oui | Non | App Functionality | photo de profil, photos d'avis, preuve d'acompte |
| User Content | **Other User Content** | Oui | Oui | Non | App Functionality | le texte et la note d'un avis, les notes d'une réservation, le motif d'un signalement |
| Identifiers | **User ID** | Oui | Oui | Non | App Functionality | l'identifiant du compte, celui de Google ou d'Apple |
| Identifiers | **Device ID** | Oui | Oui | Non | App Functionality | le jeton de notification (FCM) ; l'identifiant d'installation de Firebase |
| Purchases | **Purchase History** | Oui | Oui | Non | App Functionality | chaque réservation : salon, prestations, prix, acompte |

### 5.2 Données non liées à l'utilisateur

| Catégorie Apple | Type | Collecté | Lié | Suivi | Finalité | Dans l'app cliente |
|---|---|---|---|---|---|---|
| Location | **Coarse Location** | Oui | **Non** | Non | App Functionality | décision 300 : la commune trouvée par « Près de moi » reste 30 jours dans les journaux de requêtes, sans le compte ; CARTO voit la zone de la carte |
| Search History | **Search History** | Oui | **Non** | Non | App Functionality | le texte cherché, 30 jours dans les journaux de requêtes, envoyé sans le compte |
| Diagnostics | **Crash Data** | Oui | **Non** | Non | App Functionality | Sentry ; `beforeSend` retire l'utilisateur, le fil d'Ariane, la requête et les extras |
| Diagnostics | **Performance Data** | Oui | **Non** | Non | App Functionality | les blocages de l'app (app hangs) de Sentry |

**Ce qui tient « non lié » :** la recherche part par le client sans session, sans coordonnées ni en-tête, et un
essai le lit dans le code. Pour Sentry, `beforeSend` vaut pour les erreurs du code Dart ; ce que le SDK natif met dans
un plantage natif est UNVERIFIED (§10), comme pour l'étiquette publiée de Pro.

### 5.3 Non déclaré, et pourquoi

- **Precise Location :** les coordonnées ne quittent jamais le téléphone.
- **Physical Address :** jamais demandée.
- **Payment Info :** ni carte ni compte. Le transfert est dans « Other Financial Info ».
- **Product Interaction :** les favoris et les « lu » sont des fonctions, pas une mesure d'usage (INFERRED, même
  réponse que Pro).
- **Health, Fitness, Contacts, Emails or Text Messages, Audio, Gameplay, Customer Support, Browsing History,
  Advertising Data, Other Usage Data, Sensitive Info, Other Diagnostic Data, Other Data Types :** rien.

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

**Il reste en place entre deux revues :** Google demande un accès qui marche toujours. Pour fermer le compte :
[client-review-account.md](client-review-account.md) §6.

**Avant de coller les notes :**

1. le salon est d'accord, et il est public. Remplacer `<SALON>` par son nom, tel qu'il s'affiche dans l'app ;
2. se connecter avec ce compte sur le build de TestFlight, et faire le chemin des notes jusqu'au bout.

**Notes** (à coller une fois `<SALON>` remplacé). Poids : **2 566 octets** (2 516 caractères) sur 4 000,
`<SALON>` compris :

```text
MyWeli is a booking app for beauty salons in Abidjan, Côte d'Ivoire (hair, barber, nails, spa, massage). The app is in French.

NO ACCOUNT NEEDED TO BROWSE
Salons, services, prices in FCFA, team, reviews and the map are all visible signed out. The tabs are « Accueil », « Carte », « Rendez-vous » and « Actu »; the profile is the person icon at the top right of « Accueil ».

SIGN-IN (to book, keep favourites, see bookings)
Tap the person icon at the top right of « Accueil », then « Se connecter ». Enter the user name above under « Votre e-mail », tap « Continuer avec e-mail », enter the password above in « Code à 6 chiffres », tap « Se connecter ». The code is fixed and reusable; no e-mail is sent. This account cannot change its e-mail address or publish a review: the app answers « Compte de démonstration — cette action est désactivée. » Everything else works. « Continuer avec Apple » and « Continuer avec Google » open an ordinary account; the app then asks for a phone number, which the booked salon uses to reach the client. No SMS is sent.

BOOKING
Please book at <SALON>, which knows about the review. The request stays « en attente de confirmation du salon » until the salon accepts it in its own app. Please cancel it afterwards: « Rendez-vous », the booking, « Annuler le rendez-vous ». A test booking left there is cancelled automatically after a few hours.

PAYMENTS
MyWeli sells nothing in the app. Some salons ask for a deposit for the service, paid outside the app directly to the salon by Mobile Money; MyWeli never handles the money. The client may attach a screenshot of the transfer as proof. These are services used in person, in the salon (guideline 3.1.3(e)).

USER CONTENT
Reviews come only from clients whose booking was completed. Each review has « Signaler »; MyWeli's team reads the reports and hides reviews that break the rules in our terms (myweli.com/cgu). There is no messaging between users, so there is nothing to block. Clients reach us from the profile > « Aide & Support ».

LOCATION
Location is asked only when the client taps « Près de moi » or the map's location button. The coordinates never leave the phone: the app picks the nearest commune itself and sends only the commune's name.

ACCOUNT DELETION
Profile (the person icon) > « Supprimer mon compte », then type SUPPRIMER. A future booking must be cancelled first. The review account can be deleted for real: signing in again with the same details opens a new one. Also at https://myweli.com/suppression-compte.
```

Chaque « … » de ces notes est comparé au fichier de l'app qui l'affiche. Un bouton renommé fait échouer l'essai.

---

## 7 · Conformité, prix, disponibilité

| Formulaire | Réponse | Pourquoi |
|---|---|---|
| **Conformité export** | répondue par le binaire : `ITSAppUsesNonExemptEncryption = false` | HTTPS du système seulement |
| **Droits sur le contenu** | « **Oui**, et j'ai les droits nécessaires » | contenu publié par les salons et les clients sous les CGU ; fonds de carte avec leur mention |
| **Prix** | **Gratuit** | aucun achat intégré |
| **Disponibilité** | **tous les pays possibles**, comme Pro (décision 303) | les salons sont à Abidjan, et la fiche le dit |
| **Apps iPhone sur Mac · Apple Vision Pro** | **décochés** | jamais essayé, comme Pro |
| **Statut de professionnel (DSA)** | celui du compte, déjà déclaré (app-store-forms §9.1) ; **le relire pour cette app** | UNVERIFIED |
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
unzip -p "$IPA" Payload/Runner.app/Info.plist | plutil -p - | grep -E -A3 \
  'CFBundleIdentifier|CFBundleName|CFBundleShortVersionString|CFBundleVersion|CFBundleLocalizations|CFBundleDevelopmentRegion|CFBundleURLSchemes|UISupportedInterfaceOrientations"|UIDeviceFamily|UsageDescription|ITSAppUsesNonExempt'
unzip -l "$IPA" | grep -oE 'Payload/Runner\.app/[^/]+\.lproj/' | sort -u               # Base.lproj et fr.lproj, rien d'autre
unzip -l "$IPA" | grep -c PrivacyInfo.xcprivacy                          # plus de 30
unzip -l "$IPA" | grep -cE 'DKImagePickerController|DKPhotoGallery'     # doit afficher 0
D=$(mktemp -d) && unzip -q "$IPA" -d "$D" && codesign -d --entitlements - "$D/Payload/Runner.app"
```

Puis les textes du binaire. Les phrases de MyWeli Pro n'y sont pas, celles de l'app cliente y sont, et `myweli.com` n'y paraît
que pour les cinq pages :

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
| appareil photo · photos | les phrases de l'app cliente (avis, profil, justificatif d'acompte), jamais « galerie de votre salon » |
| calendrier | les deux clés, « MyWeli ajoute vos rendez-vous à votre calendrier. » |
| `CFBundleURLSchemes` | `com.googleusercontent.apps.731308991240-ah75c2bvv4ojfipa7crlj38n7rdg60fv`, celui de l'app cliente |
| `ITSAppUsesNonExemptEncryption` | `false` |
| DK… | **0** |
| textes du binaire | `OK : 9 phrases à 0, 9 témoins présents` |
| droits (entitlements) | `aps-environment = production`, `com.apple.developer.applesignin`, `get-task-allow = false` |
| icône | celle de l'app cliente, regardée sur l'iPhone |
| symboles Sentry | envoyés (`release_build.sh` imprime les commandes) |

**Ce qui a été vu le 2026-12-04,** sur deux builds **non signés** faits depuis `198df834` (`flutter build ios --release
--no-codesign`, avec les *defines* de l'API, `--obfuscate`) ; rien n'a été envoyé :

- **l'app cliente : `OK`**, et toutes les valeurs du tableau, sauf les droits, l'icône et les symboles, qui demandent le
  build signé. Avant ce jour, `UIDeviceFamily` valait `[1, 2]` ;
- **MyWeli Pro : `ÉCHEC`**, sur ses cinq phrases et sur la phrase de réservation qui manque ;
- **`ÉCHEC`** aussi sur un fichier tronqué, et sur le fichier de l'app cliente avec une sixième page du site et « Espace Pro »
  ajoutés à la fin.

Ce n'est pas la lecture qui compte : celle-là se fait sur l'IPA signée, avant l'envoi.

Un seul écart : on ne l'envoie pas.

---

## 10 · Pas vérifié, et comment le vérifier

| Quoi | Comment |
|---|---|
| L'Apple ID de la fiche et son état | App Store Connect, par le propriétaire |
| La classification qu'Apple calcule | à la saisie du questionnaire |
| Ce que le SDK natif de Sentry met dans un plantage | un plantage natif sur un build d'essai, lu dans Sentry |
| Que les apps de réservation du métier sont dans « Lifestyle » | leurs fiches, à la saisie |
| Le statut DSA pour cette app | App Store Connect |
