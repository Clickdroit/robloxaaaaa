# 🍕 Pizzeria Tycoon

Un jeu de gestion multijoueur Roblox développé en **Luau** avec **Rojo**. Chaque joueur possède sa propre pizzeria, produit des pizzas dans son four, les sert pour gagner de l'argent et investit ses revenus dans des améliorations.

Le projet met l'accent sur une architecture maintenable, une économie contrôlée par le serveur, une sauvegarde persistante des joueurs et une interface adaptée aux différentes plateformes.

---

## Sommaire

- [Aperçu du jeu](#-aperçu-du-jeu)
- [Fonctionnalités](#-fonctionnalités)
- [Progression et économie](#-progression-et-économie)
- [Multijoueur](#-multijoueur)
- [Rétention, quêtes et classement](#-rétention-quêtes-et-classement)
- [Sauvegarde des données](#-sauvegarde-des-données)
- [Installation et lancement](#-installation-et-lancement)
- [Tester la sauvegarde](#-tester-la-sauvegarde-dans-roblox-studio)
- [Structure du projet](#-structure-du-projet)
- [Configuration](#-configuration)
- [Architecture et sécurité](#-architecture-et-sécurité)
- [Technologies](#-technologies)

---

## 🎮 Aperçu du jeu

Chaque joueur arrive dans sa propre parcelle et dispose d'un four à pizza. Le four produit automatiquement des pizzas. Lorsqu'une pizza est prête, le joueur peut la servir pour recevoir de l'argent.

Cet argent permet d'améliorer trois axes : le four (valeur d'une pizza), le comptoir (vitesse de cuisson) et le présentoir (nombre de pizzas prêtes). Les améliorations du four font également évoluer progressivement son apparence.

L'environnement adopte une ambiance de pizzeria italienne, avec une terrasse, une cuisine décorée, des pergolas, des éclairages et différents éléments de décoration.

## ✨ Fonctionnalités

### Gameplay
- Attribution automatique d'une parcelle à chaque joueur.
- Production automatique de pizzas.
- Capacité de **3 à 7 pizzas prêtes** selon le niveau du présentoir.
- Interaction « Servir » pour récupérer les gains.
- Trois améliorations : four (jusqu'au **niveau 50**), comptoir (jusqu'au **niveau 8**) et présentoir (jusqu'au **niveau 5**).
- Prix et gains du four équilibrés : chaque niveau demande entre **10 secondes et 10 minutes** d'attente.
- Apparence du four évolutive selon la progression.
- Argent affiché dans les statistiques Roblox (leaderstats).
- **Récompense quotidienne sur 7 jours** : argent croissant, boost temporaire de cuisson et bonus de pourboires (réinitialisation après 48 h sans réclamation).
- **3 quêtes quotidiennes** générées par jour UTC (servir des pizzas, encaisser de l'argent, acheter des améliorations), avec récompense à réclamer.
- **Classement du serveur** (top 5 par chiffre d'affaires et top 5 par note moyenne), mis à jour toutes les 10 secondes.
- **Visites et avis** : noter la pizzeria d'un autre joueur de 1 à 5 étoiles ; la note moyenne augmente légèrement les pourboires du propriétaire.

### Interface utilisateur
- Affichage de l'argent, des trois niveaux, des pizzas disponibles et de la vitesse de cuisson.
- Trois boutons d'amélioration activés uniquement lorsque le joueur dispose des fonds nécessaires et n'est pas au niveau maximal.
- Textes des boutons et de l'enseigne : four, comptoir et présentoir.
- Notifications animées lors des gains et des dépenses.
- Boutons `Quotidien`, `Quêtes` et `Classement` : cartes dédiées pour réclamer les récompenses et consulter le classement.
- Alertes à l'écran (`NotificationController`) quand une quête est terminée ou qu'une récompense quotidienne est disponible.
- Panneau d'avis 5 étoiles lorsqu'un joueur entre dans la parcelle d'un autre joueur.
- Deux panneaux `SurfaceGui` dans le monde affichent le classement du serveur.
- Sons configurables pour les gains et les améliorations.
- Mise en page compacte sur les petits écrans.
- Interaction compatible avec ordinateur, manette et écran tactile.

### Environnement
- Parcelles générées automatiquement.
- Four à pizza avec plusieurs paliers visuels.
- Présentoir affichant les pizzas prêtes.
- Enseigne personnalisée avec le nom du propriétaire et le niveau du four.
- Décor italien avec matériaux, végétation, éclairages et effets visuels.

## 📈 Progression et économie

La progression repose sur l'argent du joueur et trois axes d'amélioration : four, comptoir, présentoir.

| Paramètre | Valeur |
| --- | ---: |
| Argent de départ | 0 € |
| Valeur d'une pizza au niveau 1 | 5 € |
| Prix de la première amélioration du four | 25 € |
| Prix de la première amélioration du comptoir | 30 € |
| Prix de la première amélioration du présentoir | 50 € |
| Temps de cuisson au comptoir niveau 1 | 2 secondes |
| Temps de cuisson minimal (comptoir niveau 8) | 0,6 seconde |
| Capacité du présentoir au niveau 1 | 3 pizzas |
| Capacité maximale du présentoir (niveau 5) | 7 pizzas |
| Niveau maximal du four | 50 |
| Niveau maximal du comptoir | 8 |
| Niveau maximal du présentoir | 5 |
| Temps d'attente par niveau du four | 10 secondes à 10 minutes |

### Revenus

La valeur d'une pizza dépend du niveau actuel du four et augmente plus vite qu'avant (arrondie à l'euro inférieur) :

**Gain par pizza = floor(5 × niveau^1,5)**

Exemples :
- Niveau 1 : 5 € par pizza.
- Niveau 2 : 14 € par pizza.
- Niveau 3 : 25 € par pizza.
- Niveau 10 : 158 € par pizza.
- Niveau 50 : 1 767 € par pizza.

### Temps d'attente et prix des améliorations

Le temps d'attente visé passe progressivement de 10 secondes au niveau 1 à 10 minutes au niveau 50 :

**Attente = 10 + (600 − 10) × (niveau − 1) / (50 − 1)** (en secondes)

Le prix est calculé à partir de ce temps d'attente. On suppose que le joueur sert chaque pizza dès qu'elle est prête, soit une pizza toutes les 2 secondes :

**Prix = floor((gain par pizza / 2) × attente)**

Exemples (temps d'attente réel après arrondi du prix) :

| Niveau | Gain par pizza | Prix du niveau suivant | Temps d'attente |
| ---: | ---: | ---: | ---: |
| 1 | 5 € | 25 € | 10 s |
| 10 | 158 € | 9 351 € | 1 min 58 s (118 s) |
| 20 | 447 € | 53 366 € | 3 min 59 s (239 s) |
| 30 | 821 € | 147 444 € | 5 min 59 s (359 s) |
| 40 | 1 264 € | 303 102 € | 8 min (480 s) |
| 50 | 1 767 € | 530 100 € (niveau max, non achetable) | 10 min (600 s) |

Sur tous les niveaux 1 à 50, le temps d'attente réel reste compris entre 10 secondes et 10 minutes.

### Comptoir et présentoir

- **Comptoir** : temps de cuisson = `max(6, 20 − 2 × (niveau − 1))` dixièmes de seconde (2 s au niveau 1, 1,8 s au niveau 2… 0,6 s au niveau 8). Prix = **30 × niveau**.
- **Présentoir** : capacité = `2 + niveau` pizzas (3 au niveau 1, 7 au niveau 5). Prix = **50 × niveau**.

Les valeurs sont calculées côté serveur. Le client ne transmet jamais le prix d'une amélioration : il envoie seulement `"oven"`, `"counter"` ou `"display"`.

### Sauvegardes existantes

Les formules ne changent pas le format des sauvegardes. Une ancienne fiche version 1 (argent + niveau du four) est migrée automatiquement au chargement vers la version 2 : le niveau du four est conservé, le comptoir et le présentoir repartent au niveau 1.

## 👥 Multijoueur

Chaque joueur possède une parcelle indépendante et ne peut servir que les pizzas de son propre four.

- **6 parcelles** sont disponibles par serveur par défaut.
- Les parcelles sont attribuées automatiquement à l'arrivée.
- Si toutes les parcelles sont occupées, les joueurs supplémentaires rejoignent une file d'attente.
- Lorsqu'un joueur quitte la partie, sa parcelle est libérée et attribuée au prochain joueur en attente.
- La largeur du sol s'adapte automatiquement au nombre de parcelles configuré.

Les tests multijoueurs peuvent être effectués directement dans Roblox Studio avec un serveur local et plusieurs clients.

## 🎯 Rétention, quêtes et classement

### Récompense quotidienne (7 jours)

Le serveur vérifie l'horodatage UTC (`os.time()`) enregistré dans la fiche du joueur.

| Jour | Récompense |
| ---: | --- |
| 1 | 50 € |
| 2 | 100 € |
| 3 | 150 € + boost cuisson ×1,5 (5 min) |
| 4 | 250 € + bonus pourboires ×2 (5 min) |
| 5 | 350 € + boost cuisson ×2 (5 min) |
| 6 | 500 € + boost cuisson ×2 (10 min) |
| 7 | 1 000 € + boost cuisson ×2 (10 min) + bonus pourboires ×2 (10 min) |

- Une seule réclamation par jour UTC. La réclamation se fait dans le HUD (`Quotidien`), puis par le message serveur `ClaimDailyReward`.
- Si le joueur reste plus de **48 h** sans réclamer, la série repart au jour 1.
- Après le jour 7, la série recommence au jour 1 le lendemain.
- Les boosts sont enregistrés avec leur heure de fin : ils continuent après une reconnexion et ne s'ajoutent pas si un boost plus fort est déjà actif.

### Quêtes quotidiennes (3 par jour)

Chaque jour UTC, le serveur génère 3 quêtes (une de chaque type : `serve`, `earn`, `upgrade`), avec un palier choisi selon le jour et le `UserId`.

- **Servir des pizzas** : 5, 10 ou 20 pizzas.
- **Encaisser de l'argent** : 250 €, 500 € ou 1 000 € (ventes + pourboires).
- **Acheter des améliorations** : 1, 2 ou 3 améliorations.

La progression est tenue par le serveur (`RetentionService`), sans aucun message client. Quand une quête est terminée, le client reçoit une alerte et peut réclamer la récompense avec `ClaimQuest` (argument : numéro de quête 1 à 3, vérifié côté serveur). Les quêtes et leur progression sont sauvegardées ; elles repartent à zéro au changement de jour UTC.

### Classement du serveur

Deux classements sont recalculés toutes les **10 secondes** :
- **Top 5 par chiffre d'affaires total** (ventes + pourboires depuis toujours).
- **Top 5 par note moyenne** (parcelles ayant au moins un avis ; à égalité, le nombre d'avis départage).

Ils sont affichés sur deux panneaux `SurfaceGui` dans le monde (`ServerRevenueBoard` et `ServerRatingBoard`, près du point d'apparition) et dans la carte `Classement` du HUD (message `LeaderboardUpdate`).

### Visites et avis (1 à 5 étoiles)

- Toutes les 0,5 seconde, le serveur vérifie si un joueur se trouve dans la parcelle d'un autre joueur.
- Le client reçoit alors une proposition d'avis (`ReviewOffer`) et affiche 5 étoiles.
- Le client envoie seulement le nombre d'étoiles (`SubmitReview`) ; le serveur vérifie la position réelle, la propriété de la parcelle et le délai.
- Un même joueur ne peut noter une même parcelle qu'une fois toutes les **30 minutes** (délai conservé dans la fiche).
- La note moyenne donne un bonus de pourboire de **+1 % par étoile** (maximum +5 % à 5 étoiles) sur chaque pizza servie, multiplié par le bonus pourboires temporaire de la récompense quotidienne.

### Tester les nouveautés dans Studio
1. Récompense quotidienne : à l'arrivée, l'alerte « Récompense quotidienne disponible » s'affiche ; `Quotidien` → `Réclamer` ajoute l'argent et/ou active le boost. Un second clic le même jour est refusé.
2. Pour tester la série : modifier temporairement `lastClaimAt` dans la fiche ou `DAILY_RESET_SECONDS` / l'horloge, puis vérifier le passage au jour suivant et la remise au jour 1 après 48 h.
3. Quêtes : servir des pizzas, encaisser de l'argent, acheter une amélioration → la progression monte dans `Quêtes` ; une alerte s'affiche quand une quête est terminée ; `Réclamer` crédite la récompense une seule fois.
4. Classement : avec 2 joueurs, les panneaux dans le monde et la carte `Classement` se mettent à jour en 10 secondes maximum, y compris après un départ.
5. Avis : avec 2 joueurs, marcher jusqu'à la parcelle de l'autre → le panneau d'avis apparaît ; noter 5 étoiles → l'avis est pris en compte, la note moyenne et le pourboire augmentent, et un second avis est bloqué pendant 30 minutes.

## 💾 Sauvegarde des données

Les données persistantes sont gérées avec le service **DataStoreService** de Roblox.

Les informations sauvegardées sont (fiche **version 3**) :
- L'argent du joueur.
- Les trois niveaux d'amélioration : four, comptoir et présentoir.
- Le chiffre d'affaires total (`revenue`).
- La note de la parcelle (`rating.sum` et `rating.count`).
- La récompense quotidienne : dernière réclamation, série, boosts de cuisson et de pourboires (`daily`).
- Les quêtes quotidiennes : jour UTC, progression et réclamation des 3 quêtes (`quests`).
- Les avis donnés par le joueur, pour respecter le délai entre deux avis (`reviewsGiven`).

Les fiches version 1 et 2 sont migrées automatiquement au chargement : les nouveaux champs prennent leur valeur par défaut, l'argent et les niveaux sont conservés.

Chaque joueur possède une fiche identifiée par son **UserId**, avec une clé de la forme **Player_<UserId>**. Le pseudo n'est pas utilisé comme identifiant.

### Quand les données sont-elles sauvegardées ?
- Automatiquement toutes les **90 secondes**.
- Lorsque le joueur quitte la partie.
- Lorsque le serveur s'arrête.

### Protection des données

Le module de sauvegarde utilise notamment :
- **UpdateAsync** pour mettre à jour les données.
- Un verrou de session pour éviter que plusieurs serveurs écrivent simultanément sur la même fiche.
- Jusqu'à **3 tentatives** en cas d'erreur.
- Une validation des valeurs chargées pour éviter les données invalides.
- Un refus de sauvegarder une session dont le chargement a échoué.

**Important :** si le chargement des données échoue, le joueur peut tout de même jouer, mais sa progression de cette session n'est pas sauvegardée. Un avertissement s'affiche dans le HUD. Ce comportement évite d'écraser une sauvegarde existante avec des valeurs par défaut.

Les pizzas prêtes et la cuisson en cours ne sont pas persistantes : elles sont réinitialisées lorsque le joueur rejoint une nouvelle session.

## 🛠️ Installation et lancement

### Prérequis

- [Roblox Studio](https://create.roblox.com/)
- [Rojo](https://rojo.space/) pour synchroniser les fichiers du projet avec Roblox Studio.
- Un lieu Roblox publié pour tester les DataStores.

### Ouvrir le projet

1. Clonez le dépôt :

   ~~~bash
   git clone https://github.com/Clickdroit/robloxaaaaa.git
   cd robloxaaaaa
   ~~~

2. Ouvrez le fichier **PizzeriaTycoon.rbxlx** dans Roblox Studio, s'il est présent dans votre copie du projet.

3. Pour reconstruire le fichier Roblox à partir des sources, exécutez :

   ~~~bash
   rojo build default.project.json -o PizzeriaTycoon.rbxlx
   ~~~

4. Ouvrez le fichier généré dans Roblox Studio et lancez une session avec **Play**.

### Synchronisation en direct avec Rojo

Pour travailler directement depuis les fichiers du projet :

~~~bash
rojo serve
~~~

Connectez ensuite Roblox Studio au serveur Rojo à l'aide du plugin Rojo.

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

## 📁 Structure du projet

~~~text
robloxaaaaa/
├── default.project.json
├── PizzeriaTycoon.rbxlx
└── src/
    ├── ReplicatedStorage/
    │   └── Shared/
    │       ├── Config.luau
    │       └── Remotes/
    │           ├── RequestUpgrade
    │           ├── ClaimDailyReward
    │           ├── ClaimQuest
    │           ├── SubmitReview
    │           ├── RetentionState
    │           ├── LeaderboardUpdate
    │           ├── ReviewOffer
    │           └── Notify
    ├── ServerScriptService/
    │   ├── TycoonServer.server.luau
    │   ├── RetentionService.luau
    │   ├── VisitService.luau
    │   ├── ServerLeaderboard.luau
    │   ├── PlotBuilder/
    │   │   ├── init.luau
    │   │   ├── Common.luau
    │   │   ├── Decor/
    │   │   │   ├── init.luau
    │   │   │   ├── Counter.luau
    │   │   │   ├── Entrance.luau
    │   │   │   ├── Facade.luau
    │   │   │   ├── Ground.luau
    │   │   │   ├── Pergolas.luau
    │   │   │   └── Walls.luau
    │   │   ├── Oven.luau
    │   │   └── Terrace.luau
    │   └── PlayerStore.luau
    ├── StarterGui/
    │   └── HudGui.model.json
    ├── StarterPlayerScripts/
    │   ├── Hud.client.luau
    │   ├── NotificationController.client.luau
    │   └── RetentionController.client.luau
    └── Workspace/
        └── World.model.json
~~~

| Fichier | Responsabilité |
| --- | --- |
| **default.project.json** | Décrit l'organisation des instances Roblox et leur correspondance avec les fichiers du projet. |
| **Config.luau** | Centralise les paramètres du gameplay, de l'économie, des parcelles et des sons. |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, la production, les ventes, les améliorations et les sauvegardes automatiques. |
| **PlotBuilder/init.luau** | Point d'entrée du décor : assemble les modules et expose les fonctions publiques utilisées par le serveur (`buildPlot`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, `getSpawnPosition`). |
| **PlotBuilder/Common.luau** | Palette de couleurs, mesures, types partagés (`Upgrades`, `PlotVisuals`) et fonctions de construction partagées (pièces, cylindres, lumières, textes, lanternes). |
| **PlotBuilder/Decor/init.luau** | Assemble les sous-modules du décor : sol, façade arrière, murs, pergolas, arche d'entrée et comptoir. |
| **PlotBuilder/Decor/*.luau** | Un module par élément : `Ground` (sol), `Facade` (façade et toit), `Walls` (piliers et murs), `Pergolas`, `Entrance` (arche, auvent, jardinières), `Counter` (comptoir). |
| **PlotBuilder/Terrace.luau** | Terrasse repas : tables bistrot et chaises. |
| **PlotBuilder/Oven.luau** | Four à pizza, présentoir, enseigne et paliers visuels. |
| **PlayerStore.luau** | Charge, valide, migre et sauvegarde les données des joueurs avec DataStoreService (version 3). |
| **RetentionService.luau** | Récompense quotidienne sur 7 jours, boosts temporaires et 3 quêtes quotidiennes (progression et réclamations côté serveur). |
| **VisitService.luau** | Détecte les visiteurs dans les parcelles, gère les avis 1 à 5 étoiles, leur délai et le bonus de pourboires. |
| **ServerLeaderboard.luau** | Classement du serveur (chiffre d'affaires et note moyenne), panneaux `SurfaceGui` et envoi au HUD toutes les 10 secondes. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur (cartes Quotidien, Quêtes, Classement, panneau d'avis, alerte). |
| **Hud.client.luau** | Met à jour le HUD, les animations, les sons et transmet les demandes d'amélioration. |
| **RetentionController.client.luau** | Affiche les cartes Quotidien, Quêtes et Classement, le panneau d'avis et envoie les demandes de réclamation. |
| **NotificationController.client.luau** | Affiche les alertes (quête terminée, récompense quotidienne disponible, messages du serveur). |
| **World.model.json** | Contient l'environnement et le point d'apparition du monde. |

Le décor d'une parcelle est découpé en modules dans `src/ServerScriptService/PlotBuilder/`, et le décor architectural en sous-modules dans `PlotBuilder/Decor/`. Le serveur continue d'appeler les mêmes fonctions de `PlotBuilder` ; seul le rangement interne change, sans effet sur le rendu ni sur le gameplay.

## ⚙️ Configuration

Les paramètres principaux se trouvent dans :

**src/ReplicatedStorage/Shared/Config.luau**

Quelques valeurs modifiables :

| Constante | Valeur par défaut | Description |
| --- | ---: | --- |
| **MAX_PLOTS** | 6 | Nombre de parcelles par serveur. |
| **PLOT_SPACING** | 40 | Distance entre les parcelles. |
| **PLOT_SIZE** | 32 | Dimensions de référence d'une parcelle. |
| **STARTING_MONEY** | 0 | Argent attribué à un nouveau joueur. |
| **MAX_OVEN_LEVEL** | 50 | Niveau maximal du four. |
| **BASE_PIZZA_VALUE** | 5 | Valeur de base d'une pizza (5 × niveau^1,5). |
| **OVEN_WAIT_MIN_SECONDS** | 10 | Temps d'attente minimal par niveau, en secondes. |
| **OVEN_WAIT_MAX_SECONDS** | 600 | Temps d'attente maximal par niveau, en secondes. |
| **BASE_PIZZA_INTERVAL_TENTHS** | 20 | Durée de cuisson au comptoir niveau 1 (dixièmes de seconde). |
| **COUNTER_STEP_TENTHS** | 2 | Gain de vitesse par niveau de comptoir. |
| **MIN_PIZZA_INTERVAL_TENTHS** | 6 | Durée de cuisson minimale (comptoir niveau 8). |
| **COUNTER_MAX_LEVEL** | 8 | Niveau maximal du comptoir. |
| **COUNTER_BASE_PRICE** | 30 | Prix de base du comptoir. |
| **BASE_MAX_READY** | 2 | Pizzas prêtes de base (capacité = base + niveau du présentoir). |
| **DISPLAY_MAX_LEVEL** | 5 | Niveau maximal du présentoir. |
| **DISPLAY_BASE_PRICE** | 50 | Prix de base du présentoir. |
| **SOUND_COIN** | chaîne vide | Identifiant audio du son de gain. |
| **SOUND_UPGRADE** | chaîne vide | Identifiant audio du son d'amélioration. |
| **DAILY_RESET_SECONDS** | 172800 (48 h) | Délai sans réclamation avant de repartir au jour 1. |
| **DAILY_REWARDS** | 7 entrées | Récompenses des jours 1 à 7 (argent, boost cuisson, bonus pourboires). |
| **DAILY_QUEST_COUNT** | 3 | Nombre de quêtes quotidiennes actives. |
| **DAILY_QUEST_TIERS** | 3 paliers par type | Objectifs et récompenses des quêtes `serve`, `earn`, `upgrade`. |
| **SERVER_LEADERBOARD_REFRESH** | 10 | Intervalle de mise à jour du classement serveur (secondes). |
| **SERVER_LEADERBOARD_SIZE** | 5 | Nombre de pizzerias affichées dans chaque top. |
| **REVIEW_COOLDOWN_SECONDS** | 1800 (30 min) | Délai entre deux avis d'un même joueur sur une même parcelle. |
| **REVIEW_TIP_BONUS_PER_STAR** | 0,01 | Bonus de pourboire par étoile de note moyenne (+1 % par étoile). |
| **VISIT_CHECK_INTERVAL** | 0,5 | Intervalle de détection des visiteurs dans les parcelles (secondes). |

Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur.
- Affiche les informations dans le HUD.
- Envoie une simple demande lorsqu'un joueur clique sur le bouton d'amélioration.

Le serveur vérifie ensuite que le joueur possède une parcelle, que l'argument est bien `"oven"`, `"counter"` ou `"display"`, que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Des délais anti-spam limitent également les demandes répétées.

Les messages de rétention et de social suivent la même règle :
- `ClaimDailyReward` n'accepte aucun argument et le serveur vérifie lui-même le jour UTC et le délai de 48 h.
- `ClaimQuest` n'accepte qu'un numéro de quête (1 à 3) ; le serveur vérifie que la quête est terminée et non réclamée.
- `SubmitReview` n'accepte qu'un nombre entier d'étoiles (1 à 5) ; le serveur vérifie la position réelle du personnage dans la parcelle, la propriété et le délai de 30 minutes.
- `RetentionState` accepte une demande d'état sans argument (lecture seule, limitée en fréquence).
- Rien de ce qui est affiché (quêtes, classement, avis) ne vient d'une valeur calculée par le client.

Cette séparation évite de faire confiance au client pour les opérations qui influencent la progression ou l'économie du jeu.

## 🧰 Technologies

- **Roblox Studio** — création et test de l'expérience.
- **Luau** — langage de programmation utilisé par Roblox.
- **Rojo** — gestion du projet Roblox depuis des fichiers.
- **DataStoreService** — persistance des données des joueurs.
- **RemoteEvent** — communication entre le client et le serveur.
- **Git et GitHub** — versionnement et collaboration.

---

Développé avec 🍕 et Luau.
