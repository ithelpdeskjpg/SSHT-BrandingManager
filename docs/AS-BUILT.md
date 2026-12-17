# As-built — South Seas Branding Manager

## Purpose
Apply a centrally managed Windows lock-screen image to supported Windows endpoints. Datto RMM runs the PowerShell launcher as SYSTEM. The engine reads campaign configuration and images from a separate GitHub wallpaper repository.

## Repositories
- Code: https://github.com/ithelpdeskjpg/SSHT-BrandingManager
- Wallpapers and schedule: https://github.com/ithelpdeskjpg/SouthSeas-Wallpaper

## Components
- src/BrandingManager.ps1: campaign selection, image download/cache, registry policy and state.
- datto/Install-SSHTBranding.ps1: Datto launcher.
- schedule.json in the wallpaper repository: campaign calendar and fallback image.

## Runtime flow
1. Read the wallpaper repository root using the GitHub Contents API.
2. Read schedule.json from the wallpaper repository.
3. Determine today's date in the Windows New Zealand Standard Time zone.
4. Find enabled campaigns whose inclusive start/end dates contain today.
5. If multiple campaigns are active, the lowest priority number wins (only 1 and 2 are valid).
6. If multiple active campaigns share the winning priority, use the default image and log a warning.
7. If no campaign is active, use defaultImage.
8. If the schedule cannot be read or validated, use lockscreen.png.
9. If the chosen campaign image is missing, use lockscreen.png.
10. If neither the chosen image nor lockscreen.png exists, stop without changing Windows policy.
11. Compare GitHub blob SHA and local SHA-256; download only when needed.
12. Apply Windows lock-screen policy and update local state.

## Local paths and registry
- Cache/log: C:\ProgramData\SouthSeas\Branding
- Log: C:\ProgramData\SouthSeas\Branding\Branding.log
- Policy backup: C:\ProgramData\SouthSeas\Branding\PolicyBackup.json
- State: HKLM\SOFTWARE\SouthSeas\Branding
- Policy: HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization
- Policy values: LockScreenImage and optionally NoChangingLockScreen.

## Datto parameters
Action (Apply/Remove), RepositoryOwner, RepositoryName, Branch and LockPersonalisation. Defaults remain ithelpdeskjpg, SouthSeas-Wallpaper, main and true.

## Rollback
Remove restores the policy values saved before the first Apply. It is an administrative rollback, not part of routine scheduled operation. Cached files and logs are retained.

## Production note
Version 0.2.0 requires pilot validation on representative Windows editions and devices before broad deployment.