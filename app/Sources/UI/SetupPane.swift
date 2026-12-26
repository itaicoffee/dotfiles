import SwiftUI

struct SetupPane: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let todo = store.setup.filter { !$0.done && !$0.optional }.count
        Page(pane: .setup, subtitle: todo == 0 ? "Everything from the repo is in place" : "\(todo) thing\(todo == 1 ? "" : "s") left to set up") {
            ForEach(SetupItem.Group.allCases, id: \.self) { g in
                SectionTitle(g.rawValue)
                ForEach(store.setup.filter { $0.group == g }) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .light))
                            .foregroundStyle(item.done ? Color.thingsBlue : Color.inkFaint).frame(width: 18)
                        Text(item.title).font(.row).foregroundStyle(Color.ink)
                        Text(item.detail).font(.system(size: 12)).foregroundStyle(Color.inkFaint).lineLimit(1)
                        Spacer()
                        if item.optional && !item.done { Text("Optional").font(.system(size: 11)).foregroundStyle(Color.inkFaint) }
                    }
                    .frame(minHeight: 30).id(item.id).accessibilityElement(children: .combine).accessibilityValue(item.done ? "done" : "to do")
                }
            }
            HStack(spacing: 12) {
                Pill(text: store.installing ? "Running make…" : "Run make", tint: store.installing ? .inkFaint : .thingsBlue) { store.install() }.disabled(store.installing)
                Text("Same as running make in \(((store.root?.path ?? "") as NSString).abbreviatingWithTildeInPath)").font(.system(size: 12)).foregroundStyle(Color.inkFaint)
            }
            .padding(.top, 28)
            if let log = store.installLog {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(log.isEmpty ? "Starting…" : log).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(12)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(height: 220).background(RoundedRectangle(cornerRadius: 8).fill(Color.keycap.opacity(0.5))).padding(.top, 14)
                    .onChange(of: log) { proxy.scrollTo("end") }
                }
            }
        }
    }
}
