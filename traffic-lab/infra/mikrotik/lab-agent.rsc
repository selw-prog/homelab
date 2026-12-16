# lab-agent (192.168.30.20) — MikroTik hEX changes
# Scope: ONLY this host gets internet egress (HTTPS/DNS/NTP); the rest of VLAN 30
# stays air-gapped. Clients: Eero WiFi + WireGuard peers -> lab-agent:22.
#
# No :local variables: this file is safe to paste line-by-line into the CLI
# (pasted lines each run in their own scope, so variables would be empty).
# Assumes interface list "WAN" (defconf) and WireGuard interface "wireguard1";
# edit those literals if yours differ (/interface list print, /interface wireguard print).
# Review placement: every `place-before` targets the first existing drop rule in
# the forward chain. Check with: /ip firewall filter print chain=forward

# ---- Address lists ---------------------------------------------------------
/ip firewall address-list
add list=lab-agent address=192.168.30.20 comment="lab-agent shared Claude host"
add list=agent-clients address=192.168.100.0/24 comment="Eero WiFi clients"
# WireGuard peer subnet; adjust to your WG address pool:
:foreach a in=[/ip address find interface=wireguard1] do={
  add list=agent-clients address=[/ip address get $a network] comment="WireGuard peers"
}

# ---- Forward rules ---------------------------------------------------------
/ip firewall filter
# 1. Clients -> lab-agent SSH only
add chain=forward action=accept protocol=tcp dst-port=22 \
    src-address-list=agent-clients dst-address-list=lab-agent \
    connection-state=new comment="lab-agent: SSH from Eero WiFi + WG" \
    place-before=[:pick [find chain=forward action=drop] 0]
# 2. lab-agent -> internet: HTTPS (Anthropic API, apt, npm, NodeSource, Vector repo)
add chain=forward action=accept protocol=tcp dst-port=443 \
    src-address-list=lab-agent out-interface-list=WAN \
    connection-state=new comment="lab-agent: HTTPS egress" \
    place-before=[:pick [find chain=forward action=drop] 0]
# 3. lab-agent -> internet: HTTP (Debian apt mirrors use http:// by default)
add chain=forward action=accept protocol=tcp dst-port=80 \
    src-address-list=lab-agent out-interface-list=WAN \
    connection-state=new comment="lab-agent: HTTP egress (apt)" \
    place-before=[:pick [find chain=forward action=drop] 0]
# 4. lab-agent -> NTP
add chain=forward action=accept protocol=udp dst-port=123 \
    src-address-list=lab-agent out-interface-list=WAN \
    comment="lab-agent: NTP" place-before=[:pick [find chain=forward action=drop] 0]
# 5. Log + drop any other lab-agent egress attempt (visible in /log)
# connection-state=new is REQUIRED: these rules sit above defconf's
# established/related accept, so without it this rule drops mid-flow packets
# of the allowed 80/443/123 connections.
add chain=forward action=drop src-address-list=lab-agent connection-state=new \
    out-interface-list=WAN log=yes log-prefix="LABAGENT-DROP" \
    comment="lab-agent: deny other egress" \
    place-before=[:pick [find chain=forward action=drop] 0]

# ---- DNS -------------------------------------------------------------------
# lab-agent uses 192.168.30.1 as its resolver. Ensure the router answers DNS on
# vlan30-lab (input chain), and that allow-remote-requests=yes:
/ip dns set allow-remote-requests=yes
/ip firewall filter
add chain=input action=accept protocol=udp dst-port=53 src-address-list=lab-agent \
    comment="lab-agent: DNS to router" place-before=[:pick [find chain=input action=drop] 0]
add chain=input action=accept protocol=tcp dst-port=53 src-address-list=lab-agent \
    comment="lab-agent: DNS to router (tcp)" place-before=[:pick [find chain=input action=drop] 0]

# ---- NAT -------------------------------------------------------------------
# Only needed if your existing masquerade rule is scoped by src-address/list and
# excludes 192.168.30.0/24. Check: /ip firewall nat print where action=masquerade
# /ip firewall nat add chain=srcnat action=masquerade src-address-list=lab-agent \
#     out-interface-list=WAN comment="lab-agent: masquerade"

# ---- Verify ----------------------------------------------------------------
# /ip firewall filter print stats where comment~"lab-agent"
# /log print where message~"LABAGENT-DROP"
