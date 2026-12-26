#!/bin/sh
# Map m_vlsit_sha_top to a standard-cell library and measure register-to-register delay (TBD-005).
# usage: sh run_syn.sh <base|boot|cdc|safe|asilb|asild> <output dir>
#   base  CFG-BASE of section 8 of the specification (default parameters)
#   boot  CFG-BOOT of section 8 of the specification
#   cdc   CFG-BASE with PARA_CSR_ASYNC = 1, for the netlist check of the clock crossings
#   safe  CFG-BOOT with the duplicate, parity, recompute and alarm options
#   asilb CFG-BOOT with PARA_ASIL_TARGET = 1
#   asild CFG-BOOT with PARA_ASIL_TARGET = 2
# Environment: SHA_LIB     Liberty file (default: gscl45nm.lib of 023_USB20_Controller, read only)
#              SHA_PERIOD  clock period in ps (default 2000, the 500 MHz of ASM-003)
#              PYTHON      Python 3 (default python)
# Needs yosys with the slang plugin in PATH. The result is a pre-layout estimate: cell delays from
# Liberty with pin loads, no wire load, no clock tree, one typical corner.
# Exit: 0 every internal path meets the period, 1 some path does not, 2 the flow could not run.
HERE=$(cd "$(dirname "$0")" && pwd); WS=$HERE/../..; RTL=$HERE/../rtl
CFG=$1; OUT=$2
[ -n "$OUT" ] || { echo "usage: sh run_syn.sh <base|boot|cdc|safe|asilb|asild> <output dir>"; exit 2; }
if command -v cygpath > /dev/null 2>&1; then
  WS=$(cygpath -m "$WS"); RTL=$(cygpath -m "$RTL"); HERE=$(cygpath -m "$HERE")
fi
LIB=${SHA_LIB:-$WS/023_USB20_Controller/syn/pdk_freepdk45/gscl45nm.lib}
case "$CFG" in
  base) GP="" ;;
  boot) GP="-G PARA_EN_SHA224=1 -G PARA_EN_SHA256=1 -G PARA_EN_SHA384=1 -G PARA_EN_SHA512=1 -G PARA_S256_UNR=2 -G PARA_S512_UNR=2 -G PARA_DMA=1" ;;
  safe) GP="-G PARA_EN_SHA224=1 -G PARA_EN_SHA256=1 -G PARA_EN_SHA384=1 -G PARA_EN_SHA512=1 -G PARA_S256_UNR=2 -G PARA_S512_UNR=2 -G PARA_DMA=1 -G PARA_FAULT_DUP=1 -G PARA_FAULT_PAR=1 -G PARA_FAULT_REDO=1 -G PARA_ALARM=1" ;;
  asilb) GP="-G PARA_EN_SHA224=1 -G PARA_EN_SHA256=1 -G PARA_EN_SHA384=1 -G PARA_EN_SHA512=1 -G PARA_S256_UNR=2 -G PARA_S512_UNR=2 -G PARA_DMA=1 -G PARA_ASIL_TARGET=1" ;;
  asild) GP="-G PARA_EN_SHA224=1 -G PARA_EN_SHA256=1 -G PARA_EN_SHA384=1 -G PARA_EN_SHA512=1 -G PARA_S256_UNR=2 -G PARA_S512_UNR=2 -G PARA_DMA=1 -G PARA_ASIL_TARGET=2" ;;
  cdc)  GP="-G PARA_CSR_ASYNC=1" ;;
  *) echo "unknown configuration $CFG"; exit 2 ;;
esac
command -v yosys > /dev/null 2>&1 || { echo "yosys not found in PATH"; exit 2; }
[ -f "$LIB" ] || { echo "Liberty file not found: $LIB"; exit 2; }
mkdir -p "$OUT/tmp"; rm -f "$OUT/net.json"
# The delivered filelist is the only source list; ../../ in it is the repository root.
FILES=$(tr -d '\r' < "$RTL/filelist.f" | sed '/^ *#/d;/^ *\/\//d;/\.sv/!d' | sed "s|^\.\./\.\./|$WS/|;t;s|^|$RTL/|")
cat > "$OUT/syn.ys" <<Y
plugin -i slang
read_slang --top m_vlsit_sha_top $GP -D VLSIT_SYNTHESIS --keep-hierarchy $(echo $FILES)
hierarchy -check -top m_vlsit_sha_top
synth -flatten -noabc -extra-map +/choices/kogge-stone.v -top m_vlsit_sha_top -run begin:check
opt -full
techmap
opt
dfflibmap -liberty $LIB
abc -liberty $LIB -D ${SHA_PERIOD:-2000} -script "+strash;ifraig;scorr;dc2;dc2;strash;if,-g,-K,6;strash;if,-g,-K,6;strash;if,-g;strash;dch,-f;map,-B,0.9,-D,${SHA_PERIOD:-2000};topo;buffer,-c,-N,12;upsize,{D};dnsize,{D};upsize,{D};dnsize,{D};stime,-p"
opt_clean -purge
stat -liberty $LIB
write_json $OUT/net.json
Y
# synth -noabc: its generic mapping starts one ABC process for each FIFO word enable; the library mapping
# below optimizes the same logic once.
# Each run has its own temporary folder, so parallel runs do not touch each other's ABC files.
T=$OUT/tmp; command -v cygpath > /dev/null 2>&1 && T=$(cygpath -w "$T")
TMP=$T TEMP=$T TMPDIR=$OUT/tmp yosys -Q -l "$OUT/syn.log" "$OUT/syn.ys" > /dev/null 2>&1
[ -f "$OUT/net.json" ] || { echo "synthesis failed: $(grep -m1 ERROR "$OUT/syn.log")"; exit 2; }
"${PYTHON:-python}" "$HERE/sta.py" "$OUT/net.json" "$LIB" "${SHA_PERIOD:-2000}" 99 -top 5 -v > "$OUT/sta.txt" 2>&1
grep "^flops\|^==\|^RESULT" "$OUT/sta.txt" || { tail -2 "$OUT/sta.txt"; exit 2; }
grep -q "^RESULT: PASS" "$OUT/sta.txt"
