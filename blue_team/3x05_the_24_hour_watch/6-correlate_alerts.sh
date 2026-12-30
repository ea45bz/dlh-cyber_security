#!/bin/bash
# 6-correlate_alerts.sh
#
# Groups TP alerts into incident candidates according to the fixed rules:
#   - same host within 15 min  → temporal
#   - same user (any host)    → shared_user
#   - shared IOC              → ioc_match
#   - otherwise               → residual
###############################################################################

set -euo pipefail

##############################
# Directories / filenames
##############################
SHIFT_WORKSPACE="$HOME/bt/3x05/shift_pack"
TRIAGE_LOG="$SHIFT_WORKSPACE/alerts/triage_log.jsonl"
INC_FILE="$SHIFT_WORKSPACE/alerts/incidents.json"

[[ -f $TRIAGE_LOG ]] || { echo "[$0] ERROR: triage log missing" >&2; exit 1; }

##############################
# Load all TP records into an array
##############################
TP_RECORDS=$(jq -c '.[] |select(.classification=="true_positive")' $TRIAGE_LOG)


TP_COUNT=$(echo "$TP_RECORDS" |wc -l)
echo "[group] TP alerts: $TP_COUNT"

##############################
# Helper functions
##############################
to_epoch() {
    # ISO-8601 → epoch seconds
    date --utc -d "$1" +%s
}
sort_records_by_time() {
    printf '%s\n' "${TP_RECORDS[@]}" | jq -c '@sh "echo \(.alert_id) \(.host) \(.classification) \(.matches_ioc|join(\"|\") ) \(.classified_at)"'
}

##############################
# 1. Temporal grouping (same host, <=15 min)
##############################
declare -A temporal_group   # group id -> array of alert IDs
group_counter=0
unassigned=("${TP_RECORDS[@]}")
while (( ${#unassigned[@]} )); do
    rec=${unassigned[0]}
    host=$(jq -r '.host' <<<"$rec" )
    ts_start=$(to_epoch "$(jq -r '.classified_at' <<<"$rec")")
    group_counter=$((group_counter+1))
    gkey="temporal-$group_counter"
    temporal_group[$gkey]="$rec"

    # collect all others on same host within 15min
    new_unassigned=()
    for r in "${unassigned[@]:1}"; do
        rhost=$(jq -r '.host' <<<"$r" | normalize_host)
        if [[ $rhost == "$host" ]]; then
            rts=$(to_epoch "$(jq -r '.classified_at' <<<"$r")")
            diff=$(( (rts > ts_start) ? (rts-ts_start) : (ts_start-rts) ))
            if (( diff <= 900 )); then
                temporal_group[$gkey]="$temporal_group[$gkey]$'\n'$r"
            else
                new_unassigned+=("$r")
            fi
        else
            new_unassigned+=("$r")
        fi
    done
    unassigned=("${new_unassigned[@]}")
done

##############################
# 2. Shared‑user grouping on remaining alerts
##############################
declare -A user_group
for r in "${unassigned[@]}"; do
    usr=$(jq -r '.user // empty' <<<"$r")
    [[ -z $usr ]] && continue
    if [[ -n ${user_group[$usr]+_} ]]; then
        user_group[$usr]="$user_group[$usr]$'\n'$r"
    else
        user_group[$usr]="$r"
    fi
done

# remove those that have been grouped already
for grp in "${!user_group[@]}"; do
    recs=($(printf '%s\n' "${user_group[$grp]}" | jq -r '.alert_id'))
    for r in "${unassigned[@]}"; do
        if [[ " ${recs[*]} " == *" $(jq -r '.alert_id' <<<"$r") "* ]]; then
            # remove from unassigned
            unassigned=($(printf '%s\n' "${unassigned[@]}" | grep -vFx "$(echo "$r" | jq -c .)"))
        fi
    done
done

##############################
# 3. IOC‑match grouping on the rest
##############################
declare -A ioc_group
for r in "${unassigned[@]}"; do
    iocs=$(jq -r '.matches_ioc[]?' <<<"$r")
    for i in $iocs; do
        if [[ -n ${ioc_group[$i]+_} ]]; then
            ioc_group[$i]="$ioc_group[$i]$'\n'$r"
        else
            ioc_group[$i]="$r"
        fi
    done
done

# any alerts still ungrouped become residual
for r in "${unassigned[@]}"; do
    host=$(jq -r '.host' <<<"$r")
    if [[ ${#TEMP_GROUPS:=} -gt 0 ]]; then :; fi # dummy to keep shell quiet
    group_counter=$((group_counter+1))
    gkey="residual-$group_counter"
    temporal_group[$gkey]="$r"   # reuse the same array as for temporal
done

##############################
# Build final incidents array
##############################
incidents=()
shift_id="${SHIFT_WORKSPACE##*/}"  # e.g., shift_workspace
generated_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
today=$(date -u +"%Y%m%d")

# Helper to turn an array of JSON records into incident fields
make_incident() {
    local gkey=$1
    local recs=("${!2}")  # indirect expansion of array name

    alert_ids=(); host_set=(); user_set=(); ioc_set=()
    first_ts=0; last_ts=0
    rule=""

    for r in "${recs[@]}"; do
        aid=$(jq -r '.alert_id' <<<"$r")
        host=$(jq -r '.host' <<<"$r" | normalize_host)
        usr=$(jq -r '.user // empty' <<<"$r")
        iocs=$(jq -c '.matches_ioc[]?' <<<"$r")

        alert_ids+=("$aid"); host_set+=("$host")
        [[ -n $usr ]] && user_set+=("$usr")
        for ic in ${iocs}; do
            ioc_set+=("$ic")
        done

        ts=$(to_epoch "$(jq -r '.classified_at' <<<"$r")")
        (( ts < first_ts || first_ts==0 )) && first_ts=$ts
        (( ts > last_ts )) && last_ts=$ts

        # rule priority: temporal>shared_user>ioc_match>residual
        case $gkey in
            temporal-*) rule="temporal" ;;
            user-*) rule="shared_user" ;;
            ioc-*)   rule="ioc_match" ;;
            residual-*) rule="residual" ;;
        esac
    done

    # dedup & sort
    host_list=($(printf '%s\n' "${host_set[@]}" | sort -u))
    user_list=($(printf '%s\n' "${user_set[@]}" | sort -u))
    ioc_list=($(printf '%s\n' "${ioc_set[@]}" | sort -u))

    first_seen=$(date -u -d "@$first_ts" +"%Y-%m-%dT%H:%M:%SZ")
    last_seen=$(date -u -d "@$last_ts" +"%Y-%m-%dT%H:%M:%SZ")

    # naive confidence / category – real logic would be more complex
    case $rule in
        temporal)   conf="medium"; cat="credential_abuse" ;;
        shared_user)conf="high";   cat="lateral_movement" ;;
        ioc_match)  conf="high";   cat="c2" ;;
        residual)   conf="low";    cat="unknown" ;;
    esac

    printf '%s\n' "$(jq -n \
        --arg id "INC-${today}-$(printf %s "${gkey##*-}")" \
        --argjson hosts "$(printf '%s' "${host_list[@]}" | jq -R . | jq -cs .)" \
        --argjson users "$(printf '%s' "${user_list[@]}" | jq -R . | jq -cs .)" \
        --argjson iocs  "$(printf '%s' "${ioc_list[@]}" | jq -R . | jq -cs .)" \
        --argjson ids   "$(printf '%s' "${alert_ids[@]}" | jq -R . | jq -cs .)" \
        --arg fs "$first_seen" --arg ls "$last_seen" \
        --arg rule "$rule" --arg cat "$cat" --arg conf "$conf" \
    '{incident_id:$id,
      host_list:$hosts,
      user_list:$users,
      ioc_list:$iocs,
      alert_ids:$ids,
      first_seen:$fs,
      last_seen:$ls,
      grouping_rule:$rule,
      tentative_category:$cat,
      confidence:$conf}')"
}

# temporal groups
for key in "${!temporal_group[@]}"; do
    arr=( $(printf '%s\n' "${temporal_group[$key]}" | jq -c .) )
    incidents+=("$(make_incident "$key" arr[@])")
done

# shared user groups (already stored in user_group)
for key in "${!user_group[@]}"; do
    arr=( $(printf '%s\n' "${user_group[$key]}" | jq -c .) )
    # rename key to match expected format
    new_key="user-${key}"
    incidents+=("$(make_incident "$new_key" arr[@])")
done

# ioc groups (already stored in ioc_group)
for key in "${!ioc_group[@]}"; do
    arr=( $(printf '%s\n' "${ioc_group[$key]}" | jq -c .) )
    new_key="ioc-${key}"
    incidents+=("$(make_incident "$new_key" arr[@])")
done

# residual groups (already added as temporal-residual earlier)
# no extra handling needed – they are already in temporal_group with rule=“residual”

##############################
# Final JSON
##############################
incident_count=${#incidents[@]}
unmatched_tp=$(( TP_COUNT - incident_count ))

cat >"$INC_FILE" <<EOF
{
  "shift_id": "$shift_id",
  "generated_at": "$(printf '%s' "$generated_at")",
  "incidents": [$(printf ',\n' "${incidents[@]}" | paste -sd',' -)],
  "incident_count": $incident_count,
  "unmatched_tp_count": $unmatched_tp
}
EOF

echo "[group] incident_count=$incident_count"
[[ $incident_count -ge 3 ]] || { echo "[$0] ERROR: fewer than 3 incidents" >&2; exit 1; }
echo "[group] incidents.json written"

exit 0
