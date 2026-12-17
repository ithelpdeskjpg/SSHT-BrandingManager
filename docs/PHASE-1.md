# Phase 1 — Windows Lock Screen

## Image selection
- A priority filename starts with one or more digits followed by a hyphen.
- The lowest numeric prefix wins.
- If no numbered image exists, use lockscreen.png.
- Other unnumbered images are ignored.

Examples: 1-Test.png, 01-Christmas.png, 002-Matariki.png, 15-Diwali.png.

## Runtime behaviour
- Reads the repository root using GitHub's Contents API.
- Downloads the selected image to C:\ProgramData\SouthSeas\Branding.
- Windows policy points to the local image file.
- State is recorded under HKLM\SOFTWARE\SouthSeas\Branding.
- Logs are written to C:\ProgramData\SouthSeas\Branding\Branding.log.
- Designed for Datto RMM execution as SYSTEM.

## Datto wrapper parameters
| Parameter | Default | Purpose |
|---|---|---|
| Action | Apply | Apply or Remove |
| RepositoryOwner | ithelpdeskjpg | GitHub owner |
| RepositoryName | SouthSeas-Wallpaper | Image repository |
| Branch | main | Image branch |
| LockPersonalisation | true | Prevent changing lock-screen personalisation |

## Pre-production validation
- Confirm Windows edition support for the LockScreenImage policy.
- Test on Windows 10 and Windows 11.
- Test SYSTEM execution through Datto.
- Test both LockPersonalisation settings.
- Test Remove on a device with pre-existing policy values and confirm restoration.
- Test GitHub/network failure, missing cache, image replacement and invalid downloads.
- Confirm lock-screen appearance after policy refresh/restart.

This is an initial development build, not production-certified. Do not deploy broadly until the validation checklist is completed.