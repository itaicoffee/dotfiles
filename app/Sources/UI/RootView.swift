import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Group {
            if store.root == nil { Welcome() } else {
                HStack(spacing: 0) {
                    Sidebar()
                    ZStack(alignment: .bottom) {
                        Color.page
                        content.id(store.pane.rawValue + (store.showingSource ? "source" : ""))
                        BottomBar()
                        if let toast = store.toast { ToastView(toast: toast).padding(.bottom, 58).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    }
                }
                .overlay(alignment: .top) {
                    if store.finding {
                        ZStack(alignment: .top) {
                            Color.black.opacity(0.06).contentShape(Rectangle()).onTapGesture { store.finding = false }
                            QuickFind().padding(.top, 90)
                        }
                        .transition(.opacity)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 780, minHeight: 480)
        .tint(.thingsBlue)
        .animation(.easeOut(duration: 0.14), value: store.finding)
        .animation(.settle, value: store.toast)
    }

    @ViewBuilder private var content: some View {
        if store.showingSource, let file = store.pane.file { SourcePane(pane: store.pane, path: file) } else {
            switch store.pane {
            case .changes: ChangesPane()
            case .history: HistoryPane()
            case .shortcuts: ShortcutsPane()
            case .windows: WindowsPane()
            case .terminal: TerminalPane()
            case .shell: ShellPane()
            case .bookmarks: BookmarksPane()
            case .menubar: MenuBarPane()
            case .scripts: ScriptsPane()
            case .setup: SetupPane()
            }
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Color.clear.frame(height: 44)
            item(.changes); item(.history)
            Color.clear.frame(height: 16)
            ForEach([Pane.shortcuts, .windows, .terminal, .shell], id: \.self) { item($0) }
            Color.clear.frame(height: 16)
            ForEach([Pane.bookmarks, .menubar, .scripts], id: \.self) { item($0) }
            Color.clear.frame(height: 16)
            item(.setup)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 10.5, weight: .medium))
                Text(store.branch).font(.system(size: 12))
                Spacer()
                if let n = store.ahead, n > 0 {
                    Button { store.push() } label: { Text(store.busy ? "Pushing…" : "Push \(n)").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.thingsBlue) }
                        .buttonStyle(.plain).help("\(n) commit\(n == 1 ? "" : "s") not pushed yet")
                }
            }
            .foregroundStyle(Color.inkSoft).padding(.horizontal, 10).frame(height: 44)
        }
        .padding(.horizontal, 10).frame(width: 216).background(Color.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.hairline).frame(width: 1) }
    }

    private func item(_ p: Pane) -> some View {
        Button { store.go(p) } label: {
            HStack(spacing: 9) {
                if p == .setup { ProgressPie(items: store.setup) } else {
                    Image(systemName: p.symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(p.tint).frame(width: 20)
                }
                Text(p.title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Color.ink)
                Spacer()
                if p == .changes, !store.changes.isEmpty { Text("\(store.changes.count)").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Color.inkSoft) }
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(store.pane == p ? Color.sidebarSelection : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(store.pane == p ? .isSelected : [])
    }
}

/// How much of the repo this Mac has in place.
struct ProgressPie: View {
    var items: [SetupItem]
    var body: some View {
        let needed = items.filter { !$0.optional }
        let share = needed.isEmpty ? 0 : Double(needed.filter(\.done).count) / Double(needed.count)
        ZStack {
            Circle().strokeBorder(Color.thingsBlue, lineWidth: 1.3)
            if share >= 1 { Circle().fill(Color.thingsBlue).padding(2.6) } else {
                Path { p in
                    p.move(to: CGPoint(x: 7, y: 7))
                    p.addArc(center: CGPoint(x: 7, y: 7), radius: 4.4, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * share), clockwise: false)
                }
                .fill(Color.thingsBlue)
            }
        }
        .frame(width: 14, height: 14).frame(width: 20)
    }
}

struct BottomBar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack(spacing: 34) {
            if let label = store.pane.addLabel { button("plus", label + "  ⌘N", active: false) { store.addItem() } }
            if let file = store.pane.file { button("chevron.left.forwardslash.chevron.right", store.showingSource ? "Back to settings  ⌘E" : "Show \(file)  ⌘E", active: store.showingSource) { store.toggleSource() } }
            button("magnifyingglass", "Quick Find  ⌘F", active: false) { store.findSeed = ""; store.finding = true }
        }
        .frame(maxWidth: .infinity).frame(height: 44)
        .background(Color.page)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }
    private func button(_ symbol: String, _ help: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .regular)).foregroundStyle(active ? Color.thingsBlue : Color.inkSoft).frame(width: 34, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct ToastView: View {
    @EnvironmentObject var store: Store
    var toast: Toast
    var body: some View {
        HStack(spacing: 12) {
            if toast.isError { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.thingsOrange) }
            Text(toast.text).foregroundStyle(Color.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            if toast.canUndo { Button("Undo") { store.undo() }.buttonStyle(.plain).foregroundStyle(Color.thingsBlue).fontWeight(.semibold) }
        }
        .font(.system(size: 12.5)).padding(.horizontal, 14).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.card).shadow(color: .black.opacity(0.2), radius: 10, y: 3).shadow(color: .black.opacity(0.14), radius: 0.7))
        .frame(maxWidth: 480)
        .onTapGesture { store.toast = nil }
        .task(id: toast.id) {
            try? await Task.sleep(for: .seconds(toast.isError ? 7 : 4))
            if !Task.isCancelled { store.toast = nil }
        }
    }
}

struct Welcome: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "folder").font(.system(size: 34, weight: .light)).foregroundStyle(Color.inkFaint)
            Text("Where are your dotfiles?").font(.system(size: 19, weight: .bold)).foregroundStyle(Color.ink)
            Text("Choose the folder you cloned. Running make in it does this for you.").font(.row).foregroundStyle(Color.inkSoft)
            Pill(text: "Choose Folder…", tint: .thingsBlue) { store.chooseRepo() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.page)
    }
}
