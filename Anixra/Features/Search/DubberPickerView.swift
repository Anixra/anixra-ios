import SwiftUI

/// The voice directory holds ~400 entries. Rendering every one as a `Toggle`
/// inside the filters sheet built all 400 rows in a plain `VStack` and rebuilt
/// them on every tap, which froze the sheet and made the list impossible to
/// scroll. This screen keeps the same selection binding but renders it through
/// a lazy `List` with a native search field, so only the visible rows exist.
struct DubberPickerView: View {
    let dubbers: [Dubber]
    let isLoading: Bool
    let error: String?
    @Binding var selection: [Int]
    let retry: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [Dubber] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return dubbers }
        return dubbers.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if dubbers.isEmpty, isLoading {
                    ProgressView("Загрузка озвучек")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if dubbers.isEmpty, let error {
                    ContentUnavailableView {
                        Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Повторить", action: retry)
                            .buttonStyle(.borderedProminent)
                    }
                } else if dubbers.isEmpty {
                    ContentUnavailableView(
                        "Список пуст",
                        systemImage: "waveform",
                        description: Text("Сервер не вернул ни одной озвучки")
                    )
                } else {
                    list
                }
            }
            .navigationTitle("Озвучки")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Поиск озвучки"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") { selection = [] }
                        .disabled(selection.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(filtered) { dubber in
                    Button {
                        toggle(dubber.id)
                    } label: {
                        HStack(spacing: 12) {
                            Text(dubber.name)
                                .foregroundStyle(Color.primary)
                            Spacer(minLength: 8)
                            if selection.contains(dubber.id) {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.indigo)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(filtered.count == dubbers.count
                     ? "Всего \(dubbers.count)"
                     : "Найдено \(filtered.count) из \(dubbers.count)")
            }
        }
        .listStyle(.plain)
    }

    private func toggle(_ id: Int) {
        if let index = selection.firstIndex(of: id) {
            selection.remove(at: index)
        } else {
            selection.append(id)
            selection.sort()
        }
    }
}
