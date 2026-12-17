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
$Version = '0.2.1'
$ApiHeaders = @{ 'User-Agent'='SSHT-BrandingManager'; 'Accept'='application/vnd.github+json' }

function Write-Log {
    param([string]$Message,[ValidateSet('INFO','WARN','ERROR')][string]$Level='INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message
    Write-Output $line
    try {
        if (-not (Test-Path -LiteralPath $CacheDirectory)) { New-Item -Path $CacheDirectory -ItemType Directory -Force | Out-Null }
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    } catch { Write-Output "WARN: Log write failed: $($_.Exception.Message)" }
}

function Get-NZToday {
    $zone = [TimeZoneInfo]::FindSystemTimeZoneById('New Zealand Standard Time')
    return [TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow,$zone).Date
}

function Test-CampaignActive {
    param($Campaign,[datetime]$Today)
    $start = [datetime]::ParseExact([string]$Campaign.startDate,'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
    $end = [datetime]::ParseExact([string]$Campaign.endDate,'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
    if ($end -lt $start -and $Campaign.recurrence -ne 'yearly') { throw "Campaign '$($Campaign.name)' has an end date before its start date." }
    if ($Campaign.recurrence -eq 'none') { return ($Today -ge $start.Date -and $Today -le $end.Date) }
    if ($Campaign.recurrence -ne 'yearly') { throw "Campaign '$($Campaign.name)' has unsupported recurrence '$($Campaign.recurrence)'." }

    $startMonthDay = $start.ToString('MM-dd')
    $endMonthDay = $end.ToString('MM-dd')
    foreach ($year in @($Today.Year - 1,$Today.Year)) {
        $candidateStart = [datetime]::ParseExact("$year-$startMonthDay",'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
        $endYear = if ($endMonthDay -lt $startMonthDay) { $year + 1 } else { $year }
        $candidateEnd = [datetime]::ParseExact("$endYear-$endMonthDay",'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
        if ($Today -ge $candidateStart -and $Today -le $candidateEnd) { return $true }
    }
    return $false
}

function Get-SelectedImage {
    $rootUri = "https://api.github.com/repos/$RepositoryOwner/$RepositoryName/contents?ref=$Branch"

    # Parse the raw JSON response so each root array entry is handled separately.
    $listingResponse = Invoke-WebRequest -Uri $rootUri -Headers $ApiHeaders -Method Get -UseBasicParsing
    $parsedListing = ConvertFrom-Json -InputObject $listingResponse.Content
    if ($null -eq $parsedListing) { throw 'GitHub repository listing returned an empty response.' }
    if ($parsedListing -is [System.Array]) {
        $items = @($parsedListing | ForEach-Object { $_ })
    } else {
        $items = @($parsedListing)
    }

    $files = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::OrdinalIgnoreCase)
    Write-Log "GitHub listing parsed as $($items.Count) individual entries."

    foreach ($item in $items) {
        if ($null -eq $item -or [string]$item.type -ne "file") { continue }
        $fileName = [string]$item.name
        if ([string]::IsNullOrWhiteSpace($fileName) -or $fileName -match '[\\/]') {
            Write-Log "Ignoring invalid repository filename entry: [$fileName]." "WARN"
            continue
        }
        if ($fileName -notmatch '\.(png|jpe?g|bmp|json|md)$') {
            Write-Log "Ignoring unexpected repository file type: [$fileName]." "WARN"
        }
        $files[$fileName] = $item
    }

    $returnedNames = @($files.Keys | Sort-Object)
    if ($returnedNames.Count -gt 0) {
        Write-Log "GitHub files returned: $($returnedNames -join ", ")"
    } else {
        Write-Log "GitHub repository listing contained no usable file entries." "WARN"
    }
    $scheduleUri = "https://raw.githubusercontent.com/$RepositoryOwner/$RepositoryName/$Branch/schedule.json"
    try {
        $schedule = Invoke-RestMethod -Uri $scheduleUri -Headers @{ 'User-Agent'='SSHT-BrandingManager' } -Method Get
        if (-not $schedule.defaultImage -or -not $schedule.campaigns) { throw 'Schedule is missing defaultImage or campaigns.' }
        $today = Get-NZToday
        Write-Log "Schedule loaded. New Zealand date: $($today.ToString('yyyy-MM-dd'))."

        $active = @()
        foreach ($campaign in @($schedule.campaigns)) {
            foreach ($property in @('name','image','startDate','endDate','recurrence','priority','enabled')) {
                if ($null -eq $campaign.$property) { throw "Campaign entry is missing '$property'." }
            }
            if ($campaign.priority -notin @(1,2)) { throw "Campaign '$($campaign.name)' has invalid priority. Only 1 or 2 is allowed." }
            if ($campaign.recurrence -notin @('none','yearly')) { throw "Campaign '$($campaign.name)' has invalid recurrence." }
            if ($campaign.enabled -eq $true -and (Test-CampaignActive -Campaign $campaign -Today $today)) {
                $active += $campaign
            }
        }

        if ($active.Count -gt 0) {
            $topPriority = ($active | Measure-Object -Property priority -Minimum).Minimum
            $winners = @($active | Where-Object { $_.priority -eq $topPriority })
            if ($winners.Count -ne 1) {
                Write-Log "More than one active campaign has priority $topPriority. Using default image to avoid guessing." 'WARN'
                $chosenName = [string]$schedule.defaultImage
            } else {
                $chosenName = [string]$winners[0].image
                Write-Log "Active campaign: $($winners[0].name) (priority $topPriority)."
            }
        } else {
            Write-Log 'No active campaign. Using default image.'
            $chosenName = [string]$schedule.defaultImage
        }
    } catch {
        Write-Log "Schedule unavailable or invalid: $($_.Exception.Message). Using lockscreen.png fallback." 'WARN'
        $chosenName = 'lockscreen.png'
    }

    if (-not $files.ContainsKey($chosenName)) {
        Write-Log "Selected image '$chosenName' is missing from GitHub. Trying lockscreen.png fallback." 'WARN'
        $chosenName = 'lockscreen.png'
    }
    if (-not $files.ContainsKey($chosenName)) {
        throw "Neither the selected image nor lockscreen.png exists in the repository. Existing Windows policy will be left unchanged."
    }

    $item = $files[$chosenName]
    if ($item.name -notmatch '\.(png|jpe?g|bmp)$' -or -not $item.download_url) { throw "Selected file '$chosenName' is not a supported image." }
    return [pscustomobject]@{ Name=$item.name; Url=$item.download_url; BlobSha=$item.sha }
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

    Write-Log "Checking GitHub wallpaper repository $RepositoryOwner/$RepositoryName ($Branch)."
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
}) {
            Write-Log "Ignoring unexpected repository file type: '$fileName'." 'WARN'
        }

        $files[$fileName] = $item
    }

    $returnedNames = @($files.Keys | Sort-Object)
    if ($returnedNames.Count -gt 0) {
        Write-Log "GitHub files returned: $($returnedNames -join ', ')"
    } else {
        Write-Log 'GitHub repository listing contained no usable file entries.' 'WARN'
    }

    $scheduleUri = "https://raw.githubusercontent.com/$RepositoryOwner/$RepositoryName/$Branch/schedule.json"
    try {
        $schedule = Invoke-RestMethod -Uri $scheduleUri -Headers @{ 'User-Agent'='SSHT-BrandingManager' } -Method Get
        if (-not $schedule.defaultImage -or -not $schedule.campaigns) { throw 'Schedule is missing defaultImage or campaigns.' }
        $today = Get-NZToday
        Write-Log "Schedule loaded. New Zealand date: $($today.ToString('yyyy-MM-dd'))."

        $active = @()
        foreach ($campaign in @($schedule.campaigns)) {
            foreach ($property in @('name','image','startDate','endDate','recurrence','priority','enabled')) {
                if ($null -eq $campaign.$property) { throw "Campaign entry is missing '$property'." }
            }
            if ($campaign.priority -notin @(1,2)) { throw "Campaign '$($campaign.name)' has invalid priority. Only 1 or 2 is allowed." }
            if ($campaign.recurrence -notin @('none','yearly')) { throw "Campaign '$($campaign.name)' has invalid recurrence." }
            if ($campaign.enabled -eq $true -and (Test-CampaignActive -Campaign $campaign -Today $today)) {
                $active += $campaign
            }
        }

        if ($active.Count -gt 0) {
            $topPriority = ($active | Measure-Object -Property priority -Minimum).Minimum
            $winners = @($active | Where-Object { $_.priority -eq $topPriority })
            if ($winners.Count -ne 1) {
                Write-Log "More than one active campaign has priority $topPriority. Using default image to avoid guessing." 'WARN'
                $chosenName = [string]$schedule.defaultImage
            } else {
                $chosenName = [string]$winners[0].image
                Write-Log "Active campaign: $($winners[0].name) (priority $topPriority)."
            }
        } else {
            Write-Log 'No active campaign. Using default image.'
            $chosenName = [string]$schedule.defaultImage
        }
    } catch {
        Write-Log "Schedule unavailable or invalid: $($_.Exception.Message). Using lockscreen.png fallback." 'WARN'
        $chosenName = 'lockscreen.png'
    }

    if (-not $files.ContainsKey($chosenName)) {
        Write-Log "Selected image '$chosenName' is missing from GitHub. Trying lockscreen.png fallback." 'WARN'
        $chosenName = 'lockscreen.png'
    }
    if (-not $files.ContainsKey($chosenName)) {
        throw "Neither the selected image nor lockscreen.png exists in the repository. Existing Windows policy will be left unchanged."
    }

    $item = $files[$chosenName]
    if ($item.name -notmatch '\.(png|jpe?g|bmp)$' -or -not $item.download_url) { throw "Selected file '$chosenName' is not a supported image." }
    return [pscustomobject]@{ Name=$item.name; Url=$item.download_url; BlobSha=$item.sha }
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

    Write-Log "Checking GitHub wallpaper repository $RepositoryOwner/$RepositoryName ($Branch)."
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