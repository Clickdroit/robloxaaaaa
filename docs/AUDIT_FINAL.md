# 🔎 Audit final et checklist de test mobile

Revue finale du projet PizzeriaTycoon après les Prompts 1 à 7, faite par lecture du code.
Aucune mesure n'a été faite dans Roblox Studio ni sur un téléphone : les valeurs ci-dessous sont des objectifs à vérifier en jeu.

---

## ⚠️ Les 5 derniers goulots d'étranglement probables

### 1. Animation des PNJ côté client — `NpcController.luau`

- `RunService.Heartbeat` tourne à 30 Hz. Chaque tic parcourt toute la table `tracked`, puis anime un PNJ sur deux (15 Hz) jusqu'à 4 écritures `Motor6D.C0` par PNJ à moins de 90 studs.
- En serveur plein : 42 PNJ actifs au maximum (6 parcelles × (5 clients + 2 employés)). Les PNJ en réserve sont aussi dans la table `tracked` et parcourus à chaque tic. Les parcelles sont espacées de 40 studs, donc beaucoup de PNJ sont à portée.
- C'est le premier suspect derrière `updateInvalidatedFastClusters` (voir le tableau MicroProfiler).
- Piste : 10 Hz, portée 55–60 studs, une liste par seau pour ne pas parcourir toute la table.

### 2. Vacillement du feu côté serveur — `PlotBuilder/Oven.luau`

- Une boucle `task.wait(0.14)` parcourt toutes les parcelles et écrit `PointLight.Brightness` 7 fois par seconde et par four.
- En serveur plein : environ 42 écritures par seconde répliquées à tous les clients. Chaque changement relance aussi le calcul d'éclairage local (`Perform/Scene/computeLightingPerform`).
- Même famille : `OvenService` réécrit `statusLabel.Text` toutes les 0,1 s pendant une cuisson (`formatInterval` affiche les dixièmes).
- Piste : dessiner le vacillement côté client, et n'envoyer le texte du bandeau que quand la seconde change.

### 3. Reconstruction complète de la parcelle au Prestige — `PrestigeService.luau`, `PlotService.luau`

- `performPrestige` détruit toute la parcelle (`destroyPlotRuntime`) puis la reconstruit (`givePlot`) dans le même frame serveur : décor, four, tables, invitations, sessions clients et employés. Même chemin quand un joueur part et qu'un joueur en attente prend sa parcelle.
- Pic serveur et vague de destructions/créations répliquées à tous les clients. À-coup probable sur mobile (`Simulation/assemble`, `updateInstancedClusters`).
- Piste : réutiliser le décor et ne réinitialiser que niveaux, visuels et sessions. Sinon, étaler la reconstruction sur plusieurs frames.

### 4. Effets de vente : instances et particules à chaque paiement — `EffectsController.luau`

- Chaque vente crée un `Part` + `BillboardGui` + `TextLabel` + 2 tweens (et un 2e texte pour le pourboire), plus un 2e `Part` + `ParticleEmitter` avec `Emit(22)`. Un Prestige lance 3 gerbes de 90 confettis.
- En serveur plein, plusieurs ventes par seconde : allocations, `GC`, objets à dessiner, particules (`Prepare/UpdatePrepare/updateDynamicParts`, draw calls).
- Piste : pooler textes et émetteurs, plafonner les effets simultanés, réduire les compteurs sur mobile.

### 5. Guide débutant : balayage de la parcelle 5 fois par seconde — `OnboardingController.luau`

- Boucle `task.wait(0.2)` permanente, même après la fin du guide. À chaque tic, `computeObjective()` relit les attributs, parcourt `character:GetChildren()` et, quand une pizza est en main, parcourt aussi `plot:GetChildren()` plusieurs fois (`collectWaitingSpots`, `findCustomerByOrder`), avec des `FindFirstChild(..., true)` sur les clients. Un `pcall` entoure chaque tic.
- Coût client constant, proportionnel au nombre d'enfants de la parcelle (décor, PNJ), en plus de `NpcController`.
- Piste : arrêter la boucle quand le guide est fini (ou passer à 0,5–1 s), et mettre les repères en cache.

**À surveiller aussi :** 14 à 16 lumières sans ombre par parcelle (environ 90 en serveur plein) et 2 à 3 émetteurs de particules par four ; `CustomerService` et `EmployeeService` tournent à 10 Hz ; `ReviewService` scanne les joueurs toutes les 0,5 s.

---

## ✅ Checklist de test

### Préparation

- **Studio** : `rojo build default.project.json -o PizzeriaTycoon.rbxlx`, puis Play en Local Server (6–7 joueurs). Pour les DataStores : lieu de test publié + « Enable Studio Access to API Services » (voir [ARCHITECTURE.md](ARCHITECTURE.md#-tester-la-sauvegarde-dans-roblox-studio)).
- **Réglages** : appliquer [REGLAGES.md](../REGLAGES.md) dans Studio (streaming, `CastShadow`, `Shadows` des 25 `PointLight` du World). Ces réglages ne sont pas encore dans les fichiers source.
- **Téléphone (2–4 Go)** : lieu de test publié, Wi-Fi. MicroProfiler mobile : menu Roblox → Settings → MicroProfiler → On, puis ouvrir `IP:port` dans un navigateur sur un PC du même Wi-Fi (ajouter `/90` à l'URL pour 90 frames). « Performance Stats » dans Settings donne FPS/RAM/ping. F9 pour la mémoire.
- **Studio** : MicroProfiler avec Ctrl+Alt+F6 (⌘⌥F6), pause avec Ctrl+P. Ctrl+Shift+F2 = Render Stats (en jeu client : Shift+F2).
- Pour tester « serveur plein » sur téléphone sans 6 comptes : baisser `Config.MAX_PLOTS` (par exemple 1) dans une copie de test, puis remettre 6.

### MicroProfiler — quoi regarder

| Label | Objectif / ce qu'il mesure |
| --- | --- |
| Hauteur des barres (frame) | **≤ 16,67 ms** (60 i/s). Sur un 2–4 Go, 33,3 ms (30 i/s) est le plancher. Surveiller les barres isolées (à-coups) plus que la moyenne. |
| `Prepare/UpdatePrepare/updateInvalidatedFastClusters` | **< 4 ms**. Prépare les grappes rapides des `Humanoid` et `MeshPart` skinés. Développer le label pour voir pièces/sommets. Chez nous : `C0` des PNJ, déplacements clients/employés/joueur. |
| `Prepare/UpdatePrepare/updateInvalidParts` et `Prepare/UpdatePrepare/updateInstancedClusters` | Pièces dont une propriété change (pizzas, invitations, `PivotTo`). Bas au repos ; pic attendu pendant un Prestige. |
| `Prepare/UpdatePrepare/updateDynamicParts` | `Beam` du guide, particules, `Humanoid`. |
| `Prepare/Pass3dAdorn` | `BillboardGui` : panneaux clients, enseigne + statut du four, consigne. `Prepare/Pass2d` pour le HUD et les panneaux. |
| `Perform/Scene/computeLightingPerform` | Éclairage local. Sensible au nombre de lumières et au vacillement du four. |
| `Perform/Present` / `waitUntilCompleted` | Frame rouge dans le graphe = GPU. Si c'est dominant, le problème est le rendu, pas les scripts. |
| `Heartbeat/RunService.Heartbeat` | Notre boucle `NpcController`. |
| `Simulation/gameStepped/stepHumanoid` + `stepAnimation` | 42 PNJ + joueurs. `stepAnimation` doit rester bas (aucun `Animator`). |
| `Simulation/assemble` | Création/destruction de joints : à regarder pendant un Prestige. |
| `GC` | Créations d'instances (effets de vente). |
| `Render/PreRender/UpdateUILayouts` | Mise en page des panneaux et bannières. |

Méthode : capturer 3 fois (au calme sur sa parcelle, serveur plein, pendant un Prestige) et comparer.

### Ctrl + Shift + F2 — draw calls

- Regarder la section Timing : `Draw (scene)`, `Draw (shadow)`, triangles (`tri`), puis `Particles`, `Transparent`, `UI` si affichés.
- Objectif mobile : **≤ 500 draw calls « Draw (scene) » et ≤ 500 000 triangles** par vue. Plafond de sécurité Roblox : 1 000 / 1 000 000.
- Comparer 3 caméras : (a) face au four + tables + clients ; (b) vue centrale avec les 6 parcelles ; (c) dos aux parcelles. L'écart (b) − (c) mesure le coût des parcelles (`BillboardGui`, `SurfaceGui`, particules, lumières).
- Regarder `Draw (shadow)` : le décor des parcelles est déjà en `CastShadow = false` en majorité, mais les 1 159 pièces de `World` projettent une ombre par défaut (voir [REGLAGES.md](../REGLAGES.md)). Décocher `CastShadow` sur les petits décors de `World.model.json` et comparer.
- Tester le streaming : `StreamingTargetRadius` 128–160 contre 256 (voir [REGLAGES.md](../REGLAGES.md)). Les draw calls doivent baisser quand les parcelles éloignées se déchargent.
- Les chiffres de Studio viennent d'un PC : ils servent à comparer les vues, pas à juger le téléphone.

### Prestige / Rebirth

- Prérequis : Four 20, Comptoir 8 (max), Présentoir 5 (max), Four rapide 5, Terrasse 3, Pourboires 5, et au moins 75 000 € (coût × 1,65 par Rebirth). Rester près de sa parcelle.
- Vérifier : 1er clic = confirmation (annulée après 6 s), 2e clic = envoi. Un double-clic rapide ne fait qu'un Rebirth. Un refus (cash, prérequis, distance, cooldown) affiche un message et ne change rien.
- Pendant la reconstruction : mesurer l'à-coup, puis vérifier que cash = capital de départ (+ perk Prime de franchise), améliorations à 1, recettes reverrouillées, employés retirés, pizzas et outils retirés ; Rebirth +1 et Jetons Étoile ajoutés ; célébration jouée une fois ; série quotidienne, quêtes, boosts, stats et classement conservés.
- Après : acheter un perk (Jetons déduits ; `employeeSpeed` accélère les employés, `goldSign`/`neonSign` changent l'enseigne). Vérifier le refus si Jetons insuffisants ou niveau max. Le classement « Prestige » se met à jour sous 10 s.
- Quitter et revenir : Rebirth, Jetons et perks sont bien sauvegardés.

### Déconnexion / reconnexion rapide

- Faire une action visible (servir, acheter, réclamer la récompense du jour, laisser un avis, lancer une cuisson, prendre une pizza), quitter, revenir tout de suite — même serveur, puis autre serveur.
- Attendu : argent, améliorations, recettes, employés, Prestige, quotidien, quêtes et stats conservés ; pas de retour en arrière ni de double crédit ; pizzas prêtes et cuisson remises à zéro ; pas d'alerte `SaveFailed` dans le HUD.
- Console serveur (Output) : aucune erreur « Sauvegarde au départ non confirmée », « Fiche déjà utilisée par un autre serveur » ni « Chargement impossible ». Le verrou de session doit être libéré tout de suite.
- Même serveur : l'ancienne parcelle disparaît (aucun PNJ, prompt, panneau ni ligne de classement fantôme). L'emplacement est libre ou donné au joueur en attente.
- Refaire 3 à 5 fois quitter/revenir très vite avec des achats : aucun argent perdu ni dupliqué.
- Se reconnecter pendant une sauvegarde en cours : le chargement peut réessayer (3 essais) et doit réussir dès que l'ancienne sauvegarde a libéré le verrou.

### Serveur plein

- Local Server Studio avec 7 joueurs (ou 6 comptes réels) : 6 parcelles attribuées, le 7e en attente (`OvenLevel = 0`, message « Toutes les parcelles sont prises… Patiente un instant ! »).
- Pousser la charge : Terrasse 3 + Chef + Serveur + cuissons actives sur les 6 parcelles. MicroProfiler : respecter les objectifs du tableau (frame et `updateInvalidatedFastClusters`) ; surveiller `stepHumanoid`, `updateDynamicParts`, `Pass3dAdorn`.
- Ctrl+Shift+F2 depuis le centre des parcelles : draw calls et triangles dans les budgets. Sur téléphone : Performance Stats (FPS, RAM, ping) et mémoire stable après 10–15 min (F9, onglet Memory).
- Départ d'un joueur : le joueur en attente reçoit la parcelle (à-coup de reconstruction), aucune parcelle partagée, aucun doublon.
- Vérifier que le classement n'envoie rien quand rien ne change.

---

## 📚 Références

- [MicroProfiler — Tag reference](https://create.roblox.com/docs/en-us/performance-optimization/microprofiler/tag-table.md)
- [MicroProfiler](https://create.roblox.com/docs/performance-optimization/microprofiler)
- [Design for performance (budgets de draw calls)](https://create.roblox.com/docs/performance-optimization/design)
- [Test on hardware](https://create.roblox.com/docs/performance-optimization/test-on-hardware)
