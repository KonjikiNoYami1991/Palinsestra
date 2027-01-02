<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# 🖥️ Installing the app

[← All the guides](../README.md) · [🇮🇹 Italiano](../installare-app.md)

**The quick way is one command**, which installs the [ready-made package](#-ready-made-packages) for [Windows, macOS or Linux](#with-one-command) in about a minute. You do not need
a GitHub account. For phones and TVs: [Android and iPhone](#-android-android-tv-and-iphone-experimental).

> [!TIP]
> **Never opened a terminal?** No problem: [The words, explained](words.md) says what it is, how to open it and how to paste a
> command. You do not have to understand the commands or retype them: you copy and paste them whole.

Do you prefer an app that always has the latest code and **updates itself**? You can [build it on your computer](#-building-the-app-on-your-computer), again with one
command: it takes more time and space.

---

## 📦 Ready-made packages

### With one command

These commands download the ready-made package of the latest release, check its sha256 and install it for your user only, in about a minute. Run again, they update; your data stays.

**Windows 10/11, in PowerShell or the Command Prompt**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1 | iex"
```

**macOS, in the Terminal**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

**Linux (64-bit Intel or AMD)**

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash
```

✅ **It worked if** the last lines say that Palinsestra is installed: you find it in the Start menu on Windows, in the `Applications` folder **of your home folder** on a
Mac, in the applications menu on Linux. Then go to [First steps](first-steps.md). If you had already installed the app by building it, the command leaves it as it is:
that one updates itself.

To remove the app (playlists and settings stay), on Windows and then on macOS and Linux:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.ps1))) -Uninstall"
```

```sh
curl -fsSL https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/install/get.sh | bash -s -- --uninstall
```

### By hand

| File | For |
|---|---|
| [`palinsestra-windows-x64.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-windows-x64.zip) | Windows 10 and 11, 64-bit |
| [`palinsestra-macos.zip`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-macos.zip) | macOS |
| [`palinsestra-linux-x64.tar.gz`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-linux-x64.tar.gz) | Linux, 64-bit |

These are always the files of the [latest release](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest), where the notes and `SHA256SUMS.txt` are too.

> [!NOTE]
> The macOS package works on a real Mac with an Apple chip; those for Windows and Linux have been installed and started on test machines only. No package is **signed**, so Windows and macOS show a
> warning if you download them with the browser: go on only if they come from here. They **do not update from inside the app**: for a new version run the command again, or download the file again.
> Playlists and settings stay, because they are kept elsewhere.

**Windows**

1. Open the **Downloads** folder, right-click the file and choose **Extract All…**.
2. Open the extracted `Palinsestra` folder and double-click **palinsestra**.
3. If “Windows protected your PC” appears: **More info**, then **Run anyway**.
4. If it says a file such as `VCRUNTIME140.dll` is missing, install [Microsoft's Visual C++ components](https://aka.ms/vs/17/release/vc_redist.x64.exe).

**macOS**

1. Double-click the file, then drag **Palinsestra** into **Applications**.
2. Open it: the first time macOS blocks it. Close the warning.
3. Go to **System Settings › Privacy & Security**, scroll down and press **Open Anyway**.

**Linux** (a recent distribution; the first line is for Debian and Ubuntu), in the [terminal](words.md):

```sh
sudo apt install libmpv2 libgtk-3-0 libsecret-1-0 libgles2
mkdir -p ~/Apps && tar -xzf ~/Downloads/palinsestra-linux-x64.tar.gz -C ~/Apps
~/Apps/Palinsestra/palinsestra
```

✅ **It worked if** Palinsestra's window opens. Go on to [First steps](first-steps.md).

The [WorldLiveTV channels](worldlivetv.md) also need Python 3.10 or later with the `requests` module: whoever builds the app gets them by itself, with the
packages they have to be installed ([how](worldlivetv.md#2-check-that-everything-is-ready)).

---

## 🔧 Building the app on your computer

Only if you want the latest code, or the app that updates itself. Choose your system: [Windows](#-windows) · [macOS](#-macos) · [Linux](#-linux).

You do not need to know how to program, but you need patience and space: the tools take up a few GB (more on Windows and macOS) and the first time is the longest.
Afterwards you can [get the space back](#getting-the-space-back).

For each system there is **a single command** that downloads, builds, installs and later **updates**. It creates the `Palinsestra` folder in your home folder. If you
already have a copy [downloaded in another way](../README.md#️-downloading-palinsestra), you can run the script straight from there. It takes the place of a ready-made
package already installed; playlists and settings stay.

---

## 🪟 Windows

Windows 10 or 11, 64-bit.

> [!NOTE]
> On a real PC the script built and installed the app, which starts and works. Recordings, VPN and protected channels have not been
> tried there yet. If something stops, the error message is precious: keep it.

### With one command

1. Open **PowerShell**: press the **Windows** key, type `powershell` and press **Enter**. The **Command Prompt** is fine too, and
   there is no need to open them as administrator. Then copy the command below with the **two little squares** icon that appears at
   the top right of the box, click in the window you have just opened, paste with **Ctrl + V** and press **Enter**:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -Command "cd ~; if (-not (Get-Command git -ErrorAction SilentlyContinue)) { winget install -e --id Git.Git --accept-package-agreements --accept-source-agreements; [Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User'), 'Process') }; if (-not (Test-Path Palinsestra)) { git clone https://github.com/KonjikiNoYami1991/Palinsestra.git Palinsestra }; powershell -NoProfile -ExecutionPolicy Bypass -File Palinsestra\install\app.ps1 -Update"
   ```

   If you already have the folder: `powershell -ExecutionPolicy Bypass -File install\app.ps1`

2. The script does everything by itself, **without asking for confirmations**: it installs what is missing and carries on. If you
   have Visual Studio, close it first. The only thing it may ask for is Windows' **administrator permission**. This is what it
   installs, accepting the licences on your behalf:

   - **Git** and **Microsoft's C++ tools**, with the Windows SDK (several GB). If you already have Visual Studio, it adds them there;
   - Windows' **Developer Mode**, which you can turn off after the installation;
   - **Flutter** and **Go** (for the [app's VPN](using-the-app.md#️-vpn)), in a separate folder, used only for building;
   - **Python**, if missing, for the [WorldLiveTV channels](worldlivetv.md).

3. **How long it takes:** the first time even more than half an hour, depending on the connection and the computer. While it works,
   text scrolls by: that is normal. Do not close the window.
4. ✅ **It worked if** the last line starts with **✓** and you find **Palinsestra** in the Start menu. If it starts with **✗**
   instead, it says what went wrong: look it up in [Troubleshooting](troubleshooting.md#installation).

Then go to [First steps](first-steps.md).

`-ExecutionPolicy Bypass` applies only to this command: it does not change the computer's security rules.

<details>
<summary><b>By hand, without the script</b></summary>

1. Install **Git**: `winget install -e --id Git.Git`
2. Install **Visual Studio** (the Community edition is free) from
   [visualstudio.microsoft.com](https://visualstudio.microsoft.com/). During the installation tick **Desktop development with C++**
   and, in the details on the right, check that **C++ ATL** and **Windows SDK** are there. Visual Studio *Code* is another program
   and is not enough.
3. Turn on **Developer Mode**: press Win+R, type `ms-settings:developers`, press Enter and move the switch.
4. Download [Flutter 3.50.4 for Windows](https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.50.4-stable.zip)
   and extract it into a folder of yours, for example `C:\flutter` (not into `Program Files`).
5. From the `Palinsestra` folder:

   ```powershell
   cd app
   C:\flutter\bin\flutter.bat pub get --enforce-lockfile
   C:\flutter\bin\flutter.bat build windows --release
   ```

6. The app is `app\build\windows\x64\runner\Release\palinsestra.exe`. Move the **whole** `Release` folder wherever you like, not
   just the `.exe` file, and create a shortcut.

</details>

---

## 🍎 macOS

macOS 12 or later, Apple or Intel processor.

> [!NOTE]
> On macOS 27.3 the app builds with the script, starts and shows real channels. Updating, recordings, VPN and protected channels have
> not been tried there yet. Without the signature of an Apple developer the **keychain** may not be available: in that case the app
> warns you and remembers the credentials only until it is closed.

### With one command

1. Install **Xcode** from the App Store: it is free but very large, and it is the only thing the script cannot do by itself. Open it
   once and accept the licence.
2. Open the **Terminal** (press **⌘ + space bar**, type `terminal`, press **Enter**), copy the command below with the two little
   squares icon, paste it with **⌘ + V** and press **Enter**:

   ```sh
   export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH" &&
   { command -v brew >/dev/null || { sudo -v && NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"; }; } &&
   { [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
   ~/Palinsestra/install/app.sh --update
   ```

   If you already have the folder, `install/app.sh` from there is enough.

3. If anything else is missing, the script sorts it out and carries on: Xcode's licence and components,
   [Homebrew](https://brew.sh/), CocoaPods, Flutter. It asks for no confirmations, and accepts Xcode's licence on your behalf. When it
   needs it, it asks for the Mac's password: nothing shows while you type it, that is normal.

4. ✅ **It worked if** the last line starts with **✓**. You find **Palinsestra** in the Applications folder **of your home folder**
   (`~/Applications`), not in the general one: that way no password is needed. In the Finder: menu **Go › Home**, then
   **Applications**. The first time it may take more than half an hour.

Then go to [First steps](first-steps.md).

<details>
<summary><b>By hand, without the script</b></summary>

1. Install Xcode from the App Store, then in the Terminal complete Xcode and add CocoaPods, with [Homebrew](https://brew.sh/):

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept      # you accept Xcode's licence
   sudo xcodebuild -runFirstLaunch
   brew install cocoapods
   ```

2. Download Flutter 3.50.4: [Apple processors](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_3.50.4-stable.zip)
   or [Intel](https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_3.50.4-stable.zip). Extract it
   into your home folder, so that you have `~/flutter`.
3. From the `Palinsestra` folder:

   ```sh
   export PATH="$HOME/flutter/bin:$PATH"
   (cd app && flutter pub get --enforce-lockfile)
   tools/deps.sh install macos
   (cd app && flutter build macos --release)
   mkdir -p ~/Applications
   cp -R app/build/macos/Build/Products/Release/Palinsestra.app ~/Applications/
   ```

</details>

---

## 🐧 Linux

Tried on Ubuntu 24.04. The script also recognises Debian and its derivatives, Fedora, Arch and openSUSE, where however it has not
been tried yet.

The desktop is up to you: see [Desktops tried](#desktops-tried).

### With one command

Open the terminal (**Ctrl + Alt + T**), paste with **Ctrl + Shift + V** and press **Enter**. On Debian and Ubuntu, as your own user:

```sh
{ command -v git >/dev/null || { $(command -v sudo) apt-get update && $(command -v sudo) apt-get install -y git; }; } &&
{ [ -d ~/Palinsestra ] || git clone https://github.com/KonjikiNoYami1991/Palinsestra.git ~/Palinsestra; } &&
~/Palinsestra/install/app.sh --update
```

On other systems only the first line changes:

| System | First line |
|---|---|
| Fedora | `{ command -v git >/dev/null \|\| sudo dnf install -y git; } &&` |
| Arch | `{ command -v git >/dev/null \|\| sudo pacman -S --needed --noconfirm git; } &&` |
| openSUSE | `{ command -v git >/dev/null \|\| sudo zypper --non-interactive install git; } &&` |

If you already have the folder, `install/app.sh` from there is enough, **without** `sudo`.

If packages are missing, the script shows you the exact command and installs them with `sudo`, which may ask for your password:
nothing shows while you type it, that is normal.

✅ **It worked if** the last line starts with **✓** and you find **Palinsestra** in the applications menu. Then go to
[First steps](first-steps.md).

Keeping the playlists' passwords requires an active keychain: GNOME and KDE already have one (GNOME Keyring, KWallet). With lighter
desktops it may be missing: install GNOME Keyring, or enable the Secret Service integration in KeePassXC. Without it the app works
but forgets the credentials when it closes, and tells you so: it never writes them in clear text.

### Desktops tried

| Desktop | Title bar | “Always on top” and mini player |
|---|---|---|
| GNOME, Budgie | the app's, with channel and programme | yes on X11 · on Wayland you turn them on from the desktop |
| KDE Plasma | the desktop's | yes on X11 · on Wayland you turn them on from the desktop |
| Xfce, MATE, Cinnamon, LXQt (Openbox) | the desktop's | yes |
| labwc (Wayland) | the desktop's | you turn them on from the desktop |
| Sway, i3 | the desktop's | make the window floating |

Tried with their window manager, not with the full desktop. COSMIC and Hyprland should behave like KDE on Wayland and like Sway, but
we have not tried them.

With Wayland no app can put itself above the others: if you choose “Always on top”, Palinsestra tells you how to do it. Usually a
right click on the title bar is enough. The “System” theme follows the desktop's light or dark one.

<details>
<summary><b>By hand, without the script</b></summary>

1. Install the packages needed. On Ubuntu and Debian:

   ```sh
   sudo apt update
   sudo apt install curl git unzip xz-utils clang g++ cmake ninja-build pkg-config \
     libgtk-3-dev libmpv-dev libsecret-1-dev python3 python3-requests
   ```

   (`python3-requests` is only for the WorldLiveTV channels.)

2. Download Flutter 3.50.4 into your folder:

   ```sh
   curl -L https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.4-stable.tar.xz | tar -xJ -C ~
   export PATH="$HOME/flutter/bin:$PATH"
   ```

3. From the `Palinsestra` folder, build and start:

   ```sh
   cd app
   flutter pub get --enforce-lockfile
   flutter build linux --release
   build/linux/x64/release/bundle/palinsestra
   ```

The `bundle` folder is the complete app: you can move it wherever you like, as long as it stays whole.

</details>

---

## 🛡️ The VPN component, by hand

The scripts prepare it by themselves. If you build by hand and want the [app's VPN](using-the-app.md#️-vpn), install
[Go 1.27.5](https://go.dev/dl/) or later, then from the `Palinsestra` folder:

| System | Commands |
|---|---|
| Windows | `cd vpn`, then `go build -trimpath -ldflags "-s -w -H=windowsgui" -o palinsestra-vpn.exe .` |
| macOS, Linux | `cd vpn`, then `go build -trimpath -ldflags "-s -w" -o palinsestra-vpn .` |

Move the file next to the app's program: into the `Release` folder on Windows, into `bundle` on Linux, into
`Palinsestra.app/Contents/MacOS` on a Mac. On a Mac the app then has to be signed again, as
[`install/app.sh`](../../../install/app.sh) does.

---

## 📱 Android, Android TV and iPhone (experimental)

> [!WARNING]
> The **Android** version builds, but nobody has tried it on a real device yet; the **iPhone** one has never been built. Expect some
> hitches.

**On Android you do not have to create anything:** download the file and [install it over the home network](install-on-tv.md), without
USB sticks. There are two versions of the app, with the same functions:

| Device | File |
|---|---|
| Android 10 or newer | [`palinsestra-standard.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-standard.apk) |
| Android 8 and 9, Fire TV with Fire OS 7 | [`palinsestra-legacy.apk`](https://github.com/KonjikiNoYami1991/Palinsestra/releases/latest/download/palinsestra-legacy.apk): uses less memory and a lighter way of showing the video |

Android 7 and earlier are not supported. If the device is updated to Android 10, install the other version over the first: lists and
preferences stay.

The [app's VPN](using-the-app.md#️-vpn) is there on Android (phones, TVs, boxes, Fire TV). On Android you record **only with the app
open and in the foreground**. The [WorldLiveTV](worldlivetv.md) channels work inside the app, without a server: it carries its own
Python, which is why each `.apk` weighs about 64 MB.

<details>
<summary><b>Creating the Android files yourself</b></summary>

1. Install Flutter 3.50.4 as for your system, above, and [Android Studio](https://developer.android.com/studio), which brings
   Android's tools along; then run `flutter doctor --android-licenses`. You also need **Python 3.11** (exactly 3.11: it prepares the
   part of the app that opens the WorldLiveTV channels), **Go** for the VPN, and the Internet while building;
2. from the `Palinsestra` folder:

   ```sh
   tools/android.sh
   ```

   On Windows run it from Git Bash. With `tools/android.sh legacy` you create only the version for old devices;
3. [install on the device](install-on-tv.md) the files in `app/build/apk/`. They are signed with your computer's test key: updates
   must be created on the same computer, otherwise Android asks you to uninstall the app first. If you have a key of your own, point
   to its `key.properties` with `PALINSESTRA_ANDROID_KEY=/path/key.properties tools/android.sh`.

</details>

**iPhone and iPad.** You need a Mac with Xcode: `tools/deps.sh install ios`, then open `app/ios/Runner.xcworkspace`, choose your Apple
ID in **Signing & Capabilities** and run it on the connected phone. There is no download because Apple wants the app to be signed by
Xcode with your Apple ID, and with a free account [the signature expires](https://developer.apple.com/forums/thread/761325) and the
app has to be reinstalled. On iPhone there is no VPN of the app (use the system's), you cannot record, and the WorldLiveTV channels
come only [from the server](worldlivetv.md#with-the-server).

---

## 🔄 Updating

**With the ready-made package**, close Palinsestra and run [the same command](#with-one-command) as for installing: it downloads the latest release. This app has no update of its
own.

**If you built the app, it does everything by itself, without a terminal.** In the bar above the list of channels there is always the **Updates** button (an
arrow pointing down into a tray). When it opens and every 6 hours the app checks by itself: when there is a new version a dot appears
on the button and a notice above the channels.

1. Press **Update**, in the notice or in the window the button opens. The app prepares the new version on this computer: it takes a
   few minutes and meanwhile you can watch. The window says which step it is at (1 of 3: downloads; 2: prepares the tools; 3: builds,
   the longest part) and how many minutes it has been working.
2. When it is ready press **Restart now**: Palinsestra closes and opens again updated, and confirms it with a notice. Or press
   **Later**: it installs itself when you close it.

The same window, which also opens from **Help → Updates…** (on a Mac from the **Palinsestra** menu) and from **Settings → Updates**,
shows the **installed version**, the new one with the list of changes, the time of the last check and **Check now**. That is also
where you turn the automatic check off.

If something does not work out, the previous version stays: the app says why in plain words and shows the command to use if it really
will not have it. It works if you installed with the script from a copy downloaded with Git, as the commands on this page do.

> [!NOTE]
> If you installed Palinsestra before 31 December 2026, update once more with the command: from then on the app takes care of it. So
> far tried only on Linux.

**The built app, with the command.** Close Palinsestra and paste the same installation command again. Or, from its folder:

| System | Command |
|---|---|
| macOS, Linux | `install/app.sh --update` |
| Windows | `powershell -ExecutionPolicy Bypass -File install\app.ps1 -Update` |

The tools already downloaded are reused; playlists, favourites and settings stay. By hand: `git pull`, then the build commands again.

**If you had downloaded the ZIP**, the first time the same command creates a copy that can be updated, `Palinsestra` in your home
folder. From then on use that one: the folder of the ZIP can be deleted.

**On Android** the app does not update itself: download the new file and [install it over the old one](install-on-tv.md).

## 🗑️ Uninstalling

The ready-made package: [the commands are here](#with-one-command). The app you built, from the `Palinsestra` folder:

| System | Command |
|---|---|
| Windows | `powershell -ExecutionPolicy Bypass -File install\app.ps1 -Uninstall` |
| macOS, Linux | `install/app.sh --uninstall` |

**Your data stay**, so you can reinstall without starting over. If you want to delete those too, remove the
[data folder](using-the-app.md#-where-is-my-data) yourself.

### Getting the space back

Only if you built the app. After the installation you can delete the tools; they will be downloaded again at the next update.

| System | Flutter and Go downloaded by the script | Build files |
|---|---|---|
| Windows | `%LOCALAPPDATA%\palinsestra-build` | `app\build` |
| macOS, Linux | `~/.cache/palinsestra-build` | `app/build` |

---

**Next:** [First steps →](first-steps.md)
