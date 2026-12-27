- 🟢 **MyWeli sur Google Play, étape 2 : les images et les textes sont prêts (outils et docs, B0.10, 2026-12-27).** Les deux
  outils d'images de Play ne savaient faire que MyWeli Pro. Ils prennent maintenant `--app client` ; ce qui diffère d'une app à
  l'autre est dans `tool/app_store_screenshots/play.py`. Mesuré : les 11 images de Pro sortent identiques, octet pour octet ;
  les six captures de MyWeli sont celles approuvées pour l'App Store (sommes de contrôle comparées). Les textes
  ([play-store-forms.md](../../design/play-store-forms.md) §8) : un texte alternatif par image, les instructions du relecteur,
  qui ne nomment plus de salon et disent que les salons sont réels, et deux guides du testeur, en français et en anglais : une
  seule réservation, un autre jour, annulée ensuite, TEST devant le nom, aucun appel au salon, aucun acompte payé. Les robots de
  Google n'auront pas le compte de revue (décision 467). Vu rouge : 36 fautes, 18 sur les images
  et 18 sur les textes, chacune par le test qui la garde.
  **Trouvé en chemin, pas corrigé ici :** le mot qu'un client laisse au salon en réservant (« Notes (optionnel) ») n'est montré
  au salon nulle part, lu dans le code. C'est le travail d'une autre session.
  **Images et guides vus par le propriétaire le 2026-12-27** : « They look right ». **Rien n'est envoyé ni saisi dans la
  console.** *Fusionné le 2026-12-27 à 14:38 UTC (`cb6187b8`), [PR #1040](https://github.com/Zaslons/myweli/pull/1040).*
