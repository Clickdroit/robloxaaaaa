# 🏗️ Architecture, structure et sauvegarde

Cette page décrit la sauvegarde des données, la structure complète du dépôt et les règles d'architecture et de sécurité. Pour l'installation et les commandes, voir le [README](../README.md).

---

## 💾 Sauvegarde des données

Les données persistantes sont gérées avec le service **DataStoreService** de Roblox.

Les informations sauvegardées sont (fiche version 7, détaillée dans [SAUVEGARDE_V7.md](SAUVEGARDE_V7.md)) :
- L'argent du joueur.
- Les six niveaux d'amélioration : four, comptoir, présentoir, Four rapide, Terrasse et Pourboires.
- Les employés : niveau du Chef et niveau du Serveur (0 = pas recruté).
- Les recettes débloquées (identifiant → débloquée ou non).
- Les 100 derniers `PurchaseId` Developer Products traités, pour empêcher un double octroi.
- La rétention : récompense quotidienne (`daily.lastClaimAt` en timestamp UTC `os.time()`, `daily.day`) et quêtes du jour (`quests.day`, `progress`, `claimed`).
- Le prestige : `prestige` (Rebirths, Jetons Étoile et niveaux des perks permanents).
- Le classement et les avis : `stats` (chiffre d'affaires, somme des étoiles, nombre d'avis) et `reviews` (dernier avis par pizzeria, pour le délai de 10 minutes).
- Les champs de la refonte tycoon, dans le bloc `v7` : `constructions` (identifiants du catalogue `Config.Constructions`), `zones` (zone de base et extensions ouvertes) et `startup` (contrats de lancement validés, repères touchés `spots` du contrat en cours et marqueur `legacy` des anciens joueurs).

Chaque joueur possède une seule fiche, identifiée par son **UserId**, toujours rangée sous la même clé stable **Player_<UserId>**. Le pseudo n'est pas utilisé comme identifiant. Les données sont enregistrées telles quelles, sans compression manuelle (Roblox compresse automatiquement chaque valeur). L'enregistrement contient `data` (champs compatibles v6, `version = 7`), `v7` (champs de la refonte) et `lock` : placer les champs v7 dans `v7`, hors de `data`, empêche une ancienne version du jeu de les effacer (elle ne remplace que `data`). Une fiche d'un schéma plus récent (`data.version > 7` ou `v7.schema > 1`) est refusée (motif `schema`).

### Quand les données sont-elles sauvegardées ?
- Automatiquement toutes les **180 secondes** (3 minutes), via `PlayerStore.startAutoSave`.
- Immédiatement après un **achat Robux**, un **Prestige** (ou un achat de perk), une récompense quotidienne, une quête réclamée ou un avis.
- Immédiatement à la validation d'un **contrat de lancement** (contrat, récompense et construction dans le même instantané) ; la construction progressive n'ajoute aucun champ sauvegardé (la possession est enregistrée dès l'achat, l'animation est purement visuelle). Un repère touché seul est sauvegardé après 1,5 s, et au plus tard au départ du joueur.
- Lorsque le joueur quitte la partie (`PlayerRemoving`).
- Lorsque le serveur s'arrête (`BindToClose`, avec une limite de 25 secondes pour laisser à Roblox ses 30 secondes).

### Protection des données

Le module de sauvegarde utilise notamment :
- **UpdateAsync** pour toutes les lectures et écritures (lecture et pose du verrou de session en une seule opération atomique) ; les fonctions passées à `UpdateAsync` ne cèdent jamais le pas (aucun `task.wait` ni appel réseau).
- Un verrou de session pour éviter que plusieurs serveurs écrivent simultanément sur la même fiche ; un verrou avec un horodatage invalide est considéré comme expiré.
- Des sauvegardes **sérialisées par joueur et numérotées** : une demande ancienne n'écrase jamais une demande plus récente ; l'instantané est pris sous le verrou du joueur.
- Une vérification du **budget DataStore** (`DataStoreService:GetRequestBudgetForRequestType`, types modernes `StandardRead` et `StandardWrite`) avant chaque sauvegarde automatique (non critique), et de nouveau avant chaque nouvel essai : si le budget est bas, elle est reportée ou abandonnée pour garder de la marge aux sauvegardes critiques (départ, achat Robux, Prestige, arrêt du serveur), qui ne sont jamais reportées.
- Jusqu'à **3 tentatives** en cas d'erreur, avec une attente croissante et un peu de hasard entre les essais.
- Une validation des valeurs chargées pour éviter les données invalides (module pur `SaveSchema`).
- Une réparation des fiches v7 non `legacy` qui contiennent déjà une ancienne partie (construction possédée, amélioration au-dessus du niveau 1, employé recruté, recette payante débloquée, chiffre d'affaires ou Prestige ; ou argent seul pour une fiche antérieure à la PR #2) : elles sont marquées `legacy` sans récompense, contrats validés, constructions historiques garanties. Les nouveaux joueurs et les chantiers en cours ne sont pas affectés ; le schéma reste `schema = 1`.
- Un refus de sauvegarder une session dont le chargement a échoué.
- **Migration v7 sécurisée** : une fiche ancienne (v1 à v6) est d'abord verrouillée sans être modifiée, puis copiée dans la sauvegarde de secours `Player_<UserId>_v6_backup` (créée une seule fois, jamais écrasée, vérifiée par empreinte), puis migrée sous verrou. Échec de copie ou copie illisible : migration refusée (motif `backup`), fiche intacte. Échec d'écriture : verrou libéré, fiche ancienne intacte (motif `datastore`).
- Un **refus des fiches futures** (`data.version > 7` ou `v7.schema > 1`, motif `schema`) et de toute écriture sur celles-ci : une version plus récente du jeu n'est jamais rétrogradée.

**Important :** si le chargement des données échoue, le joueur peut tout de même jouer, mais sa progression de cette session n'est pas sauvegardée. Un avertissement s'affiche dans le HUD. Ce comportement évite d'écraser une sauvegarde existante avec des valeurs par défaut. Pour les motifs `lock`, `backup` et `schema`, le joueur est expulsé avec un message clair sans fiche par défaut. Le détail (format, étapes, tableau des échecs, restauration manuelle) est dans [SAUVEGARDE_V7.md](SAUVEGARDE_V7.md).

Les pizzas prêtes et la cuisson en cours ne sont pas persistantes : elles sont réinitialisées lorsque le joueur rejoint une nouvelle session.

---

## 🧪 Tester la sauvegarde dans Roblox Studio

Les DataStores ne sont pas disponibles dans une session Studio classique tant que l'expérience n'est pas publiée et que l'accès API n'est pas autorisé.

1. Publiez le projet dans un **lieu de test** via **Fichier → Publier sur Roblox**.
2. Dans Roblox Studio, ouvrez **Fichier → Paramètres de l'expérience → Sécurité**.
3. Activez **Enable Studio Access to API Services** puis enregistrez.
4. Lancez une partie, servez quelques pizzas et achetez une amélioration.
5. Arrêtez la partie, puis relancez-la.
6. Vérifiez que l'argent et le niveau du four ont été conservés.

> ⚠️ Utilisez de préférence une expérience de test. L'accès aux API de Studio peut utiliser les mêmes données que l'expérience publiée correspondante : évitez de tester avec les données de vrais joueurs.

Pour tester le multijoueur, utilisez les outils de test de Roblox Studio et lancez un serveur local avec plusieurs joueurs.

---

## 📁 Structure du projet

~~~text
robloxaaaaa/
├── default.project.json
├── selene.toml
├── stylua.toml
├── rokit.toml
├── .luaurc
├── .gitignore
├── REGLAGES.md
├── docs/
│   ├── GAMEPLAY.md
│   ├── CITY_LIVING.md
│   ├── ARCHITECTURE.md
│   ├── CONFIGURATION.md
│   ├── SAUVEGARDE_V7.md
│   ├── AUDIT_FINAL.md
│   └── archive/
│       └── plan.md
├── tests/
│   ├── run.luau
│   ├── harness.luau
│   ├── assert.luau
│   ├── fixtures.luau
│   ├── catalog_spec.luau
│   ├── schema_spec.luau
│   ├── migration_spec.luau
│   ├── builder_spec.luau
│   ├── startup_spec.luau
│   ├── construction_spec.luau
│   ├── progression_spec.luau
│   ├── city_world_spec.luau
│   └── city_living_spec.luau
└── src/
    ├── ReplicatedStorage/
    │   └── Shared/
    │       ├── Config/
    │       │   ├── init.luau
    │       │   ├── CityConfig.luau
    │       │   ├── Constructions.luau
    │       │   ├── Customers.luau
    │       │   ├── Economy.luau
    │       │   ├── Employees.luau
    │       │   ├── PlotLayout.luau
    │       │   ├── Prestige.luau
    │       │   ├── Retention.luau
    │       │   ├── Reviews.luau
    │       │   ├── Startup.luau
    │       │   └── Ui.luau
    │       ├── City/
    │       │   ├── BuildingRules.luau
    │       │   ├── DayNightRules.luau
    │       │   ├── PedestrianRules.luau
    │       │   └── TrafficRules.luau
    │       └── Remotes/
    │           ├── RequestUpgrade
    │           ├── RequestUnlock
    │           ├── SaleCompleted
    │           ├── EventNotice
    │           ├── ClaimDailyReward
    │           ├── ClaimQuestReward
    │           ├── RequestRetentionState
    │           ├── SubmitReview
    │           ├── RetentionUpdate
    │           ├── RetentionNotice
    │           ├── ReviewState
    │           └── LeaderboardUpdate
    ├── ServerStorage/
    │   └── ServerConfig/
    │       ├── init.luau
    │       ├── Ambiance.luau
    │       ├── Customers.luau
    │       ├── Events.luau
    │       ├── Monetization.luau
    │       ├── Quests.luau
    │       ├── Retention.luau
    │       ├── Reviews.luau
    │       └── Security.luau
    ├── ServerScriptService/
    │   ├── TycoonServer.server.luau
    │   ├── CustomerService.luau
    │   ├── EmployeeService.luau
    │   ├── EventService.luau
    │   ├── RetentionService.luau
    │   ├── ReviewService.luau
    │   ├── LeaderboardService.luau
    │   ├── ConstructionRules.luau
    │   ├── ConstructionProgression.luau
    │   ├── ConstructionAnimator.luau
    │   ├── ConstructionService.luau
    │   ├── PlotBuilder/
    │   │   ├── init.luau
    │   │   ├── Common.luau
    │   │   ├── CustomerSpots.luau
    │   │   ├── Constructions/
    │   │   │   ├── Counter.luau
    │   │   │   ├── Display.luau
    │   │   │   ├── Oven.luau
    │   │   │   └── Walls.luau
    │   │   ├── Decor/
    │   │   │   ├── init.luau
    │   │   │   ├── Counter.luau
    │   │   │   ├── Entrance.luau
    │   │   │   ├── Facade.luau
    │   │   │   ├── Ground.luau
    │   │   │   ├── Pergolas.luau
    │   │   │   └── Walls.luau
    │   │   ├── Foundation.luau
    │   │   ├── Oven.luau
    │   │   ├── StartupSite.luau
    │   │   └── Terrace.luau
    │   ├── SaveSchema.luau
    │   ├── SaveMigration.luau
    │   ├── ConstructionBuilder.luau
    │   └── PlayerStore.luau
    │   ├── City/
    │   │   ├── BuildingInteriorService.luau
    │   │   ├── CityModels.luau
    │   │   ├── DayNightService.luau
    │   │   ├── PedestrianService.luau
    │   │   └── TrafficService.luau
    ├── StarterGui/
    │   └── HudGui.model.json
    ├── StarterPlayerScripts/
    │   ├── Hud.client.luau
    │   └── Controllers/
    │       ├── AudioController.luau
    │       ├── EffectsController.luau
    │       ├── NotificationController.luau
    │       ├── NpcController.luau
    │       ├── OnboardingController.luau
    │       ├── OvenFlameController.luau
    │       ├── PrestigeCelebrationView.luau
    │       ├── PrestigeController.luau
    │       ├── RetentionController.luau
    │       ├── ShopController.luau
    │       ├── CityController.luau
    │       └── UiFactory.luau
    └── Workspace/
        └── World.model.json
~~~

| Fichier | Responsabilité |
| --- | --- |
| **default.project.json** | Décrit l'organisation des instances Roblox et leur correspondance avec les fichiers du projet. |
| **selene.toml** | Règles de l'analyse statique Selene (bibliothèque standard Roblox) : `selene src/`. |
| **stylua.toml** | Style de code Luau (tabulations, 120 colonnes, guillemets doubles) : `stylua --check src/`. |
| **rokit.toml** | Outils de développement épinglés (Rokit) : Rojo 7.8.1, Selene 0.33.0, StyLua 2.7.0, luau-lsp 1.71.0, Lune 0.11.2 (`rokit install`). |
| **tests/** | Tests hors Studio exécutés avec Lune (`lune run tests/run.luau`) : catalogue et contrats de lancement, schéma de sauvegarde v7 et migration v1 à v6, réparation des fiches v7 d'ancienne partie, sauvegarde de secours, interface de construction, règles du chantier de départ (repères, fondation offerte, récompenses uniques, sauvegarde des repères, reconnexion, ancien joueur), boutons physiques de construction (`construction_spec.luau` : prix, gardes serveur, anti-spam, Chef offert uniquement pendant `open_service`, sauvegarde/reconnexion, reconstruction sans doublons, legacy, solde final 50 €) et construction progressive (`progression_spec.luau` : étapes ordonnées et courtes, pièces majeures par étape, achat unique, interruption/erreur sans perte de possession, reconnexion en état final, isolation des parcelles, legacy, économie et solde 50 € inchangés). |
| **tests/city_living_spec.luau** | Tests de la ville vivante (19 cas, suite « Ville vivante » de `tests/run.luau`) branchés sur les vrais modules de production et sur `World.model.json` : circulation (itinéraires, chaussées réelles, plafond et espacement, réapparition et fondu, nettoyage, cap), piétons (trottoirs et obstacles, peuplement et déterminisme, blocages, nettoyage), bâtiments (présence dans le monde, entrées et sorties sans chevauchement des parcelles, découpage réel de la barrière sud) et jour/nuit (durées, transitions et boucle, lampadaires et intérieurs, synchronisation et arrivée en cours de cycle, modificateur météo borné, synchronisation des piétons entre joueurs). |
| **.luaurc** | Configuration Luau lue par `luau-lsp` : mode strict par défaut. |
| **.gitignore** | Exclut les fichiers générés (dont `PizzeriaTycoon.rbxlx`), les journaux et les fichiers d'éditeur. |
| **PizzeriaTycoon.rbxlx** | Lieu compilé par `rojo build default.project.json -o PizzeriaTycoon.rbxlx` ; généré et non versionné. |
| **Config/init.luau** | Point d'entrée des réglages partagés serveur + client (`ReplicatedStorage.Shared.Config`) : ré-exporte la même API publique qu'avant (`Recipes`, `Employees`, `Upgrades`, `Prestige`, `Reviews`, commandes, prix, formats…) à partir des sous-modules thématiques. Les `require("Config")` existants ne changent pas. |
| **Config/*.luau** | Sous-modules partagés : `Economy` (argent, début de partie, four, comptoir, présentoir, recettes, prix), `Employees` (Chef, Serveur, améliorations du restaurant), `Customers` (commandes, prix, capacité d'accueil), `PlotLayout` (parcelles), `Prestige` (Rebirths, Jetons Étoile, perks), `Retention` (récompenses quotidiennes), `Reviews` (limites d'affichage des avis et du classement), `Ui` (formatage des montants et des durées), `Constructions` et `Startup` (modules purs de la refonte tycoon, testables hors Studio avec Lune). |
| **Config/CityConfig.luau** | Paramètres partagés de la ville vivante (module pur) : emprises des parcelles et limites du monde, chaussées, carrefours et itinéraires de circulation, zones marchables, obstacles et itinéraires des piétons, images clés du cycle jour/nuit (10 min de jour, 5 min de nuit), descriptif des trois bâtiments accessibles et de la barrière sud, bornes du futur modificateur météo (aucune météo active). Ré-exporté sous `Config.City` par `Config/init.luau`. |
| **City/TrafficRules.luau** | Logique pure de la circulation (aucune API Roblox) : trajectoires arrondies (`buildPath`), position déterministe d'un véhicule (`getVehicleState`, `getCycle`), plan de répartition (`planVehicles`), validation des itinéraires (`validateRoute` : points sur une chaussée, virages dans un carrefour ou hors parcelle, aucun véhicule dans une parcelle), lissage du cap (`smoothHeading`) et nettoyage (`pruneTracked`). |
| **City/PedestrianRules.luau** | Logique pure des piétons (aucune API Roblox) : horaire d'un itinéraire en boucle avec arrêts (`buildCycle`), pose à un instant donné (`getPose`), avancement protégé contre les blocages (`stepWalker`, pas de temps borné par `maxStepSeconds`), validation (`validateRoute` : trottoirs et place uniquement, corps hors obstacles et hors parcelles, arrêts bornés), temps écoulé partagé (`getSharedElapsed`), peuplement (`planPedestrians`) et nettoyage (`pruneWalkers`). |
| **City/DayNightRules.luau** | Logique pure du cycle jour/nuit (aucune API Roblox) : état complet par interpolation linéaire des images clés (`getState` : période, heure, luminosité, ambiance, atmosphère, `lampLevel`, `interiorLevel`, `nightFactor`), heure à partir de l'époque partagée (`getElapsed`, `wrapElapsed`), périodes (`getPeriod`), seuils des lampadaires et des intérieurs (`isLampOn`, `isInteriorLit`), signature d'état (`signature`) et point d'extension météo borné (`sanitizeWeatherModifier`, `applyWeatherModifier`). |
| **City/BuildingRules.luau** | Logique pure des bâtiments accessibles (aucune API Roblox) : emprises (`getFootprint`, `getPassageRect`, `getInteriorRect`), ouvertures de la barrière sud (`getOpenings`, `getBarrierSegments` : segments principaux et linteaux invisibles), emprises des parcelles avec marge (`getPlotRects`) et validations (`validateBuilding`, `validateConfig` : entrée et sortie hors parcelle, passage continu du trottoir à la façade, porte dans le passage, aucun chevauchement avec les parcelles ni leurs extensions). |
| **City/CityModels.luau** | Fabrique serveur des modèles décoratifs de la ville vivante : berlines (châssis, cabine vitrée, roues, phares, feux arrière) et piétons R6 fins avec accessoires variés. Pièces ancrées, sans collision ni requête physique ; aucun déplacement n'est répliqué. |
| **City/TrafficService.luau** | Met en place les véhicules décoratifs : valide les itinéraires, répartit 7 véhicules (3 sur la boucle `perimeter`, 2 sur la boucle `center`, 2 sur la ligne `express`) dans `Workspace.City.Traffic`, pose les attributs `RouteId`, `StartOffset` (en secondes) et `VehicleSpeed` et publie l'époque partagée `Workspace.CityTrafficEpoch`. Aucune IA, aucune physique, aucune réplication de `CFrame`. |
| **City/PedestrianService.luau** | Met en place les 10 piétons de ville (un par itinéraire en boucle) dans `Workspace.City.Pedestrians`, pose `RouteId`, `StartFraction` et `Seed`, publie l'époque partagée `Workspace.CityPedestrianEpoch` et `Workspace.CityPedestrianCount` et tient un registre pour supprimer proprement un PNJ ou tout nettoyer. Aucun script par PNJ, aucune boucle serveur, aucun `PathfindingService`. |
| **City/DayNightService.luau** | Cycle jour/nuit centralisé et synchronisé : une horloge serveur (`Workspace.CityCycleEpoch`, `CityCycleDuration`), écriture de toutes les valeurs d'éclairage sur `Lighting` et son `Atmosphere` (donc répliquées à tous les joueurs, y compris en cours de nuit), attributs `CityPeriod`, `CityClockTime`, `CityNightFactor`, `CityLampLevel`, `CityInteriorLevel`, `CityWeatherActive` sur `Workspace` et sur chaque joueur à son arrivée (`syncPlayer`), pilotage des 16 lampadaires existants (`World.StreetFurniture.StreetLight_*`, `PointLight` enfant), prévenance des consommateurs enregistrés (`registerConsumer`, utilisée par les intérieurs), et point d'extension météo `setWeatherModifier` / `clearWeatherModifier` (aucune météo active). |
| **City/BuildingInteriorService.luau** | Rend trois bâtiments décoratifs de la rangée sud accessibles sans téléportation : MERCATO (`Res_S3`), TOUR HORIZON (`Tower_S4`) et LES JARDINS (`Res_S5`). Découpe la barrière invisible `SouthBarrier` selon `BuildingRules` (quatre segments principaux et trois linteaux invisibles au-dessus des passages), retire le bloc massif du rez-de-chaussée (`GroundFloor` ou `Lobby`), construit une façade vitrée, une porte ouverte, un passage couvert et un intérieur meublé et éclairé (deux `PointLight` par bâtiment, intérieur suivant `interiorLevel` du cycle jour/nuit). Aucune interaction complexe : les bâtiments sont uniquement explorables. `destroyAll` retire tout ce qui a été créé. |
| **Controllers/CityController.luau** | Contrôleur client de la ville vivante : une seule boucle `Heartbeat` pour tous les véhicules et tous les piétons. Véhicules : position et cap calculés à partir des attributs répliqués, de `Workspace.CityTrafficEpoch` et de `Workspace:GetServerTimeNow()` (`TrafficRules.getVehicleState`), fondu d'apparition et de disparition en bout d'itinéraire ouvert. Piétons : avancement par `PedestrianRules.stepWalker` (pas borné, réparation anti-blocage) et animation procédurale des bras et des jambes. Nettoyage des entrées dont le modèle a été supprimé. Aucune décision de jeu, aucun `CFrame` répliqué. |
| **Config/Constructions.luau** | Catalogue central des constructions de la refonte tycoon (module pur) : liste ordonnée `LIST`, identifiants, prérequis, prix, zones, niveau de Prestige minimal, déblocages de zone et de recette (le Four débloque Margherita), `LEGACY_V1_OWNED` (constructions reconstituées des anciennes fiches), helpers `get`, `getPrice`, `prerequisitesMet`, `createOwned`, `createZones`. |
| **Config/Startup.luau** | Contrats de lancement de la refonte tycoon (module pur) : `clear_lot` et `trace_slab` (repères physiques gravats/piquets), `first_stone` (fondation offerte), `raise_walls`, `kitchen` (four + comptoir), `open_service` (présentoir + Chef offert). Chaque contrat fixe ses conditions, sa récompense et ce qu'il débloque ; helpers `getStep`, `getActive`, `isCompleted`, `createState` (`completed`, `legacy`, `spots`). |
| **ServerConfig/init.luau** | Point d'entrée des réglages réservés au serveur (`ServerStorage.ServerConfig`, jamais envoyés au client) : ré-exporte les modules ci-dessous. |
| **ServerConfig/*.luau** | `Security` (distances, délais anti-spam, plafonds anti-triche), `Customers` (patience, apparition, VIP, début de partie), `Events` (Rush du Midi, Critique Gastronomique, Heure VIP), `Monetization` (Gamepasses, Developer Products, Rush Hour), `Ambiance` (propreté, déco, vitesse de service, multiplicateurs), `Quests` (liste et tirage des quêtes du jour), `Retention` (rupture de la série quotidienne), `Reviews` (paramètres et formules de note globale, de réputation et de bonus de pourboires, formats d'étoiles et de pseudo, classement). |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, les commandes (cuisson, retrait, service, paiement), les achats (améliorations, recettes, employés), les événements et les sauvegardes automatiques. |
| **CustomerService.luau** | Clients PNJ : apparition devant l'entrée, marche (`Humanoid:MoveTo`), BillboardGui (commande + patience), repas et départ ; clients VIP et Critique Gastronomique ; ne touche jamais à l'argent. Boucle centrale unique (10 Hz, un client mis à jour un tic sur deux), pool de PNJ et d'invitations par session, trajets en cache, états `Humanoid` inutiles désactivés, animations dessinées côté client. |
| **EmployeeService.luau** | Employés PNJ de la parcelle : le Chef cuit automatiquement les commandes en attente, le Serveur prend une pizza prête et la porte au client correspondant ; appelle les rappels de `TycoonServer` (aucun prix ni paiement ici). Boucle centrale unique (un rôle mis à jour un tic sur deux, sans fil par employé), livraison en machine à états, points de passage précalculés, états `Humanoid` inutiles désactivés. |
| **EventService.luau** | Événements dynamiques : Rush du Midi (afflux de clients ×1/0,55 et pourboires ×2,5) et Heure VIP (VIP ×2,5, pourboires ×2) qui alternent toutes les 220 s pendant 75 s, et envoi régulier d'un Critique Gastronomique (paiement ×3 et +5 ★) ; prévient les clients via `EventNotice` avec la durée (compte à rebours côté HUD). |
| **PlotBuilder/init.luau** | Point d'entrée du décor : assemble les modules et expose les fonctions publiques utilisées par le serveur (`buildPlot`, `buildStartupPlot`, `addDiningTable`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, `getSpawnPosition`). `buildPlot` construit le restaurant complet (parcelles legacy) ; `buildStartupPlot` construit le terrain vide du chantier (nouveaux joueurs). Configure le registre `ConstructionBuilder` avec les identifiants du catalogue et y enregistre les constructeurs de la fondation (`Foundation.build`) et des constructions du chantier (`Constructions/Walls`, `Oven`, `Counter`, `Display`). |
| **PlotBuilder/Common.luau** | Palette de couleurs, mesures, types partagés (`Upgrades`, `PlotVisuals`) et fonctions de construction partagées (pièces, cylindres, lumières, textes, lanternes). |
| **PlotBuilder/CustomerSpots.luau** | Repères invisibles des clients : `Entrance` devant l'entrée, `Counter.ServiceSpot` au comptoir, `Terrace` (places des tables, ajoutées par `addTableSpot` quand une table est construite). |
| **PlotBuilder/Decor/init.luau** | Assemble les sous-modules du décor : sol, façade arrière, murs, pergolas, arche d'entrée et comptoir. |
| **PlotBuilder/Decor/*.luau** | Un module par élément : `Ground` (sol), `Facade` (façade et toit), `Walls` (piliers et murs), `Pergolas`, `Entrance` (arche, auvent, jardinières), `Counter` (comptoir). |
| **PlotBuilder/Terrace.luau** | Terrasse repas : tables bistrot et chaises (2 tables au départ, jusqu'à 4 avec l'amélioration « Terrasse »). |
| **PlotBuilder/Oven.luau** | Four à pizza, présentoir, enseigne, paliers visuels, invitations `CookPrompt` et `TakePrompt`, bandeau d'état. Règle la luminosité de base du feu (`FireLight.Brightness`, `Range` et attribut `BaseBrightness`) ; le vacillement est dessiné côté client par `OvenFlameController`. |
| **PlotBuilder/Foundation.luau** | Constructeur de la fondation (`Foundation.build`, enregistré sous `foundation` dans `ConstructionBuilder`) : dalle de béton praticable, bordure, coffrage et piquets d'angle. Aucune décision d'achat ni de prix ici. |
| **PlotBuilder/Constructions/*.luau** | Un constructeur par construction du chantier, enregistré dans `ConstructionBuilder` : `Walls` (murs, 25 €), `Oven` (four, 40 €, avec `Fire`, `FireLight` et attribut `BaseBrightness`), `Counter` (comptoir, 25 €), `Display` (présentoir, 20 €). Chacun expose `MODEL_NAME` et `build(context)` ; le modèle est posé à la racine de la parcelle (`Walls`, `Oven`, `Counter`, `Display`). Aucune décision d'achat ni de prix ici. |
| **PlotBuilder/StartupSite.luau** | Rendu du chantier d'une parcelle `startup` : terrain nu (`prepareGround` : sol de terre, marche, cailloux, cônes), panneau « CHANTIER » avec le contrat en cours, tas de gravats (`clear_lot`), piquets (`trace_slab`, fanion rouge une fois repéré), aperçu de la fondation (`ProximityPrompt` de type `construction`), boutons physiques du contrat actif (`ProximityPrompt` sur socle, prix affiché, un par construction offerte non possédée) et poste du Chef (`ProximityPrompt` « Recruter · Offert » pendant `open_service`). Renvoie les invitations à brancher par `StartupService` et `ConstructionService` ; aucun bâtiment ni four n'est construit ici. |
| **RetentionService.luau** | Rétention : récompense quotidienne sur 7 jours (timestamp UTC dans `PlayerStore`, réinitialisation après 48 h), 3 quêtes du jour suivies côté serveur, boosts temporaires de cuisson et de pourboires ; RemoteEvents `ClaimDailyReward`, `ClaimQuestReward`, `RetentionUpdate`, `RetentionNotice`. |
| **ReviewService.luau** | Visite & avis : détection des visiteurs dans une parcelle (toutes les 0,5 s), validation de `SubmitReview` (1 à 5 étoiles), délai d'un avis par couple toutes les 10 min, historique `reviews`, envoi de `ReviewState`. |
| **LeaderboardService.luau** | Classement du serveur : statistiques `stats` (chiffre d'affaires, note moyenne), Top 5 par chiffre d'affaires, note globale et prestige recalculé toutes les 10 s, cache serveur diffusé via `LeaderboardUpdate` et panneau `SurfaceGui` `LeaderboardBoard` uniquement quand le classement change ; tables par joueur nettoyées au départ. Classement local au serveur (aucun OrderedDataStore). |
| **SaveSchema.luau** | Module serveur pur (aucune API Roblox) : schéma de sauvegarde v7 (`data` compatible v6 + bloc `v7` constructions/zones/startup), nettoyage des champs, migration des fiches v1 à v6, reconstitution des anciennes constructions, réparation des fiches v7 non `legacy` d'une ancienne partie (forcées `legacy` sans récompense), `buildDeps`, découpage `split`, comparaison `samePlayerData`, empreinte d'intégrité et fabrique/vérification de la sauvegarde de secours. |
| **SaveMigration.luau** | Module serveur pur (aucune API Roblox) : orchestration testable des étapes 2 et 3 de la migration d'une fiche ancienne sur un adaptateur de stockage minimal (`update(key, transform)` comme `UpdateAsync`). `ensureBackup` crée, conserve sans jamais l'écraser ou refuse une copie de secours illisible ; `migrateLegacy` enchaîne la copie puis l'écriture `data` + `v7` sous verrou, avec 3 essais, et renvoie un résultat précis (`backup`/`corrupt`, `backup`/`unconfirmed`, `datastore`/`write_failed`, `datastore`/`lock_lost`, ou la fiche migrée). Testé sous Lune avec un stockage en mémoire. |
| **ConstructionBuilder.luau** | Interface (module serveur pur) du registre des constructeurs d'éléments : `new(knownIds)` pour un registre isolé, `registerIn`/`buildIn`/`hasBuilderIn`/`getMissingIn`, et registre partagé configuré par `PlotBuilder` (`configure`, `register`, `build`, `hasBuilder`, `getMissing`). Refuse les identifiants inconnus et les doublons ; renvoie `missing_builder` pour un élément sans constructeur. La fondation et les constructions du chantier (`Walls`, `Oven`, `Counter`, `Display`) y sont enregistrées par `PlotBuilder` ; les constructions optionnelles (fenêtres, porte, toiture, etc.) ne sont pas encore enregistrées. |
| **ConstructionRules.luau** | Module serveur pur (aucun require, aucune API Roblox, testé avec Lune) : règles et coûts des boutons de construction. `PROGRESSION_IDS` (foundation, walls, oven, counter, display), `FREE_EMPLOYEE_ID = "chef"`, `FREE_EMPLOYEE_LEVEL = 1`. `getOfferedIds` (constructions demandées ou offertes par le contrat actif, jamais les optionnelles), `isOfferedByContract`, `isFree` (fondation seulement pendant `first_stone`), `getPrice` (prix du catalogue, 0 € si offerte), `checkInteraction` (`owner`, `plot`, `legacy`, `distance`, `cooldown`), `checkConstruction` (`unknown`, `owned`, `not_offered`, `prerequisites`, `price`, `money`), `checkFreeEmployee` (`unknown`, `not_offered`, `already_hired`), `getMissingConstructions` (reconstruction idempotente). |
| **ConstructionProgression.luau** | Module serveur pur (aucun require, aucune API Roblox, testé avec Lune) : plans d'étapes visuels des cinq constructions du chantier (`foundation` : terrain préparé puis fondation terminée ; `walls` : mur du fond, murs latéraux, façade et entrée ; `oven` : emplacement préparé, structure, four terminé ; `counter` et `display` : structure, plan de travail ou vitrine, finitions ou présentation). Chaque étape fixe `startAt`, `duration`, `label` et les noms des pièces révélées (noms réels des modèles de `PlotBuilder`). `getPlan`, `getStageCount`, `getTotalDuration`, `getStageForPart` (une pièce non listée apparaît à l'étape finale), `buildRevealPlan` (adapté aux pièces présentes, sans doublon), `createPlayback`, `complete`/`interrupt`/`fail` (états terminaux idempotents : le premier état gagnant n'est jamais écrasé), `isTerminal`, `needsRecovery` et `drive` (déroulé ordonné avec hooks `wait`/`reveal`/`isCancelled`/`onError`, protégé par `pcall` : annulation ou erreur donne `interrupted`/`failed`, jamais un blocage). `MAX_TOTAL_DURATION = 2` s. |
| **ConstructionAnimator.luau** | Rendu serveur de la construction progressive (`TweenService`, `Debris`, `task.spawn` ; aucun script client, aucune donnée envoyée au client). `prepare(data, id, model)` masque toutes les pièces du modèle final avant sa pose sur la parcelle (`Transparency = 1`, `CanCollide = false`, `CanQuery = false`, `CastShadow = false`, effets `PointLight`/`SpotLight`/`SurfaceLight`/`ParticleEmitter`/`Fire`/`Smoke`/`Sparkles`/`SurfaceGui`/`BillboardGui` coupés) et enregistre un seul déroulé par parcelle et construction. `start(data, id)` lance une tâche non bloquante : `ConstructionProgression.drive`, fondu court des pièces de chaque étape vers leur transparence d'origine (ombre et effets rétablis au début de l'étape, collisions et requêtes de rayon rétablies à la fin du fondu pour ne jamais bloquer le joueur), petite poussière de chantier (`Emit(5)`, retirée par `Debris`), puis réapplication de l'état final exact (`restoreAll`) à la fin, à l'interruption ou en cas d'erreur tant que la parcelle existe. `isPlaying`, `cancelPlot(data, restore)` (appelé par `ConstructionService.releasePlot` à la destruction de la parcelle). |
| **ConstructionService.luau** | Achats des boutons physiques côté serveur, branché par `StartupService` (et `TycoonServer` pour `init({ refreshSite })`). `onConstructionTriggered` / `onEmployeeTriggered` : gardes `checkInteraction` (propriétaire, parcelle `startup`, non legacy, distance `CONSTRUCTION_INTERACT_DISTANCE`, anti-spam `CONSTRUCTION_ACTION_COOLDOWN`), règles `ConstructionRules`, construction réelle via `ConstructionBuilder` (ou PNJ du Chef via `EmployeeService`) d'abord, puis, sans céder le pas : débit du prix serveur, possession, `StartupRules.reconcile` (récompense unique), HUD, panneau et notification `RetentionNotice` (`build` / `contract`), suivis de la sauvegarde immédiate (`SaveService.savePlayerNow`). Depuis la PR4, le modèle final est construit par `buildModel` (détaché), son animation est préparée par `ConstructionAnimator.prepare` avant la pose, puis la possession, les contrats et la récompense sont validés et la sauvegarde immédiate est terminée avant `ConstructionAnimator.start` (animation visuelle non bloquante) : une animation interrompue ou en échec ne retire jamais la construction payée. `ensureOwned` reconstruit à la reconnexion les constructions possédées absentes de la parcelle sans doublon, directement dans leur état final et sans rejouer d'animation ; `ensureBuilt` est idempotent (un élément déjà présent n'est jamais recréé). `releasePlot` arrête les animations d'une parcelle condamnée (appelé par `PlotService.destroyPlotRuntime`). Ne donne jamais le Chef en dehors de `open_service` et ne propose aucune construction optionnelle pendant le chantier. |
| **StartupRules.luau** | Module serveur pur (aucun require, aucune API Roblox, testé avec Lune) : règles des contrats de lancement à partir de `Config.Startup.LIST` passé en argument. `getActive`, `requirementsMet`, `getFreeConstruction` (fondation offerte seulement pendant `first_stone`), `getFreeEmployee` (Chef niveau 1 offert seulement pendant `open_service`, jamais si déjà recruté), `touchSpot` (contrat actif, index valides, une seule fois chacun, ordre libre, complétion au dernier repère), `reconcile` (valide les contrats de tête dans l'ordre, répare un état interrompu, marque `legacy` sans récompense, ne récompense jamais deux fois), `getProgress`, `formatGuide` (« Chef offert »), `isWaiting`, `copyState` (copie propre de l'état). |
| **StartupService.luau** | Orchestration serveur du chantier : à l'arrivée, réconciliation des contrats déjà satisfaits (`onPlayerLoaded`) ; sur une parcelle `startup`, préparation et rafraîchissement du chantier (`attachSite`, `refreshSite`), reconstruction des constructions possédées (`ConstructionService.ensureOwned`), branchement des invitations des repères (validation serveur : propriétaire, parcelle `startup`, distance `STARTUP_INTERACT_DISTANCE`, anti-spam `STARTUP_ACTION_COOLDOWN`, règles `StartupRules`) et des invitations des boutons de construction et du poste du Chef (déléguées à `ConstructionService`). L'état, l'argent et l'affichage changent dans le même bloc synchrone, puis sauvegarde immédiate à la validation d'un contrat, différée après un repère seul (1,5 s, relâchée au départ par `releasePlayer`). |
| **PlayerStore.luau** | Charge, valide, migre les fiches vers la version 7 et sauvegarde la progression, les reçus d'achat, la rétention (`daily`, `quests`), les statistiques, les avis, le prestige et les champs de la refonte avec DataStoreService : clé unique `Player_<UserId>`, verrou de session, `UpdateAsync` uniquement. Migration v1-v6 en trois temps : pose du verrou seule, puis `SaveMigration.migrateLegacy` (sauvegarde de secours `Player_<UserId>_v6_backup` jamais écrasée et vérifiée par empreinte, écriture `data` + `v7` sous verrou ; motifs d'échec `backup`, `datastore`). Refuse les fiches futures (`schema`). Sauvegardes ordonnées, budget DataStore vérifié avant l'auto-save (180 s) et sauvegarde `BindToClose`. |
| **MonetizationService.luau** | Gère `ProcessReceipt` idempotent pour les Developer Products, les Gamepasses et le Rush Hour. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur (carte adaptative, badge d'argent, boutons de 52 px, panneau de la boutique, barre du bas, panneaux `RetentionPanel`, `LeaderboardPanel` et `ReviewPanel`). |
| **Hud.client.luau** | Point d'entrée léger : initialise les contrôleurs (dont la boutique), affiche les données du serveur, transmet les demandes d'amélioration et écoute `SaleCompleted` et `EventNotice`. |
| **Controllers/EffectsController.luau** | Textes flottants 3D, particules (sortie du four, encaissement), flash et rebond des boutons ; nettoyage avec `Debris`. |
| **Controllers/NpcController.luau** | PNJ côté client : désactive les états `Humanoid` inutiles sur les PNJ ajoutés dans `Workspace.Plots` (non répliqué par le serveur) et anime localement les membres (`Motor6D.C0`) des PNJ à moins de 90 studs de la caméra, à partir des attributs `Anim` et `AnimSeed` posés par le serveur. |
| **Controllers/AudioController.luau** | Sons centralisés (clic, caisse, ding du four, achat, erreur) ; identifiants et volumes regroupés dans `SOUNDS`. |
| **Controllers/NotificationController.luau** | Bannières (toasts) empilées en haut de l'écran, avec fondu et durée de vie automatique ; pool de bannières réutilisées (nœuds créés une fois) et nettoyage à la destruction du conteneur ; alertes dédiées `showQuestComplete` (quête terminée) et `showDailyRewardAvailable` (récompense quotidienne disponible). |
| **Controllers/OnboardingController.luau** | Guide visuel : `Beam` entre le joueur et le prochain objectif, balise, consigne et contour du bouton abordable. |
| **Controllers/OvenFlameController.luau** | Flammes des fours côté client : suit les `PointLight` `FireLight` de `Workspace.Plots` (parcelles existantes, nouvelles, Prestige, streaming) et fait varier localement `Brightness` entre 88 % et 112 % de l'attribut `BaseBrightness` toutes les 0,14 s ; une seule boucle centralisée, lancée à la première flamme suivie et arrêtée dès qu'il n'en reste plus. |
| **Controllers/ShopController.luau** | Boutique du HUD : recettes à débloquer, employés à recruter/améliorer, améliorations du restaurant ; envoie `RequestUnlock`/`RequestUpgrade` et annonce les achats. |
| **Controllers/RetentionController.luau** | Panneaux « Quêtes & récompenses » (récompense quotidienne, boosts actifs, 3 quêtes, réputation), « Classement » et « Laisser un avis » (1 à 5 étoiles) ; envoie `ClaimDailyReward`, `ClaimQuestReward`, `SubmitReview`, `RequestRetentionState` et déclenche les alertes de `NotificationController`. |
| **Controllers/PrestigeController.luau** | Panneau « ★ Prestige · Nouvelle franchise » : prérequis, confirmation en deux temps (un seul `task.delay` d'annulation), perks et envoi de `RequestPrestige`/`RequestPrestigePerk` ; la célébration est déléguée à `PrestigeCelebrationView`. |
| **Controllers/PrestigeCelebrationView.luau** | Célébration plein écran du Prestige : voile, bannière et 5 lignes créés une seule fois par HUD puis réutilisés ; effets 3D, flash et sons. |
| **Controllers/UiFactory.luau** | Fabriques d'éléments partagées pour les panneaux construits en code (titres, lignes, boutons). |
| **World.model.json** | Contient l'environnement et le point d'apparition du monde. |

Le décor d'une parcelle est découpé en modules dans `src/ServerScriptService/PlotBuilder/`, et le décor architectural en sous-modules dans `PlotBuilder/Decor/`. Le serveur continue d'appeler les mêmes fonctions de `PlotBuilder` ; seul le rangement interne change, sans effet sur le rendu ni sur le gameplay.

---

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur (attributs `OvenLevel`, `CounterLevel`, `DisplayLevel`, `OvenSpeedLevel`, `TerraceLevel`, `TipsLevel`, `Employee_chef`, `Employee_serveur`, `Recipe_<id>`, `ReadyPizzas`, `PendingOrders`, `VipOrders`, `Cooking`, `SaveFailed`, et pour le chantier `StartupActive`, `StartupStep`, `StartupTotal`, `StartupContract`, `StartupTitle`, `StartupText`).
- Affiche les informations dans le HUD et la boutique, et déclenche les effets (textes 3D, particules, sons, bannières, guide visuel) à partir de ces valeurs.
- Envoie une simple demande lorsqu'un joueur clique sur un bouton d'amélioration (`RequestUpgrade`) ou de la boutique (`RequestUnlock`).
- Reçoit `SaleCompleted` (message serveur → client réservé au propriétaire) pour afficher le montant gagné, le pourboire, le libellé de bonus (« Service éclair », « Pizza chaude », « Critique conquis ×3 »…) et les particules à l'endroit du client ; ce message ne modifie jamais l'argent et le client ne renvoie aucune donnée de paiement.
- Reçoit `EventNotice` (serveur → clients) pour afficher les bannières des événements (Rush du Midi, Heure VIP, Critique Gastronomique) et le compte à rebours de l'événement en cours.
- Envoie `ClaimDailyReward` (sans argument) et `ClaimQuestReward` (identifiant de quête) pour réclamer les récompenses de rétention, `SubmitReview` (nombre d'étoiles de 1 à 5) pour noter la pizzeria visitée, et `RequestRetentionState` (sans argument, limité à une demande par seconde) pour recevoir l'état complet à son arrivée.
- Reçoit `RetentionUpdate` et `RetentionNotice` (rétention et avis reçus), `ReviewState` (pizzeria visitée et droit de noter) et `LeaderboardUpdate` (classement du serveur, renvoyé quand il change et à la demande via `RequestRetentionState`).

**Réseau : effets éphémères en `UnreliableRemoteEvent`.** Trois messages serveur → client ne transportent que des effets visuels ou sonores, sans aucune donnée d'état : `SaleCompleted` (montant, prix, pourboire, VIP, position, libellé de bonus : moins de 120 octets), `EventNotice` (type, titre, message, durée : moins de 250 octets) et `RetentionNotice` (type, titre, message : moins de 450 octets). Ils utilisent `UnreliableRemoteEvent` : une perte de paquet enlève seulement un texte flottant, une bannière ou un son, jamais de l'argent ni un événement (l'argent passe par `leaderstats`, les événements et les récompenses restent décidés côté serveur). Tous les autres remotes (achats, Prestige, état de rétention et d'avis, classement) restent des `RemoteEvent` fiables.

Pour `RequestUpgrade`, le serveur vérifie que le joueur possède une parcelle, que l'argument est un identifiant connu (`"oven"`, `"counter"`, `"display"`, `"ovenSpeed"`, `"terrace"` ou `"tips"`), que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Pour `RequestUnlock`, il vérifie deux chaînes (`"recipe"` ou `"employee"`, puis un identifiant connu de `Config.Recipes` ou `Config.Employees`), que la recette n'est pas déjà débloquée, que l'employé n'est pas au niveau maximal, et que l'argent suffit ; le prix est toujours recalculé côté serveur. Des délais anti-spam limitent également les demandes répétées. Sur une parcelle `startup` (chantier), ces demandes sont refusées côté serveur : aucune amélioration de l'ancien jeu, aucune recette et aucun employé n'est achetable avant le four (le HUD affiche « Termine d'abord le chantier de ta pizzeria. »).

Pour le chantier de départ, le client n'envoie aucune progression : seules les `ProximityPrompt.Triggered` des repères et de la fondation sont écoutées côté serveur. Chaque déclenchement est revérifié dans `StartupService` : le déclencheur doit être le propriétaire de cette parcelle (`GameState.plotsByPlayer[who] == data`), la parcelle doit être `startup`, la distance est mesurée sur la position serveur (`STARTUP_INTERACT_DISTANCE`) avec un délai anti-spam (`STARTUP_ACTION_COOLDOWN`), et seules les règles pures `StartupRules` décident du résultat : seul le contrat actif accepte un repère valide, une seule fois chacun, dans n'importe quel ordre ; la fondation offerte n'est construite que pendant `first_stone`. L'état du contrat, l'argent et l'affichage sont modifiés sans céder le pas, puis sauvegardés immédiatement : un double déclenchement, une autre parcelle ou un joueur éloigné ne peut ni valider un contrat ni verser deux fois une récompense. Un ancien joueur (`startup.legacy`) n'a aucun contrat à rejouer et ne reçoit jamais de récompense de chantier. Le Prestige de l'ancien jeu est refusé sur une parcelle `startup`.

**Construction progressive (PR4).** Après l'achat d'une construction du chantier, le serveur construit le modèle final, en masque toutes les pièces avant de le poser sur la parcelle (aucun flash du bâtiment complet), puis `ConstructionAnimator` révèle les pièces étape par étape selon le plan pur de `ConstructionProgression` (2 à 3 étapes, 0,25 à 0,35 s de fondu par étape, moins de 1,2 s au total, `MAX_TOTAL_DURATION = 2` s). L'animation tourne dans une tâche serveur par construction, uniquement sur la parcelle de l'acheteur ; elle n'écrit aucune donnée, ne déplace aucun personnage et ne bloque jamais le joueur. La possession, les contrats et la récompense sont modifiés dans le même bloc synchrone que l'achat ; la sauvegarde immédiate (`saveNow`) est terminée avant le démarrage de l'animation : si l'animation est interrompue (déconnexion, arrêt du serveur, rafraîchissement, erreur de rendu), la construction reste acquise et l'état final exact des pièces est réappliqué tant que la parcelle existe. Un seul déroulé peut exister par parcelle et construction (aucun doublon sur une interaction répétée ou un rafraîchissement). `PlotService.destroyPlotRuntime` appelle `ConstructionService.releasePlot` avant de détruire le modèle pour arrêter les tâches et annuler les fondus. À la reconnexion, `ensureOwned` reconstruit directement l'état final sans rejouer d'animation. Aucun nouvel enregistrement client, aucun script client et aucun champ sauvegardé ne sont ajoutés (schéma v7, `v7.schema = 1` inchangés).

Pour la rétention, `RetentionService` revérifie tout : `ClaimDailyReward` ignore ses arguments, vérifie le jour UTC (`os.time()`) et refuse une deuxième réclamation le même jour ; `ClaimQuestReward` exige une chaîne courte correspondant à l'une des 3 quêtes du jour, terminée (`progress >= target`) et pas encore réclamée. Les montants et les boosts viennent uniquement de `Config` et `ServerConfig`. Pour les avis, `ReviewService` revérifie la position serveur (le joueur doit être dans la parcelle d'un autre joueur, pas la sienne), n'accepte qu'un entier de 1 à 5, applique un délai de 0,5 s et un seul avis par couple visiteur/pizzeria toutes les 10 minutes (historique sauvegardé). `LeaderboardService` ne reçoit que des paiements et des avis déjà validés par le serveur ; le classement et le panneau du Workspace sont calculés côté serveur, mis en cache, et envoyés aux clients seulement quand ils changent.

`EmployeeService` ne modifie jamais l'argent : le Chef et le Serveur passent par les rappels fournis par `TycoonServer` (mêmes validations et mêmes calculs que pour le joueur, avec le même four et le même présentoir). `EventService` ne fait que fournir le multiplicateur de pourboire courant, le multiplicateur d'intervalle entre clients et la chance VIP, et demander l'apparition d'un Critique ; le paiement ×3 et les +5 ★ sont décidés par `TycoonServer` au moment du service selon la patience restante.

Pour le service client, toutes les validations sont faites dans `TycoonServer.server.luau` : propriétaire de la parcelle, distance réelle entre le personnage (position serveur) et le four ou le client, état de cuisson (une seule cuisson, place sur le présentoir, commande en attente), pizza tenue en main correspondant exactement au numéro et à la commande du client, délais anti-spam. Le prix et le pourboire sont calculés côté serveur au moment du service, retenus, puis versés à la fin du repas par `addMoney`. `CustomerService` ne gère que les PNJ et ne touche jamais à l'argent.

**Optimisation des PNJ (clients et employés).** `CustomerService` et `EmployeeService` tournent chacun sur une seule boucle centrale à 10 Hz : chaque client (ou chaque rôle d'employé) est mis à jour un tic sur deux, avec étalement entre PNJ et entre sessions, et aucun fil n'est créé par PNJ. Côté clients, les modèles (corps, BillboardGui, pizza en main) et les invitations « Servir » sont poolés par session et réutilisés d'une visite à l'autre ; les trajets communs sont calculés une fois et mis en cache ; la barre de patience n'est répliquée que par paliers. Les `HumanoidStateType` inutiles (saut, escalade, natation, ragdoll, chute, relèvement, assise, plateforme, strafe sans physique) sont désactivés sur le serveur et rappliqués côté client par `Controllers/NpcController.luau`, car `SetStateEnabled` ne se réplique pas. Les animations de membres sont dessinées côté client, uniquement pour les PNJ à moins de 90 studs de la caméra, à partir des attributs `Anim` et `AnimSeed` : le serveur ne réplique plus les `Motor6D.C0`. Aucun `PathfindingService` n'est nécessaire : la parcelle est un décor fixe avec des points de passage connus (un blocage est géré par un délai : le Serveur est replacé à destination, un client bloqué abandonne). Les PNJ partagent le groupe de collision `Customers` (aucune collision entre eux ni avec les joueurs) ; leurs pièces sont des blocs, donc déjà en collision « boîte ». Toutes les références, invitations et connexions sont libérées au départ du joueur et au reset de Prestige.

**Optimisation des flammes du four.** Le serveur ne réplique plus le vacillement : il ne fixe que la luminosité de base du palier (`FireLight.Brightness`, `Range` et attribut `BaseBrightness`). Côté client, `Controllers/OvenFlameController.luau` suit les `FireLight` de `Workspace.Plots` (parcelles existantes, nouvelles, reconstruction après Prestige, streaming) et applique localement la même variation que l'ancienne boucle serveur (88 % à 112 % de la base, toutes les 0,14 s). Une seule boucle centralisée par client, sans allocation par tic, démarre à la première flamme suivie et s'arrête dès qu'il n'en reste plus ; aucune écriture n'a lieu sur un four détruit ou retiré. En serveur plein (6 parcelles), environ 43 écritures de propriété répliquées par seconde sont ainsi supprimées.

Les Developer Products passent par `MarketplaceService.ProcessReceipt`. Le reçu est enregistré dans la fiche et sauvegardé avant que l'achat soit confirmé à Roblox ; un reçu déjà traité n'accorde pas le produit une seconde fois. Les multiplicateurs des Gamepasses sont appliqués par le serveur aux revenus et à la cuisson. Remplacez les IDs placeholder `0` de `ServerConfig.GAMEPASSES` et `ServerConfig.DEVELOPER_PRODUCTS` par les IDs réels avant d'activer les achats.

**Cumul avec le Prestige.** Les revenus sont multipliés par `Config.getPrestigeRevenueMultiplier(rebirths)` puis par `MonetizationService.getCashMultiplier` (Gamepasses × Rush Hour) dans `OvenService` ; le temps de cuisson multiplie de la même façon les Gamepasses, le Rush Hour, le boost quotidien et le perk « Four de maître ». `performPrestige` ne réinitialise que la pizzeria (cash, améliorations, recettes, employés) : le cache `ownedByPlayer` de `MonetizationService` et le Rush Hour en cours ne sont jamais touchés, donc un Rebirth n'écrase ni les Gamepasses ni les boosts. Les packs de cash des Developer Products sont ajoutés tels quels (sans multiplicateur) et sauvegardés immédiatement.

**Optimisation de l'interface et des effets.** `EventService` ne tourne que sur trois boucles `task.spawn` à attentes longues (60 à 220 s selon l'événement) ; il n'envoie que 2 messages par événement (`FireAllClients` au début et à la fin) et un seul `FireClient` pour le Critique Gastronomique. Tous les tweens, pop-ups et effets sont dessinés côté client à partir de payloads légers. `NotificationController` réutilise un pool de bannières (les nœuds Frame, UIStroke, UIPadding, TextLabel et UIScale sont créés une seule fois) au lieu de les recréer à chaque toast ; `PrestigeCelebrationView` crée le voile et la bannière une seule fois par HUD, annule la célébration précédente si un nouveau Prestige arrive, et déconnecte la connexion `Destroying` du HUD quand celui-ci est détruit. Les panneaux (`ShopController`, `RetentionController`, `PrestigeController`, `UiFactory`) sont construits une seule fois puis mis à jour sur place. Les deux anciennes boucles permanentes ont été supprimées : l'annulation de la confirmation de Prestige est un seul `task.delay` programmé à l'armement, et le compte à rebours d'avis ne tourne que lorsque le panneau d'avis est ouvert. `HudGui.model.json` ne contient **aucune image ni icône** (`ImageLabel`, `ImageButton`, `Texture` et `rbxassetid://` absents de l'UI ; seuls les sons d'`AudioController` utilisent des identifiants audio) : il n'y a donc aucune texture à réduire ou à regrouper en sprite sheet.

**Ville vivante (PR #34).** La ville est purement décorative et indépendante des parcelles, des pizzerias et des sauvegardes. Le serveur construit les véhicules, les piétons et les intérieurs des trois bâtiments sud, puis publie des attributs et des époques (`Workspace.CityTrafficEpoch`, `Workspace.CityPedestrianEpoch`, `Workspace.CityCycleEpoch`) ; le client anime localement les véhicules et les piétons à partir de `Workspace:GetServerTimeNow()` et des règles pures partagées (`TrafficRules`, `PedestrianRules`), sans réplication de `CFrame`, sans RemoteEvent et sans script par PNJ. Le cycle jour/nuit est décidé par le serveur : il écrit `Lighting` et `Atmosphere`, donc répliqués à tous les joueurs, allume les 16 lampadaires existants et règle les lumières intérieures des bâtiments. Les véhicules et les piétons n'ont ni collision ni requête physique et ne peuvent pas traverser une parcelle (validé par les règles et les tests). Aucun champ de sauvegarde n'est ajouté : le schéma v7 reste inchangé.

**Réglages partagés et réglages serveur.** `ReplicatedStorage.Shared.Config` est un dossier de modules thématiques (`Economy`, `Employees`, `Customers`, `PlotLayout`, `Prestige`, `Retention`, `Reviews`, `Ui`, `Constructions`, `Startup`, `CityConfig`) dont `init.luau` ré-exporte l'API publique sous le nom `Config` : seuls les prix, coûts, recettes, bonus et textes utiles à l'affichage sont envoyés au client. Tout ce qui ne sert qu'au serveur (événements et leurs probabilités, monétisation, ambiance et ses formules, quêtes, rupture de série quotidienne, apparition des clients, seuils anti-triche, paramètres et formules d'avis, de réputation et de classement) est rangé dans `ServerStorage.ServerConfig` : le client ne les télécharge pas et ne peut pas les lire. Les serveurs qui en ont besoin font `require(ServerStorage:WaitForChild("ServerConfig"))`.

Cette séparation évite de faire confiance au client pour les opérations qui influencent la progression ou l'économie du jeu.
