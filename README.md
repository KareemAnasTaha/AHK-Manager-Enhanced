# AHK Manager Enhanced

A lightweight, single-file **Windows 10/11** script manager, automation hub, and distraction blocker built with **AutoHotkey v2.0** — featuring native Dark Mode, glass blur/opacity controls, and zero external installers.

## Preview

<img src="AHK%20Manager%20Enhanced%20Preview.png" alt="AHK Manager Enhanced Preview" width="100%">

## Features

### Live Script Monitor & Control
- **Real-Time Script Table:** Monitor all running AutoHotkey scripts (including version, status, customizable columns, and duplicate-instance warnings).
- **One-Click & Batch Actions:** **Reload**, **Suspend**, **Kill** (single or all), **Edit**, **Script Info**, and **Open GUI** (auto-detects and opens the GUI of running scripts).
- **Built-in Script Editor:** Create or edit `.ahk` scripts directly inside the manager with **Save** (`Ctrl+S`), **Find** (`Ctrl+F`), and **Go to Line** (`Ctrl+G`).
- **Quick Actions (`+`) & Master Script Support:** Launch `.ahk` scripts on the fly or add scripts into a **Master Script** while tracking child scripts inside the monitor.
- **Instant Search, Undo & Custom Shortcuts:** Filter running scripts live, undo recent actions (`Ctrl+Z` / `Alt+Z`), and customize manager hotkeys from the built-in Shortcuts window.
- **Dark Mode & Visual Controls:** Native Windows 10/11 dark theme (including tray/popup menus), adjustable **Opacity** & **Blur**, and multi-monitor tray opening.

### Scripts Automation (`Settings` — Tab 1)
- **Startup Scripts & Programs:** Auto-launch `.ahk` scripts or `.exe` apps with AHK Manager (with a **Running Apps** picker and *Run AHK Manager on Startup* option).
- **App-Linked Scripts:** Automatically launch scripts when a specific app opens, and close them when that app exits.
- **Auto-Pause Rules:** Automatically pause/suspend selected scripts whenever a chosen app or game launches (with an optional *Only when focused* mode).

### App Protection & Focus Mode (`Settings` — Tab 2)
- **App Blocker Rules:** Automatically freeze or close distracting apps whenever another specified app opens.
- **Focus Mode (Anti-Notification & Anti-Popup):** Per-app protection with switchable modes (`Anti-Notification`, `Anti-Popup`, or `Both`).
- **Strict Focus Lock:** Cold-turkey **App (`.exe`) & Website Blocker** with a countdown timer that stays locked until the session ends.

## Requirements

- Windows 10 / 11
- [AutoHotkey v2.0+](https://www.autohotkey.com/)
- Runs with **Administrator privileges** (auto-prompts on launch for full script management, automation, and focus-lock enforcement).

## Quick Start

1. Install **AutoHotkey v2.0**.
2. Download [`AHK_Manager_Enhanced.ahk`](AHK_Manager_Enhanced.ahk).
3. Double-click `AHK_Manager_Enhanced.ahk` to launch the manager.

## More Tools

- **[System Hub Pro](https://github.com/KareemAnasTaha/System-Hub-Pro)** — Lightweight Windows 11 taskbar hardware monitor, weather widget & system utility flyout.

## License & Copyright

Copyright © 2026 Kareem Anas Taha. All Rights Reserved.

This script is provided for **personal use only**. You may download and run it on your own device, but you may not redistribute, re-upload, republish, modify for distribution, or sell this code (in whole or in part) without explicit written permission from the author.
