import SwiftUI
import AppKit
import QuillCore

struct WritingStyleControls: View {
    @AppStorage("fontFamily") private var family = "Charter"
    @AppStorage("fontSize") private var size = 19.0
    @AppStorage("pageWidth") private var width = 680.0
    @AppStorage("lineSpacing") private var spacing = 0.28
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("writingTheme") private var theme = "graphite"
    @AppStorage("pinchToZoom") private var pinch = true
    @AppStorage("customFont") private var customFont = false
    @AppStorage("focusStyle") private var focusStyle = "gradient"
    @AppStorage("typewriterMode") private var typewriterMode = "room"
    @AppStorage("sceneTagsPlacement") private var sceneTagsPlacement = "bottom"
    @AppStorage("sceneTagsFade") private var sceneTagsFade = true
    @AppStorage("sceneTagsColor") private var sceneTagsColor = true
    @AppStorage("dimMarkers") private var dimMarkers = true
    @AppStorage("edgeShading") private var edgeShading = true
    @AppStorage("edgeStrength") private var edgeStrength = 0.65
    @AppStorage("themeParticles") private var arcaneParticles = true
    @AppStorage("themeParticles-starfall") private var starfallParticles = true
    @AppStorage("themeParticles-cosmic") private var cosmicParticles = true
    @AppStorage("themeParticles-fireplace") private var fireplaceParticles = true
    @AppStorage("notebookMode") private var notebook = false
    @AppStorage("smartTypography") private var smartTypography = false
    /// Scene tags belong to Fiction Projects, so the lightweight editor leaves them out.
    var showsSceneTags = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    /// A slider with its number beside it. VoiceOver hears the name and the spoken value, not the loose number.
    private func valueSlider(_ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double, name: String, label: String, spoken: String) -> some View {
        HStack {
            Slider(value: value, in: range, step: step).accessibilityLabel(name).accessibilityValue(spoken)
            Text(label).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing).accessibilityHidden(true)
        }
    }
    /// The chosen theme's own particles switch.
    private var particlesBinding: Binding<Bool> {
        switch WritingTheme.named(theme).particlesSetting {
        case "themeParticles": return $arcaneParticles
        case "themeParticles-cosmic": return $cosmicParticles
        case "themeParticles-fireplace": return $fireplaceParticles
        default: return $starfallParticles
        }
    }
    private let presets = [("Everyday", "Georgia"), ("Literary", "Charter"), ("Classic", "Baskerville"), ("Science fiction", "Menlo"), ("Manuscript", "Courier New"), ("Handwritten", "Bradley Hand")]
    private let families = NSFontManager.shared.availableFontFamilies.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

    var body: some View {
        Group {
            Section("Theme") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(WritingTheme.all) { item in
                        ThemeSwatch(theme: item, selected: theme == item.id) { theme = item.id }
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Themes")
                Toggle("Darken toward the edges (dark themes)", isOn: $edgeShading)
                if WritingTheme.named(theme).particles {
                    Toggle(WritingTheme.named(theme).effectsLabel, isOn: particlesBinding)
                }
                LabeledContent("Edge darkness") {
                    HStack {
                        Slider(value: $edgeStrength, in: ThemePalette.edgeStrengthRange)
                            .accessibilityLabel("Edge darkness").accessibilityValue("\(Int(edgeStrength * 100)) percent")
                        Text("\(Int(edgeStrength * 100))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing).accessibilityHidden(true)
                    }
                }.disabled(!edgeShading)
                Text("The page is lightest around your text and shades toward the edges, behind the words, so the eye settles on them. Light themes have no shading.")
                    .font(.caption).foregroundStyle(.secondary)
                if reduceTransparency || contrast == .increased {
                    Text("Increase Contrast or Reduce Transparency is on in System Settings, so the page stays flat: no shading and no drifting particles. Your choices here come back when you turn it off.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Typeface") {
                Picker("Writing font", selection: Binding(get: {
                    customFont || !presets.contains(where: { $0.1 == family }) ? "custom" : family
                }, set: { value in
                    customFont = value == "custom"
                    if !customFont { family = value }
                })) {
                    ForEach(presets, id: \.1) { preset in Text("\(preset.0) · \(preset.1)").tag(preset.1) }
                    Text("Choose any font…").tag("custom")
                }
                if customFont || !presets.contains(where: { $0.1 == family }) {
                    Picker("Custom font", selection: $family) {
                        ForEach(families, id: \.self) { name in Text(name).tag(name) }
                    }
                }
                LabeledContent("Size") { valueSlider($size, 14...30, step: 1, name: "Font size", label: "\(Int(size)) pt", spoken: "\(Int(size)) points") }
                LabeledContent("Page width") { valueSlider($width, 480...880, step: 20, name: "Page width", label: "\(Int(width))", spoken: "\(Int(width)) points") }
                LabeledContent("Line spacing") { valueSlider($spacing, 0.1...0.65, step: 0.05, name: "Line spacing", label: String(format: "%.2f", spacing), spoken: String(format: "%.2f", spacing)) }
                let active = WritingTheme.named(theme)
                Text("The story begins with a door.")
                    .font(.custom(family, size: size))
                    .foregroundStyle(Color(nsColor: active.foreground))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(nsColor: active.background), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
                    .accessibilityLabel("Preview in your font and theme: The story begins with a door.")
            }
            Section("Notebook") {
                Toggle("Ruled notebook lines", isOn: $notebook)
                Text("Lines and a margin on any theme, with your words resting on them. Line spacing sets how far apart they are. For a handwritten page, choose the Handwritten font above. The lines are never saved in your file or exported.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Scrolling & focus") {
                Picker("Scrolling", selection: $typewriterMode) {
                    Text("Standard").tag("off")
                    Text("Room to scroll past the end").tag("room")
                    Text("Keep the line I’m writing centered").tag("center")
                }
                Picker("Paragraph focus", selection: $focusStyle) {
                    Text("Fade gradually").tag("gradient")
                    Text("Dim evenly").tag("uniform")
                }
                Toggle("Pinch to zoom", isOn: $pinch)
                Text("Zoom: ⌘+ / ⌘− · Reset: ⌘0 · Move the pointer to the top edge for controls.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Markdown") {
                Toggle("Dim Markdown symbols (stars, hashes, brackets)", isOn: $dimMarkers)
                Toggle("Curly quotes, em dashes, and ellipses as I type", isOn: $smartTypography)
                Text("Curly quotes turn \" into “ ” and ' into ‘ ’, -- into —, and ... into …. Never inside code, links, or the block at the top of a file. Your Markdown stays plain text.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if showsSceneTags {
                Section("Scene tags") {
                    Picker("Scene tags", selection: $sceneTagsPlacement) {
                        Text("Bottom").tag("bottom")
                        Text("Top left").tag("topLeading")
                        Text("Top right").tag("topTrailing")
                        Text("Bottom left").tag("bottomLeading")
                        Text("Bottom right").tag("bottomTrailing")
                        Text("Off").tag("off")
                    }
                    Toggle("Fade scene tags while typing", isOn: $sceneTagsFade).disabled(sceneTagsPlacement == "off")
                    Toggle("Color-code scene tags", isOn: $sceneTagsColor).disabled(sceneTagsPlacement == "off")
                }
            }
            Section {
                Button("Reset writing style") { family = "Charter"; customFont = false; size = 19; width = 680; spacing = 0.28; notebook = false; appearance = "dark"; theme = "graphite"; WritingZoom.set(1) }
            }
        }
    }
}

/// A theme shown as a small page: its paper, its ink, and its name.
struct ThemeSwatch: View {
    let theme: WritingTheme
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Color(nsColor: theme.background)
                    if let haze = theme.haze { NebulaHaze(colors: haze, opacity: theme.hazeOpacity, animated: false) }
                    if let edge = theme.edgeColor { VignetteOverlay(color: edge, strength: 0.65) }
                    if let glow = theme.glow { HearthGlow(color: glow, opacity: theme.glowOpacity) }
                    Text("Aa").font(.system(size: 20, weight: .medium, design: .serif)).foregroundStyle(Color(nsColor: theme.foreground))
                }
                .frame(height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: selected ? 2.5 : 0.5))
                Text(theme.name).font(.caption).foregroundStyle(selected ? Color.primary : Color.secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityValue(theme.dark ? "Dark theme" : "Light theme")
        .accessibilityHint("Uses this theme for your writing page")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct OutlineControls: View {
    /// Whether the outline has a tab to name. Inside a Fiction Project it sits under the open chapter instead.
    var names = true
    @AppStorage("outlineTitle") private var title = "Outline"
    @AppStorage("outlineLevel") private var level = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(names ? "Your outline" : "Headings under the open chapter").font(.headline).accessibilitySectionHeading()
            if names {
                TextField("Section name", text: $title).textFieldStyle(.roundedBorder)
                HStack {
                    ForEach(["Chapters", "Episodes", "Scenes", "Outline"], id: \.self) { name in
                        Button(name) { title = name }.font(.caption).accessibilityHint("Names this section \(name)")
                    }
                }
            }
            Picker("Show", selection: $level) {
                Text("All heading levels").tag(0)
                ForEach(1...6, id: \.self) { value in Text("Level \(value) headings only").tag(value) }
            }
            Text((names ? "Use any name you like. " : "") + "This changes the sidebar, not your Markdown headings. Applies across documents.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width: 370)
    }
}

struct SentenceOptions: View {
    @AppStorage("writingTheme") private var themeName = "graphite"
    @AppStorage("syntaxClasses") private var enabled = 0
    @AppStorage("wordColorVersion") private var colorVersion = 0
    @AppStorage("nameHighlights") private var nameHighlights = true
    @AppStorage("nameStyle") private var nameStyle = "shimmer"
    @AppStorage("nameCharacters") private var nameCharacters = true
    @AppStorage("nameLocations") private var nameLocations = true
    @AppStorage("nameLore") private var nameLore = true
    @AppStorage("nameShimmerStrength") private var shimmerStrength = 0.6
    @AppStorage("nameShimmerSpeed") private var shimmerSpeed = 1.0
    /// Name highlighting is for Fiction Projects, so the lightweight editor leaves it out.
    var showsNames = true
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sentence structure").font(.headline).accessibilitySectionHeading()
            ForEach(WordClass.allCases, id: \.rawValue) { kind in
                HStack {
                    Toggle(isOn: Binding(get: { enabled & kind.rawValue != 0 }, set: { if $0 { enabled |= kind.rawValue } else { enabled &= ~kind.rawValue } })) {
                        Text(kind.label)
                    }
                    Spacer(minLength: 12)
                    ColorPicker(kind.label + " color", selection: colorBinding(for: kind), supportsOpacity: false).labelsHidden()
                }
            }
            HStack {
                Button("Clear colors") { enabled = 0 }
                Button("Reset to default colors") {
                    for kind in WordClass.allCases { UserDefaults.standard.removeObject(forKey: "wordColor.\(kind.rawValue)") }
                    colorVersion += 1
                }
            }
            Text("Defaults are soft pastel tints; use the swatches to pick your own. On-device language predictions, not grammar rules. Invented names and unusual sentences may be misclassified. Colors appear in edit mode and are never saved to your file.")
                .font(.caption).foregroundStyle(.secondary)
            if showsNames {
                Divider().padding(.vertical, 4)
                Text("Names & places").font(.headline).accessibilitySectionHeading()
                Toggle("Highlight names in a Fiction Project", isOn: $nameHighlights)
                Picker("Style", selection: $nameStyle) {
                    Text("Shimmer").tag("shimmer")
                    Text("Color only").tag("color")
                }.pickerStyle(.segmented).disabled(!nameHighlights)
                if nameStyle == "shimmer" {
                    HStack {
                        Text("Strength").accessibilityHidden(true)
                        Slider(value: $shimmerStrength, in: 0.1...1).accessibilityLabel("Shimmer strength").accessibilityValue("\(Int(shimmerStrength * 100)) percent")
                        Text(Int(shimmerStrength * 100).formatted() + "%").monospacedDigit().frame(width: 40, alignment: .trailing).accessibilityHidden(true)
                    }.disabled(!nameHighlights)
                    HStack {
                        Text("Speed").accessibilityHidden(true)
                        Slider(value: $shimmerSpeed, in: 0.3...2.5).accessibilityLabel("Shimmer speed").accessibilityValue(String(format: "%.1f times", shimmerSpeed))
                        Text(String(format: "%.1f×", shimmerSpeed)).monospacedDigit().frame(width: 40, alignment: .trailing).accessibilityHidden(true)
                    }.disabled(!nameHighlights)
                }
                ForEach(CardKind.allCases, id: \.self) { kind in
                    HStack {
                        Toggle(kind.pickerTitle, isOn: kindBinding(kind))
                        Spacer(minLength: 12)
                        ColorPicker(kind.pickerTitle + " color", selection: nameColorBinding(for: kind), supportsOpacity: false).labelsHidden()
                    }.disabled(!nameHighlights)
                }
                Button("Reset name colors") {
                    for kind in CardKind.allCases { UserDefaults.standard.removeObject(forKey: "nameColor.\(kind.rawValue)") }
                    colorVersion += 1
                }.disabled(!nameHighlights)
                Text("Characters are found by full name, first name, last name, file name, and aliases. Locations and world notes match the whole phrase only, so \"Academy\" alone won't light up \"Highlandsburg Academy\". Everyday words and titles like Captain are never highlighted. Names are never saved to your file.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(20).frame(width: 340)
    }
    private func kindBinding(_ kind: CardKind) -> Binding<Bool> {
        switch kind {
        case .character: return $nameCharacters
        case .location: return $nameLocations
        case .lore: return $nameLore
        }
    }
    private func nameColorBinding(for kind: CardKind) -> Binding<Color> {
        Binding(
            get: {
                var resolved = NSColor.gray
                let appearance = NSAppearance(named: WritingTheme.named(themeName).dark ? .darkAqua : .aqua)!
                appearance.performAsCurrentDrawingAppearance { resolved = WritingTextView.nameColor(kind, highContrast: contrast == .increased).usingColorSpace(.sRGB) ?? .gray }
                return Color(nsColor: resolved)
            },
            set: { newValue in
                UserDefaults.standard.set(NSColor(newValue).quillHex, forKey: "nameColor.\(kind.rawValue)")
                colorVersion += 1
            }
        )
    }
    private func colorBinding(for kind: WordClass) -> Binding<Color> {
        Binding(
            get: {
                var resolved = NSColor.gray
                let appearance = NSAppearance(named: WritingTheme.named(themeName).dark ? .darkAqua : .aqua)!
                appearance.performAsCurrentDrawingAppearance {
                    resolved = WritingTextView.wordColor(kind, highContrast: contrast == .increased).usingColorSpace(.sRGB) ?? .gray
                }
                return Color(nsColor: resolved)
            },
            set: { newValue in
                UserDefaults.standard.set(NSColor(newValue).quillHex, forKey: "wordColor.\(kind.rawValue)")
                colorVersion += 1
            }
        )
    }
}
