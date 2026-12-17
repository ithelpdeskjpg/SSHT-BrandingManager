# Wallpaper repository management

Repository: https://github.com/ithelpdeskjpg/SouthSeas-Wallpaper

## Naming
Keep campaign images in the repository root. Use descriptive numbered filenames, for example:
- 01-Christmas.png
- 02-WaitangiDay.png
- 03-Easter.png
- 04-SamoaLanguageWeek.png

The number is for human organisation only in version 0.2.0. The schedule image field must match the complete filename exactly, including extension and capitalisation.

Keep lockscreen.png in the repository root. It is the default and safety fallback.

## Add or change a campaign
1. Upload the wallpaper image to the repository root.
2. Edit schedule.json.
3. Add or update the campaign name, exact image filename, start date, end date, recurrence, priority and enabled flag.
4. Commit the schedule.
5. Run Datto manually on a pilot device or wait for its next scheduled run.
6. Check Datto output and the Windows lock screen.

Start and end dates are inclusive.

## Remove a campaign
Set enabled to false or remove its entry. Do not delete lockscreen.png.

## Priorities
Only priority 1 and 2 are permitted. Priority 1 wins over priority 2. If multiple active campaigns share the winning priority, the manager uses the default image and logs a warning. Avoid overlapping campaigns with equal priority.

## Fallbacks
- No active campaign: use schedule defaultImage.
- Missing/invalid schedule: use lockscreen.png.
- Missing campaign image: use lockscreen.png.
- Missing selected image and lockscreen.png: stop without changing current Windows policy.

## Pacific Language Weeks
The Ministry for Pacific Peoples' published calendar available when this schedule was prepared lists 2026 dates, not confirmed 2027 dates. Add 2027 language-week campaigns only after official dates are published.