#!/bin/bash
# Compares build orders: 45 minutes of play on four maps each, the maps of one
# order in parallel, the orders one after another. About 5-15 minutes an order.
# Usage: bash tools/run-orders.sh [order ...]   (default: every order)
# The result of each order goes to .claude/runs/order-<name>.txt, the logs to
# %TEMP%\aimod-order\<name>-<seed>.
cd "$(dirname "$0")/.." || exit 1
ORDERS=${*:-replay steel steel-lean steel-lean2}
SEEDS="1 4 42 1234567"
WORK="$(cygpath -w "${TMPDIR:-/tmp}")\\aimod-order"
mkdir -p .claude/runs "$(cygpath -u "$WORK")"
for v in $ORDERS; do
  for s in $SEEDS; do
    powershell -ExecutionPolicy Bypass -File tools/run-headless.ps1 -Peaceful -Order "$v" -Seed "$s" -Ticks 162000 -Brief \
      -WorkDir "$WORK\\$v-$s" > "$(cygpath -u "$WORK")/$v-$s.txt" 2>&1 &
  done
  wait
  OUT=".claude/runs/order-$v.txt"
  : > "$OUT"
  for s in $SEEDS; do
    cat "$(cygpath -u "$WORK")/$v-$s.txt" >> "$OUT"
  done
  cat "$OUT"
done
