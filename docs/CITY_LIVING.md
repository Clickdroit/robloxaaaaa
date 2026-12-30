# 🏙️ Ville vivante : circulation, piétons, bâtiments accessibles et cycle jour/nuit

Cette page décrit la PR #34 : la ville décorative autour des parcelles devient vivante. Elle ajoute des véhicules qui circulent, des piétons qui marchent sur les trottoirs, trois bâtiments de la rangée sud que l'on peut visiter à pied, et un cycle jour/nuit synchronisé pour tous les joueurs.

La ville vivante est **purement décorative**. Elle ne touche ni aux 8 parcelles, ni à la sélection des terrains, ni à l'économie, ni aux sauvegardes (schéma v7 inchangé), ni aux PNJ clients et employés des pizzerias. Aucun système de météo, aucune conduite de véhicule par le joueur, aucune coopération et aucune IA de vie quotidienne ne sont ajoutés. `World.model.json` n'est pas modifié.

---

## Principes

- **Le serveur décide, le client anime.** Le serveur crée les véhicules, les piétons et les intérieurs, puis publie des attributs et les époques partagées `Workspace.CityTrafficEpoch`, `Workspace.CityPedestrianEpoch` et `Workspace.CityCycleEpoch`. Le client calcule les positions localement à partir de `Workspace:GetServerTimeNow()` et des règles pures partagées. Aucun `CFrame` de véhicule ou de PNJ n'est répliqué.
- **Aucun nouvel échange réseau.** Pas de `RemoteEvent` ajouté : la synchronisation passe par les attributs répliqués et les époques.
- **Aucun script par PNJ, aucune boucle serveur pour les déplacements.** Le client utilise une seule boucle `Heartbeat` pour tous les véhicules et tous les piétons. Aucun `PathfindingService` n'est utilisé : les trajets sont fixes et connus.
- **Règles pures testables hors Studio.** `TrafficRules`, `PedestrianRules`, `DayNightRules` et `BuildingRules` ne dépendent d'aucune API Roblox. Les services et le contrôleur les appellent ; les tests Lune vérifient ces mêmes modules.
- **Aucune collision avec le jeu.** Les pièces des véhicules et des piétons sont ancrées, sans collision, sans requête physique et sans ombre portée : elles n'influencent ni les joueurs, ni les parcelles.

---

## A. Circulation

### Itinéraires

Les véhicules suivent les chaussées réelles de `World.model.json` (avenue principale, boulevard sud, rocade nord, rues transversales, rocades latérales). Trois itinéraires sont définis dans `Config.City.Traffic.routes` :

| Itinéraire | Type | Véhicules | Vitesse | Trajet |
| --- | --- | --- | --- | --- |
| `perimeter` | boucle | 3 | 22 studs/s | Rocade extérieure : boulevard sud → rocade est → rocade nord → rocade ouest |
| `center` | boucle | 2 | 18 studs/s | Boulevard intérieur : avenue principale → rue est → boulevard sud → rue ouest |
| `express` | ligne ouverte | 2 | 20 studs/s | Voie ouest de l'avenue principale, d'est en ouest, puis réapparition après 8 s |

Total : 7 véhicules pour un plafond de `maxVehicles = 8`. Les virages des boucles sont arrondis par une courbe de Bézier quadratique (`TrafficRules.buildPath`, rayon `cornerRadius = 4`).

### Règles vérifiées

`TrafficRules.validateRoute` refuse un itinéraire si :

- un point de passage est hors chaussée ;
- un virage sort d'une chaussée, d'un carrefour ou entre dans une parcelle ;
- un segment traverse une parcelle (emprise 32 × 32 et marges d'extension) ;
- une vitesse déclarée est nulle ou négative, ou un nombre de véhicules déclaré est inférieur à 1 ;
- une boucle a moins de trois points.

`TrafficRules.planVehicles` limite le nombre total de véhicules à `maxVehicles` et écarte tout véhicule trop proche du précédent sur le même itinéraire (`minGap = 36` studs). Le décalage de départ (`StartOffset`) est exprimé en **secondes** : pour un itinéraire de durée totale `total` et `count` véhicules, le véhicule `i` part à `(i - 1) × (total / count)`.

### Synchronisation serveur → client

1. `TrafficService.init` valide les itinéraires, répartit les véhicules, construit les modèles (`CityModels.buildVehicle`) dans `Workspace.City.Traffic` et pose les attributs `RouteId`, `StartOffset` et `VehicleSpeed`.
2. Le serveur publie `Workspace.CityTrafficEpoch = Workspace:GetServerTimeNow()` et `Workspace.CityVehicleCount`.
3. `CityController` calcule pour chaque véhicule la distance parcourue depuis l'époque (`TrafficRules.getVehicleState`), la position et le cap, avec un lissage du cap (`smoothHeading`) pour éviter les sauts dans les virages.
4. En bout de ligne ouverte (`express`), le véhicule réapparaît après `respawnDelay` secondes ; un fondu d'apparition et de disparition (`fadeDistance = 10`) masque le saut.
5. Les véhicules supprimés sont retirés du suivi client (`pruneTracked`). Tous les joueurs voient exactement la même scène au même instant.

---

## B. Piétons

### Itinéraires

Dix itinéraires en boucle sont définis dans `Config.City.Pedestrians.routes`, un par piéton (plafond `maxPedestrians = 12`, vitesse `walkSpeed = 5.5` studs/s) :

- `plaza_ring` : tour de la place centrale ;
- `row1_front_west`, `row1_front_center`, `row1_front_east` : trottoirs avant de la rangée 1 ;
- `row2_front_west`, `row2_front_center`, `row2_front_east` : trottoirs avant de la rangée 2 ;
- `row2_back_center` : trottoir arrière de la rangée 2 ;
- `shops_promenade`, `shops_west` : trottoir sud devant les bâtiments accessibles.

Chaque point de passage peut porter un temps d'arrêt (`wait`, borné par `maxWaitSeconds = 6`) : les piétons s'arrêtent devant les terrains, la vitrine MERCATO, l'accueil TOUR HORIZON et le hall LES JARDINS.

### Règles vérifiées

`PedestrianRules.validateRoute` refuse un itinéraire si :

- un point de passage ou le corps du piéton (`bodyHalf = 1.05`) sort des zones marchables (trottoirs, place, traversées piétonnes) ;
- le corps entre dans un obstacle fixe (bancs, arbres, lampadaires) ou dans une parcelle ;
- un temps d'arrêt est négatif ou dépasse `maxWaitSeconds` ;
- une boucle a moins de trois points, ou une vitesse déclarée est nulle ou négative.

`PedestrianRules.planPedestrians` répartit les piétons dans la limite du plafond et pose `RouteId`, `StartFraction` et `Seed` sur chaque modèle construit dans `Workspace.City.Pedestrians`.

### Synchronisation entre joueurs

`PedestrianService.init` publie `Workspace.CityPedestrianEpoch = Workspace:GetServerTimeNow()`. Quand `CityController` enregistre un piéton, il ajoute le temps écoulé depuis cette époque (`PedestrianRules.getSharedElapsed`) au déphasage `StartFraction`. Tous les joueurs voient donc les piétons au même endroit au même instant, y compris un joueur qui rejoint en cours de partie.

### Blocages et nettoyage

- **Anti-téléportation** : le pas de temps client est borné par `maxStepSeconds = 0.5` ; un `dt` invalide (négatif, nul, `NaN`, `infini`) est ignoré.
- **Retour d'onglet** : un grand `dt` est borné, pas appliqué d'un coup. Le piéton reprend sa marche sans sauter.
- **Réparation** : `stepWalker` compte les réparations (`recoveries`) et remet le piéton au début de son cycle si le temps écoulé ou la pose devient invalide (`NaN`) ; il ne reste jamais bloqué.
- **Nettoyage** : `pruneWalkers` retire du suivi client les piétons dont le modèle a été supprimé. Côté serveur, `PedestrianService.destroyPedestrian` et `destroyAll` retirent proprement modèles et connexions.
- **Animation** : les bras et les jambes sont animés localement par `CityController` à partir de la position dans le cycle (aucune réplication de `Motor6D`).

---

## C. Bâtiments accessibles

Trois bâtiments décoratifs de la rangée sud deviennent explorables à pied, sans téléportation :

| Bâtiment | Modèle | Partie retirée | Emprise (x × z) | Porte | Intérieur |
| --- | --- | --- | --- | --- | --- |
| **MERCATO** (épicerie de quartier) | `Res_S3` (`GroundFloor`) | bloc du rez-de-chaussée | x = -26, 38 × 30, façade avant z = 111 | x = -26, z = 111 | Rayonnages, comptoir, caisse, vitrine, paniers |
| **TOUR HORIZON** (bureaux, accueil) | `Tower_S4` (`Lobby`) | hall du rez-de-chaussée | x = 26, 40 × 34, façade avant z = 111 | x = 26, z = 111 | Hall d'accueil, banque d'ascenseurs, salle d'attente |
| **LES JARDINS** (résidence, hall) | `Res_S5` (`GroundFloor`) | bloc du rez-de-chaussée | x = 78, 38 × 30, façade avant z = 111 | x = 78, z = 111 | Hall d'entrée, boîtes aux lettres, ascenseur, escalier et palier |

### Accès et barrière sud

- La barrière invisible existante `World.PerimeterBarriers.SouthBarrier` (x de -160 à 160, z de 102 à 110, hauteur 120) est **découpée à l'exécution** en quatre segments principaux qui laissent trois ouvertures de 12 studs : x de -32 à -20, de 20 à 32 et de 72 à 84. Les segments sont des clones de la barrière d'origine.
- Trois linteaux invisibles (`SouthBarrier_Upper_*`, y de 9 à 120) ferment le haut des passages : le joueur ne peut pas sauter par-dessus la barrière ni sortir de la carte.
- Chaque bâtiment reçoit un **passage couvert** de 12 studs de large (z de 101,5 à 111,2, hauteur 9) entre le trottoir sud et la porte, avec façade vitrée et porte ouverte.
- Points de repère : entrée sur le trottoir à z = 100, point de sortie à z = 94,5, porte à z = 111, apparition intérieure à z = 114,5.

### Règles vérifiées

Les tests vérifient que chaque bâtiment (modèle et partie à retirer) existe dans `World.model.json`. `BuildingRules.validateBuilding` et `validateConfig` vérifient que :

- l'entrée est sur le trottoir sud, avant le passage (`entry.z <= passage.minZ`), et le passage rejoint bien la façade (`passage.maxZ >= frontZ`) ;
- la porte est dans le passage, et l'intérieur reste dans l'emprise du bâtiment ;
- le bâtiment, le passage et l'intérieur ne chevauchent aucune parcelle ni ses marges d'extension (`plotMargin = 2` en plus des buffers de 24 × 26) ;
- les ouvertures de la barrière sont étanches : segments principaux et linteaux couvrent toute la barrière sauf les trois passages, sans trou ni recouvrement.

### Éclairage intérieur

Chaque bâtiment reçoit deux `PointLight` suspendus. `BuildingInteriorService` s'enregistre auprès de `DayNightService.registerConsumer` : l'intensité suit `interiorLevel` (tamisée le jour, vive le soir et la nuit). `BuildingInteriorService.destroyAll` retire les intérieurs créés sans toucher aux bâtiments d'origine.

---

## D. Cycle jour/nuit

- **Durée** : 15 minutes par cycle, soit 10 minutes de jour (600 s) et 5 minutes de nuit (300 s). Une journée de jeu accélérée complète tient dans ce cycle.
- **Périodes** : matin (0 à 120 s), journée (120 à 360 s), soir (360 à 600 s), nuit (600 à 900 s).
- **Images clés** : sept images clés dans `Config.City.DayNight.keyframes` décrivent l'éclairage complet : heure (`clockTime`), luminosité, `Ambient`, `OutdoorAmbient`, `ColorShift_Top` et `ColorShift_Bottom`, `Atmosphere` (densité, offset, couleur, dégradé, éclat, brume), `lampLevel`, `interiorLevel` et `nightFactor`. La dernière image (t = 900) est identique à la première : la boucle est continue, sans saut. L'heure brute dépasse 24 en fin de nuit et revient à 6 modulo 24 au lever du jour.
- **Interpolation** : `DayNightRules.getState` interpole linéairement entre deux images clés. Les transitions sont progressives (pas de passage brutal jour → nuit).
- **Autorité serveur** : `DayNightService` tourne toutes les 0,5 s, calcule l'état à partir de l'époque `Workspace.CityCycleEpoch` et écrit toutes les valeurs sur `Lighting` et son `Atmosphere`. Ces propriétés sont répliquées par Roblox à tous les joueurs : un joueur qui rejoint en pleine nuit voit directement la nuit, sans attendre.
- **Attributs** : `Workspace.CityCycleEpoch`, `CityCycleDuration`, `CityPeriod`, `CityClockTime`, `CityNightFactor`, `CityLampLevel`, `CityInteriorLevel`, `CityWeatherActive`. Chaque joueur reçoit aussi `CityPeriod`, `CityClockTime`, `CityNightFactor` et `CityLampLevel` à son arrivée (`DayNightService.syncPlayer`), pour un affichage ou un effet local sans attendre le tick suivant.
- **Lampadaires** : les 16 lampadaires existants de `World.StreetFurniture` (`StreetLight_*`, `PointLight` enfant) suivent `lampLevel` : allumés le soir et la nuit (`isLampOn`), éteints le jour. Aucune source de lumière n'est créée pour les lampadaires.
- **Intérieurs** : `interiorLevel` varie de 0,25 le jour à 1 la nuit (0,95 à minuit) ; les consommateurs enregistrés (bâtiments accessibles) reçoivent chaque changement d'état.
- **Météo (préparation seulement)** : `DayNightService.setWeatherModifier` et `clearWeatherModifier`, `DayNightRules.sanitizeWeatherModifier` et `applyWeatherModifier`, et les bornes `Config.City.DayNight.weather` préparent un futur système de météo. Un modificateur est borné (luminosité, ambiance, atmosphère, `lampBoost`) et ne change **ni l'heure ni la période**. Aucune météo n'est active (`weather.enabled = false`, attribut `CityWeatherActive = false`).

---

## E. Architecture

| Fichier | Rôle |
| --- | --- |
| `src/ReplicatedStorage/Shared/Config/CityConfig.luau` | Paramètres partagés (module pur) : parcelles et limites, chaussées, carrefours, itinéraires de circulation, zones marchables, obstacles et itinéraires des piétons, images clés du cycle, bâtiments et barrière sud, bornes météo. Ré-exporté sous `Config.City`. |
| `src/ReplicatedStorage/Shared/City/TrafficRules.luau` | Règles pures de la circulation : trajectoires, position déterministe, plan de véhicules, validation, cap lissé, nettoyage. |
| `src/ReplicatedStorage/Shared/City/PedestrianRules.luau` | Règles pures des piétons : horaire avec arrêts, pose, avancement anti-blocage, validation, peuplement, nettoyage. |
| `src/ReplicatedStorage/Shared/City/DayNightRules.luau` | Règles pures du cycle : état interpolé, période, heure, seuils des lampadaires et des intérieurs, signature, modificateur météo borné. |
| `src/ReplicatedStorage/Shared/City/BuildingRules.luau` | Règles pures des bâtiments : emprises, ouvertures et segments de barrière, emprises des parcelles, validations. |
| `src/ServerScriptService/City/CityModels.luau` | Modèles décoratifs : berlines et piétons R6 fins. |
| `src/ServerScriptService/City/TrafficService.luau` | Création des véhicules, attributs et époque `Workspace.CityTrafficEpoch`. |
| `src/ServerScriptService/City/PedestrianService.luau` | Création des piétons, attributs, registre et nettoyage. |
| `src/ServerScriptService/City/DayNightService.luau` | Horloge et éclairage serveur, lampadaires, consommateurs, extension météo. |
| `src/ServerScriptService/City/BuildingInteriorService.luau` | Barrière sud découpée, façades, passages et intérieurs meublés et éclairés des trois bâtiments. |
| `src/StarterPlayerScripts/Controllers/CityController.luau` | Animation locale des véhicules et des piétons (une seule boucle `Heartbeat`). |
| `tests/city_living_spec.luau` | 19 tests Lune de la ville vivante. |

### Branchements

- `Config/init.luau` ré-exporte `Config.City = require(Config.CityConfig)`.
- `TycoonServer.server.luau` initialise `DayNightService`, `BuildingInteriorService`, `TrafficService` et `PedestrianService` après `PlotService.init()`, dans cet ordre (les intérieurs s'enregistrent auprès du cycle jour/nuit).
- `Hud.client.luau` appelle `CityController.init()`.
- `default.project.json` déclare `Shared.City` et `ServerScriptService.City`.

Aucun autre service n'est modifié. Les parcelles, la sélection des terrains, l'économie, les hologrammes, la construction progressive, les fours, comptoirs, présentoirs, clients, employés, commandes et interactions restent inchangés.

---

## F. Tests

`tests/city_living_spec.luau` ajoute 19 cas à `tests/run.luau`. Tous appellent les vrais modules de production et lisent `World.model.json` pour les coordonnées réelles. Les configurations de règles sont assemblées par `buildConfig` de chaque module, comme dans les services.

**Circulation (6 cas)**

1. Itinéraires existants, points valides, sens et virages (`validateRoute`, `buildPath`, `getCycle`).
2. Routes de `CityConfig` identiques aux chaussées de `World.model.json`.
3. Limitation du nombre de véhicules et espacement (`planVehicles`, `minGap`).
4. Réapparition après le trajet et fondu (`express`, `getVehicleState`).
5. Nettoyage des véhicules supprimés (`pruneTracked`).
6. Cap interpolé sans saut (`smoothHeading`).

**Piétons (5 cas)**

7. Itinéraires valides sur trottoirs, hors obstacles et parcelles (`validateRoute`).
8. Plan de peuplement configurable et déplacements déterministes (`planPedestrians`, `getPose`).
9. Synchronisation entre joueurs : époque partagée, joueur qui rejoint plus tard ou un tour plus tard (`getSharedElapsed`, `createWalker`).
10. Gestion des blocages : `dt` invalide, retour d'onglet, reprise (`stepWalker`).
11. Nettoyage des PNJ supprimés (`pruneWalkers`).

**Bâtiments (3 cas)**

12. Trois bâtiments accessibles présents dans `World.model.json`.
13. Entrées et sorties, passages et absence de chevauchement avec les parcelles (`validateBuilding`, `validateConfig`).
14. Barrière sud réelle et découpage en segments étanches (`getBarrierSegments` comparé à `SouthBarrier`).

**Jour/nuit (4 cas)**

15. Durée du cycle : 10 min jour, 5 min nuit, 15 min total.
16. Transitions progressives et boucle sans saut.
17. État des lampadaires et des lumières intérieures (`isLampOn`, `isInteriorLit`).
18. Synchronisation de l'heure et joueur qui rejoint en cours de partie (`getElapsed`, `wrapElapsed`).

**Météo (1 cas)**

19. Modificateur borné, sans changer l'heure ni la période (`sanitizeWeatherModifier`, `applyWeatherModifier`).

### Réparation des tests de `main`

Deux tests de `main` étaient cassés avant cette PR :

- `tests/assert.luau` ne fournissait pas les alias `Assert.equals`, `Assert.isTrue` et `Assert.isFalse` utilisés par `tests/city_world_spec.luau` (`Assert.isTruthy` et `Assert.isFalsy` ont aussi été ajoutés) ;
- `tests/city_world_spec.luau` appelait l'API supprimée `SaveSchema.createDefault` / `packRecord` et lisait `sample.v7.constructions` (champ déplacé). Il utilise maintenant `Fixtures.newProfile()`, `SaveSchema.split` et `sample.constructions`.

### Commandes

```bash
lune run tests/run.luau
selene src/ tests/
stylua --check src/ tests/
luau-lsp analyze --definitions=.tools/bin/globalTypes.d.luau --sourcemap=sourcemap.json --base-luaurc=.luaurc src/
rojo build default.project.json -o PizzeriaTycoon.rbxlx
rojo sourcemap default.project.json -o sourcemap.json
git diff --check
```

---

## G. Limites et points de vigilance

- **Validation visuelle non faite** : aucun contrôle dans Roblox Studio n'a été fait. Le rendu des véhicules, des piétons, des façades et des intérieurs, l'éclairage de nuit et le passage physique dans les bâtiments restent à vérifier en jeu.
- **Finitions de style** : sur un checkout Windows avec fins de ligne CRLF, `stylua --check src/ tests/` signale des fichiers existants à cause de `line_endings = "Unix"` (problème antérieur, sans rapport avec le formatage). Tous les fichiers créés ou modifiés par cette PR respectent StyLua.
- **Pas de météo** : seuls les points d'extension et leurs tests existent.
- **Bâtiments non interactifs** : les intérieurs sont explorables, sans achat, sans quête et sans PNJ.
- **Trafic sans physique** : les véhicules ne s'arrêtent pas aux carrefours ; ils suivent leur itinéraire à vitesse constante, avec des itinéraires et des départs choisis pour ne pas se croiser dans une même parcelle.
