--!strict
--[[
	NotificationController (script client)
	Affiche les alertes à l'écran :
	- quand une quête quotidienne est terminée (récompense à réclamer) ;
	- quand une récompense quotidienne est disponible ;
	- ainsi que les messages envoyés par le serveur (récompense réclamée, avis, etc.).

	Le client ne fait qu'afficher : le serveur décide de tout.
	Les alertes sont mises en file et affichées une par une.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:WaitForChild("HudGui") :: ScreenGui

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent
local RetentionState = Remotes:WaitForChild("RetentionState") :: RemoteEvent

local toast = hud:WaitForChild("NotificationToast") :: Frame
local toastLabel = toast:WaitForChild("NotificationLabel") :: TextLabel

local COLOR_INFO = Color3.fromRGB(255, 244, 230)
local COLOR_DAILY = Color3.fromRGB(255, 208, 100)
local COLOR_QUEST = Color3.fromRGB(130, 236, 140)
local COLOR_REVIEW = Color3.fromRGB(140, 205, 255)

local SHOW_SECONDS = 3.5
local FADE_SECONDS = 0.25
local MAX_QUEUE = 6

type ToastItem = { text: string, kind: string }

local queue: { ToastItem } = {}
local showing = false

local function colorForKind(kind: string): Color3
	if kind == "daily" or kind == "reward" then
		return COLOR_DAILY
	elseif kind == "quest" then
		return COLOR_QUEST
	elseif kind == "review" then
		return COLOR_REVIEW
	end
	return COLOR_INFO
end

-- Affiche les alertes de la file une par une (fondu d'entrée, pause, fondu de sortie).
local function processQueue()
	if showing then
		return
	end
	showing = true
	while #queue > 0 do
		local item = table.remove(queue, 1) :: ToastItem
		toastLabel.Text = item.text
		toastLabel.TextColor3 = colorForKind(item.kind)
		toastLabel.TextTransparency = 1
		toast.BackgroundTransparency = 1
		toast.Visible = true

		local fadeIn = TweenInfo.new(FADE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(toast, fadeIn, { BackgroundTransparency = 0.12 }):Play()
		TweenService:Create(toastLabel, fadeIn, { TextTransparency = 0 }):Play()
		task.wait(FADE_SECONDS + SHOW_SECONDS)

		local fadeOut = TweenInfo.new(FADE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeOutLabel = TweenService:Create(toastLabel, fadeOut, { TextTransparency = 1 })
		TweenService:Create(toast, fadeOut, { BackgroundTransparency = 1 }):Play()
		fadeOutLabel:Play()
		fadeOutLabel.Completed:Wait()
		toast.Visible = false
	end
	showing = false
end

local function enqueue(text: string, kind: string)
	if text == "" then
		return
	end
	if #queue >= MAX_QUEUE then
		table.remove(queue, 1)
	end
	table.insert(queue, { text = text, kind = kind })
	if not showing then
		task.spawn(processQueue)
	end
end

-- Suit l'état de rétention pour alerter une seule fois par jour :
-- - récompense quotidienne disponible ;
-- - quête terminée dont la récompense n'est pas encore réclamée.
local alertedDay: number? = nil
local alertedDaily = false
local alertedQuests: { [string]: boolean } = {}

local function handleRetentionState(state: any)
	if type(state) ~= "table" then
		return
	end
	local day = state.day
	if typeof(day) ~= "number" then
		return
	end
	if alertedDay ~= day then
		alertedDay = day
		alertedDaily = false
		alertedQuests = {}
	end

	-- 1. Récompense quotidienne disponible.
	local daily = state.daily
	if type(daily) == "table" and daily.canClaim == true and not alertedDaily then
		alertedDaily = true
		local claimDay = if typeof(daily.claimDay) == "number" then math.floor(daily.claimDay) else 1
		enqueue(string.format("Récompense quotidienne disponible : jour %d !", claimDay), "daily")
	end

	-- 2. Quêtes terminées (une alerte par quête et par jour).
	local quests = state.quests
	if type(quests) == "table" then
		for _, quest in quests :: { any } do
			if type(quest) == "table" and quest.complete == true and quest.claimed ~= true then
				local key: string = if type(quest.key) == "string" then quest.key else tostring(quest.text)
				if not alertedQuests[key] then
					alertedQuests[key] = true
					local text = if type(quest.text) == "string" then quest.text else "Quête"
					enqueue(string.format("Quête terminée : %s — réclame ta récompense !", text), "quest")
				end
			end
		end
	end
end

-- Messages directs du serveur : "kind" puis "texte".
Notify.OnClientEvent:Connect(function(kind: any, text: any)
	if type(text) ~= "string" then
		return
	end
	local kindText = if type(kind) == "string" then kind else "info"
	enqueue(text, kindText)
end)

-- État de rétention : sert aux alertes de quête terminée et de récompense disponible.
RetentionState.OnClientEvent:Connect(handleRetentionState)

-- Deuxième demande d'état (après le démarrage des deux scripts locaux) pour être sûr
-- de recevoir l'état même si le premier envoi est arrivé avant la connexion.
task.delay(0.3, function()
	RetentionState:FireServer()
end)
