//
//  HeadlessAudiobookViewController.swift
//  WeDoBooksSDKSample
//
//  Created by Bo Gosmer on 24/02/2026.
//

import Combine
import GoogleCast
import UIKit
import WeDoBooksSDK

final class HeadlessAudiobookViewController: UIViewController, UITextFieldDelegate {
    private enum Constants {
        static let controlHeight: CGFloat = 44
        static let keyboardScrollPadding: CGFloat = 28
    }
    private var isbnField: UITextField = {
        let result = UITextField()
        let placeholder = NSAttributedString(
            string: "ISBN",
            attributes: [.foregroundColor: UIColor.lightGray]
        )
        result.attributedPlaceholder = placeholder
        result.borderStyle = .roundedRect
        result.translatesAutoresizingMaskIntoConstraints = false
        return result
    }()
    

    private var cancellables: Set<AnyCancellable> = []
    private var audiobookCheckout: Checkout?
    private var loadControlsEnabled = true
    private var enteredIsbn: String {
        (isbnField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private let customPlayerProgressEnabled = SampleProgressConfig.customPlayerProgress

    private let scrollView: UIScrollView = {
        let result = UIScrollView()
        result.translatesAutoresizingMaskIntoConstraints = false
        result.alwaysBounceVertical = true
        result.keyboardDismissMode = .interactive
        return result
    }()

    private let contentView: UIView = {
        let result = UIView()
        result.translatesAutoresizingMaskIntoConstraints = false
        return result
    }()

    private let contentStackView: UIStackView = {
        let result = UIStackView()
        result.translatesAutoresizingMaskIntoConstraints = false
        result.axis = .vertical
        result.spacing = 12
        result.alignment = .fill
        return result
    }()

    private let startPositionField = HeadlessAudiobookViewController.makeNumberField(
        placeholder: "Start position in seconds",
        defaultValue: "0"
    )

    private let seekPositionField = HeadlessAudiobookViewController.makeNumberField(
        placeholder: "Seek target in seconds",
        defaultValue: "30"
    )

    private let playbackRateField = HeadlessAudiobookViewController.makeNumberField(
        placeholder: "Playback rate",
        defaultValue: "1.0"
    )

    private let loadBookButton = UIButton(title: "Load book")
    private let loadSampleButton = UIButton(title: "Load sample")
    private let playButton = UIButton(title: "Play")
    private let pauseButton = UIButton(title: "Pause")
    private let seekButton = UIButton(title: "Seek")
    private let setRateButton = UIButton(title: "Set rate")
    private let refreshMetricsButton = UIButton(title: "Refresh position/duration")

    private let downloadButton = UIButton(title: "Download")
    private let removeDownloadButton = UIButton(title: "Remove download")
    private let downloadStatusButton = UIButton(title: "Get download status")
    private let getChaptersButton = UIButton(title: "Get chapters")
    private let stopCastingButton = UIButton(title: "Stop casting")

    private let checkoutLabel = HeadlessAudiobookViewController.makeStatusLabel("Checkout: not loaded")
    private let stateLabel = HeadlessAudiobookViewController.makeStatusLabel("State: not loaded")
    private let positionLabel = HeadlessAudiobookViewController.makeStatusLabel("Position: n/a")
    private let durationLabel = HeadlessAudiobookViewController.makeStatusLabel("Duration: n/a")
    private let downloadStatusLabel = HeadlessAudiobookViewController.makeStatusLabel("Download statuses: n/a")
    private let castLabel = HeadlessAudiobookViewController.makeStatusLabel("Casting: no")

    private lazy var numberInputAccessoryToolbar: UIToolbar = {
        let toolbar = UIToolbar()
        toolbar.sizeToFit()
        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(doneEditingTapped)),
        ]
        return toolbar
    }()

    private lazy var backgroundDismissTapGesture: UITapGestureRecognizer = {
        let gesture = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        gesture.cancelsTouchesInView = false
        return gesture
    }()

    private let eventLogView: UITextView = {
        let result = UITextView()
        result.translatesAutoresizingMaskIntoConstraints = false
        result.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        result.backgroundColor = .secondarySystemBackground
        result.textColor = .label
        result.isEditable = false
        result.isScrollEnabled = true
        result.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        result.text = ""
        return result
    }()

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        [.portrait]
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Headless"
        view.backgroundColor = .systemBackground
        navigationController?.navigationBar.tintColor = .label

        setupCastButton()
        setupViewHierarchy()
        setupKeyboardHandling()
        setupControlActions()
        setupBindings()
        configureStartPositionFieldForProgressMode()

        do {
            let rate = try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .currentRate()
            let roundedValue = round(rate * 10) / 10.0
            playbackRateField.text = "\(roundedValue)"
        } catch {
            print("Error when setting current rate: \(error)")
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hydrateLoadedSessionState()
        updateCastState(WeDoBooksFacade.shared.headlessAudioPlayer.isCasting)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            WeDoBooksFacade.shared.bookOperations.stopAudioPlayer()
        }
    }

    private func setupCastButton() {
        guard GCKCastContext.isSharedInstanceInitialized() else { return }
        let castButton = GCKUICastButton(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
        castButton.tintColor = .label
        navigationItem.rightBarButtonItem = UIBarButtonItem(customView: castButton)
    }

    private func setupViewHierarchy() {
        view.addSubview(scrollView)
        scrollView.addSubview(contentView)
        contentView.addSubview(contentStackView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        NSLayoutConstraint.activate([
            contentView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
        ])

        NSLayoutConstraint.activate([
            contentStackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            contentStackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            contentStackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            contentStackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),
        ])

        let transportButtonsRow = makeButtonRow(buttons: [playButton, pauseButton])
        let offlineButtonsRow = makeButtonRow(buttons: [downloadButton, removeDownloadButton])
        let loadButtonsRow = makeButtonRow(buttons: [loadBookButton, loadSampleButton])

        [
            isbnField,
            HeadlessAudiobookViewController.makeSectionLabel("Load"),
            startPositionField,
            loadButtonsRow,
            checkoutLabel,
            stateLabel,

            HeadlessAudiobookViewController.makeSectionLabel("Transport"),
            transportButtonsRow,
            seekPositionField,
            seekButton,
            playbackRateField,
            setRateButton,
            refreshMetricsButton,
            positionLabel,
            durationLabel,

            HeadlessAudiobookViewController.makeSectionLabel("Offline"),
            offlineButtonsRow,
            downloadStatusButton,
            downloadStatusLabel,

            HeadlessAudiobookViewController.makeSectionLabel("Chapters"),
            getChaptersButton,

            HeadlessAudiobookViewController.makeSectionLabel("Chromecast"),
            castLabel,
            stopCastingButton,

            HeadlessAudiobookViewController.makeSectionLabel("Events"),
            eventLogView,
        ].forEach(contentStackView.addArrangedSubview)

        [
            startPositionField,
            seekPositionField,
            playbackRateField,
        ].forEach {
            $0.heightAnchor.constraint(equalToConstant: Constants.controlHeight).isActive = true
        }

        scrollView.contentInset.bottom = 20
        scrollView.verticalScrollIndicatorInsets.bottom = 20
        
        [
            seekButton,
            setRateButton,
            refreshMetricsButton,
            downloadStatusButton,
            getChaptersButton,
            stopCastingButton,
        ].forEach {
            $0.heightAnchor.constraint(equalToConstant: Constants.controlHeight).isActive = true
        }

        eventLogView.heightAnchor.constraint(equalToConstant: 220).isActive = true
    }

    private func setupKeyboardHandling() {
        view.addGestureRecognizer(backgroundDismissTapGesture)

        [
            startPositionField,
            seekPositionField,
            playbackRateField,
        ].forEach {
            $0.inputAccessoryView = numberInputAccessoryToolbar
            $0.delegate = self
        }
    }

    private func hydrateLoadedSessionState() {
        if let loadedCheckout = WeDoBooksFacade.shared.headlessAudioPlayer.loadedBook() {
            audiobookCheckout = loadedCheckout
            checkoutLabel.text = "Checkout: \(loadedCheckout.title) (\(loadedCheckout.materialId))"
            if stateLabel.text == "State: not loaded" {
                stateLabel.text = "State: loaded (awaiting runtime update)"
            }
            refreshMetrics(logResult: false, logErrors: false)
            return
        }

        audiobookCheckout = nil
        checkoutLabel.text = "Checkout: not loaded"
        stateLabel.text = "State: not loaded"
        positionLabel.text = "Position: n/a"
        durationLabel.text = "Duration: n/a"
        downloadStatusLabel.text = "Download statuses: n/a"
    }

    private func setupControlActions() {
        isbnField.addTarget(self, action: #selector(isbnFieldChanged), for: .editingChanged)
        loadBookButton.addTarget(self, action: #selector(loadBookTapped), for: .touchUpInside)
        loadSampleButton.addTarget(self, action: #selector(loadSampleTapped), for: .touchUpInside)
        playButton.addTarget(self, action: #selector(playTapped), for: .touchUpInside)
        pauseButton.addTarget(self, action: #selector(pauseTapped), for: .touchUpInside)
        seekButton.addTarget(self, action: #selector(seekTapped), for: .touchUpInside)
        setRateButton.addTarget(self, action: #selector(setRateTapped), for: .touchUpInside)
        refreshMetricsButton.addTarget(self, action: #selector(refreshMetricsTapped), for: .touchUpInside)
        downloadButton.addTarget(self, action: #selector(downloadTapped), for: .touchUpInside)
        removeDownloadButton.addTarget(self, action: #selector(removeDownloadTapped), for: .touchUpInside)
        downloadStatusButton.addTarget(self, action: #selector(downloadStatusTapped), for: .touchUpInside)
        getChaptersButton.addTarget(self, action: #selector(getChaptersTapped), for: .touchUpInside)
        stopCastingButton.addTarget(self, action: #selector(stopCastingTapped), for: .touchUpInside)
    }

    @objc
    private func isbnFieldChanged() {
        setLoadControlsEnabled(loadControlsEnabled)
    }

    @objc
    private func backgroundTapped() {
        view.endEditing(true)
    }

    @objc
    private func doneEditingTapped() {
        view.endEditing(true)
    }

    private func setupBindings() {
        WeDoBooksFacade.shared
            .headlessAudioPlayer
            .onStateChange
            .sink { [weak self] state in
                self?.stateLabel.text = "State: \(state)"
                self?.setLoadControlsEnabled(state != .buffering)
                self?.appendLog("state changed: \(state)")
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .headlessAudioPlayer
            .onError
            .sink { [weak self] error in
                switch error {
                case .streamDiedOffline:
                    self?.appendLog("headless onError: streamDiedOffline — played/seeked past the buffer offline; reloads on reconnect")
                default:
                    self?.appendLog("headless onError emitted: \(Self.headlessErrorMessage(error))")
                }
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .headlessAudioPlayer
            .onCastStateChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isCasting in
                self?.updateCastState(isCasting)
                self?.appendLog("cast state changed: \(isCasting ? "casting" : "not casting")")
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .headlessAudioPlayer
            .onCastTransferStarted
            .receive(on: DispatchQueue.main)
            .sink { [weak self] transfer in
                self?.appendLog("cast transfer started: \(self?.formattedCastTransfer(transfer) ?? "n/a")")
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .headlessAudioPlayer
            .onCastTransferCompleted
            .receive(on: DispatchQueue.main)
            .sink { [weak self] transfer in
                self?.appendLog("cast transfer completed: \(self?.formattedCastTransfer(transfer) ?? "n/a")")
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .storageOperations
            .onError
            .sink { [weak self] error in
                self?.appendLog("storage onError emitted: \(error)")
            }
            .store(in: &cancellables)

        WeDoBooksFacade.shared
            .storageOperations
            .downloadStatuses
            .sink { [weak self] statuses in
                let formattedStatuses = self?.formattedDownloadStatuses(statuses) ?? "n/a"
                self?.downloadStatusLabel.text = "Download statuses: \(formattedStatuses)"
                self?.appendLog("storage downloadStatuses emitted: \(formattedStatuses)")
            }
            .store(in: &cancellables)
    }

    @objc
    private func loadBookTapped() {
        // Only supply a start position when custom player progress is enabled. Otherwise the SDK
        // restores its own saved bookmark and rejects a supplied position, so we omit it.
        let startPosition: Double?
        if customPlayerProgressEnabled {
            guard let value = readDouble(from: startPositionField, fieldName: "start position") else {
                return
            }
            startPosition = value
        } else {
            startPosition = nil
        }

        Task { @MainActor in
            guard let checkout = await ensureDemoAudiobookCheckout() else { return }

            do {
                try await WeDoBooksFacade.shared
                    .headlessAudioPlayer
                    .loadBook(book: checkout, startPosition: startPosition)
                checkoutLabel.text = "Checkout: \(checkout.title) (\(checkout.materialId))"
                let startDescription = startPosition.map { "\($0)" } ?? "saved bookmark"
                appendLog("loadBook succeeded (isbn: \(checkout.materialId), start: \(startDescription))")
            } catch {
                appendLog("loadBook failed: \(Self.headlessErrorMessage(error))")
            }
        }
    }

    @objc
    private func loadSampleTapped() {
        let isbn = enteredIsbn
        Task { @MainActor in
            do {
                try await WeDoBooksFacade.shared
                    .headlessAudioPlayer
                    .loadSample(for: isbn)
                checkoutLabel.text = "Checkout: sample (\(isbn))"
                appendLog("loadSample requested (isbn: \(isbn))")
            } catch {
                appendLog("loadSample failed: \(Self.headlessErrorMessage(error))")
            }
        }
    }

    @objc
    private func playTapped() {
        do {
            try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .play()
            appendLog("play() called")
        } catch {
            appendLog("play() failed: \(error)")
        }
    }

    @objc
    private func pauseTapped() {
        do {
            try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .pause()
            appendLog("pause() called")
        } catch {
            appendLog("pause() failed: \(error)")
        }
    }

    @objc
    private func seekTapped() {
        guard let seconds = readDouble(from: seekPositionField, fieldName: "seek target") else {
            return
        }

        do {
            try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .seek(to: seconds)
            appendLog("seek(to:) called with \(seconds)")
        } catch {
            appendLog("seek(to:) failed: \(error)")
        }
    }

    @objc
    private func setRateTapped() {
        guard let rate = readFloat(from: playbackRateField, fieldName: "playback rate") else {
            return
        }

        do {
            try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .setRate(multiplier: rate)
            appendLog("setRate(multiplier:) called with \(rate)")
        } catch {
            appendLog("setRate(multiplier:) failed: \(error)")
        }
    }

    @objc
    private func refreshMetricsTapped() {
        refreshMetrics(logResult: true)
    }

    @objc
    private func downloadTapped() {
        Task { @MainActor in
            guard let checkout = await ensureDemoAudiobookCheckout() else { return }

            do {
                try WeDoBooksFacade.shared
                    .storageOperations
                    .download(book: checkout)
                appendLog("download(book:) requested")
            } catch {
                appendLog("download(book:) failed: \(error)")
            }
        }
    }

    @objc
    private func removeDownloadTapped() {
        Task { @MainActor in
            guard let checkout = await ensureDemoAudiobookCheckout() else { return }

            do {
                try WeDoBooksFacade.shared
                    .storageOperations
                    .removeDownload(isbn: checkout.materialId)
                appendLog("removeDownload(isbn:) succeeded")
            } catch {
                appendLog("removeDownload(isbn:) failed: \(error)")
            }
        }
    }

    @objc
    private func getChaptersTapped() {
        let isbn = enteredIsbn
        Task { @MainActor in
            do {
                let chapters = try await WeDoBooksFacade.shared
                    .bookOperations
                    .getAudiobookChapters(for: isbn)
                if chapters.isEmpty {
                    appendLog("getAudiobookChapters -> no chapter metadata (isbn: \(isbn))")
                } else {
                    let preview = chapters
                        .map { "{ title: \($0.title), offset_seconds: \($0.offsetSeconds) }" }
                        .joined(separator: ", ")
                    appendLog("getAudiobookChapters -> { chapters: [\(preview)] }")
                }
            } catch {
                appendLog("getAudiobookChapters failed: \(error)")
            }
        }
    }

    @objc
    private func stopCastingTapped() {
        do {
            try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .stopCasting()
            appendLog("stopCasting() called")
        } catch {
            appendLog("stopCasting() failed: \(error)")
        }
    }

    private static func headlessErrorMessage(_ error: Error) -> String {
        guard let error = error as? HeadlessAudiobookError else { return "\(error)" }
        switch error {
        case .castLoadRejected:
            return "castLoadRejected — the Chromecast receiver did not accept the book"
        case .castLoadTimedOut:
            return "castLoadTimedOut — the receiver did not confirm the book within 15 s, continuing on this device"
        case .castSessionEnded:
            return "castSessionEnded — the Chromecast session ended before the receiver confirmed the book"
        case .loadReplaced:
            return "loadReplaced — a later load or an unload replaced this call"
        case .underlyingError(let underlying):
            return "underlyingError: \(underlying)"
        default:
            return "\(error)"
        }
    }

    private func formattedCastTransfer(_ transfer: CastTransfer) -> String {
        let direction = transfer.toCast ? "device -> cast" : "cast -> device"
        let title = transfer.checkout?.title ?? "none"
        return "\(direction), checkout: \(title), position: \(transfer.position), playWhenReady: \(transfer.playWhenReady)"
    }

    private func updateCastState(_ isCasting: Bool) {
        castLabel.text = "Casting: \(isCasting ? "yes" : "no")"
    }

    @objc
    private func downloadStatusTapped() {
        Task { @MainActor in
            guard let checkout = await ensureDemoAudiobookCheckout() else { return }

            do {
                let status = try WeDoBooksFacade.shared
                    .storageOperations
                    .downloadStatus(book: checkout)
                downloadStatusLabel.text = "Download statuses: \(checkout.materialId): \(status)"
                appendLog("downloadStatus(book:) -> \(status)")
            } catch {
                appendLog("downloadStatus(book:) failed: \(error)")
            }
        }
    }

    @MainActor
    private func ensureDemoAudiobookCheckout() async -> Checkout? {
        let isbn = enteredIsbn
        if let audiobookCheckout, isbn.isEmpty || audiobookCheckout.materialId == isbn {
            return audiobookCheckout
        }

        appendLog("requesting checkout for audiobook ISBN \(isbn)")
        let checkoutResult = await WeDoBooksFacade.shared
            .bookOperations
            .checkoutBook(with: isbn)

        switch checkoutResult {
        case .success(let checkout):
            audiobookCheckout = checkout
            appendLog("checkout loaded for ISBN \(checkout.materialId)")
            return checkout
        case .failure(let error):
            appendLog("checkout failed: \(error)")
            return nil
        }
    }

    private func refreshMetrics(logResult: Bool, logErrors: Bool = true) {
        do {
            let position = try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .currentPosition()
            let duration = try WeDoBooksFacade.shared
                .headlessAudioPlayer
                .duration()

            positionLabel.text = "Position: \(String(format: "%.2f", position)) s"
            durationLabel.text = "Duration: \(String(format: "%.2f", duration)) s"

            if logResult {
                appendLog("currentPosition/duration refreshed (\(position), \(duration))")
            }
        } catch {
            if logErrors {
                appendLog("currentPosition/duration failed: \(error)")
            }
        }
    }

    private func readDouble(from field: UITextField, fieldName: String) -> Double? {
        guard let text = field.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            appendLog("invalid \(fieldName): value is empty")
            return nil
        }

        guard let value = Double(text) else {
            appendLog("invalid \(fieldName): '\(text)' is not a number")
            return nil
        }

        return value
    }

    private func readFloat(from field: UITextField, fieldName: String) -> Float? {
        guard let text = field.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            appendLog("invalid \(fieldName): value is empty")
            return nil
        }

        guard let value = Float(text) else {
            appendLog("invalid \(fieldName): '\(text)' is not a number")
            return nil
        }

        return value
    }

    private func formattedDownloadStatuses(_ statuses: [String: StorageDownloadStatus]) -> String {
        guard statuses.isEmpty == false else {
            return "n/a"
        }

        return statuses.keys.sorted().compactMap { isbn in
            guard let status = statuses[isbn] else { return nil }
            return "\(isbn): \(status)"
        }
        .joined(separator: ", ")
    }

    private func appendLog(_ message: String) {
        print(message)

        if eventLogView.text.isEmpty {
            eventLogView.text = message
        } else {
            eventLogView.text.append("\n\(message)")
        }

        let location = max(eventLogView.text.count - 1, 0)
        eventLogView.scrollRangeToVisible(NSRange(location: location, length: 1))
    }

    private func configureStartPositionFieldForProgressMode() {
        guard !customPlayerProgressEnabled else { return }
        startPositionField.isEnabled = false
        startPositionField.text = ""
        startPositionField.placeholder = "Start position (enable custom player progress)"
    }

    private func setLoadControlsEnabled(_ isEnabled: Bool) {
        loadControlsEnabled = isEnabled
        let hasIsbn = !enteredIsbn.isEmpty
        loadBookButton.isEnabled = isEnabled && hasIsbn
        loadSampleButton.isEnabled = isEnabled && hasIsbn
        // The start-position field only applies with custom player progress enabled; when it's
        // disabled the SDK restores its saved bookmark and rejects a supplied position.
        startPositionField.isEnabled = isEnabled && customPlayerProgressEnabled
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let fieldFrameInScroll = scrollView.convert(textField.bounds, from: textField)
            let targetRect = fieldFrameInScroll.insetBy(dx: 0, dy: -Constants.keyboardScrollPadding)
            scrollView.scrollRectToVisible(targetRect, animated: true)
        }
    }

    private func makeButtonRow(buttons: [UIButton]) -> UIStackView {
        let result = UIStackView(arrangedSubviews: buttons)
        result.axis = .horizontal
        result.spacing = 12
        result.distribution = .fillEqually

        buttons.forEach {
            $0.heightAnchor.constraint(equalToConstant: Constants.controlHeight).isActive = true
        }

        return result
    }

    private static func makeSectionLabel(_ text: String) -> UILabel {
        let result = UILabel()
        result.font = UIFont.systemFont(ofSize: 20, weight: .semibold)
        result.text = text
        result.textColor = .label
        return result
    }

    private static func makeStatusLabel(_ text: String) -> UILabel {
        let result = UILabel()
        result.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        result.textColor = .secondaryLabel
        result.numberOfLines = 0
        result.text = text
        return result
    }

    private static func makeNumberField(placeholder: String, defaultValue: String) -> UITextField {
        let result = UITextField()
        result.translatesAutoresizingMaskIntoConstraints = false
        result.borderStyle = .roundedRect
        result.keyboardType = .decimalPad
        result.placeholder = placeholder
        result.text = defaultValue
        return result
    }
}
