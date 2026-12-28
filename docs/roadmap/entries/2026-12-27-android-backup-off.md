- 🟢 **Android ne copie plus les données de nos deux apps, ni chez Google ni vers le téléphone suivant (mobile · CI, B0.30, 2026-12-27).**
  Aucune des deux apps n'en disait rien, et pour Android le silence veut dire oui : il gardait une copie de l'app sur le compte
  Google et la remettait à l'installation suivante, avant la première ouverture. La session revenait sans sa clé, qui ne quitte
  jamais le téléphone ; les notes « on a déjà demandé » revenaient aussi, et MyWeli Pro pouvait ne plus proposer les notifications
  (déduit du code, pas vu). Plan approuvé par le propriétaire : « Approve as recommended » (décisions 485 à 488),
  [android-backup-off.md](../../design/android-backup-off.md).
  **Le changement :** `allowBackup="false"`, et un fichier de règles pour la copie de téléphone à téléphone. **La première ligne
  seule ne suffit pas**, vu sur un émulateur Android 16 : la copie de téléphone à téléphone l'ignore et tout revient.
  **Le contrôle :** `tool/verify_android_backup.py` lit l'app **construite**, donc aussi ce qu'une bibliothèque y ajoute. Il
  tourne en CI sur l'APK client et dans `tool/release_build.sh` sur le fichier de chaque app ; c'est le seul contrôle automatique
  qui lise MyWeli Pro. Il refuse les fichiers des builds 1012 et 960 et accepte les quatre faits avec le changement.
  **Essayé sur l'émulateur, dans les deux apps :** rien ne revient, une ancienne copie est refusée, et une mise à jour garde chaque
  fichier, octet pour octet. **Vu rouge :** 55 fautes, une à la fois, chacune par le test qui la garde, et sept vraies apps fautives, dont une où
  c'est le manifeste propre à MyWeli Pro qui remet la copie.
  **Ce qu'une personne perd** après une nouvelle installation : dans MyWeli, la commune choisie et les stories déjà vues ; dans
  MyWeli Pro, rien d'important. La reconnexion était déjà nécessaire.
  **Pas vérifié :** Android 11 et avant (lu dans le code d'Android seulement), et l'app de copie de Samsung. **Part avec le
  prochain build Android de chaque app ;** aucun build n'est fait ni envoyé ici.
  *Fusionné le 2026-12-28 à 07:35 UTC (`ff86fb76`), [PR #1045](https://github.com/Zaslons/myweli/pull/1045).*
