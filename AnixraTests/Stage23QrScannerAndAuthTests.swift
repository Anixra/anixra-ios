import Foundation
import Testing
@testable import Anixra

@Suite("Stage 23: QR Sign-In Routing & Anixart Link Filtering")
struct Stage23QrScannerAndAuthTests {
    @Test("AnixartLinkRouter resolves web and custom-scheme QR sign-in links")
    func resolvesQrSignInLinks() throws {
        let key = "TEST_QR_KEY_12345"
        let webURL = try #require(URL(string: "https://anixart-app.com/sign-in/qr?key=\(key)"))
        let officialURL = try #require(URL(string: "anixart://sign-in/qr?key=\(key)"))
        let appURL = try #require(URL(string: "anixra://sign-in/qr?key=\(key)"))

        #expect(AnixartLinkRouter.resolve(webURL) == .qrAuth(key))
        #expect(AnixartLinkRouter.resolve(officialURL) == .qrAuth(key))
        #expect(AnixartLinkRouter.resolve(appURL) == .qrAuth(key))
    }

    @Test("AnixartLinkRouter.isAllowedQrTarget accepts only Anixart/Anixra targets")
    func allowedQrTargetsFiltering() throws {
        #expect(AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "https://anixart-app.com/sign-in/qr?key=TEST_QR_KEY_12345"))))
        #expect(AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "https://anixart-app.com/release/20817"))))
        #expect(AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "anixart://profile/10"))))
        #expect(AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "anixra://release/20817"))))

        #expect(!AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "https://example.com/sign-in/qr?key=TEST_QR_KEY_12345"))))
        #expect(!AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "javascript:alert(1)"))))
        #expect(!AnixartLinkRouter.isAllowedQrTarget(try #require(URL(string: "https://anixart-app.com/sign-in/qr"))))
    }

    @Test("QrAuthResponse decodes device, country_code, attempts_left, expires_in, and status")
    func decodesQrAuthResponseMetadata() throws {
        let json = """
        {
          "code": 0,
          "key": "TEST_QR_KEY_12345",
          "device": "Android TV",
          "country_code": "RU",
          "expires_in": 180,
          "attempts_left": 4,
          "status": 1
        }
        """
        let response = try JSONDecoder().decode(QrAuthResponse.self, from: Data(json.utf8))
        #expect(response.code == 0)
        #expect(response.key == "TEST_QR_KEY_12345")
        #expect(response.device == "Android TV")
        #expect(response.countryCode == "RU")
        #expect(response.expiresIn == 180)
        #expect(response.attemptsLeft == 4)
        #expect(response.status == 1)
    }
}
