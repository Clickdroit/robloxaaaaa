--!strict
--[[
	UiFactory (module client partagé)
	Fabriques d'éléments pour le contenu des panneaux construits en code par
	ShopController, RetentionController et PrestigeController.
	Mêmes styles, mêmes propriétés et mêmes noms de nœuds qu'avant la mutualisation :
	chaque contrôleur garde ses propres noms et son propre ordre d'affichage.
]]

local UiFactory = {}

-- Couleurs communes aux trois panneaux.
UiFactory.COLOR_SECTION = Color3.fromRGB(255, 206, 100) -- titres de section (doré)
UiFactory.COLOR_LABEL = Color3.fromRGB(220, 208, 190) -- texte des lignes
UiFactory.COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
UiFactory.COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64) -- bouton gris (inactif / en attente)

-- Compteur d'ordre automatique pour les panneaux dont les lignes s'empilent dans l'ordre de création.
function UiFactory.orderCounter(): () -> number
	local value = 0
	return function(): number
		value += 1
		return value
	end
end

-- Titre de section : petit texte doré, gras, aligné à gauche en bas de ligne.
-- height par défaut 22 ; textSize par défaut 14.
function UiFactory.section(
	parent: Instance,
	name: string,
	order: number,
	title: string,
	textSize: number?,
	height: number?
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.new(1, 0, 0, height or 22)
	label.BackgroundTransparency = 1
	label.Text = title
	label.TextColor3 = UiFactory.COLOR_SECTION
	label.Font = Enum.Font.BuilderSansBold
	label.TextSize = textSize or 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Bottom
	label.Parent = parent
	return label
end

-- Ligne de texte : taille automatique (9 à 13), retour à la ligne, alignée à gauche.
function UiFactory.rowLabel(
	parent: Instance,
	name: string,
	order: number,
	height: number,
	text: string?,
	color: Color3?
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.LayoutOrder = order
	label.Size = UDim2.new(1, 0, 0, height)
	label.BackgroundTransparency = 1
	label.Text = text or ""
	label.TextColor3 = color or UiFactory.COLOR_LABEL
	label.Font = Enum.Font.BuilderSans
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize = 9
	limit.MaxTextSize = 13
	limit.Parent = label
	label.Parent = parent
	return label
end

-- Bouton de ligne : même gabarit que les autres panneaux (coins arrondis, texte 9 à 13).
function UiFactory.rowButton(
	parent: Instance,
	name: string,
	order: number,
	height: number,
	text: string?
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.LayoutOrder = order
	button.Size = UDim2.new(1, 0, 0, height)
	button.BackgroundColor3 = UiFactory.COLOR_BUTTON_OFF
	button.BorderSizePixel = 0
	button.Text = text or ""
	button.TextColor3 = UiFactory.COLOR_TEXT_ON
	button.Font = Enum.Font.BuilderSansBold
	button.TextScaled = true
	button.TextWrapped = true
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = button
	local limit = Instance.new("UITextSizeConstraint")
	limit.MinTextSize = 9
	limit.MaxTextSize = 13
	limit.Parent = button
	button.Parent = parent
	return button
end

-- Change la couleur d'un bouton selon son état (achat possible, inactif, possédé…).
function UiFactory.setButtonLook(button: TextButton, background: Color3, textColor: Color3)
	button.BackgroundColor3 = background
	button.TextColor3 = textColor
end

-- Nombre avec une virgule (4.5 -> « 4,5 »).
function UiFactory.formatDecimal(value: number): string
	return (string.gsub(string.format("%.1f", value), "%.", ","))
end

-- Multiplicateur sans zéro inutile (1.50 -> « 1,5 », 4.00 -> « 4 »).
function UiFactory.formatMultiplier(value: number): string
	local text = string.format("%.2f", value)
	text = string.gsub(text, "%.?0+$", "")
	return (string.gsub(text, "%.", ","))
end

return UiFactory
