#!//bin/bash
# 2-query_toolkit.sh – ad‑hoc queries over the enriched event set
#
# Hand-off location (default)
HANDOFF_DIR=${HANDOFF_DIR:-"$HOME/3x00_handoff/evidence_handoff"}
DATAFILE=$HANDOFF_DIR/data/enriched_events.json

usage() {
cat <<EOF
query_toolkit.sh <verb> [options]

verbs:
  filter    emit matching records as ndjson
            --source   <type>
            --host     <hostname>
            --from     <ISO‑8601>
            --to       <ISO‑8601>
            --category <category>

  top      top N values of a field (descending by count)
            --field <name>   (required)
            --limit <n>      (required)
            [filters as above]

  distinct distinct values of a field
            --field <name>   (required)
            [filters]

  count    number of matching records
            [filters]

  window   bucketed counts by time window
            --field <timestamp-field>
            --bucket <hour|day>
            [filters]

  help     show this message
EOF
}

# ---------- option parsing helpers ----------
declare -A filters

build_jq_select() {
    # Build a jq filter from the collected --filter options.
    local sel='select(true'
    [[ ${filters[source]+x} ]] && sel+=" and (.source_type==\"${filters[source]}\")"
    [[ ${filters[host]+x}   ]] && sel+=" and (.hostname==\"${filters[host]}\")"
    [[ ${filters[from]+x}   ]] && sel+=" and (.timestamp>=\"${filters[from]}\")"
    [[ ${filters[to]+x}     ]] && sel+=" and (.timestamp<=\"${filters[to]}\")"
    [[ ${filters[category]+x}} ]] && sel+=" and (.event_category==\"${filters[category]}\")"
    sel+=')'
    echo "$sel"
}

# ---------- verb implementations ----------
do_filter() {
    local jq_sel=$(build_jq_select)
    jq -c "$jq_sel" "$DATAFILE"
}

do_top() {
    if [[ -z ${filters[field]+x} || -z ${filters[limit]+x} ]]; then
        echo "Error: --field and --limit required for top" >&2; exit 1
    fi
    local jq_sel=$(build_jq_select)
    # Extract field, count, sort, limit
    jq -c "$jq_sel" "$DATAFILE" |
        jq -r ".\"${filters[field]}\"" | \
        sort | uniq -c | sort -nr | head -n ${filters[limit]} | awk '{print $2"\t"$1}'
}

do_distinct() {
    if [[ -z ${filters[field]+x} ]]; then
        echo "Error: --field required for distinct" >&2; exit 1
    fi
    local jq_sel=$(build_jq_select)
    jq -c "$jq_sel" "$DATAFILE" |
        jq -r ".\"${filters[field]}\"" | sort -u
}

do_count() {
    local jq_sel=$(build_jq_select)
    jq -c "$jq_sel" "$DATAFILE" | wc -l
}

do_window() {
    if [[ -z ${filters[field]+x} || -z ${filters[bucket]+x} ]]; then
        echo "Error: --field and --bucket required for window" >&2; exit 1
    fi
    local bucket=${filters[bucket]}
    local jq_sel=$(build_jq_select)
    # Build bucket string in jq
    jq -c "$jq_sel" "$DATAFILE" |
    jq -r '
        def make_bucket($b):
            if $b=="hour"
                then (.timestamp | strptime("%Y-%m-%dT%H:%M:%SZ") | mktime | strftime("%Y-%m-%d %H:00"))
            else
                (.timestamp | strptime("%Y-%m-%dT%H:%M:%SZ") | mktime | strftime("%Y-%m-%d"))
            end;
        .[] | make_bucket("'"$bucket"'")
    ' | sort | uniq -c | sort -nr | awk '{print $2"\t"$1}'
}

# ---------- main ----------
verb=$1
shift || true

case "$verb" in
    filter)
        # collect filters
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --source)   filters[source]=$2; shift;;
                --host)     filters[host]=$2; shift;;
                --from)     filters[from]=$2; shift;;
                --to)       filters[to]=$2; shift;;
                --category) filters[category]=$2; shift;;
                *) echo "Unknown option $1" >&2; exit 1 ;;
            esac
            shift
        done
        do_filter
        ;;

    top)
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --field)   filters[field]=$2; shift;;
                --limit)   filters[limit]=$2; shift;;
                --source)  filters[source]=$2; shift;;
                --host)    filters[host]=$2; shift;;
                --from)    filters[from]=$2; shift;;
                --to)      filters[to]=$2; shift;;
                --category)filters[category]=$2; shift;;
                *) echo "Unknown option $1" >&2; exit 1 ;;
            esac
            shift
        done
        do_top
        ;;

    distinct)
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --field)   filters[field]=$2; shift;;
                --source)  filters[source]=$2; shift;;
                --host)    filters[host]=$2; shift;;
                --from)    filters[from]=$2; shift;;
                --to)      filters[to]=$2; shift;;
                --category)filters[category]=$2; shift;;
                *) echo "Unknown option $1" >&2; exit 1 ;;
            esac
            shift
        done
        do_distinct
        ;;

    count)
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --source)  filters[source]=$2; shift;;
                --host)    filters[host]=$2; shift;;
                --from)    filters[from]=$2; shift;;
                --to)      filters[to]=$2; shift;;
                --category)filters[category]=$2; shift;;
                *) echo "Unknown option $1" >&2; exit 1 ;;
            esac
            shift
        done
        do_count
        ;;

    window)
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --field)   filters[field]=$2; shift;;
                --bucket)  filters[bucket]=$2; shift;;
                --source)  filters[source]=$2; shift;;
                --host)    filters[host]=$2; shift;;
                --from)    filters[from]=$2; shift;;
                --to)      filters[to]=$2; shift;;
                --category)filters[category]=$2; shift;;
                *) echo "Unknown option $1" >&2; exit 1 ;;
            esac
            shift
        done
        do_window
        ;;

    help|*)
        usage
        ;;
esac

exit 0
