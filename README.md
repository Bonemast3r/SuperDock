<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="SuperDock App Icon" />

# SuperDock

**The all-in-one native Swift macOS multi-monitor Dock, live Window Previews, Split-View Linked Resize, Mini-Rectangle & Cursor Portal.**

[![macOS](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-000000?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/Bonemast3r/SuperDock/releases)
[![Swift](https://img.shields.io/badge/100%25_Native-Swift_6-F05138?style=for-the-badge&logo=swift&logoColor=white)](Sources/)
[![License: MIT](https://img.shields.io/badge/License-MIT-22C55E?style=for-the-badge)](LICENSE)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-bonemaster-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/bonemaster)

[**Download Latest Release (macOS Apple Silicon)**](https://github.com/Bonemast3r/SuperDock/releases/latest) · [Features](#-features) · [Comparison](#-why-superdock) · [Build from Source](#-build-from-source)

</div>

---

<div align="center">
<img src="docs/preferences-bento.png" width="660" alt="SuperDock Bento Preferences UI" />
</div>

## ✨ Features

SuperDock replaces 4 separate macOS utilities with **one lightweight (~30 MB RAM, ~0% idle CPU), 100% native Swift / AppKit + SwiftUI** app built specifically for multi-monitor and ultrawide + MacBook setups:

* **Simultaneous Multi-Monitor Docks (Per-Display Edges)**
  Put the Dock on the **Left** of your ultrawide monitor and on the **Bottom** of your MacBook simultaneously — with independent visibility (*Always Visible*, *Smart Auto-Hide*, *Auto-Hide*), 120 Hz magnification, interactive folder stacks, secondary menu bars, and automatic window space reservation so windows never slide underneath a fixed Dock.
* **Live Window Previews on Every Display (`ScreenCaptureKit`)**
  Hover over any running app icon on **any** monitor's Dock to see live thumbnails (including minimized windows via in-memory caching), plus 1-click actions: **Focus**, **Send to Other Screen**, **Minimize**, **Close**, and **Close All**.
* **Open App on Clicked Dock's Screen**
  Click an app icon on your top ultrawide Dock and its main window automatically moves onto that display — no more hunting across monitors.
* **Linked Split-View Resize (for Normal Windows)**
  Grab the middle 60% of the shared seam between two side-by-side windows to resize both together smoothly (with a subtle native macOS divider pill). Grabbing the top or bottom 20% resizes only the single window.
* **Built-in Mini-Rectangle (Dock-Aware Window Snapping)**
  Halves, thirds (ideal for 3440×1440 ultrawides), quarters, maximize-without-covering-Dock, repeated-press cycling (`1/2 → 2/3 → 1/3`), configurable gaps, and customizable global shortcuts.
* **Cursor Portal & Visual Display Organizer**
  Teleport your cursor across screens (`⌥ Space`) with a subtle arrival halo, send the active window across screens (`⌥ ⇧ Space`), cross blocked overhangs on stacked ultrawide + laptop setups, arrange displays magnetically (`CGConfigureDisplayOrigin`), and switch HiDPI display resolutions right inside SuperDock.
* **100% Code-Generated Parametric Icon**
  Customize colors, proportions, or glow in seconds via [`scripts/generate_icon.swift`](scripts/generate_icon.swift) (`amber` and `cyan` themes included).

---

## ⚡ Why SuperDock?

| Feature | **SuperDock** | MultiScreenDock | DockDoor | Rectangle | MousePortal |
|---|:---:|:---:|:---:|:---:|:---:|
| Simultaneous Dock on every screen | ✅ | ✅ | ❌ | ❌ | ❌ |
| Per-screen Dock edge (e.g. Left + Bottom) | ✅ | ✅ | ❌ | ❌ | ❌ |
| Live hover previews on **all** Docks | ✅ | ❌ | Native Dock only | ❌ | ❌ |
| 1-click *Send to Other Screen* & *Close All* | ✅ | ❌ | Partial | ❌ | ❌ |
| Dock-aware window snapping (Halves/Thirds) | ✅ | ❌ | ❌ | No custom Dock | ❌ |
| Linked Split-View resize between glued windows | ✅ | ❌ | ❌ | ❌ | ❌ |
| Cursor teleport + blocked-edge portal | ✅ | ❌ | ❌ | ❌ | ✅ |
| Built-in Display Organizer & HiDPI picker | ✅ | ❌ | ❌ | ❌ | ❌ |
| 100% Free & Open Source (MIT) | ✅ | ✅ | ✅ | Pro paid | ✅ |

---

## 📦 Installation

### Option 1: Download Prebuilt App
1. Grab **`SuperDock-v1.3.0-arm64.zip`** from the [**Latest Release**](https://github.com/Bonemast3r/SuperDock/releases/latest).
2. Unzip and move **`SuperDock.app`** into `/Applications`.
3. Launch **SuperDock**, click its menu bar icon (left-click opens the Bento dashboard, right-click opens the quick menu), and grant **Screen Recording** (for live window previews) and **Accessibility** (for window snapping, screen transfer & linked resize).

### Option 2: Build from Source
Requires macOS 14+ (Apple Silicon) and Xcode Command Line Tools (`swiftc`):

```bash
git clone https://github.com/Bonemast3r/SuperDock.git
cd SuperDock
./build.sh
# Optional: build with the electric cyan icon theme
ICON_THEME=cyan ./build.sh
```

`build.sh` compiles natively for `arm64`, signs automatically with your local *Apple Development* certificate if available (so macOS permissions persist across rebuilds), and installs directly to `/Applications/SuperDock.app`.

---

## ☕ Support

If SuperDock improves your multi-monitor workflow on macOS, you can support its development here:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-bonemaster-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/bonemaster)

---

## 📄 License & Credits

Released under the **MIT License** — see [LICENSE](LICENSE).
Built upon the open-source foundation of [MultiScreenDock](https://github.com/fgomsan/MultiScreenDock) by Fernando Gómez Sancha, and inspired by the macOS open-source community ([DockDoor](https://github.com/ejbills/DockDoor), [Rectangle](https://github.com/rxhanson/Rectangle), [MousePortal](https://github.com/svsool/MousePortal)).
