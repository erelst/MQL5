#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
{
  cat hybrid_core.mqhpart
  echo
  cat _smc_struct.mqhpart
  echo "SSMCStructureCache g_smc_cache[];"
  echo "// --- SMC ENGINE (ExpV2 extract) ---"
  cat _smc_engine.mqhpart
  echo
  cat hybrid_runtime.mqhpart
} > HybridICTSMC_GridHedge.mq5
echo "Built HybridICTSMC_GridHedge.mq5 ($(wc -l < HybridICTSMC_GridHedge.mq5) lines)"
