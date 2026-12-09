import AVFoundation
import Capacitor
import Foundation
import MobileCoreServices
import PhotosUI
import UniformTypeIdentifiers

/**
 * Please read the Capacitor iOS Plugin Development Guide
 * here: https://capacitorjs.com/docs/plugins/ios
 */
@objc(CapgoFilePickerPlugin)
public class CapgoFilePickerPlugin: CAPPlugin, CAPBridgedPlugin {
    private let pluginVersion: String = "9.0.1"
    public let identifier = "CapgoFilePickerPlugin"
    public let jsName = "CapgoFilePicker"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "pickFiles", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickImages", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickVideos", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickMedia", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pickDirectory", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "convertHeicToJpeg", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "copyFile", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "checkPermissions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "requestPermissions", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getPluginVersion", returnType: CAPPluginReturnPromise)
    ]

    private var pendingCall: CAPPluginCall?
    private var activePickToken: UUID?
    private var readData: Bool = false
    private var skipTranscoding: Bool = false
    private var copyTimeoutMs: Int = PickFailureSupport.defaultCopyTimeoutMs

    // MARK: - Pick Files

    @objc func pickFiles(_ call: CAPPluginCall) {
        let types = call.getArray("types", String.self) ?? []
        let limit = call.getInt("limit") ?? 0
        readData = call.getBool("readData") ?? false
        copyTimeoutMs = PickFailureSupport.normalizeCopyTimeout(call.getInt("copyTimeoutMs"))

        DispatchQueue.main.async {
            self.pendingCall = call
            self.activePickToken = UUID()
            let documentTypes = self.convertToUTTypes(from: types)
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: documentTypes, asCopy: true)
            picker.delegate = self
            picker.allowsMultipleSelection = limit != 1
            self.bridge?.viewController?.present(picker, animated: true)
        }
    }

    // MARK: - Pick Images

    @objc func pickImages(_ call: CAPPluginCall) {
        pickMedia(call, filter: .images)
    }

    // MARK: - Pick Videos

    @objc func pickVideos(_ call: CAPPluginCall) {
        pickMedia(call, filter: .videos)
    }

    // MARK: - Pick Media

    @objc func pickMedia(_ call: CAPPluginCall) {
        pickMedia(call, filter: nil)
    }

    private func pickMedia(_ call: CAPPluginCall, filter: PHPickerFilter?) {
        let limit = call.getInt("limit") ?? 0
        readData = call.getBool("readData") ?? false
        skipTranscoding = call.getBool("skipTranscoding") ?? false
        let ordered = call.getBool("ordered") ?? false
        copyTimeoutMs = PickFailureSupport.normalizeCopyTimeout(call.getInt("copyTimeoutMs"))

        DispatchQueue.main.async {
            self.pendingCall = call
            self.activePickToken = UUID()
            var config = PHPickerConfiguration(photoLibrary: .shared())
            config.selectionLimit = limit
            if let filter = filter {
                config.filter = filter
            } else {
                config.filter = .any(of: [.images, .videos])
            }
            if #available(iOS 15.0, *), ordered {
                config.selection = .ordered
            }
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            self.bridge?.viewController?.present(picker, animated: true)
        }
    }

    // MARK: - Pick Directory

    @objc func pickDirectory(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            self.pendingCall = call
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            self.bridge?.viewController?.present(picker, animated: true)
        }
    }

    // MARK: - Convert HEIC to JPEG

    @objc func convertHeicToJpeg(_ call: CAPPluginCall) {
        guard let path = call.getString("path") else {
            call.reject("path is required")
            return
        }
        let quality = call.getFloat("quality") ?? 0.9

        DispatchQueue.global(qos: .userInitiated).async {
            let url = URL(fileURLWithPath: path)
            guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
                call.reject("Failed to load image")
                return
            }

            let uiImage = UIImage(cgImage: cgImage)
            guard let jpegData = uiImage.jpegData(compressionQuality: CGFloat(quality)) else {
                call.reject("Failed to convert to JPEG")
                return
            }

            let outputPath = path.replacingOccurrences(of: ".heic", with: ".jpg", options: .caseInsensitive)
            let outputURL = URL(fileURLWithPath: outputPath)

            do {
                try jpegData.write(to: outputURL)
                call.resolve(["path": outputPath])
            } catch {
                call.reject("Failed to write JPEG: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Copy File

    @objc func copyFile(_ call: CAPPluginCall) {
        guard let from = call.getString("from"), let to = call.getString("to") else {
            call.reject("from and to are required")
            return
        }
        let overwrite = call.getBool("overwrite") ?? false

        DispatchQueue.global(qos: .userInitiated).async {
            let fileManager = FileManager.default
            let fromURL = URL(fileURLWithPath: from)
            let toURL = URL(fileURLWithPath: to)

            do {
                if fileManager.fileExists(atPath: to) {
                    if overwrite {
                        try fileManager.removeItem(at: toURL)
                    } else {
                        call.reject("Destination file already exists")
                        return
                    }
                }
                try fileManager.copyItem(at: fromURL, to: toURL)
                call.resolve()
            } catch {
                call.reject("Failed to copy file: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Permissions

    override public func checkPermissions(_ call: CAPPluginCall) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        call.resolve(["readExternalStorage": permissionStateString(from: status)])
    }

    override public func requestPermissions(_ call: CAPPluginCall) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            call.resolve(["readExternalStorage": self.permissionStateString(from: status)])
        }
    }

    private func permissionStateString(from status: PHAuthorizationStatus) -> String {
        switch status {
        case .authorized, .limited:
            return "granted"
        case .denied, .restricted:
            return "denied"
        case .notDetermined:
            return "prompt"
        @unknown default:
            return "prompt"
        }
    }

    // MARK: - Plugin Version

    @objc func getPluginVersion(_ call: CAPPluginCall) {
        call.resolve(["version": self.pluginVersion])
    }

    // MARK: - Helpers

    private func convertToUTTypes(from types: [String]) -> [UTType] {
        if types.isEmpty {
            return [.item]
        }
        var utTypes: [UTType] = []
        for type in types {
            if type == "*/*" {
                return [.item]
            } else if type.hasSuffix("/*") {
                let prefix = String(type.dropLast(2))
                switch prefix {
                case "image":
                    utTypes.append(.image)
                case "video":
                    utTypes.append(.movie)
                case "audio":
                    utTypes.append(.audio)
                case "text":
                    utTypes.append(.text)
                default:
                    utTypes.append(.item)
                }
            } else if type.hasPrefix(".") {
                if let utType = UTType(filenameExtension: String(type.dropFirst())) {
                    utTypes.append(utType)
                }
            } else if let utType = UTType(mimeType: type) {
                utTypes.append(utType)
            }
        }
        return utTypes.isEmpty ? [.item] : utTypes
    }

    private func getFileInfo(from url: URL, readData: Bool, displayName: String? = nil) throws -> [String: Any] {
        var result: [String: Any] = [
            "name": displayName ?? url.lastPathComponent,
            "path": url.path
        ]

        if let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType {
            result["mimeType"] = mimeType
        } else {
            result["mimeType"] = "application/octet-stream"
        }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attributes[.size] as? Int64 {
                result["size"] = size
            }
            if let modifiedDate = attributes[.modificationDate] as? Date {
                result["modifiedAt"] = Int64(modifiedDate.timeIntervalSince1970 * 1000)
            }
        } catch {
            throw error
        }

        if readData {
            let data = try Data(contentsOf: url)
            result["data"] = data.base64EncodedString()
        }

        if let mimeType = result["mimeType"] as? String, mimeType.hasPrefix("image/") {
            if let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil),
               let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any] {
                if let width = properties[kCGImagePropertyPixelWidth as String] as? Int {
                    result["width"] = width
                }
                if let height = properties[kCGImagePropertyPixelHeight as String] as? Int {
                    result["height"] = height
                }
            }
        }

        return result
    }

    private func assertBeforeDeadline(_ deadline: ItemDeadline) throws {
        try deadline.assertNotExpired()
    }

    private func getFileInfoRespectingDeadline(
        from url: URL,
        readData: Bool,
        displayName: String?,
        deadline: ItemDeadline
    ) throws -> [String: Any] {
        var output: Result<[String: Any], Error>?
        let outputLock = NSLock()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            do {
                let info = try self.getFileInfo(from: url, readData: readData, displayName: displayName)
                outputLock.lock()
                output = .success(info)
                outputLock.unlock()
            } catch {
                outputLock.lock()
                output = .failure(error)
                outputLock.unlock()
            }
        }
        let remaining = deadline.remaining
        if group.wait(timeout: .now() + remaining) == .timedOut {
            throw PickLoadError.timeout
        }
        outputLock.lock()
        let result = output
        outputLock.unlock()
        guard let result else {
            throw PickLoadError.missingFile
        }
        return try result.get()
    }

    private func loadProviderStableFile(
        itemProvider: NSItemProvider,
        typeIdentifier: String,
        deadline: ItemDeadline,
        delivery: ProviderDeliveryRecord
    ) -> Result<URL, Error> {
        let semaphore = DispatchSemaphore(value: 0)
        let stateLock = NSLock()
        var waiterFinished = false
        var loadResult: Result<URL, Error>?

        // Every write of loadResult happens under stateLock and only while the waiter is still waiting.
        func publishFailure(_ error: Error) {
            stateLock.lock()
            if !waiterFinished {
                loadResult = .failure(error)
            }
            stateLock.unlock()
        }

        itemProvider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
            var discardStable: URL?
            defer {
                if let discardStable = discardStable {
                    self.removeTemporaryCopy(at: discardStable)
                }
                stateLock.lock()
                let shouldSignal = !waiterFinished
                stateLock.unlock()
                if shouldSignal {
                    semaphore.signal()
                }
            }

            stateLock.lock()
            let lateCallback = waiterFinished
            stateLock.unlock()

            if lateCallback {
                return
            }

            if let error = error {
                publishFailure(error)
                return
            }

            guard let providerURL = url else {
                publishFailure(PickLoadError.missingFile)
                return
            }

            // From here a failure can still be named after the file the provider delivered.
            delivery.record(providerURL)

            if deadline.isExpired {
                publishFailure(PickLoadError.timeout)
                return
            }

            do {
                try self.assertBeforeDeadline(deadline)
                let stableURL = try self.stableCopyURL(from: providerURL)
                // Own the copy until the waiter takes it, so every failure path below deletes it.
                discardStable = stableURL
                try self.assertBeforeDeadline(deadline)

                stateLock.lock()
                if !waiterFinished {
                    loadResult = .success(stableURL)
                    discardStable = nil
                }
                stateLock.unlock()
            } catch {
                publishFailure(error)
            }
        }

        let remaining = deadline.remaining
        if remaining <= 0 {
            stateLock.lock()
            waiterFinished = true
            let unclaimedResult = loadResult
            stateLock.unlock()
            // A copy handed over right before the timeout has no caller left to clean it up.
            if case .success(let unclaimedURL)? = unclaimedResult {
                removeTemporaryCopy(at: unclaimedURL)
            }
            return .failure(PickLoadError.timeout)
        }

        if semaphore.wait(timeout: .now() + remaining) == .timedOut {
            stateLock.lock()
            waiterFinished = true
            let unclaimedResult = loadResult
            stateLock.unlock()
            // A copy handed over right before the timeout has no caller left to clean it up.
            if case .success(let unclaimedURL)? = unclaimedResult {
                removeTemporaryCopy(at: unclaimedURL)
            }
            return .failure(PickLoadError.timeout)
        }

        stateLock.lock()
        waiterFinished = true
        let finalResult = loadResult
        stateLock.unlock()

        if let finalResult = finalResult {
            return finalResult
        }

        return .failure(PickLoadError.missingFile)
    }

    private func removeTemporaryCopy(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private func enrichVideoMetadata(fileInfo: inout [String: Any], from url: URL) {
        if let mimeType = fileInfo["mimeType"] as? String, mimeType.hasPrefix("video/") {
            let asset = AVURLAsset(url: url)
            let duration = CMTimeGetSeconds(asset.duration)
            if duration.isFinite {
                fileInfo["duration"] = duration
            }
            if let track = asset.tracks(withMediaType: .video).first {
                let bounds = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
                fileInfo["width"] = Int(abs(bounds.width.rounded()))
                fileInfo["height"] = Int(abs(bounds.height.rounded()))
            }
        }
    }

    private func stableCopyURL(from url: URL) throws -> URL {
        let tempDir = FileManager.default.temporaryDirectory
        let tempURL = tempDir.appendingPathComponent(UUID().uuidString + "_" + url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: tempURL)
        return tempURL
    }
}

// MARK: - UIDocumentPickerDelegate

extension CapgoFilePickerPlugin: UIDocumentPickerDelegate {
    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let call = pendingCall else { return }
        pendingCall = nil

        // Check if this was a directory picker
        if urls.count == 1, urls[0].hasDirectoryPath {
            let granted = urls[0].startAccessingSecurityScopedResource()
            if granted {
                call.resolve(["path": urls[0].path])
                urls[0].stopAccessingSecurityScopedResource()
            } else {
                call.resolve(["path": urls[0].path])
            }
            return
        }

        let shouldReadData = readData
        let timeoutMs = copyTimeoutMs
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var files: [[String: Any]] = []
            var failures: [[String: Any]] = []
            let itemTimeout = TimeInterval(timeoutMs) / 1000.0

            for (index, url) in urls.enumerated() {
                let deadline = ItemDeadline(budgetSeconds: itemTimeout)
                let displayName = url.lastPathComponent
                let granted = url.startAccessingSecurityScopedResource()
                defer {
                    if granted {
                        url.stopAccessingSecurityScopedResource()
                    }
                }

                do {
                    try self.assertBeforeDeadline(deadline)
                    var fileInfo: [String: Any]
                    if shouldReadData {
                        fileInfo = try self.getFileInfoRespectingDeadline(
                            from: url,
                            readData: true,
                            displayName: displayName,
                            deadline: deadline
                        )
                    } else {
                        fileInfo = try self.getFileInfo(from: url, readData: false, displayName: displayName)
                    }
                    try self.assertBeforeDeadline(deadline)
                    self.enrichVideoMetadata(fileInfo: &fileInfo, from: url)
                    try self.assertBeforeDeadline(deadline)
                    files.append(fileInfo)
                } catch {
                    // The picker was opened with asCopy, so this URL is an app-local copy that
                    // callers never receive on failure. Delete it so failed picks do not pile up.
                    self.removeTemporaryCopy(at: url)
                    failures.append(
                        PickFailureSupport.failurePayload(
                            index: index,
                            name: displayName,
                            reason: PickFailureSupport.reason(for: error),
                            message: PickFailureSupport.message(for: error)
                        )
                    )
                }
            }

            DispatchQueue.main.async {
                call.resolve(["files": files, "failures": failures])
            }
        }
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        guard let call = pendingCall else { return }
        pendingCall = nil
        notifyListeners("pickerDismissed", data: [:])
        call.resolve(["files": [], "failures": []])
    }
}

// MARK: - PHPickerViewControllerDelegate

extension CapgoFilePickerPlugin: PHPickerViewControllerDelegate {
    public func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        guard let call = pendingCall else { return }
        let pickToken = activePickToken

        if results.isEmpty {
            pendingCall = nil
            notifyListeners("pickerDismissed", data: [:])
            call.resolve(["files": [], "failures": []])
            return
        }

        let shouldReadData = readData
        let timeoutMs = copyTimeoutMs
        let group = DispatchGroup()
        var orderedSlots: [[String: Any]?] = Array(repeating: nil, count: results.count)
        var failures: [[String: Any]] = []
        let lock = NSLock()
        let itemTimeout = TimeInterval(timeoutMs) / 1000.0
        let loadQueue = PickFailureSupport.makeItemLoadQueue()

        for (index, result) in results.enumerated() {
            group.enter()

            let itemProvider = result.itemProvider

            let typeIdentifier: String
            if itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                typeIdentifier = UTType.movie.identifier
            } else if itemProvider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                typeIdentifier = UTType.image.identifier
            } else {
                typeIdentifier = itemProvider.registeredTypeIdentifiers.first ?? UTType.data.identifier
            }

            let providerFailureName = PickedNameSupport.failureName(
                suggestedName: itemProvider.suggestedName,
                loadTypeIdentifier: typeIdentifier,
                registeredTypeIdentifiers: itemProvider.registeredTypeIdentifiers,
                deliveredURL: nil
            )

            loadQueue.addOperation { [weak self] in
                defer { group.leave() }
                guard let self = self else { return }

                let deadline = ItemDeadline(budgetSeconds: itemTimeout)
                let delivery = ProviderDeliveryRecord()
                let providerResult = self.loadProviderStableFile(
                    itemProvider: itemProvider,
                    typeIdentifier: typeIdentifier,
                    deadline: deadline,
                    delivery: delivery
                )

                switch providerResult {
                case .failure(let error):
                    lock.lock()
                    failures.append(
                        PickFailureSupport.failurePayload(
                            index: index,
                            name: delivery.url.map {
                                PickedNameSupport.displayName(suggestedName: itemProvider.suggestedName, deliveredURL: $0)
                            } ?? providerFailureName,
                            reason: PickFailureSupport.reason(for: error),
                            message: PickFailureSupport.message(for: error)
                        )
                    )
                    lock.unlock()
                    return
                case .success(let stableURL):
                    let deliveredName = PickedNameSupport.displayName(
                        suggestedName: itemProvider.suggestedName,
                        deliveredURL: stableURL
                    )
                    do {
                        try self.assertBeforeDeadline(deadline)
                        var fileInfo: [String: Any]
                        if shouldReadData {
                            fileInfo = try self.getFileInfoRespectingDeadline(
                                from: stableURL,
                                readData: true,
                                displayName: deliveredName,
                                deadline: deadline
                            )
                        } else {
                            fileInfo = try self.getFileInfo(
                                from: stableURL,
                                readData: false,
                                displayName: deliveredName
                            )
                        }
                        try self.assertBeforeDeadline(deadline)
                        self.enrichVideoMetadata(fileInfo: &fileInfo, from: stableURL)
                        try self.assertBeforeDeadline(deadline)
                        lock.lock()
                        orderedSlots[index] = fileInfo
                        lock.unlock()
                    } catch {
                        self.removeTemporaryCopy(at: stableURL)
                        lock.lock()
                        failures.append(
                            PickFailureSupport.failurePayload(
                                index: index,
                                name: deliveredName,
                                reason: PickFailureSupport.reason(for: error),
                                message: PickFailureSupport.message(for: error)
                            )
                        )
                        lock.unlock()
                    }
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            guard self.activePickToken == pickToken else { return }
            self.pendingCall = nil
            let files = orderedSlots.compactMap { $0 }
            call.resolve(["files": files, "failures": failures])
        }
    }
}
