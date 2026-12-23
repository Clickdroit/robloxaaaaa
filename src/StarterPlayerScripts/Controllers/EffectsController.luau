--!strict
--[[
	EffectsController (module client)
	Effets visuels de "juice" côté client, sans jamais bloquer le thread principal :
	- textes flottants 3D (+45 € !, Pourboire +3 € !, Pizza prête !) qui montent et s'effacent ;
	- petites particules à la sortie du four et à l'encaissement ;
	- animation de rebond (Tween) sur les boutons de l'interface.
	Toutes les instances temporaires sont supprimées automatiquement avec Debris.
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local player = Players.LocalPlayer

local EffectsController = {}

type BurstKind = "oven" | "payment" | "prestige" | "reward" | "upgrade"

-- Couleurs des effets.
local COLOR_GAIN = Color3.fromRGB(120, 240, 130)
local COLOR_GOLD = Color3.fromRGB(255, 208, 80)
local COLOR_TIP = Color3.fromRGB(255, 176, 86)
local COLOR_TEXT_STROKE = Color3.fromRGB(46, 24, 14)
local COLOR_WHITE = Color3.fromRGB(250, 244, 230)
local COLOR_RED = Color3.fromRGB(236, 92, 84)
local COLOR_CYAN = Color3.fromRGB(120, 226, 255)

-- Durée de vie d'un texte flottant (secondes).
local FLOAT_LIFETIME = 1.25

-- Dossier local (créé seulement côté client) qui range les effets temporaires.
local effectsFolder: Folder? = nil

local function getEffectsFolder(): Folder
	local folder = effectsFolder
	if folder and folder.Parent then
		return folder
	end
	local newFolder = Instance.new("Folder")
	newFolder.Name = "ClientEffects"
	newFolder.Parent = Workspace
	effectsFolder = newFolder
	return newFolder
end

-- Crée une petite pièce invisible et ancrée qui porte un effet (texte ou particules).
local function createAnchor(position: Vector3, name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Position = position
	part.Parent = getEffectsFolder()
	return part
end

-- Affiche un texte 3D qui monte et s'efface en fondu.
-- delaySeconds permet de faire apparaître un second texte juste après le premier.
function EffectsController.floatText(position: Vector3, text: string, color: Color3?, delaySeconds: number?)
	if delaySeconds and delaySeconds > 0 then
		task.delay(delaySeconds, function()
			EffectsController.floatText(position, text, color, nil)
		end)
		return
	end

	task.spawn(function()
		local anchor = createAnchor(position, "FloatingText")

		local billboard = Instance.new("BillboardGui")
		billboard.Name = "FloatingLabel"
		billboard.Size = UDim2.fromScale(8, 2.1)
		billboard.StudsOffset = Vector3.new(0, 0.3, 0)
		billboard.AlwaysOnTop = true
		billboard.LightInfluence = 0
		billboard.MaxDistance = 140
		billboard.Adornee = anchor
		billboard.Parent = anchor

		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextColor3 = color or COLOR_GOLD
		label.TextStrokeColor3 = COLOR_TEXT_STROKE
		label.TextStrokeTransparency = 0.2
		label.Font = Enum.Font.GothamBlack
		label.TextScaled = true
		label.TextWrapped = true
		label.Parent = billboard

		local moveTween = TweenService:Create(
			billboard,
			TweenInfo.new(FLOAT_LIFETIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ StudsOffset = Vector3.new(0, 3.4, 0) }
		)
		local fadeTween = TweenService:Create(
			label,
			TweenInfo.new(
				FLOAT_LIFETIME * 0.45,
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.In,
				0,
				false,
				FLOAT_LIFETIME * 0.5
			),
			{ TextTransparency = 1, TextStrokeTransparency = 1 }
		)
		moveTween:Play()
		fadeTween:Play()

		Debris:AddItem(anchor, FLOAT_LIFETIME + 0.4)
	end)
end

-- Petite gerbe de particules : "oven", "payment", "prestige", "reward" ou "upgrade".
function EffectsController.burst(position: Vector3, kind: BurstKind)
	task.spawn(function()
		local anchor = createAnchor(position, "Burst")

		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "Burst"
		emitter.Enabled = true
		emitter.Rate = 0
		emitter.Lifetime = NumberRange.new(0.35, 0.8)
		emitter.SpreadAngle = Vector2.new(55, 55)
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.RotSpeed = NumberRange.new(-180, 180)
		emitter.LightEmission = 0.6
		emitter.LightInfluence = 0

		local count: number
		if kind == "oven" then
			-- Braises dorées qui s'élèvent de la bouche du four.
			count = 26
			emitter.Color = ColorSequence.new(Color3.fromRGB(255, 196, 80), Color3.fromRGB(255, 110, 40))
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.38),
				NumberSequenceKeypoint.new(1, 0.05),
			})
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.1),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Speed = NumberRange.new(6, 12)
			emitter.Acceleration = Vector3.new(0, 4, 0)
			emitter.Drag = 2
		elseif kind == "prestige" then
			-- Grande pluie de confettis multicolores pour la nouvelle franchise.
			count = 90
			emitter.Lifetime = NumberRange.new(1.0, 2.0)
			emitter.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, COLOR_GOLD),
				ColorSequenceKeypoint.new(0.25, COLOR_RED),
				ColorSequenceKeypoint.new(0.5, COLOR_GAIN),
				ColorSequenceKeypoint.new(0.75, COLOR_CYAN),
				ColorSequenceKeypoint.new(1, COLOR_WHITE),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.55),
				NumberSequenceKeypoint.new(1, 0.14),
			})
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(1, 0.9),
			})
			emitter.Speed = NumberRange.new(12, 22)
			emitter.SpreadAngle = Vector2.new(110, 110)
			emitter.Acceleration = Vector3.new(0, -10, 0)
			emitter.Drag = 1.2
		elseif kind == "reward" then
			-- Éclats dorés d'une récompense réclamée.
			count = 40
			emitter.Color = ColorSequence.new(COLOR_GOLD, COLOR_TIP)
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.5),
				NumberSequenceKeypoint.new(1, 0.1),
			})
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Speed = NumberRange.new(9, 16)
			emitter.SpreadAngle = Vector2.new(80, 80)
			emitter.Acceleration = Vector3.new(0, -6, 0)
			emitter.Drag = 1.4
		elseif kind == "upgrade" then
			-- Étincelles chaudes d'un achat / d'une amélioration.
			count = 28
			emitter.Color = ColorSequence.new(COLOR_TIP, COLOR_GOLD)
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.4),
				NumberSequenceKeypoint.new(1, 0.08),
			})
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Speed = NumberRange.new(7, 13)
			emitter.Acceleration = Vector3.new(0, 2, 0)
			emitter.Drag = 1.6
		else
			-- Éclats dorés et verts au moment où le client paie.
			count = 22
			emitter.Color = ColorSequence.new(COLOR_GOLD, COLOR_GAIN)
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.45),
				NumberSequenceKeypoint.new(1, 0.08),
			})
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Speed = NumberRange.new(7, 13)
			emitter.Acceleration = Vector3.new(0, -9, 0)
			emitter.Drag = 1.5
		end

		emitter.Parent = anchor
		emitter:Emit(count)
		Debris:AddItem(anchor, 2.4)
	end)
end

-- Flash lumineux bref sur tout l'écran (récompense, prestige, événement).
local flashFrame: Frame? = nil
local flashTween: Tween? = nil
function EffectsController.flash(color: Color3, strength: number?)
	task.spawn(function()
		local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
		local frame = flashFrame
		if not frame or not frame.Parent then
			-- ScreenGui dédiée au-dessus du HUD (DisplayOrder élevé) pour un flash fiable.
			local flashGui = Instance.new("ScreenGui")
			flashGui.Name = "ClientFlashGui"
			flashGui.IgnoreGuiInset = true
			flashGui.ResetOnSpawn = false
			flashGui.DisplayOrder = 100
			flashGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			flashGui.Parent = playerGui

			local newFrame = Instance.new("Frame")
			newFrame.Name = "ClientScreenFlash"
			newFrame.Size = UDim2.fromScale(1, 1)
			newFrame.BorderSizePixel = 0
			newFrame.BackgroundColor3 = color
			newFrame.BackgroundTransparency = 1
			newFrame.Active = false
			newFrame.Parent = flashGui
			frame = newFrame
			flashFrame = newFrame
		end
		if not frame then
			return
		end
		if flashTween then
			flashTween:Cancel()
			flashTween = nil
		end
		frame.BackgroundColor3 = color
		frame.BackgroundTransparency = 1 - math.clamp(strength or 0.35, 0, 1)
		frame.Visible = true
		local tween = TweenService:Create(
			frame,
			TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 1 }
		)
		flashTween = tween
		tween:Play()
	end)
end

local bounceTweens: { [GuiObject]: Tween } = {}

-- Fait rebondir un bouton (ou tout objet d'interface) quand on appuie dessus.
-- strength (1 par défaut) amplifie le rebond : un gros gain fait sauter le badge plus fort.
-- Le UIScale ne change pas la mise en page des autres éléments.
function EffectsController.bounce(object: GuiObject, strength: number?)
	task.spawn(function()
		local previous = bounceTweens[object]
		if previous then
			previous:Cancel()
			bounceTweens[object] = nil
		end

		local existing = object:FindFirstChild("BounceScale")
		local uiScale: UIScale
		if existing and existing:IsA("UIScale") then
			uiScale = existing
		else
			uiScale = Instance.new("UIScale")
			uiScale.Name = "BounceScale"
			uiScale.Scale = 1
			uiScale.Parent = object
		end

		local power = math.clamp(strength or 1, 0.5, 1.8)
		local peak = 1 + 0.07 * power
		local dip = 1 - 0.06 * power
		uiScale.Scale = dip
		local upTween = TweenService:Create(
			uiScale,
			TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = peak }
		)
		bounceTweens[object] = upTween
		upTween:Play()
		upTween.Completed:Once(function()
			if bounceTweens[object] ~= upTween then
				return
			end
			local downTween = TweenService:Create(
				uiScale,
				TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			bounceTweens[object] = downTween
			downTween:Play()
			downTween.Completed:Once(function()
				if bounceTweens[object] == downTween then
					bounceTweens[object] = nil
				end
			end)
		end)
	end)
end

-- Petite pulsation d'un texte (note, compteur) : gonfle puis revient, sans déplacer la mise en page.
function EffectsController.pulse(object: GuiObject)
	task.spawn(function()
		local previous = bounceTweens[object]
		if previous then
			previous:Cancel()
			bounceTweens[object] = nil
		end
		local existing = object:FindFirstChild("BounceScale")
		local uiScale: UIScale
		if existing and existing:IsA("UIScale") then
			uiScale = existing
		else
			uiScale = Instance.new("UIScale")
			uiScale.Name = "BounceScale"
			uiScale.Scale = 1
			uiScale.Parent = object
		end
		local upTween = TweenService:Create(
			uiScale,
			TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = 1.08 }
		)
		bounceTweens[object] = upTween
		upTween:Play()
		upTween.Completed:Once(function()
			if bounceTweens[object] ~= upTween then
				return
			end
			local downTween = TweenService:Create(
				uiScale,
				TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			bounceTweens[object] = downTween
			downTween:Play()
			downTween.Completed:Once(function()
				if bounceTweens[object] == downTween then
					bounceTweens[object] = nil
				end
			end)
		end)
	end)
end

-- Position de sortie du four de la parcelle du joueur (nil s'il n'a pas de parcelle).
local function getOvenExitPosition(): Vector3?
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	local plot = plots:FindFirstChild("Plot_" .. player.UserId)
	if not plot then
		return nil
	end
	local oven = plot:FindFirstChild("Oven")
	if not oven then
		return nil
	end
	local stand = oven:FindFirstChild("DisplayStand")
	if stand and stand:IsA("BasePart") then
		return stand.Position + Vector3.new(0, 1.2, 0)
	end
	local fire = oven:FindFirstChild("Fire")
	if fire and fire:IsA("BasePart") then
		return fire.Position + Vector3.new(0, 1.0, 0)
	end
	return nil
end

-- Effets quand une pizza sort du four : particules + texte au-dessus du présentoir.
function EffectsController.onPizzaReady()
	local position = getOvenExitPosition()
	if not position then
		return
	end
	EffectsController.burst(position, "oven")
	EffectsController.floatText(position + Vector3.new(0, 1.6, 0), "Pizza prête !", COLOR_TIP)
end

-- Effets quand un client paie : texte "+45 € !", pourboire éventuel, bonus et particules.
-- badge : libellé serveur facultatif (« Service éclair », « Pizza chaude », « Critique conquis ×3 »…).
-- price : facture de base (sert à repérer un gros pourboire).
function EffectsController.onSale(
	position: Vector3,
	amount: number,
	tip: number,
	vip: boolean,
	badge: string?,
	price: number?
)
	local top = position + Vector3.new(0, 2.6, 0)
	local mainColor = if vip then COLOR_GOLD else COLOR_GAIN
	local amountText = string.format("+%s € !", Config.formatMoney(amount))
	if vip then
		amountText = "★ " .. amountText
	end
	EffectsController.floatText(top, amountText, mainColor)
	local delay = 0
	if tip > 0 then
		delay += 0.3
		local bigTip = tip >= math.max(12, (price or 0) * 0.6)
		if bigTip then
			EffectsController.floatText(
				top,
				string.format("Gros pourboire +%s € !", Config.formatMoney(tip)),
				COLOR_GOLD,
				delay
			)
		else
			EffectsController.floatText(
				top,
				string.format("Pourboire +%s € !", Config.formatMoney(tip)),
				COLOR_TIP,
				delay
			)
		end
	end
	if badge and badge ~= "" then
		delay += 0.3
		EffectsController.floatText(top, badge .. " !", COLOR_CYAN, delay)
	end
	-- Un client VIP ou un critique déclenche la grosse gerbe dorée ; sinon la gerbe normale.
	EffectsController.burst(position + Vector3.new(0, 1.6, 0), if vip then "reward" else "payment")
end

local function getPlayerRootPosition(): Vector3?
	local character = player.Character
	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			return root.Position
		end
	end
	return nil
end

-- Gerbe de particules autour du joueur (récompense, achat, événement).
function EffectsController.burstAtPlayer(kind: BurstKind)
	local position = getPlayerRootPosition()
	if not position then
		return
	end
	EffectsController.burst(position, kind)
end

-- Célébration complète d'un Prestige : triple gerbe de confettis, flash doré et textes flottants.
function EffectsController.prestigeCelebrate(plotCenter: Vector3?, rebirths: number, starsEarned: number)
	local center = plotCenter or getPlayerRootPosition()
	if not center then
		return
	end
	local burstPos = center + Vector3.new(0, 5, 4)
	EffectsController.burst(burstPos, "prestige")
	task.delay(0.25, function()
		EffectsController.burst(burstPos + Vector3.new(-7, 2, -3), "prestige")
	end)
	task.delay(0.5, function()
		EffectsController.burst(burstPos + Vector3.new(7, 2, -3), "prestige")
	end)
	EffectsController.flash(COLOR_GOLD, 0.45)
	EffectsController.floatText(
		burstPos + Vector3.new(0, 3.2, 0),
		string.format("★ Prestige %d ★", rebirths),
		COLOR_GOLD
	)
	if starsEarned > 0 then
		EffectsController.floatText(
			burstPos + Vector3.new(0, 3.9, 0),
			string.format("+%d ✦ Jetons Étoile", starsEarned),
			COLOR_TIP,
			0.45
		)
	end
end

return EffectsController
