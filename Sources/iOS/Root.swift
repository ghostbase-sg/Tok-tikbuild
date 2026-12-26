import SwiftUI

struct Root: View {
    @ObservedObject var model = Model.shared
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationView {
            LinkTools().toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button(tr("Готово","Done")) { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale, Locale(identifier:model.ru ? "ru" : "en"))
        .tint(model.config.accent.color)
    }
}
