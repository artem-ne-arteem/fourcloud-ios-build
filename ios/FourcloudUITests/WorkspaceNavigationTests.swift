import XCTest

final class WorkspaceNavigationTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testFirstLaunchOffersSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--ui-test-signed-out"]
        app.launch()
        XCTAssertTrue(app.buttons["Sign in to Fourcloud"].waitForExistence(timeout: 10))
    }

    func testHTMLFileOffersCodeAndOfflinePreview() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FOURCLOUD_UI_FIXTURE_ID"] = UUID().uuidString
        app.launch()
        send("Build HTML", in: app)
        let file = app.staticTexts["demo.html"]
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.press(forDuration: 1)
        let code = app.buttons["View code"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "<!doctype html>")).firstMatch.waitForExistence(timeout: 8))
        app.buttons["Done"].firstMatch.tap()

        app.buttons["HTML file actions"].firstMatch.tap()
        let preview = app.buttons["Open in browser"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        preview.tap()
        let script = app.webViews.buttons["Test script"]
        XCTAssertTrue(script.waitForExistence(timeout: 15))
        script.tap()
        XCTAssertTrue(app.webViews.staticTexts["Local script worked"].waitForExistence(timeout: 8))
    }

    func testHistorySendAndRelaunchKeepConversationsSeparate() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FOURCLOUD_UI_FIXTURE_ID"] = UUID().uuidString
        app.launch()

        open("A", in: app)
        XCTAssertTrue(app.staticTexts["Original message in A"].waitForExistence(timeout: 10))
        open("B", in: app)
        XCTAssertTrue(app.staticTexts["Original message in B"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Original message in A"].exists)
        send("Follow up", in: app)
        XCTAssertTrue(app.staticTexts["Reply in B: Follow up"].waitForExistence(timeout: 10))

        open("A", in: app)
        XCTAssertTrue(app.staticTexts["Original message in A"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Reply in B: Follow up"].exists)
        open("B", in: app)
        XCTAssertTrue(app.staticTexts["Reply in B: Follow up"].waitForExistence(timeout: 10))

        app.buttons["chat-new"].tap()
        send("New chat", in: app)
        XCTAssertTrue(app.staticTexts["Reply in C: New chat"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Conversation C"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Reply in C: New chat"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Original message in B"].exists)
    }

    func testChatOpensHistoryWithoutChangingTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FOURCLOUD_UI_FIXTURE_ID"] = UUID().uuidString
        app.launch()
        let directory = app.buttons["chat-directory"]
        XCTAssertTrue(directory.waitForExistence(timeout: 10))
        directory.tap()
        let conversation = app.buttons["history-chat-A"]
        XCTAssertTrue(conversation.waitForExistence(timeout: 10))
        conversation.tap()
        XCTAssertTrue(app.staticTexts["Original message in A"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.buttons["Chat"].isSelected)
    }

    func testMainTabsInBothAppearances() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-theme", appearance]
            app.launchEnvironment["FOURCLOUD_UI_FIXTURE_ID"] = UUID().uuidString
            app.launch()
            let tabs = app.tabBars.firstMatch
            XCTAssertTrue(tabs.waitForExistence(timeout: 10))
            let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
            XCTAssertTrue(composer.waitForExistence(timeout: 10))
            XCTAssertLessThan(composer.frame.height, 110)
            for name in ["Chat", "Chains", "Models", "History", "Profile"] {
                let tab = tabs.buttons[name]
                XCTAssertTrue(tab.exists)
                tab.tap()
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "Fourcloud-\(appearance)-\(name)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            app.terminate()
        }
    }

    private func open(_ id: String, in app: XCUIApplication) {
        let history = app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 10))
        history.tap()
        let row = app.buttons["history-chat-" + id]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
    }

    private func send(_ text: String, in app: XCUIApplication) {
        let composer = app.descendants(matching: .any)["chat-composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        composer.tap()
        composer.typeText(text)
        let send = app.buttons["chat-send"]
        let enabled = NSPredicate(format: "enabled == true")
        expectation(for: enabled, evaluatedWith: send)
        waitForExpectations(timeout: 10)
        send.tap()
    }
}
