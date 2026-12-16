/// Which app this build is. One codebase makes both Sable Markdown Writer and Sable Lightweight, the plain
/// Markdown editor. Sable Lightweight is built with `-DSABLE_LIGHT` (see scripts/build-light.sh). It opens and edits Markdown files
/// and leaves out the writing desk, Fiction Projects, and the story tools.
enum Edition {
    #if SABLE_LIGHT
    static let isLight = true
    #else
    static let isLight = false
    #endif

    /// What the app calls itself in Settings and other in-app text.
    static let name = isLight ? "Sable Lightweight" : "Sable"
    /// The app's whole name, as Finder shows it.
    static let fullName = isLight ? "Sable Lightweight" : "Sable Markdown Writer"
}
