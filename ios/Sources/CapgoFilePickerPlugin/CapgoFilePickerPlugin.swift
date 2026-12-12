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
    private var readData: Bool = false
    private var skipTranscoding: Bool = false

    // MARK: - Pick Files

    @objc func pickFiles(_ call: CAPPluginCall) {
        let types = call.getArray("types", String.self) ?? []
        let limit = call.getInt("limit") ?? 0
        readData = call.getBool("readData") ?? false

        DispatchQueue.main.async {
            self.pendingCall = call
            let documentTypes = self.convertToUTTypes(from: types)
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: documentTypes)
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

        DispatchQueue.main.async {
            self.pendingCall = call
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

    private enum FileLoadOutcome {
        case file([String: Any])
        case failure([String: Any])
    }

    private func getFileInfo(from url: URL, readData: Bool) throws -> [String: Any] {
        var result: [String: Any] = [
            "name": url.lastPathComponent,
            "path": url.path
        ]

        if let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType {
            result["mimeType"] = mimeType
        } else {
            result["mimeType"] = "application/octet-stream"
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError, userInfo: nil)
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attributes[.size] as? Int64 else {
            throw NSError(
                domain: NSCocoaErrorDomain,
                code: NSFileReadUnknownError,
                userInfo: [NSLocalizedDescriptionKey: "Unable to read file size"]
            )
        }
        result["size"] = size

        if let modifiedDate = attributes[.modificationDate] as? Date {
            result["modifiedAt"] = Int64(modifiedDate.timeIntervalSince1970 * 1000)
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

        var files: [[String: Any]] = []
        var failures: [[String: Any]] = []
        for (index, url) in urls.enumerated() {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            do {
                files.append(try getFileInfo(from: url, readData: readData))
            } catch {
                failures.append(PickFailureMapper.failurePayload(index: index, name: name, error: error))
            }
        }
        call.resolve(["files": files, "failures": failures])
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

        if results.isEmpty {
            pendingCall = nil
            notifyListeners("pickerDismissed", data: [:])
            call.resolve(["files": [], "failures": []])
            return
        }

        let itemCount = results.count
        var outcomes = Array<FileLoadOutcome?>(repeating: nil, count: itemCount)
        let outcomesLock = NSLock()
        let group = DispatchGroup()

        for (index, result) in results.enumerated() {
            group.enter()

            let itemProvider = result.itemProvider
            let displayName = itemProvider.suggestedName ?? "unknown"
            var finished = false
            let finishLock = NSLock()
            var timeoutWork: DispatchWorkItem!

            func finish(_ outcome: FileLoadOutcome) {
                finishLock.lock()
                defer { finishLock.unlock() }
                guard !finished else { return }
                finished = true
                timeoutWork.cancel()
                outcomesLock.lock()
                outcomes[index] = outcome
                outcomesLock.unlock()
                group.leave()
            }

            func hasFinished() -> Bool {
                finishLock.lock()
                defer { finishLock.unlock() }
                return finished
            }

            timeoutWork = DispatchWorkItem {
                let payload = PickFailureMapper.failurePayload(
                    index: index,
                    name: displayName,
                    reason: .timeout,
                    message: "Timed out after \(Int(PickFailureMapper.perItemTimeoutSeconds)) seconds"
                )
                finish(.failure(payload))
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(
                deadline: .now() + PickFailureMapper.perItemTimeoutSeconds,
                execute: timeoutWork
            )

            let typeIdentifier: String
            if itemProvider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                typeIdentifier = UTType.movie.identifier
            } else if itemProvider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                typeIdentifier = UTType.image.identifier
            } else {
                typeIdentifier = itemProvider.registeredTypeIdentifiers.first ?? UTType.data.identifier
            }

            itemProvider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, error in
                if hasFinished() {
                    return
                }

                if let error {
                    finish(.failure(PickFailureMapper.failurePayload(index: index, name: displayName, error: error)))
                    return
                }

                guard let self, let url else {
                    finish(
                        .failure(
                            PickFailureMapper.failurePayload(
                                index: index,
                                name: displayName,
                                reason: .transient,
                                message: "No file URL returned for selected item"
                            )
                        )
                    )
                    return
                }

                if hasFinished() {
                    return
                }

                let tempDir = FileManager.default.temporaryDirectory
                let tempURL = tempDir.appendingPathComponent(UUID().uuidString + "_" + url.lastPathComponent)

                do {
                    try FileManager.default.copyItem(at: url, to: tempURL)

                    if hasFinished() {
                        try? FileManager.default.removeItem(at: tempURL)
                        return
                    }

                    var fileInfo = try self.getFileInfo(from: tempURL, readData: self.readData)

                    if hasFinished() {
                        try? FileManager.default.removeItem(at: tempURL)
                        return
                    }

                    if let mimeType = fileInfo["mimeType"] as? String, mimeType.hasPrefix("video/") {
                        let asset = AVURLAsset(url: tempURL)
                        let duration = CMTimeGetSeconds(asset.duration)
                        if duration.isFinite {
                            fileInfo["duration"] = duration
                        }
                        if let track = asset.tracks(withMediaType: .video).first {
                            let size = track.naturalSize.applying(track.preferredTransform)
                            fileInfo["width"] = abs(Int(size.width))
                            fileInfo["height"] = abs(Int(size.height))
                        }
                    }

                    if hasFinished() {
                        try? FileManager.default.removeItem(at: tempURL)
                        return
                    }

                    finish(.file(fileInfo))
                } catch {
                    try? FileManager.default.removeItem(at: tempURL)
                    finish(.failure(PickFailureMapper.failurePayload(index: index, name: displayName, error: error)))
                }
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.pendingCall = nil
            var files: [[String: Any]] = []
            var failures: [[String: Any]] = []
            for index in 0 ..< itemCount {
                guard let outcome = outcomes[index] else {
                    failures.append(
                        PickFailureMapper.failurePayload(
                            index: index,
                            name: results[index].itemProvider.suggestedName ?? "unknown",
                            reason: .timeout,
                            message: "Timed out after \(Int(PickFailureMapper.perItemTimeoutSeconds)) seconds"
                        )
                    )
                    continue
                }
                switch outcome {
                case let .file(fileInfo):
                    files.append(fileInfo)
                case let .failure(payload):
                    failures.append(payload)
                }
            }
            call.resolve(["files": files, "failures": failures])
        }
    }
}
