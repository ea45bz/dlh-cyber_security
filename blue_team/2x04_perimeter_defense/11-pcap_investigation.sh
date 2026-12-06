#!/bin/bash
# 11-pcap_investigation.sh – detailed, protocol‑level analysis of a single PCAP

set -euo pipefail
IFS=$'\n\t'

PCAP=${1:-/home/analyst/MedDefense_Lab/PCAPs/suspicious_session.pcap}
TMP=$(mktemp -d)

# --------------------------------------------------------------------
if [[ ! -f "$PCAP" ]]; then
    echo "PCAP file not found: $PCAP" >&2
    exit 1
fi

echo "[*] PCAP: $PCAP"

# gather some basic stats
duration=$(tshark -r "$PCAP" -qz io,stat,0 | grep 'seconds' | awk '{print $2}')
packets=$(tshark -r "$PCAP" -c 1 -T fields -e frame.number | tail -n1)
echo "[*] Duration: $duration s     Packets: $(printf '%s\n' $packets | tr -d '[:space:]')"

# --------------------------------------------------------------------
declare -A result
count=()

# helper to run tshark and capture output
run() {
    local label=$1; shift
    echo "[*] Extracting $label... "
    out=$(tshark -r "$PCAP" "$@" 2>/dev/null || true)
    printf "%s\n" "$out"
}

# TCP conv – top 10
tcp_conv_raw=$(run 'TCP conversations' -q -z conv,tcp)
count[tcp]=$(echo "$tcp_conv_raw" | wc -l)
top_tcp=$(echo "$tcp_conv_raw" | sort -k5nr | head -n10)

# UDP conv
udp_conv_raw=$(run 'UDP conversations' -q -z conv,udp)
count[udp]=$(echo "$udp_conv_raw" | wc -l)
top_udp=$(echo "$udp_conv_raw" | sort -k5nr | head -n10)

# DNS queries (response==0)
dns_q_raw=$(run 'DNS queries' -Y 'dns.flags.response==0' \
    -T fields -e frame.time_epoch -e ip.src -e dns.qry.name -e dns.qry.type)
count[dns]=$(echo "$dns_q_raw" | wc -l)

# HTTP requests
http_req_raw=$(run 'HTTP requests' -Y 'http.request' \
    -T fields -e frame.time_epoch -e ip.src -e ip.dst -e http.host \
    -e http.request.method -e http.request.uri)
count[http]=$(echo "$http_req_raw" | wc -l)

# TLS SNI
tls_sni_raw=$(run 'TLS SNI' -Y 'tls.handshake.type==1' \
    -T fields -e frame.time_epoch -e ip.src -e ip.dst \
    -e tls.handshake.extensions_server_name)
count[tls]=$(echo "$tls_sni_raw" | wc -l)

# File transfers (http or smb2 filename)
file_raw=$(run 'File transfers' -Y '"http.content_type" or "smb2.filename"' \
    -T fields -e frame.time_epoch -e ip.src -e ip.dst \
    -e http.file_data -e smb2.filename)
count[file]=$(echo "$file_raw" | wc -l)

# Protocol distribution
proto_dist_raw=$(tshark -r "$PCAP" -q -z io,phs 2>/dev/null || true)
proto_dist=$(
    echo "$proto_dist_raw" |
    awk '/^   [0-9]/ {next} /^[a-z]/{print $1, $2}' |
    sed 's/ %//g' | paste -sd',' -
)

# --------------------------------------------------------------------
# Build JSON
echo "[*] Building report…"

json=$(jq -n \
  --arg pcap "$PCAP" \
  --arg duration "$(printf "%.2f" "$duration")" \
  --arg packets "$packets" \
  --argjson tcp_conv "$(echo "$top_tcp" | jq -Rsa 'split("\n")[:-1]')" \
  --argjson udp_conv "$(echo "$top_udp" | jq -Rsa 'split("\n")[:-1]')" \
  --argjson dns_q "$(echo "$dns_q_raw" | jq -Rsa 'split("\n")[:-1]')" \
  --argjson http_req "$(echo "$http_req_raw" | jq -Rsa 'split("\n")[:-1]')" \
  --argjson tls_sni "$(echo "$tls_sni_raw" | jq -Rsa 'split("\n")[:-1]')" \
  --argjson file_tr "$(echo "$file_raw" | jq -Rsa 'split("\n")[:-1]')" \
  --arg proto "$proto_dist" \
  '{
     pcap: $pcap,
     duration_s: ($duration|tonumber),
     packets: ( $packets | tonumber ),
     conversations: {
        tcp_top10: ($tcp_conv|map(split(" ") | {src_ip: .[0], dst_ip: .[1], proto:"tcp", pkts:.2|tonumber, bytes:.3|tonumber})),
        udp_top10: ($udp_conv|map(split(" ") | {src_ip: .[0], dst_ip: .[1], proto:"udp", pkts:.2|tonumber, bytes:.3|tonumber}))
     },
     dns_queries: ($dns_q | map(split("\t") | {time:.0, src:.1, name:.2, type:.3})),
     http_requests: ($http_req | map(split("\t") | {time:.0, src:.1, dst:.2, host:.3, method:.4, uri:.5})),
     tls_sni: ($tls_sni | map(split("\t") | {time:.0, src:.1, dst:.2, sni:.3})),
     file_transfers: ($file_tr | map(split("\t") | {time:.0, src:.1, dst:.2, http_file:.3, smb_name:.4})),
     proto_distribution: $proto
   }')

echo "$json" > pcap_investigation.json

# --------------------------------------------------------------------
# Quick stdout summary
top_convs=$(echo "$top_tcp" | head -n5)
echo "Top conversations:"
printf "%s\n" "$top_convs"

# DNS long labels (>50 chars)
long_dns=$(echo "$dns_q_raw" |
    awk '{ if(length($3)>50) print $3" (" length($3)" chars)" }')
if [[ -n $long_dns ]]; then
    echo "Long DNS labels (> 50 chars):"
    printf "%s\n" "$long_dns"
fi

rm -rf "$TMP"

echo ""
echo "Report written to pcap_investigation.json"
