# 🍕 Pizzeria Tycoon

Un jeu de gestion multijoueur Roblox développé en **Luau** avec **Rojo**. Chaque joueur possède sa propre pizzeria, produit des pizzas dans son four, les sert pour gagner de l'argent et investit ses revenus dans des améliorations.

Le projet met l'accent sur une architecture maintenable, une économie contrôlée par le serveur, une sauvegarde persistante des joueurs et une interface adaptée aux différentes plateformes.

---

## Sommaire

- [Aperçu du jeu](#-aperçu-du-jeu)
- [Démarrage rapide](#-démarrage-rapide)
- [Validation du projet](#-validation-du-projet)
- [Structure du dépôt](#-structure-du-dépôt)
- [Où régler le jeu](#-où-régler-le-jeu)
- [Documentation](#-documentation)
- [Technologies](#-technologies)

---

## 🎮 Aperçu du jeu

Chaque joueur arrive dans sa propre parcelle et dispose d'un four à pizza. Des clients PNJ arrivent devant l'entrée avec une commande choisie parmi les recettes débloquées (Margherita au départ, puis Pepperoni, Diavola, Quattro Formaggi, Calzone et Tiramisu) et une barre de patience. Le joueur lance la cuisson au four, récupère la pizza cuite en main, puis la sert au client au comptoir ou à sa table. Le client mange, paie le prix de la commande et un pourboire selon sa patience restante, puis repart.

Cet argent permet d'améliorer trois axes historiques (four, comptoir, présentoir), de débloquer de nouvelles recettes, de recruter et d'améliorer des employés PNJ (Chef et Serveur) et d'acheter des améliorations du restaurant (Four rapide, Terrasse, Pourboires). Des événements dynamiques (Rush du Midi, Heure VIP, Critique Gastronomique) font varier les clients, les pourboires et les paiements, et un système de Prestige permet de repartir avec des bonus permanents. Les améliorations du four font également évoluer progressivement son apparence.

Le jeu comprend aussi une récompense quotidienne sur 7 jours, 3 quêtes du jour, des avis de visiteurs, un classement de serveur et une note d'ambiance (propreté, déco, vitesse de service).

## 🚀 Démarrage rapide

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

2. Reconstruisez le lieu Roblox à partir des sources :

   ~~~bash
   rojo build default.project.json -o PizzeriaTycoon.rbxlx
   ~~~

3. Ouvrez le fichier généré **PizzeriaTycoon.rbxlx** dans Roblox Studio et lancez une session avec **Play**.

`PizzeriaTycoon.rbxlx` est un fichier généré, exclu du dépôt par `.gitignore` : ne le modifiez pas dans Studio, car toute modification serait écrasée à la reconstruction suivante. Modifiez toujours les sources dans `src/`.

### Synchronisation en direct avec Rojo

Pour travailler directement depuis les fichiers du projet :

~~~bash
rojo serve
~~~

Connectez ensuite Roblox Studio au serveur Rojo à l'aide du plugin Rojo.

Le test des DataStores dans Studio est décrit dans [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#-tester-la-sauvegarde-dans-roblox-studio).

## ✅ Validation du projet

Les outils sont épinglés dans **`rokit.toml`** (Rojo, Selene, StyLua, luau-lsp, Lune) : `rokit install` les installe.

Commandes obligatoires, à lancer depuis la racine du dépôt avant de livrer une modification :

~~~bash
# Reconstruit le lieu Roblox à partir de src/ (doit réussir sans erreur).
rojo build default.project.json -o PizzeriaTycoon.rbxlx

# Analyse statique Luau (règles Roblox) : 0 erreur, 0 avertissement.
selene src/ && selene tests/

# Vérifie le formatage sans modifier les fichiers.
stylua --check src/ && stylua --check tests/

# Tests hors Studio (catalogue, contrats, sauvegarde v7, migration v1 à v6, interface).
lune run tests/run.luau
~~~

Pour appliquer le formatage : `stylua src/ tests/`. Le guide des tests et de la migration est dans [docs/SAUVEGARDE_V7.md](docs/SAUVEGARDE_V7.md).

Si `luau-lsp` est installé, l'analyse de types se lance avec la carte des sources Rojo :

~~~bash
rojo sourcemap default.project.json -o sourcemap.json
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src/
~~~

`globalTypes.d.luau` contient les définitions de l'API Roblox (fichier fourni par l'extension VS Code de `luau-lsp` via sa commande de téléchargement des définitions Roblox) et n'est pas versionné. Le dépôt fournit `.luaurc` (mode strict par défaut pour `luau-lsp`), `selene.toml` et `stylua.toml`. Tous les fichiers `.luau` commencent par `--!strict`.

## 📁 Structure du dépôt

~~~text
robloxaaaaa/
├── default.project.json   # projet Rojo : assemble le lieu
├── rokit.toml             # outils épinglés (Rojo, Selene, StyLua, luau-lsp, Lune)
├── selene.toml            # analyse statique (règles Roblox)
├── stylua.toml            # style de code
├── .luaurc                # analyse Luau (mode strict)
├── .gitignore             # fichiers générés (dont PizzeriaTycoon.rbxlx)
├── REGLAGES.md            # réglages Studio (streaming, éclairage, World)
├── docs/                  # documentation détaillée et archive
├── tests/                 # tests hors Studio (Lune) : catalogue, migration, interface
└── src/                   # sources Luau et modèles Rojo
    ├── ReplicatedStorage/Shared/   # Config (partagé) + Remotes
    ├── ServerStorage/ServerConfig/ # réglages réservés au serveur
    ├── ServerScriptService/        # services serveur et PlotBuilder
    ├── StarterGui/HudGui.model.json
    ├── StarterPlayerScripts/       # Hud + Controllers client
    └── Workspace/World.model.json
~~~

Le détail de chaque dossier et de chaque fichier est dans [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#-structure-du-projet).

## ⚙️ Où régler le jeu

- Réglages partagés serveur + client : `src/ReplicatedStorage/Shared/Config/` (ré-exportés par `init.luau` sous le nom `Config`).
- Réglages réservés au serveur : `src/ServerStorage/ServerConfig/` (événements, monétisation, ambiance, quêtes, avis, anti-triche).
- Sons : identifiants regroupés dans `src/StarterPlayerScripts/Controllers/AudioController.luau`.

Le tableau complet des constantes est dans [docs/CONFIGURATION.md](docs/CONFIGURATION.md).

## 📚 Documentation

- [Gameplay, économie et progression](docs/GAMEPLAY.md) — fonctionnalités, recettes, employés, améliorations, Prestige, rétention, avis, classement et multijoueur.
- [Architecture, structure et sauvegarde](docs/ARCHITECTURE.md) — sauvegarde des données, structure complète du dépôt, architecture et sécurité.
- [Sauvegarde v7, migration et sauvegarde de secours](docs/SAUVEGARDE_V7.md) — format de la fiche v7, migration v1 à v6, copie de secours, garde anti-ancienne version et tests.
- [Configuration](docs/CONFIGURATION.md) — constantes modifiables.
- [Réglages Studio](REGLAGES.md) — streaming, éclairage et monde.
- [Audit final et checklist de test mobile](docs/AUDIT_FINAL.md) — goulots d'étranglement restants et tests à faire dans Studio et sur téléphone.
- [Plan d'origine du projet (archive)](docs/archive/plan.md) — document historique, peut différer du code actuel.

## 🧰 Technologies

- **Roblox Studio** — création et test de l'expérience.
- **Luau** — langage de programmation utilisé par Roblox.
- **Rojo** — gestion du projet Roblox depuis des fichiers.
- **DataStoreService** — persistance des données des joueurs.
- **RemoteEvent** et **UnreliableRemoteEvent** — communication entre le client et le serveur (les effets éphémères utilisent l'envoi non fiable).
- **Selene**, **StyLua** et **luau-lsp** — analyse statique, formatage et vérification des types.
- **Lune** et **Rokit** — tests hors Studio (`lune run tests/run.luau`) et installation des versions d'outils épinglées.
- **Git et GitHub** — versionnement et collaboration.

---

Développé avec 🍕 et Luau.
## Synchronisation avec Roblox Studio

Rojo est installé localement dans `.tools/rojo-7.8.1` et le projet utilise `default.project.json`.

1. Installer le plugin `Rojo.rbxm` dans Roblox Studio via `Plugins > Plugins Folder`, puis redémarrer Studio si nécessaire.
2. Dans VS Code, lancer la tâche `Rojo: démarrer la synchronisation` (`Terminal > Run Task`).
3. Dans Studio, ouvrir le plugin Rojo, choisir `Connect`, puis le port `34872`.

Les modifications de `src/` seront alors synchronisées automatiquement vers Studio. La tâche `Rojo: vérifier le build` permet de vérifier le projet sans connexion à Studio.
