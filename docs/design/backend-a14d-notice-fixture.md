# A14d : le préavis des tests se déduit du créneau, plus d'une constante — spec

| | |
|---|---|
| **Statut** | **Construit** (cette PR, ouverte le 2026-11-29, non fusionnée). Aucun changement en production : l'horloge ajoutée à `BookingService` y est l'horloge réelle, et la racine de composition ne la passe pas. |
| **Module** | `appointments` (A14d, la fenêtre réservable) |
| **Origine** | Le dimanche 2026-11-29, « Backend — Analyze & Test », un contrôle obligatoire, a échoué sur `main` (`b8e2c6b7`, run 46204548149, échec à 00 h 04 UTC) et sur la PR #918 (run 46205221492). Rien ne pouvait fusionner. Deux tests A14d, et rien d'autre. |
| **Régit** | `backend/lib/src/appointments/booking_service.dart` (le paramètre `clock:`) · `backend/test/appointments/appointments_test.dart` (`_slotAt`, `_noticeCovering`, `_aWeekOfInstants`, les deux tests A14d) · `backend/test/appointments/appointment_lifecycle_test.dart` (« the SALON may move a booking past its own window; the CLIENT may not ») |
| **Liés** | [mobile-a14-pickers.md](mobile-a14-pickers.md) (la fenêtre A14d) · [backend-invitation-expiry-clock.md](backend-invitation-expiry-clock.md) (#915, la même famille : une horloge figée d'un côté, le mur de l'autre) · roadmap [2026-11-29-a14d-notice-fixture-weekday.md](../roadmap/entries/2026-11-29-a14d-notice-fixture-weekday.md) |
| **Skills consultés** | myweli-backend-guardrails · myweli-verification-guardrails |

## 1. Le défaut, lu dans le code et mesuré avant d'écrire

`_slotAt(heure)` prend aujourd'hui (UTC) + 7 jours et, si ce jour est un
dimanche (salon fermé), passe au lundi. Mais aujourd'hui + 7 est un dimanche
seulement quand aujourd'hui en est un. Le créneau est donc à 7 jours + `heure`
six jours sur sept, et à **8 jours + `heure` le dimanche**.

Les deux tests A14d « inside the notice » fixaient un préavis constant de
8 jours (`8 * 24 * 60`) et attendaient `too_soon` pour le créneau de 09:00.
`BookingService.book` répond `too_soon` si `créneau < maintenant + préavis`
(strict). Avec J le jour courant à 00:00 :

- du lundi au samedi : créneau = J+7 09:00, toujours avant J+8 00:00, donc
  `too_soon` à toute heure ;
- le dimanche : créneau = J+8 09:00, et maintenant + 8 j = J+8 + l'heure
  courante. `too_soon` seulement **après** 09:00 : de 00:00 à 09:00 inclus,
  la réservation passe (201 sur la route).

**La fenêtre est de neuf heures par semaine, pas tout le dimanche.** La consigne
reçue disait « chaque dimanche ». Les deux runs ont échoué à 00 h 04 UTC.
Le même `main`, sans changement, passait en local le même dimanche à 10 h 15
UTC (`dart test … --name A14d` : 4 sur 4).

**Mesuré, l'horloge figée.** Les deux tests, avec l'ancienne constante, ont été
rejoués à 172 instants : chaque heure d'une semaine, du dimanche 00:00 UTC au
samedi 23:00, plus dimanche 00:24, 08:59:59.999, 09:00 pile et samedi
23:59:59.999. **13 rouges, tous le dimanche de 00:00 à 09:00** (les dix heures
pleines 00…09 et les trois bords). Côté service : le premier réserve, les
suivants butent sur ce rendez-vous (`slot_unavailable`). Côté route : 201,
puis 409 `slot_unavailable`. Les 159 autres instants répondent `too_soon` et
409.

## 2. Ce qui change

- **Le préavis se déduit du créneau** : `_noticeCovering(créneau, maintenant)`
  renvoie les minutes jusqu'au créneau plus un jour. Le créneau tombe donc dans
  le préavis à tout instant, par construction.
- **`BookingService` reçoit une horloge** (`DateTime Function()? clock`, par
  défaut `DateTime.now().toUtc()`), comme `TeamService` depuis #915. Seule la
  fenêtre A14d la lit (l'horizon et le préavis). Les deux tests la figent à
  chacun des 172 instants : le jour de la semaine et l'heure sont balayés, au
  lieu de dépendre du jour où la CI tourne.
- `_slotAt` prend un `now:` optionnel. `_aWeekOfInstants()` part du **prochain**
  dimanche, pour que chaque instant et chaque créneau soient dans le futur réel.
  Les jetons et la porte des créneaux gardent l'horloge du mur.
- Les commentaires « 7 days out » disent « 7 or 8 days out ».

## 3. Ce qui ne change pas, et pourquoi

- **La production.** La racine de composition (`dependencies.dart`) ne passe pas
  `clock:` : l'horloge reste le mur. Le contrôle de câblage
  (`identity_limits_wiring_test.dart`) lit cet appel et n'est pas touché.
- **`SlotService` garde l'horloge du mur.** Lui donner l'horloge du service
  serait un second changement de production, que rien ici ne demande. D'où la
  limite écrite dans le commentaire du champ : un instant figé n'a de sens que
  pour les deux refus qui rendent la main **avant** la porte des créneaux
  (`beyond_horizon`, `too_soon`). Une réservation qui passe y est jugée au mur.
- **Le test `beyond_horizon` du service et le témoin « default window » gardent
  le mur.** Ils sont sûrs à toute heure : 7 ou 8 jours contre un horizon de
  3 jours, ou contre 365.
- Le préavis déduit (≈ 8 à 9 jours) dépasse la borne de 7 jours (10 080 min) que
  le `PUT` impose. Les tests écrivent la carte du dépôt directement, comme
  l'ancienne constante de 8 jours le faisait déjà. Le service applique ce qu'il
  lit.

## 4. Les tests

- **Rouge d'abord :** §1. Le même `main` est rouge à 00 h 04 UTC en CI et vert à
  10 h 15 en local. Figés à 172 instants, avec l'ancienne constante, les deux
  tests sont rouges à 13 instants, tous dimanche 00:00–09:00, et verts aux 159
  autres.
- **Vert après :** avec le préavis déduit, 172 instants sur 172 pour les deux
  tests.
- **Mutations** (chacune sur le travail commité, restaurée depuis le commit) :
  - M1, le refus `too_soon` retiré du service : les deux tests rouges ;
  - M2, la fenêtre relue au mur (`_now()` ignoré) : les deux tests rouges.
    L'horloge est donc porteuse : sans elle, les instants figés ne testent rien ;
  - M3, le report du client exempté de la fenêtre : rouge (« the horizon »).
    **Il passait vert sur l'ancien test** (§5) ;
  - M4, le moteur de créneaux sans préavis : rouge (« the notice ») ;
  - M5, le moteur de créneaux sans horizon : rouge (« the horizon »).

## 5. Le balayage de `backend/test/`

Cherché : chaque aide qui saute un jour de la semaine (`DateTime.sunday`,
`weekday`), et chaque fenêtre fixe (`minimumNoticeMinutes`,
`bookingHorizonDays`, `Duration(days: 7|8)`) jugée contre elle.

- **Le même `_slotAt` et le même préavis de 8 jours** :
  `appointment_lifecycle_test.dart`, « the SALON may move a booking past its own
  window; the CLIENT may not ». Il n'a jamais rougi : l'horizon de 2 jours
  refusait le créneau à lui seul. Mais en le lisant, un défaut plus grave est
  apparu. Le salon déplace le rendez-vous à 10:00 (`service1` dure 180 min,
  donc 10:00–13:00), puis le client demande 11:00, **dans ce rendez-vous
  même**.
  - **Sonde C** : sans aucune fenêtre (horizon 365, préavis 60 min), le client
    est refusé quand même (`slot_unavailable`).
  - **Mutation M3** : un client exempté de la fenêtre laisse le test vert.

  Sa moitié client ne voyait donc la fenêtre aucun jour de la semaine, dimanche
  ou non. **Réparé :**
  - le client vise 14:00, hors du rendez-vous ;
  - le préavis est déduit de ce créneau ;
  - chaque bout est affirmé seul (l'horizon seul, puis le préavis seul) ;
  - un témoin sans fenêtre doit laisser passer le même déplacement.

  M3, M4 et M5 le rendent rouge, chacune sur l'assertion qui lui revient.
- **Sûrs à toute heure** (fenêtre par défaut : préavis 1 h, horizon 365 j,
  avec au moins 6 jours de marge) : `slot()` de `deposit_claim_test.dart`
  et de `appointment_repository_contract.dart`, `_openDate()` de
  `slot_service_test.dart`, le jour de `multi_pays_test.dart`, et les autres
  usages de `_slotAt`. Le jour de `multi_pays` garde l'heure courante, mais
  `salonCalendarDayBoundsUtc` ne lit que l'année, le mois et le jour : sûr à
  toute heure, Libreville comprise.
- **`slot_service_test.dart`, groupe A14d** : `dayAhead(n)` contre des fenêtres
  de 30 jours, 365 jours et 48 h. Au moins un jour de marge de chaque côté,
  quelle que soit l'heure.
- **Restes, non traités ici, non mesurés** (même classe que toute date lue au
  chargement) :
  - `journal_test.dart` calcule `monday` au chargement du fichier. Une suite
    qui chevauche minuit UTC du dimanche au lundi verrait ce « lundi » devenir
    aujourd'hui. Fenêtre de quelques secondes par semaine.
  - Le test « own-today » de `appointments_test.dart` écrit un rendez-vous à
    l'instant présent, et la route juge « le même jour » à son horloge.
    Fenêtre de moins d'une seconde à minuit.

## 6. Reste

La fusion, sur le mot du propriétaire. Rien à déployer : aucun code de
production ne change de comportement.
