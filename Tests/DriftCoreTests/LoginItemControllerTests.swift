import DriftCore
import XCTest

/// Fake service: tests never call SMAppService, so the real login items are untouched.
private final class FakeLoginItemService: LoginItemService {
    var status: LoginItemStatus = .notRegistered
    var statusAfterRegister: LoginItemStatus = .enabled
    var registerError: Error?
    var registerCalls = 0
    var unregisterCalls = 0
    var openedSettings = false

    func register() throws {
        registerCalls += 1
        if let registerError { throw registerError }
        status = statusAfterRegister
    }

    func unregister() throws {
        unregisterCalls += 1
        status = .notRegistered
    }

    func openSystemSettings() { openedSettings = true }
}

final class LoginItemControllerTests: XCTestCase {
    func testIsOffByDefault() {
        let controller = LoginItemController(service: FakeLoginItemService(), isInApplicationsFolder: true)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertFalse(controller.needsAttention)
        XCTAssertEqual(controller.statusMessage, "Drift won't open at login.")
    }

    func testEnableAndDisable() {
        let service = FakeLoginItemService()
        let controller = LoginItemController(service: service, isInApplicationsFolder: true)
        controller.setEnabled(true)
        XCTAssertTrue(controller.isEnabled)
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertTrue(controller.statusMessage.contains("opens automatically"))

        controller.setEnabled(false)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertEqual(service.unregisterCalls, 1)
    }

    func testRequiresApprovalOffersSystemSettings() {
        let service = FakeLoginItemService()
        service.statusAfterRegister = .requiresApproval
        let controller = LoginItemController(service: service, isInApplicationsFolder: true)
        controller.setEnabled(true)
        XCTAssertTrue(controller.isEnabled)
        XCTAssertTrue(controller.needsAttention)
        XCTAssertTrue(controller.offersSystemSettings)
        XCTAssertTrue(controller.statusMessage.contains("Login Items"))
        controller.openSystemSettings()
        XCTAssertTrue(service.openedSettings)
    }

    func testRegistrationFailureExplainsFallback() {
        let service = FakeLoginItemService()
        service.registerError = NSError(domain: "SMAppServiceErrorDomain", code: 1,
                                        userInfo: [NSLocalizedDescriptionKey: "Operation not permitted."])
        let controller = LoginItemController(service: service, isInApplicationsFolder: false)
        controller.setEnabled(true)
        XCTAssertFalse(controller.isEnabled)
        XCTAssertTrue(controller.needsAttention)
        XCTAssertTrue(controller.offersSystemSettings)
        XCTAssertTrue(controller.statusMessage.contains("Operation not permitted"))
        XCTAssertFalse(controller.statusMessage.contains("permitted.."))
        XCTAssertTrue(controller.statusMessage.contains("Applications folder"))
        XCTAssertTrue(controller.statusMessage.contains("manually"))
    }

    func testErrorClearsOnSuccessfulRetry() {
        let service = FakeLoginItemService()
        service.registerError = NSError(domain: "x", code: 1)
        let controller = LoginItemController(service: service, isInApplicationsFolder: true)
        controller.setEnabled(true)
        XCTAssertNotNil(controller.lastErrorDescription)
        service.registerError = nil
        controller.setEnabled(true)
        XCTAssertNil(controller.lastErrorDescription)
        XCTAssertTrue(controller.isEnabled)
    }

    func testNotFoundOutsideApplicationsSuggestsMoving() {
        let service = FakeLoginItemService()
        service.status = .notFound
        let controller = LoginItemController(service: service, isInApplicationsFolder: false)
        XCTAssertTrue(controller.offersSystemSettings)
        XCTAssertTrue(controller.statusMessage.contains("Applications folder"))
    }
}
