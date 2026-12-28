- 🟢 **MyWeli sur Google Play, étape 8 : tous les formulaires, les textes et les images sont enregistrés dans la console et relus (docs, B0.10, 2026-12-28).**
  La fiche et ses huit images, la catégorie, les onze déclarations et les coordonnées publiques, sur le « Yes, fill them in » du
  propriétaire ; il a tapé le code du relecteur et rempli lui-même la classification par âge, dont les conditions interdisent les
  programmes automatiques ([play-store-forms.md](../../design/play-store-forms.md) §8.8). La configuration demandée par Google est
  finie. **Rien n'est envoyé pour examen.**
  **Deux erreurs trouvées en relisant, corrigées :** les robots de Google avaient par défaut le droit d'utiliser le compte du relecteur,
  donc de réserver chez un vrai salon (désactivé, décision 467) ; et la première classification ne disait pas que les utilisateurs
  interagissent, contrairement à celle de MyWeli Pro (refaite : 3+, PEGI 3, « Interactivité des utilisateurs » dans les sept régions).
  **Trouvé, pas corrigé ici (BACKLOG B0.31) :** un client ne peut pas bloquer une autre personne, ce que la règle de Google sur les
  contenus publics et le message d'Apple du 27 décembre citent ; le plan disait ce risque faible, il est corrigé.
  **Pas vérifié :** que le code tapé est le bon (il n'est ni lu ni comparé) ; les textes alternatifs des images ne sont pas saisis, la
  console n'a pas montré de champ pour eux.
  **Ensuite :** le test fermé, quand Apple aura approuvé la 0.0.1 ou sur le mot du propriétaire. L'alerte Sentry (étape 3) attend toujours.
  *Fusionné le 2026-12-28 à 09:35 UTC (`d4d8f17c`), [PR #1047](https://github.com/Zaslons/myweli/pull/1047).*
