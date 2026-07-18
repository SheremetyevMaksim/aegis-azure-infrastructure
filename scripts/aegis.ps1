[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Preflight','Plan','Deploy','Verify','Status','Destroy')]
    [string]$Action = 'Preflight',
    [switch]$PlanOnly,
    [switch]$Resume,
    [switch]$ConfirmDeployment,
    [switch]$ConfirmDestroy
)

$ErrorActionPreference = 'Stop'
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$StateRoot = Join-Path $RepoRoot '.aegis'
$LogRoot = Join-Path $StateRoot 'logs'
$CheckpointRoot = Join-Path $StateRoot 'checkpoints'
$SummaryRoot = Join-Path $StateRoot 'summary'
foreach ($dir in @($LogRoot, $CheckpointRoot, $SummaryRoot)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
$RunStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$LogPath = Join-Path $LogRoot "$RunStamp-$Action.log"

function Write-Log([string]$Message, [string]$Level = 'INFO') {
    $safeMessage = $Message `
        -replace '(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', '<redacted-guid>' `
        -replace '\b(?:\d{1,3}\.){3}\d{1,3}\b', '<redacted-ip>' `
        -replace '[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', '<redacted-email>' `
        -replace 'ssh-(rsa|ed25519)\s+\S+(\s+\S+)?', '<redacted-public-key>'
    $line = "$(Get-Date -Format o) [$Level] $safeMessage"
    $line | Tee-Object -FilePath $LogPath -Append
}

function Invoke-Local([string]$File, [string[]]$CmdArgs, [switch]$Optional) {
    Write-Log ("RUN {0} {1}" -f $File, ($CmdArgs -join ' '))
    & $File @CmdArgs 2>&1 | ForEach-Object { Write-Log ([string]$_) }
    if ($LASTEXITCODE -ne 0 -and -not $Optional) { throw "$File завершился с кодом $LASTEXITCODE" }
    return $LASTEXITCODE
}

function Require-Command([string]$Name, [switch]$Optional) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        if ($Optional) { Write-Log "$Name отсутствует (optional)" 'WARNING'; return $false }
        throw "Не найден обязательный инструмент: $Name"
    }
    return $true
}

function Assert-NoPlaintextCredentials {
    $knownDemoPassword = 'aegis_' + 'dev_only'
    $rules = @(
        @{ Name = 'known-demo-password'; Pattern = $knownDemoPassword }
        @{ Name = 'private-key'; Pattern = '-----BEGIN (RSA|OPENSSH|EC|PRIVATE) KEY-----' }
        @{ Name = 'aws-access-key'; Pattern = 'AKIA[0-9A-Z]{16}' }
        @{ Name = 'github-token'; Pattern = 'ghp_[A-Za-z0-9]{20,}' }
    )
    $files = Get-ChildItem $RepoRoot -Recurse -File -Force | Where-Object { $_.FullName -notmatch '\\.git\\|\\.terraform\\|\\.aegis\\|\\.packer.d\\' }
    foreach ($rule in $rules) {
        $paths = @(Select-String -Path $files.FullName -Pattern $rule.Pattern -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Path -Unique)
        if ($paths.Count -gt 0) { throw "Credential scan rule $($rule.Name) matched $($paths.Count) tracked/worktree file(s); values suppressed." }
    }
}

function Test-Preflight {
    $branch = (& git -C $RepoRoot branch --show-current).Trim()
    if ($branch -ne 'prep/deployment-readiness') { throw "Ожидалась ветка prep/deployment-readiness" }
    $dirty = ((& git -C $RepoRoot status --porcelain) -join '').Trim()
    if ($dirty) { throw 'Рабочее дерево содержит изменения; preflight остановлен.' }
    foreach ($tool in @('az','terraform','packer','wsl')) { Require-Command $tool | Out-Null }
    Require-Command 'docker' -Optional | Out-Null
    $login = & az account show --query '{state:state,isDefault:isDefault}' -o json 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Azure CLI не авторизован (read-only account show не прошёл).' }
    foreach ($path in @('terraform/terraform.tfvars','terraform/backend.hcl','terraform/.generated/ssh_config')) {
        if (-not (Test-Path (Join-Path $RepoRoot $path))) { Write-Log "Отсутствует локальная конфигурация: $path" 'WARNING' }
    }
    if (-not (Test-Path (Join-Path $RepoRoot 'terraform/terraform.tfvars'))) { Write-Log 'terraform.tfvars отсутствует; cloud actions будут заблокированы.' 'WARNING' }
    else { Assert-AzureContextMatchesTerraform }
    $ssh = Join-Path $HOME '.ssh/id_rsa.pub'
    if (-not (Test-Path $ssh)) { $ssh = Join-Path $HOME '.ssh/id_ed25519.pub' }
    if (-not (Test-Path $ssh)) { Write-Log 'SSH public key не найден.' 'WARNING' }
    foreach ($envName in @('ARM_SUBSCRIPTION_ID','ARM_TENANT_ID')) { if (-not [Environment]::GetEnvironmentVariable($envName)) { Write-Log "$envName не задан (не выводится)." 'WARNING' } }
    Invoke-Local 'terraform' @('-chdir=terraform','fmt','-check','-recursive')
    if (Test-Path (Join-Path $RepoRoot 'terraform/.terraform')) { Invoke-Local 'terraform' @('-chdir=terraform','validate') -Optional | Out-Null } else { Write-Log 'Terraform validate пропущен: providers не инициализированы.' 'WARNING' }
    Invoke-Local 'packer' @('validate','packer/ubuntu-base.pkr.hcl') -Optional | Out-Null
    $windowsPath = $RepoRoot -replace '\\','/'
    $wslRoot = ((& wsl.exe wslpath -a $windowsPath) -join '').Trim()
    if (-not $wslRoot) { throw 'wslpath не смог преобразовать путь репозитория.' }
    Invoke-Local 'wsl.exe' @('-e','bash','-lc',"cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-inventory -i inventory/hosts.ini --graph")
    Invoke-Local 'wsl.exe' @('-e','bash','-lc',"cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-playbook -i inventory/hosts.ini site.yml --syntax-check")
    Assert-NoPlaintextCredentials
    Write-Log 'Preflight завершён.'
}

function Confirm-Exact([string]$Text) {
    return ((Read-Host "Введите $Text для подтверждения") -ceq $Text)
}

function Get-DeploymentFingerprint {
    # Hash the effective repository content rather than only HEAD so a
    # checkpoint created immediately before a local commit remains valid after
    # that commit, while any tracked or untracked source change invalidates it.
    $material = @()
    $relativePaths = @(& git -C $RepoRoot ls-files --cached --others --exclude-standard 2>$null | Sort-Object)
    foreach ($relativePath in $relativePaths) {
        $path = Join-Path $RepoRoot $relativePath
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $material += "$relativePath`:$((Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash)"
        }
    }
    foreach ($relativePath in @('terraform/backend.hcl','terraform/terraform.tfvars')) {
        $path = Join-Path $RepoRoot $relativePath
        $material += "$relativePath`:$(if (Test-Path $path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash } else { '<missing>' })"
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes(($material -join '|'))
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Write-Checkpoint([string]$Stage) {
    @((Get-Date -Format o),(Get-DeploymentFingerprint)) |
        Set-Content -LiteralPath (Join-Path $CheckpointRoot "$Stage.ok")
}

function Has-Checkpoint([string]$Stage) {
    $path = Join-Path $CheckpointRoot "$Stage.ok"
    if (-not (Test-Path $path)) { return $false }
    $content = @(Get-Content -LiteralPath $path)
    return $content.Count -ge 2 -and $content[1] -eq (Get-DeploymentFingerprint)
}

function Assert-AzureContextMatchesTerraform {
    $tfvarsPath = Join-Path $RepoRoot 'terraform/terraform.tfvars'
    if (-not (Test-Path $tfvarsPath)) { throw 'terraform.tfvars отсутствует; subscription context проверить невозможно.' }
    $tfvars = Get-Content -Raw -LiteralPath $tfvarsPath
    $match = [regex]::Match($tfvars, '(?m)^\s*azure_subscription_id\s*=\s*"([^"]+)"')
    if (-not $match.Success) { throw 'azure_subscription_id отсутствует в terraform.tfvars.' }
    $terraformSubscription = $match.Groups[1].Value.Trim()
    $azureSubscription = ((& az account show --query id -o tsv 2>$null) -join '').Trim()
    if (-not $azureSubscription) { throw 'Не удалось прочитать активную Azure CLI subscription.' }
    if ($azureSubscription -ne $terraformSubscription) {
        throw 'Azure CLI subscription не совпадает с Terraform configuration; cloud operations заблокированы.'
    }
    Write-Log 'Azure CLI subscription matches Terraform configuration: true.'
}

function Test-ProtectedCloudVmExists {
    $protectedVms = @(
        @{ ResourceGroup = 'aegis-v4-az-r1'; Name = 'aegis-demo-r1-app-vm' }
        @{ ResourceGroup = 'aegis-v4-az-r1'; Name = 'aegis-demo-r1-db-vm' }
        @{ ResourceGroup = 'aegis-v4-az-r2'; Name = 'aegis-demo-r2-kafka-vm' }
        @{ ResourceGroup = 'aegis-v4-az-r2'; Name = 'aegis-demo-r2-etcd-vm' }
    )
    foreach ($vm in $protectedVms) {
        $name = ((& az vm show --resource-group $vm.ResourceGroup --name $vm.Name --query name -o tsv 2>$null) -join '').Trim()
        if ($LASTEXITCODE -eq 0 -and $name) { return $true }
    }
    return $false
}

function Assert-TerraformResourceGroupsTracked {
    $addresses = @{
        'azurerm_resource_group.r1' = 'aegis-v4-az-r1'
        'azurerm_resource_group.r2' = 'aegis-v4-az-r2'
        'azurerm_resource_group.r3' = 'aegis-demo-r3-storage-rg'
    }
    $stateAddresses = @(& terraform -chdir=terraform state list 2>$null)
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось прочитать Terraform state перед reconciliation.' }
    $protectedVmAddresses = @(
        'azurerm_linux_virtual_machine.vms["app"]'
        'azurerm_linux_virtual_machine.vms["db"]'
        'azurerm_linux_virtual_machine.vms["kafka"]'
        'azurerm_linux_virtual_machine.vms["etcd"]'
    )
    $protectedInState = @($protectedVmAddresses | Where-Object { $stateAddresses -contains $_ })
    if ($protectedInState.Count -lt $protectedVmAddresses.Count -and (Test-ProtectedCloudVmExists)) {
        throw 'Защищённые VM существуют в Azure, но отсутствуют в текущем state; import и apply заблокированы.'
    }
    foreach ($entry in $addresses.GetEnumerator()) {
        if ($stateAddresses -contains $entry.Key) { continue }
        $exists = ((& az group show --name $entry.Value --query name -o tsv 2>$null) -join '').Trim()
        if (-not $exists) { continue }
        throw "Resource group $($entry.Value) существует, но не отслеживается текущим state; автоматический import запрещён."
    }
}

function Assert-SafeTerraformPlan([string]$PlanPath) {
    $json = & terraform -chdir=terraform show -json $PlanPath
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось прочитать сохранённый Terraform plan.' }
    $plan = $json | ConvertFrom-Json -Depth 100
    $stateAddresses = @(& terraform -chdir=terraform state list 2>$null)
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось прочитать Terraform state для plan safety check.' }
    $protectedVmAddresses = @(
        'azurerm_linux_virtual_machine.vms["app"]'
        'azurerm_linux_virtual_machine.vms["db"]'
        'azurerm_linux_virtual_machine.vms["kafka"]'
        'azurerm_linux_virtual_machine.vms["etcd"]'
    )
    $protectedInState = @($protectedVmAddresses | Where-Object { $stateAddresses -contains $_ })
    $isFreshDeployment = $protectedInState.Count -eq 0 -and -not (Test-ProtectedCloudVmExists)
    if (-not $isFreshDeployment -and $protectedInState.Count -ne $protectedVmAddresses.Count) {
        throw 'Terraform state не содержит полный набор четырёх защищённых VM; apply заблокирован.'
    }

    $dangerous = @($plan.resource_changes | Where-Object { $_.change.actions -contains 'delete' })
    if ($dangerous.Count -gt 0) {
        $addresses = ($dangerous | Select-Object -ExpandProperty address) -join ', '
        throw "Plan содержит delete/replace и заблокирован: $addresses"
    }

    # Existing cloud resources are immutable in the established deployment.
    # Only generated local_file artifacts may update after a newly-created
    # storage resource changes inventory content. Any other existing-resource
    # update (including the four protected VMs) requires a separately reviewed
    # saved plan and must not flow through the one-click apply.
    $unexpectedUpdates = if ($isFreshDeployment) { @() } else { @($plan.resource_changes | Where-Object {
            $_.change.actions -contains 'update' -and
            $stateAddresses -contains $_.address -and
            $_.address -notlike 'local_file.*'
        }) }
    if ($unexpectedUpdates.Count -gt 0) {
        $addresses = ($unexpectedUpdates | Select-Object -ExpandProperty address) -join ', '
        throw "Plan изменяет существующие ресурсы и заблокирован: $addresses"
    }

    if (-not $isFreshDeployment) {
        $allowedCreatePatterns = @(
            '^local_file\.'
            '^azurerm_resource_group\.r3$'
            '^azurerm_virtual_network\.v3$'
            '^azurerm_subnet\.s3$'
            '^azurerm_virtual_network_peering\.p(13|23|31|32)$'
            '^azurerm_network_security_group\.nsg_internal\["r3"\]$'
            '^azurerm_network_interface\.nics\["storage"\]$'
            '^azurerm_network_interface_security_group_association\.private\["storage"\]$'
            '^azurerm_linux_virtual_machine\.vms\["storage"\]$'
            '^azurerm_managed_disk\.disks\["storage-[^"]+"\]$'
            '^azurerm_virtual_machine_data_disk_attachment\.atts\["storage-[^"]+"\]$'
        )
        $unexpectedCreates = @($plan.resource_changes | Where-Object {
            if ($_.change.actions -notcontains 'create') { return $false }
            $address = $_.address
            foreach ($pattern in $allowedCreatePatterns) {
                if ($address -match $pattern) { return $false }
            }
            return $true
        })
        if ($unexpectedCreates.Count -gt 0) {
            $addresses = ($unexpectedCreates | Select-Object -ExpandProperty address) -join ', '
            throw "Plan создаёт ресурсы вне разрешённого storage/r3 scope и заблокирован: $addresses"
        }
    }

    $creates = @($plan.resource_changes | Where-Object { $_.change.actions -contains 'create' }).Count
    $updates = @($plan.resource_changes | Where-Object { $_.change.actions -contains 'update' }).Count
    Write-Log "Plan safety check passed: create=$creates update=$updates delete=0."
}

function Invoke-Stage([string]$Stage, [scriptblock]$Body) {
    if ($Resume -and (Has-Checkpoint $Stage)) { Write-Log "Resume: пропуск $Stage"; return }
    Write-Log "Stage $Stage started"
    & $Body
    Write-Checkpoint $Stage
    Write-Log "Stage $Stage completed"
}

function Get-WslRepoRoot {
    $windowsPath = $RepoRoot -replace '\\','/'
    $wslRoot = ((& wsl.exe wslpath -a $windowsPath) -join '').Trim()
    if (-not $wslRoot) { throw 'wslpath не смог преобразовать путь репозитория.' }
    return $wslRoot
}

function Get-WslRuntimeSecretsPath {
    $wslUser = ((& wsl.exe -e bash -lc 'id -un') -join '').Trim()
    if (-not $wslUser) { throw 'Не удалось определить WSL user.' }
    $path = "/home/$wslUser/.config/aegis/runtime-secrets.yml"
    & wsl.exe -e bash -lc "test -f '$path' -a `$(stat -c %a '$path') = 600" 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'WSL runtime secrets file отсутствует или имеет небезопасные permissions.' }
    return $path
}

function Invoke-AnsiblePlaybook([string]$Playbook) {
    $wslRoot = Get-WslRepoRoot
    $secretsPath = Get-WslRuntimeSecretsPath
    Invoke-Local 'wsl.exe' @(
        '-e','bash','-lc',
        "cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-playbook -i inventory/hosts.ini '$Playbook' -e '@$secretsPath'"
    ) | Out-Null
}

function Wait-AnsibleReady {
    $wslRoot = Get-WslRepoRoot
    for ($attempt = 1; $attempt -le 6; $attempt++) {
        Write-Log "SSH readiness attempt $attempt/6."
        $code = Invoke-Local 'wsl.exe' @(
            '-e','bash','-lc',
            "cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible all -i inventory/hosts.ini -m ping -o"
        ) -Optional
        if ($code -eq 0) { Write-Log 'SSH readiness passed for all inventory hosts.'; return }
        if ($attempt -lt 6) { Start-Sleep -Seconds ([math]::Min(45, 10 * $attempt)) }
    }
    throw 'SSH readiness failed after bounded retries.'
}

function Invoke-VerifyStage {
    Invoke-AnsiblePlaybook 'verify.yml'
    Write-Log 'Verify completed: mesh, RAID, services, Compose and HTTP probes passed.'
}

function Invoke-VerifyWithCheckpoint {
    # Runtime acceptance must always be fresh. Resume checkpoints may skip
    # idempotent configuration stages, but never the final health proof.
    Write-Log 'Stage Verify started'
    Invoke-VerifyStage
    Write-Checkpoint 'Verify'
    Write-Log 'Stage Verify completed'
}

function Get-BackendConfig {
    $backend = Join-Path $RepoRoot 'terraform/backend.hcl'
    if (-not (Test-Path $backend)) { throw 'terraform/backend.hcl отсутствует.' }
    $cfg = Get-Content $backend | Where-Object { $_ -match '^\s*([^#][\w_]+)\s*=\s*"?([^"#]+)' }
    $values = @{}
    foreach ($line in $cfg) { $m=[regex]::Match($line,'^\s*([\w_]+)\s*=\s*"?([^"#]+)'); if($m.Success){$values[$m.Groups[1].Value]=$m.Groups[2].Value.Trim()} }
    foreach($key in 'resource_group_name','storage_account_name','container_name'){ if(-not $values[$key]){throw "Backend field $key is missing."} }
    return $values
}

function Assert-BackendReady {
    $values = Get-BackendConfig
    $accountJson = ((& az storage account show --name $values.storage_account_name --resource-group $values.resource_group_name --query '{name:name,sharedKey:allowSharedKeyAccess,https:enableHttpsTrafficOnly,tls:minimumTlsVersion,publicBlob:allowBlobPublicAccess}' -o json 2>$null) -join '').Trim()
    if (-not $accountJson) { throw 'Entra-only Terraform backend storage account не найден.' }
    $account = $accountJson | ConvertFrom-Json
    if ($account.sharedKey -ne $false -or $account.https -ne $true -or $account.tls -ne 'TLS1_2' -or $account.publicBlob -ne $false) {
        throw 'Terraform backend security properties не соответствуют Entra-only policy.'
    }
    $container = ((& az storage container show --name $values.container_name --account-name $values.storage_account_name --auth-mode login --query name -o tsv 2>$null) -join '').Trim()
    if (-not $container) { throw 'Terraform backend container недоступен через Entra ID.' }
    Write-Log 'Backend read-only readiness check passed.'
}

function Assert-GalleryReady {
    $pinPath = Join-Path $RepoRoot 'terraform/image.auto.tfvars'
    if (-not (Test-Path $pinPath)) { throw 'Gallery image pin terraform/image.auto.tfvars отсутствует.' }
    $pin = Get-Content -Raw -LiteralPath $pinPath
    $match = [regex]::Match($pin, '(?m)^\s*azure_gallery_image_version\s*=\s*"([^"]+)"')
    if (-not $match.Success -or $match.Groups[1].Value -eq 'latest') { throw 'Gallery image version должна быть закреплена точным значением.' }
    $version = $match.Groups[1].Value
    $state = ((& az sig image-version show --resource-group aegis-v4-az-r1 --gallery-name aegis_gallery --gallery-image-definition aegis-ubuntu-base --gallery-image-version $version --query provisioningState -o tsv 2>$null) -join '').Trim()
    if ($state -ne 'Succeeded') { throw 'Закреплённая Gallery image version отсутствует или не готова.' }
    Write-Log 'Gallery image read-only readiness check passed.'
}

function New-SafeTerraformPlan {
    Invoke-Local 'terraform' @('-chdir=terraform','init','-reconfigure','-backend-config=backend.hcl') | Out-Null
    Assert-TerraformResourceGroupsTracked
    Invoke-Local 'terraform' @('-chdir=terraform','plan','-out=.aegis.tfplan') | Out-Null
    Assert-SafeTerraformPlan '.aegis.tfplan'
}

function Invoke-Plan {
    if (-not (Test-Path (Join-Path $RepoRoot 'terraform/terraform.tfvars'))) { throw 'Plan остановлен: terraform/terraform.tfvars отсутствует.' }
    if (-not (Test-Path (Join-Path $RepoRoot 'terraform/backend.hcl'))) { throw 'Plan остановлен: terraform/backend.hcl отсутствует.' }
    Assert-AzureContextMatchesTerraform
    Assert-BackendReady
    Assert-GalleryReady
    New-SafeTerraformPlan
}

function Invoke-Deploy {
    if ($PlanOnly -or $WhatIfPreference) {
        if(-not $ConfirmDeployment){throw 'Deploy preview требует -ConfirmDeployment.'}
        Test-Preflight
        Invoke-Plan
        Write-Log 'Deployment preview completed: prerequisites read-only, saved Terraform plan validated, apply skipped.'
        return
    }
    if (-not $ConfirmDeployment -or -not (Confirm-Exact 'DEPLOY AEGIS')) { throw 'Deploy требует -ConfirmDeployment и точную строку DEPLOY AEGIS.' }
    Test-Preflight
    Assert-AzureContextMatchesTerraform
    Assert-BackendReady
    Assert-GalleryReady
    Invoke-Stage 'Backend' { Write-Log 'Backend prerequisite already exists and passed read-only validation.' }
    Invoke-Stage 'Image' {
        Invoke-Local 'packer' @('validate','packer/ubuntu-base.pkr.hcl')
        Write-Log 'Pinned Gallery image prerequisite validated; Packer build skipped by policy.'
    }
    # Terraform is never skipped on Resume: every run refreshes and validates a
    # saved plan before applying it. A stale checkpoint therefore cannot bypass
    # drift/replacement protection.
    Write-Log 'Stage Terraform started'
    New-SafeTerraformPlan
    Invoke-Local 'terraform' @('-chdir=terraform','apply','.aegis.tfplan') | Out-Null
    Write-Checkpoint 'Terraform'
    Write-Log 'Stage Terraform completed'
    Invoke-Stage 'Ansible' {
        $wslRoot = Get-WslRepoRoot
        Invoke-Local 'wsl.exe' @('-e','bash','-lc',"cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-galaxy collection install -r requirements.yml")
        Wait-AnsibleReady
        Invoke-AnsiblePlaybook 'site.yml'
    }
    Invoke-Stage 'Application' { Invoke-AnsiblePlaybook 'deploy.yml' }
    Invoke-VerifyWithCheckpoint
}

function Invoke-Destroy {
    if (-not $ConfirmDestroy -or -not (Confirm-Exact 'DESTROY AEGIS')) { throw 'Destroy требует -ConfirmDestroy и точную строку DESTROY AEGIS.' }
    if ($PlanOnly -or $WhatIfPreference) { Write-Log 'WHATIF: Destroy preview; удаление не выполняется.'; return }
    throw 'Destroy намеренно не реализует удаление без отдельного deployment gate.'
}

try {
    switch ($Action) {
        'Preflight' { Test-Preflight }
        'Plan' { Invoke-Plan }
        'Deploy' { Invoke-Deploy }
        'Verify' { Invoke-VerifyWithCheckpoint }
        'Status' { Get-ChildItem $CheckpointRoot -Filter '*.ok' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | ForEach-Object { Write-Log $_ } }
        'Destroy' { Invoke-Destroy }
    }
    @{ action=$Action; result='success'; timestamp=(Get-Date -Format o) } | ConvertTo-Json | Set-Content (Join-Path $SummaryRoot "$RunStamp.json")
} catch {
    Write-Log $_.Exception.Message 'ERROR'
    @{ action=$Action; result='failed'; timestamp=(Get-Date -Format o) } | ConvertTo-Json | Set-Content (Join-Path $SummaryRoot "$RunStamp.json")
    exit 1
}
