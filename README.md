# Azure-Global-VNet-Peering (Bicep)

A standalone Azure infrastructure portfolio project. It deploys two regional virtual networks, explicit subnet-level NSG rules, one zonal Ubuntu VM in each region, and global VNet peering so the VMs can communicate over their private IP addresses.

## Architecture

~~~mermaid
flowchart LR
    Admin[Administrator]
    BastionPIP[Azure Bastion Basic<br/>West region public endpoint]
    subgraph West["West US 2 — Zone 1"]
      BastionSubnet[AzureBastionSubnet<br/>10.10.2.0/26]
      WestVNet["VNet West 10.10.0.0/16<br/>workload 10.10.1.0/24"]
      WestNSG[West workload NSG]
      WestVM[vm-west<br/>10.10.1.x]
      WestVNet --- BastionSubnet
      WestVNet --- WestVM
      WestNSG --- WestVM
      BastionPIP --> BastionSubnet
    end
    subgraph East["East US 2 — Zone 1"]
      EastVNet["VNet East 10.20.0.0/16<br/>workload 10.20.1.0/24"]
      EastNSG[East workload NSG]
      EastVM[vm-east<br/>10.20.1.x]
      EastVNet --- EastVM
      EastNSG --- EastVM
    end
    Admin --> BastionPIP
    BastionSubnet -->|SSH via private IP| WestVM
    BastionSubnet -->|SSH across peering| EastVM
    WestVNet <-->|Global VNet peering| EastVNet
    WestVM <-->|ICMP using private DNS| EastVM
    DNS[Private DNS zone lab.internal]
    DNS --- WestVNet
    DNS --- EastVNet
~~~

One Bastion in West provides browser-based SSH to both VNets over private IPs. Basic Bastion supports connecting to VMs in peered VNets. The private DNS zone is linked to both VNets, so each VM can resolve the other by name.

## Files

- **infra/main.bicep** — root deployment; creates two regional modules, both peerings, one Bastion host, and private DNS records and links.
- **infra/modules/region.bicep** — reusable VNet, subnet, NSG, NIC, and zonal Ubuntu VM.
- **docs/architecture.mmd** — standalone architecture diagram source.
- **parameters/dev.bicepparam.example** — safe starter parameters. Copy it to **dev.bicepparam** and replace the sample SSH public key.
- **scripts/validate.ps1** — compile templates and example parameters, then lint both templates.
- **scripts/test-connectivity.ps1** — run DNS resolution and ping checks in both directions with Azure VM Run Command.
- **scripts/deploy.ps1** — runs validation and what-if by default; actual deployment requires **-Apply**.
- **.github/workflows/validate-bicep.yml** — compile and lint on pushes and pull requests.

## Network and security rules

The workload subnet NSGs use these custom rules:

| Priority | Direction | Rule | Allowed traffic |
|---:|---|---|---|
| 110 | Inbound | Allow-ICMP-From-Peer-VNet | ICMP from the other VNet range |
| 120 | Inbound | Allow-SSH-From-Bastion-Subnet | TCP 22 from the Bastion subnet only |
| 4096 | Inbound | Deny-Other-Inbound | Deny other inbound traffic |
| 100 | Outbound | Allow-Peer-VNet-Outbound | All protocols to the other VNet range |
| 110 | Outbound | Allow-DNS-Outbound | UDP 53 to Azure platform DNS |
| 120 | Outbound | Allow-HTTP-Outbound | TCP 80 to Internet service tag |
| 130 | Outbound | Allow-HTTPS-Outbound | TCP 443 to Internet service tag |

Azure's default outbound rules still apply to outbound traffic not matched by these custom rules. The VMs have private IPs only. SSH administration goes through Bastion; the Bastion public endpoint is not an SSH endpoint on either VM.

## Prerequisites and cost

- Azure CLI and an Azure subscription with permissions to deploy virtual networks, peering, Bastion, VMs, DNS resources, and resource-group deployments.
- A VM size quota and availability in both selected zones. **Standard_B2s** is the default; check both regions before deployment.
- An SSH key pair. Only the public key goes in the local parameter file.
- Azure Bastion Basic is a billable service while deployed. The two VMs, managed OS disks, Bastion public IP, and inter-region peering data transfer can also incur charges. Review current rates in the and delete the resource group after the lab.

Default regions are **West US 2** and **East US 2**, zone 1. Change them in your local parameter file if needed.

## Prepare your local parameters

From PowerShell in **D:\Azure Project**:

~~~powershell
Copy-Item .\parameters\dev.bicepparam.example .\parameters\dev.bicepparam
ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\azure-vnet-lab"
(Get-Content "$env:USERPROFILE\.ssh\azure-vnet-lab.pub" -Raw).Trim()
~~~

Paste the public key output into **adminSshPublicKey** in **parameters/dev.bicepparam**. Never copy the private key into this project. The local parameter file is ignored by Git.

## Compile, lint, and preview

Run local compilation and lint:

~~~powershell
.\scripts\validate.ps1
~~~

Sign in and create a resource group:

~~~powershell
az login
az account show
az group create --name rg-global-vnet-lab --location eastus2
~~~

Preview. This does not create the VMs or networking resources:

~~~powershell
.\scripts\deploy.ps1 -ResourceGroupName rg-global-vnet-lab
~~~

Review the what-if output, then add **-Apply** to deploy:

~~~powershell
.\scripts\deploy.ps1 -ResourceGroupName rg-global-vnet-lab -Apply
~~~

## Connect to the VMs

In the Azure portal, open **bas-west-lab** and choose **Connect > Bastion**. Connect with SSH using the VM name or private IP, username **azureuser**, and the private key file on your computer. The West Bastion can reach both VMs across peering. Azure Bastion Basic supports peered-VNet connections, and the target VM does not need a public IP.

## Run automated connectivity checks

After deployment succeeds:

~~~powershell
.\scripts\test-connectivity.ps1 -ResourceGroupName rg-global-vnet-lab
~~~

The script reads the VM IDs and DNS names from the deployment outputs, then runs both tests from each VM:

1. Resolve the opposite VM's private DNS name.
2. Ping that name over the peered private network.

Successful output should show the private address returned by DNS and four ping replies in both directions.

For deeper troubleshooting, use Network Watcher's IP flow verify and Connection Troubleshoot to distinguish DNS, routing, NSG, and VM-level issues.
