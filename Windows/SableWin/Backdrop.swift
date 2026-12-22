import CSableWin
import Foundation
import QuillCore

/// What is behind the words: the shading that darkens a dark theme's page toward its edges, and the haze and drifting
/// lights of Arcane, Starfall, and Cosmic. The themes and the depth of the shading are QuillCore's, as on the Mac.
enum Backdrop {
    /// The color along the top of the page, which the menu bar takes on so the two meet without a seam.
    static func chrome(_ settings: Settings) -> UInt32 {
        let theme = ThemePalette.named(settings.theme)
        guard settings.edges, let edge = theme.edgeColor else { return Editor.color(theme.paperColor) }
        return Editor.color(edge.over(theme.paperColor, alpha: ThemePalette.edgeOpacity(strength: strength(settings)).vertical))
    }

    private static func strength(_ settings: Settings) -> Double { Double(settings.edgeStrength) / 100 }

    static func show(_ settings: Settings) {
        let theme = ThemePalette.named(settings.theme)
        let shaded = settings.edges && theme.edgeColor != nil
        let edges = shaded ? ThemePalette.edgeOpacity(strength: strength(settings)) : (vertical: 0, horizontal: 0)
        let clouds = settings.lights ? (theme.hazeRGBs ?? []).map(Editor.color) : []
        let motes = settings.lights && theme.particles ? (theme.particleRGBs ?? [theme.inkColor]).map(Editor.color) : []
        clouds.withUnsafeBufferPointer { clouds in
            motes.withUnsafeBufferPointer { motes in
                var look = SableBackdrop()
                look.paper = Editor.color(theme.paperColor)
                look.edge = Editor.color(theme.edgeColor ?? theme.paperColor)
                look.chrome = chrome(settings)
                look.vertical = Float(edges.vertical)
                look.horizontal = Float(edges.horizontal)
                look.cloud_colors = clouds.baseAddress
                look.cloud_color_count = Int32(clouds.count)
                look.cloud_opacity = Float(theme.hazeOpacity)
                look.mote_colors = motes.baseAddress
                look.mote_color_count = Int32(motes.count)
                look.mote_count = motes.isEmpty ? 0 : Int32(theme.particleCount)
                look.drift = Float(theme.particleDrift)
                look.soft = theme.particleBokeh ? 1 : 0
                sable_set_backdrop(&look)
            }
        }
    }
}
