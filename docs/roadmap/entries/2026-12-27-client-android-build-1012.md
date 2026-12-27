- 🟢 **MyWeli sur Google Play, étapes 5 à 7 : le premier build Android est sur le téléphone du propriétaire (docs, B0.10, 2026-12-27).**
  Le build **1012** (0.0.1), fait par le propriétaire depuis `cb6187b8`, est lu puis publié sur la piste de **test interne**, pour
  lui seul. Lu dans le fichier : huit permissions, position approximative seulement, aucun identifiant publicitaire, TLS corrigé,
  pages de 16 Ko, même certificat d'envoi que MyWeli Pro ([play-store-forms.md](../../design/play-store-forms.md) §8.7). Ses
  fichiers Sentry sont envoyés et relus sur le serveur. L'aperçu de Google : aucune erreur, aucun appareil perdu.
  **Essayé sur le Galaxy A73, installé depuis Google Play** ([client-android-play-release.md](../../design/client-android-play-release.md)
  §6) : connexion par e-mail et avec Google, recherche, page du salon, carte avec la position refusée puis autorisée, une vraie
  réservation acceptée par le salon prévenu puis annulée, et ses notifications. Aucun plantage ; démarrage à froid entre 1,07 et
  1,29 s sur cinq essais (budget : 3,5 s).
  **Pas vérifié :** la localisation du téléphone éteinte (et le rayon du cercle), l'annulation vue par le salon, l'appui sur la
  notification d'annulation, et le Wi-Fi fibre Orange.
  **Trouvé, pas bloquant, pas corrigé ici :** la sauvegarde automatique d'Android remet les données d'une ancienne installation ;
  la session gardée ne s'ouvre plus, l'app l'efface et continue. Les deux apps sont concernées (BACKLOG B0.30).
  L'alerte Sentry qui devait changer avant ce build attend un jour où son site s'ouvre (décision 470) ; les erreurs se lisent par
  l'API. **Rien n'est encore saisi dans les formulaires de Play**, et le test fermé n'a pas commencé.
  *Fusionné le 2026-12-27 à 19:41 UTC (`48993fa4`), [PR #1043](https://github.com/Zaslons/myweli/pull/1043).*
