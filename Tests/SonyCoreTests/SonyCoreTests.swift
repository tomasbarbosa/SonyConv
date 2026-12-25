#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import SonyCore

final class SonyCoreTests: XCTestCase {
    let base = URL(string: "http://192.168.122.1:64321/DmsRmtDesc.xml")!

    func testDeviceDescriptionFindsContentDirectory() throws {
        let xml = """
        <?xml version="1.0"?>
        <root xmlns="urn:schemas-upnp-org:device-1-0"><device>
        <friendlyName>ILCE-6000</friendlyName>
        <serviceList>
          <service><serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
            <controlURL>/upnp/control/ConnectionManager</controlURL></service>
          <service><serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
            <controlURL>/upnp/control/ContentDirectory</controlURL></service>
        </serviceList></device></root>
        """
        let ep = try DeviceDescriptionParser.parse(Data(xml.utf8), descriptionURL: base)
        XCTAssertEqual(ep.controlURL.absoluteString, "http://192.168.122.1:64321/upnp/control/ContentDirectory")
        XCTAssertEqual(ep.serviceType, "urn:schemas-upnp-org:service:ContentDirectory:1")
        XCTAssertEqual(ep.friendlyName, "ILCE-6000")
    }

    func testDeviceDescriptionWithoutContentDirectoryThrows() {
        let xml = "<root><device><serviceList></serviceList></device></root>"
        XCTAssertThrowsError(try DeviceDescriptionParser.parse(Data(xml.utf8), descriptionURL: base)) {
            XCTAssertEqual($0 as? CameraError, .noContentDirectory)
        }
    }

    func testBrowseResponseAndOriginalSelection() throws {
        let didl = """
        <DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
        <container id="C1" parentID="0" restricted="1"><dc:title>Fotos &amp; Vídeos</dc:title><upnp:class>object.container</upnp:class></container>
        <item id="P1" parentID="C1" restricted="1"><dc:title>DSC00001.JPG</dc:title>
        <upnp:class>object.item.imageItem.photo</upnp:class><dc:date>2026-12-10T10:00:00</dc:date>
        <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN;DLNA.ORG_CI=1">http://192.168.122.1:60151/TN.JPG</res>
        <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=1" resolution="1616x1080">http://192.168.122.1:60151/2M.JPG</res>
        <res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG;DLNA.ORG_CI=0" size="7340032" resolution="6000x4000">http://192.168.122.1:60151/ORG.JPG</res>
        </item></DIDL-Lite>
        """
        let envelope = """
        <?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>
        <u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1">
        <Result>\(XMLEscape.escape(didl))</Result><NumberReturned>2</NumberReturned><TotalMatches>2</TotalMatches>
        </u:BrowseResponse></s:Body></s:Envelope>
        """
        let result = try SOAP.parseBrowseResponse(Data(envelope.utf8), baseURL: base)
        XCTAssertEqual(result.numberReturned, 2)
        XCTAssertEqual(result.totalMatches, 2)
        XCTAssertEqual(result.objects.count, 2)
        XCTAssertTrue(result.objects[0].isContainer)
        XCTAssertEqual(result.objects[0].title, "Fotos & Vídeos")

        let media = try XCTUnwrap(ResourceSelector.media(from: result.objects[1]))
        XCTAssertEqual(media.kind, .photo)
        XCTAssertEqual(media.filename, "DSC00001.JPG")
        XCTAssertEqual(media.original.url.lastPathComponent, "ORG.JPG")
        XCTAssertEqual(media.original.size, 7_340_032)
        XCTAssertEqual(media.previewURL?.lastPathComponent, "2M.JPG")
        XCTAssertEqual(media.thumbnailURL?.lastPathComponent, "TN.JPG")
    }

    func testPreviewFallsBackToOriginalForPhotos() {
        let org = DIDLResource(url: URL(string: "http://c/ORG.JPG")!, protocolInfo: "http-get:*:image/jpeg:DLNA.ORG_CI=0", size: 9)
        let tn = DIDLResource(url: URL(string: "http://c/TN.JPG")!, protocolInfo: "http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN;DLNA.ORG_CI=1")
        let obj = DIDLObject(id: "1", parentID: "0", isContainer: false, title: "A.JPG",
                             upnpClass: "object.item.imageItem.photo", resources: [tn, org])
        XCTAssertEqual(ResourceSelector.media(from: obj)?.previewURL, org.url)
        let video = DIDLObject(id: "2", parentID: "0", isContainer: false, title: "V.MP4",
                               upnpClass: "object.item.videoItem",
                               resources: [DIDLResource(url: URL(string: "http://c/V.MP4")!, protocolInfo: "http-get:*:video/mp4:DLNA.ORG_CI=0"), tn])
        XCTAssertNil(ResourceSelector.media(from: video)?.previewURL)
    }

    func testOriginalSelectionWithoutCIFlagPrefersBiggestFile() {
        let small = DIDLResource(url: URL(string: "http://x/a.jpg")!, protocolInfo: "http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM", size: 100_000)
        let big = DIDLResource(url: URL(string: "http://x/b.jpg")!, protocolInfo: "http-get:*:image/jpeg:*", size: 9_000_000)
        let mid = DIDLResource(url: URL(string: "http://x/c.jpg")!, protocolInfo: "http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG", size: 900_000)
        XCTAssertEqual(ResourceSelector.original(in: [small, big, mid], kind: .photo)?.url.lastPathComponent, "b.jpg")
    }

    func testOriginalSelectionByResolutionWhenNoSize() {
        let r1 = DIDLResource(url: URL(string: "http://x/1.jpg")!, protocolInfo: "http-get:*:image/jpeg:*", width: 1616, height: 1080)
        let r2 = DIDLResource(url: URL(string: "http://x/2.jpg")!, protocolInfo: "http-get:*:image/jpeg:*", width: 6000, height: 4000)
        XCTAssertEqual(ResourceSelector.original(in: [r1, r2], kind: .photo)?.url.lastPathComponent, "2.jpg")
    }

    func testSoapFaultIsReported() {
        let xml = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><s:Fault>
        <faultstring>UPnPError</faultstring><detail><UPnPError><errorCode>701</errorCode>
        <errorDescription>No such object</errorDescription></UPnPError></detail></s:Fault></s:Body></s:Envelope>
        """
        XCTAssertThrowsError(try SOAP.parseBrowseResponse(Data(xml.utf8), baseURL: base)) {
            XCTAssertEqual($0 as? CameraError, .soapFault("No such object"))
        }
    }

    func testFilenames() {
        let jpg = DIDLResource(url: URL(string: "http://x/DSC1.JPG")!, protocolInfo: "http-get:*:image/jpeg:*")
        XCTAssertEqual(FileNames.filename(title: "DSC00001", resource: jpg, kind: .photo), "DSC00001.JPG")
        XCTAssertEqual(FileNames.filename(title: "a/b:c.JPG", resource: jpg, kind: .photo), "a_b_c.JPG")
        XCTAssertEqual(FileNames.filename(title: "", resource: jpg, kind: .photo), "DSC1.JPG")
        let mp4 = DIDLResource(url: URL(string: "http://x/stream")!, protocolInfo: "http-get:*:video/mp4:*")
        XCTAssertEqual(FileNames.filename(title: "Clip", resource: mp4, kind: .video), "Clip.MP4")
    }

    func testBrowseBodyEscapesObjectID() {
        let body = SOAP.browseBody(serviceType: "urn:schemas-upnp-org:service:ContentDirectory:1",
                                   objectID: "a<b&c", startingIndex: 0, requestedCount: 50)
        XCTAssertTrue(body.contains("<ObjectID>a&lt;b&amp;c</ObjectID>"))
        XCTAssertNoThrow(try XNode.parse(body))
    }

    func testImportHistory() {
        let defaults = UserDefaults(suiteName: "sonyconv.tests.\(UUID().uuidString)")!
        let history = ImportHistory(defaults: defaults)
        let res = DIDLResource(url: URL(string: "http://x/1.jpg")!, protocolInfo: "http-get:*:image/jpeg:*", size: 10)
        let m = CameraMedia(id: "1", filename: "1.JPG", kind: .photo, date: "d", original: res, thumbnailURL: nil)
        XCTAssertFalse(history.contains(m))
        history.markImported(m)
        XCTAssertTrue(history.contains(m))
        XCTAssertTrue(ImportHistory(defaults: defaults).contains(m), "deve persistir")
        history.reset()
        XCTAssertFalse(history.contains(m))
    }

    func testInvalidAddress() {
        XCTAssertThrowsError(try CameraClient(address: "não é url"))
        XCTAssertThrowsError(try CameraClient(address: "ftp://192.168.122.1/x"))
        XCTAssertNoThrow(try CameraClient(address: CameraClient.defaultDescriptionURL))
    }

    /// Teste de integração contra tools/mock_camera.py (corre se SONYCONV_MOCK_URL estiver definido).
    func testEndToEndAgainstMockCamera() async throws {
        guard let address = ProcessInfo.processInfo.environment["SONYCONV_MOCK_URL"] else {
            throw XCTSkip("Define SONYCONV_MOCK_URL para correr contra o simulador")
        }
        let client = try CameraClient(address: address)
        let ep = try await client.discover()
        let media = try await client.listMedia(ep)
        XCTAssertFalse(media.isEmpty)
        XCTAssertTrue(media.contains { $0.kind == .video })
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sonyconv-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        for m in media {
            XCTAssertTrue(m.original.url.lastPathComponent.hasPrefix("ORG_") || m.kind == .video,
                          "deve escolher o original: \(m.original.url)")
            let file = try await client.download(m, to: dir)
            let size = try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber
            XCTAssertEqual(size?.int64Value, m.original.size)
        }
    }
}

final class ReachabilityTests: XCTestCase {
    func testProbeFailsFastWhenNothingListens() async throws {
        let client = try CameraClient(address: "http://127.0.0.1:9/DmsRmtDesc.xml")
        let start = Date()
        let reachable = await client.probe(timeout: 1)
        XCTAssertFalse(reachable)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let waited = try await client.waitUntilReachable(seconds: 1, interval: 0.2)
        XCTAssertFalse(waited)
    }

    func testProbeSucceedsAgainstMockCamera() async throws {
        guard let address = ProcessInfo.processInfo.environment["SONYCONV_MOCK_URL"] else {
            throw XCTSkip("Define SONYCONV_MOCK_URL para correr contra o simulador")
        }
        let client = try CameraClient(address: address)
        let reachable = await client.probe(timeout: 2)
        XCTAssertTrue(reachable)
        let waited = try await client.waitUntilReachable(seconds: 5)
        XCTAssertTrue(waited)
    }
}

final class LocatorTests: XCTestCase {
    func testGatewayGuess() {
        XCTAssertEqual(NetworkInterfaceInfo(name: "en0", address: "192.168.122.5", netmask: "255.255.255.0").gatewayGuess, "192.168.122.1")
        XCTAssertNil(NetworkInterfaceInfo(name: "en0", address: "192.168.122.1", netmask: "255.255.255.0").gatewayGuess)
        XCTAssertEqual(NetworkInterfaceInfo(name: "en0", address: "10.0.3.77", netmask: "255.255.0.0").gatewayGuess, "10.0.0.1")
    }

    func testInterfacesListed() {
        // Num ambiente de testes há sempre pelo menos uma interface; e o loopback é excluído.
        XCTAssertFalse(NetworkInterfaceInfo.current().contains { $0.name == "lo" || $0.name == "lo0" })
    }

    func testDiagnosisMessages() {
        let blocked = Diagnosis(interfaces: [.init(name: "en0", address: "192.168.122.10", netmask: "255.255.255.0")],
                                lastError: "x", localNetworkBlocked: true)
        XCTAssertTrue(blocked.message.contains("Rede local"))
        XCTAssertTrue(blocked.message.contains("192.168.122.10"))
        let wrongNet = Diagnosis(interfaces: [.init(name: "en0", address: "192.168.1.20", netmask: "255.255.255.0")],
                                 lastError: nil, localNetworkBlocked: false)
        XCTAssertTrue(wrongNet.message.contains("DIRECT"))
    }

    func testLocateNotFound() async throws {
        let locator = CameraLocator(configuredURL: URL(string: "http://127.0.0.2:9/DmsRmtDesc.xml")!, ssdpPort: 9, timeout: 1)
        let result = await locator.locate()
        guard case .notFound(let d) = result else { return XCTFail("esperava notFound, obtive \(result)") }
        XCTAssertNotNil(d.lastError)
    }

    /// Endereço configurado errado: a câmara tem de ser encontrada pelo anúncio SSDP.
    func testLocateFindsCameraBySSDP() async throws {
        guard let port = ProcessInfo.processInfo.environment["SONYCONV_MOCK_SSDP_PORT"].flatMap(UInt16.init) else {
            throw XCTSkip("Define SONYCONV_MOCK_SSDP_PORT para correr contra o simulador")
        }
        let urls = SSDP.search(host: "127.0.0.1", port: port, timeout: 1)
        XCTAssertTrue(urls.contains { $0.path == "/DmsRmtDesc.xml" }, "\(urls)")

        let wrong = URL(string: "http://127.0.0.1:9/errado.xml")!
        let result = await CameraLocator(configuredURL: wrong, ssdpPort: port, timeout: 2).locate()
        guard case .found(let url) = result else { return XCTFail("esperava found, obtive \(result)") }
        XCTAssertEqual(url.path, "/DmsRmtDesc.xml")
        let client = CameraClient(descriptionURL: url)
        let media = try await client.listMedia(try await client.discover())
        XCTAssertFalse(media.isEmpty)
    }
}

final class ExifTests: XCTestCase {
    func testReadsPartialOriginalFromMock() async throws {
        guard let address = ProcessInfo.processInfo.environment["SONYCONV_MOCK_URL"] else {
            throw XCTSkip("Define SONYCONV_MOCK_URL para correr contra o simulador")
        }
        let client = try CameraClient(address: address)
        let media = try await client.listMedia(try await client.discover())
        let photo = try XCTUnwrap(media.first { $0.kind == .photo })
        let (data, _) = try await URLSession.shared.data(from: photo.original.url)
        let info = try XCTUnwrap(ExifReader.read(data.prefix(ExifReader.headerLength)))
        XCTAssertEqual(info.camera, "ILCE-6000")
        XCTAssertEqual(info.lens, "E 35mm F1.8 OSS")
        XCTAssertEqual(info.exposureText, "f/2,8 · 1/250 s · ISO 400")
        XCTAssertEqual(info.focalText, "35 mm")
        XCTAssertEqual(info.biasText, "−0,7 EV")
        XCTAssertEqual(info.dateText, "24/12/2026 18:30")
        XCTAssertEqual(info.pixelWidth, 6000)
        XCTAssertEqual(info.pixelHeight, 4000)

        // Ficheiros cortados em qualquer ponto ou estragados não podem rebentar a app.
        let head = data.prefix(700)
        for n in 0..<head.count { _ = ExifReader.read(head.prefix(n)) }
        for n in 0..<head.count {
            var broken = Data(head)
            broken[n] = 0xFF
            _ = ExifReader.read(broken)
        }
    }

    func testFormatting() {
        XCTAssertEqual(PhotoInfo(exposureTime: 1.0 / 3).shutterText, "0,3 s")
        XCTAssertEqual(PhotoInfo(exposureTime: 30).shutterText, "30 s")
        XCTAssertEqual(PhotoInfo(exposureTime: 1.0 / 4000).shutterText, "1/4000 s")
        XCTAssertEqual(PhotoInfo(aperture: 8).apertureText, "f/8")
        XCTAssertEqual(PhotoInfo(exposureBias: 0).biasText, "0 EV")
        XCTAssertNil(PhotoInfo().exposureText)
        XCTAssertNil(ExifReader.read(Data("nada".utf8)))
    }
}

final class RemoteTests: XCTestCase {
    private func packet(_ payload: [UInt8], type: UInt8 = 1, padding: Int = 0) -> [UInt8] {
        var b: [UInt8] = [0xFF, type, 0, 1, 0, 0, 0, 0, 0x24, 0x35, 0x68, 0x79]
        b += [UInt8(payload.count >> 16), UInt8(payload.count >> 8 & 255), UInt8(payload.count & 255), UInt8(padding)]
        return b + [UInt8](repeating: 0, count: 120) + payload + [UInt8](repeating: 0, count: padding)
    }

    func testLiveviewParser() {
        let a = [UInt8](repeating: 7, count: 900), b = [UInt8](repeating: 9, count: 333)
        // lixo no início, um pacote de informação (tipo 2) no meio e enchimento
        let stream = [0xFF, 0x01, 0x33] + packet(a, padding: 5) + packet([1, 2, 3], type: 2) + packet(b)
        for chunk in [1, 7, 136, 5000] {
            var parser = LiveviewParser()
            var frames: [Data] = []
            var i = 0
            while i < stream.count {
                frames += parser.feed(Data(stream[i..<min(i + chunk, stream.count)]))
                i += chunk
            }
            XCTAssertEqual(frames, [Data(a), Data(b)], "blocos de \(chunk)")
        }
    }

    func testAPIErrors() {
        XCTAssertThrowsError(try RemoteCamera.parseResult(Data(#"{"error":[40400,"Shooting Fail"],"id":1}"#.utf8))) {
            XCTAssertEqual($0 as? RemoteError, .api(code: 40400, message: "Shooting Fail"))
        }
        XCTAssertThrowsError(try RemoteCamera.parseResult(Data("<html>".utf8)))
    }

    func testRemoteAgainstMock() async throws {
        guard let address = ProcessInfo.processInfo.environment["SONYCONV_MOCK_REMOTE_URL"],
              let url = URL(string: address) else {
            throw XCTSkip("Define SONYCONV_MOCK_REMOTE_URL para correr contra o simulador")
        }
        // Mesmo que o endereço configurado seja o do controlo remoto, não é confundido com o das fotos.
        let located = await CameraLocator(configuredURL: url, ssdpPort: 9, timeout: 2).locate()
        if ProcessInfo.processInfo.environment["SONYCONV_MOCK_REMOTE_ONLY"] != nil {
            XCTAssertEqual(located, .remoteControl(url))
        }
        let camera = try await RemoteCamera.connect(descriptionURL: url)
        try await camera.prepare()
        var count = 0
        for try await jpeg in LiveviewStream.frames(from: try await camera.startLiveview()) {
            XCTAssertNotNil(ExifReader.read(jpeg))
            count += 1
            if count == 5 { break }
        }
        XCTAssertEqual(count, 5)

        let photo = try await camera.takePicture()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sonyconv-remote-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let info = ExifReader.read(try Data(contentsOf: try await camera.download(photo, to: dir)))
        XCTAssertEqual(info?.iso, 400)
        XCTAssertTrue(RemoteCamera.isFullSize(info))
        await camera.shutdown()
    }
}

final class HistoryDigestTests: XCTestCase {
    func testDigestDoesNotCountAsImported() {
        let defaults = UserDefaults(suiteName: "sonyconv-\(UUID().uuidString)")!
        let history = ImportHistory(defaults: defaults)
        history.markSaved(digest: "abc")
        XCTAssertTrue(history.contains(digest: "abc"))
        XCTAssertFalse(history.contains(digest: "abd"))
        XCTAssertEqual(history.count, 0)
    }
}
