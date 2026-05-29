-- fixtures.lua — synthesized OwnedItem records mirroring real scan output.
-- These mirror the schema scanner.lua emits, but constructed by hand so
-- pure-Lua tests can run without Windower.

local M = {}

-- A small representative wardrobe spanning the items in data/items.lua.
M.basic_wardrobe = {
  { id = 21194, name = 'Naegling',                bag = 'wardrobe',  bag_slot = 1, count = 1, augments = {} },
  { id = 21148, name = 'Tauret',                  bag = 'wardrobe',  bag_slot = 2, count = 1, augments = {} },
  { id = 21177, name = "Aeneas",                  bag = 'wardrobe',  bag_slot = 3, count = 1, augments = {} },
  { id = 27514, name = 'Carmine Mask +1',         bag = 'wardrobe',  bag_slot = 4, count = 1, augments = {} },
  { id = 28395, name = 'Malignance Chapeau',      bag = 'wardrobe',  bag_slot = 5, count = 1, augments = {} },
  { id = 28489, name = 'Malignance Tabard',       bag = 'wardrobe2', bag_slot = 1, count = 1, augments = {} },
  { id = 27598, name = 'Adhemar Jacket +1',       bag = 'wardrobe2', bag_slot = 2, count = 1, augments = {} },
  { id = 28583, name = 'Malignance Gloves',       bag = 'wardrobe2', bag_slot = 3, count = 1, augments = {} },
  { id = 28677, name = 'Malignance Tights',       bag = 'wardrobe3', bag_slot = 1, count = 1, augments = {} },
  { id = 27773, name = 'Samnuha Tights',          bag = 'wardrobe3', bag_slot = 2, count = 1, augments = {} },
  { id = 28771, name = 'Malignance Boots',        bag = 'wardrobe3', bag_slot = 3, count = 1, augments = {} },
  { id = 27867, name = 'Carmine Greaves +1',      bag = 'wardrobe3', bag_slot = 4, count = 1, augments = {} },
  { id = 27510, name = 'Anu Torque',              bag = 'wardrobe4', bag_slot = 1, count = 1, augments = {} },
  { id = 27220, name = 'Loricate Torque +1',      bag = 'wardrobe4', bag_slot = 2, count = 1, augments = {} },
  { id = 25714, name = 'Telos Earring',           bag = 'wardrobe4', bag_slot = 3, count = 1, augments = {} },
  { id = 21672, name = 'Brutal Earring',          bag = 'wardrobe4', bag_slot = 4, count = 1, augments = {} },
  { id = 25719, name = 'Cessance Earring',        bag = 'wardrobe4', bag_slot = 5, count = 1, augments = {} },
  { id = 22443, name = 'Suppanomimi',             bag = 'wardrobe4', bag_slot = 6, count = 1, augments = {} },
  { id = 28092, name = 'Petrov Ring',             bag = 'wardrobe5', bag_slot = 1, count = 1, augments = {} },
  { id = 28091, name = 'Hetairoi Ring',           bag = 'wardrobe5', bag_slot = 2, count = 1, augments = {} },
  { id = 28090, name = 'Chirich Ring +1',         bag = 'wardrobe5', bag_slot = 3, count = 1, augments = {} },
  { id = 28546, name = 'Defending Ring',          bag = 'wardrobe5', bag_slot = 4, count = 1, augments = {} },
  { id = 28095, name = 'Niqmaddu Ring',           bag = 'wardrobe5', bag_slot = 5, count = 1, augments = {} },
  { id = 28543, name = "Rosmerta's Cape",         bag = 'wardrobe5', bag_slot = 6, count = 1,
    augments = { 'DEX+20', 'Accuracy+20 Attack+20', '"Dbl.Atk."+10' } },
  { id = 27915, name = 'Windbuffet Belt +1',      bag = 'wardrobe6', bag_slot = 1, count = 1, augments = {} },
  { id = 27916, name = 'Reiki Yotai',             bag = 'wardrobe6', bag_slot = 2, count = 1, augments = {} },
}

return M
