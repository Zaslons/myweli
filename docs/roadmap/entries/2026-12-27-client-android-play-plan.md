- 🟢 **MyWeli sur Google Play : le plan de la première sortie Android, approuvé (docs, B0.10, 2026-12-27).** La spec
  [client-android-play-release.md](../../design/client-android-play-release.md) reprend le chemin de MyWeli Pro (test
  interne, test fermé, accès à la production, publication) et dit ce qui change pour l'app cliente. Observé : le code de
  `main` est celui du build 1007, en revue chez Apple (aucune différence dans `mobile`, `backend` et `web`). Lu dans la
  Play Console, sans rien y changer : la production de MyWeli est verrouillée derrière son propre test fermé, 12 testeurs
  pendant 14 jours ; celui de Pro ne compte pas pour elle. Trois points n'existaient pas pour Pro : un seul salon public,
  réel, qui recevra les demandes des testeurs ; le compte de revue partagé avec Apple ; l'alerte Sentry, muette pour cette
  app (0.0.1 est plus bas que le 0.0.2 de Pro). Le propriétaire a approuvé les recommandations (décisions 161, 164 et 466
  à 470), sauf une : les testeurs peuvent réserver au salon réel, qu'il prévient. Dates estimées : publique vers le 18
  janvier 2027 au plus tôt, plus probablement entre le 20 janvier et le 1er février, si environ 5 salons sont publics
  d'ici là. **Rien n'est construit, envoyé ni saisi dans la console.**
  *Fusionné le 2026-12-27 à 14:01 UTC (`1a52ff81`), [PR #1039](https://github.com/Zaslons/myweli/pull/1039).*
