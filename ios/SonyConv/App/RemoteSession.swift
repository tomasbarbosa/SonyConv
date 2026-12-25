import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// Sessão do disparador: imagem ao vivo, disparo e gravação automática no álbum "A6000".
@MainActor
final class RemoteSession: ObservableObject {
    enum ShotState: Equatable {
        case capturing
        case saving
        case saved(inAlbum: Bool)
        /// A câmara só enviou a versão reduzida: não se guarda, a original fica no cartão.
        case onCamera
        case failed(String)
    }

    let cameraName: String
    @Published private(set) var frame: UIImage?
    @Published private(set) var shotState: ShotState?
    @Published private(set) var lastShot: UIImage?
    @Published private(set) var lastInfo: PhotoInfo?
    /// Preenchido quando a ligação à câmara se perde.
    @Published private(set) var lostConnection: String?

    var isShooting: Bool { shotState == .capturing || shotState == .saving }

    private let camera: RemoteCamera
    private let history: ImportHistory
    private var liveTask: Task<Void, Never>?
    private var shotTask: Task<Void, Never>?

    init(camera: RemoteCamera, name: String, history: ImportHistory) {
        self.camera = camera
        self.cameraName = name
        self.history = history
    }

    func start() {
        guard liveTask == nil else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        liveTask = Task { [weak self, camera] in
            var failures = 0
            while !Task.isCancelled {
                do {
                    let url = try await camera.startLiveview()
                    for try await jpeg in LiveviewStream.frames(from: url) {
                        let image = await Task.detached { UIImage(data: jpeg)?.preparingForDisplay() }.value
                        if Task.isCancelled { return }
                        if let image {
                            self?.frame = image
                            failures = 0
                        }
                    }
                } catch {
                    if Task.isCancelled { return }
                    // Numa exposição longa a imagem para: não conta como falha.
                    if self?.isShooting != true { failures += 1 }
                    if failures >= 5 {
                        self?.lostConnection = error.localizedDescription
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    /// Para a imagem e liberta a câmara, depois de acabar de guardar a última foto.
    func stop() {
        liveTask?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        let pending = shotTask
        Task { [camera] in
            await pending?.value
            await camera.shutdown()
        }
    }

    func shoot() {
        guard !isShooting else { return }
        shotState = .capturing
        lastInfo = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        shotTask = Task { await takeAndSave() }
    }

    private func takeAndSave() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SonyConvRemote", isDirectory: true)
        do {
            let url = try await camera.takePicture()
            shotState = .saving
            let file = try await camera.download(url, to: folder)
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let shot = try await Task.detached(priority: .userInitiated) { try Shot(file: file) }.value
            lastShot = shot.thumbnail
            lastInfo = shot.info

            guard RemoteCamera.isFullSize(shot.info) else {
                shotState = .onCamera
                return
            }
            let access = await PhotoLibrarySaver.requestAccess()
            guard access != .denied else {
                shotState = .failed("Sem acesso à Galeria. A foto ficou na câmara.")
                return
            }
            let inAlbum = try await PhotoLibrarySaver.save(fileURL: file, kind: .photo,
                                                           filename: file.lastPathComponent, access: access)
            history.markSaved(digest: shot.digest)
            shotState = .saved(inAlbum: inAlbum)
        } catch {
            shotState = .failed(error.localizedDescription)
        }
    }

    private struct Shot: @unchecked Sendable {
        let digest: String
        let info: PhotoInfo?
        let thumbnail: UIImage?

        init(file: URL) throws {
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            digest = data.sha256Hex
            info = ExifReader.read(data)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 300,
            ]
            thumbnail = CGImageSourceCreateWithData(data as CFData, nil)
                .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
                .map { UIImage(cgImage: $0) }
        }
    }
}

extension Data {
    var sha256Hex: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}
