--!strict
--[[
	Lanceur de tests hors Studio : lune run tests/run.luau
	Vérifie le catalogue et les emplacements, le schéma de sauvegarde v7, la migration v1 à v6,
	l'orchestration de la migration, l'interface de construction, les règles du chantier
	historique (compatibilité), les emplacements de construction (règles, config, sauvegarde),
	les hologrammes (détection, prix, textes sans symbole monétaire), la première boucle
	économique (kit gratuit, vente, réinvestissement) et la construction progressive
	(étapes ordonnées, interruptions, reconnexion, erreurs).
]]

local Harness = require("./harness")

type Spec = (Harness.Harness) -> ()

local specs: { { name: string, run: Spec } } = {
	{ name = "Catalogue et contrats de lancement", run = require("./catalog_spec") },
	{ name = "Schéma de sauvegarde v7 et migration", run = require("./schema_spec") },
	{ name = "Orchestration de la migration (stockage simulé)", run = require("./migration_spec") },
	{ name = "Interface de construction", run = require("./builder_spec") },
	{ name = "Chantier de départ : contrats, récompenses et sauvegarde", run = require("./startup_spec") },
	{ name = "Emplacements de construction : règles, config et sauvegarde", run = require("./construction_spec") },
	{ name = "Hologrammes : détection, prix et textes sans symbole monétaire", run = require("./hologram_spec") },
	{ name = "Première boucle économique : kit gratuit, vente et réinvestissement", run = require("./loop_spec") },
	{
		name = "Construction progressive : étapes, interruptions et reconstruction",
		run = require("./progression_spec"),
	},
	{
		name = "Nouvelle ville : grille 2x4, périmètre et sélection des terrains",
		run = require("./city_world_spec"),
	},
	{
		name = "Ville vivante : circulation, piétons, bâtiments et cycle jour/nuit",
		run = require("./city_living_spec"),
	},
}

local totalPassed = 0
local totalFailed = 0
local failedSuites = 0

for _, spec in specs do
	print("\n== " .. spec.name)
	local harness = Harness.new()
	spec.run(harness)
	if not harness:run() then
		failedSuites += 1
	end
	totalPassed += harness.passed
	totalFailed += harness.failed
end

print(string.format("\nRésultat : %d test(s) réussi(s), %d échec(s)", totalPassed, totalFailed))
if failedSuites > 0 then
	print(string.format("ÉCHEC : %d suite(s) en échec", failedSuites))
	-- Lune fournit « process » via son module intégré (absent de Roblox).
	local process = require("@lune/process")
	process.exit(1)
end
print("OK : tous les tests sont passés")
