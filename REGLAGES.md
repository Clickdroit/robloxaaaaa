# Réglages Roblox Studio — streaming, World et éclairage

Ce fichier liste les réglages pour le rendu mobile (2–4 Go de RAM) : activation du streaming, configuration de `World` et éclairage. Ils ne sont pas encore dans `default.project.json` ni dans `src/Workspace/World.model.json`.

> `PizzeriaTycoon.rbxlx` est généré par `rojo build` et n'est plus versionné (voir `.gitignore`). Un réglage coché à la main dans Studio est donc perdu à la reconstruction suivante : reportez chaque réglage dans les fichiers source (`default.project.json` pour les propriétés de `Workspace`, `World.model.json` pour les modèles) au lieu de sauvegarder le `.rbxlx`.

---

## 1. Compatibilité avec `Workspace.StreamingEnabled`

Vérification faite dans le code et dans les fichiers du projet (aucun test dans Studio).

### Déjà compatible

- Le serveur n'est pas affecté par le streaming : il voit toujours tout `Workspace`.
- Le client ne lit jamais `World`. Seuls `EffectsController`, `OnboardingController`, `NpcController` et `OvenFlameController` lisent les parcelles, avec des retours `nil` sans erreur si elles ne sont pas (ou plus) chargées.
- Les `RemoteEvent` n'envoient aucune `Instance` (nombres, textes, `Vector3`, tables simples) : pas d'argument `nil` à l'arrivée.
- Le vacillement du feu est dessiné côté client (`Controllers/OvenFlameController.luau`) : il suit les `FireLight` ajoutés ou retirés sous `Workspace.Plots`. Un four hors zone streamée cesse de vaciller et reprend à son retour, sans erreur.
- Les 1 159 pièces de `World` sont statiques et ancrées, sans script : compatibles streaming et SLIM.

### Points à corriger dans le code (pas encore modifiés)

1. **Parcelles non atomiques** : `PlotBuilder.buildPlot` crée `Plot_<UserId>` sans `ModelStreamingMode`. Or `OnboardingController.getPlotTargets()` met en cache les cibles même si `Oven.Base`, `Counter.Top` ou `Entrance` sont encore `nil` : si le modèle arrive avant ses enfants, le guide reste cassé. Correctif : ajouter `plot.ModelStreamingMode = Enum.ModelStreamingMode.Atomic` dans `buildPlot` (1 ligne), et/ou ne pas mettre en cache des cibles incomplètes.
2. **Téléportation au join** : le personnage apparaît à `SpawnLocation` (0, 34), puis le serveur le déplace avec `PivotTo` vers sa parcelle (jusqu'à ~106 studs). Avec `StreamingIntegrityMode = PauseOutsideLoadedArea`, pas de chute dans le vide ; pour un join plus propre, appeler `player:RequestStreamAroundAsync(positionPlot)` avant `PivotTo` dans `PlotService.moveCharacterToPlot`.
3. `EffectsController.onPizzaReady()` ignore l'effet si le four est hors zone streamée (joueur loin de sa parcelle) : dégradation propre, sans erreur.

---

## 2. Réglages Studio — `Workspace` (streaming)

Sélectionner `Workspace` dans l'Explorer, onglet Properties.

| Propriété | Valeur | Remarque |
|---|---|---|
| `StreamingEnabled` | ☑ coché | Non modifiable par script ; absent de `default.project.json` aujourd'hui |
| `StreamingMinRadius` | `64` | Valeur recommandée par Roblox pour les appareils faibles |
| `StreamingTargetRadius` | `256` | Compromis mobile. À `256`, les 6 parcelles (232 studs de large) restent chargées ; mettre `128`–`160` pour décharger les parcelles éloignées |
| `StreamingIntegrityMode` | `PauseOutsideLoadedArea` | Se met en pause tant que la zone du joueur n'est pas chargée |
| `ModelStreamingBehavior` | `Improved` | Indispensable pour que `PointLight`, `SurfaceGui`, `ProximityPrompt` et `BillboardGui` soient streamés avec leur modèle |
| `StreamOutBehavior` | `Opportunistic` | Décharge agressivement hors rayon : gain mémoire mobile |
| `EnableSLIMAvatars` | `Enabled` | Avatars distants allégés |
| `PlayerCharacterDestroyBehavior` | `Enabled` | Libère les anciens personnages (mémoire) |

---

## 3. Réglages Studio — `World.model.json`

Contenu constaté : 1 159 `Part`, 101 `Model`, 25 `PointLight`, 3 `SurfaceGui`, 0 `MeshPart`, 0 script, tout ancré ; 25 `PointLight` sans champ `Shadows` ; 0 pièce avec `CastShadow=false` ; 372 pièces avec `CanCollide=true`.

### Modèles : streaming et niveau de détail

Sélectionner chaque modèle dans l'Explorer, onglet Properties.

| Élément dans l'Explorer | `ModelStreamingMode` | `LevelOfDetail` | Détail |
|---|---|---|---|
| `World/StreetFurniture/*` (29 modèles) | `Atomic` | `SLIM` | Modèles statiques de 8 à 14 pièces, < 11 studs |
| `World/Nature/*` (58 modèles) | `Atomic` | `SLIM` | Arbres et haies statiques, < 27 studs |
| `World/Plaza/WelcomeArch`, `World/Plaza/PiazzaFountain` | `Atomic` | `SLIM` | 18 et 15 pièces |
| `World/VillageBackdrop/*` (11 modèles) | `Atomic` | `SLIM` | 398 pièces, à 59–70 studs des parcelles : le meilleur gain |
| `World/Plaza/CentralAlley` | laisser `Default` | laisser `Automatic` | **Ne pas mettre `Atomic`** : ce modèle fait 250 studs de large et resterait chargé partout. À découper en modules < 64 studs avant de mettre `SLIM` |
| `World/Ground`, `SpawnLocation`, `MainPath`, pièces directes de `Plaza`, `Nature` (10 pièces directes), `Hills` (7 pièces) | sans objet (ce sont des `Part`) | sans objet | Elles se streament individuellement. `Ground` (360×176) reste toujours chargée : une seule pièce, coût négligeable |

### Cases à cocher

- **25 `PointLight`** (`World/StreetFurniture/*/LanternGlass/LampLight`, `World/Plaza/*`, `World/VillageBackdrop/VillageCampanile/BelfryGlow/TowerLight`) : `Shadows` ☐ **décoché** sur les 25. Garder `Brightness` 0,7–1,0 et `Range` 13–20. Avec `Improved` + `Atomic`, elles se déchargent avec leur lampadaire.
- **`CastShadow`** : aujourd'hui les 1 159 pièces sont à ☑ par défaut. Décocher sur les petits décors (fleurs, feuillages, vitres de lanterne, enseigne, clocher) et sur les 7 `Hills` ; garder coché sur les grandes structures. Même logique que `PlotBuilder`.
- Ne mettre `ModelStreamingMode = Persistent` sur aucun modèle de `World` (mémoire occupée en permanence).

### Prérequis SLIM

- `StreamingEnabled` actif dans `Workspace`.
- Place **publiée sur Roblox** (pas un `.rbxlx` local) et **Team Create activé**.
- Attendre 1–2 min après la publication puis rejoindre : le service cloud génère le maillage optimisé.
- Dans un `.rbxlx` local non publié, SLIM ne se génère pas : utiliser `StreamingMesh` en secours, ou laisser `Automatic`.
- SLIM ne s'applique qu'aux modèles statiques : ne pas l'utiliser sur les parcelles `Plot_*` (créées et modifiées à l'exécution).

---

## 4. Réglages Studio — Éclairage

`default.project.json` (et donc le `PizzeriaTycoon.rbxlx` généré) utilise encore l'ancienne propriété `Technology = ShadowMap`. Depuis Unified Lighting, Studio affiche `LightingStyle` et `PrioritizeLightingQuality` : `ShadowMap` correspond à `Soft` + `PrioritizeLightingQuality` coché.

### Service `Lighting`

| Propriété | Valeur |
|---|---|
| `LightingStyle` | `Soft` |
| `PrioritizeLightingQuality` | ☑ coché (équivalent ShadowMap) ; décocher pour privilégier les FPS et la distance de vue sur mobile |
| `GlobalShadows` | ☑ coché |
| `Brightness` | `2.4` |
| `ClockTime` | `16.2` |
| `GeographicLatitude` | `43.7` |
| `Ambient` | RGB `82, 71, 66` (0,32 / 0,28 / 0,26) |
| `OutdoorAmbient` | RGB `138, 128, 117` (0,54 / 0,50 / 0,46) |
| `ColorShift_Top` | RGB `255, 235, 204` (1 / 0,92 / 0,80) |
| `EnvironmentDiffuseScale` | `0.7` |
| `EnvironmentSpecularScale` | `0.6` |
| `ExposureCompensation` | `0` (défaut) |

### Effets enfants de `Lighting`

| Objet | Propriétés |
|---|---|
| `Atmosphere` | `Density` 0.26 · `Offset` 0.15 · `Glare` 0.25 · `Haze` 1.2 · `Color` RGB 242, 224, 199 · `Decay` RGB 217, 173, 133 |
| `BloomEffect` | `Intensity` 0.35 · `Size` 22 · `Threshold` 1.3 |
| `ColorCorrectionEffect` | `Brightness` 0.02 · `Contrast` 0.06 · `Saturation` 0.10 · `TintColor` RGB 255, 250, 240 |
| `SunRaysEffect` | `Intensity` 0.08 · `Spread` 0.5 |

Avec toutes les lumières locales à `Shadows = false` (25 `PointLight` de `World` et lumières de `PlotBuilder`), seul le soleil projette des ombres (`GlobalShadows`). Décocher `GlobalShadows` est le dernier recours mobile, mais il change le rendu (`OutdoorAmbient` devient ignoré et `Ambient` s'applique partout).
