// SPDX-License-Identifier: GPL-3.0-only

import CoreImage
import Testing

@testable import MojeRamki

struct FriendCodeTests {
    @Test(arguments: [
        ("https://app.frameo.net/pair#code=4829153607", "4829153607"),
        (" HTTPS://App.Frameo.Net/pair#code=0000000001\n", "0000000001"),
        ("https://app.frameo.net/pair#lang=pl&code=4829153", "4829153"),
    ])
    func readsTheLinkFromAFrame(_ text: String, _ code: String) { #expect(FriendCode.read(fromQR: text) == code) }

    @Test(arguments: [
        "", "4829153607", "https://app.frameo.net", "https://app.frameo.net/pair", "https://app.frameo.net/pair#code=",
        "https://app.frameo.net/pair?code=4829153607", "https://app.frameo.net/other#code=4829153607",
        "http://app.frameo.net/pair#code=4829153607", "https://app.frameo.net.example.com/pair#code=4829153607",
        "https://app.frameo.net@example.com/pair#code=4829153607", "https://app.frameo.net:8443/pair#code=4829153607",
        "https://app.frameo.net/pair#code=123456", "https://app.frameo.net/pair#code=48291536070",
        "https://app.frameo.net/pair#code=48291a3607", "https://app.frameo.net/pair#code=٤٨٢٩١٥٣٦٠٧",
        "https://app.frameo.net/pair#code=4829153607&code=7316402958", "WIFI:S:Dom;T:WPA;P:haslo;;", "zażółć gęślą jaźń",
    ])
    func ignoresAnythingElse(_ text: String) { #expect(FriendCode.read(fromQR: text) == nil) }

    @Test func readsAGeneratedPicture() throws {
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data("https://app.frameo.net/pair#code=4829153607".utf8), forKey: "inputMessage")
        let picture = try #require(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let found = CIDetector(ofType: CIDetectorTypeQRCode, context: nil)?.features(in: picture).first as? CIQRCodeFeature
        #expect(FriendCode.read(fromQR: try #require(found?.messageString)) == "4829153607")
    }
}
