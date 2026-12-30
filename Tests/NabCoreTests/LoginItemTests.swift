import ServiceManagement
import XCTest
@testable import NabCore

final class LoginItemTests: XCTestCase {
    private let suite = "LoginItemTests"
    private var defaults: UserDefaults!
    private let installed = URL(fileURLWithPath: "/Users/me/Applications/Nab.app")
    private var registered = 0

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func item(_ status: SMAppService.Status, fails: Bool = false) -> LoginItem {
        LoginItem(status: { status }, register: {
            self.registered += 1
            if fails { throw CocoaError(.featureUnsupported) }
        })
    }

    func testTurnsOnOnceSoTurningItOffSticks() {
        item(.notFound).setUpOnce(app: installed, defaults: defaults)
        item(.notRegistered).setUpOnce(app: installed, defaults: defaults)
        XCTAssertEqual(registered, 1)
    }

    func testLeavesAnExistingChoiceAlone() {
        item(.requiresApproval).setUpOnce(app: installed, defaults: defaults)
        item(.notRegistered).setUpOnce(app: installed, defaults: defaults)
        XCTAssertEqual(registered, 0)
    }

    func testWaitsUntilNabIsInApplications() {
        item(.notFound).setUpOnce(app: URL(fileURLWithPath: "/Users/me/Downloads/Nab.app"), defaults: defaults)
        XCTAssertEqual(registered, 0)
        item(.notFound).setUpOnce(app: URL(fileURLWithPath: "/Applications/Nab.app"), defaults: defaults)
        XCTAssertEqual(registered, 1)
    }

    func testTriesAgainAfterAFailure() {
        item(.notFound, fails: true).setUpOnce(app: installed, defaults: defaults)
        item(.notFound).setUpOnce(app: installed, defaults: defaults)
        XCTAssertEqual(registered, 2)
    }
}
