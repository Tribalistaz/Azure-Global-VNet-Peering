# Azure-Global-VNet-Peering (Bicep)

A standalone Azure infrastructure portfolio project. It deploys two regional virtual networks, explicit subnet-level NSG rules, one zonal Ubuntu VM in each region, and global VNet peering so the VMs can communicate over their private IP addresses.

## Architecture

~~~mermaid
flowchart LR
    Admin[Administrator public IP<br/>SSH only]
    subgraph West["West US 2 — Availability Zone 1"]
      WestPIP[Standard Public IP]
      WestNSG[NSG West<br/>SSH from admin CIDR<br/>ICMP and SSH from East<br/>Explicit deny other inbound]
      WestVM[Ubuntu VM West<br/>10.10.1.x]
      WestPIP --> WestVM
      WestNSG --- WestVM
      WestVNet["VNet West 10.10.0.0/16<br/>Subnet workload 10.10.1.0/24"]
      WestVNet --- WestVM
    end
    subgraph East["East US 2 — Availability Zone 1"]
      EastPIP[Standard Public IP]
      EastNSG[NSG East<br/>SSH from admin CIDR<br/>ICMP and SSH from West<br/>Explicit deny other inbound]
      EastVM[Ubuntu VM East<br/>10.20.1.x]
      EastPIP --> EastVM
      EastNSG --- EastVM
      EastVNet["VNet East 10.20.0.0/16<br/>Subnet workload 10.20.1.0/24"]
      EastVNet --- EastVM
    end
    Admin -. SSH .-> WestPIP
    Admin -. SSH .-> EastPIP
    WestVNet <-->|Global VNet peering<br/>private IP routes| EastVNet
    WestVM <-->|ICMP / SSH over private IPs| EastVM
~~~

The two peering objects are created in opposite directions. Peering is not transitive and does not provide gateway transit in this lab. The VNets use non-overlapping address spaces.

## Files

- **infra/main.bicep** — root deployment; calls the regional module twice and creates both peering links.
- **infra/modules/region.bicep** — reusable VNet, workload subnet, NSG, public IP, NIC, and zonal Ubuntu VM.
- **docs/architecture.mmd** — standalone Mermaid source for the network architecture diagram.
- **parameters/dev.bicepparam.example** — safe starter parameter file. Copy it to **dev.bicepparam** and fill in your own SSH public key and public IP CIDR.
- **scripts/validate.ps1** — compile and lint the root and module templates.
- **scripts/deploy.ps1** — deployment preview by default; actual deployment requires the **-Apply** switch.
- **.github/workflows/validate-bicep.yml** — compile and lint on pushes and pull requests.

## Security rules

Each regional NSG is associated with the workload subnet and has these custom rules:

| Priority | Direction | Rule | Allowed traffic |
|---:|---|---|---|
| 100 | Inbound | Allow-SSH-From-Admin | TCP 22 from your configured admin CIDR |
| 110 | Inbound | Allow-ICMP-From-Peer-VNet | ICMP from the other VNet address range |
| 120 | Inbound | Allow-SSH-From-Peer-VNet | TCP 22 from the other VNet address range |
| 4096 | Inbound | Deny-Other-Inbound | Deny other inbound traffic |
| 100 | Outbound | Allow-Peer-VNet-Outbound | All protocols to the other VNet address range |
| 110 | Outbound | Allow-DNS-Outbound | UDP 53 to Azure platform DNS |
| 120 | Outbound | Allow-HTTP-Outbound | TCP 80 to Internet service tag |
| 130 | Outbound | Allow-HTTPS-Outbound | TCP 443 to Internet service tag |

Azure's built-in outbound rules still apply to traffic that does not match these custom outbound rules. The inbound SSH rule only protects the VM if you replace the example CIDR with your current public IP in CIDR notation, usually a /32.


To be continued.
