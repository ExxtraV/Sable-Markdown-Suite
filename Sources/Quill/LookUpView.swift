import SwiftUI

/// The look-up box: a few letters, Return, and the card is on the page. Escape or a click elsewhere puts it away.
struct LookUpPanel: View {
    let project: URL
    /// The cards already known, so only files that changed are read again.
    let cards: [IndexedCard]
    let show: (URL) -> Void
    let close: () -> Void
    @State private var items: [LookUpItem] = []
    @State private var loaded = false
    @State private var query = ""
    @State private var picked = 0
    @FocusState private var typing: Bool

    private var matches: [LookUpItem] { LookUp.matches(query, in: items) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true)
            panel.padding(.top, 84).padding(.horizontal, 20)
        }
        .task { await load() }
        .onAppear { typing = true }
        .onExitCommand(perform: close)
    }

    private var panel: some View {
        let found = matches
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Look up a character, place, or note", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 16)).focused($typing)
                    .onSubmit { choose(found) }
                    .onKeyPress(.downArrow) { step(1, among: found) }
                    .onKeyPress(.upArrow) { step(-1, among: found) }
                    .accessibilityHint("Type a few letters, then press Return to show the card")
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            if !query.isEmpty {
                Divider().padding(.bottom, 4)
                if found.isEmpty, loaded {
                    Text("Nothing in this project has that name.").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 6)
                }
                ForEach(Array(found.enumerated()), id: \.element.id) { index, item in row(item, picked: index == picked) }
            }
        }
        .padding(7).frame(maxWidth: 420)
        .panelFill(in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.35), radius: 22, y: 8)
        .onChange(of: query) { _, _ in picked = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Look up")
    }

    private func row(_ item: LookUpItem, picked: Bool) -> some View {
        Button { show(item.url) } label: {
            HStack(spacing: 9) {
                Image(systemName: item.kind?.symbol ?? "doc.text").font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 18)
                Text(item.title).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 8)
                Text(item.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(picked ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title).accessibilityValue(item.detail).accessibilityHint("Shows this as a card")
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func step(_ by: Int, among found: [LookUpItem]) -> KeyPress.Result {
        guard !found.isEmpty else { return .handled }
        picked = min(max(0, picked + by), found.count - 1)
        Announce.say(found[picked].title)
        return .handled
    }

    private func choose(_ found: [LookUpItem]) {
        guard found.indices.contains(picked) else { return }
        show(found[picked].url)
    }

    private func load() async {
        let project = project, known = cards
        items = await Task.detached(priority: .userInitiated) {
            LookUp.items(project: project, cards: CardIndex.load(project: project, reusing: known), files: ProjectSearch.markdownFiles(in: project))
        }.value
        loaded = true
    }
}
