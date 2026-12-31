import SwiftUI

@main
struct AtomCheckApp: App {
    @State private var store = SessionStore()
    var body: some Scene {
        WindowGroup {
            Dashboard().onAppear {
                UIDevice.current.isBatteryMonitoringEnabled = true
                MetricListener.shared.register()
            }.environment(store).preferredColorScheme(.dark).tint(.aqua)
        }
    }
}

struct Dashboard: View {
    @Environment(SessionStore.self) private var store
    @State private var selected: Check?
    @State private var guided = false
    @State private var tab = 0
    @State private var advance = false
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 18) {
                        HStack {
                            Image(systemName: "atom").font(.largeTitle).foregroundStyle(Color.aqua)
                            VStack(alignment: .leading) {
                                Text("AtomCheck").font(.title.bold())
                                Text(Hardware.name + "  ·  iOS " + UIDevice.current.systemVersion).font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        progress
                        LiveSummary()
                        HStack {
                            Text("Diagnostics").font(.title2.bold())
                            Spacer()
                            Button("View all") { tab = 1 }
                        }
                        VStack(spacing: 18) {
                            ForEach(Category.allCases) { group in
                                NavigationLink {
                                    checklist([group]).navigationTitle(group.title)
                                } label: {
                                    HStack {
                                        Image(systemName: group.icon).foregroundStyle(Color.aqua).frame(width: 30)
                                        Text(group.title).foregroundStyle(.primary)
                                        Spacer()
                                        let done = group.checks.filter { store.current.status($0) != .untested }.count
                                        Text("\(done)/\(group.checks.count)").font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.panel()
                    }.padding()
                }.background(.black)
            }.tabItem { Label("Overview", systemImage: "square.grid.2x2") }.tag(0)
            NavigationStack { checklist(Category.allCases).navigationTitle("Tests") }
                .tabItem { Label("Tests", systemImage: "checklist") }.tag(1)
            NavigationStack { ReportsView() }.tabItem { Label("Reports", systemImage: "doc.text") }.tag(2)
            NavigationStack { InfoView() }.tabItem { Label("Info", systemImage: "info.circle") }.tag(3)
        }
        .fullScreenCover(
            item: $selected,
            onDismiss: {
                if advance {
                    advance = false
                    selected = store.current.next
                    if selected == nil { tab = 2 }
                }
            }
        ) { test in
            TestHost(check: test, guided: guided) { result in
                if let result {
                    store.record(test, result)
                    advance = guided
                }
                selected = nil
            }.id(test.id)
        }
        .alert(
            "Session storage",
            isPresented: Binding(get: { store.warning != nil }, set: { if !$0 { store.warning = nil } })
        ) {
            Button("OK") { store.warning = nil }
        } message: {
            Text(store.warning ?? "")
        }
    }
    private var progress: some View {
        let session = store.current
        let ratio = Double(session.completed) / Double(Check.all.count)
        return VStack(spacing: 19) {
            HStack(spacing: 26) {
                ZStack {
                    Circle().stroke(.white.opacity(0.07), lineWidth: 12)
                    Circle().trim(from: 0, to: ratio).stroke(
                        AngularGradient(colors: [.aqua, .mint, .aqua], center: .center),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    ).rotationEffect(.degrees(-90))
                    VStack {
                        Text(ratio, format: .percent.precision(.fractionLength(0))).font(
                            .system(.title, design: .rounded, weight: .bold))
                        Text("Complete").font(.caption2).foregroundStyle(.secondary)
                    }
                }.frame(width: 126, height: 126).accessibilityElement(children: .combine)
                VStack(spacing: 10) {
                    ForEach(Status.allCases, id: \.self) { status in
                        HStack {
                            Image(systemName: status.icon).foregroundStyle(status.color)
                            Text(status.rawValue).font(.caption)
                            Spacer()
                            Text("\(session.count(status))").font(.subheadline.bold().monospacedDigit())
                        }
                    }
                }
            }
            Button {
                if session.next == nil { store.newSession() }
                guided = true
                selected = store.current.next
            } label: {
                Label(
                    session.next == nil
                        ? "Start new check" : (session.completed == 0 ? "Start full check" : "Continue check"),
                    systemImage: "play.fill"
                ).frame(maxWidth: .infinity)
            }.primaryAction()
        }.padding(22).background(
            LinearGradient(
                colors: [Color.aqua.opacity(0.13), .surface], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26))
    }
    private func checklist(_ groups: [Category]) -> some View {
        List {
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.checks) { check in
                        Button {
                            guided = false
                            selected = check
                        } label: {
                            HStack {
                                Text(check.title).foregroundStyle(.white)
                                Spacer()
                                Badge(status: store.current.status(check))
                            }
                        }
                    }
                }
            }
        }
    }
}
