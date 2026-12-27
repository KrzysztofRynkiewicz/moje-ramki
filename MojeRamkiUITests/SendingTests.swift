// SPDX-License-Identifier: GPL-3.0-only

import CoreImage
import XCTest

/// Walks through the app against the stand-in frames of TestSupport/fakeframe.
/// Run it with TestSupport/run-ui-tests.sh.
@MainActor
final class SendingTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        guard let port = ProcessInfo.processInfo.environment["MOJERAMKI_GRID_PORT"] else {
            throw XCTSkip("Stand-in frames are not running")
        }
        app.launchEnvironment = ["MOJERAMKI_GRID_PORT": port, "MOJERAMKI_ERASE": "1"]
        app.launch()
    }

    func testPairSendAndRelaunch() {
        XCTAssertTrue(app.staticTexts["Nie wybrano zdjęć"].exists)
        XCTAssertFalse(app.buttons["send"].isEnabled)
        capture("01_pusty_ekran_glowny")

        app.buttons["Dodaj ramkę"].tap()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 5))
        capture("02_dodaj_ramke")
        fillIn(code: "9999999999", name: "Salon")
        app.buttons["Połącz"].tap()
        XCTAssertTrue(element("pairingError", containing: "Kod jest nieprawidłowy").waitForExistence(timeout: 15))
        capture("03_zly_kod")
        app.buttons["Wróć"].tap()

        addFrame(code: "4829153607", name: "Salon", screenshot: "04_wpisany_kod")
        addFrame(code: "7316402958", name: "Kuchnia")

        pickPhotos(6)
        capture("05_gotowe_do_wyslania")
        app.buttons["send"].tap()
        XCTAssertTrue(app.buttons["Anuluj"].waitForExistence(timeout: 5))
        capture("06_wysylanie")
        XCTAssertTrue(app.staticTexts["Zdjęcia wysłane!"].waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["6 zdjęć"].exists)
        XCTAssertTrue(app.staticTexts["Wysłano do: Salon, Kuchnia"].exists)
        capture("07_wyslane")
        app.buttons["Wróć"].tap()
        XCTAssertTrue(app.staticTexts["Nie wybrano zdjęć"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchEnvironment["MOJERAMKI_ERASE"] = nil
        app.launch()
        XCTAssertTrue(app.buttons["Salon"].isSelected && app.buttons["Kuchnia"].isSelected)

        revealFrames()
        app.buttons["Kuchnia"].press(forDuration: 1.2)
        capture("08_menu_ramki")
        app.buttons["Zmień nazwę"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(" na dole")
        app.alerts.buttons["Zapisz"].tap()
        XCTAssertTrue(app.buttons["Kuchnia na dole"].waitForExistence(timeout: 5))

        revealFrames()
        app.buttons["Salon"].press(forDuration: 1.2)
        app.buttons["Usuń"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Usuń"].tap()
        XCTAssertTrue(app.buttons["Salon"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Kuchnia na dole"].exists)
    }

    func testUnreachableAndInterruptedFrames() {
        addFrame(code: "2222233333", name: "Sypialnia")
        addFrame(code: "5555566666", name: "Biuro")
        pickPhotos(5)
        app.buttons["send"].tap()

        XCTAssertTrue(element("problems", containing: "Sypialnia: Nie znaleziono ramki.").waitForExistence(timeout: 60))
        XCTAssertTrue(element("problems", containing: "Biuro: Wysłano 2 z 5 zdjęć. Połączenie z ramką zostało przerwane.").exists)
        capture("09_czesciowe_wyslanie")

        revealFrames()
        app.buttons["Sypialnia"].tap()
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Wysłano do: Biuro"].waitForExistence(timeout: 60))
        capture("10_wyslane_brakujace")
    }

    /// The simulator has no camera, so pictures of QR codes take its place.
    func testScanAndPair() throws {
        let foreign = try writeQR("https://example.com/menu"), valid = try writeQR("https://app.frameo.net/pair#code=7316402958")
        let expired = try writeQR("https://app.frameo.net/pair#code=9999999999")
        relaunch(camera: "\(foreign):\(valid)")

        app.buttons["Dodaj ramkę"].tap()
        XCTAssertTrue(app.buttons["Skanuj kod QR"].waitForExistence(timeout: 5))
        capture("30_dodaj_ramke_z_qr")
        app.buttons["Skanuj kod QR"].tap()
        XCTAssertTrue(app.buttons["Zamknij"].waitForExistence(timeout: 5))
        app.buttons["Zamknij"].tap()
        XCTAssertTrue(app.buttons["Skanuj kod QR"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Połącz"].isEnabled)

        app.buttons["Skanuj kod QR"].tap()
        XCTAssertTrue(app.staticTexts["Skieruj aparat na kod QR na ramce"].waitForExistence(timeout: 5))
        capture("31_skaner")
        XCTAssertTrue(element("foreignCode", containing: "To nie jest kod z ramki Frameo").waitForExistence(timeout: 10))
        capture("32_obcy_kod")
        // The next picture is the frame's code, which connects by itself.
        XCTAssertTrue(app.buttons["Ramka 1"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Ramka 1"].isSelected)
        XCTAssertTrue(app.buttons["Wróć"].waitForNonExistence(timeout: 5))
        capture("33_dodana_ze_skanu")
        pickPhotos(2)
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Wysłano do: Ramka 1"].waitForExistence(timeout: 60))

        relaunch(camera: expired)
        app.buttons["Dodaj ramkę"].tap()
        app.buttons["Skanuj kod QR"].tap()
        XCTAssertTrue(element("pairingError", containing: "wygasł").waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Połącz"].isEnabled)
        capture("34_wygasly_kod")
    }

    func testScanningWithoutCamera() {
        app.buttons["Dodaj ramkę"].tap()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Skanuj kod QR"].exists)

        relaunch(camera: "denied")
        app.buttons["Dodaj ramkę"].tap()
        app.buttons["Skanuj kod QR"].tap()
        XCTAssertTrue(element("cameraProblem", containing: "nie ma dostępu do aparatu").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Otwórz Ustawienia"].exists)
        capture("35_brak_zgody_na_aparat")
        app.buttons["Wpisz kod ręcznie"].tap()
        XCTAssertTrue(app.textFields["code"].waitForExistence(timeout: 5))
    }

    /// Downloads crawl and the third one never ends, as can happen with iCloud.
    func testSlowAndStuckDownloads() {
        app.terminate()
        app.launchEnvironment["MOJERAMKI_SLOW_CLOUD"] = "1"
        app.launch()
        addFrame(code: "4829153607", name: "Salon")
        pickPhotos(6, waitsUntilLoaded: false)

        let photos = element("photos", containing: "Wczytywanie")
        XCTAssertTrue(photos.waitForExistence(timeout: 5))
        XCTAssertTrue(element("photos", containing: "z 6").exists)
        capture("11_wczytywanie")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["waiting"].waitForExistence(timeout: 5))
        capture("12_wysylanie_po_wczytaniu")

        XCTAssertTrue(app.staticTexts["Zdjęcia wysłane!"].waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["5 zdjęć"].exists)
        capture("13_wyslane_bez_jednego")
        app.buttons["Wróć"].tap()
        XCTAssertTrue(element("failedPhotos", containing: "1 zdjęcie").waitForExistence(timeout: 5))
        capture("14_nie_wczytano")
        app.buttons["Spróbuj ponownie"].tap()
        XCTAssertTrue(element("photos", containing: "1 zdjęcie").waitForExistence(timeout: 30))
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["1 zdjęcie"].waitForExistence(timeout: 30))
    }

    /// Needs that many photos in the simulator's library, so it runs only when
    /// MOJERAMKI_BULK says how many to send at least.
    func testHundredsOfPhotos() throws {
        guard let wanted = ProcessInfo.processInfo.environment["MOJERAMKI_BULK"].flatMap(Int.init) else {
            throw XCTSkip("MOJERAMKI_BULK is not set")
        }
        addFrame(code: "4829153607", name: "Salon")
        let count = try pickManyPhotos(atLeast: wanted)
        print("BULK picked", count)
        let start = Date()
        XCTAssertTrue(element("photos", containing: "Wczytywanie").waitForExistence(timeout: 10))
        XCTAssertTrue(element("photos", containing: "z \(count)").exists)
        capture("20_wczytywanie_\(count)")

        // The screen has to stay responsive while photos load.
        for _ in 0..<5 {
            let tapped = Date()
            let wasSelected = app.buttons["Salon"].isSelected
            app.buttons["Salon"].tap()
            XCTAssertNotEqual(app.buttons["Salon"].isSelected, wasSelected)
            print("BULK tap handled in", Date().timeIntervalSince(tapped))
        }
        app.buttons["Salon"].tap()
        XCTAssertTrue(app.buttons["Salon"].isSelected)
        app.buttons["send"].tap()
        capture("21_wysylanie_po_wczytaniu")
        XCTAssertTrue(app.staticTexts["waiting"].waitForNonExistence(timeout: 1200))
        print("BULK loaded in", Date().timeIntervalSince(start))
        capture("22_wysylanie_\(count)")
        XCTAssertTrue(app.staticTexts["Zdjęcia wysłane!"].waitForExistence(timeout: 1800))
        print("BULK sent in", Date().timeIntervalSince(start))
        XCTAssertTrue(app.staticTexts["\(count) zdjęcia"].exists || app.staticTexts["\(count) zdjęć"].exists)
        capture("23_wyslane_\(count)")
    }

    // MARK: Steps

    private func relaunch(camera: String) {
        app.terminate()
        app.launchEnvironment["MOJERAMKI_CAMERA"] = camera
        app.launch()
    }

    private func writeQR(_ text: String) throws -> String {
        let filter = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        let code = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let picture = code.composited(over: CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -40, dy: -40)))
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try CIContext().writePNGRepresentation(
            of: picture, to: file, format: .RGBA8, colorSpace: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)))
        return file.path
    }

    /// On a small iPhone the list starts behind the bottom bar.
    private func revealFrames() { app.scrollViews.firstMatch.swipeUp() }

    private func addFrame(code: String, name: String, screenshot: String? = nil) {
        revealFrames()
        app.buttons["Dodaj ramkę"].tap()
        fillIn(code: code, name: name)
        if let screenshot { capture(screenshot) }
        app.buttons["Połącz"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Wróć"].waitForNonExistence(timeout: 5))
    }

    private func fillIn(code: String, name: String) {
        let codeField = app.textFields["code"]
        XCTAssertTrue(codeField.waitForExistence(timeout: 5))
        codeField.tap()
        codeField.typeText(code)
        app.textFields["name"].tap()
        app.textFields["name"].typeText(name + "\n")
    }

    private func pickPhotos(_ count: Int, waitsUntilLoaded: Bool = true) {
        app.scrollViews.firstMatch.swipeDown()
        app.buttons["Wybierz zdjęcia"].tap()
        let grid = app.images.matching(identifier: "PXGGridLayout-Info")
        XCTAssertTrue(grid.firstMatch.waitForExistence(timeout: 30))
        for index in 0..<count { grid.element(boundBy: index).tap() }
        capture("wybor_zdjec")
        app.buttons["Add"].tap()
        guard waitsUntilLoaded else { return }
        XCTAssertTrue(element("photos", containing: "\(count) zdję").waitForExistence(timeout: 60))
    }

    private func pickManyPhotos(atLeast count: Int) throws -> Int {
        app.scrollViews.firstMatch.swipeDown()
        app.buttons["Wybierz zdjęcia"].tap()
        XCTAssertTrue(app.images["PXGGridLayout-Info"].firstMatch.waitForExistence(timeout: 30))
        let screen = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let height = app.windows.firstMatch.frame.height
        var picked: Set<String> = []
        while picked.count < count {
            let before = picked.count
            // Quick taps sometimes get lost, so each page is checked again.
            while true {
                let cells = photoCells(in: try app.snapshot()).filter {
                    $0.frame.midY > height * 0.22 && $0.frame.midY < height * 0.82
                }
                for cell in cells where cell.isSelected { picked.insert(cell.label) }
                let missing = cells.filter { !$0.isSelected }.prefix(count - picked.count)
                if missing.isEmpty { break }
                for cell in missing { screen.withOffset(CGVector(dx: cell.frame.midX, dy: cell.frame.midY)).tap() }
            }
            XCTAssertGreaterThan(picked.count, before, "The library has too few photos")
            screen.withOffset(CGVector(dx: 200, dy: height * 0.8)).press(
                forDuration: 0.01, thenDragTo: screen.withOffset(CGVector(dx: 200, dy: height * 0.36)),
                withVelocity: 900, thenHoldForDuration: 0.15)
        }
        capture("wybor_\(count)_zdjec")
        // The picker's own count, as in "Show Selected (290)".
        let label = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Selected ('")).firstMatch.label
        let selected = try XCTUnwrap(Int(label.filter(\.isNumber)), label)
        XCTAssertGreaterThanOrEqual(selected, count)
        app.buttons["Add"].tap()
        return selected
    }

    /// Every cell from one snapshot, far quicker than asking for each.
    private func photoCells(in node: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
        node.identifier == "PXGGridLayout-Info" ? [node] : node.children.flatMap(photoCells)
    }

    private func element(_ identifier: String, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
