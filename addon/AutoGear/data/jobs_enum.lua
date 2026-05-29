-- jobs_enum.lua — job short name → FFXI job ID.
-- Matches windower.res.jobs IDs (and LSB/retail engine).
-- Used by solver to evaluate latent conditions (MAINJOB, SUBJOB).

local M = {
  WAR=1, MNK=2, WHM=3, BLM=4, RDM=5, THF=6, PLD=7, DRK=8,
  BST=9, BRD=10, RNG=11, SAM=12, NIN=13, DRG=14, SMN=15, BLU=16,
  COR=17, PUP=18, DNC=19, SCH=20, GEO=21, RUN=22,
  -- 23 None
}

function M.id(short)
  if not short then return nil end
  return M[short:upper()]
end

return M
