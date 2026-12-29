--!strict
--[[
	Tests du déblocage par emplacements (refonte holographique) :
	- règles pures ConstructionSlotRules : gardes, achat unique, prérequis, Prestige, prix
	  serveur, solde (gratuit ne débite rien), reconstruction idempotente, accès aux
	  améliorations / recettes / employés ;
	- configuration des emplacements (Config.ConstructionSlots) : un emplacement par
	  construction, disques cohérents et non chevauchants, hauteur du sol, modèles ;
	- sauvegarde v7 : marqueur startup.slots, persistance des installations et de l'argent,
	  joueur qui commence, chantier fini, joueur legacy, reconnexion pendant une construction
	  et après plusieurs achats.
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Constructions = Fixtures.Constructions
local Slots = Fixtures.ConstructionSlots
local Rules = require("../src/ServerScriptService/ConstructionSlotRules")
local SaveSchema = Fixtures.SaveSchema
local deps = Fixtures.deps
local NOW = Fixtures.NOW

local function makeGuard(overrides: { [string]: any }?): Rules.InteractionGuard
	local guard: Rules.InteractionGuard = {
		ownerMatches = true,
		plotKind = "startup",
		nearEnough = true,
		cooldownReady = true,
		legacy = false,
	}
	if overrides then
		for key, value in overrides do
			(guard :: any)[key] = value
		end
	end
	return guard
end

local function ownedWith(ids: { string }): { [string]: boolean }
	local owned = Constructions.createOwned()
	for _, id in ids do
		owned[id] = true
	end
	return owned
end

local function copyOwned(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for id, value in source do
		copy[id] = value == true
	end
	return copy
end

return function(h)
	h:add("emplacements : un disque par construction, cohérent et dans le terrain", function()
		local seen: { [string]: boolean } = {}
		Assert.equal(#Slots.SLOTS, #Constructions.LIST)
		for _, slot in Slots.SLOTS do
			Assert.truthy(Constructions.ById[slot.id] ~= nil, "emplacement inconnu : " .. slot.id)
			Assert.falsy(seen[slot.id], "emplacement en double : " .. slot.id)
			seen[slot.id] = true
			Assert.equal(Slots.get(slot.id), slot)
			Assert.finite(slot.x, slot.id .. " x")
			Assert.finite(slot.z, slot.id .. " z")
			Assert.finite(slot.radius, slot.id .. " rayon")
			Assert.truthy(slot.radius >= 1.2 and slot.radius <= 3, slot.id .. " : rayon déraisonnable")
			local half = 16
			Assert.truthy(math.abs(slot.x) + slot.radius <= half, slot.id .. " : hors terrain en x")
			Assert.truthy(math.abs(slot.z) + slot.radius <= half, slot.id .. " : hors terrain en z")
			Assert.isNil(string.find(slot.id, "€", 1, true))
		end
		for _, def in Constructions.LIST do
			Assert.truthy(seen[def.id] == true, "construction sans emplacement : " .. def.id)
			local modelName = Slots.MODEL_NAMES[def.id]
			Assert.truthy(type(modelName) == "string" and #modelName > 0, "modèle manquant pour " .. def.id)
			-- Un seul emplacement par construction, avec un nom de modèle unique.
			for _, other in Constructions.LIST do
				if other.id ~= def.id then
					Assert.truthy(Slots.MODEL_NAMES[other.id] ~= modelName, "modèle en double : " .. modelName)
				end
			end
		end
		Assert.isNil(Slots.get("inconnu"))
		-- Les disques ne se chevauchent pas (le joueur ne peut viser qu'un seul emplacement).
		for i, a in Slots.SLOTS do
			for j = i + 1, #Slots.SLOTS do
				local b = Slots.SLOTS[j]
				local distance = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
				Assert.truthy(
					distance > a.radius + b.radius,
					string.format("%s et %s se chevauchent (%.2f <= %.2f)", a.id, b.id, distance, a.radius + b.radius)
				)
			end
		end
		Assert.truthy(Slots.DETECT_RANGE >= 6, "portée de détection trop faible")
		Assert.truthy(Slots.SERVER_TOLERANCE > 0, "tolérance serveur absente")
		Assert.truthy(Slots.CHARACTER_ROOT_HEIGHT > 0, "hauteur de personnage absente")
		Assert.truthy(Slots.VERTICAL_TOLERANCE > 0, "tolérance verticale absente")
		Assert.truthy(Slots.ACTION_COOLDOWN > 0, "anti-spam absent")
	end)

	h:add("emplacements : hauteur du sol et position physique", function()
		Assert.equal(Slots.PLOT_TOP, 0.4)
		Assert.equal(Slots.SLAB_TOP, 0.7)
		Assert.equal(Slots.getFloorY(0, -5.5, false), 0.4)
		Assert.equal(Slots.getFloorY(0, -5.5, true), 0.7)
		Assert.equal(Slots.getFloorY(0, 12, true), 0.4)
		Assert.equal(Slots.getFloorY(13, -5.5, true), 0.4)
		local center = { x = 10, y = 0, z = -3 }
		local ovenSlot = Slots.get("oven") :: any
		local pos = Slots.getPadPosition(ovenSlot, center, true)
		Assert.equal(pos.x, 10 + ovenSlot.x)
		Assert.equal(pos.y, 0.7)
		Assert.equal(pos.z, -3 + ovenSlot.z)
		local front = Slots.getPadPosition(Slots.get("foundation") :: any, center, true)
		Assert.equal(front.y, 0.4)
		-- Distance horizontale et présence sur l'emplacement.
		local slot = { id = "test", x = 0, z = 0, radius = 2 }
		Assert.equal(Slots.horizontalDistance(3, 4, slot), 5)
		Assert.truthy(Slots.isOnSlot(1.5, 1.0, slot))
		Assert.falsy(Slots.isOnSlot(2.1, 0, slot))
	end)

	h:add("emplacements : tolérance verticale, pas de déblocage depuis le toit", function()
		-- Le personnage debout a son HumanoidRootPart à ~3 studs au-dessus du sol.
		local rootHeight = Slots.CHARACTER_ROOT_HEIGHT
		local floorGround = 0.4
		local floorSlab = 0.7
		Assert.truthy(Slots.isWithinVerticalTolerance(floorGround + rootHeight, floorGround))
		Assert.truthy(Slots.isWithinVerticalTolerance(floorSlab + rootHeight, floorSlab))
		-- Un petit saut reste accepté ; un joueur sur le toit ou sous le terrain est refusé.
		Assert.truthy(Slots.isWithinVerticalTolerance(floorSlab + rootHeight + 1.5, floorSlab))
		Assert.falsy(Slots.isWithinVerticalTolerance(floorSlab + rootHeight + 10, floorSlab))
		Assert.falsy(Slots.isWithinVerticalTolerance(floorGround - 1, floorGround))
		-- Bornes exactes verrouillées : 0,5 et 5,5 studs au-dessus du sol sont acceptés,
		-- juste au-delà est refusé.
		local minOffset = rootHeight - Slots.VERTICAL_TOLERANCE
		local maxOffset = rootHeight + Slots.VERTICAL_TOLERANCE
		Assert.equal(minOffset, 0.5)
		Assert.equal(maxOffset, 5.5)
		Assert.truthy(Slots.isWithinVerticalTolerance(floorSlab + minOffset, floorSlab))
		Assert.falsy(Slots.isWithinVerticalTolerance(floorSlab + minOffset - 0.01, floorSlab))
		Assert.truthy(Slots.isWithinVerticalTolerance(floorSlab + maxOffset, floorSlab))
		Assert.falsy(Slots.isWithinVerticalTolerance(floorSlab + maxOffset + 0.01, floorSlab))
		-- Valeurs invalides : jamais acceptées.
		Assert.falsy(Slots.isWithinVerticalTolerance(0 / 0, floorGround))
		Assert.falsy(Slots.isWithinVerticalTolerance(floorGround + rootHeight, 0 / 0))

		-- Règle complète serveur (horizontale + hauteur) sur l'emplacement du four.
		local ovenSlot = Slots.get("oven") :: any
		local center = { x = 0, y = 0, z = 0 }
		local slabFloor = Slots.getFloorY(ovenSlot.x, ovenSlot.z, true)
		Assert.equal(slabFloor, floorSlab)
		local standingY = slabFloor + rootHeight
		Assert.truthy(Slots.isWithinReach(ovenSlot.x, standingY, ovenSlot.z, ovenSlot, center, true))
		-- Bornes exactes sur la dalle : 0,5 et 5,5 studs acceptés, juste au-delà refusé.
		Assert.truthy(Slots.isWithinReach(ovenSlot.x, slabFloor + minOffset, ovenSlot.z, ovenSlot, center, true))
		Assert.falsy(Slots.isWithinReach(ovenSlot.x, slabFloor + minOffset - 0.01, ovenSlot.z, ovenSlot, center, true))
		Assert.truthy(Slots.isWithinReach(ovenSlot.x, slabFloor + maxOffset, ovenSlot.z, ovenSlot, center, true))
		Assert.falsy(Slots.isWithinReach(ovenSlot.x, slabFloor + maxOffset + 0.01, ovenSlot.z, ovenSlot, center, true))
		-- Debout sur le toit (même x/z, hauteur très supérieure) : refusé.
		Assert.falsy(Slots.isWithinReach(ovenSlot.x, standingY + 10, ovenSlot.z, ovenSlot, center, true))
		-- Hors du rayon horizontal, même à la bonne hauteur : refusé.
		local edge = ovenSlot.radius + Slots.SERVER_TOLERANCE
		Assert.truthy(Slots.isWithinReach(ovenSlot.x + edge - 0.05, standingY, ovenSlot.z, ovenSlot, center, true))
		Assert.falsy(Slots.isWithinReach(ovenSlot.x + edge + 0.05, standingY, ovenSlot.z, ovenSlot, center, true))
		-- Sans fondation, le sol de terre est utilisé (racine à 3,4 studs).
		Assert.truthy(Slots.isWithinReach(ovenSlot.x, floorGround + rootHeight, ovenSlot.z, ovenSlot, center, false))
		Assert.falsy(Slots.isWithinReach(ovenSlot.x, floorGround + rootHeight + 6, ovenSlot.z, ovenSlot, center, false))
		-- Emplacement hors dalle (fondation) : le sol de terre reste utilisé même si la dalle
		-- existe. À la borne basse de la terre (0,9), la dalle (0,7) refuserait ce joueur.
		local foundationSlot = Slots.get("foundation") :: any
		Assert.equal(Slots.getFloorY(foundationSlot.x, foundationSlot.z, true), floorGround)
		Assert.truthy(
			Slots.isWithinReach(
				foundationSlot.x,
				floorGround + minOffset,
				foundationSlot.z,
				foundationSlot,
				center,
				true
			)
		)
		Assert.falsy(
			Slots.isWithinReach(
				foundationSlot.x,
				floorGround + minOffset - 0.01,
				foundationSlot.z,
				foundationSlot,
				center,
				true
			)
		)
		-- Parcelle décalée dans le monde : la hauteur du centre de la parcelle compte.
		local shifted = { x = 10, y = 5, z = -3 }
		local worldFloor = shifted.y + slabFloor
		Assert.truthy(
			Slots.isWithinReach(
				shifted.x + ovenSlot.x,
				worldFloor + rootHeight,
				shifted.z + ovenSlot.z,
				ovenSlot,
				shifted,
				true
			)
		)
		Assert.falsy(
			Slots.isWithinReach(
				shifted.x + ovenSlot.x,
				shifted.y + standingY + 10,
				shifted.z + ovenSlot.z,
				ovenSlot,
				shifted,
				true
			)
		)
	end)

	h:add("emplacements : gardes d'interaction (propriétaire, parcelle, legacy, distance, anti-spam)", function()
		Assert.isNil(Rules.checkInteraction(makeGuard()))
		Assert.equal(Rules.checkInteraction(makeGuard({ ownerMatches = false })), "owner")
		Assert.equal(Rules.checkInteraction(makeGuard({ plotKind = "legacy" })), "plot")
		Assert.equal(Rules.checkInteraction(makeGuard({ legacy = true })), "legacy")
		Assert.equal(Rules.checkInteraction(makeGuard({ nearEnough = false })), "distance")
		Assert.equal(Rules.checkInteraction(makeGuard({ cooldownReady = false })), "cooldown")
		-- Ordre des gardes : un non-propriétaire est refusé avant tout le reste.
		Assert.equal(
			Rules.checkInteraction(makeGuard({ ownerMatches = false, plotKind = "legacy", legacy = true })),
			"owner"
		)
	end)

	h:add("règles : prix lu dans le catalogue serveur", function()
		Assert.equal(Rules.getPrice(Constructions, "oven"), 0)
		Assert.equal(Rules.getPrice(Constructions, "foundation"), 120)
		Assert.equal(Rules.getPrice(Constructions, "terrace"), 1_500)
		Assert.isNil(Rules.getPrice(Constructions, "inconnu"))
		-- Un prix aberrant dans un catalogue est refusé (jamais dépensé).
		local broken: any = {
			LIST = { { id = "x", price = -10, minPrestige = 0 } },
			ById = { x = { id = "x", price = -10, minPrestige = 0 } },
			prerequisitesMet = function(): boolean
				return true
			end,
		}
		Assert.isNil(Rules.getPrice(broken, "x"))
		Assert.equal(Rules.checkUnlock(broken, "x", {}, 100, 0), "price")
	end)

	h:add("règles : déblocage gratuit sans débit, payant avec solde suffisant", function()
		local owned = ownedWith({})
		Assert.isNil(Rules.checkUnlock(Constructions, "oven", owned, 0, 0))
		Assert.isNil(Rules.checkUnlock(Constructions, "counter", owned, 0, 0))
		-- Affichage : le présentoir exige le comptoir.
		Assert.equal(Rules.checkUnlock(Constructions, "display", owned, 0, 0), "prerequisites")
		owned.counter = true
		Assert.isNil(Rules.checkUnlock(Constructions, "display", owned, 0, 0))
		-- Déjà possédé : jamais rachetable une seconde fois.
		owned.oven = true
		owned.display = true
		Assert.equal(Rules.checkUnlock(Constructions, "oven", owned, 1_000_000, 10), "owned")
		Assert.equal(Rules.checkUnlock(Constructions, "display", owned, 1_000_000, 10), "owned")
		-- Identifiant inconnu.
		Assert.equal(Rules.checkUnlock(Constructions, "inconnu", owned, 100, 0), "unknown")
		-- Payant : solde insuffisant puis suffisant.
		Assert.equal(Rules.checkUnlock(Constructions, "foundation", owned, 119, 0), "money")
		Assert.isNil(Rules.checkUnlock(Constructions, "foundation", owned, 120, 0))
		-- Prérequis contrôlés avant le solde et le Prestige.
		Assert.equal(Rules.checkUnlock(Constructions, "walls", owned, 0, 0), "prerequisites")
		owned.foundation = true
		Assert.equal(Rules.checkUnlock(Constructions, "walls", owned, 0, 0), "money")
		Assert.isNil(Rules.checkUnlock(Constructions, "walls", owned, 250, 0))
		-- Un déblocage gratuit ne demande aucun solde, même avec un compte à 0.
		owned.counter = false
		Assert.isNil(Rules.checkUnlock(Constructions, "counter", ownedWith({}), 0, 0))
	end)

	h:add("règles : dépendances et Prestige", function()
		-- storage : fondation + murs, puis solde suffisant (aucun Prestige exigé : le Prestige
		-- n'est pas encore ouvert sur les parcelles startup, le contenu reste atteignable).
		local owned = ownedWith({ "foundation", "walls" })
		Assert.isNil(Rules.checkUnlock(Constructions, "storage", owned, 3_000, 0))
		Assert.equal(Rules.checkUnlock(Constructions, "storage", owned, 2_999, 0), "money")
		-- proKitchen : roof + four + comptoir + présentoir.
		local pro = ownedWith({ "foundation", "walls", "roof", "oven", "counter", "display" })
		Assert.isNil(Rules.checkUnlock(Constructions, "proKitchen", pro, 6_000, 0))
		Assert.equal(Rules.checkUnlock(Constructions, "proKitchen", pro, 5_999, 0), "money")
		-- diningRoom : roof + tables + lighting + terrace.
		local dining = ownedWith({ "foundation", "walls", "roof", "tables", "lighting", "terrace" })
		Assert.isNil(Rules.checkUnlock(Constructions, "diningRoom", dining, 10_000, 0))
		Assert.equal(Rules.checkUnlock(Constructions, "diningRoom", dining, 9_999, 0), "money")

		-- La règle de Prestige reste active et testée avec un catalogue qui en exige :
		-- prérequis remplis, Prestige insuffisant ou invalide → refus « prestige ».
		local prestigeCatalog: any = {
			LIST = { { id = "vip", price = 100, minPrestige = 2 } },
			ById = { vip = { id = "vip", price = 100, minPrestige = 2 } },
			prerequisitesMet = function(): boolean
				return true
			end,
		}
		Assert.equal(Rules.checkUnlock(prestigeCatalog, "vip", {}, 1_000, 0), "prestige")
		Assert.equal(Rules.checkUnlock(prestigeCatalog, "vip", {}, 1_000, 1), "prestige")
		Assert.equal(Rules.checkUnlock(prestigeCatalog, "vip", {}, 1_000, 0 / 0), "prestige")
		Assert.isNil(Rules.checkUnlock(prestigeCatalog, "vip", {}, 100, 2))
		Assert.equal(Rules.checkUnlock(prestigeCatalog, "vip", {}, 99, 2), "money")
		-- Un catalogue incohérent (minPrestige négatif ou non numérique) est refusé.
		local badCatalog: any = {
			LIST = { { id = "x", price = 0, minPrestige = -1 } },
			ById = { x = { id = "x", price = 0, minPrestige = -1 } },
			prerequisitesMet = function(): boolean
				return true
			end,
		}
		Assert.equal(Rules.checkUnlock(badCatalog, "x", {}, 0, 0), "prestige")
	end)

	h:add("règles : reconstruction idempotente des éléments possédés absents", function()
		local owned = ownedWith({ "foundation", "walls", "oven", "counter", "display" })
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, owned, {}), {
			"foundation",
			"walls",
			"oven",
			"counter",
			"display",
		})
		-- Un modèle déjà présent n'est jamais recréé ; le suivant manquant est reconstruit.
		local present = { foundation = true, walls = true, oven = true }
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, owned, present), { "counter", "display" })
		present.counter = true
		present.display = true
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, owned, present), {})
		-- Aucune construction possédée : rien à reconstruire.
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, ownedWith({}), {}), {})
	end)

	h:add("règles : service prêt avec four + comptoir + présentoir", function()
		Assert.falsy(Rules.isServiceReady(ownedWith({})))
		Assert.falsy(Rules.isServiceReady(ownedWith({ "oven" })))
		Assert.falsy(Rules.isServiceReady(ownedWith({ "oven", "counter" })))
		Assert.falsy(Rules.isServiceReady(ownedWith({ "oven", "display" })))
		Assert.truthy(Rules.isServiceReady(ownedWith({ "oven", "counter", "display" })))
		Assert.truthy(Rules.isServiceReady(ownedWith({ "foundation", "oven", "counter", "display" })))
	end)

	h:add("règles : améliorations, recettes et employés dépendent des équipements construits", function()
		-- Terrain vide : rien n'est améliorable ni recrutable.
		local empty = ownedWith({})
		Assert.equal(Rules.checkUpgrade("oven", empty), "equipment")
		Assert.equal(Rules.checkUpgrade("ovenSpeed", empty), "equipment")
		Assert.equal(Rules.checkUpgrade("counter", empty), "equipment")
		Assert.equal(Rules.checkUpgrade("display", empty), "equipment")
		Assert.equal(Rules.checkUpgrade("tips", empty), "service")
		Assert.equal(Rules.checkUpgrade("terrace", empty), "equipment")
		Assert.equal(Rules.checkUpgrade("inconnu", empty), "unknown")
		Assert.equal(Rules.checkRecipe("Pepperoni", empty), "service")
		Assert.equal(Rules.checkEmployee("chef", empty), "equipment")
		Assert.equal(Rules.checkEmployee("serveur", empty), "service")
		Assert.equal(Rules.checkEmployee("inconnu", empty), "unknown")

		-- Four seul : le Chef peut cuisiner et le four s'améliore, pas le service.
		local ovenOnly = ownedWith({ "oven" })
		Assert.isNil(Rules.checkUpgrade("oven", ovenOnly))
		Assert.isNil(Rules.checkUpgrade("ovenSpeed", ovenOnly))
		Assert.equal(Rules.checkUpgrade("counter", ovenOnly), "equipment")
		Assert.equal(Rules.checkUpgrade("display", ovenOnly), "equipment")
		Assert.equal(Rules.checkUpgrade("tips", ovenOnly), "service")
		Assert.equal(Rules.checkRecipe("Pepperoni", ovenOnly), "service")
		Assert.isNil(Rules.checkEmployee("chef", ovenOnly))
		Assert.equal(Rules.checkEmployee("serveur", ovenOnly), "service")

		-- Service complet : recettes, Serveur, Pourboires et axes ouverts.
		local service = ownedWith({ "oven", "counter", "display" })
		Assert.isNil(Rules.checkUpgrade("counter", service))
		Assert.isNil(Rules.checkUpgrade("display", service))
		Assert.isNil(Rules.checkUpgrade("tips", service))
		Assert.equal(Rules.checkUpgrade("terrace", service), "equipment")
		Assert.isNil(Rules.checkRecipe("Pepperoni", service))
		Assert.isNil(Rules.checkEmployee("serveur", service))
		service.terrace = true
		Assert.isNil(Rules.checkUpgrade("terrace", service))
	end)

	h:add("sauvegarde : nouveau joueur, marqueur slots et kit gratuit conservé", function()
		local fresh = Fixtures.newProfile()
		Assert.equal(fresh.money, 0)
		Assert.equal(fresh.startup.legacy, false)
		Assert.equal(fresh.startup.slots, true)
		for _, def in Constructions.LIST do
			Assert.equal(fresh.constructions[def.id], false, "nouveau joueur " .. def.id)
		end
		for _, zoneId in Constructions.ZONES do
			Assert.equal(fresh.zones[zoneId], zoneId == "base", "zone " .. zoneId)
		end

		-- Joueur ayant débloqué le kit gratuit (0 argent, aucun contrat historique validé) :
		-- le marqueur slots=true empêche la fiche d'être prise pour un ancien joueur.
		local rawData = {
			version = 7,
			money = 0,
			upgrades = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 },
			employees = { chef = 0, serveur = 0 },
			recipes = { Margherita = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 0 },
			quests = { day = 0, progress = {}, claimed = {} },
			stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
			reviews = {},
			prestige = { rebirths = 0, stars = 0, perks = {} },
		}
		local rawV7 = {
			schema = 1,
			constructions = { oven = true, counter = true, display = true },
			zones = { base = true },
			startup = { completed = {}, legacy = false, spots = {}, slots = true },
		}
		local loaded = SaveSchema.sanitize(rawData, rawV7, deps, NOW)
		Assert.equal(loaded.startup.legacy, false)
		Assert.equal(loaded.startup.slots, true)
		Assert.equal(loaded.constructions.oven, true)
		Assert.equal(loaded.constructions.counter, true)
		Assert.equal(loaded.constructions.display, true)
		Assert.equal(loaded.constructions.foundation, false)
		Assert.equal(loaded.money, 0)
		-- Sans le marqueur, la même fiche (achats sans contrat validé) serait classée legacy.
		rawV7.startup.slots = nil
		local withoutMarker = SaveSchema.sanitize(rawData, rawV7, deps, NOW)
		Assert.equal(withoutMarker.startup.legacy, true)
		rawV7.startup.slots = true

		-- Aller-retour d'écriture : le découpage réécrit le marqueur et conserve tout.
		local base, v7 = SaveSchema.split(loaded, deps)
		Assert.equal(v7.startup.slots, true)
		Assert.equal(v7.startup.legacy, false)
		local back = SaveSchema.sanitize(base, v7, deps, NOW)
		Assert.truthy(SaveSchema.samePlayerData(base, v7, back, deps, NOW))
		Assert.deepEqual(back.constructions, loaded.constructions)
		Assert.equal(back.money, 0)
	end)

	h:add("sauvegarde : joueur ayant commencé, chantier fini et legacy", function()
		-- Joueur ayant commencé : kit gratuit + fondation payée, argent restant conservé.
		local started = Fixtures.newProfile()
		started.money = 80
		started.constructions.oven = true
		started.constructions.counter = true
		started.constructions.display = true
		started.constructions.foundation = true
		local base1, v7 = SaveSchema.split(started, deps)
		local loaded1 = SaveSchema.sanitize(base1, v7, deps, NOW)
		Assert.equal(loaded1.money, 80)
		Assert.equal(loaded1.startup.legacy, false)
		Assert.equal(loaded1.constructions.foundation, true)
		Assert.equal(loaded1.constructions.walls, false)

		-- Joueur ayant terminé son chantier : toutes les constructions et zones conservées.
		local finished = Fixtures.newProfile()
		finished.money = 12_345
		for _, def in Constructions.LIST do
			finished.constructions[def.id] = true
		end
		for _, zoneId in Constructions.ZONES do
			finished.zones[zoneId] = true
		end
		finished.startup.completed.clear_lot = true
		local base2, v7b = SaveSchema.split(finished, deps)
		local loaded2 = SaveSchema.sanitize(base2, v7b, deps, NOW)
		for _, def in Constructions.LIST do
			Assert.equal(loaded2.constructions[def.id], true, "chantier fini " .. def.id)
		end
		for _, zoneId in Constructions.ZONES do
			Assert.equal(loaded2.zones[zoneId], true, "zone finie " .. zoneId)
		end
		Assert.equal(loaded2.money, 12_345)
		Assert.equal(loaded2.startup.legacy, false)
		Assert.equal(loaded2.startup.slots, true)

		-- Joueur legacy (fiche v6) : restaurant complet hérité, jamais réinitialisé.
		local rawData = {
			version = 6,
			money = 900,
			upgrades = { oven = 2, counter = 2, display = 2, ovenSpeed = 1, terrace = 1, tips = 1 },
			employees = { chef = 1, serveur = 0 },
			recipes = { Pepperoni = true },
			receipts = {},
			daily = { lastClaimAt = 0, day = 0 },
			quests = { day = 0, progress = {}, claimed = {} },
			stats = { revenue = 0, ratingSum = 0, ratingCount = 0 },
			reviews = {},
			prestige = { rebirths = 0, stars = 0, perks = {} },
		}
		local legacy = SaveSchema.sanitize(rawData, nil, deps, NOW)
		Assert.equal(legacy.startup.legacy, true)
		Assert.equal(legacy.startup.slots, false)
		Assert.equal(legacy.money, 900)
		for _, id in Constructions.LEGACY_V1_OWNED do
			Assert.equal(legacy.constructions[id], true, "legacy " .. id)
		end
		Assert.equal(legacy.constructions.storage, false)
		Assert.equal(legacy.constructions.proKitchen, false)
		Assert.equal(legacy.constructions.diningRoom, false)
		local base3, v7c = SaveSchema.split(legacy, deps)
		Assert.equal(v7c.startup.legacy, true)
		Assert.equal(v7c.startup.slots, false)
		local back = SaveSchema.sanitize(base3, v7c, deps, NOW)
		Assert.equal(back.startup.legacy, true)
		Assert.equal(back.money, 900)
		Assert.equal(back.constructions.oven, true)
	end)

	h:add("sauvegarde : reconnexion pendant une construction et après plusieurs achats", function()
		-- Reconnexion pendant l'animation : la possession et l'argent sont déjà sauvegardés,
		-- l'élément possédé absent de la parcelle est reconstruit dans l'état final.
		local during = Fixtures.newProfile()
		during.money = 80
		during.constructions.oven = true
		during.constructions.counter = true
		during.constructions.display = true
		during.constructions.foundation = true
		local base, v7 = SaveSchema.split(during, deps)
		local reloaded = SaveSchema.sanitize(base, v7, deps, NOW)
		Assert.equal(reloaded.money, 80)
		Assert.equal(reloaded.constructions.foundation, true)
		Assert.equal(reloaded.startup.slots, true)
		-- Aucun modèle encore posé sur la parcelle : tout ce qui est possédé est reconstruit.
		local owned = copyOwned(reloaded.constructions)
		Assert.deepEqual(Rules.getMissingConstructions(Constructions, owned, {}), {
			"foundation",
			"oven",
			"counter",
			"display",
		})
		-- Reconnexion suivante, fondation et four déjà posés : seuls les manquants le sont.
		Assert.deepEqual(
			Rules.getMissingConstructions(Constructions, owned, { foundation = true, oven = true }),
			{ "counter", "display" }
		)
		-- Aucun rachat possible des éléments déjà possédés après reconnexion.
		Assert.equal(Rules.checkUnlock(Constructions, "foundation", owned, reloaded.money, 0), "owned")
		Assert.equal(Rules.checkUnlock(Constructions, "oven", owned, reloaded.money, 0), "owned")

		-- Reconnexion après plusieurs achats : tout est conservé à l'identique.
		local many = Fixtures.newProfile()
		many.money = 4_321
		for _, id in
			{
				"foundation",
				"walls",
				"windows",
				"door",
				"roof",
				"oven",
				"counter",
				"display",
				"tables",
				"lighting",
				"decor",
				"terrace",
			}
		do
			many.constructions[id] = true
		end
		many.zones.terrace = true
		local base2, v7b = SaveSchema.split(many, deps)
		local reloadedMany = SaveSchema.sanitize(base2, v7b, deps, NOW)
		Assert.truthy(SaveSchema.samePlayerData(base2, v7b, reloadedMany, deps, NOW))
		Assert.equal(reloadedMany.money, 4_321)
		for _, id in ipairs({
			"foundation",
			"walls",
			"windows",
			"door",
			"roof",
			"tables",
			"lighting",
			"decor",
			"terrace",
		}) do
			Assert.equal(reloadedMany.constructions[id], true, "achat conservé " .. id)
		end
		for _, id in ipairs({ "storage", "proKitchen", "diningRoom" }) do
			Assert.equal(reloadedMany.constructions[id], false, "non acheté " .. id)
		end
		Assert.equal(reloadedMany.zones.terrace, true)
		Assert.equal(reloadedMany.startup.legacy, false)
		Assert.equal(reloadedMany.startup.slots, true)
	end)
end
