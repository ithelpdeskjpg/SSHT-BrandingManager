[CmdletBinding()]
param(
    [ValidateSet('Apply','Remove')][string]$Action = 'Apply',
    [string]$RepositoryOwner = 'ithelpdeskjpg',
    [string]$RepositoryName = 'SouthSeas-Wallpaper',
    [string]$Branch = 'main',
    [string]$CacheDirectory = "$env:ProgramData\SouthSeas\Branding",
    [bool]$LockPersonalisation = $true,
    [switch]$ForceDownload
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$StateKey = 'HKLM:\SOFTWARE\SouthSeas\Branding'
$PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
$LogPath = Join-Path $CacheDirectory 'Branding.log'
$BackupPath = Join-Path $CacheDirectory 'PolicyBackup.json'
$Version = '0.1.0'

function Write-Log {
    param([string]$Message,[ValidateSet('INFO','WARN','ERROR')][string]$Level='INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message
    Write-Output $line
    try {
        if (-not (Test-Path -LiteralPath $CacheDirectory)) { New-Item -Path $CacheDirectory -ItemType Directory -Force | Out-Null }
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    } catch { Write-Output "WARN: Log write failed: $($_.Exception.Message)" }
}

function Get-SelectedImage {
    $uri = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/contents?ref=$Branch"
    $items = Invoke-RestMethod -Uri $uri -Headers @{ 'User-Agent'='SSHT-BrandingManager'; 'Accept'='application/vnd.github+json' } -Method Get
    $images = @($items | Where-Object { $_.type -eq 'file' -and $_.name -match '\.(png|jpe?g|bmp)$' -and $_.download_url })
    $priority = @()
    foreach ($item in $images) {
        if ($item.name -match '^(\d+)-.+\.(png|jpe?g|bmp)$') {
            $priority += [pscustomobject]@{ Name=$item.name; Number=[long]$Matches[1]; Url=$item.download_url; BlobSha=$item.sha }
        }
    }
    if ($priority.Count -gt 0) { return ($priority | Sort-Object Number,Name | Select-Object -First 1) }
    $fallback = $images | Where-Object { $_.name -ieq 'lockscreen.png' } | Select-Object -First 1
    if ($fallback) { return [pscustomobject]@{ Name=$fallback.name; Number=$null; Url=$fallback.download_url; BlobSha=$fallback.sha } }
    throw "No numbered priority image or lockscreen.png found in $RepositoryOwner/$RepositoryName."
}

function Save-PolicyBackup {
    if (Test-Path -LiteralPath $BackupPath) { return }
    $backup = [ordered]@{}
    foreach ($name in @('LockScreenImage','NoChangingLockScreen')) {
        $exists=$false; $value=$null; $kind=$null
        if (Test-Path -LiteralPath $PolicyKey) {
            $key=Get-Item -LiteralPath $PolicyKey
            if ($key.GetValueNames() -contains $name) {
                $exists=$true
                $value=$key.GetValue($name,$null,'DoNotExpandEnvironmentNames')
                $kind=$key.GetValueKind($name).ToString()
            }
        }
        $backup[$name]=[pscustomobject]@{ Exists=$exists; Value=$value; Kind=$kind }
    }
    $backup | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $BackupPath -Encoding UTF8
}

function Restore-Policy {
    if (-not (Test-Path -LiteralPath $BackupPath)) { Write-Log 'No saved policy backup found; no policy values changed.' 'WARN'; return }
    $backup=Get-Content -LiteralPath $BackupPath -Raw | ConvertFrom-Json
    foreach ($name in @('LockScreenImage','NoChangingLockScreen')) {
        $entry=$backup.$name
        if ($entry.Exists) {
            if (-not (Test-Path -LiteralPath $PolicyKey)) { New-Item -Path $PolicyKey -Force | Out-Null }
            $kind=[Microsoft.Win32.RegistryValueKind]::$($entry.Kind)
            New-ItemProperty -LiteralPath $PolicyKey -Name $name -Value $entry.Value -PropertyType $kind -Force | Out-Null
        } else { Remove-ItemProperty -LiteralPath $PolicyKey -Name $name -ErrorAction SilentlyContinue }
    }
    Remove-Item -LiteralPath $BackupPath -Force
}

try {
    Write-Log "South Seas Branding Manager v$Version starting. Action=$Action"
    if ($env:OS -ne 'Windows_NT') { throw 'This script must run on Windows.' }
    if (-not (Test-Path -LiteralPath $CacheDirectory)) { New-Item -Path $CacheDirectory -ItemType Directory -Force | Out-Null }

    if ($Action -eq 'Remove') {
        Restore-Policy
        if (Test-Path -LiteralPath $StateKey) { Remove-Item -LiteralPath $StateKey -Recurse -Force }
        Write-Log 'Remove completed.'
        exit 0
    }

    Write-Log "Checking GitHub image repository $RepositoryOwner/$RepositoryName ($Branch)."
    $selected=Get-SelectedImage
    $localPath=Join-Path $CacheDirectory $selected.Name
    Write-Log "Selected image: $($selected.Name) (GitHub blob $($selected.BlobSha))."

    $cachedBlobSha=$null
    $cachedHash=$null
    if (Test-Path -LiteralPath $StateKey) {
        $state=Get-ItemProperty -LiteralPath $StateKey
        if ($state.PSObject.Properties.Name -contains 'GitHubBlobSha') { $cachedBlobSha=$state.GitHubBlobSha }
        if ($state.PSObject.Properties.Name -contains 'SHA256') { $cachedHash=$state.SHA256 }
    }
    $cacheValid=$false
    if (Test-Path -LiteralPath $localPath) {
        $actualHash=(Get-FileHash -LiteralPath $localPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $cacheValid=($cachedBlobSha -eq $selected.BlobSha -and $cachedHash -eq $actualHash)
    }
    if (-not $cacheValid -or $ForceDownload) {
        $tempPath=$localPath+'.download'
        Invoke-WebRequest -Uri $selected.Url -OutFile $tempPath -UseBasicParsing
        if (-not (Test-Path -LiteralPath $tempPath) -or (Get-Item -LiteralPath $tempPath).Length -lt 1024) { throw 'Downloaded image is missing or unexpectedly small.' }
        Move-Item -LiteralPath $tempPath -Destination $localPath -Force
        Write-Log 'Image downloaded or refreshed in local cache.'
    } else { Write-Log 'Remote GitHub blob and local SHA-256 match. Download skipped.' }

    $hash=(Get-FileHash -LiteralPath $localPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $policyImage=$null
    if (Test-Path -LiteralPath $PolicyKey) {
        $policyKeyItem=Get-Item -LiteralPath $PolicyKey
        if ($policyKeyItem.GetValueNames() -contains 'LockScreenImage') { $policyImage=$policyKeyItem.GetValue('LockScreenImage') }
    }
    if ($cachedHash -eq $hash -and $policyImage -eq $localPath -and (Test-Path -LiteralPath $localPath)) {
        Write-Log 'Already applied. Hash and policy match; no policy changes required.'
    } else {
        Save-PolicyBackup
        if (-not (Test-Path -LiteralPath $PolicyKey)) { New-Item -Path $PolicyKey -Force | Out-Null }
        New-ItemProperty -LiteralPath $PolicyKey -Name LockScreenImage -Value $localPath -PropertyType String -Force | Out-Null
        if ($LockPersonalisation) {
            New-ItemProperty -LiteralPath $PolicyKey -Name NoChangingLockScreen -Value 1 -PropertyType DWord -Force | Out-Null
        } else { Remove-ItemProperty -LiteralPath $PolicyKey -Name NoChangingLockScreen -ErrorAction SilentlyContinue }
        Write-Log "Lock-screen policy configured to use $localPath."
    }

    if (-not (Test-Path -LiteralPath $StateKey)) { New-Item -Path $StateKey -Force | Out-Null }
    New-ItemProperty -LiteralPath $StateKey -Name Version -Value $Version -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $StateKey -Name SelectedImage -Value $selected.Name -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $StateKey -Name GitHubBlobSha -Value $selected.BlobSha -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $StateKey -Name SHA256 -Value $hash -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $StateKey -Name LocalPath -Value $localPath -PropertyType String -Force | Out-Null
    New-ItemProperty -LiteralPath $StateKey -Name LastApplied -Value (Get-Date).ToString('o') -PropertyType String -Force | Out-Null
    Write-Log 'SUCCESS: Apply completed.'
    exit 0
}
catch {
    Write-Log $_.Exception.Message 'ERROR'
    exit 1
}
