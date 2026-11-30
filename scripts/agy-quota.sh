#!/usr/bin/env bash
set -euo pipefail

# Flash may launch before an interactive shell has added the mise shims.
export PATH="$PATH:${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"

agy -p /usage --output-format json --print-timeout 5s | jq -er '
  def countdown:
    if . >= 86400 then "\(. / 86400 | floor)d"
    elif . >= 3600 then "\(. / 3600 | floor)h"
    else "\([0, (. / 60 | floor)] | max)m" end;
  first(
    .command.data.groups[]?.buckets[]?
    | select(.id == "gemini-weekly")
    | select(.remaining_fraction | type == "number" and . >= 0 and . <= 1)
  )
  | "\(.remaining_fraction * 100 | round)%" +
    ((.reset_time | strings | sub("\\.[0-9]+Z$"; "Z") | try fromdateiso8601)
     // null | if . == null then "" else "↻\(. - now | countdown)" end)
'
