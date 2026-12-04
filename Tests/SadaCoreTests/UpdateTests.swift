import CryptoKit
import XCTest
@testable import SadaCore

final class UpdateTests: XCTestCase {
    func testVersionOrdering() {
        XCTAssertTrue(UpdateMath.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(UpdateMath.isNewer("v1.0.1", than: "1.0"))
        XCTAssertTrue(UpdateMath.isNewer("2", than: "1.9.9"))
        XCTAssertFalse(UpdateMath.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(UpdateMath.isNewer("1.2", than: "1.3"))
    }

    func testSignatureAcceptsOnlyTheRightKeyAndBytes() throws {
        let key = Curve25519.Signing.PrivateKey()
        let other = Curve25519.Signing.PrivateKey()
        let data = Data("the zip".utf8)
        let sig = try key.signature(for: data).base64EncodedString()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        XCTAssertTrue(UpdateMath.verify(data, signatureText: sig + "\n", publicKey: pub))
        XCTAssertFalse(UpdateMath.verify(Data("tampered".utf8), signatureText: sig, publicKey: pub))
        XCTAssertFalse(UpdateMath.verify(data, signatureText: sig, publicKey: other.publicKey.rawRepresentation.base64EncodedString()))
        XCTAssertFalse(UpdateMath.verify(data, signatureText: "not base64!", publicKey: pub))
    }
}
