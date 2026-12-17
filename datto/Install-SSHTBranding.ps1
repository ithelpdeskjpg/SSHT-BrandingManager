[CmdletBinding()]
param(
    [ValidateSet('Apply','Remove')][string]$Action='Apply',
    [string]$RepositoryOwner='ithelpdeskjpg',
    [string]$RepositoryName='SouthSeas-Wallpaper',
    [string]$Branch='main',
    [ValidateSet('true','false')][string]$LockPersonalisation='true',
    [string]$ScriptUrl='https://raw.githubusercontent.com/ithelpdeskjpg/SSHT-BrandingManager/main/src/BrandingManager.ps1'
)
$ErrorActionPreference='Stop'
$workDir=Join-Path $env:ProgramData 'SouthSeas\Branding'
$engine=Join-Path $workDir 'BrandingManager.ps1'
try {
    if (-not (Test-Path -LiteralPath $workDir)) { New-Item -Path $workDir -ItemType Directory -Force | Out-Null }
    Write-Output 'South Seas Branding Manager - Datto launcher'
    Invoke-WebRequest -Uri $ScriptUrl -OutFile $engine -UseBasicParsing
    if (-not (Test-Path -LiteralPath $engine)) { throw 'Engine download failed.' }
    $engineArgs=@{
        Action=$Action
        RepositoryOwner=$RepositoryOwner
        RepositoryName=$RepositoryName
        Branch=$Branch
        LockPersonalisation=[System.Convert]::ToBoolean($LockPersonalisation)
    }
    & $engine @engineArgs
    exit $LASTEXITCODE
} catch {
    Write-Output "ERROR: $($_.Exception.Message)"
    exit 1
}
