--!strict
--[[
	Tests du système holographique (règles pures partagées + configuration) :
	- apparition à proximité (emplacement le plus proche dans la zone de détection) ;
	- disparition à distance ;
	- un seul hologramme visible à la fois, actualisation quand le joueur se déplace ;
	- déblocage demandé uniquement quand le joueur marche sur l'emplacement affiché ;
	- affichage correct des prix (« GRATUIT » pour 0, montants avec espaces) ;
	- aucun symbole monétaire dans les textes du jeu (source et interface comprises).
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Constructions = Fixtures.Constructions
local Slots = Fixtures.ConstructionSlots
local HologramRules = Fixtures.HologramRules

local function makePad(id: string, x: number, z: number, radius: number, price: number?): any
	local def = Constructions.ById[id]
	return {
		id = id,
		x = x,
		z = z,
		floorY = 0.4,
		radius = radius,
		price = price,
		name = if def then def.name else id,
		info = if def then def.info else "",
		plotCenter = nil,
	}
end

-- Emplacements réels d'une parcelle centrée en (0, 0, 0) : positions issues de la config.
local function makeRealPads(): { any }
	local pads: { any } = {}
	for _, slot in Slots.SLOTS do
		local def = Constructions.ById[slot.id]
		table.insert(pads, makePad(slot.id, slot.x, slot.z, slot.radius, def and def.price))
	end
	return pads
end

local function readDirRecursive(fs: any, path: string, out: { string })
	for _, entry in fs.readDir(path) do
		local full = path .. "/" .. entry
		if fs.isFile(full) then
			table.insert(out, full)
		elseif fs.isDir(full) then
			readDirRecursive(fs, full, out)
		end
	end
end

return function(h)
	h:add("prix affichés : GRATUIT si nul, montants avec espaces, jamais de symbole monétaire", function()
		Assert.equal(HologramRules.formatPrice(0), "GRATUIT")
		Assert.equal(HologramRules.formatPrice(nil), "GRATUIT")
		Assert.equal(HologramRules.formatPrice(-5), "GRATUIT")
		-- Seul un prix nul est gratuit : un montant positif reste affiché.
		Assert.equal(HologramRules.formatPrice(0.4), "0")
		Assert.equal(HologramRules.formatPrice(1), "1")
		Assert.equal(HologramRules.formatPrice(90), "90")
		Assert.equal(HologramRules.formatPrice(110), "110")
		Assert.equal(HologramRules.formatPrice(250), "250")
		Assert.equal(HologramRules.formatPrice(1500), "1 500")
		Assert.equal(HologramRules.formatPrice(10_000), "10 000")
		Assert.equal(HologramRules.formatPrice(1_234_567), "1 234 567")
		Assert.equal(HologramRules.formatPrice(249.6), "250")
		for _, amount in { 0, 1, 90, 250, 1500, 10_000, 1_234_567 } do
			local text = HologramRules.formatPrice(amount)
			Assert.isNil(string.find(text, "€", 1, true), "symbole monétaire affiché")
			Assert.isNil(string.find(text, "$", 1, true), "symbole monétaire affiché")
		end
		-- Chaque construction du catalogue produit un texte de prix correct.
		for _, def in Constructions.LIST do
			local text = HologramRules.formatPrice(def.price)
			if def.price == 0 then
				Assert.equal(text, "GRATUIT", def.id)
			else
				Assert.isNil(string.find(text, "€", 1, true), def.id)
				Assert.truthy(#text > 0, def.id)
			end
		end
	end)

	h:add("détection : apparition près de l'emplacement le plus proche, disparition à distance", function()
		local pads = makeRealPads()
		-- Loin de tout (hors du terrain, hors de portée) : aucun hologramme.
		Assert.isNil(HologramRules.findNearest(0, 30, pads, Slots.DETECT_RANGE))
		Assert.isNil(HologramRules.evaluate(0, 30, pads, Slots.DETECT_RANGE).visible)
		Assert.isNil(HologramRules.findNearest(0, -30, pads, Slots.DETECT_RANGE))
		-- Près du four gratuit (centre -4.6, -10) : l'hologramme du four apparaît.
		local near = HologramRules.evaluate(-4.6, -6.5, pads, Slots.DETECT_RANGE)
		Assert.truthy(near.visible ~= nil, "hologramme attendu près du four")
		Assert.equal(near.visible.id, "oven")
		Assert.equal(near.visible.price, 0)
		Assert.isNil(near.unlocking, "pas de déblocage sans marcher sur l'emplacement")
		-- En s'éloignant hors de portée, l'aperçu disparaît.
		Assert.isNil(HologramRules.evaluate(0, 30, pads, Slots.DETECT_RANGE).visible)
		-- Tout près mais hors du rayon de marche : visible sans déblocage.
		local approach = HologramRules.evaluate(-4.6, -10 + 3.2, pads, Slots.DETECT_RANGE)
		Assert.equal(approach.visible.id, "oven")
		Assert.isNil(approach.unlocking)
	end)

	h:add("un seul hologramme : le plus proche, actualisé quand le joueur se déplace", function()
		local pads = makeRealPads()
		-- Point situé entre le comptoir (5, -1) et la table (7.8, -6.5) : un seul retenu.
		local between = HologramRules.evaluate(5.0, -1.0, pads, Slots.DETECT_RANGE)
		Assert.equal(between.visible.id, "counter")
		Assert.truthy(HologramRules.isOnPad(5.0, -1.0, between.visible))
		-- Un seul emplacement renvoyé par findNearest, même avec plusieurs dans la portée.
		local countInRange = 0
		for _, pad in pads do
			local dx, dz = 5.0 - pad.x, -1.0 - pad.z
			if math.sqrt(dx * dx + dz * dz) <= Slots.DETECT_RANGE then
				countInRange += 1
			end
		end
		Assert.truthy(countInRange >= 2, "le test doit couvrir plusieurs emplacements dans la portée")
		Assert.truthy(between.visible ~= nil)
		-- Déplacement vers le présentoir : l'aperçu s'actualise (un seul, le nouveau).
		local moved = HologramRules.evaluate(7.8, -6.5, pads, Slots.DETECT_RANGE)
		Assert.equal(moved.visible.id, "display")
		Assert.equal(moved.unlocking.id, "display")
		Assert.truthy(moved.visible.id ~= between.visible.id)
		-- Déplacement sur la terrasse : l'aperçu suit.
		local terrace = HologramRules.evaluate(8.0, 13.0, pads, Slots.DETECT_RANGE)
		Assert.equal(terrace.visible.id, "terrace")
		Assert.equal(terrace.visible.price, 1_500)
		Assert.equal(HologramRules.formatPrice(terrace.visible.price), "1 500")
		-- Déplacement vers la salle supplémentaire (Prestige 2) : prix et info corrects.
		local dining = HologramRules.evaluate(-14.0, -6.0, pads, Slots.DETECT_RANGE)
		Assert.equal(dining.visible.id, "diningRoom")
		Assert.equal(HologramRules.formatPrice(dining.visible.price), "10 000")
		Assert.truthy(#(dining.visible.info or "") > 0)
	end)

	h:add("déblocage : uniquement debout sur l'emplacement affiché, dans son rayon de marche", function()
		local pads = makeRealPads()
		local slot = Slots.get("foundation") :: any
		-- Sur le bord du disque : déblocage demandé.
		Assert.equal(
			HologramRules.evaluate(slot.x + slot.radius - 0.05, slot.z, pads, Slots.DETECT_RANGE).unlocking.id,
			"foundation"
		)
		-- Juste en dehors du rayon de marche : aperçu visible, pas de déblocage.
		local outside = HologramRules.evaluate(slot.x + slot.radius + 0.2, slot.z, pads, Slots.DETECT_RANGE)
		Assert.equal(outside.visible.id, "foundation")
		Assert.isNil(outside.unlocking)
		local onPad = { id = "oven", x = 0, floorY = 0.4, z = 0, radius = 2, price = 0 }
		Assert.truthy(HologramRules.isOnPad(0.5, -0.5, onPad))
		-- Contrôle de hauteur (même prédicat pur que le serveur) : debout accepté, toit refusé.
		local standingY = 0.4 + Slots.CHARACTER_ROOT_HEIGHT
		Assert.truthy(HologramRules.isOnPad(0, 0, onPad, standingY, Slots.isWithinVerticalTolerance))
		Assert.truthy(HologramRules.isOnPad(0.5, -0.5, onPad, standingY + 1.5, Slots.isWithinVerticalTolerance))
		Assert.falsy(HologramRules.isOnPad(0, 0, onPad, standingY + 10, Slots.isWithinVerticalTolerance))
		-- Bornes exactes de la marge verticale (0,5 et 5,5 studs au-dessus du sol).
		local minOffset = Slots.CHARACTER_ROOT_HEIGHT - Slots.VERTICAL_TOLERANCE
		local maxOffset = Slots.CHARACTER_ROOT_HEIGHT + Slots.VERTICAL_TOLERANCE
		Assert.truthy(Slots.isWithinVerticalTolerance(0.4 + minOffset, 0.4))
		Assert.truthy(Slots.isWithinVerticalTolerance(0.4 + maxOffset, 0.4))
		Assert.falsy(Slots.isWithinVerticalTolerance(0.4 + minOffset - 0.01, 0.4))
		Assert.falsy(Slots.isWithinVerticalTolerance(0.4 + maxOffset + 0.01, 0.4))
		-- L'évaluation complète ne demande le déblocage que si la hauteur est valide.
		local foundationSlot = Slots.get("foundation") :: any
		local standing = HologramRules.evaluate(
			foundationSlot.x,
			foundationSlot.z,
			pads,
			Slots.DETECT_RANGE,
			standingY,
			Slots.isWithinVerticalTolerance
		)
		Assert.equal(standing.unlocking.id, "foundation")
		local roof = HologramRules.evaluate(
			foundationSlot.x,
			foundationSlot.z,
			pads,
			Slots.DETECT_RANGE,
			standingY + 10,
			Slots.isWithinVerticalTolerance
		)
		Assert.equal(roof.visible.id, "foundation")
		Assert.isNil(roof.unlocking, "déblocage refusé depuis le toit")
		local below = HologramRules.evaluate(
			foundationSlot.x,
			foundationSlot.z,
			pads,
			Slots.DETECT_RANGE,
			0.4 + minOffset - 0.01,
			Slots.isWithinVerticalTolerance
		)
		Assert.isNil(below.unlocking, "déblocage refusé sous la borne basse")
		-- Aucun emplacement : rien à afficher.
		Assert.isNil(HologramRules.evaluate(0, 0, {}, Slots.DETECT_RANGE).visible)
		Assert.isNil(HologramRules.evaluate(0, 0, {}, Slots.DETECT_RANGE).unlocking)
	end)

	h:add("emplacements réels : nom, prix et information d'hologramme pour chaque construction", function()
		local pads = makeRealPads()
		Assert.equal(#pads, #Constructions.LIST)
		for index, slot in Slots.SLOTS do
			local pad = pads[index]
			local def = Constructions.ById[slot.id]
			Assert.equal(pad.name, def.name)
			Assert.equal(pad.info, def.info)
			Assert.equal(pad.price, def.price)
			Assert.equal(pad.radius, slot.radius)
			local text = HologramRules.formatPrice(pad.price)
			if def.price == 0 then
				Assert.equal(text, "GRATUIT")
			end
			Assert.isNil(string.find(pad.name, "€", 1, true))
			Assert.isNil(string.find(pad.info, "€", 1, true))
		end
	end)

	h:add("textes du jeu : aucun symbole € dans src/ (interface, HUD, panneaux, notifications)", function()
		local fs = require("@lune/fs")
		local files: { string } = {}
		readDirRecursive(fs, "src", files)
		Assert.truthy(#files > 0, "aucun fichier source trouvé")
		local offenders: { string } = {}
		for _, path in files do
			local content = fs.readFile(path)
			if string.find(content, "€", 1, true) then
				table.insert(offenders, path)
			end
		end
		if #offenders > 0 then
			error("symbole monétaire interdit dans : " .. table.concat(offenders, ", "))
		end
		-- Les textes du catalogue et des règles n'en contiennent pas non plus.
		for _, def in Constructions.LIST do
			Assert.isNil(string.find(def.name .. def.description .. def.info, "€", 1, true), def.id)
		end
	end)
end
