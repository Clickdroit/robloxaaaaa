# 🎮 Gameplay, économie et progression

Cette page détaille les fonctionnalités, l'économie, la progression et le multijoueur de Pizzeria Tycoon. Pour l'installation et les commandes, voir le [README](../README.md).

---

## ✨ Fonctionnalités

### Gameplay
- Attribution automatique d'une parcelle à chaque joueur.
- Clients PNJ avec commande et barre de patience affichées au-dessus de la tête (30 s de patience par défaut).
- Boucle de service active : « Cuisiner » au four, « Récupérer » la pizza cuite (Tool tenu en main), puis « Servir » le client au comptoir ou à sa table.
- Paiement à la fin du repas : prix de la commande + pourboire (10 % du prix + jusqu'à 3 €) selon la patience restante.
- **Récompense du service manuel** : servir à la main avec au moins 70 % de patience donne un « Service éclair » (+25 % de pourboire) ; récupérer la pizza moins de 2,5 s après sa sortie du four donne une « Pizza chaude » (+10 % sur la facture).
- Clients VIP (environ 15 % des clients) : couronne et panneau dorés ; ils paient leur commande ×2 et leur pourboire ×1,25.
- **Recettes à débloquer** : 6 plats (Margherita offerte, puis Pepperoni, Diavola, Quattro Formaggi, Calzone, Tiramisu) avec prix de déblocage, temps de cuisson, prix de vente et rareté. Les clients ne commandent que parmi les recettes débloquées.
- **Employés PNJ** : un **Chef** (cuit tout seul les commandes en attente au four) et un **Serveur** (prend une pizza prête et la porte au client correspondant), chacun jusqu'au **niveau 5** avec des coûts croissants et des délais plus courts.
- **Améliorations du restaurant** : **Four rapide** (temps de cuisson réduit de 8 % par niveau, jusqu'au niveau 5), **Terrasse** (une table et une place de plus par niveau, jusqu'à 4 tables) et **Pourboires** (+25 % de pourboire par niveau, jusqu'au niveau 5).
- **Événements dynamiques** : le **Rush du Midi** attire presque 2× plus de clients et multiplie les pourboires par 2,5 pendant 75 s ; l'**Heure VIP** multiplie par 2,5 la chance de clients VIP et par 2 les pourboires pendant 75 s ; un **Critique Gastronomique** arrive régulièrement sur une parcelle et paie ×3 en ajoutant 5 étoiles à la note s'il est servi avec plus de 55 % de patience.
- Boutique intégrée au HUD (bouton « ★ Boutique & équipe ») : recettes, employés et améliorations du restaurant, avec bannières d'annonce des achats et des événements.
- Capacité de **3 à 7 pizzas cuites** en attente sur le présentoir selon le niveau du présentoir.
- Trois améliorations historiques : four (jusqu'au **niveau 50**), comptoir (jusqu'au **niveau 8**) et présentoir (jusqu'au **niveau 5**).
- Prix et gains du four équilibrés : chaque niveau demande entre **10 secondes et 30 minutes** d'attente (premier Prestige visé vers 1 h 30 – 2 h 30 de jeu actif).
- Apparence du four évolutive selon la progression.
- Argent affiché dans les statistiques Roblox (leaderstats).
- **Rétention** : récompense quotidienne sur **7 jours** (argent croissant, boost temporaire de cuisson, bonus temporaire de pourboires ; la série repart au jour 1 après plus de 48 h sans réclamer) et **3 quêtes du jour** parmi 8 familles (servir, encaisser, améliorer, avis, cuissons, clients servis pendant un événement, services éclair, note en étoiles) avec récompense à réclamer.
- **Visite & avis** : dans la parcelle d'un autre joueur, un bouton « ★ Laisser un avis » permet de donner de **1 à 5 étoiles** (un seul avis par couple visiteur/pizzeria toutes les 10 minutes). La note globale donne au propriétaire un bonus de pourboires (jusqu'à +25 %) et, à partir de **★ 4,5**, jusqu'à ×1,6 de chance de clients VIP.
- **Note visible dans le HUD** : une ligne affiche en permanence « ★ note · Service % · Propreté % · Déco % » (et le bonus VIP) pour voir d'un coup d'œil ce qui monte ou baisse la note.
- **Classement du serveur** : Top 5 des pizzerias par **chiffre d'affaires total**, **note globale** et **prestige**, recalculé toutes les **10 secondes**, affiché dans le panneau « Classement » du HUD et sur un panneau `SurfaceGui` (`LeaderboardBoard`) dans le Workspace. Le classement est mis en cache et n'est renvoyé aux clients que lorsqu'il change.

### Interface utilisateur
- Affichage de l'argent, des niveaux d'amélioration, des pizzas prêtes, des commandes en attente et de la commande d'exemple (Margherita : cuisson et prix).
- Bouton « ★ Boutique & équipe » ouvrant un panneau déroulant : recettes à débloquer, employés à recruter/améliorer, améliorations du restaurant (Four rapide, Terrasse, Pourboires).
- Bannières dorées pour les événements : « Rush du Midi ! », « Heure VIP ! », « Critique Gastronomique ! », fin d'événement ; bannières d'achat pour les recettes, employés et nouvelles améliorations.
- Trois boutons d'amélioration grisés lorsque l'argent manque ou que le niveau maximal est atteint ; un clic affiche alors « Pas assez d'argent » (avec le montant manquant) ou « niveau maximum ».
- Textes des boutons et de l'enseigne : four, comptoir et présentoir.
- Notifications animées lors des gains et des dépenses.
- Bannières (toasts) empilées en haut de l'écran : « Pizza prête ! », « Client VIP arrivé ! », « Pas assez d'argent », achat d'amélioration, sauvegarde impossible.
- Effets visuels : textes flottants 3D (`+45 € !`, `Pourboire +3 € !`, `Pizza prête !`, « Service éclair ! », « Gros pourboire ! »), particules à la sortie du four et à l'encaissement, rebond (Tween) sur les boutons et le badge d'argent (plus fort pour un gros gain), pulsation de la note et des pizzas prêtes.
- Sons centralisés (clic, caisse enregistreuse, ding du four, achat, erreur, nouvelle étoile, gros pourboire, début/fin d'événement) avec deux voix par son et une légère variation de hauteur pour éviter la répétition.
- Guide visuel pour les nouveaux joueurs : faisceau (`Beam`) entre le joueur et le prochain objectif (four → pizza prête → client → prochain achat abordable → offre de la Boutique : Chef, recette, amélioration → entrée), balise et consigne courtes affichées dans le monde, bouton concerné mis en valeur.
- **Barre de progression du Prestige** dans la carte du HUD : pourcentage d'avancement des prérequis et du cash, avec aperçu exact des bonus permanents (Jetons Étoile gagnés, multiplicateur de revenus actuel → suivant).
- Mise en page adaptée aux mobiles : largeur de la carte et des bannières en `Scale` plafonnée par `UISizeConstraint`, badge d'argent en `UIAspectRatioConstraint`, textes à taille automatique (`TextScaled` + `UITextSizeConstraint`), boutons de 52 px de haut, mode compact sur les petits écrans, bannières placées sous la carte (ou à droite en paysage).
- Barre du bas : boutons « Quêtes & récompenses » (panneau `RetentionPanel` : récompense quotidienne, bonus actifs, 3 quêtes du jour, réputation de la pizzeria), « Classement » (panneau `LeaderboardPanel`) et « ★ Laisser un avis » (visible seulement dans la parcelle d'un autre joueur ; panneau `ReviewPanel` avec 5 étoiles).
- Alertes de rétention : bannière dorée « Quête terminée : … Récompense à réclamer » (`NotificationController.showQuestComplete`) et « Récompense quotidienne du jour N disponible ! » (`NotificationController.showDailyRewardAvailable`).
- Interaction compatible avec ordinateur, manette et écran tactile.

### Environnement
- L'environnement adopte une ambiance de pizzeria italienne, avec une terrasse, une cuisine décorée, des pergolas, des éclairages et différents éléments de décoration.
- Parcelles générées automatiquement.
- Four à pizza avec plusieurs paliers visuels.
- Présentoir affichant les pizzas prêtes.
- Enseigne personnalisée avec le nom du propriétaire et le niveau du four.
- Décor italien avec matériaux, végétation, éclairages et effets visuels.

---

## 📈 Progression et économie

La progression repose sur l'argent du joueur et trois axes d'amélioration : four, comptoir, présentoir.

| Paramètre | Valeur |
| --- | ---: |
| Argent de départ | 0 € |
| Valeur d'une pizza au niveau 1 | 5 € |
| Prix de la première amélioration du four | 13 € |
| Prix de la première amélioration du comptoir | 42 € |
| Prix de la première amélioration du présentoir | 56 € |
| Temps de cuisson au comptoir niveau 1 | 2 secondes |
| Temps de cuisson minimal (comptoir niveau 8) | 0,6 seconde |
| Capacité du présentoir au niveau 1 | 3 pizzas |
| Capacité maximale du présentoir (niveau 5) | 7 pizzas |
| Niveau maximal du four | 50 |
| Niveau maximal du comptoir | 8 |
| Niveau maximal du présentoir | 5 |
| Temps d'attente par niveau du four | 10 secondes à 30 minutes |

### Recettes

Toutes les recettes sont dans `Config.Recipes` (identifiant → fiche). Les clients choisissent leur commande uniquement parmi les recettes débloquées par le propriétaire (`Config.getUnlockedOrders`) : au départ, seule Margherita est proposée.

| Recette | Rareté | Prix de déblocage | Cuisson de base (comptoir niv. 1) | Prix de vente de base (four niv. 1) |
| --- | --- | ---: | ---: | ---: |
| Margherita | Commune | 0 € (offerte) | 3 s | 5 € |
| Pepperoni | Commune | 60 € | 4 s | 8 € |
| Diavola | Rare | 450 € | 5 s | 12 € |
| Quattro Formaggi | Rare | 2 000 € | 6 s | 17 € |
| Calzone | Épique | 8 000 € | 8 s | 26 € |
| Tiramisu | Légendaire | 28 000 € | 6 s | 40 € |

Le prix payé et le temps de cuisson réels suivent ensuite les améliorations (four, comptoir, Four rapide).

### Employés PNJ

Deux employés sont recrutables sur la parcelle (`Config.Employees`). Leur niveau 0 veut dire « pas recruté » ; chaque niveau augmente le coût du suivant et réduit leur délai d'action.

| Employé | Rôle | Niveau max | Recrutement (niv. 1) | Coût niv. 1 → 2 | Coût niv. 2 → 3 | Délai au niv. 1 | Délai au niv. 5 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chef | Cuit tout seul les commandes en attente au four | 5 | 120 € | 228 € | 433 € | 5 s | 2,6 s |
| Serveur | Porte les pizzas prêtes jusqu'aux clients | 5 | 320 € | 640 € | 1 280 € | 2,5 s (pause) | 1 s (pause) |

- **Chef** : dès qu'un client attend une commande qui n'est ni en cuisson ni prête, il lance la cuisson au four (même four, même présentoir que le joueur) puis attend son délai avant de recommencer. Le joueur peut toujours cuisiner lui-même en parallèle.
- **Serveur** : il prend une pizza prête sur le présentoir, marche jusqu'au client correspondant (comptoir ou table), le sert (même paiement que si le joueur l'avait servi, pourboires et Critique compris) puis revient à son poste. Sa vitesse de marche augmente aussi avec son niveau (9 → 15 studs/s).
- Les employés sont des PNJ visibles sur la parcelle (toque blanche pour le Chef, gilet et nœud papillon pour le Serveur) avec leur nom et leur niveau au-dessus de la tête. Ils sont recréés au chargement de la fiche et retirés quand le joueur quitte.

### Améliorations du restaurant

En plus des trois axes historiques (four, comptoir, présentoir), `Config.Upgrades` définit trois améliorations :

| Amélioration | Effet par niveau au-dessus de 1 | Niveau max | Prix niv. 1 → 2 | Prix niv. 2 → 3 | Prix niv. 3 → 4 | Prix niv. 4 → 5 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Four rapide (`ovenSpeed`) | −8 % de temps de cuisson | 5 | 300 € | 900 € | 2 700 € | 8 100 € |
| Terrasse (`terrace`) | +1 table (et +1 client à la fois) | 3 | 450 € | 1 620 € | — | — |
| Pourboires (`tips`) | +25 % de pourboire | 5 | 400 € | 1 120 € | 3 136 € | 8 781 € |

- Le **Four rapide** multiplie le temps de cuisson de chaque commande (comptoir et Four rapide se cumulent) ; au niveau 5, la cuisson est 32 % plus courte.
- La **Terrasse** ajoute une table (avec sa place client) : 2 tables au niveau 1 (3 clients max), 3 tables au niveau 2, 4 tables au niveau 3 (5 clients max). La nouvelle table est construite et son invitation « Servir » est ajoutée dès l'achat.
- Les **Pourboires** multiplient le pourboire de base (`ServerConfig.getTip`) ; le résultat est arrondi à l'euro le plus proche et se cumule avec le Rush du Midi et l'Heure VIP.

### Événements dynamiques

`ServerConfig.Events` règle les événements, déclenchés par `EventService.luau` :

| Événement | Déclenchement | Effet |
| --- | --- | --- |
| **Rush du Midi** | 60 s après le démarrage, puis un toutes les 220 s | Pendant 75 s : intervalle entre clients ×0,55 (presque 2× plus de clients) et pourboires ×2,5 ; bannière, flash, son et compte à rebours dans le HUD |
| **Heure VIP** | 170 s après le démarrage, puis une toutes les 220 s | Pendant 75 s : chance de VIP ×2,5 et pourboires ×2 ; les clients VIP paient leur facture ×2 ; bannière, flash doré, son et compte à rebours |
| **Critique Gastronomique** | Toutes les 60 à 120 s environ, 65 % de chance, sur une parcelle active (essaie un autre joueur si la parcelle est pleine) | Un client spécial (haut-de-forme doré, panneau « ★ Critique ») qui paie **×3** (prix et pourboire) et ajoute **+5 ★** à la note du propriétaire si sa patience restante est strictement supérieure à 55 % au moment où il est servi ; sinon il paie normalement |

Le Rush du Midi et l'Heure VIP **alternent sans se chevaucher** : 75 s d'événement, 35 s de rythme normal, l'autre événement, 35 s de rythme normal, etc. (un événement global démarre toutes les 110 s).

Un Critique Gastronomique utilise une place libre comme un client normal (comptoir ou table) et commande parmi les recettes débloquées. Le propriétaire reçoit une bannière « Critique Gastronomique ! » à son arrivée, puis « Critique conquis ! » si le service est réussi.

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

Le temps d'attente visé passe progressivement de 10 secondes au niveau 1 à 30 minutes au niveau 50 :

**Attente = 10 + (1 800 − 10) × (niveau − 1) / (50 − 1)** (en secondes)

Le prix est calculé à partir de ce temps d'attente. On suppose que le joueur sert chaque pizza dès qu'elle est prête, soit une pizza toutes les 2 secondes :

**Prix = floor((gain par pizza / 2) × attente)**

Exemples (temps d'attente réel après arrondi du prix) :

| Niveau | Gain par pizza | Prix du niveau suivant | Temps d'attente |
| ---: | ---: | ---: | ---: |
| 1 | 5 € | 13 € (remise début de partie) | 5 s |
| 10 | 158 € | 26 763 € | 5 min 38 s (338 s) |
| 20 | 447 € | 157 362 € | 11 min 44 s (704 s) |
| 30 | 821 € | 438 983 € | 17 min 49 s (1 069 s) |
| 40 | 1 264 € | 906 726 € | 23 min 54 s (1 434 s) |
| 50 | 1 767 € | 1 590 300 € (niveau max, non achetable) | 30 min (1 800 s) |

Sur tous les niveaux 1 à 50, le temps d'attente visé reste compris entre 10 secondes et 30 minutes ; les premiers niveaux sont réduits par `Config.EarlyGame`.

> Cette formule est la référence de progression du four conservée dans `Config/Economy.luau`. Avec les recettes plus rentables, le temps réel pour acheter un niveau est plus court que cette attente visée.

### Commandes clients et service

Les clients arrivent devant l'entrée, puis marchent jusqu'au comptoir ou à une table libre de la terrasse. Chaque commande correspond à une recette de `Config.Recipes` (temps de cuisson et prix de base au comptoir / four niveau 1 : voir le tableau des recettes).

- **Choix de la commande** : tirage au hasard parmi les recettes débloquées par le propriétaire (`session.orders`). Débloquer une recette la rend disponible pour les prochains clients.
- **Prix payé** = `floor(prix de base × valeur de la pizza du four / 5)` : identique au prix de base au niveau 1, puis il suit la progression du four. Pour un Critique Gastronomique servi avec plus de 55 % de patience : prix et pourboire sont multipliés par 3 et +5 ★ sont ajoutées à la note. Pour un client VIP : facture ×2. Pour une pizza prise moins de 2,5 s après sa sortie du four (« Pizza chaude ») : facture +10 %.
- **Pourboire** = `floor((0,10 × prix de la commande + 3) × patience restante / patience totale × multiplicateur « Pourboires » × multiplicateur d'événement × multiplicateur de réputation + 0,5)` (événement : ×2,5 pendant le Rush du Midi, ×2 pendant l'Heure VIP ; bonus quotidiens, Prestige et VIP ×1,25 compris). Servir à la main avec au moins 70 % de patience ajoute +25 % (« Service éclair »).
- **Client VIP** : environ 15 % des clients (`VIP_CHANCE`), davantage avec une bonne ambiance et une note ≥ 4,5 ★ (jusqu'à ×1,6). Couronne et panneau dorés, bannière « Client VIP arrivé ! » et texte de gain doré ; facture ×2 et pourboire ×1,25.
- **Critique Gastronomique** : envoyé par `EventService`. Haut-de-forme doré, panneau « ★ Critique · … » et bannière « Critique Gastronomique ! » ; s'il est servi avec plus de 55 % de patience, il paie ×3 et ajoute 5 étoiles à la note.
- **Patience** : 30 secondes. Un client non servi à temps repart sans payer (sa cuisson est annulée et sa pizza retirée, y compris si un Serveur PNJ la portait).
- **Comptoir** : temps de cuisson = `max(6, 20 − 2 × (niveau − 1))` dixièmes de seconde pour une pizza « standard » ; le temps de chaque commande est multiplié par le même facteur (2 s au niveau 1, 1,8 s au niveau 2… 0,6 s au niveau 8). Prix = **60 × niveau** (remise début de partie aux premiers niveaux).
- **Four rapide** : le temps de cuisson de chaque commande est encore multiplié par `1 − 0,08 × (niveau − 1)` (niveau 1 = 1, niveau 5 = 0,68). Prix = `floor(300 × 3^(niveau − 1))`.
- **Présentoir** : capacité = `2 + niveau` pizzas cuites en attente (3 au niveau 1, 7 au niveau 5). Prix = **80 × niveau** (remise début de partie aux premiers niveaux).
- **Terrasse** : nombre de tables = `2 + (niveau − 1)` (2 à 4 tables), soit 3 à 5 clients simultanés avec le comptoir. Prix = `floor(450 × 3,6^(niveau − 1))`.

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
| `cook` | Réussir 8 / 20 / 40 cuissons | chaque pizza sortie du four |
| `rush` | Servir 3 / 8 clients pendant un événement | chaque client servi pendant le Rush du Midi ou l'Heure VIP |
| `fast` | Réussir 3 / 6 services éclair | chaque client servi à la main avec au moins 70 % de patience |
| `rating` | Atteindre ★ 4,0 / ★ 4,5 | note globale courante (lue en direct, sans progression à enregistrer) |

La progression est plafonnée à l'objectif et remise à zéro chaque jour UTC. Une quête terminée s'affiche en doré et se réclame avec `ClaimQuestReward` (le client envoie seulement l'identifiant ; le serveur vérifie qu'elle fait partie des 3 quêtes du jour, qu'elle est terminée et pas déjà réclamée). Le client est prévenu par `RetentionNotice` et par l'alerte `NotificationController.showQuestComplete`.

### Visite, avis et classement du serveur

- **Détection** : `ReviewService.luau` vérifie toutes les 0,5 s la position réelle de chaque joueur. S'il est dans la parcelle d'un autre joueur (carré de `Config.PLOT_SIZE` autour du centre de la parcelle), le client reçoit `ReviewState` (propriétaire, note moyenne, nombre d'avis, bonus de pourboires, droit de noter, fin du délai). Le bouton « ★ Laisser un avis » apparaît alors ; le panneau `ReviewPanel` permet de choisir 1 à 5 étoiles.
- **Envoi** : `SubmitReview` n'accepte qu'un entier de 1 à 5. Le serveur revérifie la position, refuse sa propre parcelle et applique un délai par couple visiteur/pizzeria (`Config.Reviews.cooldownSeconds`, 10 min) ainsi qu'un anti-spam de 0,5 s. L'historique des avis récents est sauvegardé dans la fiche (`reviews`) dès qu'un avis est accepté, avec les statistiques ; le délai survit donc aux reconnexions et à un arrêt brutal du serveur.
- **Effet** : chaque avis augmente la note moyenne du propriétaire (`LeaderboardService.addRating`). Bonus de pourboires = `clamp((moyenne − 3) / 2, 0, 1) × 25 %` : aucun bonus en dessous de 3 étoiles, +12,5 % à 4 étoiles, +25 % à 5 étoiles. La note globale (avis + ambiance) donne aussi un bonus de chance VIP : ×1 en dessous de ★ 4,0, jusqu'à ×1,6 à partir de ★ 4,5 (`ServerConfig.getRatingVipFactor`). Le propriétaire reçoit une bannière « Nouvel avis ! », le visiteur un remerciement, et l'avis fait avancer une éventuelle quête « Donner un avis ».
- **Classement** : `LeaderboardService.luau` conserve le chiffre d'affaires total, la somme des étoiles et le nombre d'avis (`stats` dans la fiche). Toutes les 10 secondes (`ServerConfig.LEADERBOARD_REFRESH_SECONDS`), il calcule le Top 5 des parcelles actives par chiffre d'affaires, par note globale (avis + ambiance) et par prestige, met à jour le panneau `SurfaceGui` `LeaderboardBoard` (part `18 × 10 × 0.6` placée derrière la zone d'apparition, face aux parcelles) et envoie `LeaderboardUpdate` à tous les clients uniquement si le classement a changé (le cache `lastPayload` est renvoyé aux nouveaux clients). Le classement est local au serveur : aucun OrderedDataStore ni appel `GetNameFromUserIdAsync`, les pseudos viennent des joueurs présents et les tables par joueur sont nettoyées au départ.

### Ambiance, propreté et vitesse de service

Le serveur calcule pour chaque parcelle une **note d'ambiance** (1 à 5 étoiles) à partir de trois éléments (`ServerConfig.Ambiance`) :

- **Vitesse de service** (45 %) : moyenne des 12 derniers clients (1 = servi avec toute sa patience, 0 = parti sans payer) ;
- **Propreté** (25 %) : part des tables sans assiettes sales. Un client servi à une table y laisse des assiettes (`DirtyDishes`) : le propriétaire peut les débarrasser avec l'invitation « Débarrasser » (ou elles disparaissent seules après 35 s) ;
- **Déco** (30 %) : améliorations, recettes débloquées et Rebirths.

Cette note d'ambiance compte comme 2 avis virtuels dans la **note globale** (`ServerConfig.getCombinedRating`), module le **pourboire** (×0,85 à ×1,25), la **fréquence des clients** (intervalle ×1,25 à ×0,65) et la **chance de VIP** (×0,75 à ×1,4). Le rush d'ouverture des 180 premières secondes divise encore l'intervalle par 0,55, et le Rush du Midi par 0,55. Le HUD affiche en permanence la note et ses trois composantes (Service, Propreté, Déco) ainsi que le bonus VIP.

### Prestige / Rebirth : « Ouvrir une nouvelle franchise »

Une fois les améliorations clés terminées (four 20, comptoir 8, présentoir 5, Four rapide 5, terrasse 3, pourboires 5) et le seuil de cash atteint (`Config.getPrestigeCost(rebirths)` : 75 000 € au premier Rebirth, ×1,65 par Rebirth, 20 Rebirths maximum), le joueur peut ouvrir une nouvelle franchise depuis le bouton **★ Prestige** (panneau `PrestigePanel`, confirmation en deux temps, demande `RequestPrestige`).

- **Réinitialisé** : cash, améliorations, recettes débloquées, employés et décor de la pizzeria (reconstruite par `PlotBuilder` au même emplacement).
- **Conservé** : Rebirths, multiplicateurs de revenus, Jetons Étoile, perks permanents, cosmétiques, gamepasses, quêtes, série quotidienne, avis, statistiques et classement.
- **Revenus permanents** : +25 % par Rebirth jusqu'à 10, puis +10 % par Rebirth (×4,5 à 20 Rebirths).
- **Jetons Étoile** : 3 au premier Prestige, +1 tous les 2 Rebirths déjà effectués. Ils s'achètent dans le panneau Prestige en perks permanents (`Config.PRESTIGE_PERKS`) : Équipe étoilée (+12 % employés/niv., max 5), Pourboires VIP (+15 %/niv., max 5), Four de maître (−6 % cuisson/niv., max 4), Prime de franchise (+300 € au départ/niv., max 3), Enseigne dorée (4 ✦) et Enseigne néon (8 ✦).
- **Sécurité** : `performPrestige` vérifie prérequis, cash, distance, cooldown (6 s) et verrou par joueur, puis sauvegarde immédiatement dans le DataStore. Il est refusé sur une parcelle en chantier (`plotKind ~= "legacy"`, « Termine d'abord le chantier de ta pizzeria. »). L'achat d'un perk (`RequestPrestigePerk`) est validé de la même façon.
- **Célébration** : `PrestigeCelebration` déclenche l'overlay plein écran, les confettis et le flash doré (`EffectsController`), les sons (`AudioController`) et une notification.
- **Classement** : `LeaderboardService` affiche trois colonnes (chiffre d'affaires, note globale avis + ambiance, prestige/Rebirths) et envoie `byPrestige` aux clients.

### Événement « Heure VIP » et début de partie

- **Heure VIP** (`EventService`) : après 170 s, puis toutes les 220 s pendant 75 s, les pourboires sont ×2 et la chance de VIP est ×2,5. Elle alterne avec le Rush du Midi (35 s d'écart entre deux événements, aucun chevauchement).
- **Début de partie** (parcelles legacy, anciens joueurs) : les améliorations de base (four, comptoir, présentoir) sont moins chères aux niveaux 1 à 5 (`Config.getEarlyDiscount`), le premier client arrive plus vite (1 s) et un rush d'ouverture accélère les clients pendant 180 s (intervalle ×0,55). Le premier achat (four niveau 2 à 13 €) est atteignable en moins de 30 s, et le Chef est recrutable dès 120 €.

### Chantier de départ (nouveaux joueurs)

Un nouveau joueur démarre avec **0 €** et un **terrain entièrement vide** (aucun bâtiment, four, comptoir, présentoir ni table), avec la zone `base` ouverte et aucun contrat validé. Aucun client n'arrive et aucune recette n'est achetable avant le four. Sa progression passe par six contrats de lancement, validés dans l'ordre :

1. **Déblayer le terrain** (`clear_lot`) : toucher les 4 tas de gravats → +30 €.
2. **Tracer la dalle** (`trace_slab`) : toucher les 3 piquets → +30 €.
3. **Poser la première pierre** (`first_stone`) : construire la fondation, offerte pendant ce contrat (invitation « Construire » sur l'aperçu au sol) → +20 €.
4. **Élever les murs** (`raise_walls`) : acheter les murs au bouton physique « Murs · 25 € » → +30 €.
5. **Installer la cuisine** (`kitchen`) : acheter le four (« Four · 40 € ») puis le comptoir (« Comptoir · 25 € »), dans l'ordre choisi → +30 €.
6. **Ouvrir le service** (`open_service`) : acheter le présentoir (« Présentoir · 20 € ») et recruter le Chef niveau 1 au poste du Chef (« Recruter · Offert »), dans l'ordre choisi → +20 €.

Solde final prévu : **50 €** (160 € de récompenses − 110 € de constructions). Chaque repère se touche dans n'importe quel ordre, une seule fois ; le panneau « CHANTIER », la ligne du HUD et le guide indiquent le contrat en cours et le compteur (ex. « Déblayer le terrain (2/4) »). Chaque récompense n'est versée qu'une fois, est validée côté serveur et sauvegardée immédiatement ; un repère touché seul est sauvegardé après 1,5 s et au plus tard au départ. Un joueur qui se reconnecte en plein contrat retrouve ses repères touchés.

Depuis la PR #3, les contrats 3 à 6 se jouent avec des **boutons physiques** posés sur la parcelle : un socle avec `ProximityPrompt` par construction du contrat actif (prix fixé par le serveur, 0 € affiché « Offert » pour la fondation) et un poste pour le Chef. Un bouton n'apparaît que si la construction est demandée ou offerte par le contrat en cours et pas encore possédée ; les constructions optionnelles (fenêtres, porte, toiture, éclairage, tables, décor, extensions) ne sont jamais proposées pendant le chantier et ne bloquent jamais les contrats obligatoires. Le Chef niveau 1 n'est offert que pendant `open_service`, une seule fois. Chaque interaction est validée côté serveur (propriétaire, parcelle `startup`, distance, anti-spam, contrat actif, prérequis, prix du catalogue, argent) ; l'achat construit l'élément, débite le prix, valide le contrat (récompense unique), met à jour le HUD et le panneau, puis est sauvegardé immédiatement. À la reconnexion, seuls les éléments possédés absents de la parcelle sont reconstruits (sans doublon).

Depuis la PR4, chaque construction achetée (fondation, murs, four, comptoir, présentoir) se monte **progressivement** sur la parcelle : le serveur construit le modèle final, enregistre immédiatement la possession (débit, contrat, récompense, sauvegarde), puis révèle ses pièces étape par étape en environ une seconde, avec un fondu court et une petite poussière de chantier. La fondation montre d'abord le terrain préparé (coffrage et piquets) puis la dalle terminée ; les murs apparaissent du fond vers la façade et l'entrée ; le four montre l'emplacement préparé, la structure puis le four terminé (bouche et flammes) ; le comptoir et le présentoir se montent en trois étapes (structure, plan de travail ou vitrine, finitions ou présentation). L'animation est purement visuelle, côté serveur, limitée à la parcelle du joueur et non bloquante : le joueur peut continuer à jouer pendant qu'elle se déroule. Une construction payée reste acquise même si l'animation est interrompue (déconnexion, arrêt du serveur, erreur, rafraîchissement) : l'état final est réappliqué. À la reconnexion, les constructions possédées sont reconstruites directement dans leur état final, sans rejouer d'animation. Les montants des contrats, les prix et le solde final de 50 € ne changent pas. Limites restantes : après `open_service`, le panneau affiche « Chantier terminé ! Le service ouvrira dans une prochaine mise à jour. » ; les parcelles sans chantier terminé n'ont pas encore de four ni de clients. Sur une parcelle en chantier, la boutique de l'ancien jeu, les améliorations et le Prestige sont refusés côté serveur.

Les **anciens joueurs** (`startup.legacy = true`) conservent leur restaurant complet : leur parcelle n'est jamais reconstruite en terrain vide et ils ne rejouent aucun contrat.

### Sauvegardes existantes

Les fiches sont en **version 7** : les champs historiques (`money`, `upgrades`, `employees`, `recipes`, reçus d'achat, `daily`, `quests`, `stats`, `reviews`, `prestige`) restent dans `data`, et les champs de la refonte tycoon (`constructions`, `zones`, `startup`) sont dans le bloc `v7` de l'enregistrement. Le détail complet (format, sécurité, sauvegarde de secours) est dans [SAUVEGARDE_V7.md](SAUVEGARDE_V7.md). Les anciennes fiches sont migrées automatiquement au chargement, après copie dans une sauvegarde de secours `Player_<UserId>_v6_backup` qui n'est jamais écrasée :
- version 1 (argent + niveau du four) : le niveau du four est conservé, tout le reste prend sa valeur par défaut ;
- version 2 (argent + four, comptoir, présentoir) : ces trois niveaux sont conservés ; les nouvelles améliorations repartent au niveau 1, aucun employé n'est recruté et seule Margherita est débloquée ;
- version 3 : les améliorations, employés et recettes déjà enregistrés sont conservés ; les reçus absents sont initialisés à vide ;
- version 4 : tout est conservé ; `daily`, `quests`, `stats` et `reviews` sont initialisés (jamais réclamé, aucune quête, statistiques à zéro, aucun avis) ;
- versions 5 et 6 : tous les champs (améliorations récentes, prestige) sont conservés et les constructions historiques de la parcelle v1 sont reconstituées (`constructions`, zones `base` + `terrace`, contrats de lancement validés avec `startup.legacy = true`) ;
- un nouveau joueur démarre avec 0 €, un terrain vide (aucune construction), la zone de base, aucun contrat validé et aucun repère touché (`startup.spots = {}`).

Depuis la PR #2, le démarrage est un chantier : un nouveau joueur (`startup.legacy = false`) reçoit une parcelle vide construite par `PlotBuilder.buildStartupPlot`, avec ses contrats et ses repères sauvegardés dans `startup.spots`. Un ancien joueur (`startup.legacy = true`) garde sa parcelle complète construite par `PlotBuilder.buildPlot`.

Nettoyage à la sauvegarde : `lastClaimAt` dans le futur est ramené à l'heure actuelle, `day` est borné à 1–7, seules les quêtes de `ServerConfig.QUESTS` sont gardées (progression bornée à leur objectif), `ratingSum` est plafonné à 5 × `ratingCount`, et seuls les avis encore dans le délai de 10 minutes sont conservés (clés `UserId` numériques uniquement).

---

## 👥 Multijoueur

Chaque joueur possède une parcelle indépendante et ne peut servir que les pizzas de son propre four.

- **6 parcelles** sont disponibles par serveur par défaut.
- Les parcelles sont attribuées automatiquement à l'arrivée.
- Si toutes les parcelles sont occupées, les joueurs supplémentaires rejoignent une file d'attente.
- Lorsqu'un joueur quitte la partie, sa parcelle est libérée et attribuée au prochain joueur en attente.
- La largeur du sol s'adapte automatiquement au nombre de parcelles configuré.

Les tests multijoueurs peuvent être effectués directement dans Roblox Studio avec un serveur local et plusieurs clients.
