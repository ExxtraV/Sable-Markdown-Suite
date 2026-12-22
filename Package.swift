// swift-tools-version: 6.0
import PackageDescription

#if os(Windows)
// The Windows experiment: the platform-neutral core, its tests, and a bare editor window. The Mac app, and Sparkle
// with it, aren't built here. See docs/windows-spike.md.
var windowsTargets: [Target] = [
    .target(name: "QuillCore"),
    .testTarget(name: "QuillCoreTests", dependencies: ["QuillCore"]),
    // The editor test: a bare window over Win32's RichEdit, with QuillCore doing the Markdown.
    .target(name: "CSableWin", path: "Windows/CSableWin", linkerSettings: [
        .linkedLibrary("user32"), .linkedLibrary("gdi32"), .linkedLibrary("ole32"), .linkedLibrary("oleaut32"),
        .linkedLibrary("comdlg32"), .linkedLibrary("comctl32"), .linkedLibrary("dwmapi"), .linkedLibrary("uxtheme"), .linkedLibrary("shell32"), .linkedLibrary("uuid")
    ]),
    .executableTarget(name: "SableWin", dependencies: ["CSableWin", "QuillCore"], path: "Windows/SableWin",
        // A window, not a console program.
        linkerSettings: [.unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"])])
]
// The app's Foundation-only logic, built only when the experiment asks for it, so QuillCore's build and tests stay
// independent of whether this compiles yet. ScrivenerImport is left out: it needs ScrivenerReader, which reads RTF with
// AppKit.
if Context.environment["SABLE_WINDOWS_LOGIC"] != nil {
    windowsTargets.append(.target(name: "QuillLogic", dependencies: ["QuillCore"], path: "Sources/Quill", sources: [
        "BugReport.swift", "DefaultAppStatus.swift", "DeskQuieting.swift", "Edition.swift", "ExportLayout.swift",
        "FictionProject.swift", "MarkdownFileTypes.swift", "ProjectSearch.swift", "RecentFiles.swift", "Revisions.swift",
        "SafeFile.swift", "SampleProject.swift", "StoryTimeline.swift", "WritingGoal.swift",
        "WritingHistory.swift", "ZoomSteps.swift"
    ]))
}
let package = Package(
    name: "Quill",
    products: [.library(name: "QuillCore", targets: ["QuillCore"])],
    targets: windowsTargets
)
#else
let package = Package(
    name: "Quill",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Quill", targets: ["Quill"])],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")],
    targets: [
        .target(name: "QuillCore"),
        .executableTarget(name: "Quill", dependencies: ["QuillCore", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
        .testTarget(name: "QuillCoreTests", dependencies: ["QuillCore"])
    ]
)
#endif
