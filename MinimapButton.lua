local _, Taxi = ...

local MinimapButton = {}
Taxi.MinimapButton = MinimapButton

local MEDIA = ("Interface\\AddOns\\%s\\Media\\pin.png"):format(Taxi.ADDON or "TaxiCab")
-- Sizes match Blizzard's MiniMap-TrackingBorder atlas (ring lives in the texture's top-left).
local BTN_SIZE = 31
local ICON_SIZE = 20
local BORDER_SIZE = 53
local DEFAULT_ANGLE = 220

local btn

local function db()
  return Taxi.Self and Taxi.Self.DB and Taxi.Self.DB() or nil
end

local function angle()
  local d = db()
  return (d and d.minimapAngle) or DEFAULT_ANGLE
end

local function setAngle(deg)
  local d = db()
  if d then d.minimapAngle = deg end
end

local function position()
  if not btn or not Minimap then return end
  local rad = math.rad(angle())
  local radius = (Minimap:GetWidth() / 2) + 8
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

function MinimapButton.Init()
  if btn or not Minimap then return end

  btn = CreateFrame("Button", "TaxiMinimapButton", Minimap)
  btn:SetSize(BTN_SIZE, BTN_SIZE)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  btn:RegisterForClicks("LeftButtonUp")
  btn:RegisterForDrag("LeftButton")
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

  -- Icon offset matches LibDBIcon: tracking-border ring is biased in its atlas.
  local tex = btn:CreateTexture(nil, "BACKGROUND")
  tex:SetSize(ICON_SIZE, ICON_SIZE)
  tex:SetPoint("TOPLEFT", 7, -5)
  tex:SetTexture(MEDIA)
  -- Clip to a circle so square corners can't poke past the minimap border.
  tex:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  btn.icon = tex

  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetSize(BORDER_SIZE, BORDER_SIZE)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  btn:SetScript("OnClick", function()
    if Taxi.UI and Taxi.UI.Toggle then
      Taxi.UI.Toggle()
    end
  end)

  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(Taxi.TITLE or "Taxi Cab", 0.4, 0.8, 1)
    GameTooltip:AddLine("Click to open", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Drag to move", 0.5, 0.5, 0.5)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  btn:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function(s)
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cx, cy = cx / scale, cy / scale
      local deg = math.deg(math.atan2(cy - my, cx - mx))
      setAngle(deg)
      position()
    end)
  end)
  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
  end)

  position()
  btn:Show()
end

function MinimapButton.UpdatePosition()
  position()
end
