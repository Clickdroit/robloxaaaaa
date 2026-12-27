# 💾 Sauvegarde v7 : schéma, migration et sauvegarde de secours

Cette page décrit la sauvegarde **version 7** mise en place par la PR #1 de la refonte tycoon
(`feat/refonte-foundations-v7`). Elle ne change pas le gameplay visible : elle prépare les
constructions, les zones et les contrats de lancement sans les afficher.

Modules concernés :

- `src/ReplicatedStorage/Shared/Config/Constructions.luau` : catalogue des constructions ;
- `src/ReplicatedStorage/Shared/Config/Startup.luau` : contrats de lancement ;
- `src/ServerScriptService/SaveSchema.luau` : schéma, nettoyage, migration, empreinte (module pur) ;
- `src/ServerScriptService/SaveMigration.luau` : orchestration testable de la sauvegarde de secours et de l'écriture de la migration (module pur, stockage injecté) ;
- `src/ServerScriptService/ConstructionBuilder.luau` : interface du registre des constructeurs ;
- `src/ServerScriptService/PlayerStore.luau` : accès DataStore, verrou de session, appel de `SaveMigration` ;
- `tests/` : tests hors Studio exécutés avec Lune (`lune run tests/run.luau`).

---

## 1. Format de l'enregistrement

Une fiche v7 est rangée sous la clé stable `Player_<UserId>` :

~~~lua
{
	data = {
		version = 7,
		money = 0,
		upgrades = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 },
		employees = { chef = 0, serveur = 0 },
		recipes = { Margherita = false, Pepperoni = false, ... },
		receipts = { [purchaseId] = timestamp },
		daily = { lastClaimAt = 0, day = 0 },
		quests = { day = 0, progress = {}, claimed = {} },
		stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
		reviews = { [userId] = timestamp },
		prestige = { rebirths = 0, stars = 0, perks = {} },
	},
	v7 = {
		schema = 1,
		constructions = { foundation = false, walls = false, ... }, -- identifiants du catalogue uniquement
		zones = { base = true, terrace = false, storage = false, proKitchen = false, diningRoom = false },
		startup = { completed = { clear_lot = false, ... }, legacy = false, spots = {} }, -- spots = repères touchés du contrat "spots" en cours
	},
	lock = { owner = sessionId, at = os.time() },
}
~~~

### Pourquoi deux blocs (`data` et `v7`) ?

L'ancienne version du jeu (v6) ne connaît que `record.data` :

- au chargement, elle remplace `record.data` par une fiche v6 nettoyée (`version = 6`, sans
  `constructions`, `zones` ni `startup`) ;
- elle conserve en revanche toutes les autres clés de premier niveau de l'enregistrement.

En rangeant les champs de la refonte dans **`record.v7`** (clé de premier niveau), une ancienne
version du jeu ne peut pas les effacer. Au retour sur un serveur v7, `SaveSchema.sanitize`
reprend les champs v6 écrits entre-temps (argent, améliorations, employés, recettes, rétention,
prestige, etc.) et retrouve `record.v7` intact. Le bloc `data` reste ainsi strictement compatible
avec le format v6 (mêmes champs, mêmes types).

### Fiche neuve (nouveau joueur)

- 0 €, améliorations au niveau 1, aucun employé, **aucune recette débloquée** (`recipes` à `false`,
  y compris Margherita : elle sera débloquée par le Four dans une étape suivante) ;
- aucune construction, seule la zone `base` est ouverte, aucun contrat validé, aucun repère touché (`spots = {}`), `legacy = false`.

### Fiche ancienne (v1 à v6)

- tous les champs v6 sont conservés avec les mêmes règles de nettoyage qu'avant (bornes, quêtes
  connues, reçus, avis, prestige, etc.) ;
- les **constructions historiques** sont reconstituées : la parcelle v1 était complète
  (`Constructions.LEGACY_V1_OWNED` : fondation, murs, fenêtres, porte, toiture, four, comptoir,
  présentoir, tables, éclairage, décoration, terrasse). La terrasse n'est ajoutée que si
  `upgrades.terrace >= 1` (toujours vrai après nettoyage d'une fiche réelle) ;
- zones : `base` et `terrace` ouvertes, les extensions de Prestige restent fermées ;
- contrats de lancement : tous validés, `legacy = true`. Un ancien joueur ne rejoue jamais le
  tutoriel de construction ;
- Margherita est considérée comme débloquée, comme dans l'ancien nettoyage v6.

Toute fiche existante sans bloc v7 valide est traitée comme ancienne, **même si ses données sont
illisibles ou vides** : c'est le choix prudent (« en cas de doute → ancien »). Une fiche `data`
non exploitable (texte, nombre) ne prête pas à conséquence : la copie de secours conserve la
valeur brute et la fiche migrée repart sur les valeurs par défaut. Un bloc `v7` présent mais
invalide (schéma inconnu, `constructions` ou `startup` illisible) déclenche le même repli ancien
afin de ne jamais perdre les constructions d'un joueur.

Une fiche v7 valide garde exactement ses champs : les identifiants inconnus sont retirés, les
valeurs non booléennes remises à `false`, et la zone `base` reste toujours ouverte. Une zone
stockée à `true` est conservée (le Prestige pourra ouvrir des zones sans construction) ; une
construction possédée ouvre aussi sa zone (`unlocksZone`). Si `startup.legacy = true`, les
constructions historiques sont garanties par union, tous les contrats sont considérés validés
et `startup.spots` est vidé. Sinon, `startup.spots` ne garde que les repères d'un contrat
`"spots"` non encore validé : index entiers de 1 à `spotsCount` à `true` ; les clés inconnues,
hors plage ou non booléennes sont retirées. Une fiche v7 sans champ `spots` (écrite avant la
PR #2) reste valide (`schema = 1`) et donne `spots = {}`.

### Correctif : fiche v7 non `legacy` d'une ancienne partie

Une fiche v7 valide peut avoir été créée avant le chantier (version v7 de la PR #1, où le jeu
était encore l'ancien restaurant) ou modifiée : son bloc `startup` indique `legacy = false`,
aucun contrat validé et aucun repère, mais les champs v6 contiennent déjà une partie de
l'ancien jeu. Au chargement (et à l'écriture via `normalizeSaveData`), `SaveSchema.sanitize`
la répare :

- conditions : bloc `v7` valide, `legacy = false`, **aucun contrat validé**, **aucun repère
  touché**, et au moins un signe d'ancien jeu ;
- signes retenus : construction possédée, amélioration au-dessus du niveau 1 (four, comptoir,
  présentoir, Four rapide, Terrasse, Pourboires), employé recruté, recette payante débloquée,
  chiffre d'affaires encaissé (`stats.revenue > 0`) ou Prestige (Rebirths, Jetons Étoile ou
  perk) ;
- l'argent seul n'est retenu que pour une fiche antérieure à la PR #2 (bloc `startup` sans
  champ `spots`) : un nouveau joueur du chantier peut recevoir de l'argent (récompense
  quotidienne, achat Robux) avant de toucher son premier gravat sans être un ancien joueur ;
- effet : `legacy = true`, tous les contrats validés, `spots = {}`, constructions historiques
  garanties par union avec `LEGACY_V1_OWNED` (les constructions déjà possédées sont
  conservées), zones recalculées, **aucune récompense versée** et argent inchangé. Le schéma
  reste `schema = 1` et le format de l'enregistrement ne change pas.

Ne sont jamais réparées : la fiche neuve (0 €, aucune construction, aucun signe), une fiche
dont un contrat est validé ou un repère touché (chantier en cours), et une fiche déjà
`legacy = true` (traitement existant).

---

## 2. Migration d'une fiche ancienne (3 temps)

La migration est exécutée par `PlayerStore.load` (étape 1, avec le verrou de session) puis
`SaveMigration.migrateLegacy` (étapes 2 et 3, sur un adaptateur de `UpdateAsync` injecté) :

1. **Pose du verrou seule.** `UpdateAsync` sur `Player_<UserId>` lit l'enregistrement, vérifie
   qu'il n'y a pas de verrou actif, puis écrit uniquement `lock`. `record.data` et `record.v7`
   ne sont pas modifiés. La fiche reste donc strictement dans son état d'origine. Une valeur
   brute inattendue (non-table) ou une fiche sans enveloppe est rangée dans `record.data` pour
   être conservée telle quelle dans la copie de secours.
2. **Sauvegarde de secours obligatoire.** `SaveMigration.ensureBackup` crée ou vérifie la copie
   de la fiche ancienne sous la clé `Player_<UserId>_v6_backup` (voir section 3). Tant que la
   copie n'est pas confirmée intacte, aucune écriture v7 n'a lieu.
3. **Migration sous verrou.** `UpdateAsync` vérifie que le verrou appartient toujours à cette
   session, reconstruit la fiche v7 (`SaveSchema.sanitize(old.data, nil, deps, now)`), la découpe
   en `data` (v6 + `version = 7`) et `v7`, puis écrit les deux blocs.

### Comportement en cas d'échec

| Situation | Comportement |
| --- | --- |
| Copie de secours créée et vérifiée | Migration enchaînée normalement. |
| Copie de secours existante valide | Conservée telle quelle (jamais réécrite), migration enchaînée. |
| Copie existante illisible (empreinte fausse, structure invalide) | Migration **refusée** (motif `backup`), copie non écrasée, verrou libéré, fiche ancienne intacte. |
| Échec d'écriture de la copie après 3 essais (erreur DataStore) | Migration **refusée** (motif `backup`), verrou libéré, fiche ancienne intacte. |
| Copie absente ou invalide après l'appel | Migration **refusée** (motif `backup`), verrou libéré. |
| Échec d'écriture de la migration après 3 essais | Verrou libéré (motif `datastore`), fiche ancienne intacte, copie de secours en place. |
| Verrou perdu pendant la migration | Aucune écriture (motif `datastore`), avertissement. |
| Joueur parti pendant la migration | Verrou libéré, motif `cancelled`. |
| Fiche d'une version plus récente | Chargement **refusé** (motif `schema`), aucune écriture, verrou non posé. |

Côté joueur (`EconomyService.loadProfile`) :

- motifs `lock`, `backup` et `schema` : le joueur est expulsé avec un message clair, aucune fiche
  par défaut n'est chargée et `PlayerStore` n'a créé aucune session → aucune sauvegarde possible ;
- motif `datastore` : comportement existant conservé (le joueur peut jouer, `SaveFailed = true`,
  aucune sauvegarde n'est autorisée) ; pour une fiche ancienne, la fiche d'origine reste intacte ;
- la sauvegarde de secours étant idempotente, un nouvel essai après un échec d'écriture de la
  migration retrouve la copie existante (étape 2) et ne la recrée pas.

---

## 3. Sauvegarde de secours (`Player_<UserId>_v6_backup`)

Contenu de la clé :

~~~lua
{
	backupSchema = 1,
	createdAt = os.time(),
	sourceVersion = 6, -- version de la fiche ancienne (1 à 6 ; 0 si absente)
	data = { ... }, -- copie profonde brute de record.data (tous les champs, même inconnus ou invalides)
	checksum = "v1:<hash>:<longueur>",
}
~~~

Règles :

- **Jamais écrasée** : `SaveMigration.ensureBackup` ne renvoie une nouvelle copie que si la clé est vide
  (`backupAction(old) == "create"`). Si une copie existe et qu'elle est valide, le callback
  d'`UpdateAsync` renvoie `nil` (aucune écriture) ; si elle est illisible, il renvoie aussi
  `nil` et la migration est refusée (`corrupt`). L'atomicité d'`UpdateAsync` protège contre deux
  migrations simultanées.
- **Intégrité vérifiée** : l'empreinte couvre `backupSchema`, `createdAt`, `sourceVersion` et
  `data`. La sérialisation canonique trie les clés et inclut les types, donc l'ordre d'insertion
  n'influence pas l'empreinte. `UpdateAsync` renvoyant la valeur réellement stockée (créée ou
  conservée), `SaveMigration.ensureBackup` vérifie `SaveSchema.verifyBackup` sur cette valeur. Une copie
  tronquée, modifiée ou d'un autre schéma est détectée. Ce n'est pas une signature
  cryptographique : elle protège contre la corruption, pas contre une malveillance.
- **Tous les types DataStore sont couverts** (booléen, nombre, texte, table) ; un type non
  gérable rend l'empreinte `nil` et la copie est refusée.
- **Restauration manuelle** (uniquement dans un lieu de test) : réécrire
  `Player_<UserId> = { data = <contenu de backup.data> }` sans bloc `v7` ni verrou. La fiche sera
  alors relue comme une fiche ancienne et migrée à nouveau au prochain chargement.

---

## 4. Ancienne version du jeu et fiche v7

- **Sens v7 → v6 (ancien serveur).** Un serveur resté en v6 qui charge une fiche v7 nettoie
  `record.data` en v6 et écrit `record.data = nouvelleFicheV6` ; il ignore et conserve
  `record.v7`. Au retour sur un serveur v7, les deux blocs sont repris : les gains v6
  (argent, améliorations, recettes…) **et** les constructions/zones/contrats v7 sont préservés.
  Un joueur migré (`legacy = true`) voit en plus ses constructions historiques ré-affirmées par
  `deriveLegacyConstructions`.
- **Sens v6 → v7 (fiche future).** `SaveSchema.isFutureRecord` refuse toute fiche dont
  `data.version > 7` ou `v7.schema > 1` (`PlayerStore.load` renvoie `schema`) ; `runSave` refuse
  aussi d'écraser une telle fiche. Une version plus récente n'est jamais rétrogradée.

Limite connue : un joueur qui joue sur un serveur v6 pendant un déploiement progressif ne voit
pas ses constructions v7 dans le gameplay v6 (l'ancien code ne les lit pas), mais elles ne sont
pas perdues. Les serveurs Roblox sont de toute façon remplacés au déploiement ; ce garde-fou
protège la fenêtre de transition et un éventuel retour arrière de code.

---

## 5. Comparaison `sameData` étendue

`SaveSchema.samePlayerData(storedData, storedV7, newData, deps, now)` remplace l'ancien
`sameData`. Elle nettoie la fiche stockée (bloc `data` + bloc `v7`) puis la compare champ par
champ à la fiche canonique à écrire : tous les champs v6, mais aussi `constructions`, `zones` et
`startup` (`completed`, `legacy` et `spots`). Elle sert à la garde « réponse perdue » de la sauvegarde
finale : si le verrou a déjà été retiré et que le stockage contient exactement nos données, la
sauvegarde est confirmée. Une fiche future ou un bloc `v7` absent ne sont jamais considérés
comme identiques.

---

## 6. Catalogue, contrats et interface de construction

- **`Config.Constructions`** : liste ordonnée `LIST` (identifiants uniques, prérequis listés
  avant l'élément, donc sans cycle), `ById`, `ids`, `ZONES`, `BASE_ZONE`, `LEGACY_V1_OWNED`,
  `get`, `getPrice`, `prerequisitesMet`, `createOwned`, `createZones`. La fondation est la seule
  construction à 0 € ; le Four débloque `Margherita` ; les extensions `storage`, `proKitchen`
  (Prestige 1) et `diningRoom` (Prestige 2) ouvrent de nouvelles zones.
- **`Config.Startup`** : six contrats ordonnés (`clear_lot`, `trace_slab`, `first_stone`,
  `raise_walls`, `kitchen`, `open_service`) : repères physiques (gravats, piquets) puis
  constructions et Chef offert. `unlocksConstruction` et `unlocksEmployee` désignent ce que le
  contrat rend disponible gratuitement **pendant qu'il est actif** (bouton de la fondation,
  recrutement du Chef) ; `requires` liste ce qu'il faut réaliser pour le valider et recevoir
  `reward`. `StartupState` contient `completed`, `legacy` et `spots` (index des repères touchés
  du contrat `"spots"` en cours). Les tests simulent la chaîne : 0 € au départ, aucun solde
  négatif, 50 € restants à la fin (160 € de récompenses − 110 € de constructions).
- **`Config/init.luau`** ré-exporte `Config.Constructions` et `Config.Startup`.
- **`ConstructionBuilder`** : `new(knownIds)` crée un registre isolé ; `registerIn`,
  `buildIn` (renvoie `(résultat, nil)` ou `(nil, "unknown_id" | "missing_builder")`),
  `hasBuilderIn`, `getMissingIn`. Le registre partagé du serveur est configuré par
  `PlotBuilder/init.luau` (`ConstructionBuilder.configure(Config.Constructions.ids)`) ; la
  fondation et les constructions du chantier y sont enregistrées par `PlotBuilder`
  (`ConstructionBuilder.register("foundation", Foundation.build)`, puis `walls`, `oven`,
  `counter`, `display` depuis `PlotBuilder/Constructions/`), les constructeurs des étapes
  suivantes s'y enregistreront de la même façon.
- **`StartupRules`** (module serveur pur) : validation des contrats à partir de
  `Config.Startup.LIST` (repères, conditions, fondation offerte pendant `first_stone`,
  Chef niveau 1 offert pendant `open_service`, récompense unique, réparation, `legacy`
  sans récompense, copie propre de l'état).
  `StartupService` orchestre le chantier côté serveur (repères, panneau, sauvegarde de la
  progression `startup.spots` comprise) et `ConstructionService` gère les boutons physiques
  (achats des constructions, poste du Chef, sauvegarde immédiate, reconstruction des éléments
  possédés sans doublon) ; les règles et les prix des boutons sont dans `ConstructionRules`
  (module serveur pur).
- **construction progressive** (`ConstructionProgression`, module serveur pur, et
  `ConstructionAnimator`, rendu serveur) : aucune nouvelle donnée sauvegardée, le schéma reste
  v7 (`v7.schema = 1`). La possession, le contrat et la récompense sont validés dans le même instant que l'achat,
  puis la sauvegarde immédiate est terminée avant le démarrage de l'animation ; l'état visuel
  (étape en cours, pièces visibles) n'est jamais persisté et n'a aucune valeur pour la
  progression. Une animation
  interrompue ou en erreur est remplacée par l'état final exact des pièces ; à la reconnexion,
  `ensureOwned` reconstruit directement l'état final sans rejouer d'animation et sans doublon.
  `PlotService.destroyPlotRuntime` libère les animations de la parcelle avant sa destruction.

---

## 7. Tests

~~~bash
rokit install                       # installe rojo, selene, stylua, luau-lsp, lune (rokit.toml)
lune run tests/run.luau             # 95 tests hors Studio
rojo build default.project.json -o PizzeriaTycoon.rbxlx
selene src/ && selene tests/
stylua --check src/                 # + les fichiers de tests
~~~

Les tests couvrent :

- **catalogue et contrats** (11 tests) : unicité des identifiants, prérequis connus et sans
  cycle, prix, zones, déblocages (recette Margherita, zones de Prestige), helpers, reconstitution
  de la parcelle v1, formes des contrats, ordre de validation, chaîne finançable de 0 € à 50 €,
  cohérence des `Deps` ;
- **schéma et migration** (22 tests) : fiche neuve, migrations v1, v2, v3, v4, v5 et v6, reçus
  (tri, 100 maximum), conservation de tous les champs, constructions reconstituées, fiche v7
  valide, ancien joueur `legacy`, blocs v7 illisibles, données invalides (NaN, infini, types
  incorrects), fiche vide ambiguë, fence des versions futures, découpage `data`/`v7`,
  `normalizeSaveData`, `samePlayerData`, simulation d'une réécriture par l'ancienne version v6,
  réparation des fiches v7 non `legacy` d'une ancienne partie (chaque signe, restaurant complet
  préservé sans récompense, nouveaux joueurs et chantiers en cours non affectés, écriture via
  `normalizeSaveData`), sauvegarde de secours (création, copie profonde, altérations, empreinte
  stable, `backupAction`) ;
- **orchestration de la migration** (11 tests, stockage en mémoire imitant `UpdateAsync`) :
  copie absente créée et vérifiée puis fiche migrée sous verrou, copie existante valide jamais
  réécrite, copie illisible (empreinte fausse ou texte) refusée sans écrasement ni écriture v7,
  échec d'écriture de la copie (3 essais) ou de la migration (copie conservée, fiche intacte,
  nouvel essai sans réécrire la copie), réponse perdue puis nouvel essai (copie conservée,
  migration idempotente), verrou perdu (aucune écriture), donnée brute non-table conservée dans
  la copie, fiche invalide (copie brute intégrale, fiche nettoyée) ;
- **interface de construction** (6 tests) : registres isolés et partagé, doublons, identifiants
  inconnus, constructeur absent, configuration ;
- **chantier de départ** (17 tests) : nouveau joueur (0 €, aucun contrat, contrat `clear_lot`
  actif), repères dans n'importe quel ordre et une seule fois, index invalides et contrats non
  actifs ignorés, `trace_slab`, fondation offerte seulement pendant `first_stone`, ordre strict
  des contrats, conditions `requires` (constructions, employé, recette), chaîne complète
  (160 € de récompenses, 110 € de dépenses, solde final 50 €), ancien joueur `legacy` sans
  récompense ni repères, réparation d'un état interrompu, trous sans double récompense,
  sauvegarde v7 des repères (valides conservés, invalides retirés, ancien format sans `spots`,
  `legacy` vidé), `split`/`normalizeSaveData`/`samePlayerData`, reconnexion en plein contrat
  (2 gravats sur 4 puis 1 piquet sur 3) et copie d'état ;
- **boutons de construction** (13 tests) : catalogue et prix serveur, achat valide et refusé
  (argent, déjà possédée, prérequis, progression), gardes serveur (propriétaire, parcelle,
  legacy, distance, anti-spam), double interaction sans double débit, Chef niveau 1 offert
  uniquement pendant `open_service`, constructions optionnelles jamais proposées, sauvegarde
  et reconnexion, reconstruction sans doublon, compatibilité legacy, chaîne complète à 50 € ;
- **construction progressive** (15 tests) : plans ordonnés et courts (2 à 3 étapes, ≤ 2 s),
  pièces majeures à l'étape attendue et repli sur l'étape finale, plan de révélation adapté au
  modèle, achat qui atteint son état final, ordre et horaires des étapes avec pièces visibles
  à chaque étape, achat unique et déroulé finalisé jamais rejoué, animation interrompue sans
  perte de possession ni de sauvegarde, reconnexion sans animation, reconstruction sans doublon
  après rafraîchissements ou nouvel achat, isolation des parcelles entre joueurs, interactions
  répétées ou presque simultanées sans double débit ni double animation, legacy et schéma v7
  inchangés (aucune nouvelle clé sauvegardée), économie et contrats intacts (160 € de
  récompenses, 110 € dépensés, solde 50 €), erreurs et interruptions sans blocage de la
  progression (solde final 50 €), états terminaux idempotents.

### Ce qui reste à tester dans Roblox Studio (non exécutable hors Studio)

Les tests Lune valident la logique pure (`SaveSchema`, catalogue, contrats, registre,
`ConstructionProgression`) et l'orchestration des étapes 2 et 3 de la migration
(`SaveMigration` sur un stockage en mémoire qui imite `UpdateAsync` : copie jamais écrasée,
copie corrompue, pannes et réponses perdues, verrou perdu). La construction progressive est
simulée avec les vrais modules purs (`ConstructionProgression`, `ConstructionRules`,
`StartupRules`, `SaveSchema`) et des hooks/pièces factices : les tests ne remplacent pas le
rendu réel de `ConstructionAnimator` (TweenService, poussière, réplication). Les vrais modules
purs `Economy`, `Employees`, `Constructions`, `Startup`, `SaveSchema` et `ConstructionProgression`
sont chargés ; les limites de `Config/Prestige`, `Config/Reviews` et `ServerConfig` sont
recopiées dans `tests/fixtures.luau` (une dérive de ces bornes ne ferait échouer aucun test).
Restent propres à Roblox Studio : le rendu du chantier (sol nu, gravats, piquets, panneau,
invitations `ProximityPrompt`), le rendu réel de la construction progressive (fondu des pièces
étape par étape, absence de flash du bâtiment complet, poussière discrète, rétablissement des
lumières/particules du four), le HUD et le guide en jeu, l'étape 1 de `PlayerStore.load` (pose
du verrou, reprise d'une session de ce serveur, attente bornée), le câblage des motifs d'échec
dans `EconomyService` (expulsions) et le comportement réel de `DataStoreService`. Un test
DataStore réel reste à faire dans un **lieu de test publié** avec « Enable Studio Access to
API Services » :

1. Nouveau joueur : 0 €, aucune construction ; recharger → fiche v7 `{ data, v7, lock }` correcte.
2. Ancien joueur (fiche v6 fabriquée dans le lieu de test) : chargement → `Player_<UserId>_v6_backup`
   créée, fiche v7 écrite, constructions reconstituées, contrats validés, aucune perte de champ.
3. Relancer deux fois le même ancien joueur : la copie de secours garde son `createdAt` d'origine.
4. Copie de secours altérée volontairement : le joueur est expulsé (`backup`), la copie et la
   fiche ancienne restent inchangées.
5. Fiche avec `version = 8` ou `v7.schema = 2` : le joueur est expulsé (`schema`), rien n'est écrit.
6. Deux connexions rapides, départ pendant la migration, coupure DataStore simulée.
7. Fiche v7 non `legacy` d'une ancienne partie (argent, améliorations, employés, chiffre
d'affaires, Prestige) : chargement → `legacy = true`, contrats validés, constructions
historiques, aucun euro ajouté, fiche réécrite en schéma 1.
8. Achat d'une construction (fondation, murs, four, comptoir, présentoir) : les pièces
   apparaissent dans l'ordre prévu en environ 1 s, le modèle complet n'est jamais visible
   avant l'animation, la poussière est discrète et les flammes/lumières du four fonctionnent
   après l'animation.
9. Départ du joueur ou arrêt du serveur pendant l'animation, puis reconnexion : la
   construction est présente et complète, aucun doublon, aucune nouvelle animation, le
   contrat et l'argent correspondent à l'achat.
10. Deux joueurs sur deux parcelles : l'animation de l'un ne touche pas la parcelle de
    l'autre ; une interaction répétée sur un bouton ne produit ni double achat ni seconde
    animation.
