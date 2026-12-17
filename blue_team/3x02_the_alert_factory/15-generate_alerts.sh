#!/bin/bash
# 15-generate_alerts.sh – produce the production alert queue for Tier‑1 triage
# DRAFT NOT FUNCTIONAL

set -euo pipefail

HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
BASELINE_PKG=${BASELINE_PKG:-"$HOME/3x01_package/baseline_package"}

RULES_BASE=rules/sigma
TUNED_RULES="$RULES_BASE/tuned"
ALL_RULES=$(find "$RULES_BASE" -name "*.yml" ! -path "$TUNED_RULES/*")

EVAL_START=$(jq -r '.evaluation_window.start' "$HANDOFF_DIR/baseline_summary.json")
EVAL_END=$(jq -r '.evaluation_window.end'   "$HANDOFF_DIR/baseline_summary.json")
WINDOW="$EVAL_START,$EVAL_END"

# Load auxiliary data
declare -A PRIORITY      # rule_id -> priority_score
declare -A RANKINGS     # rule_id -> {title, level}
declare -A ATTACK_TAKS  # rule_id -> array of technique IDs
declare -a ASSET_CONTEXT=()

for r in "$BASELINE_PKG/attack_coverage.json"; do
    if [[ ! -f $r ]]; then break; fi
    while read -r line; do
        rid=$(echo "$line" | jq -r '.rule_id')
        PRIORITY[$rid]=$(echo "$line" | jq -r '.priority_score')
        RANKINGS[$rid]="$(echo "$line" | jq -r '.rule_title') $(echo "$line" | jq -r '.level')"
        ATTACK_TAKS[$rid]=($(echo "$line" | jq -r '.techniques[]'))
    done < <(jq -c '.rules' "$BASELINE_PKG/rule_prioritization.json")
done

ASSET_CONTEXT=($(jq -c '.[]' "$HANDOFF_DIR/context/asset_inventory.json"))

# --------------------------------------------------------------------------- #
# Helper: compute deterministic UUID5 (namespace + event_ref)
uuid_ns=$(python3 - <<'PY'
import uuid, os
print(uuid.uuid5(uuid.NAMESPACE_DNS, "meddefense.alert").hex)
PY
)

function uuid5() {
    python3 -c "
import sys, uuid, hashlib
ns = uuid.UUID('$uuid_ns')
node = str(sys.argv[1]).encode()
print(str(uuid.uuid5(ns, node.hex)))
" "$1"
}

# --------------------------------------------------------------------------- #
# Run all rules and accumulate matches
raw_matches=0
declare -A dedup_key_counts

matches=()

for rule_file in $ALL_RULES; do
    # prefer tuned variant if it exists
    base=$(basename "$rule_file")
    tuned="$TUNED_RULES/$base"
    runfile=${tuned:-$rule_file}

    out=$(
        ./3-sigma_runner.sh "$runfile" --window "$WINDOW" 2>/dev/null
    )
    rc=$?
    if [[ $rc -ne 0 ]]; then continue; fi

    rule_id=$(echo "$out" | jq -r '.rule_id')
    matches+=("$out")
    raw_matches=$((raw_matches + $(echo "$out" | jq -r '.match_count')))
done

# --------------------------------------------------------------------------- #
alert_objects=()
event_hash_set=()

for out in "${matches[@]}"; do
    rule_id=$(echo "$out" | jq -r '.rule_id')
    title_level=$(echo "${RANKINGS[$rule_id]}")
    priority=${PRIORITY[$rule_id]:-0}
    techs="${ATTACK_TAKS[$rule_id]-}"
    for m in $(echo "$out" | jq -c '.matches[]'); do
        event_ref=$(echo "$m" | jq -r '.event_ref')
        uuid=$(uuid5 "$rule_id:$event_ref")
        # Build event summary subset
        ts=$(echo "$m" | jq -r '.timestamp')
        host=$(echo "$m" | jq -r '.hostname')
        user=$(echo "$m" | jq -r '.user')
        src_ip=$(echo "$m" | jq -r '.src_ip')
        dst_ip=$(echo "$m" | jq -r '.dst_ip')
        proc_name=$(echo "$m" | jq -r '.process_name')
        can_lab=$(echo "$m" | jq -r '.canonical_label')
        cat=$(echo "$m" | jq -r '.event_category')

        summary=$(jq -n \
            --arg ts "$ts" \
            --arg host "$host" \
            --arg user "$user" \
            --arg src_ip "$src_ip" \
            --arg dst_ip "$dst_ip" \
            --arg proc "$proc_name" \
            --arg can "$can_lab" \
            --arg cat "$cat" \
            '{timestamp:$ts,hostname:$host,user:$user,src_ip:$src_ip,dst_ip:$dst_ip,
              process_name:$proc,canonical_label:$can,event_category:$cat}')

        # compute evidence hash
        raw_rec=$(sed -n "${event_ref}p" "$HANDOFF_DIR/data/enriched_events.json")
        ev_hash=$(echo -n "$raw_rec" | sha256sum | awk '{print $1}')

        # Asset context lookup
        asset=()
        for a in "${ASSET_CONTEXT[@]}"; do
            if [[ $(echo "$a" | jq -r '.hostname') == "$host" ]]; then
                asset=$a
                break
            fi
        done

        dedup_key="${rule_id}|${host}|${user}"
        # de‑dup within 60 s – keep the earliest event per key
        if [[ ${dedup_key_counts[$dedup_key]+x} ]]; then
            prev_ts=${dedup_key_counts["$dedup_key"]%%|*}
            prev_event=${dedup_key_counts["$dedup_key"]##*|}
            ts_sec=$(date -d "$ts" +%s)
            prev_sec=$(date -d "$prev_ts" +%s)
            if (( ts_sec < prev_sec )); then
                dedup_key_counts["$dedup_key"]="${ts}|${event_ref}"
                continue
            else
                continue
            fi
        else
            dedup_key_counts["$dedup_key"]="${ts}|${event_ref}"
        fi

        alert_objects+=(
            "$(jq -n \
                --arg id "$uuid" \
                --arg gen "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
                --arg rid "$rule_id" \
                --arg ttitle "${title_level%% *}" \
                --arg level "${title_level##* }" \
                --arg prio "$priority" \
                --arg json "$(echo "$techs" | jq -R . | jq -cs .)" \
                --arg ev_hash "$ev_hash" \
                --arg status "new" \
                '$ARGS.named |
                 {alert_id:$id,generated_at:$gen,
                  rule_id:$rid,rule_title:$ttitle,rule_level:$level,
                  priority_score: ($prio|tonumber),
                  event_ref:$event_ref,
                  event_summary:$summary|fromjson,
                  asset_context:$asset|fromjson,
                  attack_techniques:($json|fromjson),
                  status:$status,evidence_hash:$ev_hash}'
            )"
        )
    done
done

# --------------------------------------------------------------------------- #
# Sort alerts by priority (desc), then timestamp asc
sorted_alerts=$(printf "%s\n" "${alert_objects[@]}" | jq -s 'sort_by(-.priority_score, .event_summary.timestamp)')

total=${#alert_objects[@]}
deduped=$(( total ))

# Write JSON array
echo "$sorted_alerts" >"$HANDOFF_DIR/alert_queue.json"

# Schema for 3x03
cat >"$HANDOFF_DIR/alert_queue_schema.json" <<'SCHEMA'
{
  "type":"array",
  "items":{
    "type":"object",
    "properties":{
      "alert_id":{"type":"string"},
      "generated_at":{"type":"string","format":"date-time"},
      "rule_id":{"type":"string"},
      "rule_title":{"type":"string"},
      "rule_level":{"type":"string"},
      "priority_score":{"type":"number"},
      "event_ref":{"type":"integer"},
      "event_summary":{
        "type":"object",
        "properties":{
          "timestamp":{"type":"string","format":"date-time"},
          "hostname":{"type":"string"},
          "user":{"type":"string"},
          "src_ip":{"type":"string"},
          "dst_ip":{"type":"string"},
          "process_name":{"type":"string"},
          "canonical_label":{"type":"string"},
          "event_category":{"type":"string"}
        },
        "required":["timestamp","hostname"]
      },
      "asset_context":{
        "type":"object",
        "properties":{
          "hostname":{"type":"string"},
          "role":{"type":"string"},
          "criticality":{"type":"string"},
          "os":{"type":"string"},
          "owner":{"type":"string"},
          "zone":{"type":"string"}
        },
        "required":["hostname"]
      },
      "attack_techniques":{"type":"array","items":{"type":"string"}},
      "status":{"type":"string"},
      "evidence_hash":{"type":"string"}
    },
    "required":[
      "alert_id","generated_at","rule_id",
      "rule_title","rule_level","priority_score",
      "event_ref","event_summary","asset_context",
      "attack_techniques","status","evidence_hash"
    ]
  }
}
SCHEMA

# --------------------------------------------------------------------------- #
echo "$(( $raw_matches )) raw matches"
echo "$deduped after deduplication"

echo -n "top 5 alerts\n"
for i in {0..4}; do
    rec=$(printf "%s\n" "${alert_objects[@]}" | jq ".[$i]" 2>/dev/null)
    if [[ -z $rec ]]; then break; fi
    rid=$(echo "$rec" | jq -r '.rule_id')
    title=$(echo "$rec" | jq -r '.rule_title')
    lvl=$(echo "$rec" | jq -r '.rule_level')
    prio=$(echo "$rec" | jq -r '.priority_score')
    host=$(echo "$rec" | jq -r '.event_summary.hostname')
    printf " %d  %.1f  %-9s  %-30s %s\n" $((i+1)) $prio "$lvl" "$rid" "$host"
done

echo
printf "%-20s : %d alerts\n" "alert_queue.json" "$deduped"
echo "alert_queue_schema.json : written"
