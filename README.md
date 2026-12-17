# South Seas Branding Manager

A PowerShell-based Windows branding manager for South Seas Healthcare Trust, designed for deployment through Datto RMM.

## Phase 1 scope

- Manage the Windows lock-screen image on Windows 10 and Windows 11.
- Discover images from a public GitHub repository.
- Select numbered priority images using the lowest numeric filename prefix (for example, `01-Christmas.png`).
- Fall back to `lockscreen.png` when no numbered priority image exists.
- Cache the selected image locally under `C:\\ProgramData\\SouthSeas\\Branding`.
- Use SHA-256 hashes to avoid unnecessary downloads and updates.
- Record state under `HKLM:\\SOFTWARE\\SouthSeas\\Branding`.
- Log activity and support Apply and Remove actions.
- Allow the lock-screen personalisation policy to be configured separately.

## Image selection

A filename is a priority image only when it begins with digits followed by a hyphen.

Examples:
- `01-Christmas.png` — priority 1
- `002-Matariki.png` — priority 2
- `15-Diwali.png` — priority 15

Unnumbered images are ignored, except for the fallback file `lockscreen.png`.

## Safety

This project is being developed in phases. Test in a non-production environment before broad deployment. Removing the branding configuration should restore the managed settings to their prior intended state; implementation details and policy ownership will be documented before production release.

## Project status

Initial repository scaffold. Phase 1 implementation and Windows/Datto validation are in progress.

## Licence

MIT. See [LICENSE](LICENSE).
