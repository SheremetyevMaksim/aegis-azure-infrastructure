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
    $line = "$(Get-Date -Format o) [$Level] $Message"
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
    $patterns = @($knownDemoPassword,'-----BEGIN (RSA|OPENSSH|EC|PRIVATE) KEY-----','AKIA[0-9A-Z]{16}','ghp_[A-Za-z0-9]{20,}')
    $files = Get-ChildItem $RepoRoot -Recurse -File -Force | Where-Object { $_.FullName -notmatch '\\.git\\|\\.terraform\\|\\.aegis\\|\\.packer.d\\' }
    foreach ($pattern in $patterns) {
        if (Select-String -Path $files.FullName -Pattern $pattern -Quiet -ErrorAction SilentlyContinue) { throw "Обнаружен известный plaintext credential pattern: $pattern" }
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

function Write-Checkpoint([string]$Stage) { Set-Content -LiteralPath (Join-Path $CheckpointRoot "$Stage.ok") -Value (Get-Date -Format o) }
function Has-Checkpoint([string]$Stage) { return (Test-Path (Join-Path $CheckpointRoot "$Stage.ok")) }

function Invoke-Az([string[]]$CmdArgs, [switch]$Optional) {
    Invoke-Local 'az' $CmdArgs -Optional:$Optional | Out-Null
}

function Invoke-Stage([string]$Stage, [scriptblock]$Body) {
    if ($Resume -and (Has-Checkpoint $Stage)) { Write-Log "Resume: пропуск $Stage"; return }
    Write-Log "Stage $Stage started"
    & $Body
    Write-Checkpoint $Stage
    Write-Log "Stage $Stage completed"
}

function Bootstrap-Backend {
    $backend = Join-Path $RepoRoot 'terraform/backend.hcl'
    if (-not (Test-Path $backend)) { throw 'Backend bootstrap остановлен: terraform/backend.hcl отсутствует.' }
    $cfg = Get-Content $backend | Where-Object { $_ -match '^\s*([^#][\w_]+)\s*=\s*"?([^"#]+)' }
    $values = @{}
    foreach ($line in $cfg) { $m=[regex]::Match($line,'^\s*([\w_]+)\s*=\s*"?([^"#]+)'); if($m.Success){$values[$m.Groups[1].Value]=$m.Groups[2].Value.Trim()} }
    foreach($key in 'resource_group_name','storage_account_name','container_name'){ if(-not $values[$key]){throw "Backend field $key is missing."} }
    Invoke-Az @('group','create','--name',$values.resource_group_name,'--location','australiaeast','--output','none')
    Invoke-Az @('storage','account','create','--name',$values.storage_account_name,'--resource-group',$values.resource_group_name,'--location','australiaeast','--sku','Standard_LRS','--kind','StorageV2','--https-only','true','--min-tls-version','TLS1_2','--allow-blob-public-access','false','--allow-shared-key-access','false','--output','none')
    $accountId = ((az storage account show --name $values.storage_account_name --resource-group $values.resource_group_name --query id -o tsv) -join '').Trim()
    if(-not $accountId){throw 'Backend storage account не найден после bootstrap.'}
    $principal = ((az ad signed-in-user show --query id -o tsv) -join '').Trim()
    if(-not $principal){throw 'Не найден текущий Entra principal.'}
    Invoke-Az @('role','assignment','create','--assignee-object-id',$principal,'--assignee-principal-type','User','--role','Storage Blob Data Contributor','--scope',$accountId,'--output','none') -Optional
    for($i=1;$i -le 5;$i++){ $ok=az storage container create --name $values.container_name --account-name $values.storage_account_name --auth-mode login --public-access off --output none 2>$null; if($LASTEXITCODE -eq 0){break}; Start-Sleep -Seconds ([math]::Min(30,5*$i)); if($i -eq 5){throw 'RBAC propagation timeout for backend container.'} }
}

function Bootstrap-Gallery {
    $rg='aegis-v4-az-r1'; $gallery='aegis_gallery'; $image='aegis-ubuntu-base'
    Invoke-Az @('group','create','--name',$rg,'--location','australiaeast','--output','none')
    Invoke-Az @('sig','create','--resource-group',$rg,'--gallery-name',$gallery,'--output','none') -Optional
    Invoke-Az @('sig','image-definition','create','--resource-group',$rg,'--gallery-name',$gallery,'--gallery-image-definition',$image,'--publisher','Aegis','--offer','aegis-ubuntu','--sku','22_04-lts-gen2','--os-type','Linux','--os-state','Generalized','--hyper-v-generation','V2','--output','none') -Optional
}

function Invoke-Plan {
    if ($PlanOnly -or $WhatIfPreference) { Write-Log 'WHATIF: terraform plan не выполняется; cloud mutation отсутствует.'; return }
    if (-not (Test-Path (Join-Path $RepoRoot 'terraform/terraform.tfvars'))) { throw 'Plan остановлен: terraform/terraform.tfvars отсутствует.' }
    if (-not (Test-Path (Join-Path $RepoRoot 'terraform/backend.hcl'))) { throw 'Plan остановлен: terraform/backend.hcl отсутствует.' }
    Invoke-Local 'terraform' @('-chdir=terraform','plan','-out=.aegis.tfplan')
}

function Invoke-Deploy {
    if ($PlanOnly -or $WhatIfPreference) { if(-not $ConfirmDeployment){throw 'Deploy WhatIf требует -ConfirmDeployment.'}; Write-Log 'WHATIF stages: Backend, Image, Terraform, Ansible, Application, Verify'; return }
    if (-not $ConfirmDeployment -or -not (Confirm-Exact 'DEPLOY AEGIS')) { throw 'Deploy требует -ConfirmDeployment и точную строку DEPLOY AEGIS.' }
    Test-Preflight
    Invoke-Stage 'Backend' { Bootstrap-Backend }
    Invoke-Stage 'Image' {
        Bootstrap-Gallery
        Invoke-Local 'packer' @('init','packer/ubuntu-base.pkr.hcl')
        $exists = ((az sig image-version list --resource-group aegis-v4-az-r1 --gallery-name aegis_gallery --gallery-image-definition aegis-ubuntu-base --query '[].name' -o tsv 2>$null) -join '').Trim()
        if(-not $exists){ Invoke-Local 'packer' @('build','packer/ubuntu-base.pkr.hcl') } else { Write-Log 'Existing gallery image version detected; Packer build skipped.' }
    }
    Invoke-Stage 'Terraform' {
        Invoke-Local 'terraform' @('-chdir=terraform','init','-reconfigure','-backend-config=backend.hcl')
        Invoke-Local 'terraform' @('-chdir=terraform','plan','-out=.aegis.tfplan')
        Invoke-Local 'terraform' @('-chdir=terraform','apply','.aegis.tfplan')
    }
    Invoke-Stage 'Ansible' {
        $windowsPath=$RepoRoot -replace '\\','/'; $wslRoot=((wsl.exe wslpath -a $windowsPath)-join '').Trim()
        Invoke-Local 'wsl.exe' @('-e','bash','-lc',"cd '$wslRoot/ansible' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-galaxy collection install -r requirements.yml")
        Invoke-Local 'wsl.exe' @('-e','bash','-lc',"cd '$wslRoot' && ANSIBLE_CONFIG='$wslRoot/ansible/ansible.cfg' ansible-playbook -i ansible/inventory/hosts.ini ansible/site.yml")
    }
    Invoke-Stage 'Application' { Write-Log 'Application stage delegated to Ansible role 08.' }
    Invoke-Stage 'Verify' { Write-Log 'Verify stage is read-only.'; Write-Log 'Generated inventory and SSH configuration are expected from Terraform.' }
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
        'Verify' { Write-Log 'Verify: только read-only проверки; runtime target не подключается на Stage 2.' }
        'Status' { Get-ChildItem $CheckpointRoot -Filter '*.ok' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name | ForEach-Object { Write-Log $_ } }
        'Destroy' { Invoke-Destroy }
    }
    @{ action=$Action; result='success'; timestamp=(Get-Date -Format o) } | ConvertTo-Json | Set-Content (Join-Path $SummaryRoot "$RunStamp.json")
} catch {
    Write-Log $_.Exception.Message 'ERROR'
    @{ action=$Action; result='failed'; timestamp=(Get-Date -Format o) } | ConvertTo-Json | Set-Content (Join-Path $SummaryRoot "$RunStamp.json")
    exit 1
}
