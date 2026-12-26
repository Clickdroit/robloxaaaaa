--!strict
--[[
	Tests de l'interface ConstructionBuilder : registres isolés et registre partagé du serveur.
	Vérifie l'enregistrement, le refus des identifiants inconnus et des doublons, la construction
	et la liste des éléments encore sans constructeur.
]]

local Assert = require("./assert")
local ConstructionBuilder = require("../src/ServerScriptService/ConstructionBuilder")

return function(h)
	local knownIds = { foundation = true, walls = true, oven = true }
	local context = { plot = { name = "Plot1" }, center = { x = 0 }, plotName = "Plot1", ownerName = "Test" }

	h:add("registre partagé : register exige configure", function()
		Assert.falsy(ConstructionBuilder.isConfigured())
		Assert.throws(function()
			ConstructionBuilder.register("foundation", function()
				return {}
			end)
		end)
	end)

	h:add("registre isolé : enregistrement, construction et résultats", function()
		local registry = ConstructionBuilder.new(knownIds)
		Assert.falsy(ConstructionBuilder.hasBuilderIn(registry, "walls"))
		Assert.deepEqual(ConstructionBuilder.getMissingIn(registry), { "foundation", "oven", "walls" })

		local received: any = nil
		ConstructionBuilder.registerIn(registry, "walls", function(buildContext)
			received = buildContext
			return { instance = { name = "Walls" }, anchors = { ServiceSpot = { name = "Spot" } } }
		end)
		Assert.truthy(ConstructionBuilder.hasBuilderIn(registry, "walls"))
		Assert.falsy(ConstructionBuilder.hasBuilderIn(registry, "oven"))
		Assert.deepEqual(ConstructionBuilder.getMissingIn(registry), { "foundation", "oven" })

		local result, reason = ConstructionBuilder.buildIn(registry, "walls", context)
		Assert.isNil(reason)
		Assert.truthy(result ~= nil)
		Assert.equal(result.instance.name, "Walls")
		Assert.equal(result.anchors.ServiceSpot.name, "Spot")
		Assert.equal(received, context)
	end)

	h:add("registre isolé : identifiants inconnus et doublons refusés", function()
		local registry = ConstructionBuilder.new(knownIds)
		Assert.throws(function()
			ConstructionBuilder.registerIn(registry, "inconnu", function()
				return {}
			end)
		end)
		ConstructionBuilder.registerIn(registry, "foundation", function()
			return {}
		end)
		Assert.throws(function()
			ConstructionBuilder.registerIn(registry, "foundation", function()
				return {}
			end)
		end)
		local result, reason = ConstructionBuilder.buildIn(registry, "inconnu", context)
		Assert.isNil(result)
		Assert.equal(reason, "unknown_id")
	end)

	h:add("registre isolé : constructeur absent signalé sans erreur", function()
		local registry = ConstructionBuilder.new(knownIds)
		local result, reason = ConstructionBuilder.buildIn(registry, "oven", context)
		Assert.isNil(result)
		Assert.equal(reason, "missing_builder")
	end)

	h:add("registre isolé : nouvelles instances indépendantes", function()
		local first = ConstructionBuilder.new(knownIds)
		ConstructionBuilder.registerIn(first, "oven", function()
			return {}
		end)
		Assert.truthy(ConstructionBuilder.hasBuilderIn(first, "oven"))
		local second = ConstructionBuilder.new(knownIds)
		Assert.falsy(ConstructionBuilder.hasBuilderIn(second, "oven"))
		Assert.deepEqual(ConstructionBuilder.getMissingIn(second), { "foundation", "oven", "walls" })
	end)

	h:add("registre partagé : configure, register, build", function()
		ConstructionBuilder.configure(knownIds)
		Assert.truthy(ConstructionBuilder.isConfigured())
		Assert.deepEqual(ConstructionBuilder.getMissing(), { "foundation", "oven", "walls" })
		ConstructionBuilder.register("foundation", function(buildContext)
			return { instance = { owner = buildContext.ownerName } }
		end)
		Assert.truthy(ConstructionBuilder.hasBuilder("foundation"))
		Assert.falsy(ConstructionBuilder.hasBuilder("oven"))
		local result, reason =
			ConstructionBuilder.build("foundation", { plot = nil, center = nil, plotName = "P", ownerName = "Alice" })
		Assert.isNil(reason)
		Assert.equal(result.instance.owner, "Alice")
		ConstructionBuilder.register("walls", function()
			return {}
		end)
		ConstructionBuilder.register("oven", function()
			return {}
		end)
		Assert.deepEqual(ConstructionBuilder.getMissing(), {})
		-- Une nouvelle configuration repart d'un registre vide.
		ConstructionBuilder.configure(knownIds)
		Assert.deepEqual(ConstructionBuilder.getMissing(), { "foundation", "oven", "walls" })
	end)
end
