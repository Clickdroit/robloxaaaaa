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
- Prix des améliorations progressifs.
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

### Revenus

La valeur d'une pizza dépend du niveau actuel du four :

**Valeur d'une pizza = 5 × niveau du four**

Exemples :
- Niveau 1 : 5 € par pizza.
- Niveau 2 : 10 € par pizza.
- Niveau 3 : 15 € par pizza.
- Niveau 10 : 50 € par pizza.

### Prix des améliorations

Le prix du four augmente de 50 % à chaque niveau, puis est arrondi à l'euro inférieur :

**Prix du four = floor(25 × 1,5^(niveau - 1))**

Le comptoir coûte **30 × niveau** et le présentoir **50 × niveau**.

### Vitesse et capacité

- **Comptoir** : temps de cuisson = `max(6, 20 − 2 × (niveau − 1))` dixièmes de seconde (2 s au niveau 1, 1,8 s au niveau 2… 0,6 s au niveau 8).
- **Présentoir** : capacité = `2 + niveau` pizzas (3 au niveau 1, 7 au niveau 5).

Les valeurs sont calculées côté serveur. Le client ne transmet jamais le prix d'une amélioration : il envoie seulement `"oven"`, `"counter"` ou `"display"`.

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
- Les trois niveaux d'amélioration : four, comptoir et présentoir (fiche version 2).

Une ancienne fiche version 1 (argent + niveau du four) est migrée automatiquement au chargement : le niveau du four est conservé, le comptoir et le présentoir repartent au niveau 1.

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

**Important :** si le chargement des données échoue, le joueur peut tout de même jouer, mais sa progression de cette session n'est pas sauvegardée. Ce comportement évite d'écraser une sauvegarde existante avec des valeurs par défaut.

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
    │   ├── PlotBuilder.luau
    │   └── PlayerStore.luau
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
| **Config.luau** | Centralise les paramètres du gameplay, de l'économie, des parcelles et des sons. |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, la production, les ventes, les améliorations et les sauvegardes automatiques. |
| **PlotBuilder.luau** | Construit les parcelles, le décor, les fours, les présentoirs et leurs éléments visuels. |
| **PlayerStore.luau** | Charge, valide et sauvegarde les données des joueurs avec DataStoreService. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur. |
| **Hud.client.luau** | Met à jour le HUD, les animations, les sons et transmet les demandes d'amélioration. |
| **World.model.json** | Contient l'environnement et le point d'apparition du monde. |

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
| **BASE_PIZZA_VALUE** | 5 | Revenu d'une pizza au niveau 1. |
| **OVEN_BASE_PRICE** | 25 | Prix de la première amélioration. |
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

Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur.
- Affiche les informations dans le HUD.
- Envoie une simple demande lorsqu'un joueur clique sur le bouton d'amélioration.

Le serveur vérifie ensuite que le joueur possède une parcelle, que l'argument est bien `"oven"`, `"counter"` ou `"display"`, que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Des délais anti-spam limitent également les demandes répétées.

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
