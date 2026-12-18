# Tycoon Pizzeria 🍕

Jeu Roblox (Luau) — **étape 1** : une parcelle par joueur, un four à pizza qui rapporte de l'argent, un bouton pour améliorer le four, et l'argent affiché dans `leaderstats`.

## Tester le jeu

1. Ouvre `PizzeriaTycoon.rbxlx` dans Roblox Studio.
2. Clique sur **Play** (F5). Tu apparais sur ta parcelle, devant ton four.
3. Toutes les 2 secondes, tu gagnes 5 €. À 25 €, le bouton **Améliorer** devient actif.
4. Après l'achat : le four passe au niveau 2 et rapporte 10 € toutes les 2 secondes. Le prix suivant est 50 €.

Pour tester à plusieurs : lance un test local avec 2 joueurs ou plus (option « Local Server » de Studio ; le bouton se trouve à côté de Play selon ta version). Chaque joueur reçoit sa propre parcelle. Un serveur accepte 6 parcelles à la fois (`MAX_PLOTS` dans `Config`). Si un 7e joueur arrive, il attend : le HUD affiche « En attente d'une parcelle… », et il reçoit la parcelle du premier joueur qui part.

L'argent n'est **pas sauvegardé** pour l'instant : il repart à 0 à chaque nouvelle partie. La sauvegarde viendra dans une étape suivante.

## Comment c'est rangé

| Fichier | Rôle |
| --- | --- |
| `src/ReplicatedStorage/Shared/Config.luau` | Tous les réglages : gain, prix, délais, taille et nombre de parcelles. |
| `ReplicatedStorage/Shared/Remotes/RequestUpgrade` (dans `default.project.json`) | Le message « je veux améliorer » envoyé par le client au serveur, sans aucun argument. |
| `src/ServerScriptService/TycoonServer.server.luau` | Les règles du jeu, côté serveur : parcelles, file d'attente, argent, vérification des achats. |
| `src/ServerScriptService/PlotBuilder.luau` | Le décor, côté serveur : construit le sol, les bordures, le four et son enseigne. |
| `src/StarterGui/HudGui.model.json` | L'interface (carte argent + bouton), visible et modifiable dans StarterGui. |
| `src/StarterPlayerScripts/Hud.client.luau` | Le client : affiche l'argent et le niveau, envoie la demande d'achat. |
| `src/Workspace/World.model.json` | Le sol et le point d'apparition. |

Règle appliquée partout : **le serveur décide de tout**. Le client n'envoie jamais de prix ni d'argent. Il lit `leaderstats.Argent` et l'attribut `OvenLevel` posés par le serveur.

## Modifier le code avec Rojo (optionnel)

Le dossier est un projet [Rojo](https://rojo.space). Après une modification dans `src/`, reconstruis le fichier de jeu :

```bash
rojo build default.project.json -o PizzeriaTycoon.rbxlx
```

Ou en direct dans Studio avec le plugin Rojo : `rojo serve`.
