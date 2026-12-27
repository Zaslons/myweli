- 🟡 **MyWeli sur Google Play : le plan de la première sortie Android (docs, B0.10, 2026-12-27).** La spec
  [client-android-play-release.md](../../design/client-android-play-release.md) reprend le chemin de MyWeli Pro (test
  interne, test fermé, accès à la production, publication) et dit ce qui change pour l'app cliente. Observé : le code de
  `main` est celui du build 1007, en revue chez Apple (aucune différence dans `mobile`, `backend` et `web`) ; la clé
  d'importation et l'outil de Sentry sont sur le Mac. Essayé sur des copies : les six captures approuvées de l'App Store
  passent au format de Play. Trois points n'existaient pas pour Pro : un seul salon public, réel, qui recevrait les
  demandes des testeurs, des relecteurs et des robots de Google ; le compte de revue partagé avec Apple ; l'alerte
  Sentry, muette pour cette app (0.0.1 est plus bas que le 0.0.2 de Pro). Dates estimées, si le test fermé part tout de
  suite : publique vers le 18 janvier 2027 au plus tôt, plus probablement entre le 20 janvier et le 1er février. **Rien
  n'est construit, envoyé ni saisi dans la console.** Huit questions attendent le propriétaire, dont les décisions 161 et
  164.
