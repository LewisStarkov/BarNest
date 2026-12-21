import SwiftUI
import AppKit

struct SettingsView: View {
    enum Pane: String, CaseIterable {
        case menuBar, general, updates

        var title: String {
            switch self {
            case .menuBar: return "Menu Bar"
            case .general: return "General"
            case .updates: return "Updates"
            }
        }
        var symbol: String {
            switch self {
            case .menuBar: return "menubar.rectangle"
            case .general: return "gearshape"
            case .updates: return "arrow.clockwise"
            }
        }
        var identifier: NSToolbarItem.Identifier { .init(rawValue) }
    }

    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater
    let pane: Pane
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var copied = false

    private enum Filter: String, CaseIterable {
        case all = "All Apps", running = "Running", selected = "Selected"
    }

    private var filtered: [MenuApp] {
        model.apps.filter { app in
            let matchesSearch = search.isEmpty || app.name.localizedCaseInsensitiveContains(search) || app.id.localizedCaseInsensitiveContains(search)
            let matchesFilter = filter == .all || (filter == .running && app.running) || (filter == .selected && model.selected.contains(app.id))
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.recoveryPending {
                HStack {
                    Label("Restore pending changes", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore", action: model.restoreAll)
                }.padding(12)
                Divider()
            }
            switch pane {
            case .menuBar:
                if model.hasAccess { applications } else { accessPrompt }
            case .general:
                preferences
            case .updates:
                UpdatesView(updater: updater)
            }
            if let notice = model.notice, model.hasAccess || model.recoveryPending {
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { model.notice = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help("Dismiss")
                }.padding(12)
            }
        }.frame(minWidth: 460, minHeight: 390)
    }

    private var applications: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                SearchField(text: $search)
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 105)
                Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }
                    .help("Refresh")
            }
            List {
                Section {
                    ForEach(filtered) { app in
                        HStack(spacing: 7) {
                            Image(nsImage: app.icon).resizable().aspectRatio(contentMode: .fit)
                                .frame(width: 20, height: 20)
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Toggle("Hide \(app.name)", isOn: Binding(get: { model.selected.contains(app.id) }, set: { model.setSelected(app.id, selected: $0) }))
                                .labelsHidden().toggleStyle(.checkbox)
                                .disabled(!app.available && !model.selected.contains(app.id))
                                .frame(width: 48)
                        }
                        .listRowInsets(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                    }
                } header: {
                    HStack {
                        Text("Application")
                        Spacer()
                        Text("Hide").frame(width: 48)
                    }.font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 8)
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8))
                }
            }.listStyle(.inset(alternatesRowBackgrounds: true))
            HStack {
                Text("\(model.hidden.count) hidden").foregroundStyle(.secondary).font(.caption)
                Spacer()
                Button(model.toggleTitle, action: model.toggle).disabled(!model.canCollapse)
            }
        }.padding(12)
    }

    private var accessPrompt: some View {
        VStack(spacing: 13) {
            Text("Menu Bar Access").font(.headline)
            Text("Allow BarNest to manage the apps in your menu bar.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Grant Access…", action: model.grantAccess).keyboardShortcut(.defaultAction)
            Button(copied ? "Path Copied" : "Copy File Path") {
                model.copyAccessPath()
                copied = true
            }.buttonStyle(.link)
            if copied {
                Text("In the file picker, press ⇧⌘G and paste the path.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 13) {
                Text("Behavior").font(.headline)
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
                    .toggleStyle(.checkbox)
                HStack {
                    Text("Hide again after")
                    Spacer()
                    Picker("Hide again after", selection: $model.delay) {
                        Text("Never").tag(0)
                        Text("10 seconds").tag(10)
                        Text("20 seconds").tag(20)
                        Text("30 seconds").tag(30)
                        Text("1 minute").tag(60)
                    }.labelsHidden().frame(width: 135)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 13) {
                Text("Permissions").font(.headline)
                HStack {
                    Text("Menu Bar")
                    Spacer()
                    permission(model.hasAccess, action: model.grantAccess)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Accessibility")
                        Spacer()
                        permission(model.accessibility, action: model.requestAccessibility)
                    }
                    Text("Accessibility lets BarNest open a hidden item's menu.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            Divider()
            HStack {
                Button("Restore All Icons", action: model.restoreAll)
                    .disabled(!model.hasAccess && !model.recoveryPending)
                Spacer()
                Button("Open Menu Bar Settings…", action: model.openSystemSettings)
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func permission(_ granted: Bool, action: @escaping () -> Void) -> some View {
        if granted {
            Text("Allowed").foregroundStyle(.secondary)
        } else {
            Button("Allow…", action: action)
        }
    }
}

private struct UpdatesView: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("BarNest").font(.title2.weight(.semibold))
                    Text("Version \(updater.currentVersion)").foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            Toggle("Automatically check for updates", isOn: $updater.automaticallyChecks)
                .toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if updater.isChecking || updater.isInstalling {
                        ProgressView().controlSize(.small)
                    }
                    Text(updater.status)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button("Check for Updates", action: updater.checkNow)
                        .disabled(updater.isChecking || updater.isInstalling)
                    if updater.availableVersion != nil {
                        Button("Install Update", action: updater.install)
                            .buttonStyle(.borderedProminent)
                            .disabled(updater.isInstalling || updater.isChecking)
                    }
                }
            }
            Spacer()
            Divider()
            Link("View Release Notes", destination: GitHubRelease.releasesURL)
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SearchField: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search Apps"
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search Apps")
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let parent: SearchField
        init(_ parent: SearchField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }
    }
}

struct ShelfView: View {
    @ObservedObject var model: AppModel
    let openSettings: () -> Void
    let close: () -> Void

    private static let columnCount = 6
    private static let maximumRows = 4
    private static let cellWidth: CGFloat = 35
    private static let cellHeight: CGFloat = 32
    private static let gridSpacing: CGFloat = 4
    private static let padding: CGFloat = 10
    private static let sectionSpacing = padding
    private static let footerHeight: CGFloat = 20
    private static let dividerHeight: CGFloat = 1
    private static let width: CGFloat = 260

    private static func gridHeight(for count: Int) -> CGFloat {
        let rows = min(max((count + columnCount - 1) / columnCount, 1), maximumRows)
        return CGFloat(rows) * cellHeight + CGFloat(rows - 1) * gridSpacing
    }

    static func size(for count: Int, recoveryPending: Bool = false) -> NSSize {
        let regularHeight = padding * 2 + gridHeight(for: count) + sectionSpacing * 2 + dividerHeight + footerHeight
        let recoveryHeight = recoveryPending ? footerHeight + dividerHeight + sectionSpacing * 2 : 0
        return NSSize(width: width, height: regularHeight + recoveryHeight)
    }

    var body: some View {
        let count = model.hasAccess ? model.hiddenApps.count : 0
        let size = Self.size(for: count, recoveryPending: model.recoveryPending)
        VStack(spacing: Self.sectionSpacing) {
            if count == 0 {
                Text(model.hasAccess ? "No hidden items" : "Menu bar access required")
                    .foregroundStyle(.secondary).font(.callout)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.gridHeight(for: count))
            } else if count > Self.columnCount * Self.maximumRows {
                ScrollView { icons }
                    .frame(height: Self.gridHeight(for: count))
            } else {
                icons.frame(height: Self.gridHeight(for: count), alignment: .top)
            }
            Divider().frame(height: Self.dividerHeight)
            if model.recoveryPending {
                Button("Restore All Icons", action: model.restoreAll).frame(height: Self.footerHeight)
                Divider().frame(height: Self.dividerHeight)
            }
            HStack {
                Button(model.toggleTitle) { model.toggle(); close() }
                    .buttonStyle(.borderless).disabled(!model.canCollapse)
                Spacer()
                Button(action: openSettings) { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless).help("Settings").accessibilityLabel("Settings")
            }.controlSize(.regular).frame(height: Self.footerHeight)
        }
        .padding(Self.padding)
        .frame(width: size.width, height: size.height)
    }

    private var icons: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: Self.gridSpacing), count: Self.columnCount), spacing: Self.gridSpacing) {
            ForEach(model.hiddenApps) { app in
                Button {
                    close()
                    model.revealOne(app)
                } label: {
                    Image(nsImage: app.icon).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                        .frame(width: Self.cellWidth, height: Self.cellHeight)
                        .contentShape(Rectangle())
                }.buttonStyle(.borderless).disabled(!app.available)
                    .help(app.name).accessibilityLabel("Show \(app.name)")
            }
        }
    }
}
