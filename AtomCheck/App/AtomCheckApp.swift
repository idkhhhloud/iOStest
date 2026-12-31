import SwiftUI

@main
struct AtomCheckApp: App {
    var body: some Scene {
        WindowGroup { Dashboard().preferredColorScheme(.dark).tint(.mint) }
    }
}

struct Dashboard: View {
    var body: some View {
        NavigationStack {
            List {
                ForEach(Category.allCases) { category in
                    Section(category.title) {
                        ForEach(category.checks) { check in
                            LabeledContent(check.title, value: Status.untested.rawValue)
                        }
                    }
                }
            }.navigationTitle("AtomCheck")
        }
    }
}
