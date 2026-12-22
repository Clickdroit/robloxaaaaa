# 🍕 Pizzeria Tycoon

Un jeu de gestion multijoueur Roblox développé en **Luau** avec **Rojo**. Chaque joueur possède sa propre pizzeria, produit des pizzas dans son four, les sert pour gagner de l'argent et investit ses revenus dans des améliorations.

Le projet met l'accent sur une architecture maintenable, une économie contrôlée par le serveur, une sauvegarde persistante des joueurs et une interface adaptée aux différentes plateformes.

---

## Sommaire

- [Aperçu du jeu](#-aperçu-du-jeu)
- [Fonctionnalités](#-fonctionnalités)
- [Progression et économie](#-progression-et-économie)
- [Multijoueur](#-multijoueur)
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

### Interface utilisateur
- Affichage de l'argent, des trois niveaux, des pizzas disponibles et de la vitesse de cuisson.
- Trois boutons d'amélioration activés uniquement lorsque le joueur dispose des fonds nécessaires et n'est pas au niveau maximal.
- Textes des boutons et de l'enseigne : four, comptoir et présentoir.
- Notifications animées lors des gains et des dépenses.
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

Les formules ne changent pas le format des sauvegardes. Une ancienne fiche version 1 (argent + niveau du four) est migrée automatiquement au chargement vers la version 3 : le niveau du four est conservé, le comptoir et le présentoir repartent au niveau 1, et la liste des reçus d'achat démarre vide. Une fiche version 2 garde ses données et reçoit elle aussi une liste de reçus vide.

## 👥 Multijoueur

Chaque joueur possède une parcelle indépendante et ne peut servir que les pizzas de son propre four.

- **6 parcelles** sont disponibles par serveur par défaut.
- Les parcelles sont attribuées automatiquement à l'arrivée.
- Si toutes les parcelles sont occupées, les joueurs supplémentaires rejoignent une file d'attente.
- Lorsqu'un joueur quitte la partie, sa parcelle est libérée et attribuée au prochain joueur en attente.
- La largeur du sol s'adapte automatiquement au nombre de parcelles configuré.

Les tests multijoueurs peuvent être effectués directement dans Roblox Studio avec un serveur local et plusieurs clients.

## 💾 Sauvegarde des données

Les données persistantes sont gérées avec le service **DataStoreService** de Roblox.

Les informations sauvegardées sont :
- L'argent du joueur.
- Les trois niveaux d'amélioration : four, comptoir et présentoir (fiche version 3).
- Les **PurchaseId** récents des Developer Products déjà traités (100 maximum), pour ne jamais accorder deux fois un achat.

Chaque joueur possède une fiche identifiée par son **UserId**, avec une clé de la forme **Player_<UserId>**. Le pseudo n'est pas utilisé comme identifiant.

### Quand les données sont-elles sauvegardées ?
- Automatiquement toutes les **2 min 30 s** (intervalle réglable entre 2 et 3 minutes).
- Lorsque le joueur quitte la partie.
- Lorsque le serveur s'arrête (sauvegarde de tous les joueurs, avec une limite de 25 secondes sur les 30 secondes accordées par Roblox).

### Protection des données

Le module de sauvegarde (`PlayerStore.luau`) utilise notamment :
- **UpdateAsync** pour lire et écrire les données (lecture et pose du verrou en une seule opération atomique, aucun `GetAsync`).
- Un **pcall** autour de chaque appel DataStore, avec jusqu'à **3 tentatives** et une attente exponentielle entre les essais (environ 1 s puis 2 s, plus un petit hasard).
- Un verrou de session pour éviter que plusieurs serveurs écrivent simultanément sur la même fiche.
- Un verrou de sauvegarde par joueur : deux sauvegardes du même joueur ne se chevauchent jamais.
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
    │           └── RequestUpgrade
    ├── ServerScriptService/
    │   ├── TycoonServer.server.luau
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
    │   ├── PlayerStore.luau
    │   └── MonetizationService.luau
    ├── StarterGui/
    │   └── HudGui.model.json
    ├── StarterPlayerScripts/
    │   └── Hud.client.luau
    └── Workspace/
        └── World.model.json
~~~

| Fichier | Responsabilité |
| --- | --- |
| **default.project.json** | Décrit l'organisation des instances Roblox et leur correspondance avec les fichiers du projet. |
| **Config.luau** | Centralise les paramètres du gameplay, de l'économie, des parcelles, de la sécurité, de la monétisation et des sons. |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, la production, les ventes, les améliorations, la monétisation et les sauvegardes automatiques. |
| **PlotBuilder/init.luau** | Point d'entrée du décor : assemble les modules et expose les fonctions publiques utilisées par le serveur (`buildPlot`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, `getSpawnPosition`). |
| **PlotBuilder/Common.luau** | Palette de couleurs, mesures, types partagés (`Upgrades`, `PlotVisuals`) et fonctions de construction partagées (pièces, cylindres, lumières, textes, lanternes). |
| **PlotBuilder/Decor/init.luau** | Assemble les sous-modules du décor : sol, façade arrière, murs, pergolas, arche d'entrée et comptoir. |
| **PlotBuilder/Decor/*.luau** | Un module par élément : `Ground` (sol), `Facade` (façade et toit), `Walls` (piliers et murs), `Pergolas`, `Entrance` (arche, auvent, jardinières), `Counter` (comptoir). |
| **PlotBuilder/Terrace.luau** | Terrasse repas : tables bistrot et chaises. |
| **PlotBuilder/Oven.luau** | Four à pizza, présentoir, enseigne et paliers visuels. |
| **PlayerStore.luau** | Charge, valide et sauvegarde les données des joueurs avec DataStoreService : verrou de session, 3 essais avec backoff exponentiel, sauvegarde automatique, BindToClose et reçus d'achat. |
| **MonetizationService.luau** | Gère les achats avec MarketplaceService : ProcessReceipt idempotent (Developer Products), Gamepasses (multiplicateurs) et Rush Hour. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur. |
| **Hud.client.luau** | Met à jour le HUD, les animations, les sons et transmet les demandes d'amélioration. |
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
| **MAX_UPGRADE_DISTANCE** | 28 | Distance maximale (studs) entre le joueur et sa parcelle pour acheter une amélioration. |
| **MAX_SERVE_DISTANCE** | 16 | Distance maximale (studs) entre le joueur et le four pour servir une pizza. |
| **UPGRADE_COOLDOWN** | 0,25 | Délai minimal (secondes) entre deux demandes d'amélioration d'un même joueur. |
| **SERVE_COOLDOWN** | 0,15 | Délai minimal (secondes) entre deux pizzas servies par un même joueur. |
| **PLACEHOLDER_ID** | 0 | ID à recopier dans `GAMEPASSES` et `DEVELOPER_PRODUCTS` avant de mettre les vrais IDs Roblox. |
| **GAMEPASSES** | IDs à 0 | Gamepasses `CASH_X2` (argent ×2), `FAST_COOKING` (cuisson ×0,75) et `VIP` (argent ×1,5). |
| **DEVELOPER_PRODUCTS** | IDs à 0 | Packs d'argent (`CASH_PACK_SMALL`, `CASH_PACK_MEDIUM`, `CASH_PACK_LARGE`) et `RUSH_HOUR`. |
| **RUSH_HOUR** | 120 s | Durée, multiplicateur de cuisson (0,5) et d'argent (2) du Rush Hour. |

Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur.
- Affiche les informations dans le HUD.
- Envoie une simple demande lorsqu'un joueur clique sur le bouton d'amélioration.

Le serveur vérifie ensuite que le joueur possède une parcelle, que l'argument est bien `"oven"`, `"counter"` ou `"display"` (type vérifié avec `typeof`), que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Chaque action venue du client (`RequestUpgrade`, invitation « Servir ») est limitée par un cooldown par joueur, vérifie la propriété de la parcelle et la distance maximale entre le personnage et la parcelle ou le four.

**Monétisation :** les achats passent uniquement par `MarketplaceService`. Les Developer Products sont traités par `ProcessReceipt` : l'effet est accordé, le `PurchaseId` est noté dans la fiche du joueur, puis la fiche est sauvegardée avant de répondre `PurchaseGranted` à Roblox. Si la sauvegarde échoue, la réponse est `NotProcessedYet` et Roblox réessaie ; un `PurchaseId` déjà traité n'accorde jamais le produit une deuxième fois. Les Gamepasses sont lus avec `UserOwnsGamePassAsync` à l'arrivée du joueur (et mis à jour avec `PromptGamePassPurchaseFinished`). Les IDs dans `Config.luau` valent `0` tant qu'ils ne sont pas remplacés par les vrais IDs créés sur Roblox.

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
