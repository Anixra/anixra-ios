import SwiftUI

struct CreateCollectionSheet: View {
    let initialReleaseID: Int?
    let onCreated: (ProfileCollection) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var isPrivate = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(initialReleaseID: Int? = nil, onCreated: @escaping (ProfileCollection) -> Void) {
        self.initialReleaseID = initialReleaseID
        self.onCreated = onCreated
    }

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Название") {
                    TextField("Например: Любимый сёнэн", text: $title)
                }

                Section("Описание") {
                    TextField("Необязательно", text: $description, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section {
                    Toggle("Приватная коллекция", isOn: $isPrivate)
                } footer: {
                    Text("Приватные коллекции видны только вам.")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Новая коллекция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await create() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Создать")
                        }
                    }
                    .disabled(trimmedTitle.count < 2 || isSaving)
                }
            }
        }
    }

    private func create() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let request = CollectionCreateEditRequest(
            title: trimmedTitle,
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            isPrivate: isPrivate,
            releases: initialReleaseID.map { [$0] } ?? []
        )
        do {
            let response = try await environment.api.createCollection(request)
            if let collection = response.collection {
                onCreated(collection)
                dismiss()
            } else {
                errorMessage = "Не удалось создать коллекцию (код \(response.code))."
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

struct AddToCollectionSheet: View {
    let release: AnimeRelease

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var myCollections: [ProfileCollection] = []
    @State private var containingIDs: Set<Int> = []
    @State private var isLoading = false
    @State private var busyID: Int?
    @State private var errorMessage: String?
    @State private var showsCreate = false

    var body: some View {
        NavigationStack {
            Group {
                if !environment.session.isSignedIn {
                    ContentUnavailableView(
                        "Войдите в аккаунт",
                        systemImage: "person.crop.circle",
                        description: Text("Чтобы добавлять аниме в свои коллекции, нужна авторизация")
                    )
                } else if isLoading && myCollections.isEmpty {
                    ProgressView("Загрузка коллекций…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, myCollections.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if myCollections.isEmpty {
                    ContentUnavailableView {
                        Label("Коллекций пока нет", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Создайте первую коллекцию — релиз «\(release.title)» сразу добавится в неё.")
                    } actions: {
                        Button("Создать коллекцию") { showsCreate = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        if let errorMessage {
                            Section {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }
                        }
                        ForEach(myCollections) { collection in
                            let isIncluded = containingIDs.contains(collection.id)
                            Button {
                                Task { await toggle(collection: collection) }
                            } label: {
                                HStack(spacing: 12) {
                                    PosterImage(url: collection.imageURL)
                                        .frame(width: 44, height: 44)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(collection.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("Тайтлов: \(collection.releaseCount)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if busyID == collection.id {
                                        ProgressView()
                                    } else {
                                        Image(systemName: isIncluded ? "checkmark.circle.fill" : "plus.circle")
                                            .font(.title3)
                                            .foregroundStyle(isIncluded ? Color.accentColor : .secondary)
                                    }
                                }
                            }
                            .disabled(busyID != nil)
                        }
                    }
                }
            }
            .navigationTitle("В свою коллекцию")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") { dismiss() }
                }
                if environment.session.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsCreate = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Создать коллекцию")
                    }
                }
            }
            .sheet(isPresented: $showsCreate) {
                CreateCollectionSheet(initialReleaseID: release.id) { created in
                    myCollections.insert(created, at: 0)
                    containingIDs.insert(created.id)
                }
                .environment(environment)
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard environment.session.isSignedIn, let profileID = environment.session.profile?.id else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            async let mineTask = environment.api.profileCollections(profileId: profileID, page: 0)
            async let containingTask = environment.api.myReleaseCollections(releaseId: release.id, page: 0)
            let (mine, containing) = try await (mineTask, containingTask)
            myCollections = mine.content
            containingIDs = Set(containing.content.map(\.id))
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func toggle(collection: ProfileCollection) async {
        busyID = collection.id
        errorMessage = nil
        defer { busyID = nil }
        let wasIncluded = containingIDs.contains(collection.id)
        do {
            if wasIncluded {
                _ = try await environment.api.removeReleaseFromCollection(collectionId: collection.id, releaseId: release.id)
                containingIDs.remove(collection.id)
                if let idx = myCollections.firstIndex(where: { $0.id == collection.id }) {
                    myCollections[idx].releaseCount = max(0, myCollections[idx].releaseCount - 1)
                }
            } else {
                _ = try await environment.api.addReleaseToCollection(collectionId: collection.id, releaseId: release.id)
                containingIDs.insert(collection.id)
                if let idx = myCollections.firstIndex(where: { $0.id == collection.id }) {
                    myCollections[idx].releaseCount += 1
                }
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

struct ReleaseCollectionsSheet: View {
    let releaseID: Int

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var collections: [ProfileCollection] = []
    @State private var nextPage = 0
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && collections.isEmpty {
                    ProgressView("Загрузка…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, collections.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load(reset: true) } }
                } else if collections.isEmpty {
                    ContentUnavailableView(
                        "Коллекций нет",
                        systemImage: "square.stack.3d.up",
                        description: Text("Этот релиз пока не добавлен в публичные коллекции.")
                    )
                } else {
                    List {
                        ForEach(collections) { collection in
                            NavigationLink(value: AppRoute.collection(collection.id)) {
                                HStack(spacing: 12) {
                                    PosterImage(url: collection.imageURL)
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(collection.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(2)
                                        Text("Тайтлов: \(collection.releaseCount) · В избранном: \(collection.favoritesCount)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .task {
                                if collection.id == collections.last?.id, hasMore {
                                    await load(reset: false)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("В коллекциях")
            .navigationBarTitleDisplayMode(.inline)
            .appRouteDestinations()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load(reset: true) }
        }
    }

    private func load(reset: Bool) async {
        guard !isLoading else { return }
        if reset {
            nextPage = 0
            collections = []
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.releaseCollections(releaseId: releaseID, page: nextPage)
            let existing = Set(collections.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            collections.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty && (page.totalCount == 0 || collections.count < page.totalCount)
        } catch {
            if collections.isEmpty { errorMessage = descriptiveMessage(for: error) }
        }
    }
}

struct ReleaseReportSheet: View {
    let releaseID: Int
    let releaseTitle: String

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var reasons: [ReleaseReportReason] = []
    @State private var selectedReasonID: Int?
    @State private var message = ""
    @State private var isLoading = false
    @State private var isSending = false
    @State private var feedbackMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Релиз") {
                    Text(releaseTitle)
                        .font(.subheadline.weight(.semibold))
                }

                Section("Причина жалобы") {
                    if isLoading && reasons.isEmpty {
                        ProgressView("Загрузка причин…")
                    } else if reasons.isEmpty {
                        Text("Не удалось загрузить причины")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(reasons) { reason in
                            Button {
                                selectedReasonID = reason.id
                            } label: {
                                HStack {
                                    Text(reason.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedReasonID == reason.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Комментарий") {
                    TextField("Опишите проблему (необязательно)", text: $message, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let feedbackMessage {
                    Section {
                        Text(feedbackMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Пожаловаться")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await sendReport() }
                    } label: {
                        if isSending { ProgressView() } else { Text("Отправить") }
                    }
                    .disabled(selectedReasonID == nil || isSending)
                }
            }
            .task { await loadReasons() }
        }
    }

    private func loadReasons() async {
        isLoading = true
        defer { isLoading = false }
        do {
            reasons = try await environment.api.releaseReportReasons()
            if selectedReasonID == nil { selectedReasonID = reasons.first?.id }
        } catch {
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    private func sendReport() async {
        guard let reasonID = selectedReasonID else { return }
        isSending = true
        defer { isSending = false }
        do {
            _ = try await environment.api.reportRelease(
                releaseId: releaseID,
                reasonId: reasonID,
                message: message.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            dismiss()
        } catch {
            feedbackMessage = descriptiveMessage(for: error)
        }
    }
}


struct CollectionsHubSheet: View {
    let fallbackCollections: [DiscoverCollection]

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var hub: CollectionHubResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showsCreate = false

    var body: some View {
        NavigationStack {
            List {
                if let hub {
                    if environment.session.isSignedIn {
                        Section {
                            if hub.my.isEmpty {
                                Button {
                                    showsCreate = true
                                } label: {
                                    Label("Создать первую коллекцию", systemImage: "plus.circle.fill")
                                }
                            } else {
                                ForEach(hub.my) { collection in
                                    collectionRow(collection)
                                }
                            }
                        } header: {
                            HStack {
                                Text("Созданные вами")
                                Spacer()
                                if hub.myCount > 0 {
                                    Text("\(hub.myCount)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if !hub.weekly.isEmpty {
                        Section("Популярные за неделю") {
                            ForEach(hub.weekly) { collection in
                                collectionRow(collection)
                            }
                        }
                    }

                    if !hub.recommended.isEmpty {
                        Section("Под ваш вкус") {
                            ForEach(hub.recommended) { collection in
                                collectionRow(collection)
                            }
                        }
                    }
                } else if isLoading {
                    ProgressView("Загрузка коллекций…")
                        .frame(maxWidth: .infinity)
                } else if !fallbackCollections.isEmpty {
                    Section("Коллекции недели") {
                        ForEach(fallbackCollections) { collection in
                            NavigationLink(value: AppRoute.collection(collection.id)) {
                                HStack(spacing: 12) {
                                    PosterImage(url: collection.imageURL)
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(collection.title)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(2)
                                        Text("Тайтлов: \(collection.releaseCount)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else if let errorMessage {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                }
            }
            .listStyle(.insetGrouped)
            .appRouteDestinations()
            .navigationTitle("Коллекции")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                if environment.session.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsCreate = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Создать коллекцию")
                    }
                }
            }
            .sheet(isPresented: $showsCreate) {
                CreateCollectionSheet { created in
                    if var current = hub {
                        current.my.insert(created, at: 0)
                        current.myCount += 1
                        hub = current
                    } else {
                        hub = CollectionHubResponse(weekly: [], my: [created], myCount: 1, recommended: [])
                    }
                }
                .environment(environment)
            }
            .task { await load() }
        }
    }

    private func collectionRow(_ collection: ProfileCollection) -> some View {
        NavigationLink(value: AppRoute.collection(collection.id)) {
            HStack(spacing: 12) {
                PosterImage(url: collection.imageURL)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(collection.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("Тайтлов: \(collection.releaseCount) · В избранном: \(collection.favoritesCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            hub = try await environment.api.collectionHub()
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
