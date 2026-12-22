# Plan du projet — Tycoon Pizzeria

Ce document décrit tout le projet Tycoon Pizzeria : ce qui existe déjà (étapes 1 à 5, rétention, quêtes quotidiennes, avis et classement serveur) et toutes les étapes suivantes (6 à 10), dans l'ordre. Il sert de référence unique à toute personne ou IA (Claude, ChatGPT, Gemini…) qui reprend le projet. Chaque étape est assez précise pour être codée sans deviner, sans casser l'existant et sans créer de faille.

- Dépôt : https://github.com/Clickdroit/robloxaaaaa (branche `main`).
- Version du document : 4 (rétention, quêtes quotidiennes, avis et classement serveur intégrés, fiche joueur version 3 : voir section 3.8 ; l'économie du four a été revue sur la branche `feat/economie` : voir section 3.2 ; le décor est découpé en modules sur la branche `refactor/decor` : voir section 3.7 ; les versions futures de la fiche sont décalées en conséquence : voir section 4.1).

## 1. Mode d'emploi (pour l'IA qui reprend le projet)

1. Lis les sections 2, 3 et 4 en entier avant de coder. Ce sont les règles et les contrats communs.
2. Implémente **une seule étape à la fois**, dans l'ordre (3, puis 4, puis 5…). Ne code pas les étapes suivantes par anticipation, même si le plan les décrit.
3. Avant de modifier un fichier, lis-le. Les noms exacts (fichiers, fonctions, attributs, messages) sont dans ce document : respecte-les.
4. Si une contradiction ou une ambiguïté apparaît entre ce document et le code, signale-la au lieu de deviner.
5. Après chaque étape : mets à jour `README.md`, reconstruis `PizzeriaTycoon.rbxlx` (si Rojo est disponible), vérifie que tout compile, puis fais les tests Studio listés dans l'étape.
6. Livre toujours : la liste des fichiers modifiés, ce qui a changé, ce qui a été vérifié, et ce qui reste à tester dans Studio.

Exemple de demande à envoyer à une IA : « Implémente uniquement l'étape 3 de plan.md. Respecte les sections 2 et 4. Ne touche pas aux étapes suivantes. »

## 2. Règles non négociables

1. **Le serveur décide de tout.** L'argent, les prix, les niveaux, les récompenses et les achats sont calculés et modifiés par le serveur. Le client ne fait qu'afficher et envoyer des demandes.
2. **Le client ne calcule jamais d'argent** et n'envoie jamais de montant, de prix, de niveau ni de pseudo. Un message client contient seulement une action et, au besoin, un identifiant choisi dans une liste connue.
3. **Tout message client est validé** : type de l'argument, valeur dans une liste blanche, joueur autorisé, état du joueur, cooldown anti-spam. Les messages inconnus ou mal formés sont ignorés sans erreur.
4. **Aucune attente entre la vérification et la modification.** Un gestionnaire de message serveur vérifie puis modifie tout de suite (pas de `task.wait`, pas d'appel réseau entre les deux).
5. **Sauvegarde : ne jamais écraser de vraies données.** Si le chargement échoue, le joueur joue avec les valeurs par défaut et sa session n'est pas sauvegardée. Toute nouvelle donnée sauvegardée passe par le champ `version`, un nettoyage strict (section 4.2) et une migration (section 4.1).
6. **Ne jamais renommer** un nom de DataStore, une clé `Player_<UserId>`, un identifiant d'amélioration (`oven`, `counter`, `display`) ou de décoration sans une migration explicite : ils sont déjà dans les fiches des joueurs.
7. **Code simple, niveau débutant** : commentaires en français, noms de variables et de fonctions en anglais, interface en français, `--!strict` en haut de chaque fichier, aucune bibliothèque externe. Pas de code « malin » inutile.
8. **Ne pas anticiper** : une étape = un système testable. Pas de fonctionnalité bonus non demandée.
9. **Nettoyage** : toute connexion ou objet créé pour un joueur est déconnecté ou détruit quand il quitte (ou quand sa parcelle est libérée). Les tables par joueur sont vidées au départ.
10. **Plafonds numériques** : l'argent est un entier plafonné à `Config.MAX_MONEY` (1 000 000 000 000 000, bien en dessous de la limite exacte des nombres Lua et de `IntValue`). Toute valeur venue d'une fiche est bornée.
11. **Vérifier à chaque étape** : `stylua --check src/`, `rojo build default.project.json -o PizzeriaTycoon.rbxlx`, `luau-lsp analyze` (si disponible), JSON valides, puis les tests Studio de l'étape. Ne pas passer à l'étape suivante tant qu'un test de l'étape en cours échoue.

## 3. État actuel (étapes 1 à 5, rétention, quêtes, avis et classement serveur terminés)

### 3.1 Arborescence

| Fichier | Rôle |
| --- | --- |
| `default.project.json` | Projet Rojo : construit le lieu. Contient `Workspace.World`, `Workspace.Plots` (dossier vide), `ReplicatedStorage.Shared.Config`, `ReplicatedStorage.Shared.Remotes` (8 `RemoteEvent` : `RequestUpgrade`, `ClaimDailyReward`, `ClaimQuest`, `SubmitReview`, `RetentionState`, `LeaderboardUpdate`, `ReviewOffer`, `Notify`), les modules serveur (`TycoonServer`, `PlotBuilder` et ses sous-modules, `PlayerStore`, `RetentionService`, `VisitService`, `ServerLeaderboard`), `StarterGui.HudGui`, les scripts client (`Hud`, `NotificationController`, `RetentionController`). |
| `src/ReplicatedStorage/Shared/Config.luau` | Tous les réglages (économie, délais, parcelles, rétention, quêtes quotidiennes, avis, classement serveur). Partagé serveur + client. |
| `src/ServerScriptService/TycoonServer.server.luau` | Règles du jeu : parcelles, file d'attente, argent, cuisson et service des pizzas (pourboires inclus), achats d'amélioration, chiffre d'affaires, sauvegarde auto, arrêt serveur ; branche les services de rétention, de visite et de classement. |
| `src/ServerScriptService/PlotBuilder/` | Décor d'une parcelle, découpé en modules (section 3.7) : `init.luau` (assemblage et fonctions publiques), `Common.luau` (palette, mesures, types, construction), `Decor/` (sous-modules sol, façade, murs, pergolas, entrée, comptoir), `Terrace.luau` (tables et chaises), `Oven.luau` (four, présentoir, enseigne, paliers). Ne décide de rien. |
| `src/ServerScriptService/PlayerStore.luau` | Chargement / sauvegarde / verrou de session (DataStore), fiche version 3 et migrations. |
| `src/ServerScriptService/RetentionService.luau` | Récompense quotidienne (7 jours), boosts temporaires, 3 quêtes quotidiennes, messages `ClaimDailyReward`, `ClaimQuest`, `RetentionState`. |
| `src/ServerScriptService/VisitService.luau` | Visites de parcelles, avis 1 à 5 étoiles, `ReviewOffer` / `SubmitReview`, note moyenne et bonus de pourboires. |
| `src/ServerScriptService/ServerLeaderboard.luau` | Classement serveur (chiffre d'affaires et note moyenne), panneaux `SurfaceGui` dans le monde, message `LeaderboardUpdate`. |
| `src/StarterGui/HudGui.model.json` | Interface : `ScreenGui` `HudGui` (ResetOnSpawn=false, CoreUISafeInsets) contenant `MainCard` (avec `MenuRow`), `DailyCard`, `QuestsCard`, `LeaderboardCard`, `ReviewPanel`, `NotificationToast` et `PopupLabel`. |
| `src/StarterPlayerScripts/Hud.client.luau` | Client : affiche l'argent, le four, popups et sons, adapte `MainCard` aux petits écrans, envoie la demande d'achat. |
| `src/StarterPlayerScripts/NotificationController.client.luau` | File d'alertes à l'écran : quête terminée, récompense quotidienne disponible, messages `Notify`. |
| `src/StarterPlayerScripts/RetentionController.client.luau` | Cartes Quotidien, Quêtes et Classement, panneau d'avis 5 étoiles, envoi de `ClaimDailyReward`, `ClaimQuest` et `SubmitReview`. |
| `src/Workspace/World.model.json` | `Folder` `World` : `Ground` (270×1×84, dessus à y=0, z de −32 à 52) et `SpawnLocation` (12×1×10, position (0, 0,5, 34)). |
| `PizzeriaTycoon.rbxlx` | Lieu généré par `rojo build` (à reconstruire après chaque modification de `src/` ou du projet). |
| `README.md` | Notice du jeu : test, sauvegarde Studio, rangement des fichiers. |

### 3.2 Config actuelle (économie du four revue)

Constantes : `MAX_PLOTS = 6`, `PLOT_SPACING = 40`, `PLOT_SIZE = 32`, `STARTING_MONEY = 0`, `MAX_OVEN_LEVEL = 50`, `BASE_PIZZA_VALUE = 5`, `OVEN_WAIT_MIN_SECONDS = 10`, `OVEN_WAIT_MAX_SECONDS = 600`, `PIZZA_INTERVAL_TENTHS = 20`, `MAX_READY_PIZZAS = 3`, `PRODUCTION_TICK = 0.1`.
Fonctions :
- `getPizzaValue(level) = floor(BASE_PIZZA_VALUE * level^1.5)`.
- `getOvenWaitSeconds(level)` : temps d'attente visé, de 10 s au niveau 1 à 600 s au niveau 50 (linéaire, borné à `MAX_OVEN_LEVEL`).
- `getOvenPrice(level) = floor((getPizzaValue(level) / (PIZZA_INTERVAL_TENTHS / 10)) * getOvenWaitSeconds(level))`. Au niveau 50, le prix n'est jamais payé (niveau max).

L'ancienne formule `floor(25 * 1,5^(niveau - 1))` avec un gain `5 × niveau` est abandonnée : elle demandait des heures au niveau 30 et des mois au niveau 50. En supposant que le joueur sert chaque pizza dès qu'elle est prête (une pizza toutes les 2 s), chaque niveau demande maintenant entre 10 secondes et 10 minutes :

| Niveau | Gain par pizza | Prix du niveau suivant | Temps d'attente |
| ---: | ---: | ---: | ---: |
| 1 | 5 € | 25 € | 10 s |
| 10 | 158 € | 9 351 € | 1 min 58 s (118 s) |
| 20 | 447 € | 53 366 € | 3 min 59 s (239 s) |
| 30 | 821 € | 147 444 € | 5 min 59 s (359 s) |
| 40 | 1 264 € | 303 102 € | 8 min (480 s) |
| 50 | 1 767 € | 530 100 € (niveau max, non achetable) | 10 min (600 s) |

Les fiches existantes restent valides : la fiche est passée en version 3 avec la rétention (section 3.5) ; l'argent et les niveaux sont conservés.

Rétention, quêtes, avis et classement serveur (intégrés, section 3.8) :
- Récompense quotidienne : `DAILY_RESET_SECONDS = 172800` (48 h), `DAILY_REWARDS` (7 entrées : 50 €, 100 €, 150 € + boost cuisson ×1,5 5 min, 250 € + bonus pourboires ×2 5 min, 350 € + boost cuisson ×2 5 min, 500 € + boost cuisson ×2 10 min, 1 000 € + boost cuisson ×2 10 min + bonus pourboires ×2 10 min), `DAILY_REWARD_COUNT = 7`, `DAILY_BOOST_MAX = 10` ; fonctions `formatMultiplier`, `formatSeconds`, `formatDailyReward`, `getDailyReward(day)`, `getBoostedIntervalTenths(baseTenths, multiplier)`.
- Quêtes quotidiennes : `DAILY_QUEST_COUNT = 3`, `DAILY_QUEST_MAX_PROGRESS = 1 000 000`, `DAILY_QUEST_TIERS` (3 paliers par type : `serve` 5/10/20 pizzas → 100/180/320 € ; `earn` 250/500/1 000 € → 120/220/400 € ; `upgrade` 1/2/3 achats → 80/160/260 €), `DAILY_QUEST_KINDS = { "serve", "earn", "upgrade" }` ; `getDailyQuests(day, userId)` choisit un palier par type avec `(day + userId + index × 7) % 3` (le serveur et le client obtiennent les mêmes quêtes).
- Classement serveur : `SERVER_LEADERBOARD_REFRESH = 10` s, `SERVER_LEADERBOARD_SIZE = 5`.
- Avis : `REVIEW_COOLDOWN_SECONDS = 1800` (30 min), `REVIEW_MIN_STARS = 1`, `REVIEW_MAX_STARS = 5`, `REVIEW_TIP_BONUS_PER_STAR = 0.01`, `REVIEW_MAX_COUNT = 1 000 000 000`, `REVIEW_GIVEN_MAX_ENTRIES = 100`, `VISIT_CHECK_INTERVAL = 0.5`, `VISIT_MAX_HEIGHT = 40` ; `getReviewTipRate(sum, count) = clamp(sum / count, 0, 5) × 0,01` (0 si aucun avis).

### 3.3 Serveur actuel (`TycoonServer` et modules serveur)

- Cartes par joueur : `plotsByPlayer` (`PlotData = { slot, center, model, signLabel, prompt, promptConnection, pizzas, readyPizzas, progressTenths, lastServe }`), `moneyByPlayer` (`IntValue` leaderstats « Argent »), `upgradesByPlayer` (`{ oven, counter, display }`), `saveEnabledByPlayer` (true si la fiche a été chargée), `revenueByPlayer` (chiffre d'affaires total : ventes + pourboires), `usedSlots`, `waitingPlayers` (file d'attente, ordre d'arrivée), `lastUpgradeRequest`.
- `onPlayerAdded` : crée `leaderstats.Argent`, appelle `PlayerStore.load` (peut attendre), détecte un départ pendant le chargement (libère le verrou), applique l'argent, les niveaux et les données de rétention et de visite (`RetentionService.onPlayerLoaded`, `VisitService.onPlayerLoaded`) ; en cas d'échec, valeurs par défaut et `SaveFailed = true`. Puis `givePlot` ou file d'attente (`OvenLevel = 0`), et `RetentionService.syncPlayer(player)`.
- `givePlot(player, slot)` : construit la parcelle (`PlotBuilder.buildPlot`), branche `ServePrompt.Triggered` dans `PlotData.promptConnection` (propriétaire seulement, `SERVE_COOLDOWN = 0.15` s), abonne `CharacterAdded` pour téléplacer le personnage devant le four, puis `refreshPlayer`.
- Servir une pizza : `baseValue = Config.getPizzaValue(oven)`, `tipRate = VisitService.getTipRate(player) × RetentionService.getTipBoost(player)`, `tip = floor(baseValue × tipRate)`, `earned = baseValue + tip` ; `addMoney(player, earned)`, ajout à `revenueByPlayer`, `RetentionService.onPizzaServed(player, earned)`, `refreshPlayer`.
- `refreshPlayer` : attributs `OvenLevel`, `CounterLevel`, `DisplayLevel`, `ReadyPizzas` (valeurs à 0 en attente de parcelle), apparence et enseigne du four, `prompt.Enabled`, pizzas visibles.
- `RequestUpgrade.OnServerEvent` (un argument `"oven"`, `"counter"` ou `"display"`) : exige une parcelle, vérifie le type et l'identifiant, cooldown `UPGRADE_COOLDOWN = 0.2` s, niveau max, prix serveur, solde ; puis débit, niveau +1, `RetentionService.onUpgradeBought(player)`, `refreshPlayer`.
- Cuisson : toutes les `Config.PRODUCTION_TICK` (0,1 s) ; intervalle = `Config.getBoostedIntervalTenths(Config.getPizzaIntervalTenths(counter), RetentionService.getCookBoost(player))`, capacité = `Config.getMaxReady(display)` ; four en pause quand le présentoir est plein.
- `buildSnapshot(player)` (version 3) : instantané complet `{ version = 3, money, upgrades, revenue, rating, daily, quests, reviewsGiven }` à partir des cartes serveur et de `RetentionService.buildSnapshot` / `VisitService.buildSnapshot`. Utilisé par le départ, l'auto-sauvegarde (`AUTOSAVE_INTERVAL = 90` s, `releaseLock = false`) et `BindToClose` (`releaseLock = true`, tâches sous `pcall`, `remaining` toujours décrémenté).
- `onPlayerRemoving` : prend l'instantané et `canSave` avant toute attente, vide les cartes (`revenueByPlayer`, services, etc.), retire de la file, détruit la parcelle et redonne l'emplacement au premier joueur en attente, puis sauvegarde si `canSave`.
- `getPlotCenter(player)` (centre de la parcelle ou `nil`) et `getLeaderboardEntries()` (pizzerias des joueurs connectés ayant une parcelle : `userId`, `name`, `revenue`, `ratingAverage`, `ratingCount`).
- Démarrage : `RetentionService.start({ addMoney })`, `VisitService.start({ getPlotCenter })`, `ServerLeaderboard.start({ getEntries = getLeaderboardEntries })`, puis `Players.PlayerAdded` / `PlayerRemoving` connectés et `task.spawn(onPlayerAdded, player)` pour les joueurs déjà présents.

### 3.4 Client actuel (`HudGui`, `Hud`, `RetentionController`, `NotificationController`)

- `MainCard` (Frame, `AutomaticSize = Y`, `UIListLayout` vertical) contient, dans l'ordre : `MoneyCaption` 1, `MoneyLabel` 2, `Divider` 3, `ReadyLabel` 4, `UpgradeOvenButton` 5, `UpgradeCounterButton` 6, `UpgradeDisplayButton` 7, `MenuRow` 8 (`DailyButton`, `QuestsButton`, `LeaderboardButton`), `SaveWarningLabel` 9 (caché sauf échec de chargement), plus `UIPadding` et `UICorner`.
- `HudGui` contient aussi `PopupLabel`, `DailyCard`, `QuestsCard`, `LeaderboardCard` (même largeur max 280 px et même marge 16 px que `MainCard` ; une seule carte visible à la fois), `ReviewPanel` (5 boutons étoile) et `NotificationToast` (`ZIndex = 20`).
- `Hud.client.luau` lit `leaderstats.Argent` et les attributs `OvenLevel`, `CounterLevel`, `DisplayLevel`, `ReadyPizzas`, `SaveFailed` ; affiche les popups d'argent et joue les sons ; adapte `MainCard` aux petits écrans (section 4.10) ; envoie `RequestUpgrade` avec `"oven"`, `"counter"` ou `"display"`.
- `RetentionController.client.luau` demande `RetentionState` à l'arrivée, remplit les cartes Quotidien (récompense du jour, boosts actifs), Quêtes (3 quêtes, bouton de réclamation) et Classement (top chiffre d'affaires et top note moyenne reçus par `LeaderboardUpdate`), affiche le panneau d'avis sur `ReviewOffer`, et envoie `ClaimDailyReward`, `ClaimQuest` (numéro 1 à 3) ou `SubmitReview` (nombre d'étoiles). En mode compact, les cartes et le panneau d'avis s'adaptent à l'écran.
- `NotificationController.client.luau` met les alertes en file et les affiche une par une : récompense quotidienne disponible et quête terminée non réclamée (dédupliquées par jour et par quête à partir de `RetentionState`), et messages ponctuels `Notify` (récompense réclamée, avis envoyé ou reçu). Il redemande `RetentionState` après 0,3 s pour ne pas manquer le premier envoi.
- Le client lit `Config` seulement pour les textes d'affichage.

### 3.5 Sauvegarde actuelle (`PlayerStore`, version 3)

- DataStore `"PizzeriaTycoon"`, clé `"Player_" .. UserId`. Fiche : `{ data = { version = 3, ... }, lock = { owner = sessionId, at = os.time() } }` (pas de `lock` quand la fiche est libre).
- Contenu de `data` (version 3) : `money`, `upgrades = { oven, counter, display }`, `revenue` (chiffre d'affaires total : ventes + pourboires), `rating = { sum, count }` (note de la parcelle), `daily = { lastClaimAt, streak, cookBoost, cookBoostUntil, tipBoost, tipBoostUntil }` (récompense quotidienne et boosts), `quests = { day, entries = { { progress, claimed }, ... } }` (3 quêtes quotidiennes), `reviewsGiven = { [UserId en texte] = horodatage }` (derniers avis donnés).
- Migration : une fiche version 1 (`level`) devient `upgrades = { oven = level, counter = 1, display = 1 }` ; une fiche version 2 garde ses niveaux ; les deux reçoivent les valeurs par défaut des champs de la version 3 (`revenue = 0`, `rating = { sum = 0, count = 0 }`, `daily` neutre, `quests` avec 3 entrées vides, `reviewsGiven = {}`).
- API : `PlayerStore.load(player) -> (boolean, PlayerData?)` ; `PlayerStore.save(player, data: PlayerData, releaseLock: boolean) -> boolean` ; `PlayerStore.release(player)`.
- Chargement : 3 essais (attentes 1 s puis 2 s), `UpdateAsync` qui refuse si un autre verrou est vivant (moins de `LOCK_LEASE_SECONDS = 600` s), sinon nettoie les données (migration incluse), pose le verrou et renvoie `(true, data)`.
- `sanitize` : chaque champ est borné selon la section 4.2 ; `quests.entries` a toujours 3 entrées ; `reviewsGiven` ne garde que des clés `UserId` numériques et les 100 entrées les plus récentes ; un boost sans date de fin repasse à 1 ; NaN, infini, texte et valeurs négatives remplacés par le défaut.
- Sauvegarde : `UpdateAsync` qui vérifie que le verrou appartient à la session, écrit les données, renouvelle le verrou (ou le retire si `releaseLock`). Garde « réponse perdue » : si `releaseLock` et verrou déjà retiré et données déjà identiques (`sameData`, qui compare tous les champs, sous-tables comprises), c'est considéré comme réussi. 3 essais sur erreur réseau ; si le verrou est perdu, arrêt avec avertissement. `sessionByPlayer[player]` est vidé si `releaseLock`.
- `release(player)` : retire le verrou sans toucher aux données (départ pendant le chargement).

### 3.6 Prérequis de test (Studio)

- Tester la sauvegarde exige un lieu **publié** et, dans Studio : **Fichier → Paramètres de l'expérience → Sécurité**, activer **Enable Studio Access to API Services**, puis **Enregistrer**. Ne jamais activer ce réglage sur le jeu en ligne : Studio lit et écrit les vraies données ; utiliser un lieu de test.
- Multi-joueurs : option « Local Server » de Studio. Téléphone : émulateur d'appareils de Studio.

### 3.7 Décor découpé en modules (`refactor/decor`)

L'ancien fichier `PlotBuilder.luau` dépassait 1 200 lignes. Le décor est maintenant rangé dans le dossier `src/ServerScriptService/PlotBuilder/`, déclaré par `"PlotBuilder": { "$path": "src/ServerScriptService/PlotBuilder" }` dans `default.project.json` (Rojo transforme le dossier en `ModuleScript` grâce à `init.luau`) :

| Module | Rôle |
| --- | --- |
| `init.luau` | Assemble la parcelle (`buildPlot`) et expose les fonctions publiques : `buildPlot`, `getSpawnPosition`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, ainsi que les types `Upgrades` et `PlotVisuals`. |
| `Common.luau` | Types partagés `Upgrades` et `PlotVisuals`, palette (`COLOR_*`), mesures (`PLOT_SIZE`, `PLOT_TOP`, `OVEN_Z`, `STAND_*`, `PIZZA_*`…) et fonctions de construction : `createPartCF`, `createPart`, `createUprightCylinder`, `addPointLight`, `addSurfaceText`, `createWallLantern`. |
| `Decor/init.luau` | Assemble les sous-modules du décor et expose `buildGround`, `buildBackFacade`, `buildSideAndFrontWalls`, `buildPergolas`, `buildEntranceGate`, `buildCounter`. |
| `Decor/Ground.luau`, `Facade.luau`, `Walls.luau`, `Pergolas.luau`, `Entrance.luau`, `Counter.luau` | Un constructeur par module : sol, façade arrière et toit, piliers et murs, pergolas, arche d'entrée et auvent, comptoir. La façade est le plus gros sous-module (357 lignes) ; aucun fichier du dossier PlotBuilder/ ne dépasse 800 lignes. |
| `Terrace.luau` | Terrasse repas (`buildDiningTerrace`) et chaises bistrot. |
| `Oven.luau` | Four, présentoir, enseigne et paliers visuels : `createOven`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`. |

Règles :
- Aucun changement de rendu ni de gameplay : les noms des instances, les propriétés, les positions et l'ordre de création sont identiques à l'ancien fichier unique. `TycoonServer` n'est pas modifié et appelle toujours `PlotBuilder.buildPlot`, `PlotBuilder.updateOvenLook`, `PlotBuilder.makeSignText`, `PlotBuilder.setPizzaVisible` et `PlotBuilder.getSpawnPosition`.
- `init.luau` réexporte `makeSignText`, `setPizzaVisible` et `updateOvenLook` depuis `Oven.luau`, ainsi que les types `Upgrades` et `PlotVisuals` définis dans `Common.luau`.
- Dans le reste du document, les listes de fichiers touchés qui citaient `PlotBuilder.luau` désignent désormais le dossier `PlotBuilder/`.
- Pour une future décoration (étape 10, `PlotBuilder.addDecor`), ajouter un module dédié sous `PlotBuilder/Decor/` (par exemple `Decorations.luau`), l'exposer dans `Decor/init.luau` puis réexporter `addDecor` dans `PlotBuilder/init.luau` ; ne pas recréer de fichier `PlotBuilder.luau` à côté du dossier.
- Vérification : `stylua --check src/`, `rojo build default.project.json -o PizzeriaTycoon.rbxlx`, `luau-lsp analyze` et comparaison de l'arbre d'instances construit avant/après (identique).

### 3.8 Rétention, quêtes quotidiennes, avis et classement serveur (intégrés)

**Récompense quotidienne (`RetentionService`).**
- État par joueur : `retentionByPlayer[player] = { daily, questDay, quests, lastDailyRequest, lastQuestRequest, lastStateRequest }`.
- Réclamation possible si jamais réclamée (`lastClaimAt <= 0`), si `now - lastClaimAt > Config.DAILY_RESET_SECONDS` (48 h, la série repart au jour 1) ou si le jour UTC (`floor(os.time() / 86400)`) a changé. Après le jour 7, la série recommence au jour 1.
- À la réclamation (`ClaimDailyReward`, aucun argument, arguments ignorés, cooldown 0,2 s) : `lastClaimAt = now`, `streak = claimDay`, application des boosts sans affaiblir un boost actif plus fort ou plus long (durée prolongée si multiplicateur égal), `addMoney(player, reward.cash)`, puis `RetentionState` et `Notify`.
- Boosts actifs : `RetentionService.getCookBoost(player)` ralentit/accélère la cuisson (`Config.getBoostedIntervalTenths`), `RetentionService.getTipBoost(player)` multiplie le taux de pourboire. Les deux renvoient 1 si aucun boost n'est actif ou si la date de fin est passée.
- État envoyé au client : `day`, `daily = { canClaim, streak, claimDay, rewardText, cash, cookBoost, cookBoostRemaining, tipBoost, tipBoostRemaining }`, `quests = { { key, kind, text, target, reward, progress, claimed, complete } }`.

**Quêtes quotidiennes (`RetentionService`).**
- 3 quêtes actives, une de chaque type (`serve`, `earn`, `upgrade`), paliers choisis par `Config.getDailyQuests(day, userId)` : le serveur et le client calculent les mêmes quêtes.
- État sauvegardé : `quests = { day, entries }`, avec 3 entrées `{ progress, claimed }`. Si le jour UTC change (vérifié toutes les 30 s et à chaque événement), `day` est mis à jour et les 3 entrées repartent à `{ progress = 0, claimed = false }`.
- Progression tenue par le serveur : `RetentionService.onPizzaServed(player, earned)` ajoute 1 à la quête `serve` et `earned` (pizza + pourboire) à la quête `earn` ; `RetentionService.onUpgradeBought(player)` ajoute 1 à la quête `upgrade`. Une quête réclamée ne progresse plus ; la progression est plafonnée à `target`.
- `ClaimQuest` (un entier 1 à 3, sinon ignoré ; cooldown 0,2 s) : vérifie que la quête est terminée (`progress >= target`) et non réclamée, puis met `claimed = true`, `addMoney(player, reward)`, envoie `RetentionState` et `Notify`.
- `RetentionState.OnServerEvent` : demande d'état en lecture seule (cooldown 0,25 s), réponse à l'appelant.
- Aucune table de quêtes n'est envoyée par le client et aucun montant n'est accepté du client.

**Visites et avis (`VisitService`).**
- Toutes les `Config.VISIT_CHECK_INTERVAL` (0,5 s), le serveur cherche, pour chaque joueur, la parcelle d'un autre joueur qui contient son personnage : `|x - cx| <= PLOT_SIZE / 2`, `|z - cz| <= PLOT_SIZE / 2`, `-10 <= y <= Config.VISIT_MAX_HEIGHT` (40).
- À l'entrée dans une parcelle (ou à la sortie d'une parcelle), le serveur envoie `ReviewOffer` au visiteur : `{ active = true, ownerName, canRate, cooldownRemaining, average, ratingCount }` ou `{ active = false }`. Il renvoie aussi la proposition avec `canRate = false` si le délai de 30 min court encore.
- `SubmitReview` (un entier de 1 à 5 uniquement) : cooldown 0,5 s ; vérifie que le joueur est bien dans la parcelle d'un autre joueur connecté qui a une parcelle (position réelle vérifiée serveur), que la parcelle n'a pas atteint `REVIEW_MAX_COUNT`, et qu'aucun avis n'a été donné pour ce propriétaire depuis moins de `Config.REVIEW_COOLDOWN_SECONDS` (30 min).
- Avis accepté, sans attente entre vérification et écriture : `reviewsGiven[tostring(owner.UserId)] = now`, `rating.count += 1`, `rating.sum += étoiles` (plafonné à `REVIEW_MAX_STARS × REVIEW_MAX_COUNT`), fermeture du panneau, `Notify` au visiteur et au propriétaire (moyenne et bonus de pourboire).
- `reviewsGiven` garde au plus `Config.REVIEW_GIVEN_MAX_ENTRIES` (100) couples, les plus récents.
- Bonus de pourboire du propriétaire : `Config.getReviewTipRate(sum, count) = clamp(sum / count, 0, 5) × 0,01` (0 à 5 %), multiplié par le boost temporaire de pourboires. Il s'ajoute à chaque pizza servie et compte dans `revenue` et dans la quête `earn`.

**Classement serveur (`ServerLeaderboard`).**
- Deux panneaux `Part` + `SurfaceGui` dans `workspace.World` : `ServerRevenueBoard` à `(-24, 5, 26)` (en-tête « TOP CHIFFRE D'AFFAIRES ») et `ServerRatingBoard` à `(24, 5, 26)` (en-tête « TOP NOTE MOYENNE »), taille 18 × 10 × 0,6, face `Back` tournée vers le point d'apparition (z = 34).
- Top 5 (`Config.SERVER_LEADERBOARD_SIZE`) des joueurs connectés qui ont une parcelle, trié par chiffre d'affaires décroissant (à égalité : nom en minuscules, puis `UserId`) et, pour la note, parmi les parcelles ayant au moins un avis : moyenne décroissante, puis nombre d'avis, puis nom, puis `UserId`.
- Premier calcul après 1 s, puis toutes les `Config.SERVER_LEADERBOARD_REFRESH` (10 s). Chaque calcul met à jour les deux panneaux et envoie `LeaderboardUpdate:FireAllClients({ revenue = { { name, amount } }, rating = { { name, average, count } } })`.
- Le classement est construit par le serveur à partir de `revenueByPlayer` et de `VisitService.getRating` ; aucun message client ne le modifie. Les montants sont formatés avec `Config.formatMoney` et les notes avec une virgule (« 4,5/5 »).

**Projet et documentation.** Les modules serveur et les scripts client sont déclarés dans `default.project.json` ; les RemoteEvents sont dans `ReplicatedStorage.Shared.Remotes` ; `README.md` décrit les fonctionnalités, la fiche version 3 et les tests Studio.

## 4. Contrats communs à toutes les étapes futures

### 4.1 Fiche joueur : format cible (version 6) et migrations

Forme finale de `data` (toujours écrite en entier, avec `version = 6`) :

```lua
{
    version = 6,
    money = 0,                         -- entier, 0 .. Config.MAX_MONEY
    upgrades = { oven = 1, counter = 1, display = 1 },  -- entiers bornés
    revenue = 0,                       -- chiffre d'affaires total (ventes + pourboires), 0 .. Config.MAX_MONEY
    rating = { sum = 0, count = 0 },            -- somme des étoiles ; nombre d'avis
    daily = {                                   -- récompense quotidienne et boosts
        lastClaimAt = 0,               -- horodatage UTC de la dernière réclamation (0 = jamais)
        streak = 0,                    -- jour de la série (0 = aucune, 1 à 7)
        cookBoost = 1,                 -- multiplicateur de cuisson (1 = aucun)
        cookBoostUntil = 0,            -- fin du boost de cuisson (horodatage UTC)
        tipBoost = 1,                  -- multiplicateur de pourboires (1 = aucun)
        tipBoostUntil = 0,             -- fin du bonus de pourboires (horodatage UTC)
    },
    quests = {                         -- 3 quêtes quotidiennes (RetentionService)
        day = 0,                       -- jour UTC des quêtes (0 = jamais générées)
        entries = {
            { progress = 0, claimed = false },
            { progress = 0, claimed = false },
            { progress = 0, claimed = false },
        },
    },
    reviewsGiven = {},                 -- UserId (chaîne) -> horodatage UTC du dernier avis
    rebirths = 0,                      -- entier, 0 .. Config.MAX_REBIRTHS (étape 6)
    missions = { index = 1, progress = 0 },  -- missions de départ : 1 .. #Config.MISSIONS + 1 ; progress >= 0 (étape 7)
    owned = { lights = true, table = true }, -- identifiants connus de Config.DECORATIONS (étape 10)
}
```

Historique des versions (chaque étape qui change la fiche augmente `version` d'un cran) :

| Étape | Version | Champs | Migration depuis la version précédente |
| --- | --- | --- | --- |
| 2 | 1 | `money`, `level` | — |
| 3 et 4 | 1 | inchangée | aucune |
| 5 | 2 | `money`, `upgrades = { oven, counter, display }` | `level` devient `upgrades.oven` ; `counter = 1`, `display = 1` |
| Rétention (fait, avant les étapes 6 à 10) | 3 | ajoute `revenue`, `rating = { sum, count }`, `daily`, `quests = { day, entries }`, `reviewsGiven` | valeurs par défaut : `revenue = 0`, `rating = { sum = 0, count = 0 }`, `daily` neutre, `quests` avec 3 entrées `{ progress = 0, claimed = false }`, `reviewsGiven = {}` |
| 6 | 4 | ajoute `rebirths` | `rebirths = 0` (les champs de la version 3 sont conservés) |
| 7 | 5 | ajoute `missions = { index, progress }` | `index = 1`, `progress = 0` (ne pas confondre avec `quests`, réservé aux quêtes quotidiennes) |
| 8 et 9 | 5 | inchangée (`revenue` et `rating` existent depuis la version 3) | aucune |
| 10 | 6 | ajoute `owned` | `owned = {}` |

Règles :
- `sanitize` reconstruit toujours une fiche canonique complète (tous les champs présents) à partir de l'ancienne, quel que soit son âge. Une fiche sans `upgrades` est lue comme une version 1 (`level`).
- `version` écrit vaut toujours le numéro le plus récent. Les champs inconnus sont ignorés.
- Pendant le chargement, `PlayerStore.load` réécrit la fiche nettoyée et migrée (comme aujourd'hui) : la migration est donc enregistrée dès l'arrivée.
- `sameData(a, b)` (garde « réponse perdue ») compare **tous** les champs de la version courante, y compris les sous-tables (`upgrades`, `rating`, `daily`, `quests.entries`, `reviewsGiven`, `missions`, `owned`).
- L'étape 8 (classement serveur) est déjà réalisée avec la version 3 (section 3.8) et n'ajoute aucun champ. Les étapes 6, 7 et 10 passent donc la fiche en versions 4, 5 puis 6.

### 4.2 Nettoyage (`sanitize`) : règles exactes par champ

Un nombre est accepté seulement si `type(v) == "number"`, `v >= min` et `v < math.huge` (cela écarte NaN et l'infini). Il est alors arrondi vers le bas avec `math.floor` puis borné à `max`. Sinon on prend la valeur par défaut.

| Champ | Défaut | Min | Max | Remarque |
| --- | --- | --- | --- | --- |
| `money` | 0 | 0 | `Config.MAX_MONEY` (1e15) | — |
| `upgrades.oven` | 1 | 1 | `Config.MAX_OVEN_LEVEL` (1 000 000) | version 1 : lire `raw.level` à la place |
| `upgrades.counter` | 1 | 1 | `Config.COUNTER_MAX_LEVEL` (8) | — |
| `upgrades.display` | 1 | 1 | `Config.DISPLAY_MAX_LEVEL` (5) | — |
| `revenue` | 0 | 0 | `Config.MAX_MONEY` (1e15) | ventes + pourboires depuis toujours |
| `rating.sum` | 0 | 0 | `Config.REVIEW_MAX_STARS × Config.REVIEW_MAX_COUNT` | 0 si `rating.count == 0` ; sinon borné à `count × 5` |
| `rating.count` | 0 | 0 | `Config.REVIEW_MAX_COUNT` (1 000 000 000) | — |
| `daily.lastClaimAt` | 0 | 0 | 10 000 000 000 | 0 = jamais réclamée |
| `daily.streak` | 0 | 0 | `Config.DAILY_REWARD_COUNT` (7) | 0 = aucune série |
| `daily.cookBoost`, `daily.tipBoost` | 1 | 1 | `Config.DAILY_BOOST_MAX` (10) | remis à 1 si la date de fin correspondante est ≤ 0 |
| `daily.cookBoostUntil`, `daily.tipBoostUntil` | 0 | 0 | 10 000 000 000 | horodatages UTC |
| `quests.day` | 0 | 0 | 1 000 000 000 | 0 = jamais générées |
| `quests.entries` | 3 entrées `{ progress = 0, claimed = false }` | — | — | toujours `Config.DAILY_QUEST_COUNT` entrées ; `progress` entier 0 .. `Config.DAILY_QUEST_MAX_PROGRESS` (1 000 000) ; `claimed` seulement si la valeur vaut exactement `true` |
| `reviewsGiven` | `{}` | — | `Config.REVIEW_GIVEN_MAX_ENTRIES` (100) | clés = `UserId` en chiffres (1 à 20 chiffres) ; horodatage entier 0 .. 10 000 000 000 ; garde les 100 entrées les plus récentes |
| `rebirths` | 0 | 0 | `Config.MAX_REBIRTHS` (10 000) | étape 6 |
| `missions.index` | 1 | 1 | `#Config.MISSIONS + 1` | étape 7 ; au-delà : `#Config.MISSIONS + 1` (missions terminées) |
| `missions.progress` | 0 | 0 | 1 000 000 | étape 7 ; sans objet pour les missions `oven`, `counter`, `money` |
| `owned` | `{}` | — | — | étape 10 ; table ; ne garder que les clés présentes dans `Config.DECORATIONS` avec la valeur `true` |

À partir de l'étape 5, `PlayerStore` lit les plafonds et les listes dans `Config` (il fait `require` de `ReplicatedStorage.Shared.Config`) au lieu de ses constantes locales `MAX_MONEY` et `MAX_LEVEL`. Les plafonds de la version 3 sont déjà lus dans `Config` (`DAILY_REWARD_COUNT`, `DAILY_BOOST_MAX`, `DAILY_QUEST_COUNT`, `DAILY_QUEST_MAX_PROGRESS`, `REVIEW_MAX_COUNT`, `REVIEW_MAX_STARS`, `REVIEW_GIVEN_MAX_ENTRIES`).

### 4.3 Attributs du joueur (serveur → client)

Les attributs sont posés sur l'objet `Player`. Un seul helper serveur, `refreshPlayer(player)`, les écrit tous à partir de l'état serveur. Règle : dès qu'un état change (serve, cuisson, achat, renaissance, mission, décoration, arrivée, attente), on appelle `refreshPlayer(player)`. `refreshPlayer` ne fait rien si le joueur n'est plus chargé (`moneyByPlayer[player] == nil`).

| Attribut | Type | Avant chargement | En attente de parcelle | Avec parcelle | Introduit à l'étape |
| --- | --- | --- | --- | --- | --- |
| `OvenLevel` | number | absent (`nil`) | 0 | `upgrades.oven` (≥ 1) | 1 (existant) |
| `CounterLevel` | number | absent | 0 | `upgrades.counter` | 5 |
| `DisplayLevel` | number | absent | 0 | `upgrades.display` | 5 |
| `ReadyPizzas` | number | absent | 0 | 0 .. capacité | 3 |
| `Rebirths` | number | absent | `rebirths` | `rebirths` | 6 |
| `MissionText` | string | absent | `""` | texte de la mission de départ ou `"Missions terminées !"` | 7 |
| `Owned_<id>` | boolean | absent | possédé ou non | possédé ou non | 10 |

`OvenLevel` sert de signal d'état au HUD : `nil` = chargement, `0` = attente, ≥ 1 = prêt. Les autres attributs ne sont lus que dans l'état prêt (sauf `Owned_<id>`).

En plus des attributs, `refreshPlayer(player)` met à jour le décor de la parcelle : texte de l'enseigne, `prompt.Enabled`, pizzas visibles, apparence du four selon le niveau (étape 4).

Les quêtes quotidiennes, la récompense quotidienne, le classement serveur et les avis ne passent pas par des attributs : ils sont envoyés par les RemoteEvents `RetentionState`, `LeaderboardUpdate` et `ReviewOffer` (section 3.8). L'attribut `SaveFailed` (booléen) reste posé sur le joueur en cas d'échec de chargement.

### 4.4 Messages client → serveur (RemoteEvents)

Tous sont rangés dans `ReplicatedStorage.Shared.Remotes` (déclarés dans `default.project.json`).

| Message | Argument accepté | Étape | Validations serveur obligatoires |
| --- | --- | --- | --- |
| `ClaimDailyReward` | aucun (arguments ignorés) | Rétention (fait) | joueur chargé ; cooldown `DAILY_CLAIM_COOLDOWN = 0.2` s ; récompense disponible (`canClaimDaily` : jamais réclamée, jour UTC changé ou plus de 48 h) ; puis, sans attente : argent, série, boosts, `RetentionState` et `Notify` |
| `ClaimQuest` | un entier de 1 à 3 | Rétention (fait) | joueur chargé ; type nombre, entier, 1 ≤ n ≤ `Config.DAILY_QUEST_COUNT` ; cooldown 0,2 s ; quête terminée (`progress >= target`) et non réclamée ; puis, sans attente : `claimed = true`, argent, `RetentionState` et `Notify` |
| `SubmitReview` | un entier de 1 à 5 | Visites (fait) | joueur chargé ; type nombre, entier, `REVIEW_MIN_STARS` ≤ n ≤ `REVIEW_MAX_STARS` ; cooldown 0,5 s ; le joueur est dans la parcelle d'un autre joueur (position vérifiée serveur) ; propriétaire connecté avec parcelle ; délai de 30 min par couple ; `rating.count < REVIEW_MAX_COUNT` |
| `RetentionState` | aucun (lecture seule) | Rétention (fait) | joueur chargé ; cooldown `STATE_REQUEST_COOLDOWN = 0.25` s ; réponse `RetentionState:FireClient` au seul appelant |
| `RequestUpgrade` | une chaîne : `"oven"`, `"counter"` ou `"display"` (sans argument avant l'étape 5) | 1 → 5 | parcelle possédée ; type chaîne ; identifiant connu ; cooldown `UPGRADE_COOLDOWN = 0.2` s ; niveau < niveau max ; argent ≥ prix calculé serveur |
| `RequestRebirth` | aucun (arguments ignorés) | 6 | parcelle possédée ; cooldown `REBIRTH_COOLDOWN = 1` s ; `upgrades.oven >= Config.PRESTIGE_MIN_OVEN_LEVEL` ; `rebirths < Config.MAX_REBIRTHS` |
| `RequestDecor` | une chaîne : identifiant de `Config.DECORATIONS` | 10 | parcelle possédée ; type chaîne ; identifiant connu ; cooldown `DECOR_COOLDOWN = 0.2` s ; pas déjà possédé ; argent ≥ prix |

Messages serveur → client (déjà branchés pour la rétention, les visites et le classement) :

| Message | Contenu | Étape | Remarque |
| --- | --- | --- | --- |
| `RetentionState` (`FireClient`) | `{ day, daily = { canClaim, streak, claimDay, rewardText, cash, cookBoost, cookBoostRemaining, tipBoost, tipBoostRemaining }, quests = { { key, kind, text, target, reward, progress, claimed, complete } } }` | Rétention (fait) | envoyé au chargement, sur demande, après chaque changement de progression et à la réclamation ; lu par `RetentionController` et `NotificationController` |
| `LeaderboardUpdate` (`FireAllClients`) | `{ revenue = { { name, amount } }, rating = { { name, average, count } } }` | Classement (fait) | envoyé après chaque calcul (1 s puis toutes les 10 s) ; lu par `RetentionController` |
| `ReviewOffer` (`FireClient`) | `{ active = true, ownerName, canRate, cooldownRemaining, average, ratingCount }` ou `{ active = false }` | Visites (fait) | envoyé au visiteur à l'entrée ou à la sortie d'une parcelle, et après un refus de délai ; lu par `RetentionController` |
| `Notify` (`FireClient`) | `(kind: string, text: string)` | Rétention / visites (fait) | messages ponctuels (`daily`, `quest`, `review`) affichés par `NotificationController` |

Règles générales : ignorer les arguments en trop ; ne jamais indexer une table avec un argument non validé ; ignorer silencieusement une demande refusée (pas d'erreur, pas de réponse) ; le gestionnaire ne fait aucune attente entre la vérification et la modification ; chaque carte de cooldown est vidée au départ du joueur.

### 4.5 Servir une pizza : `ProximityPrompt` (étape 3)

- L'invitation est un objet `ProximityPrompt` nommé `ServePrompt`, enfant de la partie `Base` du four. Propriétés : `ActionText = "Servir"`, `ObjectText = "Pizza"`, `HoldDuration = 0`, `MaxActivationDistance = 12`, `RequiresLineOfSight = false`, `Enabled = false` au départ. Roblox affiche seul l'invitation à l'écran (touche E, manette, bouton tactile sur téléphone).
- Le serveur écoute `prompt.Triggered:Connect(function(player) ... end)`. Le paramètre `player` vient de Roblox : c'est le joueur qui a appuyé.
- Validations dans le gestionnaire : `plotsByPlayer[player] == data` (la parcelle est bien celle de ce joueur) ; `data.readyPizzas >= 1` ; cooldown `SERVE_COOLDOWN = 0.15` s (`data.lastServe`) ; puis, tout de suite : `data.readyPizzas -= 1`, calcul du gain, `refreshPlayer(player)`.
- Depuis la rétention (section 3.8), servir ajoute aussi le pourboire : `tip = floor(valeur × taux d'avis × boost de pourboires)`, `earned = valeur + tip` ; `earned` est ajouté à l'argent et à `revenueByPlayer`, puis `RetentionService.onPizzaServed(player, earned)` fait progresser les quêtes quotidiennes.
- La connexion `Triggered` est rangée dans `PlotData.promptConnection` et déconnectée quand la parcelle est libérée (départ du joueur).

### 4.6 Config : constantes et formules finales

Chaque ligne indique l'étape qui l'introduit. Les fonctions sont pures (aucun effet de bord), donc utilisables côté client pour l'affichage.

| Élément | Étape | Valeur / formule |
| --- | --- | --- |
| `MAX_PLOTS`, `PLOT_SPACING`, `PLOT_SIZE`, `STARTING_MONEY` | 1 | 6, 40, 32, 0 (inchangés) |
| `MAX_MONEY` | 3 | 1 000 000 000 000 000 (déplacé depuis `PlayerStore` à l'étape 5) |
| `MAX_OVEN_LEVEL` | 3 | 50 |
| `BASE_PIZZA_VALUE`, `OVEN_WAIT_MIN_SECONDS`, `OVEN_WAIT_MAX_SECONDS` | 3 | 5, 10, 600 |
| `getPizzaValue(ovenLevel, rebirths)` | 3 puis 6 | étape 3 : `math.floor(BASE_PIZZA_VALUE * ovenLevel^1.5)` ; étape 6 : `math.floor(BASE_PIZZA_VALUE * ovenLevel^1.5 * (1 + PRESTIGE_BONUS * rebirths))` |
| `getOvenWaitSeconds(ovenLevel)` | 3 | `OVEN_WAIT_MIN_SECONDS + (OVEN_WAIT_MAX_SECONDS - OVEN_WAIT_MIN_SECONDS) * (math.clamp(ovenLevel, 1, MAX_OVEN_LEVEL) - 1) / (MAX_OVEN_LEVEL - 1)` |
| `getOvenPrice(ovenLevel)` | 3 | `math.floor((getPizzaValue(ovenLevel) / (PIZZA_INTERVAL_TENTHS / 10)) * getOvenWaitSeconds(ovenLevel))` |
| `PIZZA_INTERVAL_TENTHS`, `MAX_READY_PIZZAS` | 3 | 20 (2,0 s), 3 (remplacés à l'étape 5) |
| `PRODUCTION_TICK` | 3 | 0,1 s |
| `BASE_PIZZA_INTERVAL_TENTHS`, `COUNTER_STEP_TENTHS`, `MIN_PIZZA_INTERVAL_TENTHS` | 5 | 20, 2, 6 |
| `COUNTER_MAX_LEVEL`, `DISPLAY_MAX_LEVEL` | 5 | 8, 5 |
| `getPizzaIntervalTenths(counterLevel)` | 5 | `math.max(MIN_PIZZA_INTERVAL_TENTHS, BASE_PIZZA_INTERVAL_TENTHS - COUNTER_STEP_TENTHS * (counterLevel - 1))` (entier : 20, 18, 16… 6) |
| `getCounterPrice(counterLevel)`, `getDisplayPrice(displayLevel)` | 5 | `COUNTER_BASE_PRICE * counterLevel` (30 × niveau), `DISPLAY_BASE_PRICE * displayLevel` (50 × niveau) |
| `BASE_MAX_READY` | 5 | 2 |
| `getMaxReady(displayLevel)` | 5 | `BASE_MAX_READY + displayLevel` (niveau 1 → 3 ; niveau 5 → 7) |
| `PRESTIGE_MIN_OVEN_LEVEL`, `PRESTIGE_BONUS`, `MAX_REBIRTHS` | 6 | 10, 0,1 (+10 % par renaissance), 10 000 |
| `DAILY_RESET_SECONDS`, `DAILY_REWARDS`, `DAILY_REWARD_COUNT`, `DAILY_BOOST_MAX` | Rétention (fait) | 172 800 (48 h), 7 récompenses (voir section 3.2), 7, 10 |
| `formatMultiplier`, `formatSeconds`, `formatDailyReward`, `getDailyReward(day)`, `getBoostedIntervalTenths(baseTenths, multiplier)` | Rétention (fait) | affichage des récompenses et calcul du boost de cuisson |
| `DAILY_QUEST_COUNT`, `DAILY_QUEST_MAX_PROGRESS`, `DAILY_QUEST_TIERS`, `DAILY_QUEST_KINDS`, `getDailyQuests(day, userId)` | Rétention (fait) | 3, 1 000 000, paliers par type (section 3.2), liste des types, sélection déterministe |
| `SERVER_LEADERBOARD_REFRESH`, `SERVER_LEADERBOARD_SIZE` | Classement serveur (fait) | 10 s, 5 |
| `REVIEW_COOLDOWN_SECONDS`, `REVIEW_MIN_STARS`, `REVIEW_MAX_STARS`, `REVIEW_TIP_BONUS_PER_STAR`, `REVIEW_MAX_COUNT`, `REVIEW_GIVEN_MAX_ENTRIES`, `getReviewTipRate(sum, count)` | Visites (fait) | 1 800, 1, 5, 0,01, 1 000 000 000, 100, `clamp(sum / count, 0, 5) × 0,01` |
| `VISIT_CHECK_INTERVAL`, `VISIT_MAX_HEIGHT` | Visites (fait) | 0,5 s, 40 |
| `MISSIONS` | 7 | liste ordonnée de 5 missions de départ (voir étape 7 ; les quêtes quotidiennes sont dans `DAILY_QUEST_TIERS`) |
| `GLOBAL_TOP_COUNT`, `GLOBAL_BOARD_REFRESH` | 9 | 10, 60 s |
| `SCORE_PER_REBIRTH`, `getScore(rebirths, ovenLevel)`, `decodeScore(score)` | 9 | 1 000 001 ; `rebirths * SCORE_PER_REBIRTH + ovenLevel` ; renvoie `(rebirths, ovenLevel)` : `r = math.floor(score / SCORE_PER_REBIRTH)`, `oven = score - r * SCORE_PER_REBIRTH` |
| `DECORATIONS`, `getDecor(id)` | 10 | liste ordonnée `{ id, name, price }` (voir étape 10) ; `getDecor` renvoie l'entrée ou `nil` |
| `SOUND_COIN`, `SOUND_UPGRADE` | 4 | identifiants `rbxassetid://...` ou `""` |
| `SOUND_MISSION` | 7 | idem |
| `formatMoney(amount)` | 4 | entier → chaîne avec espaces tous les 3 chiffres (`1250` → `"1 250"`) |
| `formatInterval(tenths)` | 5 | dixièmes → texte français (`20` → `"2 s"`, `18` → `"1,8 s"`, `6` → `"0,6 s"`) |

Les anciennes constantes `BASE_INCOME`, `INCOME_INTERVAL`, `BASE_PRICE` et les fonctions `getIncome`, `getUpgradePrice` disparaissent à l'étape 3 (remplacées par les formules pizzas).

Révision économie (branche `feat/economie`) : le prix du four ne suit plus `floor(25 * 1,5^(niveau - 1))` et le gain ne suit plus `5 × niveau`. Les formules ci-dessus garantissent un temps d'attente de 10 s à 10 min par niveau (tableau en section 3.2). Le format de sauvegarde reste inchangé.

### 4.7 Argent : règles et helpers serveur

- L'argent est toujours un entier ≥ 0. On ne l'augmente que par `addMoney(player, amount)` : `amount` est un entier ≥ 0 ; `money.Value = math.min(money.Value + amount, Config.MAX_MONEY)`. Le plafond évite tout dépassement.
- On ne retire de l'argent qu'après vérification du solde (`if money.Value >= price then money.Value -= price end`), dans le même fil, sans attente entre la vérification et le retrait.
- La renaissance remet `money.Value = 0` directement.
- Les gains d'une session dont la fiche n'a pas été chargée (`saveEnabledByPlayer[player] ~= true`) restent en mémoire mais ne sont jamais sauvegardés : c'est voulu.

### 4.8 Robustesse des boucles, sauvegardes et arrêt serveur

- **Instantané avant toute attente** : avant de sauvegarder, `buildSnapshot(player)` copie l'état du joueur dans des tables neuves (jamais de référence vers les tables de jeu). Il renvoie `nil` seulement si `moneyByPlayer[player] == nil`. Il ne regarde pas `saveEnabledByPlayer` : le droit de sauvegarder se vérifie à part (`saveEnabledByPlayer[player] == true`). Prendre l'instantané **avant** de vider les cartes (`onPlayerRemoving`) et **avant** de mettre `saveEnabledByPlayer[player] = nil` (`BindToClose`). En version 3, il assemble `money`, `upgrades`, `revenue`, `rating`, `daily`, `quests` et `reviewsGiven` à partir des cartes serveur et des instantanés de `RetentionService` et `VisitService` (tables neuves).
- **Sauvegarde auto** : construire d'abord la liste des instantanés à sauvegarder (pour les joueurs dont `saveEnabledByPlayer[player] == true`), puis sauvegarder (on ne parcourt pas une table qui peut changer pendant une attente).
- **Droit de sauvegarde** : la source de vérité est `sessionByPlayer[player]` dans `PlayerStore` (posé par `load`, retiré par `save(..., true)` ou `release`). `saveEnabledByPlayer` dans `TycoonServer` n'est qu'un miroir : il indique si la fiche a été chargée (et donc si la session peut être sauvegardée et publiée au classement).
- **`BindToClose`** : chaque tâche parallèle (sauvegarde et, à l'étape 9, publication du classement) est enveloppée dans un `pcall`, et `remaining` est décrémenté dans tous les cas, pour ne jamais attendre indéfiniment.
- **Boucles** : toute boucle infinie de jeu est dans un `task.spawn` ; elle n'utilise que des tables serveur et n'attend jamais à l'intérieur d'une itération sur une table modifiable, sauf la sauvegarde auto traitée ci-dessus.
- **`refreshPlayer`** est appelé après chaque changement d'état, jamais dans une boucle par tic sans changement.

### 4.9 Définition de « terminé » pour une étape

1. Les fichiers listés dans l'étape sont modifiés (et seulement eux, plus `README.md`, `default.project.json` si nouveaux modules/messages, `HudGui.model.json` si HUD, `PizzeriaTycoon.rbxlx` reconstruit).
2. `stylua --check src/` passe, `luau-lsp analyze` (strict) ne signale rien, le JSON du projet et du HUD est valide.
3. Les tests d'acceptation Studio de l'étape passent, y compris avec 2 joueurs quand c'est demandé et en émulateur téléphone quand le HUD change.
4. Aucune règle de la section 2 n'est violée ; aucun test de l'étape précédente ne régresse.

### 4.10 Mise en page du HUD (`HudGui` et `Hud.client.luau`)

- **Ordre visuel final dans `MainCard`** (champ `LayoutOrder` croissant, renuméroté sans trou à chaque étape où un nœud est ajouté ou retiré) : 1 `MoneyCaption`, 2 `MoneyLabel`, 3 `Divider`, 4 `ReadyLabel`, 5 `MissionLabel` (étape 7), 6 `RebirthLabel` (étape 6), 7 `UpgradeOvenButton`, 8 `UpgradeCounterButton`, 9 `UpgradeDisplayButton` (étape 5), 10 `ActionRow` (étape 6 ; contient `RebirthButton` puis `ShopButton` à l'étape 10), 11 `MenuRow` (rétention : `DailyButton`, `QuestsButton`, `LeaderboardButton`), 12 `SaveWarningLabel` (rétention ; visible seulement si le chargement a échoué). État actuel (avant les étapes 6 et 7) : 1 `MoneyCaption`, 2 `MoneyLabel`, 3 `Divider`, 4 `ReadyLabel`, 5 `UpgradeOvenButton`, 6 `UpgradeCounterButton`, 7 `UpgradeDisplayButton`, 8 `MenuRow`, 9 `SaveWarningLabel`.
- **Mode compact** (largeur ou hauteur d'écran < 500 px) : `MainCard.Position` Y = 6 px (au lieu de 12) ; padding 8 ; espacement 4 ; `MoneyCaption` et `Divider` masqués ; `MoneyLabel` 26 px dans une ligne de 34 px ; `ReadyLabel` sur **une seule ligne de 18 px** (`TextSize = 11`, texte court : « 2/3 · 10 €/pizza · 1,8 s » ; avant l'étape 5 : « 2/3 · 5 €/pizza · 2 s ») ; `MissionLabel` sur **une seule ligne de 16 px** (`TextSize = 11`, `TextTruncate = AtEnd`) ; `RebirthLabel` masqué ; les boutons d'amélioration et `ActionRow` gardent 48 px de haut ; `MenuRow` garde 36 px de haut (trois boutons côte à côte).
- **Budget à respecter** : en mode compact, la carte complète doit tenir dans l'écran 640×360 en paysage, encoches comprises. Contrôle à l'étape 7 (le plus chargé, avec la rétention) : 6 (position) + 16 (padding) + 34 (argent) + 18 (prêtes) + 16 (mission) + 192 (3 boutons d'amélioration + `ActionRow`) + 36 (`MenuRow`) + 28 (7 espaces de 4) = 346 px. `SaveWarningLabel` (28 px) n'apparaît qu'en cas d'échec de chargement. Si un texte déborde, raccourcir le texte, jamais la hauteur des boutons. La carte boutique de l'étape 10 remplace la carte principale : elle doit tenir seule dans le même budget.
- **Cartes de rétention (fait)** : `DailyCard`, `QuestsCard` et `LeaderboardCard` remplacent `MainCard` (une seule carte visible à la fois) et reprennent sa largeur maximale, sa marge et son Y compact. `ReviewPanel` est en haut à droite sur grand écran et en bas à droite en compact. `NotificationToast` est centré en haut (`AnchorPoint = (0.5, 0)`, 320 × 56 px, `ZIndex = 20`) et affiche une alerte à la fois. `PopupLabel` reste géré par `Hud.client.luau`.
- **Noms** : les nœuds sont créés dans `HudGui.model.json` avec exactement les noms donnés dans les étapes ; les scripts client les retrouvent avec `WaitForChild`. Les seuls nœuds créés par le client sont les objets `Sound` ; `PopupLabel`, `NotificationToast` et les cartes de rétention sont déjà dans `HudGui.model.json`.

## 5. Les étapes

### Étape 3 — Les pizzas à servir

**But.** Remplacer le gain automatique toutes les 2 s par un vrai petit métier : le four cuit des pizzas, le joueur les sert et gagne l'argent.

**Ce que voit le joueur.**
- Le four prépare une pizza toutes les 2 s, sans dépasser 3 pizzas prêtes. Quand une pizza est prête, une invitation « Servir » apparaît sur le four ; en appuyant (E, manette ou bouton tactile), la pizza disparaît et l'argent augmente. Quand le four est plein, il s'arrête de cuire.
- Un présentoir à droite du four montre les pizzas prêtes (0 à 3). L'enseigne indique : `Four de <pseudo>` / `Niveau <n> · Pizza <valeur> €`.
- Le HUD (carte) : « Pizzas prêtes : 2/3 · 5 € la pizza » et « 1 pizza toutes les 2 s ».

**Règles serveur (exactes).**
- `PlotData` devient : `{ slot, center, model, signLabel, prompt, promptConnection, pizzas, readyPizzas, progressTenths, lastServe }` (`center` est ajouté ici pour l'étape 4). À la création : `readyPizzas = 0`, `progressTenths = 0`, `lastServe = 0`.
- Boucle de cuisson (remplace la boucle de gain) : toutes les `Config.PRODUCTION_TICK` (0,1 s), pour chaque joueur de `plotsByPlayer` :
  - si `data.readyPizzas >= Config.MAX_READY_PIZZAS` alors `data.progressTenths = 0` (four en pause quand il est plein) ;
  - sinon `data.progressTenths += 1` ; si `data.progressTenths >= Config.PIZZA_INTERVAL_TENTHS` alors `data.progressTenths = 0`, `data.readyPizzas += 1`, puis `refreshPlayer(player)`.
  - On compte en dixièmes de seconde entiers : pas d'erreur d'arrondi.
- Servir : voir section 4.5. Après retrait d'une pizza : `addMoney(player, Config.getPizzaValue(level))`, puis `refreshPlayer(player)`.
- `givePlot` : construit la parcelle, range la connexion `prompt.Triggered` dans `PlotData`, abonne `CharacterAdded`, puis appelle `refreshPlayer(player)`. En file d'attente : `refreshPlayer(player)` (au lieu de `SetAttribute("OvenLevel", 0)`).
- `refreshPlayer(player)` (nouveau, section 4.3) : si le joueur n'est pas chargé, ne rien faire ; sans parcelle → `OvenLevel = 0`, `ReadyPizzas = 0` ; avec parcelle → `OvenLevel = level`, `ReadyPizzas = data.readyPizzas`, `signLabel.Text = PlotBuilder.makeSignText(pseudo, level)`, `prompt.Enabled = data.readyPizzas > 0`, pizzas visibles = les `readyPizzas` premières (pour chaque pizza, rendre visibles ou invisibles **toutes** ses `BasePart`, part et pepperonis : `Transparency = 0` ou `1`).
- Achat d'amélioration : ajouter le plafond `if level >= Config.MAX_OVEN_LEVEL then return end` ; après l'achat, appeler `refreshPlayer(player)` (plus de mise à jour directe de l'enseigne ni d'attribut).
- `onPlayerRemoving` : déconnecter `data.promptConnection` avant de détruire la parcelle.
- Le serveur accepte une pizza servie seulement si le joueur est bien le propriétaire de la parcelle (section 4.5).

**Config.** Supprimer `BASE_INCOME`, `INCOME_INTERVAL`, `BASE_PRICE`, `getIncome`, `getUpgradePrice`. Ajouter `MAX_MONEY`, `MAX_OVEN_LEVEL = 50`, `BASE_PIZZA_VALUE = 5`, `OVEN_WAIT_MIN_SECONDS = 10`, `OVEN_WAIT_MAX_SECONDS = 600`, `PIZZA_INTERVAL_TENTHS = 20`, `MAX_READY_PIZZAS = 3`, `PRODUCTION_TICK = 0.1`, `getPizzaValue(ovenLevel)`, `getOvenWaitSeconds(ovenLevel)`, `getOvenPrice(ovenLevel)`.

**Sauvegarde.** Inchangée à cette étape (version 1 : argent + niveau ; voir la section 3.5 pour la version 3 actuelle). Les pizzas prêtes et la cuisson en cours ne sont pas sauvegardées ; au retour, le four repart à 0 pizza.

**PlotBuilder.**
- `createOven` ajoute : le présentoir (une planche à droite du four, zone x de 4 à 13 et z de −8 à −2, prévue pour recevoir jusqu'à 7 pizzas à l'étape 5) et 3 pizzas (`Model` chacune, nommées `Pizza1`, `Pizza2`, `Pizza3` : une part cylindrique orange aplatie + 3 petits pepperonis rouges), toutes ancrées, `CanCollide = false`, cachées au départ (`Transparency = 1` sur chaque `BasePart`).
- L'invitation `ServePrompt` (section 4.5) est créée dans `createOven`, enfant de `Base`.
- `buildPlot(ownerName, plotName, center, level)` renvoie maintenant `(Model, PlotVisuals)` avec `PlotVisuals = { signLabel: TextLabel, prompt: ProximityPrompt, pizzas: { Model } }`.
- `makeSignText(ownerName, level)` : `"Four de %s\nNiveau %d · Pizza %d €"` (valeur via `Config.getPizzaValue`).

**HUD.**
- Dans `HudGui.model.json` : renommer `IncomeLabel` en `ReadyLabel`, hauteur 32 px (deux lignes), `TextWrapped = true`, `TextSize = 12`. Supprimer le texte fixe d'exemple ou le mettre à jour.
- `Hud.client.luau` :
  - Lire aussi l'attribut `ReadyPizzas` (abonnement à `GetAttributeChangedSignal("ReadyPizzas")`).
  - `ReadyLabel` en état prêt : `"Pizzas prêtes : %d/%d · %d € la pizza\n1 pizza toutes les %d s"`.
  - États chargement / attente inchangés (« Préparation de ta parcelle… », « En attente d'une parcelle… ») : `ReadyLabel` affiche alors `""`.
  - `LevelLabel` : « Four à pizza — Niveau X » (inchangé) ; `UpgradeButton` : « Améliorer — N € » (inchangé).
  - Mode compact : appliquer les règles de la section 4.10 (`ReadyLabel` sur une seule ligne de 18 px : « 2/3 · 5 €/pizza · 2 s » ; carte à Y = 6 px).

**Cas limites et anti-triche.**
- Appuyer sur l'invitation alors que `readyPizzas == 0` → rien (le serveur vérifie).
- Un autre joueur appuie sur l'invitation d'un four qui n'est pas le sien → rien.
- Appuis répétés très vite → au plus une pizza par `SERVE_COOLDOWN` (0,15 s) et par pizza réellement prête.
- Quitter avec des pizzas prêtes → perdues (non sauvegardées), pas de duplication au retour.
- Joueur en attente → aucune invitation, aucun gain, `ReadyPizzas = 0`.

**Fichiers touchés.** `Config.luau`, `TycoonServer.server.luau`, `PlotBuilder/`, `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Nouveau joueur : aucune pizza à l'arrivée ; après ~2 s, une invitation apparaît et une pizza est visible ; servir → +5 €, pizza disparue, compteur 0/3.
2. Attendre plus de 6 s sans servir : 3 pizzas au maximum, l'invitation disparaît quand on a tout servi, le four ne dépasse pas 3.
3. Améliorer le four (25 €) : l'enseigne et le HUD passent à 10 € la pizza ; servir rapporte 10 €.
4. Quitter / revenir (lieu publié, accès API activé) : argent et niveau reviennent ; 0 pizza prête.
5. Deux joueurs : chacun ne sert que son propre four. Un 7e joueur attend sans invitation.
6. Émulateur téléphone : l'invitation « Servir » s'affiche et fonctionne ; la carte tient à l'écran.

### Étape 4 — Des progrès visibles et des sons

**But.** Donner du plaisir immédiat : le four change d'apparence avec son niveau, les montants deviennent lisibles et chaque gain ou achat se voit et s'entend.

**Ce que voit / entend le joueur.**
- Le four évolue selon 4 paliers : niveau 1–2 (aspect actuel), 3–5 (plus grand, liseré doré, premières braises), 6–9 (encore plus grand, braises et lueur plus fortes), 10 et plus (le plus grand, lueur et braises au maximum).
- À chaque hausse d'argent, un texte « +5 € » (vert) s'envole à côté du montant ; à chaque achat, « −25 € » (rouge). Un son de pièce accompagne les gains, un son d'amélioration les achats.
- Tous les montants sont formatés : « 1 250 € ».

**Règles serveur (exactes).**
- `PlotBuilder.updateOvenLook(plotModel, center, ovenLevel)` (nouvelle fonction) : calcule le palier (`oven >= 10` → 4 ; `>= 6` → 3 ; `>= 3` → 2 ; sinon 1) et applique un barème de tailles, couleurs, braises et lumière. Elle est idempotente (on peut l'appeler à volonté).
- `refreshPlayer(player)` appelle aussi `PlotBuilder.updateOvenLook(data.model, data.center, level)`.
- Aucune autre règle de jeu ne change. Aucune sauvegarde modifiée.

**PlotBuilder.**
- `createOven` crée dès le départ les pièces utilisées par tous les paliers : `Trim` (liseré doré, `Neon`, décalé sur la face avant de `Base`, caché au palier 1), `Embers` (`ParticleEmitter` enfant de `Opening`, petites braises orange, `Enabled = false`), `FireLight` (`PointLight` enfant de `Fire`).
- `updateOvenLook` recalcule la géométrie à partir du centre et du pied du four : `Base` et `Dome` grandissent (`Dome` centré à `hauteurBase + 0,6`, formule de l'existant), la cheminée se replace au-dessus du dôme, `Opening` et `Fire` restent sur la face avant (décalage Z = profondeur du corps / 2 + petite marge), `Fire` change de taille et de couleur, le liseré s'affiche, les braises s'activent, la lumière augmente. Barème indicatif à ajuster visuellement dans Studio :

| Palier | Niveaux | Base (l × h × p) | Dôme (l × h × p) | Feu (l × h × p) | Braises (taux/s) | Lumière (intensité / portée) |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 1–2 | 8 × 4,6 × 7 | 7,4 × 4,2 × 7,4 | 2,4 × 0,6 × 0,2 | 0 (éteint) | 0,8 / 8 |
| 2 | 3–5 | 8,8 × 4,8 × 7,6 | 8,2 × 4,6 × 8,2 | 2,8 × 0,7 × 0,24 | 6 | 1,2 / 10 |
| 3 | 6–9 | 9,6 × 5,0 × 8,2 | 9,0 × 5,0 × 9,0 | 3,2 × 0,8 × 0,28 | 12 | 1,6 / 12 |
| 4 | 10+ | 10,4 × 5,2 × 8,8 | 9,8 × 5,4 × 9,8 | 3,6 × 0,9 × 0,32 | 20 | 2,0 / 14 |

- Contraintes : le four reste dans la parcelle (largeur ≤ 11 studs, sommet ≤ 13 studs au-dessus du sol de la parcelle) et ne bloque ni le point d'apparition ni l'invitation `ServePrompt`.

**Config.** Ajouter `SOUND_COIN`, `SOUND_UPGRADE` (chaînes `rbxassetid://...` ou `""`) et `formatMoney(amount)` : entier → texte avec un espace tous les 3 chiffres (regex simple ou boucle).

**HUD.**
- `HudGui.model.json` : ajouter `PopupLabel` (`TextLabel` enfant de `HudGui`, `AnchorPoint = (0, 0.5)`, `ZIndex = 10`, `Visible = false`, `Font = BuilderSansBold`, `TextSize = 18`, `TextStrokeTransparency = 0.6`).
- `Hud.client.luau` :
  - `formatMoney` pour tous les montants affichés (argent, prix, textes).
  - Popup d'argent : mémoriser l'ancienne valeur de `money.Value` (après le premier affichage, sans popup ni son au chargement). Si la nouvelle valeur est plus grande → popup vert `+N €` ; plus petite → popup rouge `−N €`. Le popup est placé à droite de `MoneyLabel` (coordonnées écran via `MoneyLabel.AbsolutePosition`), monte de 22 px et s'efface en 0,6 s (`TweenService`) ; un seul popup à la fois (arrêter l'ancien tween avant).
  - Sons : deux objets `Sound` créés par le client (dans `HudGui` ou via `SoundService:PlayLocalSound`), volume 0,4, `SoundId` lus dans `Config` ; ne rien jouer si l'identifiant est `""`. Son de pièce sur hausse d'argent ; son d'amélioration quand `OvenLevel` augmente (ignorer le premier affichage).
  - Sons choisis à l'implémentation : prendre deux sons libres d'utilisation dans le Creator Store et vérifier qu'ils se chargent dans Studio (les permissions audio de Roblox bloquent certains sons). Sinon laisser `""`.

**Cas limites et anti-triche.**
- Popup et sons sont 100 % côté client, sans effet sur le jeu.
- Un achat suivi d'un gain rapide : le popup rouge puis le vert se remplacent proprement (un seul popup).
- Le multiplicateur d'une renaissance (étape 6) et les récompenses de mission (étape 7) profitent automatiquement du popup et du son, sans code spécial.

**Fichiers touchés.** `Config.luau`, `PlotBuilder/`, `TycoonServer.server.luau` (un appel en plus dans `refreshPlayer`), `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Four niveau 1 : aspect actuel. Pour voir les paliers rapidement, baisser temporairement `OVEN_WAIT_MIN_SECONDS` dans `Config` (ne pas enregistrer) : vérifier les paliers à 3, 6 et 10, sans dépasser la parcelle ni gêner le joueur.
2. Servir une pizza : « +5 € » vert qui s'envole, son de pièce. Acheter : « −25 € » rouge, son d'amélioration, l'enseigne et le HUD se mettent à jour.
3. Gagner assez pour dépasser 1 000 € (temporairement avec une grande valeur de base) : « 1 250 € » avec espace.
4. Téléphone : popup lisible, carte toujours dans l'écran.
5. Quitter / revenir : le four revient au bon palier visuel.

### Étape 5 — Trois améliorations au choix

**But.** Remplacer l'unique bouton par trois axes d'amélioration : le four (valeur d'une pizza), le comptoir (vitesse de cuisson), le présentoir (nombre de pizzas prêtes au maximum).

**Ce que voit le joueur.**
- Trois boutons de 48 px : « Four niv. 1 → 2 · 25 € », « Comptoir niv. 1 → 2 · 30 € », « Présentoir niv. 1 → 2 · 50 € ». Un axe au niveau max affiche « … · niveau max » et reste inactif. Un bouton n'est actif que si le joueur a une parcelle, n'est pas au maximum et a assez d'argent.
- `ReadyLabel` (2 lignes) : « Pizzas prêtes : 2/3 · 5 € la pizza » / « 1 pizza toutes les 2 s ».
- L'enseigne : `Four de <pseudo>` / `Four niv. 2 · Pizza 10 €` / `Comptoir niv. 1 · 1 pizza / 2 s`.
- Le présentoir montre jusqu'à 7 pizzas (capacité maximale) ; seules les pizzas prêtes sont visibles.

**Règles serveur (exactes).**
- `upgradesByPlayer: { [Player]: { oven: number, counter: number, display: number } }` remplace `levelByPlayer`. Toujours 1 par défaut.
- `RequestUpgrade` reçoit désormais **un argument** : `"oven"`, `"counter"` ou `"display"` (section 4.4). Vérifications dans l'ordre : parcelle possédée ; `type(id) == "string"` ; identifiant connu ; cooldown 0,2 s ; niveau < niveau max (`Config.MAX_OVEN_LEVEL`, `Config.COUNTER_MAX_LEVEL`, `Config.DISPLAY_MAX_LEVEL`) ; argent ≥ prix. Puis : débit, `upgrades[id] += 1`, `refreshPlayer(player)`.
- Table locale des niveaux max et fonction locale `getUpgradePrice(id, level)` (teste `id` avec `if / elseif`, renvoie `math.huge` sinon : ainsi un identifiant inconnu ne peut jamais passer).
- Cuisson (boucle de l'étape 3 adaptée) : pour chaque joueur de `plotsByPlayer` : `capacity = Config.getMaxReady(upgrades.display)`, `intervalTenths = Config.getPizzaIntervalTenths(upgrades.counter)`. Si `readyPizzas >= capacity` → `progressTenths = 0` ; sinon `progressTenths += 1` ; si `progressTenths >= intervalTenths` → `progressTenths = 0`, `readyPizzas += 1`, `refreshPlayer(player)`.
- Servir : `addMoney(player, Config.getPizzaValue(upgrades.oven))`.
- `givePlot` lit les niveaux dans `upgradesByPlayer[player]` ; `refreshPlayer` pose `OvenLevel`, `CounterLevel`, `DisplayLevel`, `ReadyPizzas` (section 4.3).
- `onPlayerRemoving` / `BindToClose` / sauvegarde auto : utiliser `buildSnapshot(player)` (section 4.8) et la nouvelle signature de sauvegarde ci-dessous.

**Config.**
- Retirer `PIZZA_INTERVAL_TENTHS` et `MAX_READY_PIZZAS`.
- Ajouter : `BASE_PIZZA_INTERVAL_TENTHS = 20`, `COUNTER_STEP_TENTHS = 2`, `MIN_PIZZA_INTERVAL_TENTHS = 6`, `COUNTER_MAX_LEVEL = 8`, `COUNTER_BASE_PRICE = 30`, `BASE_MAX_READY = 2`, `DISPLAY_MAX_LEVEL = 5`, `DISPLAY_BASE_PRICE = 50`.
- Fonctions : `getPizzaIntervalTenths(counterLevel)`, `formatInterval(tenths)` (`"2 s"`, `"1,8 s"`, `"0,6 s"`), `getMaxReady(displayLevel)`, `getCounterPrice(counterLevel)`, `getDisplayPrice(displayLevel)` ; `getPizzaValue(ovenLevel)` et `getOvenPrice(ovenLevel)` inchangées.
- `PlayerStore` lit désormais `MAX_MONEY`, `MAX_OVEN_LEVEL`, `COUNTER_MAX_LEVEL` et `DISPLAY_MAX_LEVEL` dans `Config` (rien à déplacer : `MAX_MONEY` et `MAX_OVEN_LEVEL` y sont depuis l'étape 3).

**Sauvegarde (version 2).**
- `PlayerData = { version, money, upgrades = { oven, counter, display } }`.
- `PlayerStore.sanitize(raw)` : lire `raw.upgrades.oven` s'il existe, sinon `raw.level` (fiche version 1) ; `counter` et `display` depuis `raw.upgrades` sinon 1 ; borner selon la section 4.2 ; écrire `version = 2`.
- `PlayerStore.save(player, data: PlayerData, releaseLock: boolean): boolean` remplace l'ancienne signature. Dans le callback : `newData = sanitize(data)` (copie neuve), vérification du verrou inchangée, `sameData` compare `money` et les trois niveaux.
- `PlayerStore` lit `MAX_MONEY`, `MAX_OVEN_LEVEL`, `COUNTER_MAX_LEVEL`, `DISPLAY_MAX_LEVEL` dans `Config` ; ses constantes locales `MAX_MONEY` et `MAX_LEVEL` disparaissent.
- `TycoonServer.buildSnapshot(player)` : renvoie `nil` si `moneyByPlayer[player] == nil` ; sinon renvoie des tables neuves `{ money = money.Value, upgrades = { oven = …, counter = …, display = … }, version = 2 }` (section 4.8 pour l'ordre exact des opérations). La sauvegarde au départ, l'auto-sauvegarde (liste d'instantanés d'abord) et `BindToClose` (tâches sous `pcall`, `remaining` toujours décrémenté) l'utilisent.

**PlotBuilder.**
- `buildPlot(ownerName, plotName, center, upgrades)` et `makeSignText(ownerName, upgrades)` prennent la table des trois niveaux.
- Texte de l'enseigne : `"Four de %s\nFour niv. %d · Pizza %d €\nComptoir niv. %d · 1 pizza / %s"` (valeur et intervalle via `Config`).
- Le présentoir crée `Config.getMaxReady(Config.DISPLAY_MAX_LEVEL)` = 7 pizzas (`Pizza1` … `Pizza7`).

**HUD.**
- `HudGui.model.json` : retirer `LevelLabel` et `UpgradeButton` ; garder `MoneyCaption`, `MoneyLabel`, `Divider`, `ReadyLabel` ; ajouter `UpgradeOvenButton`, `UpgradeCounterButton`, `UpgradeDisplayButton` (même style que l'ancien bouton, 48 px de haut, `TextWrapped = true`, `TextSize = 15`). Renuméroter `LayoutOrder` sans trou selon la section 4.10 : `MoneyCaption` 1, `MoneyLabel` 2, `Divider` 3, `ReadyLabel` 4, `UpgradeOvenButton` 5, `UpgradeCounterButton` 6, `UpgradeDisplayButton` 7.
- `Hud.client.luau` :
  - Lire `OvenLevel`, `CounterLevel`, `DisplayLevel`, `ReadyPizzas`.
  - Textes des boutons : `"Four niv. %d → %d · %s €"`, `"Comptoir niv. %d → %d · %s €"`, `"Présentoir niv. %d → %d · %s €"` ; au niveau max : `"Four niv. %d · niveau max"` (idem Comptoir, Présentoir). Actif seulement si prêt, pas au max, argent ≥ prix (sinon couleurs inactives de l'existant).
  - `ReadyLabel` : `"Pizzas prêtes : %d/%d · %s € la pizza\n1 pizza toutes les %s"` (capacité et intervalle via `Config`).
  - `ReadyLabel` vide en chargement / attente ; boutons désactivés (textes inchangés ou « Chargement… » / « Indisponible »).
  - Chaque bouton envoie `RequestUpgrade:FireServer("oven" | "counter" | "display")`.
  - Mode compact : appliquer la section 4.10 (`ReadyLabel` sur une seule ligne de 18 px : « 2/3 · 10 €/pizza · 1,8 s » ; boutons toujours 48 px).

**Cas limites et anti-triche.**
- Argument non chaîne, chaîne inconnue, argument en trop → ignoré.
- Amélioration au niveau max → refusée (serveur), aucun débit.
- Double clic → cooldown 0,2 s + revérification du solde.
- Fiche version 1 existante → upgrade `oven` conservé, `counter = 1`, `display = 1`, réécrite en version 2 au chargement.
- Joueur sans parcelle (en attente) → aucun achat possible.
- Un présentoir plus petit après un rechargement (fiche ancienne) → `readyPizzas` est de toute façon remis à 0 à la création de la parcelle.

**Fichiers touchés.** `Config.luau`, `PlayerStore.luau`, `TycoonServer.server.luau`, `PlotBuilder/`, `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Nouveau joueur : trois boutons ; acheter le four (25 €) → valeur 10 €/pizza ; acheter le comptoir (30 €) → « 1 pizza toutes les 1,8 s » et cuisson plus rapide ; acheter le présentoir (50 €) → capacité 4 et 4 pizzas visibles au maximum.
2. Comptoir niveau 8 : bouton « niveau max », plus aucun débit. Idem présentoir niveau 5.
3. Ancienne fiche (créée avec l'étape 2/3 dans le même lieu) : le joueur retrouve son niveau de four, comptoir et présentoir à 1.
4. Le four change bien de palier visuel quand on l'améliore (étape 4 toujours active) ; enseigne à 3 lignes.
5. Téléphone : les trois boutons de 48 px restent accessibles et la carte tient à l'écran.
6. Deux joueurs : les achats de l'un n'affectent pas l'autre.

### Étape 6 — La renaissance (prestige)

**But.** Donner un objectif long terme : quand le four atteint le niveau 10, le joueur peut repartir à zéro et gagner +10 % de valeur de pizza à vie, cumulable.

**Ce que voit le joueur.**
- Un bouton « Renaître » (48 px) : inactif avec « Renaître — four niv. 10 requis » avant le niveau 10 ; actif avec « Renaître : +10 % à vie » ensuite ; un premier appui le transforme en « Confirmer la renaissance ? » pendant 3 s ; un second appui confirme. Passé 3 s sans confirmation, le texte revient.
- Ligne `RebirthLabel` (visible seulement si `rebirths > 0`, et masquée en mode compact) : « Renaissances : 2 · bonus +20 % ».
- Après confirmation : argent 0 €, trois niveaux à 1, pizzas prêtes 0, four au palier 1, valeur des pizzas multipliée par 1,10 par renaissance (arrondie à l'entier inférieur).

**Règles serveur (exactes).**
- `rebirthsByPlayer: { [Player]: number }` (défaut 0).
- `RequestRebirth.OnServerEvent` (aucun argument utilisé) : parcelle possédée ; cooldown `REBIRTH_COOLDOWN = 1` s (`lastRebirthRequest`) ; `upgrades.oven >= Config.PRESTIGE_MIN_OVEN_LEVEL` ; `rebirths < Config.MAX_REBIRTHS`. Puis, sans attente : `money.Value = 0` ; `upgrades = { oven = 1, counter = 1, display = 1 }` ; `rebirths += 1` ; `data.readyPizzas = 0` ; `data.progressTenths = 0` ; `refreshPlayer(player)`.
- Valeur d'une pizza : `Config.getPizzaValue(upgrades.oven, rebirths)` (étape 6 : multiplicateur `1 + Config.PRESTIGE_BONUS * rebirths`, `math.floor`). Utilisée pour servir, pour l'enseigne et pour l'affichage.
- `refreshPlayer` pose aussi l'attribut `Rebirths`.
- La renaissance ne touche ni aux quêtes quotidiennes (`quests`), ni aux missions de départ (`missions`, étape 7), ni à la note et aux avis (`rating`, `reviewsGiven`), ni au chiffre d'affaires (`revenue`), ni aux décorations (étape 10) ; la sauvegarde n'est pas déclenchée immédiatement (elle suit le rythme normal : 90 s, départ, arrêt).

**Config.** Ajouter `PRESTIGE_MIN_OVEN_LEVEL = 10`, `PRESTIGE_BONUS = 0.1`, `MAX_REBIRTHS = 10_000`. `getPizzaValue(ovenLevel, rebirths)` accepte le deuxième paramètre (0 si absent).

**Sauvegarde (version 4).**
- `PlayerData` ajoute `rebirths` aux champs de la version 3 ; `sanitize` : entier 0 .. `Config.MAX_REBIRTHS` (défaut 0) ; `version = 4` ; `sameData` compare aussi `rebirths`. Une fiche version 3 (rétention) est migrée avec `rebirths = 0` ; les champs `revenue`, `rating`, `daily`, `quests` et `reviewsGiven` sont conservés.
- `buildSnapshot` inclut `rebirths` (instantané version 4 complet, avec les champs de la version 3).

**Messages et projet.** Ajouter le `RemoteEvent` `RequestRebirth` dans `ReplicatedStorage.Shared.Remotes` (`default.project.json`).

**PlotBuilder.** `buildPlot(ownerName, plotName, center, upgrades, rebirths)` et `makeSignText(ownerName, upgrades, rebirths)` : la valeur affichée tient compte des renaissances.

**HUD.**
- `HudGui.model.json` : ajouter `RebirthLabel` (une ligne, 18 px, `TextSize = 13`, cachée par défaut) et `ActionRow` (Frame largeur 100 %, hauteur 48 px) contenant `RebirthButton` (`Size = UDim2.new(1, 0, 0, 48)`, même style que les autres boutons). Renuméroter `LayoutOrder` sans trou selon la section 4.10 : `MoneyCaption` 1, `MoneyLabel` 2, `Divider` 3, `ReadyLabel` 4, `RebirthLabel` 5, `UpgradeOvenButton` 6, `UpgradeCounterButton` 7, `UpgradeDisplayButton` 8, `ActionRow` 9, `MenuRow` 10 (rétention, inchangé), `SaveWarningLabel` 11.
- `Hud.client.luau` :
  - Lire l'attribut `Rebirths` ; afficher `RebirthLabel` si `Rebirths > 0` (et hors mode compact) : `"Renaissances : %d · bonus +%d %%"` (bonus = `math.floor(Config.PRESTIGE_BONUS * 100 * Rebirths + 0.5)`).
  - `RebirthButton` : états « requis », « prêt », « confirmation » ; en chargement ou en attente (`OvenLevel` nil ou 0) : désactivé, même style inactif que les autres boutons, texte « Renaître » ; en mode compact, `RebirthLabel.Visible = false`.
  - La confirmation est seulement du confort : le serveur revérifie tout. À l'envoi, réinitialiser l'état de confirmation.

**Cas limites et anti-triche.**
- Deux appuis rapides (ou deux messages) : le premier réussit, le second est refusé (four revenu à 1, donc < 10, et cooldown 1 s).
- Renaissance sans parcelle (en attente) → refusée.
- `rebirths = MAX_REBIRTHS` → refusée.
- Texte de confirmation non confirmé → rien n'est envoyé.
- Pizzas prêtes et cuisson en cours → remises à zéro.
- Multiplicateur : `math.floor` garde un entier ; le plafond `MAX_MONEY` protège les très grandes valeurs.

**Fichiers touchés.** `Config.luau`, `PlayerStore.luau`, `TycoonServer.server.luau`, `PlotBuilder/`, `default.project.json`, `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Pour tester vite, baisser temporairement `PRESTIGE_MIN_OVEN_LEVEL` à 2 (ne pas enregistrer) : bouton inactif avant, actif au niveau requis, confirmation en deux appuis, retour à l'état initial après 3 s sans second appui.
2. Confirmer : argent 0 €, niveaux 1/1/1, 0 pizza, valeur 5 € → passer le four niveau 2 : pizza à 11 € (10 × 1,1 arrondi).
3. Deux renaissances : +20 % (niveau 1 : 6 € ; `floor(5 × 1,2)`).
4. Quitter / revenir : `rebirths` conservé, HUD « Renaissances : 2 · bonus +20 % ».
5. Ancienne fiche version 2 ou version 3 : chargée et migrée en version 4 avec `rebirths = 0` ; pour une fiche version 3, la rétention, les avis et le chiffre d'affaires sont conservés.
6. Téléphone : la carte avec 4 boutons tient à l'écran, `RebirthLabel` masquée en compact.

### Étape 7 — Les missions de départ

**But.** Guider un nouveau joueur avec cinq missions simples, faites dans l'ordre, qui rapportent de l'argent une seule fois chacune.

**Ce que voit le joueur.**
- Une ligne `MissionLabel` (2 lignes au maximum) : « Mission 2/5 : Améliore ton four au niveau 2 (1/2) · +25 € ». Quand tout est fini : « Missions terminées ! ».
- Quand une mission se termine, l'argent de la récompense arrive (popup vert et son de pièce de l'étape 4) et la ligne passe à la mission suivante. Un son de mission est joué quand le texte change.

**Config.** Ajouter `MISSIONS`, liste ordonnée (système distinct des quêtes quotidiennes de `RetentionService`, qui gardent le champ `quests` et `Config.DAILY_QUEST_TIERS`) :

| # | `id` | `text` | `kind` | `target` | `reward` |
| --- | --- | --- | --- | --- | --- |
| 1 | `first_serve` | « Sers ta première pizza » | `serve` | 1 | 10 |
| 2 | `oven_2` | « Améliore ton four au niveau 2 » | `oven` | 2 | 25 |
| 3 | `serve_10` | « Sers 10 pizzas » | `serve` | 10 | 50 |
| 4 | `counter_2` | « Améliore le comptoir au niveau 2 » | `counter` | 2 | 75 |
| 5 | `money_500` | « Atteins 500 € » | `money` | 500 | 150 |

**Règles serveur (exactes).**
- État par joueur : `missionsByPlayer[player] = { index = 1, progress = 0 }` (`index` = mission en cours, `1 .. #Config.MISSIONS` ; `#Config.MISSIONS + 1` = toutes terminées ; `progress` = nombre de pizzas servies pour la mission `serve` en cours).
- `isMissionDone(mission, player)` : `serve` → `progress >= target` ; `oven` → `upgrades.oven >= target` ; `counter` → `upgrades.counter >= target` ; `money` → `money.Value >= target`.
- `refreshMissions(player)` (sans attente) :
  ```lua
  local missions = missionsByPlayer[player]
  if not missions then return end
  local safety = 0
  while missions.index <= #Config.MISSIONS and safety < #Config.MISSIONS do
      safety += 1
      local mission = Config.MISSIONS[missions.index]
      if not isMissionDone(mission, player) then break end
      addMoney(player, mission.reward)   -- plafonné par addMoney
      missions.index += 1
      missions.progress = 0
  end
  ```
  La boucle s'arrête toute seule au bout de `#Config.MISSIONS` tours, même si une récompense satisfait la mission suivante (mission `money`).
- Endroits où `refreshMissions(player)` est appelé (toujours avant `refreshPlayer(player)`) :
  - `givePlot` (joueur qui reçoit une parcelle, y compris depuis la file d'attente) ;
  - après avoir servi une pizza : d'abord `if mission en cours de kind == "serve" then progress += 1 end`, puis `refreshMissions` ;
  - après un achat d'amélioration ;
  - après une renaissance (avant et après la remise à zéro, sans effet de bord) ;
  - au chargement, une fois la parcelle donnée (ainsi, si la sauvegarde avait du retard, les missions déjà satisfaites se terminent une seule fois).
- Les pizzas servies ne comptent pour une mission `serve` que si c'est la mission **en cours** (le compteur repart de 0 quand une nouvelle mission `serve` commence). Les appels dans `givePlot`, le service d'une pizza et l'achat d'amélioration s'ajoutent aux hooks `RetentionService.onPizzaServed` et `RetentionService.onUpgradeBought` déjà en place ; les missions de départ ne modifient ni `quests`, ni `RetentionState`, ni `ClaimQuest`.
- La renaissance ne réinitialise ni `index` ni `progress`.
- `makeMissionText(player)` (utilisé par `refreshPlayer`) :
  - `index > #Config.MISSIONS` → `"Missions terminées !"` ;
  - sinon `"Mission %d/%d : %s (%d/%d) · +%s €"` avec : `serve` → `progress` / `target` ; `oven` → `min(oven, target)` / `target` ; `counter` → `min(counter, target)` / `target` ; `money` → `min(money.Value, target)` / `target` ; récompense formatée avec `Config.formatMoney`.
- `refreshPlayer` pose l'attribut `MissionText` (section 4.3) : `""` sans parcelle.

**Sauvegarde (version 5).**
- `PlayerData` ajoute `missions = { index, progress }` ; `sanitize` : `index` entier borné 1 .. `#Config.MISSIONS + 1` (défaut 1), `progress` entier borné 0 .. 1 000 000 (défaut 0) ; `version = 5` ; `sameData` compare aussi `index` et `progress`. Une fiche version 4 est migrée avec `{ index = 1, progress = 0 }` ; les champs des versions précédentes (dont `quests` pour les quêtes quotidiennes) sont conservés.
- `buildSnapshot` inclut `missions` (table neuve), avec les champs de la version 4.
- Session sans sauvegarde (chargement échoué) : les missions fonctionnent mais ne sont pas enregistrées, comme l'argent.

**HUD.**
- `HudGui.model.json` : ajouter `MissionLabel` (`TextLabel`, hauteur 32 px, deux lignes, `TextWrapped = true`, `TextSize = 12`, couleur claire) et renuméroter `LayoutOrder` sans trou selon la section 4.10 : `MoneyCaption` 1, `MoneyLabel` 2, `Divider` 3, `ReadyLabel` 4, `MissionLabel` 5, `RebirthLabel` 6, `UpgradeOvenButton` 7, `UpgradeCounterButton` 8, `UpgradeDisplayButton` 9, `ActionRow` 10, `MenuRow` 11 (rétention, inchangé), `SaveWarningLabel` 12.
- `Hud.client.luau` : lire l'attribut `MissionText` (abonnement `GetAttributeChangedSignal("MissionText")`) ; `MissionLabel.Text = texte` ; si le texte est `""`, `MissionLabel.Visible = false` (et inversement). Jouer `Config.SOUND_MISSION` quand le texte change entre deux textes non vides différents, sauf au premier affichage après l'arrivée.
- `Config.SOUND_MISSION` : identifiant `rbxassetid://...` ou `""` (même règle que l'étape 4).
- Mode compact : `MissionLabel` sur une seule ligne de 16 px (`TextSize = 11`, `TextTruncate = AtEnd`), selon la section 4.10.

**Cas limites et anti-triche.**
- Rejoindre plusieurs fois ne redonne jamais une récompense : `index` et `progress` sont sauvegardés.
- Un tricheur ne peut pas déclencher une mission : il n'existe aucun message client pour les missions ; tout est évalué côté serveur.
- Mission `money` : l'argent peut redescendre après un achat, la condition est simplement vérifiée à chaque événement ; aucune récompense n'est retirée.
- Récompense qui dépasse `MAX_MONEY` : plafonnée par `addMoney`.
- Joueur en attente de parcelle : `MissionText = ""`, aucune progression.

**Fichiers touchés.** `Config.luau`, `PlayerStore.luau`, `TycoonServer.server.luau`, `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Nouveau joueur : « Mission 1/5 : Sers ta première pizza (0/1) · +10 € ». Servir → +5 € (pizza) puis +10 € (récompense) et passage à la mission 2.
2. Améliorer le four (25 €) → mission 2 terminée (+25 €) → mission 3.
3. Servir 10 pizzas → +50 € → mission 4 ; améliorer le comptoir → +75 € → mission 5 ; atteindre 500 € → +150 € → « Missions terminées ! ».
4. Quitter / revenir à la mission 3 avec 4/10 : la mission reprend à 4/10, aucune récompense rejouée.
5. Après renaissance : si une mission « Améliore le comptoir au niveau 2 » était en cours, le comptoir revenu à 1 laisse la mission en cours ; elle se termine une seule fois en ré-améliorant.
6. Téléphone : la carte avec `MissionLabel` tient à l'écran ; textes lisibles.

### Étape 8 — Le classement du serveur (déjà réalisé avec la version 3)

**Statut.** Cette étape est **terminée** : elle a été livrée avec les systèmes de rétention, avant les étapes 6 et 7. La fiche joueur est passée directement en version 3 (champs `revenue` et `rating`). Il n'y a aucun nouveau fichier ni nouveau message à créer pour cette étape. L'ancienne idée d'un panneau local « Top 5 du serveur » par argent (`Boards.createLocalBoard` / `Boards.updateLocal`) est abandonnée : elle est remplacée par le classement ci-dessous. Le module `Boards.luau` reste prévu à l'étape 9 pour le panneau mondial (`createGlobalBoard` / `updateGlobal`).

**Ce qui existe (section 3.8).**
- Deux panneaux `SurfaceGui` dans `workspace.World`, créés par `ServerLeaderboard.luau` : `ServerRevenueBoard` à `(-24, 5, 26)` (top 5 par chiffre d'affaires total) et `ServerRatingBoard` à `(24, 5, 26)` (top 5 par note moyenne, parcelles ayant au moins un avis ; à égalité, nombre d'avis, nom puis `UserId`).
- Rafraîchissement après 1 s puis toutes les `Config.SERVER_LEADERBOARD_REFRESH` (10 s) ; le HUD reçoit le même contenu par `LeaderboardUpdate` (`FireAllClients`) et l'affiche dans `LeaderboardCard`.
- Le chiffre d'affaires (`revenueByPlayer`, sauvegardé dans `revenue`) compte toutes les ventes et tous les pourboires depuis toujours ; il n'est pas remis à zéro par une renaissance. La note vient de `rating = { sum, count }`, alimenté par `VisitService`.
- Aucun message client → serveur : le classement est construit par le serveur à partir de son propre état.

**Tests d'acceptation (Studio).** Ceux de la section 3.8 et du `README.md` : deux joueurs, mise à jour en 10 s maximum, joueur qui part, égalité de chiffre d'affaires ou de note, panneaux lisibles depuis le point d'apparition.

### Étape 9 — Le classement mondial

**But.** Un second panneau, à droite du chemin, qui montre les 10 meilleurs joueurs de tous les serveurs (score = renaissances, puis niveau du four). Demande un lieu publié et l'accès API (comme la sauvegarde).

**Ce que voit le joueur.**
- Panneau « Top 10 mondial » : « 1. Max — four niv. 14 · 3 renaiss. », « 2. Léa — four niv. 12 » (la mention des renaissances n'apparaît que si > 0). Rafraîchi toutes les 60 s. Si la lecture échoue, le panneau garde son dernier contenu. Au premier démarrage : « Aucun score pour l'instant ».

**Config.** Ajouter `GLOBAL_TOP_COUNT = 10`, `GLOBAL_BOARD_REFRESH = 60`, `SCORE_PER_REBIRTH = 1_000_001`, `getScore(rebirths, ovenLevel) = rebirths * SCORE_PER_REBIRTH + ovenLevel`, `decodeScore(score) -> (number, number)` (section 4.6).

**Nouveau module `Leaderboard.luau` (serveur).**
- DataStore trié : `DataStoreService:GetOrderedDataStore("PizzeriaTycoon_Classement")` (nom distinct du stockage des fiches).
- `Leaderboard.publish(player: Player, rebirths: number, ovenLevel: number): boolean` : `score = Config.getScore(rebirths, ovenLevel)` ; clé `tostring(player.UserId)` ; jusqu'à 2 essais de `SetAsync(clé, score)` sous `pcall` (attente 1 s avant le 2e essai) ; en cas d'échec, `warn` et renvoie `false` ; ne lève jamais d'erreur. Écrire même si le score est inchangé (sans danger).
- `Leaderboard.fetchTop(count: number): { { userId: number, score: number } }?` : `pcall` autour de `GetSortedAsync(false, count)` puis `pages:GetCurrentPage()` ; renvoie `nil` si erreur ; sinon liste nettoyée : `userId = tonumber(entry.key)` doit être un entier > 0, `score` un entier ≥ 0 (sinon entrée ignorée), au plus `count` entrées.
- Pourquoi le score ne baisse jamais en jeu normal : une renaissance ajoute 1 aux renaissances, donc au moins `1 000 001` au score, et les niveaux d'amélioration ne font que monter. Le classement est donc un « meilleur score » fiable.

**Boards.** Ajouter `Boards.createGlobalBoard(): TextLabel` : partie `GlobalBoard` dans `workspace.World`, `Anchored = true`, `CanCollide = false`, taille 20 × 12 × 0,6, position (−52, 6, 26) (bas à y = 0), face `Back` tournée vers le point d'apparition (z = 34). Ne pas utiliser (+26, 6, 26) : `ServerRatingBoard` occupe déjà `(24, 5, 26)` et `ServerRevenueBoard` occupe `(-24, 5, 26)` (section 3.8) ; (−52, 6, 26) laisse un espace libre sur le sol à gauche des deux panneaux existants. `Boards.updateGlobal(label, lines)` écrit le titre « Top 10 mondial » et les lignes (ou « Aucun score pour l'instant »). Dès sa création, le panneau affiche le titre et « Aucun score pour l'instant » (avant le premier rafraîchissement).

**Serveur (`TycoonServer`).**
- Au démarrage : `local globalBoard = Boards.createGlobalBoard()`.
- Publication : à chaque passage de sauvegarde d'un joueur dont la fiche est chargée (`canSave`), que `PlayerStore.save` réussisse ou non, appeler `Leaderboard.publish(player, instantané.rebirths, instantané.upgrades.oven)` :
  - départ : après `PlayerStore.save(player, snap, true)` ;
  - sauvegarde auto : pour chaque instantané de la liste, `save` puis `publish` ;
  - `BindToClose` : dans la même tâche parallèle que la sauvegarde, sous `pcall`, `remaining` décrémenté dans tous les cas.
- Lecture et affichage : boucle `task.spawn` : attendre 3 s, puis toutes les `Config.GLOBAL_BOARD_REFRESH` secondes :
  - `entries = Leaderboard.fetchTop(Config.GLOBAL_TOP_COUNT)` ; si `nil`, ne rien changer ;
  - résoudre les noms : cache `nameCache[userId]` ; sinon `pcall(Players.GetNameFromUserIdAsync, Players, userId)` ; succès → mettre en cache ; échec → nom de secours `"Joueur #" .. userId` (sans le mettre en cache) ;
  - pour chaque entrée : `(r, oven) = Config.decodeScore(score)` ; ligne `"%d. %s — four niv. %s"` + (`r > 0` et `" · %d renaiss."`) ;
  - appeler `Boards.updateGlobal(globalBoard, lines)`.
- La lecture est sous `pcall` dans `Leaderboard.fetchTop` : aucune erreur réseau ne casse la boucle. Une seule lecture par minute respecte les limites de Roblox.

**Cas limites et anti-triche.**
- Le classement est écrit par le serveur avec des valeurs d'état serveur ; aucune entrée client.
- Clés ou valeurs invalides dans le stockage trié → ignorées à la lecture.
- Nom d'un joueur introuvable → « Joueur #12345 ».
- Échec d'écriture → simple avertissement, le jeu continue.
- Joueurs avec `rebirths = 0` : le score vaut le niveau du four (≥ 1), donc chaque joueur qui a sauvegardé au moins une fois apparaît.

**Fichiers touchés.** `Config.luau`, `Leaderboard.luau` (nouveau), `Boards.luau`, `TycoonServer.server.luau`, `default.project.json` (ajouter `Leaderboard` dans `ServerScriptService`), `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio, lieu publié + accès API).**
1. Deux joueurs jouent, quittent : après le rafraîchissement (baisser temporairement `GLOBAL_BOARD_REFRESH` à 10 s pour tester), le panneau affiche les deux joueurs, le plus avancé en premier.
2. Rejouer et renaître : le score monte et le classement suit.
3. Redémarrer une nouvelle session de test : le classement mondial est toujours là.
4. Sans accès API : avertissement dans la Sortie, le panneau reste sur son texte par défaut, le jeu fonctionne.

### Étape 10 — La décoration de la parcelle

**But.** Dépenser son argent dans une petite boutique pour embellir sa parcelle : quatre décorations achetables une seule fois, conservées dans la fiche.

**Ce que voit le joueur.**
- Dans la carte principale, une rangée `ActionRow` avec deux boutons de 48 px : « Renaître… » (moitié gauche) et « Boutique » (moitié droite).
- Un appui sur « Boutique » remplace la carte principale par la carte boutique (même style, même largeur) : titre « Boutique », quatre boutons de 48 px — « Guirlande lumineuse — 150 € », « Table et chaises — 200 € », « Parasol — 120 € », « Enseigne néon — 300 € » — puis « Fermer » (48 px). Un article possédé affiche « … — possédé » et reste inactif ; un article trop cher est inactif. « Fermer » ramène la carte principale.
- L'achat débite l'argent immédiatement et pose la décoration sur la parcelle. Elle réapparaît à chaque retour du joueur.

**Config.** Ajouter `DECORATIONS`, liste ordonnée (l'ordre est celui de la boutique) :

| `id` | `name` | `price` |
| --- | --- | --- |
| `lights` | Guirlande lumineuse | 150 |
| `table` | Table et chaises | 200 |
| `parasol` | Parasol | 120 |
| `neon` | Enseigne néon | 300 |

Et `getDecor(id)` qui renvoie l'entrée de `DECORATIONS` correspondante, ou `nil`. Les `id` sont sauvegardés : ne jamais les renommer sans migration.

**Règles serveur (exactes).**
- État par joueur : `ownedByPlayer[player]: { [string]: boolean }` (vide par défaut).
- `RequestDecor` (1 argument, section 4.4) : parcelle possédée ; `type(id) == "string"` ; `decor = Config.getDecor(id)` non nil ; cooldown `DECOR_COOLDOWN = 0.2` s (`lastDecorRequest`) ; `not owned[id]` ; `money.Value >= decor.price`. Puis, sans attente : `money.Value -= decor.price` ; `owned[id] = true` ; `PlotBuilder.addDecor(data.model, id, data.center)` ; `refreshPlayer(player)`.
- `refreshPlayer` pose pour chaque entrée de `Config.DECORATIONS` l'attribut booléen `"Owned_" .. id` (true si possédé, sinon false) — section 4.3.
- `givePlot` : après `buildPlot`, appeler `PlotBuilder.addDecor(data.model, id, center)` pour chaque décoration possédée (le joueur retrouve son décor à chaque arrivée et après une attente de parcelle).

**Sauvegarde (version 6).**
- `PlayerData` ajoute `owned` aux champs de la version 5 ; `sanitize` : table neuve ne gardant que les `id` de `Config.DECORATIONS` dont la valeur vaut exactement `true` ; `version = 6` ; `sameData` compare `owned` (mêmes clés, mêmes valeurs). Une fiche version 5 est migrée avec `owned = {}` ; les champs des versions précédentes (dont `missions`, `rebirths` et la rétention) sont conservés.
- `buildSnapshot` inclut une copie neuve de `owned` (instantané version 6 complet).
- Session sans sauvegarde : achats possibles mais perdus au départ, comme le reste.

**PlotBuilder.**
- `PlotBuilder.addDecor(plot: Model, decorId: string, center: Vector3)` : si `plot:FindFirstChild("Decor_" .. decorId)` existe, ne rien faire (idempotent) ; sinon construit un `Model` nommé `Decor_<id>` contenant des parties `Anchored = true`, `CanCollide = false` (jamais bloquantes), dans les limites de la parcelle (|x| ≤ 15, |z| ≤ 15), sans chevaucher le four et son enseigne (x de −6 à 6, z de −11 à −1), le présentoir (x de 4 à 13, z de −8 à −2), ni le point d'apparition (x de −2 à 2, z de 7 à 12) :
  - `lights` : petites boules `Neon` jaunes (≈ 0,5 stud) posées juste au-dessus du haut des quatre bordures (le haut des murs est à y = 1,6 ; boules à y ≈ 2,0), une douzaine, avec éventuellement deux `PointLight` discrets.
  - `table` : table ronde (cylindre, plateau à y ≈ 3) et deux tabourets, côté avant droit (x ≈ +9, z ≈ +5).
  - `parasol` : mât fin et chapeau conique ou cylindrique orange/rouge, côté avant gauche (x ≈ −9, z ≈ +5), sommet ≈ 8 studs.
  - `neon` : part de pizza lumineuse (quelques parties `Neon` orange/jaune formant un triangle) sur le mur du fond uniquement (z ≈ −14,5, y ≈ 8 à 9, x de −4 à 4), sous le panneau de l'enseigne et sans toucher le four, avec un `PointLight` orange.
- Emplacement : ajouter un module sous `PlotBuilder/Decor/` (par exemple `Decorations.luau`), l'exposer dans `PlotBuilder/Decor/init.luau` puis réexporter `addDecor` dans `PlotBuilder/init.luau` (section 3.7).

**HUD.**
- `HudGui.model.json` :
  - `ActionRow` contient maintenant `RebirthButton` (`Size = UDim2.new(0.5, -2, 0, 48)`, position (0, 0)) et `ShopButton` (« Boutique », `Size = UDim2.new(0.5, 2, 0, 48)`, position (0.5, 0)). `MenuRow` et `SaveWarningLabel` gardent leur place après `ActionRow` (`LayoutOrder` 11 et 12, section 4.10).
  - Ajouter `ShopCard` (Frame, même style que `MainCard`, même largeur max, `Visible = false`, `AutomaticSize = Y`) avec `UICorner`, `UIPadding`, `UIListLayout`, `ShopTitle` (« BOUTIQUE »), puis `Buy_lights`, `Buy_table`, `Buy_parasol`, `Buy_neon` et `ShopCloseButton` (« Fermer »), tous `TextButton` de 48 px, même style que les boutons d'amélioration.
- `Hud.client.luau` :
  - `ShopButton` : si le joueur a une parcelle et que la carte principale est visible → ouvrir : `MainCard.Visible = false`, `ShopCard.Visible = true`, rafraîchir la boutique ; sinon inactif (même règle que les boutons d'amélioration).
  - `refreshShop()` : pour chaque `decor` de `Config.DECORATIONS`, retrouver le bouton `shopCard:WaitForChild("Buy_" .. decor.id)` ; possédé (`player:GetAttribute("Owned_" .. decor.id) == true`) → « <nom> — possédé », inactif ; sinon « <nom> — <prix> € » (prix via `formatMoney`), actif seulement si l'argent suffit ; couleurs actives/inactives de l'existant.
  - `Buy_<id>.Activated` → `RequestDecor:FireServer(id)`. La boutique se rafraîchit à chaque changement d'argent ou d'attribut `Owned_<id>` (les deux cartes peuvent se rafraîchir ensemble sans risque).
  - `ShopCloseButton.Activated` → `ShopCard.Visible = false`, `MainCard.Visible = true`.
  - La carte boutique remplace la carte principale : aucune contrainte de hauteur cumulée ; elle doit tenir seule à l'écran en mode compact.
  - Si le joueur perd sa parcelle (ne peut pas arriver en jeu), aucun cas à gérer ; si `OvenLevel` devient `nil` ou `0`, fermer la boutique et revenir à la carte principale.

**Cas limites et anti-triche.**
- Identifiant inconnu, argument non chaîne, argument en trop → ignoré.
- Double clic sur un article → cooldown + `owned[id]` déjà vrai : un seul débit, un seul objet.
- Achat sans assez d'argent → refusé, aucun débit.
- L'argent et la possession sont vérifiés côté serveur ; le client n'envoie que l'identifiant.
- Fiche avec des clés inconnues dans `owned` → supprimées au chargement.
- Décorations : `CanCollide = false` pour que personne ne reste coincé ; positions fixes sans chevauchement.

**Fichiers touchés.** `Config.luau`, `PlayerStore.luau`, `TycoonServer.server.luau`, `PlotBuilder/`, `default.project.json` (ajouter le `RemoteEvent` `RequestDecor` dans `Shared.Remotes`), `HudGui.model.json`, `Hud.client.luau`, `README.md`, `PizzeriaTycoon.rbxlx`.

**Tests d'acceptation (Studio).**
1. Gagner 150 €, ouvrir la boutique : quatre articles, « Fermer » ; la carte principale est masquée puis revient.
2. Acheter la guirlande : −150 €, popup rouge, la guirlande apparaît, le bouton passe à « possédé » et devient inactif ; un second appui ne débite rien.
3. Acheter une décoration trop chère → bouton inactif (et refus serveur si forcé).
4. Quitter / revenir : toutes les décorations achetées sont là, la boutique affiche « possédé ».
5. Ancienne fiche version 5 : chargée avec `owned = {}`, tout le reste conservé (dont `missions`).
6. Téléphone : boutique lisible, boutons de 48 px, « Fermer » accessible.
7. Deux joueurs : les décorations de l'un n'apparaissent pas sur la parcelle de l'autre.

## 6. Modèle de menace et parades (récapitulatif)

| Menace | Parade | Où |
| --- | --- | --- |
| Client qui envoie un faux prix, un montant ou un niveau | Aucun message n'accepte de nombre ; le serveur recalcule prix, valeur et conditions | Sections 2 et 4.4 ; chaque gestionnaire |
| Argument inventé, mauvaise type, arguments en trop | Type vérifié, identifiant dans une liste blanche, arguments en trop ignorés | `RequestUpgrade`, `RequestDecor` |
| Spam de messages ou clics rapides | Cooldown par joueur et par action ; état revérifié à chaque fois | 0,2 s (achats), 0,15 s (service), 1 s (renaissance) |
| Double achat / double renaissance / double service | Vérification et modification dans le même fil, sans attente entre les deux | Section 2 règle 4 |
| Servir le four d'un autre joueur | `plotsByPlayer[player] == data` (le joueur qui appuie doit être le propriétaire) | Section 4.5 |
| Pizzas prêtes dupliquées ou conservées | Non sauvegardées ; retirées avant l'ajout d'argent ; remises à 0 à la renaissance | Étapes 3 et 6 |
| Rejouer les récompenses de missions en se reconnectant | `missions.index` et `missions.progress` sauvegardés ; aucun message client pour les missions de départ | Étape 7 |
| Rejouer la récompense quotidienne ou une quête quotidienne | `daily.lastClaimAt`, `daily.streak` et `quests.entries[].claimed` sauvegardés ; jour UTC, délai de 48 h et état « terminée » vérifiés serveur ; cooldowns 0,2 s ; aucun montant envoyé par le client | Rétention (section 3.8) |
| Avis falsifié, spam d'avis ou avis à distance | `SubmitReview` n'accepte qu'un entier de 1 à 5 ; position réelle et propriétaire vérifiés toutes les 0,5 s ; un avis par couple toutes les 30 min ; cooldown 0,5 s ; 100 avis donnés conservés au maximum | Visites (section 3.8) |
| Classement serveur falsifié | Construit par le serveur depuis `revenueByPlayer` et `rating` ; aucun message client → serveur ; diffusion `LeaderboardUpdate` en lecture seule | Classement (section 3.8) |
| Récompenses de rétention détournées (boost, pourboire) | Montants, durées et multiplicateurs viennent de `Config` ; boosts stockés avec date de fin et bornés par `sanitize` ; pourboire plafonné à 5 % × boost | Rétention / visites |
| Fiche corrompue ou trafiquée (1e300, NaN, texte, index 999) | `sanitize` par champ : type, bornes, défauts ; `owned` limité aux identifiants connus | Section 4.2 |
| Échec de chargement qui écrase les vraies données | Aucune sauvegarde de la session si `saveEnabledByPlayer` est faux | Étape 2, conservé |
| Réponse réseau perdue pendant une sauvegarde | Verrou de session + garde `sameData` | Étape 2, conservé |
| Perte de données à l'arrêt du serveur | `BindToClose` sous `pcall`, `remaining` décrémenté dans tous les cas | Section 4.8 |
| Usurper un autre joueur | Tout est indexé par l'objet `Player` fourni par Roblox (`OnServerEvent`, `Triggered`), jamais par un pseudo envoyé | Tous les gestionnaires |
| Dépassement de capacité numérique | `MAX_MONEY = 1e15` (< 2^53), `addMoney` plafonne, score ≤ ~1,1e10, plafonds de niveaux | Sections 4.2, 4.6, 4.7 |
| Fuites de mémoire, parcelles orphelines | Connexions rangées et déconnectées (`promptConnection`), cartes vidées au départ, objets détruits | `onPlayerRemoving`, `givePlot` |
| Classement mondial falsifié ou corrompu | Écrit uniquement par le serveur avec des valeurs serveur ; lecture filtrée (clé entière > 0, score entier ≥ 0) | Étape 9 |
| Surcharge des limites Roblox (DataStore, web) | ≤ 3 passages de sauvegarde par minute et par joueur (2 écritures chacun à partir de l'étape 9 : fiche + classement) ; 1 lecture du classement par minute ; noms mis en cache | Étapes 2, 9 |

## 7. Hors périmètre (à garder pour plus tard)

- **Ventes en Robux** (passes et produits) : à faire seulement quand le jeu sera publié et amusant ; cela demande la publication, des tests d'achat réels et une gestion de reçus côté serveur.
- **Interactions entre joueurs** (échanges, combats, équipes), **téléportation**, **événements saisonniers** : hors du cœur du jeu.
- **Décor du monde** (arbres, bâtiments, ciel) : purement visuel, à faire à part sans toucher aux règles.
- **Refonte du HUD, thèmes, animations avancées** : après l'étape 10, si le besoin se confirme.

## 8. Vérification finale avant de rendre le projet

- Toutes les étapes 1 à 10 sont cochées (tests Studio de chaque étape).
- Les fonctionnalités de rétention, quêtes quotidiennes, avis et classement serveur (section 3.8) sont testées dans Studio : récompense quotidienne, changement de jour UTC et remise à zéro après 48 h, progression et réclamation des quêtes, classement à 2 joueurs, avis avec délai de 30 min et pourboires.
- Les fiches de test créées avec les anciennes versions (1 à 5) se chargent et se migrent sans perte.
- `README.md` décrit toutes les fonctionnalités, les messages, les attributs et les étapes de test.
- `PizzeriaTycoon.rbxlx` est reconstruit et à jour ; `stylua --check src/` et `luau-lsp analyze` passent.
- Aucun fichier temporaire (harnais de test, `sourcemap.json`, `.tmp/`) n'est laissé dans le dépôt.
- Le lieu de test Studio (accès API activé) reste séparé du jeu en ligne.
