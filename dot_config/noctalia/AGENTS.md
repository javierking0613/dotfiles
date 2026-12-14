# AGENTS.md — Noctalia configuration

This is a Noctalia v5 (Wayland compositor) dotfiles directory, **not** a software repo.

## Validate config

```
noctalia config validate
```

## IPC / live reload

```
noctalia msg reload   # reload config on the running instance
```

## Config format

- **TOML** files in repo root (`bar.toml`, `config.toml`, `launcher.toml`, `notification.toml`)
- **JSON** for custom palettes in `palettes/` (referenced by `custom_palette` in `config.toml`)
- Theme is `source = "custom"` — palette keys follow Material Design 3 naming (`mPrimary`, `mOnPrimary`, etc.)

## Conventions in use

- Font: `LXGW WenKai Mono Screen` (set in both `config.toml` → `shell.font_family` and `bar.toml` → `bar.bar.font_family`)
- Bar uses capsule groups (`capsule_group`) to visually merge widgets — group IDs in `members` must match `start`/`center`/`end` entries
- Widget colors mirror the TokyoNight palette hex values directly (not palette key references)
