#!/usr/bin/env bash
# Zkopíruje rozšíření _extensions/kdaiz z kořene repozitáře do startovacích
# projektů en/ a manuscript/, aby je šlo instalovat i samostatně
# (quarto use template vaclavstepan/kdaiz-zp-template-quarto/en).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
for dir in en manuscript; do
  [ -d "$root/$dir" ] || continue
  rm -rf "$root/$dir/_extensions/kdaiz"
  mkdir -p "$root/$dir/_extensions"
  cp -R "$root/_extensions/kdaiz" "$root/$dir/_extensions/kdaiz"
  echo "synchronizováno: $dir/_extensions/kdaiz"
done
