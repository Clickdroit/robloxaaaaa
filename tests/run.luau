--!strict
--[[
	Lanceur de tests hors Studio : lune run tests/run.luau
	Vérifie le catalogue, les contrats de lancement, le schéma de sauvegarde v7, la migration
	v1 à v6, la sauvegarde de secours, l'orchestration de la migration, l'interface de
	construction, les règles du chantier de départ (PR #2 : repères, fondation offerte,
	récompenses uniques, sauvegarde des repères, reconnexion, ancien joueur), les boutons
	physiques de construction (PR #3 : prix, refus, Chef offert, reconstruction, solde 50 €) et
	la construction progressive (PR4 : étapes ordonnées, interruptions, reconnexion, erreurs).
]]

local Harness = require("./harness")

type Spec = (Harness.Harness) -> ()

local specs: { { name: string, run: Spec } } = {
	{ name = "Catalogue et contrats de lancement", run = require("./catalog_spec") },
	{ name = "Schéma de sauvegarde v7 et migration", run = require("./schema_spec") },
	{ name = "Orchestration de la migration (stockage simulé)", run = require("./migration_spec") },
	{ name = "Interface de construction", run = require("./builder_spec") },
	{ name = "Chantier de départ : contrats, récompenses et sauvegarde", run = require("./startup_spec") },
	{ name = "Boutons de construction : règles, prix, Chef et reconstruction", run = require("./construction_spec") },
	{
		name = "Construction progressive : étapes, interruptions et reconstruction",
		run = require("./progression_spec"),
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
