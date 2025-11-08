const std = @import("std");
const qt = @import("build_qt.zig");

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
    const clean_cmd = b.addSystemCommand(&.{ "sh", "-c", "rm -rf build zig-out .qmake.stash Makefile sioyek sioyek.app *.o moc_* qrc_* ui_*" });
    clean_step.dependOn(&clean_cmd.step);
}

fn buildMac(b: *std.Build, build_step: *std.Build.Step, portable: bool, make_parallel: u32, use_system_qt: bool) void {
    const make_jobs = b.fmt("-j{d}", .{make_parallel});
    const make_cmd = b.fmt("cd mupdf && make {s} USE_SYSTEM_ZLIB=yes", .{make_jobs});
    const mupdf_step = b.addSystemCommand(&.{ "sh", "-c", make_cmd });

    const qt_setup = if (use_system_qt) qt.setupSystemQt(b) else qt.setupCachedQt(b);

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
