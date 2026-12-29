import SwiftUI
import ServiceManagement
import Sparkle

private enum SettingsPane: String {
    case general, tokens, spend, charts, about
}

struct SettingsView: View {
    let updater: SPUUpdater
    @AppStorage("settingsPane") private var pane = SettingsPane.general

    var body: some View {
        TabView(selection: $pane) {
            GeneralPane()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsPane.general)
            TokensPane()
                .tabItem { Label("Tokens", systemImage: "number") }
                .tag(SettingsPane.tokens)
            SpendPane()
                .tabItem { Label("Spend", systemImage: "dollarsign.circle") }
                .tag(SettingsPane.spend)
            ChartsPane()
                .tabItem { Label("Charts", systemImage: "chart.bar") }
                .tag(SettingsPane.charts)
            AboutPane(updater: updater)
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsPane.about)
        }
    }
}

private extension View {
    /// Shared form style; the fixed height lets the window fit each pane.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .frame(width: 420)
            .fixedSize()
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject private var s = AppSettings.shared
    @State private var launchAtLogin = (SMAppService.mainApp.status == .enabled)

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at Login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in
                        if enabled {
                            try? SMAppService.mainApp.register()
                        } else {
                            try? SMAppService.mainApp.unregister()
                        }
                    }
                    // The menu's login prompt can change this too.
                    .onAppear { launchAtLogin = (SMAppService.mainApp.status == .enabled) }
            }

            Section {
                Picker("Menu bar shows", selection: $s.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases, id: \.self) {
                        Text($0.label).tag($0)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            Section {
                Picker("Refresh", selection: $s.refreshMode) {
                    ForEach(RefreshMode.allCases, id: \.self) {
                        Text($0.label).tag($0)
                    }
                }
                .pickerStyle(.radioGroup)
            }
        }
        .settingsPane()
    }
}

// MARK: - Tokens

private struct TokensPane: View {
    @ObservedObject private var s = AppSettings.shared

    var body: some View {
        Form {
            Section("Show in Menu") {
                Toggle(isOn: $s.showInput) {
                    Text("Input tokens")
                    Text("Your messages, instructions and context")
                }
                Toggle(isOn: $s.showOutput) {
                    Text("Output tokens")
                    Text("What Claude writes back. Costs more than input.")
                }
                Toggle(isOn: $s.showCacheRead) {
                    Text("Cache read")
                    Text("Context reused from Claude's cache, billed at a discount")
                }
                Toggle(isOn: $s.showCacheWrite) {
                    Text("Cache write")
                    Text("Context saved for reuse. Costs slightly more than input.")
                }
            }

            Section("Totals Under Each Token Count") {
                Toggle("7-day totals", isOn: $s.show7DayHistory)
                Toggle("30-day totals", isOn: $s.show30DayHistory)
            }
        }
        .settingsPane()
    }
}

// MARK: - Spend

private struct SpendPane: View {
    @ObservedObject private var s = AppSettings.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $s.showSpend) {
                    Text("Today's estimated spend")
                    Text("Estimated from Anthropic's API prices, not your actual bill")
                }
                // The menu shows these totals inside the spend row, so they need it on.
                Group {
                    Toggle(isOn: $s.show7DaySpend) { Text("7-day total").padding(.leading, 16) }
                    Toggle(isOn: $s.show30DaySpend) { Text("30-day total").padding(.leading, 16) }
                }
                .disabled(!s.showSpend)
            } header: {
                Text("Show in Menu")
            } footer: {
                Link("View Anthropic's prices", destination: URL(string: "https://platform.claude.com/docs/en/about-claude/pricing")!)
                    .font(.callout)
            }

            Section("Breakdown") {
                Toggle("Today's spend by model", isOn: $s.showModelBreakdown)
            }
        }
        .settingsPane()
    }
}

// MARK: - Charts

private struct ChartsPane: View {
    @ObservedObject private var s = AppSettings.shared

    var body: some View {
        Form {
            Section("Show in Menu") {
                Toggle("7-day cost chart", isOn: $s.show7DayChart)
                Toggle("30-day cost chart", isOn: $s.show30DayChart)
            }
        }
        .settingsPane()
    }
}

// MARK: - About

private struct AboutPane: View {
    let updater: SPUUpdater

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            Text("Claude Usage Bar")
                .font(.headline)
            Text("Version \(version)")
                .foregroundStyle(.secondary)
            HStack {
                Button("Check for Updates…") { updater.checkForUpdates() }
                Button("Acknowledgements") {
                    if let url = Bundle.main.url(forResource: "ACKNOWLEDGEMENTS", withExtension: "md") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .padding(.top, 10)
        }
        .padding(24)
        .frame(width: 420)
        .fixedSize()
    }
}
