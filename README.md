# Tycoon Pizzeria 🍕

Jeu Roblox (Luau) — **étapes 1 à 3** : une parcelle par joueur, un four à pizza qui cuit des pizzas, un joueur qui les sert pour gagner de l'argent, un bouton pour améliorer le four, l'argent affiché dans `leaderstats`, et la sauvegarde de l'argent et du niveau du four.

## Tester le jeu

1. Ouvre `PizzeriaTycoon.rbxlx` dans Roblox Studio.
2. Clique sur **Play** (F5). Tu apparais sur ta parcelle, devant ton four.
3. Le four cuit une pizza toutes les 2 secondes (3 pizzas au maximum). Quand une pizza est prête, une invitation **Servir** apparaît sur le four ; appuie dessus (touche E, manette ou bouton tactile) : la pizza disparaît et tu gagnes 5 €. Le présentoir à droite du four montre les pizzas prêtes.
4. À 25 €, le bouton **Améliorer** devient actif.
5. Après l'achat : le four passe au niveau 2 et chaque pizza servie rapporte 10 €. Le prix suivant est 50 €.
6. Les pizzas prêtes et la cuisson en cours ne sont pas sauvegardées : au retour, le four repart à 0 pizza.

Pour tester sur téléphone : dans Studio, ouvre l'émulateur d'appareils (onglet **Test**, ou le bouton d'appareil à côté de Play selon ta version), puis choisis un téléphone. Le HUD s'adapte aux petits écrans : la carte est plus compacte (le titre « TON ARGENT » et le séparateur sont cachés, le texte des pizzas tient sur une seule ligne) et le bouton **Améliorer** garde 48 pixels de haut pour rester facile à toucher. L'invitation « Servir » fonctionne aussi au toucher.

Pour tester à plusieurs : lance un test local avec 2 joueurs ou plus (option « Local Server » de Studio ; le bouton se trouve à côté de Play selon ta version). Chaque joueur reçoit sa propre parcelle et ne peut servir que son propre four. Un serveur accepte 6 parcelles à la fois (`MAX_PLOTS` dans `Config`). Si un 7e joueur arrive, il attend : le HUD affiche « En attente d'une parcelle… », et il reçoit la parcelle du premier joueur qui part.

## Sauvegarde (DataStore)

L'argent et le niveau du four sont **sauvegardés** dans le stockage de Roblox (DataStore). Chaque joueur a sa propre fiche, rangée sous la clé `"Player_" .. UserId` (jamais le pseudo). Le serveur sauvegarde au départ du joueur, à l'arrêt du serveur et toutes les 90 secondes. Au retour, le joueur retrouve son argent et son four. Les pizzas prêtes et la cuisson en cours ne sont pas sauvegardées : au retour, le four repart à 0 pizza.

Si le chargement échoue (mauvais réseau par exemple), le joueur peut quand même jouer, mais sa partie n'est **pas sauvegardée** pour cette session : ainsi, on n'écrase jamais ses vraies données avec des 0.

**Pour tester la sauvegarde dans Studio :**

1. Publie le jeu dans un lieu de test (menu **Fichier → Publier sur Roblox**). Le stockage ne marche que pour un jeu publié. Utilise un lieu de test : Studio lit et écrit les vraies données du jeu, donc n'active pas le réglage ci-dessous sur ton jeu en ligne.
2. Dans Studio, ouvre **Fichier → Paramètres de l'expérience → Sécurité** (File → Experience Settings → Security), active **Enable Studio Access to API Services**, puis clique sur **Enregistrer** (Save).
3. Lance **Play**, sers des pizzas, améliore le four, puis clique sur **Stop**.
4. Relance **Play** : ton argent et ton niveau de four doivent revenir. Tu peux aussi jouer avec un deuxième joueur : chacun garde sa propre fiche.

Sans l'étape 2, le chargement échoue : le HUD reste sur « Préparation de ta parcelle… » quelques secondes, puis le jeu démarre sans sauvegarde.

## Comment c'est rangé

| Fichier | Rôle |
| --- | --- |
| `src/ReplicatedStorage/Shared/Config.luau` | Tous les réglages : valeur d'une pizza, prix, délais de cuisson, taille et nombre de parcelles. |
| `ReplicatedStorage/Shared/Remotes/RequestUpgrade` (dans `default.project.json`) | Le message « je veux améliorer » envoyé par le client au serveur, sans aucun argument. |
| `src/ServerScriptService/TycoonServer.server.luau` | Les règles du jeu, côté serveur : parcelles, file d'attente, argent, vérification des achats, chargement et sauvegarde. |
| `src/ServerScriptService/PlotBuilder.luau` | Le décor, côté serveur : construit le sol, les bordures, le four, son enseigne, le présentoir à pizzas et l'invitation « Servir ». |
| `src/ServerScriptService/PlayerStore.luau` | La sauvegarde, côté serveur : charger et sauvegarder la fiche d'un joueur (DataStore), avec un verrou de session. |
| `src/StarterGui/HudGui.model.json` | L'interface (carte argent + bouton), visible et modifiable dans StarterGui. |
| `src/StarterPlayerScripts/Hud.client.luau` | Le client : affiche l'argent, le niveau et les pizzas prêtes, adapte la carte à la taille de l'écran, envoie la demande d'achat. |
| `src/Workspace/World.model.json` | Le sol et le point d'apparition. |

Règle appliquée partout : **le serveur décide de tout**. Le client n'envoie jamais de prix ni d'argent. Il lit `leaderstats.Argent` et les attributs `OvenLevel` et `ReadyPizzas` posés par le serveur. Servir une pizza passe par l'invitation `ServePrompt` du four : le serveur vérifie que le joueur est bien le propriétaire de la parcelle avant d'ajouter l'argent.

## Modifier le code avec Rojo (optionnel)

Le dossier est un projet [Rojo](https://rojo.space). Après une modification dans `src/`, reconstruis le fichier de jeu :

```bash
rojo build default.project.json -o PizzeriaTycoon.rbxlx
```

Ou en direct dans Studio avec le plugin Rojo : `rojo serve`.
