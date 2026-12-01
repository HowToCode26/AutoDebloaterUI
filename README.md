# WinUtil All-Users Optimizer

> 🇬🇧 **English** | 🇷🇺 [Русский](README.ru.md)

A lightweight, single-file Windows 10/11 optimization, multi-profile debloat, and disk cleanup utility featuring a modern dark WPF GUI — built as a convenient wrapper around **Chris Titus Tech's WinUtil** for IT administrators and power users.

![WinUtil All-Users Optimizer Screenshot](screenshot.png)

## ✨ Key Features

* **Single Transparent File:** Delivered as an open `.bat` file with embedded PowerShell/WPF code — no unsigned `.exe` binaries, no external dependencies, easy to inspect in any text editor.
* **Standalone Execution:** Automatically copies itself to `C:\ProgramData\WinUtilRunner` and cleans up after exit. Safe to run from a USB drive (unplug immediately once the window opens), network share, or local folder.
* **Multi-Profile Support:** Applies registry tweaks and cleans temporary files across **all user profiles** in `C:\Users`, including the `Default` profile template for future accounts.
* **Safe Defaults & Quick Presets:** Manual start only with built-in **Recommended**, **Full (IT)**, and **Cleanup Only** presets, plus hover tooltips (`?`) explaining every option.
* **Safety First:** Optional Windows System Restore Point creation before making changes, internet check before launching WinUtil, and safe browser cleanup that preserves passwords, bookmarks, cookies, and extensions.
* **Bilingual Interface (`RU | EN`):** Auto-detects Windows UI language with instant manual switching.
* **Live Logging:** Real-time progress bar, freed disk space counter, and one-click **Copy Log** / **Save Log** buttons.

---

## 🚀 Usage

1. Download `Launch-WinUtil-AllUsers.bat` (and optionally place your WinUtil `config.json` in the same folder for fully automated WinUtil runs).
2. Double-click `Launch-WinUtil-AllUsers.bat` and accept the Administrator (UAC) prompt.
3. Choose a preset or customize individual checkboxes (hover over `?` for details).
4. Click **Start**.

### SmartScreen / Downloaded File Notice
Because the script is downloaded from the internet, Windows Defender SmartScreen may show a warning on first launch:
* **Option 1:** Right-click `Launch-WinUtil-AllUsers.bat` → **Properties** → check **Unblock** → **OK**.
* **Option 2:** In the SmartScreen window, click **More info** → **Run anyway**.

### Automated WinUtil Mode (`config.json`)
* If a `config.json` file (exported from WinUtil) is located in the same directory as the script, WinUtil runs automatically in headless mode using that configuration.
* If `config.json` is not present, WinUtil opens in standard interactive mode.

---

## 🔧 What It Does

### 1. System Stage
* **System Restore Point** *(enabled by default)* — Creates a restore point on drive `C:` via `Checkpoint-Computer`.
* **Chris Titus WinUtil** *(enabled by default)* — Verifies connectivity to `christitus.com/win` and runs the official WinUtil script. Cleanly skipped if offline.
* **Disable Hibernation & Fast Startup** *(optional)* — Runs `powercfg /h off` to delete `hiberfil.sys` and reclaim disk space.

### 2. All-Users Profile Tweaks (`C:\Users\*` + `Default`)

**Profile Debloat (14 tweaks, enabled by default):**

| Category | Tweaks Applied |
| :--- | :--- |
| **Background & Privacy** | Disable background apps (`GlobalUserDisabled = 1`), disable Advertising ID (`AdvertisingInfo\Enabled = 0`) |
| **Taskbar** | Hide Widgets (`TaskbarDa = 0`), hide Copilot button (`ShowCopilotButton = 0`) |
| **Ads & Suggestions** | Disable 9 `ContentDeliveryManager` flags (OEM/pre-installed/silent apps, Start menu & system suggestions) |
| **Windows 11 UX** | Restore classic right-click context menu (`CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32`) |
| **Startup Cleanup** | Remove `OneDrive`, `Teams`, and `MicrosoftEdgeAutoLaunch` entries from `HKCU\...\Run` |

**UI Animations & Visual Effects (8 tweaks, optional):**
* Disables showing window contents while dragging (`DragFullWindows = 0`), window minimize/maximize animation (`MinAnimate = 0`), taskbar animations (`TaskbarAnimations = 0`), Aero Peek (`EnableAeroPeek = 0`), icon label shadows (`ListviewShadow = 0`), translucent selection rectangle (`ListviewAlphaSelect = 0`), sets `VisualFXSetting = 3`, and lowers `MenuShowDelay` to `200`.

### 3. Temp, Browser & System Disk Cleanup
* **User Temp & Browser Cache** *(enabled by default)* — Clears `AppData\Local\Temp` and browser caches (`Cache`, `Code Cache`, `GPUCache`, `ShaderCache`, `Service Worker` / `cache2`) across all profiles for:
  * Google Chrome, Microsoft Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser, and Mozilla Firefox.
  * *Saved passwords, bookmarks, cookies, extensions, and browsing history are preserved.*
* **Browsing History** *(optional)* — Deletes `History`, `Visited Links`, `Top Sites`, and `Media History` in Chromium-based browsers (Firefox history is intentionally skipped because Firefox stores history and bookmarks together in `places.sqlite`).
* **System Cleanup** *(enabled by default)* — Empties the Recycle Bin for all users, clears Windows Update cache (`C:\Windows\SoftwareDistribution\Download`), and clears Delivery Optimization cache.

### 4. Shutdown
* **Auto-Shutdown** *(optional)* — Starts a 20-second shutdown countdown after completion with a **Cancel Shutdown** button (`shutdown /a`).

---

## 💻 Requirements

* Windows 10 or Windows 11 (PowerShell 5.1+, built-in)
* Administrator privileges
* Internet connection (only required for the Chris Titus WinUtil step)

---

## 🙏 Credits & Disclaimer

* System-wide optimization is powered by **[Chris Titus Tech's WinUtil](https://github.com/ChrisTitusTech/winutil)**. This project does not bundle or redistribute WinUtil code — it invokes the official script directly from `https://christitus.com/win`.
* **Disclaimer:** This is an independent, unofficial community wrapper and is not affiliated with or endorsed by Chris Titus Tech. Please report any issues related to this GUI or multi-profile script in this repository.

## 📄 License

Distributed under the **MIT License**. See [`LICENSE`](LICENSE) for details.