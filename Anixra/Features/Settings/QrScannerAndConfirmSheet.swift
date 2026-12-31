import AVFoundation
import SwiftUI
import UIKit

/// Built-in QR scanner accepting only official Anixart / Anixra links
/// (such as TV sign-in `https://anixart-app.com/sign-in/qr?key=...`).
struct QrScannerSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var cameraState: CameraState = .checking
    @State private var rejectedMessage: String?
    @State private var showManualInput = false
    @State private var manualLink = ""
    @State private var isScannerPaused = false

    private enum CameraState: Equatable {
        case checking
        case ready
        case denied
        case unavailable
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                switch cameraState {
                case .checking:
                    ProgressView()
                        .tint(.white)
                case .ready:
                    QrCameraPreview(isPaused: isScannerPaused) { rawValue in
                        handleScanned(rawValue)
                    }
                    .ignoresSafeArea()

                    viewfinderOverlay
                case .denied:
                    unavailableCard(
                        icon: "camera.fill",
                        title: "Нет доступа к камере",
                        message: "Разрешите доступ к камере в Настройках iOS или вставьте ссылку из буфера обмена.",
                        showsSettingsButton: true
                    )
                case .unavailable:
                    unavailableCard(
                        icon: "qrcode.viewfinder",
                        title: "Камера недоступна",
                        message: "На этом устройстве не удалось запустить камеру. Вы можете вставить ссылку QR-кода вручную.",
                        showsSettingsButton: false
                    )
                }

                VStack {
                    Spacer()
                    if let rejectedMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.yellow)
                            Text(rejectedMessage)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .glassEffect(.regular.tint(Color.black.opacity(0.45)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 20)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    GlassEffectContainer(spacing: 12) {
                        HStack(spacing: 12) {
                            Button {
                                pasteFromClipboard()
                            } label: {
                                Label("Из буфера", systemImage: "doc.on.clipboard")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.glass)

                            Button {
                                manualLink = ""
                                showManualInput = true
                            } label: {
                                Label("Ввести ссылку", systemImage: "link")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: rejectedMessage)
            .navigationTitle("Сканер QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
            }
            .task {
                await checkCameraPermission()
            }
            .alert("Открыть ссылку Anixart", isPresented: $showManualInput) {
                TextField("https://anixart-app.com/sign-in/qr?key=...", text: $manualLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Открыть") {
                    handleScanned(manualLink)
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Поддерживаются только ссылки Anixart и Anixra.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var viewfinderOverlay: some View {
        VStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 2.5)
                .frame(width: 248, height: 248)
                .shadow(color: .black.opacity(0.5), radius: 12)

            Text("Наведите камеру на QR-код Anixart")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular.tint(Color.black.opacity(0.4)), in: .capsule)
        }
        .allowsHitTesting(false)
    }

    private func unavailableCard(
        icon: String,
        title: String,
        message: String,
        showsSettingsButton: Bool
    ) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
            if showsSettingsButton {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Открыть Настройки")
                        .foregroundStyle(.white)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.accentColor)
            }
        }
        .padding(24)
        .frame(maxWidth: 320)
        .glassEffect(.regular.tint(Color.black.opacity(0.42)), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(24)
    }

    private func checkCameraPermission() async {
        guard AVCaptureDevice.default(for: .video) != nil else {
            cameraState = .unavailable
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraState = .ready
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraState = granted ? .ready : .denied
        case .denied, .restricted:
            cameraState = .denied
        @unknown default:
            cameraState = .unavailable
        }
    }

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            showRejection("Буфер обмена пуст.")
            return
        }
        handleScanned(raw)
    }

    private func handleScanned(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), AnixartLinkRouter.isAllowedQrTarget(url) else {
            showRejection("Сканер принимает только ссылки Anixart и Anixra.")
            return
        }
        isScannerPaused = true
        rejectedMessage = nil
        AnixraHaptics.success()
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            _ = environment.handleURL(url)
        }
    }

    private func showRejection(_ message: String) {
        AnixraHaptics.warning()
        rejectedMessage = message
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if rejectedMessage == message {
                rejectedMessage = nil
            }
        }
    }
}

/// Confirms or declines a QR sign-in request from a TV or another Anixart client
/// using the verified APK 11.3 endpoints `auth/qr/open`, `confirm`, and `decline`.
struct QrAuthConfirmSheet: View {
    let qrKey: String

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var phase: Phase = .loading
    @State private var deviceName: String?
    @State private var countryCode: String?
    @State private var pin = ""
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @FocusState private var pinFocused: Bool

    private enum Phase: Equatable {
        case loading
        case needsSignIn
        case ready
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch phase {
                case .loading:
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Проверяем QR-код…")
                                .foregroundStyle(.secondary)
                        }
                    }

                case .needsSignIn:
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Сначала войдите в аккаунт")
                                    .font(.headline)
                                Text("Подтверждать вход по QR-коду на телевизоре можно только из авторизованного аккаунта Anixra.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(.vertical, 4)
                    }

                case .failed(let message):
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.secondary)
                        Button("Повторить") {
                            Task { await openSession() }
                        }
                    }

                case .ready:
                    Section {
                        if let deviceName, !deviceName.isEmpty {
                            LabeledContent("Устройство", value: deviceName)
                        }
                        if let countryCode, !countryCode.isEmpty {
                            LabeledContent("Регион", value: countryCode)
                        }
                    } header: {
                        Text("Запрос на вход")
                    } footer: {
                        Text("Введите PIN-код, который отображается на экране телевизора или другого устройства.")
                    }

                    Section("PIN-код с экрана") {
                        TextField("Например, 1234", text: $pin)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .focused($pinFocused)
                    }

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        Button {
                            Task { await confirm() }
                        } label: {
                            HStack {
                                Spacer()
                                if isSubmitting {
                                    ProgressView()
                                } else {
                                    Text("Подтвердить вход")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(trimmedPin.isEmpty || isSubmitting)

                        Button(role: .destructive) {
                            Task { await decline() }
                        } label: {
                            HStack {
                                Spacer()
                                Text("Отклонить запрос")
                                Spacer()
                            }
                        }
                        .disabled(isSubmitting)
                    }
                }
            }
            .navigationTitle("Вход по QR-коду")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        dismiss()
                    }
                }
            }
            .task {
                await openSession()
            }
        }
    }

    private var trimmedPin: String {
        pin.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func openSession() async {
        guard environment.session.isSignedIn else {
            phase = .needsSignIn
            return
        }
        phase = .loading
        errorMessage = nil
        do {
            let response = try await environment.api.openQr(key: qrKey)
            guard response.code == 0 else {
                phase = .failed(message(for: response))
                return
            }
            deviceName = response.device
            countryCode = response.countryCode
            phase = .ready
            pinFocused = true
        } catch {
            phase = .failed(descriptiveMessage(for: error))
        }
    }

    private func confirm() async {
        guard !trimmedPin.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let response = try await environment.api.confirmQr(key: qrKey, pin: trimmedPin)
            if response.code == 0 {
                AnixraHaptics.success()
                environment.toast.success("Вход на устройстве подтверждён")
                dismiss()
            } else {
                AnixraHaptics.error()
                errorMessage = message(for: response)
            }
        } catch {
            AnixraHaptics.error()
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func decline() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let response = try await environment.api.declineQr(key: qrKey)
            if response.code == 0 || response.code == 3 {
                AnixraHaptics.light()
                environment.toast.show("Запрос на вход отклонён", style: .info, icon: "xmark.circle")
                dismiss()
            } else {
                errorMessage = message(for: response)
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func message(for response: QrAuthResponse) -> String {
        switch response.code {
        case 2:
            return "QR-код истёк. Обновите код на телевизоре и отсканируйте снова."
        case 3:
            return "Этот запрос на вход был отклонён."
        case 4:
            return "Слишком много неудачных попыток. Создайте новый QR-код."
        case 5:
            if let left = response.attemptsLeft, left > 0 {
                return "Неверный PIN-код. Осталось попыток: \(left)."
            }
            return "Неверный PIN-код. Проверьте цифры на экране."
        case 6:
            return "Слишком много запросов. Подождите немного и попробуйте снова."
        default:
            return "Не удалось обработать QR-код (код \(response.code))."
        }
    }
}

// MARK: - Swift 6 Safe AVFoundation QR Camera Bridge

private final class QrScannerSessionCoordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "app.anixra.qr.session")
    private let metadataQueue = DispatchQueue(label: "app.anixra.qr.metadata")
    private var isConfigured = false
    private var isPaused = false
    private var lastRejectedValue: String?
    private var lastRejectedAt: Date = .distantPast
    private let onCode: @MainActor (String) -> Void

    init(onCode: @escaping @MainActor (String) -> Void) {
        self.onCode = onCode
    }

    func setPaused(_ paused: Bool) {
        metadataQueue.async { [weak self] in
            self?.isPaused = paused
        }
    }

    func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.session.beginConfiguration()
                if let device = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: self.metadataQueue)
                    if output.availableMetadataObjectTypes.contains(.qr) {
                        output.metadataObjectTypes = [.qr]
                    }
                }
                self.session.commitConfiguration()
                self.isConfigured = true
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !isPaused,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let raw = object.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return
        }
        let now = Date()
        if raw == lastRejectedValue, now.timeIntervalSince(lastRejectedAt) < 2.0 {
            return
        }
        lastRejectedValue = raw
        lastRejectedAt = now
        let handler = onCode
        Task { @MainActor in
            handler(raw)
        }
    }
}

private struct QrCameraPreview: UIViewControllerRepresentable {
    let isPaused: Bool
    let onCode: @MainActor (String) -> Void

    func makeCoordinator() -> QrScannerSessionCoordinator {
        QrScannerSessionCoordinator(onCode: onCode)
    }

    func makeUIViewController(context: Context) -> QrCameraViewController {
        let controller = QrCameraViewController(coordinator: context.coordinator)
        return controller
    }

    func updateUIViewController(_ uiViewController: QrCameraViewController, context: Context) {
        context.coordinator.setPaused(isPaused)
    }
}

private final class QrCameraViewController: UIViewController {
    private let coordinator: QrScannerSessionCoordinator
    private let previewLayer: AVCaptureVideoPreviewLayer

    init(coordinator: QrScannerSessionCoordinator) {
        self.coordinator = coordinator
        self.previewLayer = AVCaptureVideoPreviewLayer(session: coordinator.session)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        coordinator.configureAndStart()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        coordinator.stop()
    }
}
