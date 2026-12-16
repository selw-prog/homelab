#!/usr/bin/env bash
# Run as root on the Proxmox host (pve). Scopes lab-agent@pve to the traffic-lab pool.
# Already done by Claude: pool `traffic-lab` (members 101,102) and user `lab-agent@pve` (no password).
# claude@pve!mcp holds PVEAdmin, which lacks Sys.Modify on /access and Permissions.Modify,
# so it cannot create roles or ACLs — this file is the privileged half.
set -euo pipefail
U="lab-agent@pve"

# Custom role: guest lifecycle within the pool. Deliberately excludes
# VM.Migrate, VM.Backup, VM.Replicate, and all Sys.*/Datastore.Allocate/Permissions.*.
pveum role add TrafficLabAgent --privs "VM.Allocate,VM.Audit,VM.Clone,VM.Config.CDROM,VM.Config.CPU,VM.Config.Cloudinit,VM.Config.Disk,VM.Config.HWType,VM.Config.Memory,VM.Config.Network,VM.Config.Options,VM.Console,VM.PowerMgmt,VM.Snapshot,VM.Snapshot.Rollback,VM.GuestAgent.Audit,VM.GuestAgent.FileRead,VM.GuestAgent.FileWrite,VM.GuestAgent.Unrestricted,Pool.Audit"

# Guests: everything in (and created into) the pool
pveum acl modify /pool/traffic-lab --users "$U" --roles TrafficLabAgent

# Storage: allocate disks / use templates
for s in data-vms local-lvm local; do
  pveum acl modify "/storage/$s" --users "$U" --roles PVEDatastoreUser
done

# Networks: only the lab vnet and the isolated OVS bridge
pveum acl modify /sdn/zones/labzone/labvnet       --users "$U" --roles PVESDNUser
pveum acl modify /sdn/zones/localnetwork/vmbrlab  --users "$U" --roles PVESDNUser

# API token (privsep 0 = token inherits exactly the user's scoped rights).
# The secret is printed ONCE — paste it straight into lab-agent, not into chat.
pveum user token add "$U" mcp --privsep 0 --comment "proxmox-mcp on lab-agent (VM 103)"

echo "--- verify: should list ONLY traffic-lab, storage, and SDN paths"
pveum user permissions "$U"
