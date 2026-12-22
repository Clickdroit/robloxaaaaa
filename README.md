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

Chaque joueur arrive dans sa propre parcelle et dispose d'un four à pizza. Des clients PNJ arrivent devant l'entrée avec une commande choisie parmi les recettes débloquées (Margherita au départ, puis Pepperoni, Diavola, Quattro Formaggi, Calzone et Tiramisu) et une barre de patience. Le joueur lance la cuisson au four, récupère la pizza cuite en main, puis la sert au client au comptoir ou à sa table. Le client mange, paie le prix de la commande et un pourboire selon sa patience restante, puis repart.

Cet argent permet d'améliorer trois axes historiques (four, comptoir, présentoir), de débloquer de nouvelles recettes, de recruter et d'améliorer des employés PNJ (Chef et Serveur) et d'acheter des améliorations du restaurant (Four rapide, Terrasse, Pourboires). Des événements dynamiques (Rush du Midi, Critique Culinaire) font varier les pourboires et les paiements. Les améliorations du four font également évoluer progressivement son apparence.

L'environnement adopte une ambiance de pizzeria italienne, avec une terrasse, une cuisine décorée, des pergolas, des éclairages et différents éléments de décoration.

## ✨ Fonctionnalités

### Gameplay
- Attribution automatique d'une parcelle à chaque joueur.
- Clients PNJ avec commande et barre de patience affichées au-dessus de la tête (30 s de patience par défaut).
- Boucle de service active : « Cuisiner » au four, « Récupérer » la pizza cuite (Tool tenu en main), puis « Servir » le client au comptoir ou à sa table.
- Paiement à la fin du repas : prix de la commande + pourboire (jusqu'à 3 €) selon la patience restante.
- Clients VIP (environ 15 % des clients) : couronne et panneau dorés, sans bonus d'argent (paiement identique à un client normal).
- **Recettes à débloquer** : 6 plats (Margherita offerte, puis Pepperoni, Diavola, Quattro Formaggi, Calzone, Tiramisu) avec prix de déblocage, temps de cuisson, prix de vente et rareté. Les clients ne commandent que parmi les recettes débloquées.
- **Employés PNJ** : un **Chef** (cuit tout seul les commandes en attente au four) et un **Serveur** (prend une pizza prête et la porte au client correspondant), chacun jusqu'au **niveau 5** avec des coûts croissants et des délais plus courts.
- **Améliorations du restaurant** : **Four rapide** (temps de cuisson réduit de 8 % par niveau, jusqu'au niveau 5), **Terrasse** (une table et une place de plus par niveau, jusqu'à 4 tables) et **Pourboires** (+25 % de pourboire par niveau, jusqu'au niveau 5).
- **Événements dynamiques** : le **Rush du Midi** double les pourboires pendant 2 minutes (périodique) ; un **Critique Culinaire** arrive parfois sur une parcelle et paie ×3 s'il est servi avec plus de 50 % de patience.
- Boutique intégrée au HUD (bouton « ★ Boutique & équipe ») : recettes, employés et améliorations du restaurant, avec bannières d'annonce des achats et des événements.
- Capacité de **3 à 7 pizzas cuites** en attente sur le présentoir selon le niveau du présentoir.
- Trois améliorations historiques : four (jusqu'au **niveau 50**), comptoir (jusqu'au **niveau 8**) et présentoir (jusqu'au **niveau 5**).
- Prix et gains du four équilibrés : chaque niveau demande entre **10 secondes et 10 minutes** d'attente.
- Apparence du four évolutive selon la progression.
- Argent affiché dans les statistiques Roblox (leaderstats).

### Interface utilisateur
- Affichage de l'argent, des niveaux d'amélioration, des pizzas prêtes, des commandes en attente et de la commande d'exemple (Margherita : cuisson et prix).
- Bouton « ★ Boutique & équipe » ouvrant un panneau déroulant : recettes à débloquer, employés à recruter/améliorer, améliorations du restaurant (Four rapide, Terrasse, Pourboires).
- Bannières dorées pour les événements : « Rush du Midi ! », « Critique Culinaire ! », fin du Rush ; bannières d'achat pour les recettes, employés et nouvelles améliorations.
- Trois boutons d'amélioration grisés lorsque l'argent manque ou que le niveau maximal est atteint ; un clic affiche alors « Pas assez d'argent » (avec le montant manquant) ou « niveau maximum ».
- Textes des boutons et de l'enseigne : four, comptoir et présentoir.
- Notifications animées lors des gains et des dépenses.
- Bannières (toasts) empilées en haut de l'écran : « Pizza prête ! », « Client VIP arrivé ! », « Pas assez d'argent », achat d'amélioration, sauvegarde impossible.
- Effets visuels : textes flottants 3D (`+45 € !`, `Pourboire +3 € !`, `Pizza prête !`), particules à la sortie du four et à l'encaissement, rebond (Tween) sur les boutons et le badge d'argent.
- Sons centralisés (clic, caisse enregistreuse, ding du four, achat d'une amélioration, erreur) avec identifiants configurables dans `AudioController.luau`.
- Guide visuel pour les nouveaux joueurs : faisceau (`Beam`) entre le joueur et le prochain objectif (four → pizza prête → client → prochain achat abordable → entrée), balise et consigne affichées dans le monde, bouton d'amélioration concerné mis en valeur.
- Mise en page adaptée aux mobiles : largeur de la carte et des bannières en `Scale` plafonnée par `UISizeConstraint`, badge d'argent en `UIAspectRatioConstraint`, textes à taille automatique (`TextScaled` + `UITextSizeConstraint`), boutons de 52 px de haut, mode compact sur les petits écrans, bannières placées sous la carte (ou à droite en paysage).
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

### Recettes

Toutes les recettes sont dans `Config.Recipes` (identifiant → fiche). Les clients choisissent leur commande uniquement parmi les recettes débloquées par le propriétaire (`Config.getUnlockedOrders`) : au départ, seule Margherita est proposée.

| Recette | Rareté | Prix de déblocage | Cuisson de base (comptoir niv. 1) | Prix de vente de base (four niv. 1) |
| --- | --- | ---: | ---: | ---: |
| Margherita | Commune | 0 € (offerte) | 4 s | 5 € |
| Pepperoni | Commune | 120 € | 5 s | 8 € |
| Diavola | Rare | 500 € | 6 s | 10 € |
| Quattro Formaggi | Rare | 1 800 € | 7 s | 12 € |
| Calzone | Épique | 7 500 € | 9 s | 18 € |
| Tiramisu | Légendaire | 25 000 € | 3 s | 28 € |

Le prix payé et le temps de cuisson réels suivent ensuite les améliorations (four, comptoir, Four rapide).

### Employés PNJ

Deux employés sont recrutables sur la parcelle (`Config.Employees`). Leur niveau 0 veut dire « pas recruté » ; chaque niveau augmente le coût du suivant et réduit leur délai d'action.

| Employé | Rôle | Niveau max | Recrutement (niv. 1) | Coût niv. 1 → 2 | Coût niv. 2 → 3 | Délai au niv. 1 | Délai au niv. 5 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chef | Cuit tout seul les commandes en attente au four | 5 | 350 € | 630 € | 1 134 € | 8 s | 3 s |
| Serveur | Porte les pizzas prêtes jusqu'aux clients | 5 | 600 € | 1 140 € | 2 166 € | 3 s (pause) | 1 s (pause) |

- **Chef** : dès qu'un client attend une commande qui n'est ni en cuisson ni prête, il lance la cuisson au four (même four, même présentoir que le joueur) puis attend son délai avant de recommencer. Le joueur peut toujours cuisiner lui-même en parallèle.
- **Serveur** : il prend une pizza prête sur le présentoir, marche jusqu'au client correspondant (comptoir ou table), le sert (même paiement que si le joueur l'avait servi, pourboires et Critique compris) puis revient à son poste. Sa vitesse de marche augmente aussi avec son niveau (9 → 15 studs/s).
- Les employés sont des PNJ visibles sur la parcelle (toque blanche pour le Chef, gilet et nœud papillon pour le Serveur) avec leur nom et leur niveau au-dessus de la tête. Ils sont recréés au chargement de la fiche et retirés quand le joueur quitte.

### Améliorations du restaurant

En plus des trois axes historiques (four, comptoir, présentoir), `Config.Upgrades` définit trois améliorations :

| Amélioration | Effet par niveau au-dessus de 1 | Niveau max | Prix niv. 1 → 2 | Prix niv. 2 → 3 | Prix niv. 3 → 4 | Prix niv. 4 → 5 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Four rapide (`ovenSpeed`) | −8 % de temps de cuisson | 5 | 180 € | 432 € | 1 037 € | 2 488 € |
| Terrasse (`terrace`) | +1 table (et +1 client à la fois) | 3 | 450 € | 1 440 € | — | — |
| Pourboires (`tips`) | +25 % de pourboire | 5 | 300 € | 660 € | 1 452 € | 3 194 € |

- Le **Four rapide** multiplie le temps de cuisson de chaque commande (comptoir et Four rapide se cumulent) ; au niveau 5, la cuisson est 32 % plus courte.
- La **Terrasse** ajoute une table (avec sa place client) : 2 tables au niveau 1 (3 clients max), 3 tables au niveau 2, 4 tables au niveau 3 (5 clients max). La nouvelle table est construite et son invitation « Servir » est ajoutée dès l'achat.
- Les **Pourboires** multiplient le pourboire de base (`Config.getTip`) ; le résultat est arrondi à l'euro le plus proche et se cumule avec le Rush du Midi.

### Événements dynamiques

`Config.Events` règle les deux événements, déclenchés par `EventService.luau` :

| Événement | Déclenchement | Effet |
| --- | --- | --- |
| **Rush du Midi** | 90 s après le démarrage du serveur, puis toutes les 3 minutes (fin comprise) | Pourboires ×2 pendant 2 minutes ; bannière dorée pour tous les joueurs au début et à la fin |
| **Critique Culinaire** | Toutes les 75 à 180 s environ, 50 % de chance, sur une parcelle active au hasard | Un client spécial (haut-de-forme doré, panneau « ★ Critique ») qui paie **×3** (prix et pourboire) si sa patience restante est strictement supérieure à 50 % au moment où il est servi ; sinon il paie normalement |

Un Critique Culinaire utilise une place libre comme un client normal (comptoir ou table) et commande parmi les recettes débloquées. Le propriétaire reçoit une bannière « Critique Culinaire ! » à son arrivée.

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

> Cette formule est la référence de progression du four conservée dans `Config.luau`. Avec la boucle de service client, la cuisson manuelle d'une commande dure 4 à 7 s au comptoir niveau 1 (voir « Commandes clients et service »).

### Commandes clients et service

Les clients arrivent devant l'entrée, puis marchent jusqu'au comptoir ou à une table libre de la terrasse. Chaque commande correspond à une recette de `Config.Recipes` (temps de cuisson et prix de base au comptoir / four niveau 1 : voir le tableau des recettes).

- **Choix de la commande** : tirage au hasard parmi les recettes débloquées par le propriétaire (`session.orders`). Débloquer une recette la rend disponible pour les prochains clients.
- **Prix payé** = `floor(prix de base × valeur de la pizza du four / 5)` : identique au prix de base au niveau 1, puis il suit la progression du four. Pour un Critique Culinaire servi avec plus de 50 % de patience : prix et pourboire sont multipliés par 3.
- **Pourboire** = `floor(floor(3 × patience restante / patience totale + 0,5) × multiplicateur « Pourboires » × multiplicateur d'événement + 0,5)` (multiplicateur d'événement = 2 pendant le Rush du Midi, 1 sinon).
- **Client VIP** : environ 15 % des clients (`VIP_CHANCE`). Couronne et panneau dorés, bannière « Client VIP arrivé ! » et texte de gain doré ; le paiement reste identique à celui d'un client normal.
- **Critique Culinaire** : envoyé par `EventService`. Haut-de-forme doré, panneau « ★ Critique · … » et bannière « Critique Culinaire ! » ; s'il est servi avec plus de 50 % de patience, il paie ×3.
- **Patience** : 30 secondes. Un client non servi à temps repart sans payer (sa cuisson est annulée et sa pizza retirée, y compris si un Serveur PNJ la portait).
- **Comptoir** : temps de cuisson = `max(6, 20 − 2 × (niveau − 1))` dixièmes de seconde pour une pizza « standard » ; le temps de chaque commande est multiplié par le même facteur (2 s au niveau 1, 1,8 s au niveau 2… 0,6 s au niveau 8). Prix = **30 × niveau**.
- **Four rapide** : le temps de cuisson de chaque commande est encore multiplié par `1 − 0,08 × (niveau − 1)` (niveau 1 = 1, niveau 5 = 0,68). Prix = `floor(180 × 2,4^(niveau − 1))`.
- **Présentoir** : capacité = `2 + niveau` pizzas cuites en attente (3 au niveau 1, 7 au niveau 5). Prix = **50 × niveau**.
- **Terrasse** : nombre de tables = `2 + (niveau − 1)` (2 à 4 tables), soit 3 à 5 clients simultanés avec le comptoir. Prix = `floor(450 × 3,2^(niveau − 1))`.

Les valeurs sont calculées côté serveur. Le client ne transmet jamais le prix d'un achat : il envoie seulement un identifiant connu (`"oven"`, `"counter"`, `"display"`, `"ovenSpeed"`, `"terrace"`, `"tips"` pour `RequestUpgrade` ; `"recipe"`/`"employee"` + identifiant pour `RequestUnlock`).

### Sauvegardes existantes

Les fiches sont en **version 4** : `money`, `upgrades` (four, comptoir, présentoir, Four rapide, Terrasse, Pourboires), `employees` (chef, serveur), `recipes` (recettes débloquées) et les reçus d'achat (`PurchaseId`, 100 maximum). Les anciennes fiches sont migrées automatiquement au chargement :
- version 1 (argent + niveau du four) : le niveau du four est conservé, tout le reste prend sa valeur par défaut ;
- version 2 (argent + four, comptoir, présentoir) : ces trois niveaux sont conservés ; les nouvelles améliorations repartent au niveau 1, aucun employé n'est recruté et seule Margherita est débloquée ;
- version 3 : les améliorations, employés et recettes déjà enregistrés sont conservés ; les reçus absents sont initialisés à vide.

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

Les informations sauvegardées sont (fiche version 4) :
- L'argent du joueur.
- Les six niveaux d'amélioration : four, comptoir, présentoir, Four rapide, Terrasse et Pourboires.
- Les employés : niveau du Chef et niveau du Serveur (0 = pas recruté).
- Les recettes débloquées (identifiant → débloquée ou non).
- Les 100 derniers `PurchaseId` Developer Products traités, pour empêcher un double octroi.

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
    │           ├── RequestUnlock
    │           ├── SaleCompleted
    │           └── EventNotice
    ├── ServerScriptService/
    │   ├── TycoonServer.server.luau
    │   ├── CustomerService.luau
    │   ├── EmployeeService.luau
    │   ├── EventService.luau
    │   ├── PlotBuilder/
    │   │   ├── init.luau
    │   │   ├── Common.luau
    │   │   ├── CustomerSpots.luau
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
    │   └── Controllers/
    │       ├── AudioController.luau
    │       ├── EffectsController.luau
    │       ├── NotificationController.luau
    │       ├── OnboardingController.luau
    │       └── ShopController.luau
    └── Workspace/
        └── World.model.json
~~~

| Fichier | Responsabilité |
| --- | --- |
| **default.project.json** | Décrit l'organisation des instances Roblox et leur correspondance avec les fichiers du projet. |
| **Config.luau** | Centralise tous les réglages : économie, parcelles, `Recipes` (recettes), `Employees` (Chef, Serveur), `Upgrades` (Four rapide, Terrasse, Pourboires), `Events` (Rush, Critique), commandes et VIP. |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, les commandes (cuisson, retrait, service, paiement), les achats (améliorations, recettes, employés), les événements et les sauvegardes automatiques. |
| **CustomerService.luau** | Clients PNJ : apparition devant l'entrée, marche (`Humanoid:MoveTo`), BillboardGui (commande + patience), repas et départ ; clients VIP et Critique Culinaire ; ne touche jamais à l'argent. |
| **EmployeeService.luau** | Employés PNJ de la parcelle : le Chef cuit automatiquement les commandes en attente, le Serveur prend une pizza prête et la porte au client correspondant ; appelle les rappels de `TycoonServer` (aucun prix ni paiement ici). |
| **EventService.luau** | Événements dynamiques : Rush du Midi périodique (pourboires ×2) et envoi occasionnel d'un Critique Culinaire (paiement ×3) ; prévient les clients via `EventNotice`. |
| **PlotBuilder/init.luau** | Point d'entrée du décor : assemble les modules et expose les fonctions publiques utilisées par le serveur (`buildPlot`, `addDiningTable`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, `getSpawnPosition`). |
| **PlotBuilder/Common.luau** | Palette de couleurs, mesures, types partagés (`Upgrades`, `PlotVisuals`) et fonctions de construction partagées (pièces, cylindres, lumières, textes, lanternes). |
| **PlotBuilder/CustomerSpots.luau** | Repères invisibles des clients : `Entrance` devant l'entrée, `Counter.ServiceSpot` au comptoir, `Terrace` (places des tables, ajoutées par `addTableSpot` quand une table est construite). |
| **PlotBuilder/Decor/init.luau** | Assemble les sous-modules du décor : sol, façade arrière, murs, pergolas, arche d'entrée et comptoir. |
| **PlotBuilder/Decor/*.luau** | Un module par élément : `Ground` (sol), `Facade` (façade et toit), `Walls` (piliers et murs), `Pergolas`, `Entrance` (arche, auvent, jardinières), `Counter` (comptoir). |
| **PlotBuilder/Terrace.luau** | Terrasse repas : tables bistrot et chaises (2 tables au départ, jusqu'à 4 avec l'amélioration « Terrasse »). |
| **PlotBuilder/Oven.luau** | Four à pizza, présentoir, enseigne, paliers visuels, invitations `CookPrompt` et `TakePrompt`, bandeau d'état. |
| **PlayerStore.luau** | Charge, valide, migre les fiches vers la version 4 et sauvegarde la progression et les reçus d'achat avec DataStoreService. |
| **MonetizationService.luau** | Gère `ProcessReceipt` idempotent pour les Developer Products, les Gamepasses et le Rush Hour. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur (carte adaptative, badge d'argent, boutons de 52 px, bouton et panneau de la boutique). |
| **Hud.client.luau** | Point d'entrée léger : initialise les contrôleurs (dont la boutique), affiche les données du serveur, transmet les demandes d'amélioration et écoute `SaleCompleted` et `EventNotice`. |
| **Controllers/EffectsController.luau** | Textes flottants 3D, particules (sortie du four, encaissement) et rebond des boutons ; nettoyage avec `Debris`. |
| **Controllers/AudioController.luau** | Sons centralisés (clic, caisse, ding du four, achat, erreur) ; identifiants et volumes regroupés dans `SOUNDS`. |
| **Controllers/NotificationController.luau** | Bannières (toasts) empilées en haut de l'écran, avec fondu et durée de vie automatique. |
| **Controllers/OnboardingController.luau** | Guide visuel : `Beam` entre le joueur et le prochain objectif, balise, consigne et contour du bouton abordable. |
| **Controllers/ShopController.luau** | Boutique du HUD : recettes à débloquer, employés à recruter/améliorer, améliorations du restaurant ; envoie `RequestUnlock`/`RequestUpgrade` et annonce les achats. |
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
| **SERVE_ACTION_COOLDOWN** | 0.2 | Délai anti-spam entre deux services, en secondes. |
| **VIP_CHANCE** | 0.15 | Probabilité qu'un nouveau client soit VIP (entre 0 et 1), look doré uniquement. |
| **Recipes** | 6 recettes | `{ id, name, description, unlockCost, cookTime, price, rarity }` (Margherita à 0 €, 5 recettes à débloquer). |
| **RECIPE_IDS** | 6 identifiants | Ordre d'affichage des recettes. |
| **Employees** | `chef`, `serveur` | `maxLevel`, `hireCost`, `costGrowth`, `baseCooldown`, `cooldownStep`, `minCooldown`, `baseSpeed`, `speedStep`. |
| **Upgrades** | 3 améliorations | `ovenSpeed`, `terrace`, `tips` : `maxLevel`, `baseCost`, `costGrowth`. |
| **Events** | 2 événements | Réglages du Rush du Midi (`firstDelaySeconds`, `intervalSeconds`, `rushDurationSeconds`, `rushTipMultiplier`) et du Critique Culinaire (`criticMinDelaySeconds`, `criticMaxDelaySeconds`, `criticChance`, `criticPatienceThreshold`, `criticPayMultiplier`). |
| **GAMEPASSES** | 3 Gamepasses | Multiplicateurs d'argent et de cuisson ; configurez leurs IDs Roblox avant publication. |
| **DEVELOPER_PRODUCTS** | 4 produits | Packs d'argent et Rush Hour ; configurez leurs IDs Roblox avant publication. |

Les identifiants des sons ne sont pas dans `Config.luau` : ils sont regroupés dans **`src/StarterPlayerScripts/Controllers/AudioController.luau`** (table `SOUNDS` : `click`, `cashRegister`, `ovenDing`, `upgrade`, `error`, avec identifiant et volume). Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur (attributs `OvenLevel`, `CounterLevel`, `DisplayLevel`, `OvenSpeedLevel`, `TerraceLevel`, `TipsLevel`, `Employee_chef`, `Employee_serveur`, `Recipe_<id>`, `ReadyPizzas`, `PendingOrders`, `VipOrders`, `Cooking`, `SaveFailed`).
- Affiche les informations dans le HUD et la boutique, et déclenche les effets (textes 3D, particules, sons, bannières, guide visuel) à partir de ces valeurs.
- Envoie une simple demande lorsqu'un joueur clique sur un bouton d'amélioration (`RequestUpgrade`) ou de la boutique (`RequestUnlock`).
- Reçoit `SaleCompleted` (message serveur → client réservé au propriétaire) pour afficher le montant gagné, le pourboire et les particules à l'endroit du client ; ce message ne modifie jamais l'argent et le client ne renvoie aucune donnée de paiement.
- Reçoit `EventNotice` (serveur → clients) pour afficher les bannières des événements (Rush du Midi, Critique Culinaire).

Pour `RequestUpgrade`, le serveur vérifie que le joueur possède une parcelle, que l'argument est un identifiant connu (`"oven"`, `"counter"`, `"display"`, `"ovenSpeed"`, `"terrace"` ou `"tips"`), que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Pour `RequestUnlock`, il vérifie deux chaînes (`"recipe"` ou `"employee"`, puis un identifiant connu de `Config.Recipes` ou `Config.Employees`), que la recette n'est pas déjà débloquée, que l'employé n'est pas au niveau maximal, et que l'argent suffit ; le prix est toujours recalculé côté serveur. Des délais anti-spam limitent également les demandes répétées.

`EmployeeService` ne modifie jamais l'argent : le Chef et le Serveur passent par les rappels fournis par `TycoonServer` (mêmes validations et mêmes calculs que pour le joueur, avec le même four et le même présentoir). `EventService` ne fait que fournir le multiplicateur de pourboire courant et demander l'apparition d'un Critique ; le paiement ×3 est décidé par `TycoonServer` au moment du service selon la patience restante.

Pour le service client, toutes les validations sont faites dans `TycoonServer.server.luau` : propriétaire de la parcelle, distance réelle entre le personnage (position serveur) et le four ou le client, état de cuisson (une seule cuisson, place sur le présentoir, commande en attente), pizza tenue en main correspondant exactement au numéro et à la commande du client, délais anti-spam. Le prix et le pourboire sont calculés côté serveur au moment du service, retenus, puis versés à la fin du repas par `addMoney`. `CustomerService` ne gère que les PNJ et ne touche jamais à l'argent.

Les Developer Products passent par `MarketplaceService.ProcessReceipt`. Le reçu est enregistré dans la fiche et sauvegardé avant que l'achat soit confirmé à Roblox ; un reçu déjà traité n'accorde pas le produit une seconde fois. Les multiplicateurs des Gamepasses sont appliqués par le serveur aux revenus et à la cuisson. Remplacez les IDs placeholder `0` de `Config.GAMEPASSES` et `Config.DEVELOPER_PRODUCTS` par les IDs réels avant d'activer les achats.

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
