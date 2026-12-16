/// Which app this build is. One codebase makes both Sable Markdown Writer and the lightweight Markdown editor.
/// The lightweight editor is built with `-DSABLE_LIGHT` (see scripts/build-light.sh). It opens and edits Markdown files
/// and leaves out the writing desk, Fiction Projects, and the story tools.
enum Edition {
    #if SABLE_LIGHT
    static let isLight = true
    #else
    static let isLight = false
    #endif
}
