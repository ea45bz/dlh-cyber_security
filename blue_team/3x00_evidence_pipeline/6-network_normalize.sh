#!/bin/bash
# ------------------------------------------------------------------
# Normalises every line to the same JSON shape used for endpoint logs,
# writes all records into `normalized_events.json` (appended),
# ------------------------------------------------------------------

set -euo pipefail

EVID_DIR="/mnt/share/3x00_evidence_pipeline/evidence_pack_primary/network/"
OUT_NORM=normalized_events.json          # append to existing file
OUT_NET=network_events.json             # overwrite (new hand‑off)
OUT_NET_FW=network_events_fw.json
OUT_NET_SUR=network_events_sur.json
OUT_NET_PCAP=network_events_pcap.json

# Helper: convert epoch → ISO‑8601 UTC (YYYY-MM-DDTHH:MM:SSZ)
epoch_to_iso() { date -u -Iseconds -d "@${1}"; }

# Helper: parse PCAP start_time “MM/DD/YYYY HH:MM:SS AM/PM” → ISO
pcap_time_to_iso() {
  # GNU date accepts the given format directly when we specify %m/%d/%Y %l:%M:%S %p
  date -u +"%Y-%m-%dT%H:%M:%SZ" -d "$1"
}

# ------------------------------------------------------------------
# Ensure output files exist (create or truncate)
echo >"$OUT_NET"

# ------------------------------------------------------------------
# jq filter funtion to reade csv and put header as json keys
echo 'def objectify(headers):
def tonumberq: tonumber? // .;
  def trimq:
    if type == "string" then sub("^ +"; "") | sub(" +$"; "") else . end;
  def tonullq: if . == "" then null else . end;
  . as $row
  | reduce range(0; headers | length) as $i
      ({}; .[headers[$i]] = ($row[$i] | trimq | tonumberq | tonullq));

.[0] as $headers
| reduce (.[1:][] | select(length > 0)) as $row
    ([]; . + [$row | objectify($headers)])'  >csv2json.jq
# ------------------------------------------------------------------
# transform csv to json
tr -d '\015' < "$EVID_DIR/firewall.csv" | jq -cR 'split(",")' |
        jq -csf csv2json.jq | jq -c '.[] + {
          event_category: "network",
          source_type: "firewall",
          source_origin: "network_text"
         }' >"$OUT_NET_FW"


# ------------------------------------------------------------------
# read suricata json

jq -c  '. + {
         timestamp: .timestamp,
         source_type: "suricata",
         event_category: "network_alert",
         # raw_message: (. | tostring),
         event_data: .alert.signature,
         severity: .alert.severity,
         src_ip: .src_ip,
         src_port: .src_port,
         dest_ip: .dest_ip,
         dest_port: .dest_port,
         protocol: .proto
       }' "${EVID_DIR}/suricata_eve.json" >>"$OUT_NET_SUR"

# ------------------------------------------------------------------
# read pcap  json
    jq -c '. + {
         timestamp: .start_time ,
         source_type: "pcap",
         event_category: "network_flow",
         raw_message: (. | tostring),
         src_ip: .src_ip,
         dst_ip: .dst_ip,
         protocol: .protocol,
         bytes_in: .bytes_in,
         bytes_out: .bytes_out
       }' "${EVID_DIR}/pcap_summary.json" >"$OUT_NET_PCAP"

# ------------------------------------------------------------------
# copy output
cat "$OUT_NET_FW" "$OUT_NET_SUR" "$OUT_NET_PCAP">>"$OUT_NET"
cat "$OUT_NET" >> "$OUT_NORM"
# ------------------------------------------------------------------
# Summary
printf '\n%s\n' "firewall.csv        : $(wc -l < $OUT_NET_FW) records normalized"
printf '%s\n'   "suricata_eve.json   : $(wc -l < $OUT_NET_SUR) records normalized"
printf '%s\n'   "pcap_summary.json   : $(wc -l < $OUT_NET_PCAP) records normalized"
printf 'appended to normalized_events.json\n'
printf 'network_events.json written\n'

rm $OUT_NET_FW $OUT_NET_PCAP $OUT_NET_SUR
