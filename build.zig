const std = @import("std");

const QtVersion = struct {
    version: []const u8 = "5.15.2",
    macos_url: []const u8 = "https://download.qt.io/online/qtsdkrepository/mac_x64/desktop/qt5_5152/qt.qt5.5152.clang_64/5.15.2-0-202011130602qtbase-MacOS-MacOS_10_13-Clang-MacOS-MacOS_10_13-X86_64.7z",
    macos_hash: []const u8 = "2ddf991d70e8c7e0a26542e311f9e29fd6ad924f21a5767b6c9e0c8d0f7c1d5e",
    linux_url: []const u8 = "https://download.qt.io/online/qtsdkrepository/linux_x64/desktop/qt5_5152/qt.qt5.5152.gcc_64/5.15.2-0-202011130601qtbase-Linux-RHEL_7_6-GCC-Linux-RHEL_7_6-X86_64.7z",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    _ = b.standardOptimizeOption(.{});

    const portable = b.option(bool, "portable", "Build in portable mode") orelse true;
    const make_parallel = b.option(u32, "make_parallel", "Number of parallel make jobs") orelse 1;
    const use_system_qt = b.option(bool, "use_system_qt", "Use system Qt instead of downloading") orelse false;

    const build_step = b.step("build", "Build sioyek using appropriate build system for platform");
    const t = target.result;

    switch (t.os.tag) {
        .macos => {
            buildMac(b, build_step, portable, make_parallel, use_system_qt);
        },
        .linux => {
            buildLinux(b, build_step);
        },
        .windows => {
            buildWindows(b, build_step, portable);
        },
        else => {
            std.debug.print("Unsupported platform: {s}\n", .{@tagName(t.os.tag)});
            return;
        },
    }

    b.default_step.dependOn(build_step);

    const run_step = b.step("run", "Run sioyek");
    const run_cmd = createRunCommand(b, t);
    run_cmd.step.dependOn(build_step);

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    run_step.dependOn(&run_cmd.step);

    const clean_step = b.step("clean", "Clean build artifacts");
    const clean_cmd = b.addSystemCommand(&.{ "sh", "-c", "rm -rf build zig-out zig-cache .qmake.stash Makefile sioyek sioyek.app *.o moc_* qrc_* ui_*" });
    clean_step.dependOn(&clean_cmd.step);
}

fn buildMac(b: *std.Build, build_step: *std.Build.Step, portable: bool, make_parallel: u32, use_system_qt: bool) void {
    const make_jobs = b.fmt("-j{d}", .{make_parallel});
    const make_cmd = b.fmt("cd mupdf && make {s} USE_SYSTEM_ZLIB=yes", .{make_jobs});
    const mupdf_step = b.addSystemCommand(&.{ "sh", "-c", make_cmd });

    const qt_setup = if (use_system_qt) setupSystemQt(b) else setupCachedQt(b);

    const qmake_cmd = if (portable)
        b.fmt("{s}qmake pdf_viewer_build_config.pro", .{qt_setup.path_export})
    else
        b.fmt("{s}qmake CONFIG+=non_portable pdf_viewer_build_config.pro", .{qt_setup.path_export});

    const qmake_step = b.addSystemCommand(&.{ "sh", "-c", qmake_cmd });
    qmake_step.step.dependOn(&mupdf_step.step);
    if (qt_setup.setup_step) |setup| {
        qmake_step.step.dependOn(setup);
    }

    const make_arg = b.fmt("-j{d}", .{make_parallel});
    const make_step = b.addSystemCommand(&.{ "make", make_arg });
    make_step.step.dependOn(&qmake_step.step);

    const prepare_build_dir = b.addSystemCommand(&.{
        "sh", "-c",
        \\rm -rf build 2>/dev/null || true
        \\mkdir -p build
    });
    prepare_build_dir.step.dependOn(&make_step.step);

    const copy_app = b.addSystemCommand(&.{ "sh", "-c", "mv sioyek.app build/" });
    copy_app.step.dependOn(&prepare_build_dir.step);

    const install_resources = b.addSystemCommand(&.{
        "sh", "-c",
        \\cp -r pdf_viewer/shaders build/sioyek.app/Contents/MacOS/shaders
        \\cp pdf_viewer/prefs.config build/sioyek.app/Contents/MacOS/prefs.config
        \\cp pdf_viewer/prefs_user.config build/sioyek.app/Contents/MacOS/prefs_user.config
        \\cp pdf_viewer/keys.config build/sioyek.app/Contents/MacOS/keys.config
        \\cp pdf_viewer/keys_user.config build/sioyek.app/Contents/MacOS/keys_user.config
        \\cp tutorial.pdf build/sioyek.app/Contents/MacOS/tutorial.pdf
    });
    install_resources.step.dependOn(&copy_app.step);

    const macdeployqt_cmd = b.fmt("{s}macdeployqt build/sioyek.app", .{qt_setup.path_export});
    const macdeployqt_step = b.addSystemCommand(&.{ "sh", "-c", macdeployqt_cmd });
    macdeployqt_step.step.dependOn(&install_resources.step);

    build_step.dependOn(&macdeployqt_step.step);
}

const QtSetup = struct {
    path_export: []const u8,
    setup_step: ?*std.Build.Step,
};

fn setupSystemQt(_: *std.Build) QtSetup {
    return .{
        .path_export =
        \\export PATH="/opt/homebrew/opt/qt@5/bin:/usr/local/opt/qt@5/bin:/opt/homebrew/opt/qt@6/bin:/usr/local/opt/qt@6/bin:$PATH"
        \\
        ,
        .setup_step = null,
    };
}

fn setupCachedQt(b: *std.Build) QtSetup {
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

fn buildLinux(b: *std.Build, build_step: *std.Build.Step) void {
    const mupdf_step = b.addSystemCommand(&.{ "sh", "-c", "cd mupdf && make USE_SYSTEM_HARFBUZZ=yes" });

    const find_qmake = b.addSystemCommand(&.{
        "sh", "-c",
        \\if [ -f "/usr/bin/qmake-qt5" ]; then
        \\    echo "/usr/bin/qmake-qt5"
        \\elif [ -f "/usr/bin/qmake" ]; then
        \\    echo "/usr/bin/qmake"
        \\else
        \\    echo "qmake"
        \\fi
    });
    find_qmake.step.dependOn(&mupdf_step.step);

    const qmake_step = b.addSystemCommand(&.{ "sh", "-c", "$(cat) CONFIG+=linux_app_image pdf_viewer_build_config.pro" });
    qmake_step.step.dependOn(&find_qmake.step);

    const make_step = b.addSystemCommand(&.{"make"});
    make_step.step.dependOn(&qmake_step.step);

    const prepare_build = b.addSystemCommand(&.{
        "sh", "-c",
        \\rm -rf build 2>/dev/null || true
        \\mkdir -p build
        \\mv sioyek build/sioyek
    });
    prepare_build.step.dependOn(&make_step.step);

    const install_resources = b.addSystemCommand(&.{
        "sh", "-c",
        \\cp pdf_viewer/prefs.config build/prefs.config
        \\cp pdf_viewer/prefs_user.config build/prefs_user.config
        \\cp pdf_viewer/keys.config build/keys.config
        \\cp pdf_viewer/keys_user.config build/keys_user.config
        \\cp -r pdf_viewer/shaders build/shaders
        \\cp tutorial.pdf build/tutorial.pdf
    });
    install_resources.step.dependOn(&prepare_build.step);

    build_step.dependOn(&install_resources.step);
}

fn buildWindows(b: *std.Build, build_step: *std.Build.Step, portable: bool) void {
    const mupdf_step = b.addSystemCommand(&.{ "cmd", "/c", "cd mupdf\\platform\\win32 && msbuild mupdf.sln /property:Configuration=Release" });

    const zlib_step = b.addSystemCommand(&.{ "cmd", "/c", "cd zlib && nmake -f win32/makefile.msc" });
    zlib_step.step.dependOn(&mupdf_step.step);

    const qmake_step = if (portable)
        b.addSystemCommand(&.{ "qmake", "-tp", "vc", "pdf_viewer_build_config.pro" })
    else
        b.addSystemCommand(&.{ "qmake", "-tp", "vc", "DEFINES+=NON_PORTABLE", "pdf_viewer_build_config.pro" });

    qmake_step.step.dependOn(&zlib_step.step);

    const msbuild_step = b.addSystemCommand(&.{ "msbuild", "-maxcpucount", "sioyek.vcxproj", "/property:Configuration=Release" });
    msbuild_step.step.dependOn(&qmake_step.step);

    const prepare_build = b.addSystemCommand(&.{
        "cmd", "/c",
        \\rmdir /S /Q sioyek-release-windows 2>nul
        \\mkdir sioyek-release-windows
        \\copy release\sioyek.exe sioyek-release-windows\sioyek.exe
        \\copy pdf_viewer\keys.config sioyek-release-windows\keys.config
        \\copy pdf_viewer\prefs.config sioyek-release-windows\prefs.config
        \\xcopy /E /I pdf_viewer\shaders sioyek-release-windows\shaders\
        \\copy tutorial.pdf sioyek-release-windows\tutorial.pdf
    });
    prepare_build.step.dependOn(&msbuild_step.step);

    const windeployqt_step = b.addSystemCommand(&.{ "windeployqt", "sioyek-release-windows\\sioyek.exe" });
    windeployqt_step.step.dependOn(&prepare_build.step);

    if (portable) {
        const copy_user_configs = b.addSystemCommand(&.{
            "cmd", "/c",
            \\copy pdf_viewer\keys_user.config sioyek-release-windows\keys_user.config
            \\copy pdf_viewer\prefs_user.config sioyek-release-windows\prefs_user.config
        });
        copy_user_configs.step.dependOn(&windeployqt_step.step);
        build_step.dependOn(&copy_user_configs.step);
    } else {
        build_step.dependOn(&windeployqt_step.step);
    }
}

fn createRunCommand(b: *std.Build, target: std.Target) *std.Build.Step.Run {
    switch (target.os.tag) {
        .macos => {
            return b.addSystemCommand(&.{ "open", "build/sioyek.app" });
        },
        .linux => {
            return b.addSystemCommand(&.{"./build/sioyek"});
        },
        .windows => {
            return b.addSystemCommand(&.{"sioyek-release-windows\\sioyek.exe"});
        },
        else => unreachable,
    }
}
