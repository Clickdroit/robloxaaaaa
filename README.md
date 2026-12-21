# Tycoon Pizzeria 🍕

Jeu Roblox (Luau) — **étapes 1, 2 et 4** : une parcelle aménagée par joueur (entrée avec auvent italien, comptoir, espace repas, allée centrale), un four à pizza qui évolue visuellement sur 4 paliers, un bouton pour améliorer le four, l'argent formaté (`1 250 €`) avec popups flottants et sons configurables, et la sauvegarde DataStore.

## Tester le jeu

1. Ouvre `PizzeriaTycoon.rbxlx` dans Roblox Studio.
2. Clique sur **Play** (F5). Tu apparais sur ta parcelle, devant ton four.
3. Toutes les 2 secondes, tu gagnes 5 €. À 25 €, le bouton **Améliorer** devient actif.
4. Après l'achat : le four passe au niveau 2 et rapporte 10 € toutes les 2 secondes. Le prix suivant est 50 €.

Pour tester sur téléphone : dans Studio, ouvre l'émulateur d'appareils (onglet **Test**, ou le bouton d'appareil à côté de Play selon ta version), puis choisis un téléphone. Le HUD s'adapte aux petits écrans : la carte est plus compacte (le titre « TON ARGENT » et le séparateur sont cachés) et le bouton **Améliorer** garde 48 pixels de haut pour rester facile à toucher.

Pour tester à plusieurs : lance un test local avec 2 joueurs ou plus (option « Local Server » de Studio ; le bouton se trouve à côté de Play selon ta version). Chaque joueur reçoit sa propre parcelle. Un serveur accepte 6 parcelles à la fois (`MAX_PLOTS` dans `Config`). Si un 7e joueur arrive, il attend : le HUD affiche « En attente d'une parcelle… », et il reçoit la parcelle du premier joueur qui part.

## Sauvegarde (DataStore)

L'argent et le niveau du four sont **sauvegardés** dans le stockage de Roblox (DataStore). Chaque joueur a sa propre fiche, rangée sous la clé `"Player_" .. UserId` (jamais le pseudo). Le serveur sauvegarde au départ du joueur, à l'arrêt du serveur et toutes les 90 secondes. Au retour, le joueur retrouve son argent et son four.

Si le chargement échoue (mauvais réseau par exemple), le joueur peut quand même jouer, mais sa partie n'est **pas sauvegardée** pour cette session : ainsi, on n'écrase jamais ses vraies données avec des 0.

**Pour tester la sauvegarde dans Studio :**

1. Publie le jeu dans un lieu de test (menu **Fichier → Publier sur Roblox**). Le stockage ne marche que pour un jeu publié. Utilise un lieu de test : Studio lit et écrit les vraies données du jeu, donc n'active pas le réglage ci-dessous sur ton jeu en ligne.
2. Dans Studio, ouvre **Fichier → Paramètres de l'expérience → Sécurité** (File → Experience Settings → Security), active **Enable Studio Access to API Services**, puis clique sur **Enregistrer** (Save).
3. Lance **Play**, gagne de l'argent, améliore le four, puis clique sur **Stop**.
4. Relance **Play** : ton argent et ton niveau de four doivent revenir. Tu peux aussi jouer avec un deuxième joueur : chacun garde sa propre fiche.

Sans l'étape 2, le chargement échoue : le HUD reste sur « Préparation de ta parcelle… » quelques secondes, puis le jeu démarre sans sauvegarde.

## Comment c'est rangé

| Fichier | Rôle |
| --- | --- |
| `src/ReplicatedStorage/Shared/Config.luau` | Tous les réglages : gain, prix, délais, taille et nombre de parcelles. |
| `ReplicatedStorage/Shared/Remotes/RequestUpgrade` (dans `default.project.json`) | Le message « je veux améliorer » envoyé par le client au serveur, sans aucun argument. |
| `src/ServerScriptService/TycoonServer.server.luau` | Les règles du jeu, côté serveur : parcelles, file d'attente, argent, vérification des achats, chargement et sauvegarde. |
| `src/ServerScriptService/PlotBuilder.luau` | Le décor, côté serveur : construit le sol, les bordures, le four et son enseigne. |
| `src/ServerScriptService/PlayerStore.luau` | La sauvegarde, côté serveur : charger et sauvegarder la fiche d'un joueur (DataStore), avec un verrou de session. |
| `src/StarterGui/HudGui.model.json` | L'interface (carte argent + bouton), visible et modifiable dans StarterGui. |
| `src/StarterPlayerScripts/Hud.client.luau` | Le client : affiche l'argent et le niveau, adapte la carte à la taille de l'écran, envoie la demande d'achat. |
| `src/Workspace/World.model.json` | Le sol et le point d'apparition. |

Règle appliquée partout : **le serveur décide de tout**. Le client n'envoie jamais de prix ni d'argent. Il lit `leaderstats.Argent` et l'attribut `OvenLevel` posés par le serveur.

## Modifier le code avec Rojo (optionnel)

Le dossier est un projet [Rojo](https://rojo.space). Après une modification dans `src/`, reconstruis le fichier de jeu :

```bash
rojo build default.project.json -o PizzeriaTycoon.rbxlx
```

Ou en direct dans Studio avec le plugin Rojo : `rojo serve`.
