# ⚙️ Configuration

Cette page regroupe les constantes modifiables du jeu.

Les paramètres partagés serveur + client se trouvent dans **`src/ReplicatedStorage/Shared/Config/`**, répartis par thème (`Economy.luau`, `Customers.luau`, `Employees.luau`, `Prestige.luau`, `Retention.luau`, `Reviews.luau`, `PlotLayout.luau`, `Ui.luau`, `Constructions.luau`, `Startup.luau`) et ré-exportés par `init.luau` sous le même nom `Config`.

Les réglages réservés au serveur (événements, monétisation, ambiance, quêtes, rupture de série quotidienne, avis et classement côté serveur, apparition des clients, seuils anti-triche) se trouvent dans **`src/ServerStorage/ServerConfig/`** (module `ServerConfig`) : ils ne sont jamais envoyés au client.

Quelques valeurs modifiables (Config = partagé, ServerConfig = serveur) :

| Constante | Valeur par défaut | Description |
| --- | ---: | --- |
| **MAX_PLOTS** | 6 | Nombre de parcelles par serveur. |
| **PLOT_SPACING** | 40 | Distance entre les parcelles. |
| **PLOT_SIZE** | 32 | Dimensions de référence d'une parcelle. |
| **STARTING_MONEY** | 0 | Argent attribué à un nouveau joueur. |
| **MAX_OVEN_LEVEL** | 50 | Niveau maximal du four. |
| **BASE_PIZZA_VALUE** | 5 | Valeur de base d'une pizza (5 × niveau^1,5). |
| **OVEN_WAIT_MIN_SECONDS** | 10 | Temps d'attente minimal par niveau, en secondes. |
| **OVEN_WAIT_MAX_SECONDS** | 1800 | Temps d'attente maximal par niveau, en secondes. |
| **BASE_PIZZA_INTERVAL_TENTHS** | 20 | Durée de cuisson au comptoir niveau 1 (dixièmes de seconde). |
| **COUNTER_STEP_TENTHS** | 2 | Gain de vitesse par niveau de comptoir. |
| **MIN_PIZZA_INTERVAL_TENTHS** | 6 | Durée de cuisson minimale (comptoir niveau 8). |
| **COUNTER_MAX_LEVEL** | 8 | Niveau maximal du comptoir. |
| **COUNTER_BASE_PRICE** | 60 | Prix de base du comptoir. |
| **BASE_MAX_READY** | 2 | Pizzas prêtes de base (capacité = base + niveau du présentoir). |
| **DISPLAY_MAX_LEVEL** | 5 | Niveau maximal du présentoir. |
| **DISPLAY_BASE_PRICE** | 80 | Prix de base du présentoir. |
| **ORDERS** | 4 pizzas | Menu des commandes : `id`, `name`, `cookTime` (secondes, comptoir niv. 1), `price` (€, four niv. 1). |
| **CUSTOMER_PATIENCE** | 30 | Patience d'un client, en secondes. |
| **CUSTOMER_EAT_TIME** | 3 | Durée du repas avant le paiement, en secondes. |
| **ORDER_MAX_TIP** | 3 | Pourboire maximal, en euros. |
| **CUSTOMER_FIRST_SPAWN_DELAY** | 2 | Délai avant le premier client, en secondes. |
| **CUSTOMER_SPAWN_INTERVAL** | 6 | Délai entre deux clients, en secondes. |
| **MAX_CUSTOMERS_PER_PLOT** | 5 | Plafond absolu de clients actifs par parcelle (3 au départ avec 2 tables, 5 avec la terrasse au niveau 3). |
| **CUSTOMER_WALK_SPEED** | 10 | Vitesse de marche des clients, en studs par seconde. |
| **OVEN_INTERACT_DISTANCE** | 12 | Distance maximale (studs) pour cuisiner ou récupérer une pizza. |
| **SERVE_DISTANCE** | 12 | Distance maximale (studs) pour servir un client. |
| **OVEN_ACTION_COOLDOWN** | 0.2 | Délai anti-spam entre deux actions sur le four, en secondes. |
| **STARTUP_INTERACT_DISTANCE** | 12 | Distance maximale (studs) pour toucher un repère du chantier ou construire la fondation offerte. |
| **STARTUP_ACTION_COOLDOWN** | 0.2 | Délai anti-spam entre deux interactions de repère ou de fondation, en secondes. |
| **CONSTRUCTION_INTERACT_DISTANCE** | 12 | Distance maximale (studs) pour interagir avec un bouton de construction ou le poste du Chef. |
| **CONSTRUCTION_ACTION_COOLDOWN** | 0.2 | Délai anti-spam entre deux achats de construction ou recrutements du Chef, en secondes. |
| **SERVE_ACTION_COOLDOWN** | 0.2 | Délai anti-spam entre deux services, en secondes. |
| **VIP_CHANCE** | 0.15 | Probabilité qu'un nouveau client soit VIP (entre 0 et 1). Un VIP paie sa facture ×2 (`VIP_PAY_MULTIPLIER`) et son pourboire ×1,25 (`VIP_TIP_MULTIPLIER`). |
| **Recipes** | 6 recettes | `{ id, name, description, unlockCost, cookTime, price, rarity }` (Margherita à 0 €, 5 recettes à débloquer). |
| **RECIPE_IDS** | 6 identifiants | Ordre d'affichage des recettes. |
| **Constructions** | 15 constructions (catalogue) | `LIST` ordonnée : `{ id, name, description, kind, price, prerequisites, zone, minPrestige, unlocksZone?, unlocksRecipe? }`. Fondation 0 €, murs 25 €, four 40 € (débloque Margherita), comptoir 25 €, présentoir 20 €. Extensions : terrasse 450 € (sans Prestige), stockage 900 € (Prestige 1), cuisine professionnelle 2 000 € (Prestige 1), salle supplémentaire 3 500 € (Prestige 2). `ZONES = { "base", "terrace", "storage", "proKitchen", "diningRoom" }`. Helpers : `get`, `getPrice`, `prerequisitesMet`, `createOwned`, `createZones`. |
| **Startup** | 6 contrats de lancement | `LIST` ordonnée : `clear_lot` (4 gravats, 30 €), `trace_slab` (3 piquets, 30 €), `first_stone` (fondation offerte, 20 €), `raise_walls` (murs, 30 €), `kitchen` (four + comptoir, 30 €), `open_service` (présentoir + Chef offert, 20 €). Helpers : `get`, `getStep`, `getActive`, `isCompleted`, `createState` (`completed`, `legacy`, `spots`), `createCompleted`. |
| **Employees** | `chef`, `serveur` | `maxLevel`, `hireCost`, `costGrowth`, `baseCooldown`, `cooldownStep`, `minCooldown`, `baseSpeed`, `speedStep`. |
| **Upgrades** | 3 améliorations | `ovenSpeed`, `terrace`, `tips` : `maxLevel`, `baseCost`, `costGrowth`. |
| **Events** | 3 événements (ServerConfig) | Réglages du Rush du Midi (`firstDelaySeconds`, `intervalSeconds`, `rushDurationSeconds`, `rushTipMultiplier`, `rushSpawnMultiplier`), du Critique Gastronomique (`criticMinDelaySeconds`, `criticMaxDelaySeconds`, `criticChance`, `criticPatienceThreshold`, `criticPayMultiplier`, `criticRatingBonus`) et de l'Heure VIP (`vipFirstDelaySeconds`, `vipDurationSeconds`, `vipIntervalSeconds`, `vipTipMultiplier`, `vipChanceMultiplier`). |
| **GAMEPASSES** | 3 Gamepasses | Multiplicateurs d'argent et de cuisson ; configurez leurs IDs Roblox avant publication. |
| **DEVELOPER_PRODUCTS** | 4 produits | Packs d'argent et Rush Hour ; configurez leurs IDs Roblox avant publication. |
| **Retention** | `questCount = 3` | Nombre de quêtes actives par jour. Le délai de 48 h au-delà duquel la série quotidienne repart au jour 1 est `ServerConfig.DAILY_MISSED_SECONDS` (172800). |
| **DAILY_REWARDS** | 7 récompenses | `{ cash, cookBoostPercent, cookBoostSeconds, tipBoostPercent, tipBoostSeconds }` ; `getDailyReward(day)`, `getDailyRewardText(reward)`. |
| **QUESTS**, `getDailyQuests(jour)` (ServerConfig) | 22 quêtes (8 familles), 3 par jour | `{ id, kind, target, reward }` ; familles `serve`, `earn`, `upgrade`, `review`, `cook`, `rush`, `fast`, `rating` ; tirage déterministe de 3 familles différentes par jour UTC ; `getQuest(id)`, `getQuestText(quest)`. |
| **Reviews** | [Voir Gameplay](GAMEPLAY.md#visite-avis-et-classement-du-serveur) | Partagé : `cooldownSeconds = 600`, `maxRatings = 1_000_000`. Serveur (ServerConfig) : `REVIEW_TIP_BONUS_MAX = 0.25`, `REVIEW_TIP_BASE_STARS = 3`, `REVIEW_MAX_STARS = 5`, `REVIEW_AMBIANCE_WEIGHT = 2`, `REVIEW_VIP_RATING_MIN = 4.0`, `REVIEW_VIP_RATING_MAX = 4.5`, `REVIEW_SUBMIT_COOLDOWN = 0.5`, `REVIEW_DETECT_INTERVAL = 0.5`, `REVIEW_MAX_HISTORY = 50` ; `getAverageRating`, `getCombinedRating`, `getReputationBonus`, `getReputationMultiplier`, `getRatingVipFactor`, `formatStars`, `shortenName`. |
| **Leaderboard** | [Voir Gameplay](GAMEPLAY.md#visite-avis-et-classement-du-serveur) | Partagé : `topCount = 5`. Serveur (ServerConfig) : `LEADERBOARD_REFRESH_SECONDS = 10`, `LEADERBOARD_MAX_NAME_LENGTH = 20`. |

Les réglages `CUSTOMER_*`, `VIP_CHANCE`, `VIP_PAY_MULTIPLIER`, `VIP_TIP_MULTIPLIER`, `ORDER_MAX_TIP`, `ORDER_TIP_RATE`, `MANUAL_FAST_*`, `HOT_PIZZA_*`, `EARLY_*`, `Events`, `GAMEPASSES`, `DEVELOPER_PRODUCTS`, `RUSH_HOUR`, `QUESTS`, `Ambiance`, `DAILY_MISSED_SECONDS`, `REVIEW_*`, `LEADERBOARD_*` et les seuils anti-triche (`MAX_UPGRADE_DISTANCE`, `OVEN_INTERACT_DISTANCE`, `SERVE_DISTANCE`, `STARTUP_INTERACT_DISTANCE`, `CONSTRUCTION_INTERACT_DISTANCE`, délais anti-spam dont `STARTUP_ACTION_COOLDOWN` et `CONSTRUCTION_ACTION_COOLDOWN`, plafonds de Prestige et d'avis) sont lus via `ServerConfig` (dossier `src/ServerStorage/ServerConfig/`), jamais envoyés au client. Les formats `formatStars` et `shortenName` sont aussi dans `ServerConfig`.

**Construction progressive (PR4).** Les étapes visuelles et leurs durées sont des constantes serveur de `src/ServerScriptService/ConstructionProgression.luau` (module pur, non partagé avec le client, non modifiable par le joueur) :

| Construction | Étapes (heure de début, durée du fondu) | Durée totale |
| --- | --- | ---: |
| **Fondation** | Terrain préparé (0 s, 0,25 s) → Fondation terminée (0,35 s, 0,35 s) | 0,70 s |
| **Murs** | Mur du fond (0 s, 0,25 s) → Murs latéraux (0,35 s, 0,30 s) → Façade et entrée (0,75 s, 0,35 s) | 1,10 s |
| **Four** | Emplacement préparé (0 s, 0,25 s) → Structure du four (0,35 s, 0,35 s) → Four terminé (0,80 s, 0,35 s) | 1,15 s |
| **Comptoir** | Structure (0 s, 0,25 s) → Plan de travail (0,35 s, 0,30 s) → Finitions et accessoires (0,75 s, 0,35 s) | 1,10 s |
| **Présentoir** | Structure (0 s, 0,25 s) → Vitrine (0,35 s, 0,30 s) → Présentation (0,75 s, 0,35 s) | 1,10 s |

La durée totale maximale acceptée est `ConstructionProgression.MAX_TOTAL_DURATION = 2` secondes. Les noms des pièces révélées à chaque étape correspondent aux modèles de `PlotBuilder` (`Foundation` et `Constructions/Walls`, `Oven`, `Counter`, `Display`) : une pièce ajoutée plus tard et non listée apparaît automatiquement à l'étape finale. Les durées de fondu, la poussière de chantier (`ConstructionAnimator`) et le nombre de particules ne sont pas réglables par le client ; modifier ces valeurs ne change ni les prix, ni les contrats, ni la sauvegarde.

`Constructions.luau`, `Startup.luau`, `StartupRules.luau`, `ConstructionRules.luau`, `ConstructionProgression.luau`, `SaveSchema.luau`, `SaveMigration.luau` et `ConstructionBuilder.luau` sont des modules purs (aucune API Roblox) : leurs valeurs sont vérifiées par les tests Lune (`lune run tests/run.luau`, voir [SAUVEGARDE_V7.md](SAUVEGARDE_V7.md)).

Les identifiants des sons ne sont pas dans `Config/` : ils sont regroupés dans **`src/StarterPlayerScripts/Controllers/AudioController.luau`** (table `SOUNDS` : `click`, `cashRegister`, `ovenDing`, `upgrade`, `error`, avec identifiant et volume). Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.
