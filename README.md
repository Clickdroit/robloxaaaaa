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
- **Rétention** : récompense quotidienne sur **7 jours** (argent croissant, boost temporaire de cuisson, bonus temporaire de pourboires ; la série repart au jour 1 après plus de 48 h sans réclamer) et **3 quêtes du jour** (servir des pizzas, encaisser, acheter des améliorations, donner un avis) avec récompense à réclamer.
- **Visite & avis** : dans la parcelle d'un autre joueur, un bouton « ★ Laisser un avis » permet de donner de **1 à 5 étoiles** (un seul avis par couple visiteur/pizzeria toutes les 10 minutes). La note moyenne donne au propriétaire un léger bonus de pourboires (jusqu'à +15 %).
- **Classement du serveur** : Top 5 des pizzerias par **chiffre d'affaires total**, **note globale** et **prestige**, recalculé toutes les **10 secondes**, affiché dans le panneau « Classement » du HUD et sur un panneau `SurfaceGui` (`LeaderboardBoard`) dans le Workspace. Le classement est mis en cache et n'est renvoyé aux clients que lorsqu'il change.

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
- Barre du bas : boutons « Quêtes & récompenses » (panneau `RetentionPanel` : récompense quotidienne, bonus actifs, 3 quêtes du jour, réputation de la pizzeria), « Classement » (panneau `LeaderboardPanel`) et « ★ Laisser un avis » (visible seulement dans la parcelle d'un autre joueur ; panneau `ReviewPanel` avec 5 étoiles).
- Alertes de rétention : bannière dorée « Quête terminée : … Récompense à réclamer » (`NotificationController.showQuestComplete`) et « Récompense quotidienne du jour N disponible ! » (`NotificationController.showDailyRewardAvailable`).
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
- Les **Pourboires** multiplient le pourboire de base (`ServerConfig.getTip`) ; le résultat est arrondi à l'euro le plus proche et se cumule avec le Rush du Midi.

### Événements dynamiques

`ServerConfig.Events` règle les événements, déclenchés par `EventService.luau` :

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

> Cette formule est la référence de progression du four conservée dans `Config/Economy.luau`. Avec la boucle de service client, la cuisson manuelle d'une commande dure 4 à 7 s au comptoir niveau 1 (voir « Commandes clients et service »).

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

### Rétention : récompenses quotidiennes et quêtes

`RetentionService.luau` gère la rétention côté serveur ; les horodatages UTC (`os.time()`) sont enregistrés dans la fiche du joueur par `PlayerStore.luau` (champs `daily` et `quests`).

**Récompense quotidienne (7 jours).** Une seule récompense par jour UTC. La série avance tant que le joueur réclame au moins une fois toutes les **48 h** (`ServerConfig.DAILY_MISSED_SECONDS`) ; au-delà, elle est réinitialisée au jour 1. Après le jour 7, le cycle repart au jour 1.

| Jour | Argent | Boost de cuisson | Bonus de pourboires |
| ---: | ---: | --- | --- |
| 1 | 150 € | — | — |
| 2 | 250 € | — | — |
| 3 | 400 € | −20 % pendant 10 min | — |
| 4 | 650 € | — | +25 % pendant 15 min |
| 5 | 1 000 € | −30 % pendant 15 min | — |
| 6 | 1 600 € | — | +40 % pendant 20 min |
| 7 | 2 500 € | −40 % pendant 30 min | +50 % pendant 30 min |

Les boosts sont temporaires (non sauvegardés) : le boost de cuisson multiplie le temps de cuisson des commandes, le bonus de pourboires multiplie le pourboire des clients servis. Ils se cumulent avec les autres multiplicateurs.

**Quêtes du jour.** Chaque jour UTC, `ServerConfig.getDailyQuests(jour)` tire **3 quêtes** de familles différentes parmi `ServerConfig.QUESTS` (mêmes quêtes pour tous les joueurs du serveur) :

| Famille | Exemples | Progression |
| --- | --- | --- |
| `serve` | Servir 3 / 6 / 10 / 15 pizzas | chaque client servi et payé |
| `earn` | Encaisser 300 / 500 / 1 000 / 2 000 € | montant de chaque paiement de client |
| `upgrade` | Acheter 1 / 2 / 3 améliorations | chaque achat réussi via `RequestUpgrade` |
| `review` | Donner 1 / 2 avis | chaque avis envoyé avec `SubmitReview` |

La progression est plafonnée à l'objectif et remise à zéro chaque jour UTC. Une quête terminée s'affiche en doré et se réclame avec `ClaimQuestReward` (le client envoie seulement l'identifiant ; le serveur vérifie qu'elle fait partie des 3 quêtes du jour, qu'elle est terminée et pas déjà réclamée). Le client est prévenu par `RetentionNotice` et par l'alerte `NotificationController.showQuestComplete`.

### Visite, avis et classement du serveur

- **Détection** : `ReviewService.luau` vérifie toutes les 0,5 s la position réelle de chaque joueur. S'il est dans la parcelle d'un autre joueur (carré de `Config.PLOT_SIZE` autour du centre de la parcelle), le client reçoit `ReviewState` (propriétaire, note moyenne, nombre d'avis, bonus de pourboires, droit de noter, fin du délai). Le bouton « ★ Laisser un avis » apparaît alors ; le panneau `ReviewPanel` permet de choisir 1 à 5 étoiles.
- **Envoi** : `SubmitReview` n'accepte qu'un entier de 1 à 5. Le serveur revérifie la position, refuse sa propre parcelle et applique un délai par couple visiteur/pizzeria (`Config.Reviews.cooldownSeconds`, 10 min) ainsi qu'un anti-spam de 0,5 s. L'historique des avis récents est sauvegardé dans la fiche (`reviews`) dès qu'un avis est accepté, avec les statistiques ; le délai survit donc aux reconnexions et à un arrêt brutal du serveur.
- **Effet** : chaque avis augmente la note moyenne du propriétaire (`LeaderboardService.addRating`). Bonus de pourboires = `clamp((moyenne − 3) / 2, 0, 1) × 15 %` : aucun bonus en dessous de 3 étoiles, +7,5 % à 4 étoiles, +15 % à 5 étoiles. Le propriétaire reçoit une bannière « Nouvel avis ! », le visiteur un remerciement, et l'avis fait avancer une éventuelle quête « Donner un avis ».
- **Classement** : `LeaderboardService.luau` conserve le chiffre d'affaires total, la somme des étoiles et le nombre d'avis (`stats` dans la fiche). Toutes les 10 secondes (`ServerConfig.LEADERBOARD_REFRESH_SECONDS`), il calcule le Top 5 des parcelles actives par chiffre d'affaires, par note globale (avis + ambiance) et par prestige, met à jour le panneau `SurfaceGui` `LeaderboardBoard` (part `18 × 10 × 0.6` placée derrière la zone d'apparition, face aux parcelles) et envoie `LeaderboardUpdate` à tous les clients uniquement si le classement a changé (le cache `lastPayload` est renvoyé aux nouveaux clients). Le classement est local au serveur : aucun OrderedDataStore ni appel `GetNameFromUserIdAsync`, les pseudos viennent des joueurs présents et les tables par joueur sont nettoyées au départ.

### Ambiance, propreté et vitesse de service

Le serveur calcule pour chaque parcelle une **note d'ambiance** (1 à 5 étoiles) à partir de trois éléments (`ServerConfig.Ambiance`) :

- **Vitesse de service** (45 %) : moyenne des 12 derniers clients (1 = servi avec toute sa patience, 0 = parti sans payer) ;
- **Propreté** (25 %) : part des tables sans assiettes sales. Un client servi à une table y laisse des assiettes (`DirtyDishes`) : le propriétaire peut les débarrasser avec l'invitation « Débarrasser » (ou elles disparaissent seules après 35 s) ;
- **Déco** (30 %) : améliorations, recettes débloquées et Rebirths.

Cette note d'ambiance compte comme 2 avis virtuels dans la **note globale** (`ServerConfig.getCombinedRating`), module le **pourboire** (×0,85 à ×1,25), la **fréquence des clients** (intervalle ×1,25 à ×0,65) et la **chance de VIP** (×0,75 à ×1,4). Le rush d'ouverture des 150 premières secondes divise encore l'intervalle par 0,6.

### Prestige / Rebirth : « Ouvrir une nouvelle franchise »

Une fois les améliorations clés terminées (four 20, comptoir 8, présentoir 5, Four rapide 5, terrasse 3, pourboires 5) et le seuil de cash atteint (`Config.getPrestigeCost(rebirths)` : 75 000 € au premier Rebirth, ×1,65 par Rebirth, 20 Rebirths maximum), le joueur peut ouvrir une nouvelle franchise depuis le bouton **★ Prestige** (panneau `PrestigePanel`, confirmation en deux temps, demande `RequestPrestige`).

- **Réinitialisé** : cash, améliorations, recettes débloquées, employés et décor de la pizzeria (reconstruite par `PlotBuilder` au même emplacement).
- **Conservé** : Rebirths, multiplicateurs de revenus, Jetons Étoile, perks permanents, cosmétiques, gamepasses, quêtes, série quotidienne, avis, statistiques et classement.
- **Revenus permanents** : +25 % par Rebirth jusqu'à 10, puis +10 % par Rebirth (×4,5 à 20 Rebirths).
- **Jetons Étoile** : 3 au premier Prestige, +1 tous les 2 Rebirths déjà effectués. Ils s'achètent dans le panneau Prestige en perks permanents (`Config.PRESTIGE_PERKS`) : Équipe étoilée (+12 % employés/niv., max 5), Pourboires VIP (+15 %/niv., max 5), Four de maître (−6 % cuisson/niv., max 4), Prime de franchise (+300 € au départ/niv., max 3), Enseigne dorée (4 ✦) et Enseigne néon (8 ✦).
- **Sécurité** : `performPrestige` vérifie prérequis, cash, distance, cooldown (6 s) et verrou par joueur, puis sauvegarde immédiatement dans le DataStore. L'achat d'un perk (`RequestPrestigePerk`) est validé de la même façon.
- **Célébration** : `PrestigeCelebration` déclenche l'overlay plein écran, les confettis et le flash doré (`EffectsController`), les sons (`AudioController`) et une notification.
- **Classement** : `LeaderboardService` affiche trois colonnes (chiffre d'affaires, note globale avis + ambiance, prestige/Rebirths) et envoie `byPrestige` aux clients.

### Événement « Soirée VIP » et début de partie

- **Soirée VIP** (`EventService`) : après 160 s, puis toutes les 210 s pendant 90 s, les pourboires sont ×1,5 et la chance de VIP est ×2,6. Elle se cumule avec le Rush du Midi.
- **Début de partie** : les améliorations de base (four, comptoir, présentoir) sont moins chères aux niveaux 1 à 5 (`Config.getEarlyDiscount`), les recettes et les employés coûtent moins cher, le premier client arrive plus vite (1,5 s) et un rush d'ouverture accélère les clients 150 s.

### Sauvegardes existantes

Les fiches sont en **version 6** (ajout du champ `prestige` : `rebirths`, `stars`, `perks`) : `money`, `upgrades` (four, comptoir, présentoir, Four rapide, Terrasse, Pourboires), `employees` (chef, serveur), `recipes` (recettes débloquées), les reçus d'achat (`PurchaseId`, 100 maximum), `daily` (récompense quotidienne : `lastClaimAt` UTC et `day`), `quests` (jour UTC, `progress` et `claimed` par identifiant de quête), `stats` (chiffre d'affaires, somme des étoiles, nombre d'avis) et `reviews` (horodatages UTC des avis récents par pizzeria). Les anciennes fiches sont migrées automatiquement au chargement :
- version 1 (argent + niveau du four) : le niveau du four est conservé, tout le reste prend sa valeur par défaut ;
- version 2 (argent + four, comptoir, présentoir) : ces trois niveaux sont conservés ; les nouvelles améliorations repartent au niveau 1, aucun employé n'est recruté et seule Margherita est débloquée ;
- version 3 : les améliorations, employés et recettes déjà enregistrés sont conservés ; les reçus absents sont initialisés à vide ;
- version 4 : tout est conservé ; `daily`, `quests`, `stats` et `reviews` sont initialisés (jamais réclamé, aucune quête, statistiques à zéro, aucun avis).

Nettoyage à la sauvegarde : `lastClaimAt` dans le futur est ramené à l'heure actuelle, `day` est borné à 1–7, seules les quêtes de `ServerConfig.QUESTS` sont gardées (progression bornée à leur objectif), `ratingSum` est plafonné à 5 × `ratingCount`, et seuls les avis encore dans le délai de 10 minutes sont conservés (clés `UserId` numériques uniquement).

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

Les informations sauvegardées sont (fiche version 6) :
- L'argent du joueur.
- Les six niveaux d'amélioration : four, comptoir, présentoir, Four rapide, Terrasse et Pourboires.
- Les employés : niveau du Chef et niveau du Serveur (0 = pas recruté).
- Les recettes débloquées (identifiant → débloquée ou non).
- Les 100 derniers `PurchaseId` Developer Products traités, pour empêcher un double octroi.
- La rétention : récompense quotidienne (`daily.lastClaimAt` en timestamp UTC `os.time()`, `daily.day`) et quêtes du jour (`quests.day`, `progress`, `claimed`).
- Le prestige : `prestige` (Rebirths, Jetons Étoile et niveaux des perks permanents).
- Le classement et les avis : `stats` (chiffre d'affaires, somme des étoiles, nombre d'avis) et `reviews` (dernier avis par pizzeria, pour le délai de 10 minutes).

Chaque joueur possède une seule fiche, identifiée par son **UserId**, toujours rangée sous la même clé stable **Player_<UserId>**. Le pseudo n'est pas utilisé comme identifiant. Les données sont enregistrées telles quelles, sans compression manuelle (Roblox compresse automatiquement chaque valeur).

### Quand les données sont-elles sauvegardées ?
- Automatiquement toutes les **180 secondes** (3 minutes), via `PlayerStore.startAutoSave`.
- Immédiatement après un **achat Robux**, un **Prestige** (ou un achat de perk), une récompense quotidienne, une quête réclamée ou un avis.
- Lorsque le joueur quitte la partie (`PlayerRemoving`).
- Lorsque le serveur s'arrête (`BindToClose`, avec une limite de 25 secondes pour laisser à Roblox ses 30 secondes).

### Protection des données

Le module de sauvegarde utilise notamment :
- **UpdateAsync** pour toutes les lectures et écritures (lecture et pose du verrou de session en une seule opération atomique) ; les fonctions passées à `UpdateAsync` ne cèdent jamais le pas (aucun `task.wait` ni appel réseau).
- Un verrou de session pour éviter que plusieurs serveurs écrivent simultanément sur la même fiche ; un verrou avec un horodatage invalide est considéré comme expiré.
- Des sauvegardes **sérialisées par joueur et numérotées** : une demande ancienne n'écrase jamais une demande plus récente ; l'instantané est pris sous le verrou du joueur.
- Une vérification du **budget DataStore** (`DataStoreService:GetRequestBudgetForRequestType`, types modernes `StandardRead` et `StandardWrite`) avant chaque sauvegarde automatique (non critique), et de nouveau avant chaque nouvel essai : si le budget est bas, elle est reportée ou abandonnée pour garder de la marge aux sauvegardes critiques (départ, achat Robux, Prestige, arrêt du serveur), qui ne sont jamais reportées.
- Jusqu'à **3 tentatives** en cas d'erreur, avec une attente croissante et un peu de hasard entre les essais.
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
    │       ├── Config/
    │       │   ├── init.luau
    │       │   ├── Customers.luau
    │       │   ├── Economy.luau
    │       │   ├── Employees.luau
    │       │   ├── PlotLayout.luau
    │       │   ├── Prestige.luau
    │       │   ├── Retention.luau
    │       │   ├── Reviews.luau
    │       │   └── Ui.luau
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
    │       ├── NpcController.luau
    │       ├── NotificationController.luau
    │       ├── OnboardingController.luau
    │       ├── RetentionController.luau
    │       └── ShopController.luau
    └── Workspace/
        └── World.model.json
~~~

| Fichier | Responsabilité |
| --- | --- |
| **default.project.json** | Décrit l'organisation des instances Roblox et leur correspondance avec les fichiers du projet. |
| **Config/init.luau** | Point d'entrée des réglages partagés serveur + client (`ReplicatedStorage.Shared.Config`) : ré-exporte la même API publique qu'avant (`Recipes`, `Employees`, `Upgrades`, `Prestige`, `Reviews`, commandes, prix, formats…) à partir des sous-modules thématiques. Les `require("Config")` existants ne changent pas. |
| **Config/*.luau** | Sous-modules partagés : `Economy` (argent, début de partie, four, comptoir, présentoir, recettes, prix), `Employees` (Chef, Serveur, améliorations du restaurant), `Customers` (commandes, prix, capacité d'accueil), `PlotLayout` (parcelles), `Prestige` (Rebirths, Jetons Étoile, perks), `Retention` (récompenses quotidiennes), `Reviews` (limites d'affichage des avis et du classement), `Ui` (formatage des montants et des durées). |
| **ServerConfig/init.luau** | Point d'entrée des réglages réservés au serveur (`ServerStorage.ServerConfig`, jamais envoyés au client) : ré-exporte les modules ci-dessous. |
| **ServerConfig/*.luau** | `Security` (distances, délais anti-spam, plafonds anti-triche), `Customers` (patience, apparition, VIP, début de partie), `Events` (Rush du Midi, Critique Culinaire, Soirée VIP), `Monetization` (Gamepasses, Developer Products, Rush Hour), `Ambiance` (propreté, déco, vitesse de service, multiplicateurs), `Quests` (liste et tirage des quêtes du jour), `Retention` (rupture de la série quotidienne), `Reviews` (paramètres et formules de note globale, de réputation et de bonus de pourboires, formats d'étoiles et de pseudo, classement). |
| **TycoonServer.server.luau** | Gère les joueurs, les parcelles, les commandes (cuisson, retrait, service, paiement), les achats (améliorations, recettes, employés), les événements et les sauvegardes automatiques. |
| **CustomerService.luau** | Clients PNJ : apparition devant l'entrée, marche (`Humanoid:MoveTo`), BillboardGui (commande + patience), repas et départ ; clients VIP et Critique Culinaire ; ne touche jamais à l'argent. Boucle centrale unique (10 Hz, un client mis à jour un tic sur deux), pool de PNJ et d'invitations par session, trajets en cache, états `Humanoid` inutiles désactivés, animations dessinées côté client. |
| **EmployeeService.luau** | Employés PNJ de la parcelle : le Chef cuit automatiquement les commandes en attente, le Serveur prend une pizza prête et la porte au client correspondant ; appelle les rappels de `TycoonServer` (aucun prix ni paiement ici). Boucle centrale unique (un rôle mis à jour un tic sur deux, sans fil par employé), livraison en machine à états, points de passage précalculés, états `Humanoid` inutiles désactivés. |
| **EventService.luau** | Événements dynamiques : Rush du Midi périodique (pourboires ×2) et envoi occasionnel d'un Critique Culinaire (paiement ×3) ; prévient les clients via `EventNotice`. |
| **PlotBuilder/init.luau** | Point d'entrée du décor : assemble les modules et expose les fonctions publiques utilisées par le serveur (`buildPlot`, `addDiningTable`, `updateOvenLook`, `makeSignText`, `setPizzaVisible`, `getSpawnPosition`). |
| **PlotBuilder/Common.luau** | Palette de couleurs, mesures, types partagés (`Upgrades`, `PlotVisuals`) et fonctions de construction partagées (pièces, cylindres, lumières, textes, lanternes). |
| **PlotBuilder/CustomerSpots.luau** | Repères invisibles des clients : `Entrance` devant l'entrée, `Counter.ServiceSpot` au comptoir, `Terrace` (places des tables, ajoutées par `addTableSpot` quand une table est construite). |
| **PlotBuilder/Decor/init.luau** | Assemble les sous-modules du décor : sol, façade arrière, murs, pergolas, arche d'entrée et comptoir. |
| **PlotBuilder/Decor/*.luau** | Un module par élément : `Ground` (sol), `Facade` (façade et toit), `Walls` (piliers et murs), `Pergolas`, `Entrance` (arche, auvent, jardinières), `Counter` (comptoir). |
| **PlotBuilder/Terrace.luau** | Terrasse repas : tables bistrot et chaises (2 tables au départ, jusqu'à 4 avec l'amélioration « Terrasse »). |
| **PlotBuilder/Oven.luau** | Four à pizza, présentoir, enseigne, paliers visuels, invitations `CookPrompt` et `TakePrompt`, bandeau d'état. |
| **RetentionService.luau** | Rétention : récompense quotidienne sur 7 jours (timestamp UTC dans `PlayerStore`, réinitialisation après 48 h), 3 quêtes du jour suivies côté serveur, boosts temporaires de cuisson et de pourboires ; RemoteEvents `ClaimDailyReward`, `ClaimQuestReward`, `RetentionUpdate`, `RetentionNotice`. |
| **ReviewService.luau** | Visite & avis : détection des visiteurs dans une parcelle (toutes les 0,5 s), validation de `SubmitReview` (1 à 5 étoiles), délai d'un avis par couple toutes les 10 min, historique `reviews`, envoi de `ReviewState`. |
| **LeaderboardService.luau** | Classement du serveur : statistiques `stats` (chiffre d'affaires, note moyenne), Top 5 par chiffre d'affaires, note globale et prestige recalculé toutes les 10 s, cache serveur diffusé via `LeaderboardUpdate` et panneau `SurfaceGui` `LeaderboardBoard` uniquement quand le classement change ; tables par joueur nettoyées au départ. Classement local au serveur (aucun OrderedDataStore). |
| **PlayerStore.luau** | Charge, valide, migre les fiches vers la version 6 et sauvegarde la progression, les reçus d'achat, la rétention (`daily`, `quests`), les statistiques, les avis et le prestige avec DataStoreService : clé unique `Player_<UserId>`, verrou de session, `UpdateAsync` uniquement, sauvegardes ordonnées, budget DataStore vérifié avant l'auto-save (180 s) et sauvegarde `BindToClose`. |
| **MonetizationService.luau** | Gère `ProcessReceipt` idempotent pour les Developer Products, les Gamepasses et le Rush Hour. |
| **HudGui.model.json** | Définit les éléments de l'interface utilisateur (carte adaptative, badge d'argent, boutons de 52 px, panneau de la boutique, barre du bas, panneaux `RetentionPanel`, `LeaderboardPanel` et `ReviewPanel`). |
| **Hud.client.luau** | Point d'entrée léger : initialise les contrôleurs (dont la boutique), affiche les données du serveur, transmet les demandes d'amélioration et écoute `SaleCompleted` et `EventNotice`. |
| **Controllers/EffectsController.luau** | Textes flottants 3D, particules (sortie du four, encaissement) et rebond des boutons ; nettoyage avec `Debris`.
| **Controllers/NpcController.luau** | PNJ côté client : désactive les états `Humanoid` inutiles sur les PNJ ajoutés dans `Workspace.Plots` (non répliqué par le serveur) et anime localement les membres (`Motor6D.C0`) des PNJ à moins de 90 studs de la caméra, à partir des attributs `Anim` et `AnimSeed` posés par le serveur. |
| **Controllers/AudioController.luau** | Sons centralisés (clic, caisse, ding du four, achat, erreur) ; identifiants et volumes regroupés dans `SOUNDS`. |
| **Controllers/NotificationController.luau** | Bannières (toasts) empilées en haut de l'écran, avec fondu et durée de vie automatique ; alertes dédiées `showQuestComplete` (quête terminée) et `showDailyRewardAvailable` (récompense quotidienne disponible). |
| **Controllers/OnboardingController.luau** | Guide visuel : `Beam` entre le joueur et le prochain objectif, balise, consigne et contour du bouton abordable. |
| **Controllers/ShopController.luau** | Boutique du HUD : recettes à débloquer, employés à recruter/améliorer, améliorations du restaurant ; envoie `RequestUnlock`/`RequestUpgrade` et annonce les achats. |
| **Controllers/RetentionController.luau** | Panneaux « Quêtes & récompenses » (récompense quotidienne, boosts actifs, 3 quêtes, réputation), « Classement » et « Laisser un avis » (1 à 5 étoiles) ; envoie `ClaimDailyReward`, `ClaimQuestReward`, `SubmitReview`, `RequestRetentionState` et déclenche les alertes de `NotificationController`. |
| **World.model.json** | Contient l'environnement et le point d'apparition du monde. |

Le décor d'une parcelle est découpé en modules dans `src/ServerScriptService/PlotBuilder/`, et le décor architectural en sous-modules dans `PlotBuilder/Decor/`. Le serveur continue d'appeler les mêmes fonctions de `PlotBuilder` ; seul le rangement interne change, sans effet sur le rendu ni sur le gameplay.

## ⚙️ Configuration

Les paramètres partagés serveur + client se trouvent dans **`src/ReplicatedStorage/Shared/Config/`**, répartis par thème (`Economy.luau`, `Customers.luau`, `Employees.luau`, `Prestige.luau`, `Retention.luau`, `Reviews.luau`, `PlotLayout.luau`, `Ui.luau`) et ré-exportés par `init.luau` sous le même nom `Config`.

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
| **Events** | 3 événements (ServerConfig) | Réglages du Rush du Midi (`firstDelaySeconds`, `intervalSeconds`, `rushDurationSeconds`, `rushTipMultiplier`), du Critique Culinaire (`criticMinDelaySeconds`, `criticMaxDelaySeconds`, `criticChance`, `criticPatienceThreshold`, `criticPayMultiplier`) et de la Soirée VIP (`vipFirstDelaySeconds`, `vipDurationSeconds`, `vipIntervalSeconds`, `vipTipMultiplier`, `vipChanceMultiplier`). |
| **GAMEPASSES** | 3 Gamepasses | Multiplicateurs d'argent et de cuisson ; configurez leurs IDs Roblox avant publication. |
| **DEVELOPER_PRODUCTS** | 4 produits | Packs d'argent et Rush Hour ; configurez leurs IDs Roblox avant publication. |
| **Retention** | `questCount = 3` | Nombre de quêtes actives par jour. Le délai de 48 h au-delà duquel la série quotidienne repart au jour 1 est `ServerConfig.DAILY_MISSED_SECONDS` (172800). |
| **DAILY_REWARDS** | 7 récompenses | `{ cash, cookBoostPercent, cookBoostSeconds, tipBoostPercent, tipBoostSeconds }` ; `getDailyReward(day)`, `getDailyRewardText(reward)`. |
| **QUESTS**, `getDailyQuests(jour)` (ServerConfig) | 13 quêtes, 3 par jour | `{ id, kind, target, reward }` ; tirage déterministe de 3 familles différentes par jour UTC ; `getQuest(id)`, `getQuestText(quest)`. |
| **Reviews** | Voir ci-dessus | Partagé : `cooldownSeconds = 600`, `maxRatings = 1_000_000`. Serveur (ServerConfig) : `REVIEW_TIP_BONUS_MAX = 0.15`, `REVIEW_TIP_BASE_STARS = 3`, `REVIEW_MAX_STARS = 5`, `REVIEW_AMBIANCE_WEIGHT = 2`, `REVIEW_SUBMIT_COOLDOWN = 0.5`, `REVIEW_DETECT_INTERVAL = 0.5`, `REVIEW_MAX_HISTORY = 50` ; `getAverageRating`, `getCombinedRating`, `getReputationBonus`, `getReputationMultiplier`, `formatStars`, `shortenName`. |
| **Leaderboard** | Voir ci-dessus | Partagé : `topCount = 5`. Serveur (ServerConfig) : `LEADERBOARD_REFRESH_SECONDS = 10`, `LEADERBOARD_MAX_NAME_LENGTH = 20`. |

Les réglages `CUSTOMER_*`, `VIP_CHANCE`, `ORDER_MAX_TIP`, `EARLY_*`, `Events`, `GAMEPASSES`, `DEVELOPER_PRODUCTS`, `RUSH_HOUR`, `QUESTS`, `Ambiance`, `DAILY_MISSED_SECONDS`, `REVIEW_*`, `LEADERBOARD_*` et les seuils anti-triche (`MAX_UPGRADE_DISTANCE`, `OVEN_INTERACT_DISTANCE`, `SERVE_DISTANCE`, délais anti-spam, plafonds de Prestige et d'avis) sont lus via `ServerConfig` (dossier `src/ServerStorage/ServerConfig/`), jamais envoyés au client. Les formats `formatStars` et `shortenName` sont aussi dans `ServerConfig`.

Les identifiants des sons ne sont pas dans `Config/` : ils sont regroupés dans **`src/StarterPlayerScripts/Controllers/AudioController.luau`** (table `SOUNDS` : `click`, `cashRegister`, `ovenDing`, `upgrade`, `error`, avec identifiant et volume). Pour désactiver un son, laissez son identifiant vide. Les identifiants audio Roblox doivent respecter le format **rbxassetid://...**.

## 🔒 Architecture et sécurité

Le projet suit une séparation entre le serveur et le client.

**Le serveur est l'autorité du jeu.** Il calcule les revenus, vérifie les achats, contrôle la propriété des parcelles et gère les données persistantes.

Le client :
- Lit les valeurs répliquées par le serveur (attributs `OvenLevel`, `CounterLevel`, `DisplayLevel`, `OvenSpeedLevel`, `TerraceLevel`, `TipsLevel`, `Employee_chef`, `Employee_serveur`, `Recipe_<id>`, `ReadyPizzas`, `PendingOrders`, `VipOrders`, `Cooking`, `SaveFailed`).
- Affiche les informations dans le HUD et la boutique, et déclenche les effets (textes 3D, particules, sons, bannières, guide visuel) à partir de ces valeurs.
- Envoie une simple demande lorsqu'un joueur clique sur un bouton d'amélioration (`RequestUpgrade`) ou de la boutique (`RequestUnlock`).
- Reçoit `SaleCompleted` (message serveur → client réservé au propriétaire) pour afficher le montant gagné, le pourboire et les particules à l'endroit du client ; ce message ne modifie jamais l'argent et le client ne renvoie aucune donnée de paiement.
- Reçoit `EventNotice` (serveur → clients) pour afficher les bannières des événements (Rush du Midi, Critique Culinaire).
- Envoie `ClaimDailyReward` (sans argument) et `ClaimQuestReward` (identifiant de quête) pour réclamer les récompenses de rétention, `SubmitReview` (nombre d'étoiles de 1 à 5) pour noter la pizzeria visitée, et `RequestRetentionState` (sans argument, limité à une demande par seconde) pour recevoir l'état complet à son arrivée.
- Reçoit `RetentionUpdate` et `RetentionNotice` (rétention et avis reçus), `ReviewState` (pizzeria visitée et droit de noter) et `LeaderboardUpdate` (classement du serveur, renvoyé quand il change et à la demande via `RequestRetentionState`).

**Réseau : effets éphémères en `UnreliableRemoteEvent`.** Trois messages serveur → client ne transportent que des effets visuels ou sonores, sans aucune donnée d'état : `SaleCompleted` (montant, prix, pourboire, VIP, position : moins de 100 octets), `EventNotice` (type, titre, message, durée : moins de 250 octets) et `RetentionNotice` (type, titre, message : moins de 450 octets). Ils utilisent `UnreliableRemoteEvent` : une perte de paquet enlève seulement un texte flottant, une bannière ou un son, jamais de l'argent ni un événement (l'argent passe par `leaderstats`, les événements et les récompenses restent décidés côté serveur). Tous les autres remotes (achats, Prestige, état de rétention et d'avis, classement) restent des `RemoteEvent` fiables.

Pour `RequestUpgrade`, le serveur vérifie que le joueur possède une parcelle, que l'argument est un identifiant connu (`"oven"`, `"counter"`, `"display"`, `"ovenSpeed"`, `"terrace"` ou `"tips"`), que l'axe n'a pas atteint son niveau maximal et que le joueur dispose de suffisamment d'argent. Pour `RequestUnlock`, il vérifie deux chaînes (`"recipe"` ou `"employee"`, puis un identifiant connu de `Config.Recipes` ou `Config.Employees`), que la recette n'est pas déjà débloquée, que l'employé n'est pas au niveau maximal, et que l'argent suffit ; le prix est toujours recalculé côté serveur. Des délais anti-spam limitent également les demandes répétées.

Pour la rétention, `RetentionService` revérifie tout : `ClaimDailyReward` ignore ses arguments, vérifie le jour UTC (`os.time()`) et refuse une deuxième réclamation le même jour ; `ClaimQuestReward` exige une chaîne courte correspondant à l'une des 3 quêtes du jour, terminée (`progress >= target`) et pas encore réclamée. Les montants et les boosts viennent uniquement de `Config` et `ServerConfig`. Pour les avis, `ReviewService` revérifie la position serveur (le joueur doit être dans la parcelle d'un autre joueur, pas la sienne), n'accepte qu'un entier de 1 à 5, applique un délai de 0,5 s et un seul avis par couple visiteur/pizzeria toutes les 10 minutes (historique sauvegardé). `LeaderboardService` ne reçoit que des paiements et des avis déjà validés par le serveur ; le classement et le panneau du Workspace sont calculés côté serveur, mis en cache, et envoyés aux clients seulement quand ils changent.

`EmployeeService` ne modifie jamais l'argent : le Chef et le Serveur passent par les rappels fournis par `TycoonServer` (mêmes validations et mêmes calculs que pour le joueur, avec le même four et le même présentoir). `EventService` ne fait que fournir le multiplicateur de pourboire courant et demander l'apparition d'un Critique ; le paiement ×3 est décidé par `TycoonServer` au moment du service selon la patience restante.

Pour le service client, toutes les validations sont faites dans `TycoonServer.server.luau` : propriétaire de la parcelle, distance réelle entre le personnage (position serveur) et le four ou le client, état de cuisson (une seule cuisson, place sur le présentoir, commande en attente), pizza tenue en main correspondant exactement au numéro et à la commande du client, délais anti-spam. Le prix et le pourboire sont calculés côté serveur au moment du service, retenus, puis versés à la fin du repas par `addMoney`. `CustomerService` ne gère que les PNJ et ne touche jamais à l'argent.

**Optimisation des PNJ (clients et employés).** `CustomerService` et `EmployeeService` tournent chacun sur une seule boucle centrale à 10 Hz : chaque client (ou chaque rôle d'employé) est mis à jour un tic sur deux, avec étalement entre PNJ et entre sessions, et aucun fil n'est créé par PNJ. Côté clients, les modèles (corps, BillboardGui, pizza en main) et les invitations « Servir » sont poolés par session et réutilisés d'une visite à l'autre ; les trajets communs sont calculés une fois et mis en cache ; la barre de patience n'est répliquée que par paliers. Les `HumanoidStateType` inutiles (saut, escalade, natation, ragdoll, chute, relèvement, assise, plateforme, strafe sans physique) sont désactivés sur le serveur et rappliqués côté client par `Controllers/NpcController.luau`, car `SetStateEnabled` ne se réplique pas. Les animations de membres sont dessinées côté client, uniquement pour les PNJ à moins de 90 studs de la caméra, à partir des attributs `Anim` et `AnimSeed` : le serveur ne réplique plus les `Motor6D.C0`. Aucun `PathfindingService` n'est nécessaire : la parcelle est un décor fixe avec des points de passage connus (un blocage est géré par un délai : le Serveur est replacé à destination, un client bloqué abandonne). Les PNJ partagent le groupe de collision `Customers` (aucune collision entre eux ni avec les joueurs) ; leurs pièces sont des blocs, donc déjà en collision « boîte ». Toutes les références, invitations et connexions sont libérées au départ du joueur et au reset de Prestige.

Les Developer Products passent par `MarketplaceService.ProcessReceipt`. Le reçu est enregistré dans la fiche et sauvegardé avant que l'achat soit confirmé à Roblox ; un reçu déjà traité n'accorde pas le produit une seconde fois. Les multiplicateurs des Gamepasses sont appliqués par le serveur aux revenus et à la cuisson. Remplacez les IDs placeholder `0` de `ServerConfig.GAMEPASSES` et `ServerConfig.DEVELOPER_PRODUCTS` par les IDs réels avant d'activer les achats.

**Cumul avec le Prestige.** Les revenus sont multipliés par `Config.getPrestigeRevenueMultiplier(rebirths)` puis par `MonetizationService.getCashMultiplier` (Gamepasses × Rush Hour) dans `OvenService` ; le temps de cuisson multiplie de la même façon les Gamepasses, le Rush Hour, le boost quotidien et le perk « Four de maître ». `performPrestige` ne réinitialise que la pizzeria (cash, améliorations, recettes, employés) : le cache `ownedByPlayer` de `MonetizationService` et le Rush Hour en cours ne sont jamais touchés, donc un Rebirth n'écrase ni les Gamepasses ni les boosts. Les packs de cash des Developer Products sont ajoutés tels quels (sans multiplicateur) et sauvegardés immédiatement.

**Optimisation de l'interface et des effets.** `EventService` ne tourne que sur trois boucles `task.spawn` à attentes longues (75 à 210 s selon l'événement) ; il n'envoie que 2 messages par événement (`FireAllClients` au début et à la fin) et un seul `FireClient` pour le Critique Culinaire. Tous les tweens, pop-ups et effets sont dessinés côté client à partir de payloads légers. `NotificationController` réutilise un pool de bannières (les nœuds Frame, UIStroke, UIPadding, TextLabel et UIScale sont créés une seule fois) au lieu de les recréer à chaque toast ; `PrestigeCelebrationView` crée le voile et la bannière une seule fois par HUD, annule la célébration précédente si un nouveau Prestige arrive, et déconnecte la connexion `Destroying` du HUD quand celui-ci est détruit. Les panneaux (`ShopController`, `RetentionController`, `PrestigeController`, `UiFactory`) sont construits une seule fois puis mis à jour sur place. Les deux anciennes boucles permanentes ont été supprimées : l'annulation de la confirmation de Prestige est un seul `task.delay` programmé à l'armement, et le compte à rebours d'avis ne tourne que lorsque le panneau d'avis est ouvert. `HudGui.model.json` ne contient **aucune image ni icône** (`ImageLabel`, `ImageButton`, `Texture` et `rbxassetid://` absents de l'UI ; seuls les sons d'`AudioController` utilisent des identifiants audio) : il n'y a donc aucune texture à réduire ou à regrouper en sprite sheet.

**Réglages partagés et réglages serveur.** `ReplicatedStorage.Shared.Config` est un dossier de modules thématiques (`Economy`, `Employees`, `Customers`, `PlotLayout`, `Prestige`, `Retention`, `Reviews`, `Ui`) dont `init.luau` ré-exporte l'API publique sous le nom `Config` : seuls les prix, coûts, recettes, bonus et textes utiles à l'affichage sont envoyés au client. Tout ce qui ne sert qu'au serveur (événements et leurs probabilités, monétisation, ambiance et ses formules, quêtes, rupture de série quotidienne, apparition des clients, seuils anti-triche, paramètres et formules d'avis, de réputation et de classement) est rangé dans `ServerStorage.ServerConfig` : le client ne les télécharge pas et ne peut pas les lire. Les serveurs qui en ont besoin font `require(ServerStorage:WaitForChild("ServerConfig"))`.

Cette séparation évite de faire confiance au client pour les opérations qui influencent la progression ou l'économie du jeu.

## 🧰 Technologies

- **Roblox Studio** — création et test de l'expérience.
- **Luau** — langage de programmation utilisé par Roblox.
- **Rojo** — gestion du projet Roblox depuis des fichiers.
- **DataStoreService** — persistance des données des joueurs.
- **RemoteEvent** et **UnreliableRemoteEvent** — communication entre le client et le serveur (les effets éphémères utilisent l'envoi non fiable).
- **Git et GitHub** — versionnement et collaboration.

---

Développé avec 🍕 et Luau.
