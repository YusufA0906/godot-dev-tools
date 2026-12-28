# Asset Audit (Godot 4.8 add-on)

An **Assets** panel at the bottom of the editor that keeps a project's files healthy. It works like Unreal's Data Validation, Reference Viewer and Size Map. It is editor-only: nothing from it runs in the game.

- **Errors**: broken references. This covers a scene's or resource's `ext_resource`, a script's `preload("...")`, a shader's `#include` and a `.gltf` file's `uri` when the file they name isn't there.
- **Warnings**: `load("...")` and other `res://` strings that point nowhere, moved files found only by uid, textures over the size cap, import settings that break your rules, and assets with no licence or one marked `unconfirmed`.
- **Unused**: files nothing reaches from the roots (the main scene, autoloads, enabled add-ons, `project.godot` and the `roots` setting).
- **Dev only**: files that only the `dev_roots` reach, such as tests and playgrounds. They ship in an export, but the game never loads them.
- **Duplicates**: files with the same content.
- **Reference viewer and size map**: what uses a file and what it uses, plus disk size and a VRAM estimate.
- **Licences**: every asset's licence is tracked in `asset_licences.cfg`, and **Export credits** writes a credits file.

## Install

Copy `addons/asset_audit/` and turn it on in Project Settings → Plugins. That adds these settings:

| Setting | Default | What |
|---|---|---|
| `asset_audit/skip` | `.godot`, `.git` | folders that are never scanned |
| `asset_audit/roots` | empty | extra roots. A folder (`res://audio/sfx/`) counts everything under it as used |
| `asset_audit/dev_roots` | empty | roots for dev-only files (tests, playgrounds) |
| `asset_audit/max_texture` | 2048 | the texture size cap, in pixels |
| `asset_audit/rules_file` | `res://asset_rules.cfg` | import rules |
| `asset_audit/licences_file` | `res://asset_licences.cfg` | each asset's licence |
| `asset_audit/credits_file` | `res://CREDITS.txt` | where Export credits writes |

## Notes

- Uses are found in text: `res://` and `uid://` strings, `class_name` names and a `.gltf` file's relative uris. Binary resources are read through `ResourceLoader.get_dependencies`.
- A file loaded by a path built at run time looks unused. Add its folder to `roots`.
- `AssetAudit.scan()` doesn't use the editor API, so it also runs headless, for example in CI. See `tools/check_asset_audit.gd`.
