import PhotosUI
import SwiftUI
import UIKit

/// Full Editor.js block-based post composer matching APK `ArticleEditorFragment` &
/// `ArticlePreviewFragment`:
/// - Modes: `.create`, `.edit`, `.repost`, `.suggest`
/// - All 7 Editor.js block types (`paragraph`, `header`, `quote`, `list`, `media`, `embed`, `delimiter`)
/// - Real image upload (`editor.anixsekai.com/content/upload`) & link/YouTube embed (`editor.anixsekai.com/embed/{service}`)
/// - Inline HTML formatting helpers (`<b>`, `<i>`, `<u>`, `<s>`, `<a>`, `#`)
/// - Channel/blog picker, `Подписать автора` toggle, and live Preview mode.
struct ArticleEditorSheet: View {
    enum Mode {
        case create(channel: FeedChannel?)
        case edit(article: CommunityArticle)
        case repost(article: CommunityArticle, channel: FeedChannel?)
        case suggest(channel: FeedChannel)

        var navigationTitle: String {
            switch self {
            case .create: "Новая запись"
            case .edit: "Редактировать"
            case .repost: "Репост с комментарием"
            case .suggest: "Предложить запись"
            }
        }

        var submitTitle: String {
            switch self {
            case .create: "Опубликовать"
            case .edit: "Сохранить"
            case .repost: "Репостнуть"
            case .suggest: "Предложить"
            }
        }
    }

    struct DraftBlock: Identifiable {
        enum Kind {
            case paragraph(text: String)
            case header(text: String, level: Int)
            case quote(text: String, caption: String, alignment: String)
            case list(ordered: Bool, items: [String])
            case media(items: [ArticleMediaItem])
            case embed(ArticleEmbed)
            case delimiter
        }

        let id: String
        var kind: Kind

        init(id: String = ArticleBlockDTO.generateID(), kind: Kind) {
            self.id = id
            self.kind = kind
        }

        func toDTO() -> ArticleBlockDTO? {
            switch kind {
            case .paragraph(let text):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return .paragraph(trimmed, id: id)
            case .header(let text, let level):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return .header(trimmed, level: level, id: id)
            case .quote(let text, let caption, let alignment):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return .quote(text: trimmed, caption: caption, alignment: alignment, id: id)
            case .list(let ordered, let items):
                let clean = items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard !clean.isEmpty else { return nil }
                return .list(ordered: ordered, items: clean, id: id)
            case .media(let items):
                guard !items.isEmpty else { return nil }
                return .media(items: items, id: id)
            case .embed(let embed):
                return .embed(embed, id: id)
            case .delimiter:
                return .delimiter(id: id)
            }
        }

        func toPreviewBlock() -> ArticleBlock? {
            switch kind {
            case .paragraph(let text):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return ArticleBlock(id: id, type: "paragraph", presentation: .paragraph(trimmed))
            case .header(let text, let level):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return ArticleBlock(id: id, type: "header", presentation: .heading(text: trimmed, level: level))
            case .quote(let text, let caption, let alignment):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return ArticleBlock(id: id, type: "quote", presentation: .quote(text: trimmed, caption: caption, alignment: alignment))
            case .list(let ordered, let items):
                let clean = items.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard !clean.isEmpty else { return nil }
                return ArticleBlock(id: id, type: "list", presentation: .list(style: ordered ? "ordered" : "unordered", items: clean))
            case .media(let items):
                guard !items.isEmpty else { return nil }
                return ArticleBlock(id: id, type: "media", presentation: .media(items))
            case .embed(let embed):
                return ArticleBlock(id: id, type: "embed", presentation: .embed(embed))
            case .delimiter:
                return ArticleBlock(id: id, type: "delimiter", presentation: .delimiter)
            }
        }

        static func from(_ block: ArticleBlock) -> DraftBlock? {
            switch block.presentation {
            case .paragraph(let text):
                return DraftBlock(id: block.id, kind: .paragraph(text: text))
            case .heading(let text, let level):
                return DraftBlock(id: block.id, kind: .header(text: text, level: level))
            case .quote(let text, let caption, let alignment):
                return DraftBlock(id: block.id, kind: .quote(text: text, caption: caption, alignment: alignment))
            case .list(let style, let items):
                return DraftBlock(id: block.id, kind: .list(ordered: style == "ordered", items: items.isEmpty ? [""] : items))
            case .media(let items):
                return DraftBlock(id: block.id, kind: .media(items: items))
            case .embed(let embed):
                return DraftBlock(id: block.id, kind: .embed(embed))
            case .delimiter:
                return DraftBlock(id: block.id, kind: .delimiter)
            case .unsupported:
                return nil
            }
        }
    }

    let mode: Mode
    let onPublished: (CommunityArticle?) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var blocks: [DraftBlock]
    @State private var availableChannels: [FeedChannel] = []
    @State private var selectedChannelID: Int?
    @State private var isSigned: Bool
    @State private var isPreview = false
    @State private var mediaUploadToken: String?
    @State private var isCheckingEditor = false
    @State private var isSubmitting = false
    @State private var isUploadingMedia = false
    @State private var isResolvingEmbed = false
    @State private var errorMessage: String?

    @State private var photoPickerItems: [PhotosPickerItem] = []
    @State private var mediaTargetBlockID: String?
    @State private var showsPhotoPicker = false
    @State private var showsEmbedDialog = false
    @State private var embedURLInput = ""
    @State private var showsLinkDialogForBlockID: String?
    @State private var linkTitleInput = ""
    @State private var linkURLInput = ""
    @State private var showsReputationUpgrade = false

    init(mode: Mode, onPublished: @escaping (CommunityArticle?) -> Void) {
        self.mode = mode
        self.onPublished = onPublished
        switch mode {
        case .create(let channel):
            _blocks = State(initialValue: [DraftBlock(kind: .paragraph(text: ""))])
            _selectedChannelID = State(initialValue: channel?.id)
            _isSigned = State(initialValue: false)
        case .edit(let article):
            let existing = article.document.blocks.compactMap { DraftBlock.from($0) }
            _blocks = State(initialValue: existing.isEmpty ? [DraftBlock(kind: .paragraph(text: ""))] : existing)
            _selectedChannelID = State(initialValue: article.channel?.id)
            _isSigned = State(initialValue: article.isSigned)
        case .repost(_, let channel):
            _blocks = State(initialValue: [DraftBlock(kind: .paragraph(text: ""))])
            _selectedChannelID = State(initialValue: channel?.id)
            _isSigned = State(initialValue: false)
        case .suggest(let channel):
            _blocks = State(initialValue: [DraftBlock(kind: .paragraph(text: ""))])
            _selectedChannelID = State(initialValue: channel.id)
            _isSigned = State(initialValue: false)
        }
    }

    private var selectedChannel: FeedChannel? {
        if let id = selectedChannelID, let found = availableChannels.first(where: { $0.id == id }) {
            return found
        }
        switch mode {
        case .create(let ch): return ch
        case .repost(_, let ch): return ch
        case .suggest(let ch): return ch
        case .edit: return nil
        }
    }

    private var repostTarget: CommunityArticle? {
        switch mode {
        case .repost(let article, _): return article
        case .edit(let article): return article.repostArticle
        default: return nil
        }
    }

    private var allowsChannelSwitch: Bool {
        switch mode {
        case .create, .repost: return availableChannels.count > 1
        case .edit, .suggest: return false
        }
    }

    private var showsSignToggle: Bool {
        switch mode {
        case .suggest: return false
        case .edit(let article): return article.channel?.isBlog != true
        case .create, .repost: return selectedChannel?.isBlog != true
        }
    }

    private var validBlockDTOs: [ArticleBlockDTO] {
        blocks.compactMap { $0.toDTO() }
    }

    private var canSubmit: Bool {
        guard !isSubmitting && !isUploadingMedia && !isResolvingEmbed else { return false }
        switch mode {
        case .repost:
            return selectedChannelID != nil
        case .edit:
            return !validBlockDTOs.isEmpty || repostTarget != nil
        case .create, .suggest:
            return selectedChannelID != nil && !validBlockDTOs.isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isPreview {
                    previewContent
                } else {
                    editorContent
                }
            }
            .navigationTitle(isPreview ? "Предпросмотр" : mode.navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.snappy) { isPreview.toggle() }
                    } label: {
                        Image(systemName: isPreview ? "pencil" : "eye")
                    }
                    .accessibilityLabel(isPreview ? "Вернуться к редактору" : "Предпросмотр")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode.submitTitle) {
                        Task { await submit() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isPreview {
                    addBlockToolbar
                }
            }
            .photosPicker(
                isPresented: $showsPhotoPicker,
                selection: $photoPickerItems,
                maxSelectionCount: 10,
                matching: .images
            )
            .onChange(of: photoPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task { await handlePickedPhotos(items) }
            }
            .alert("Добавить ссылку или YouTube", isPresented: $showsEmbedDialog) {
                TextField("https://...", text: $embedURLInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Добавить") {
                    let url = embedURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    embedURLInput = ""
                    if !url.isEmpty {
                        Task { await addEmbed(url: url) }
                    }
                }
                Button("Отмена", role: .cancel) { embedURLInput = "" }
            } message: {
                Text("Вставьте ссылку на сайт или видео YouTube для карточки предпросмотра.")
            }
            .alert("Вставить ссылку в текст", isPresented: Binding(
                get: { showsLinkDialogForBlockID != nil },
                set: { if !$0 { showsLinkDialogForBlockID = nil } }
            )) {
                TextField("Текст ссылки", text: $linkTitleInput)
                TextField("https://...", text: $linkURLInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Вставить") {
                    if let blockID = showsLinkDialogForBlockID {
                        insertLinkHTML(into: blockID, title: linkTitleInput, url: linkURLInput)
                    }
                    linkTitleInput = ""
                    linkURLInput = ""
                    showsLinkDialogForBlockID = nil
                }
                Button("Отмена", role: .cancel) {
                    linkTitleInput = ""
                    linkURLInput = ""
                    showsLinkDialogForBlockID = nil
                }
            }
            .sheet(isPresented: $showsReputationUpgrade) {
                ReputationUpgradeSheet(currentLevel: 1, requiredLevel: 2, allowUpgrade: true) { channel in
                    availableChannels.insert(channel, at: 0)
                    selectedChannelID = channel.id
                    errorMessage = nil
                    Task { await fetchMediaToken(channelID: channel.id) }
                }
                .environment(environment)
            }
            .task { await bootstrap() }
        }
    }

    // MARK: - Editor Body

    private var editorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                channelSelectorCard

                if let errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if isUploadingMedia || isResolvingEmbed {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(isUploadingMedia ? "Загружаем изображения…" : "Получаем предпросмотр ссылки…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .anixraCardSurface(cornerRadius: 12)
                }

                ForEach(Array(blocks.enumerated()), id: \.element.id) { index, _ in
                    blockEditorCard(at: index)
                }

                if let repost = repostTarget {
                    repostTargetBox(repost)
                }

                if showsSignToggle {
                    Toggle(isOn: $isSigned) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Подписать автора")
                                .font(.subheadline.weight(.medium))
                            Text("В конце записи будет указан ваш никнейм")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .anixraCardSurface(cornerRadius: 16)
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var channelSelectorCard: some View {
        HStack(spacing: 12) {
            ProfileAvatar(url: selectedChannel?.avatarURL ?? environment.session.profile.flatMap { URL(string: $0.avatar) }, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(modeTitleSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if allowsChannelSwitch {
                    Menu {
                        ForEach(availableChannels) { channel in
                            Button {
                                selectedChannelID = channel.id
                                Task { await fetchMediaToken(channelID: channel.id) }
                            } label: {
                                Label(
                                    channel.isBlog ? "Мой блог (\(channel.title))" : channel.title,
                                    systemImage: channel.id == selectedChannelID ? "checkmark" : (channel.isBlog ? "person.crop.circle" : "megaphone")
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedChannelTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(selectedChannelTitle)
                        .font(.subheadline.weight(.semibold))
                }
            }
            Spacer(minLength: 4)
            if isCheckingEditor {
                ProgressView().controlSize(.small)
            }
        }
        .padding(12)
        .anixraCardSurface(cornerRadius: 16)
    }

    private var modeTitleSubtitle: String {
        switch mode {
        case .suggest: "Предложка канала"
        case .edit: "Редактирование в"
        case .repost: "Репост в"
        case .create: "Публикация в"
        }
    }

    private var selectedChannelTitle: String {
        if let ch = selectedChannel {
            return ch.isBlog ? "\(ch.title) (Блог)" : ch.title
        }
        if case .edit(let article) = mode {
            return article.channel?.title ?? "Мой блог"
        }
        return availableChannels.isEmpty ? "Нет доступного канала" : "Выберите канал"
    }

    @ViewBuilder
    private func blockEditorCard(at index: Int) -> some View {
        let blockID = blocks[index].id
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(blockKindLabel(blocks[index].kind), systemImage: blockKindIcon(blocks[index].kind))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if index > 0 {
                    Button {
                        withAnimation(.snappy) { blocks.swapAt(index, index - 1) }
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                if index < blocks.count - 1 {
                    Button {
                        withAnimation(.snappy) { blocks.swapAt(index, index + 1) }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                if blocks.count > 1 || {
                    if case .paragraph = blocks[index].kind { return false }
                    return true
                }() {
                    Button(role: .destructive) {
                        withAnimation(.snappy) {
                            blocks.remove(at: index)
                            if blocks.isEmpty {
                                blocks.append(DraftBlock(kind: .paragraph(text: "")))
                            }
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red.opacity(0.85))
                }
            }

            switch blocks[index].kind {
            case .paragraph(let text):
                paragraphEditor(blockID: blockID, index: index, text: text)

            case .header(let text, let level):
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Размер", selection: Binding(
                        get: { level },
                        set: { blocks[index].kind = .header(text: text, level: $0) }
                    )) {
                        Text("H1").tag(1)
                        Text("H2").tag(2)
                        Text("H3").tag(3)
                    }
                    .pickerStyle(.segmented)
                    TextField("Заголовок…", text: Binding(
                        get: { text },
                        set: { blocks[index].kind = .header(text: $0, level: level) }
                    ), axis: .vertical)
                    .font(level == 1 ? .title3.weight(.bold) : .headline)
                    .lineLimit(1...3)
                }

            case .quote(let text, let caption, let alignment):
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Выравнивание", selection: Binding(
                        get: { alignment },
                        set: { blocks[index].kind = .quote(text: text, caption: caption, alignment: $0) }
                    )) {
                        Text("Слева").tag("left")
                        Text("По центру").tag("center")
                    }
                    .pickerStyle(.segmented)
                    TextField("Текст цитаты…", text: Binding(
                        get: { text },
                        set: { blocks[index].kind = .quote(text: $0, caption: caption, alignment: alignment) }
                    ), axis: .vertical)
                    .font(.body.italic())
                    .lineLimit(2...6)
                    TextField("Подпись автора (необязательно)", text: Binding(
                        get: { caption },
                        set: { blocks[index].kind = .quote(text: text, caption: $0, alignment: alignment) }
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

            case .list(let ordered, let items):
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Тип списка", selection: Binding(
                        get: { ordered },
                        set: { blocks[index].kind = .list(ordered: $0, items: items) }
                    )) {
                        Text("Маркированный").tag(false)
                        Text("Нумерованный").tag(true)
                    }
                    .pickerStyle(.segmented)

                    ForEach(Array(items.enumerated()), id: \.offset) { itemIdx, itemText in
                        HStack(spacing: 8) {
                            Text(ordered ? "\(itemIdx + 1)." : "•")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            TextField("Пункт списка…", text: Binding(
                                get: { itemText },
                                set: { newVal in
                                    var updated = items
                                    updated[itemIdx] = newVal
                                    blocks[index].kind = .list(ordered: ordered, items: updated)
                                }
                            ))
                            if items.count > 1 {
                                Button {
                                    var updated = items
                                    updated.remove(at: itemIdx)
                                    blocks[index].kind = .list(ordered: ordered, items: updated)
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Button {
                        var updated = items
                        updated.append("")
                        blocks[index].kind = .list(ordered: ordered, items: updated)
                    } label: {
                        Label("Добавить пункт", systemImage: "plus.circle")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                }

            case .media(let items):
                VStack(alignment: .leading, spacing: 10) {
                    if !items.isEmpty {
                        ArticleMediaGridView(items: items, cornerRadius: 12)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { itemIdx, item in
                                    ZStack(alignment: .topTrailing) {
                                        PosterImage(url: item.imageURL)
                                            .frame(width: 58, height: 58)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        Button {
                                            var updated = items
                                            updated.remove(at: itemIdx)
                                            blocks[index].kind = .media(items: updated)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.white, .black.opacity(0.75))
                                        }
                                        .offset(x: 4, y: -4)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                    Button {
                        mediaTargetBlockID = blockID
                        showsPhotoPicker = true
                    } label: {
                        Label(items.isEmpty ? "Выбрать фото" : "Добавить ещё фото (\(items.count)/10)", systemImage: "photo.badge.plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .disabled(items.count >= 10 || isUploadingMedia)
                }

            case .embed(let embed):
                ArticleBlockView(block: ArticleBlock(id: blockID, type: "embed", presentation: .embed(embed)))

            case .delimiter:
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(Color.secondary.opacity(0.6)).frame(width: 6, height: 6)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
        .padding(14)
        .anixraCardSurface(cornerRadius: 16)
    }

    private func paragraphEditor(blockID: String, index: Int, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Напишите что-нибудь…", text: Binding(
                get: { text },
                set: { blocks[index].kind = .paragraph(text: $0) }
            ), axis: .vertical)
            .font(.body)
            .lineLimit(3...12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    formatChip("B", bold: true) { appendTag("<b>текст</b>", to: index) }
                    formatChip("I", italic: true) { appendTag("<i>текст</i>", to: index) }
                    formatChip("U", underline: true) { appendTag("<u>текст</u>", to: index) }
                    formatChip("S", strike: true) { appendTag("<s>текст</s>", to: index) }
                    formatChip("Ссылка") {
                        linkTitleInput = ""
                        linkURLInput = ""
                        showsLinkDialogForBlockID = blockID
                    }
                    formatChip("#Хэштег") { appendTag(" #тег", to: index) }
                }
            }
        }
    }

    private func formatChip(
        _ title: String,
        bold: Bool = false,
        italic: Bool = false,
        underline: Bool = false,
        strike: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(bold ? .bold : .medium))
                .italic(italic)
                .underline(underline)
                .strikethrough(strike)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    private func appendTag(_ snippet: String, to index: Int) {
        guard blocks.indices.contains(index), case .paragraph(let current) = blocks[index].kind else { return }
        let separator = (current.isEmpty || current.hasSuffix(" ") || snippet.hasPrefix(" ")) ? "" : " "
        blocks[index].kind = .paragraph(text: current + separator + snippet)
    }

    private func insertLinkHTML(into blockID: String, title: String, url: String) {
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty,
              let idx = blocks.firstIndex(where: { $0.id == blockID }),
              case .paragraph(let current) = blocks[idx].kind else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = cleanTitle.isEmpty ? cleanURL : cleanTitle
        let html = "<a href=\"\(cleanURL)\">\(label)</a>"
        let sep = (current.isEmpty || current.hasSuffix(" ")) ? "" : " "
        blocks[idx].kind = .paragraph(text: current + sep + html)
    }

    private func repostTargetBox(_ repost: CommunityArticle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.2.squarepath")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                ProfileAvatar(url: repost.channel?.avatarURL ?? repost.author?.avatarURL, size: 22)
                Text(repost.channel?.title.isEmpty == false ? repost.channel!.title : (repost.author?.login ?? "Репост"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
            }
            ForEach(repost.previewSlice().blocks) { block in
                ArticleBlockView(block: block, isFeedPreview: true)
            }
        }
        .padding(12)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var addBlockToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                addBlockButton("Текст", icon: "text.alignleft") {
                    blocks.append(DraftBlock(kind: .paragraph(text: "")))
                }
                addBlockButton("Фото", icon: "photo") {
                    mediaTargetBlockID = nil
                    showsPhotoPicker = true
                }
                addBlockButton("Заголовок", icon: "textformat.size") {
                    blocks.append(DraftBlock(kind: .header(text: "", level: 3)))
                }
                addBlockButton("Цитата", icon: "text.quote") {
                    blocks.append(DraftBlock(kind: .quote(text: "", caption: "", alignment: "left")))
                }
                addBlockButton("Список", icon: "list.bullet") {
                    blocks.append(DraftBlock(kind: .list(ordered: false, items: [""])))
                }
                addBlockButton("Ссылка", icon: "link") {
                    embedURLInput = ""
                    showsEmbedDialog = true
                }
                addBlockButton("Разделитель", icon: "ellipsis") {
                    blocks.append(DraftBlock(kind: .delimiter))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }

    private func addBlockButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var previewContent: some View {
        let previewBlocks = blocks.compactMap { $0.toPreviewBlock() }
        let doc = ArticlePayload(version: "2.26.5", time: 0, blockCount: previewBlocks.count, blocks: previewBlocks)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ProfileAvatar(url: selectedChannel?.avatarURL ?? environment.session.profile.flatMap { URL(string: $0.avatar) }, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedChannelTitle).font(.subheadline.weight(.semibold))
                        Text("Только что").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if doc.blocks.isEmpty {
                    Text("Добавьте текст или медиа, чтобы увидеть предпросмотр.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ArticleDocumentView(document: doc)
                }
                if let repost = repostTarget {
                    repostTargetBox(repost)
                }
                if isSigned, let login = environment.session.profile?.login {
                    Text("Автор: \(login)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    // MARK: - Networking

    private func bootstrap() async {
        isCheckingEditor = true
        defer { isCheckingEditor = false }

        switch mode {
        case .create(let preselected), .repost(_, let preselected):
            if let resp = try? await environment.api.editorAvailableChannels() {
                availableChannels = resp.channels
                if let preselected {
                    if !availableChannels.contains(where: { $0.id == preselected.id }) {
                        availableChannels.insert(preselected, at: 0)
                    }
                    selectedChannelID = preselected.id
                } else if selectedChannelID == nil {
                    selectedChannelID = availableChannels.first?.id
                }
            }
        case .suggest(let channel):
            availableChannels = [channel]
            selectedChannelID = channel.id
        case .edit(let article):
            selectedChannelID = article.channel?.id
        }

        if let channelID = selectedChannelID {
            await fetchMediaToken(channelID: channelID)
        } else {
            errorMessage = "У вас пока нет блога или канала с правами на публикацию."
        }
    }

    private func fetchMediaToken(channelID: Int) async {
        let isSuggestion: Bool
        let isEdit: Bool
        switch mode {
        case .suggest:
            isSuggestion = true; isEdit = false
        case .edit:
            isSuggestion = false; isEdit = true
        case .create, .repost:
            isSuggestion = false; isEdit = false
        }
        do {
            let response = try await environment.api.channelEditorAvailable(
                channelId: channelID,
                isSuggestion: isSuggestion,
                isEditMode: isEdit
            )
            mediaUploadToken = response.mediaUploadToken
        } catch {
            if case AnixartError.api(let code) = error {
                if code == 4 {
                    errorMessage = "Достигнут дневной лимит публикаций."
                } else if code == 6 {
                    errorMessage = "У вас нет прав на публикацию в этом канале."
                }
            }
        }
    }

    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        defer { photoPickerItems = [] }
        guard let token = mediaUploadToken, !token.isEmpty else {
            errorMessage = "Не удалось получить токен загрузки изображений для этого канала."
            return
        }
        isUploadingMedia = true
        errorMessage = nil
        defer { isUploadingMedia = false }

        var uploaded: [ArticleMediaItem] = []
        for item in items {
            guard let raw = try? await item.loadTransferable(type: Data.self) else { continue }
            let jpeg = UIImage(data: raw)?.jpegData(compressionQuality: 0.85) ?? raw
            do {
                let media = try await environment.api.uploadArticleMedia(imageData: jpeg, mediaUploadToken: token)
                uploaded.append(media)
            } catch {
                errorMessage = descriptiveMessage(for: error)
            }
        }
        guard !uploaded.isEmpty else { return }

        if let targetID = mediaTargetBlockID,
           let idx = blocks.firstIndex(where: { $0.id == targetID }),
           case .media(var existing) = blocks[idx].kind {
            existing.append(contentsOf: uploaded)
            blocks[idx].kind = .media(items: Array(existing.prefix(10)))
        } else {
            blocks.append(DraftBlock(kind: .media(items: Array(uploaded.prefix(10)))))
        }
    }

    private func addEmbed(url: String) async {
        guard let token = mediaUploadToken, !token.isEmpty else {
            errorMessage = "Не удалось получить токен загрузки ссылок для этого канала."
            return
        }
        isResolvingEmbed = true
        errorMessage = nil
        defer { isResolvingEmbed = false }
        do {
            let embed = try await environment.api.fetchArticleEmbed(url: url, mediaUploadToken: token)
            blocks.append(DraftBlock(kind: .embed(embed)))
        } catch {
            errorMessage = "Не удалось загрузить предпросмотр ссылки: \(descriptiveMessage(for: error))"
        }
    }

    private func submit() async {
        guard canSubmit else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let payload = ArticlePayloadDTO(blocks: validBlockDTOs)
        do {
            let response: ArticleCreateEditResponse
            switch mode {
            case .create:
                guard let channelID = selectedChannelID else { return }
                let request = ArticleCreateEditRequest(repostArticleId: nil, payload: payload, isSigned: isSigned)
                response = try await environment.api.createArticle(channelId: channelID, request: request)

            case .repost(let target, _):
                guard let channelID = selectedChannelID else { return }
                // Official APK forwards root repostArticle.id if the target post has no own body.
                let effectiveRepostID = (target.document.blocks.isEmpty && target.repostArticle != nil)
                    ? target.repostArticle!.id
                    : target.id
                let request = ArticleCreateEditRequest(repostArticleId: effectiveRepostID, payload: payload, isSigned: isSigned)
                response = try await environment.api.createArticle(channelId: channelID, request: request)

            case .edit(let article):
                let request = ArticleCreateEditRequest(
                    repostArticleId: article.repostArticle?.id,
                    payload: payload,
                    isSigned: isSigned
                )
                response = try await environment.api.editArticle(articleId: article.id, request: request)

            case .suggest(let channel):
                let request = ArticleSuggestionCreateEditRequest(payload: payload)
                response = try await environment.api.createArticleSuggestion(channelId: channel.id, request: request)
            }

            if response.code == 0 {
                onPublished(response.article)
                dismiss()
            } else if response.code == 13 {
                errorMessage = response.errorMessage
                showsReputationUpgrade = true
            } else {
                errorMessage = response.errorMessage ?? "Не удалось сохранить запись."
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func blockKindLabel(_ kind: DraftBlock.Kind) -> String {
        switch kind {
        case .paragraph: "Текст"
        case .header: "Заголовок"
        case .quote: "Цитата"
        case .list: "Список"
        case .media: "Фото"
        case .embed: "Ссылка"
        case .delimiter: "Разделитель"
        }
    }

    private func blockKindIcon(_ kind: DraftBlock.Kind) -> String {
        switch kind {
        case .paragraph: "text.alignleft"
        case .header: "textformat.size"
        case .quote: "text.quote"
        case .list: "list.bullet"
        case .media: "photo.on.rectangle"
        case .embed: "link"
        case .delimiter: "ellipsis"
        }
    }
}
