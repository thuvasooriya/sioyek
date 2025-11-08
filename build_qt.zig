const std = @import("std");

pub const QtVersion = struct {
    version: []const u8 = "5.15.2",
    macos_url: []const u8 = "https://download.qt.io/online/qtsdkrepository/mac_x64/desktop/qt5_5152/qt.qt5.5152.clang_64/5.15.2-0-202011130602qtbase-MacOS-MacOS_10_13-Clang-MacOS-MacOS_10_13-X86_64.7z",
    macos_hash: []const u8 = "2ddf991d70e8c7e0a26542e311f9e29fd6ad924f21a5767b6c9e0c8d0f7c1d5e",
    linux_url: []const u8 = "https://download.qt.io/online/qtsdkrepository/linux_x64/desktop/qt5_5152/qt.qt5.5152.gcc_64/5.15.2-0-202011130601qtbase-Linux-RHEL_7_6-GCC-Linux-RHEL_7_6-X86_64.7z",
};

pub const QtSetup = struct {
    path_export: []const u8,
    setup_step: ?*std.Build.Step,
};

pub fn setupSystemQt(_: *std.Build) QtSetup {
    return .{
        .path_export =
        \\export PATH="/opt/homebrew/opt/qt@5/bin:/usr/local/opt/qt@5/bin:/opt/homebrew/opt/qt@6/bin:/usr/local/opt/qt@6/bin:$PATH"
        \\
        ,
        .setup_step = null,
    };
}

pub fn setupCachedQt(b: *std.Build) QtSetup {
    const cache_dir = b.cache_root.path orelse ".zig-cache";
    const qt_dir = b.fmt("{s}/qt", .{cache_dir});

    const check_qt = b.addSystemCommand(&.{
        "sh", "-c",
        b.fmt(
            \\if [ -f "{s}/bin/qmake" ]; then
            \\    echo "Qt already cached at {s}"
            \\    exit 0
            \\fi
            \\
            \\echo "Setting up Qt in zig cache..."
            \\mkdir -p "{s}"
            \\
            \\if command -v aqt >/dev/null 2>&1; then
            \\    echo "Using aqt to download Qt 5.15.2..."
            \\    aqt install-qt mac desktop 5.15.2 clang_64 -O "{s}"
            \\    mv "{s}/5.15.2/clang_64"/* "{s}/" 2>/dev/null || true
            \\    rm -rf "{s}/5.15.2" 2>/dev/null || true
            \\elif command -v brew >/dev/null 2>&1; then
            \\    echo "aqt not found, symlinking system Qt from homebrew..."
            \\    echo "For automatic Qt download, install: pip3 install aqtinstall"
            \\    if [ -d "/opt/homebrew/opt/qt@5" ]; then
            \\        ln -sf "/opt/homebrew/opt/qt@5"/* "{s}/" 2>/dev/null || true
            \\    elif [ -d "/usr/local/opt/qt@5" ]; then
            \\        ln -sf "/usr/local/opt/qt@5"/* "{s}/" 2>/dev/null || true
            \\    else
            \\        echo "ERROR: Qt not found. Install one of:"
            \\        echo "  1. pip3 install aqtinstall (recommended - auto-downloads Qt)"
            \\        echo "  2. brew install qt@5"
            \\        echo "  3. Or use: zig build -Duse_system_qt=true"
            \\        exit 1
            \\    fi
            \\else
            \\    echo "ERROR: Neither aqt nor homebrew found."
            \\    echo "Install one of:"
            \\    echo "  - pip3 install aqtinstall (recommended)"
            \\    echo "  - homebrew: https://brew.sh"
            \\    exit 1
            \\fi
        , .{ qt_dir, qt_dir, qt_dir, qt_dir, qt_dir, qt_dir, qt_dir, qt_dir, qt_dir }),
    });

    return .{
        .path_export = b.fmt("export PATH=\"{s}/bin:$PATH\"\n", .{qt_dir}),
        .setup_step = &check_qt.step,
    };
}
