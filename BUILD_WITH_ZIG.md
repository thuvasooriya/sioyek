# Building Sioyek with Zig

This project uses Zig 0.15.2 build system as a unified interface to build Sioyek across different platforms.

## Prerequisites

### All Platforms
- Zig 0.15.2 or later
- Git (for submodules)

### macOS

**Option 1: Automatic Qt download (recommended)**
```bash
pip3 install aqtinstall
```

**Option 2: System Qt via Homebrew**
```bash
brew install qt@5 little-cms2 pkg-config harfbuzz
```

The build system will automatically:
- Download Qt 5.15.2 to `.zig-cache/qt/` if `aqt` is available
- Fallback to symlinking system Qt from homebrew if `aqt` is not found
- Use system Qt from PATH if `-Duse_system_qt=true` is specified

### Linux
```bash
# debian/ubuntu
sudo apt install qt5-qmake qtbase5-dev libqt5opengl5-dev libharfbuzz-dev \
  libfreetype6-dev libjbig2dec0-dev libjpeg-dev libmujs-dev libopenjp2-7-dev

# arch
sudo pacman -S qt5-base harfbuzz freetype2 jbig2dec libjpeg-turbo mujs openjpeg2
```

### Windows
- Visual Studio 2019 or later
- Qt 5 or Qt 6 (install from qt.io)
- Add Qt bin directory to PATH

## Building

### Quick Start

1. Initialize submodules:
```bash
git submodule update --init --recursive
```

2. Build with Zig:
```bash
zig build
```

3. Run:
```bash
zig build run
```

### Build Options

- `-Dportable` - Build in portable mode (default: true)
- `-Dmake_parallel=N` - Number of parallel make jobs for mupdf (default: 1)
- `-Duse_system_qt=true` - Use system Qt from PATH instead of auto-download/cache

Examples:
```bash
# standard build (uses cached Qt)
zig build

# use system Qt from PATH
zig build -Duse_system_qt=true

# non-portable build
zig build -Dportable=false

# faster mupdf compilation
zig build -Dmake_parallel=4
```

### Platform-Specific Details

#### macOS
Builds a standalone macOS application bundle at `build/sioyek.app` (~87MB) and a distributable DMG at `build/sioyek.dmg` (~51MB).

The app bundle includes all Qt frameworks and is fully portable (no Qt installation required on target machines).

```bash
zig build
open build/sioyek.app
```

Or use the run step:
```bash
zig build run
```

To create a DMG for distribution:
```bash
zig build
macdeployqt build/sioyek.app -dmg
```

#### Linux
Builds an AppImage-compatible binary at `build/sioyek`.

```bash
zig build
./build/sioyek
```

#### Windows
Creates a release directory at `sioyek-release-windows/` with all dependencies.

```cmd
zig build
sioyek-release-windows\sioyek.exe
```

## Build System Architecture

The build.zig acts as a wrapper around the existing qmake-based build system. This approach was chosen because:

1. Qt requires moc (Meta-Object Compiler) preprocessing
2. Qt's build integration is deeply tied to qmake/cmake
3. MuPDF has its own complex build system

The Zig build system orchestrates these existing tools while providing:
- Unified cross-platform interface (`zig build`)
- Consistent options across platforms
- Proper dependency tracking
- Clean build artifacts management

## Cleaning

To clean all build artifacts:
```bash
zig build clean
```

## Troubleshooting

### Qt not found

The build system automatically manages Qt on macOS:

**Option 1: Install aqtinstall (recommended)**
```bash
pip3 install aqtinstall
zig build  # will auto-download Qt 5.15.2 to .zig-cache/qt/
```

**Option 2: Use system Qt**
```bash
brew install qt@5
zig build  # will symlink homebrew Qt to .zig-cache/qt/
```

**Option 3: Manual PATH setup**
```bash
export PATH="/opt/homebrew/opt/qt@5/bin:$PATH"
zig build -Duse_system_qt=true
```

### Clear Qt cache

If you want to re-download Qt or switch methods:
```bash
rm -rf .zig-cache/qt
zig build clean
zig build
```

### MuPDF build fails
Try building MuPDF manually first:
```bash
cd mupdf
make
cd ..
```

### Linux: qmake not found
Install qt5-qmake or qt6-qmake package for your distribution.

## Development

The original build scripts are preserved:
- `build_mac.sh` - macOS build script
- `build_linux.sh` - Linux build script
- `build_windows.bat` - Windows build script

You can still use these directly if needed, but `zig build` is the recommended method.
