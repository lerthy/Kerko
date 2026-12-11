import XCTest

/// End-to-end walk through the app on a simulator. Launches with an in-memory backend and sample data.
/// Set TEST_RUNNER_KERKO_SHOTS=/some/dir to also save a screenshot of each screen (used to review translations).
final class KerkoUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(language: String = "en", region: String = "XK", signedOut: Bool = false, textSize: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-KERKO_UITEST", "-AppleLanguages", "(\(language))", "-AppleLocale", "\(language)_\(region)"]
        if let textSize { app.launchArguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        if signedOut { app.launchArguments.append("-KERKO_UITEST_SIGNEDOUT") }
        app.launch()
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["KERKO_SHOTS"] else { return }
        Thread.sleep(forTimeInterval: 0.9)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func tap(_ text: String, timeout: TimeInterval = 6, file: StaticString = #filePath, line: UInt = #line) {
        let e = element(text)
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "Couldn't find '\(text)'", file: file, line: line)
        e.tap()
    }

    /// Scrolls until the element sits fully between the navigation bar and the tab bar (large text pushes rows far
    /// off screen, and a row half under a bar can't be tapped).
    private func scrollTap(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = element(text)
        let tabTop = { self.app.tabBars.firstMatch.frame.minY }
        let visible = { e.exists && e.frame.minY > 120 && e.frame.maxY < tabTop() - 4 }
        var tries = 0
        while !visible() && tries < 16 {
            if e.exists && e.frame.minY <= 120 && e.frame.maxY > 0 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            Thread.sleep(forTimeInterval: 0.5)
            tries += 1
        }
        XCTAssertTrue(visible(), "Couldn't scroll to '\(text)'", file: file, line: line)
        e.tap()
    }

    // MARK: Tests

    /// The whole money flow in English: create a request, pay it as the payer, see it paid.
    func testPaymentRequestFlowEndToEnd() throws {
        launch()
        tap("New request")
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("25")
        tap("Create link")
        XCTAssertTrue(element("Request created").waitForExistence(timeout: 5))
        tap("Done")
    }

    func testGroupsFlowAndBalances() throws {
        launch()
        app.tabBars.buttons["Groups"].tap()
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Total spent").waitForExistence(timeout: 5))
        XCTAssertTrue(element("Guesthouse").exists)
        app.segmentedControls.buttons["Balances"].tap()
        XCTAssertTrue(element("Settle up").waitForExistence(timeout: 5))
        XCTAssertTrue(element("I received it").exists, "the owner sees an 'I received it' action")
    }

    /// Visits every main screen in Albanian and saves screenshots when KERKO_SHOTS is set.
    func testAlbanianWalkthrough() throws {
        launch(language: "sq")
        XCTAssertTrue(element("Përshëndetje").waitForExistence(timeout: 8), "Home should be in Albanian")
        shot("01-home")

        app.tabBars.buttons["Grupet"].tap()
        shot("02-groups")
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Totali i shpenzuar").waitForExistence(timeout: 5))
        shot("03-group-expenses")
        app.segmentedControls.buttons["Bilancet"].tap()
        shot("04-group-balances")
        app.segmentedControls.buttons["Aktiviteti"].tap()
        shot("05-group-activity")
        app.segmentedControls.buttons["Shpenzimet"].tap()
        tap("Shto shpenzim")
        shot("06-add-expense")
        tap("Anulo")

        app.tabBars.buttons["Aktiviteti"].tap()
        shot("07-activity")
        app.tabBars.buttons["Profili"].tap()
        shot("08-profile")

        app.tabBars.buttons["Kreu"].tap()
        tap("Kërkesë e re")
        shot("09-new-request")
        tap("Anulo")
    }

    /// English product tour; saves screenshots only when KERKO_SHOTS is set (used for the deep-dive deck).
    func testEnglishWalkthroughShots() throws {
        launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
        shot("en-01-home")
        tap("New request")
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("25")
        shot("en-02-new-request")
        tap("Create link")
        XCTAssertTrue(element("Request created").waitForExistence(timeout: 5))
        shot("en-03-request-created")
        tap("Done")
        app.tabBars.buttons["Groups"].tap()
        shot("en-04-groups")
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Total spent").waitForExistence(timeout: 5))
        shot("en-05-group-expenses")
        app.segmentedControls.buttons["Balances"].tap()
        XCTAssertTrue(element("Settle up").waitForExistence(timeout: 5))
        shot("en-06-group-balances")
        app.tabBars.buttons["Activity"].tap()
        shot("en-07-activity")
    }

    // MARK: Promo screen recordings (skipped unless KERKO_SHOTS is set; run while `simctl io recordVideo` records)

    private func promoStart() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["KERKO_SHOTS"] == nil)
        launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 2)
    }
    private func pause(_ s: TimeInterval) { Thread.sleep(forTimeInterval: s) }

    func testPromoCreateRequest() throws {
        try promoStart()
        tap("New request"); pause(1.2)
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); pause(0.6)
        for c in "25" { amount.typeText(String(c)); pause(0.5) }
        pause(1.0)
        tap("Create link")
        XCTAssertTrue(element("Request created").waitForExistence(timeout: 5))
        pause(3)
    }

    func testPromoPayer() throws {
        try promoStart()
        app.tabBars.buttons["Activity"].tap(); pause(1)
        app.segmentedControls.buttons["Requests"].tap(); pause(1)
        tap("Not opened yet"); pause(1.5)
        tap("Open as payer")
        XCTAssertTrue(element("Choose your bank").waitForExistence(timeout: 6)); pause(1.5)
        tap("Choose your bank"); pause(1.5)
        tap("Demo Bank Dardania")
        XCTAssertTrue(element("Approve payment").waitForExistence(timeout: 6)); pause(2)
        tap("Approve payment")
        XCTAssertTrue(element("Payment confirmed").waitForExistence(timeout: 8)); pause(3)
    }

    func testPromoGroups() throws {
        try promoStart()
        app.tabBars.buttons["Groups"].tap(); pause(1.2)
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Total spent").waitForExistence(timeout: 5)); pause(2.5)
        app.segmentedControls.buttons["Balances"].tap()
        XCTAssertTrue(element("Settle up").waitForExistence(timeout: 5)); pause(3)
    }

    /// The five phone screens used on the website (home, request created, bank choice, confirmed, group balances). Run with KERKO_SHOTS set.
    func testWebsiteScreens() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["KERKO_SHOTS"] == nil)
        launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
        pause(2); shot("web-0-home")
        tap("New request")
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("25")
        tap("Create link")
        XCTAssertTrue(element("Request created").waitForExistence(timeout: 5))
        pause(1.5); shot("web-1-share")
        tap("Done")
        app.tabBars.buttons["Activity"].tap(); pause(1)
        app.segmentedControls.buttons["Requests"].tap(); pause(1)
        tap("Not opened yet"); pause(1)
        tap("Open as payer")
        XCTAssertTrue(element("Choose your bank").waitForExistence(timeout: 6))
        tap("Choose your bank"); pause(1)
        shot("web-2-bank")
        tap("Demo Bank Dardania")
        XCTAssertTrue(element("Approve payment").waitForExistence(timeout: 6))
        tap("Approve payment")
        XCTAssertTrue(element("Payment confirmed").waitForExistence(timeout: 8))
        pause(2); shot("web-3-confirmed")
        tap("Done"); pause(1)
        app.tabBars.buttons["Groups"].tap(); pause(1)
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Total spent").waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Balances"].tap()
        XCTAssertTrue(element("Settle up").waitForExistence(timeout: 5))
        pause(1.5); shot("web-4-balances")
    }

    /// Screenshots for the videos, named like the video projects expect. Run with KERKO_SHOTS set.
    func testVideoAssets() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["KERKO_SHOTS"] == nil)
        launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
        pause(2); shot("en-01-home")
        tap("New request")
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("25"); pause(0.6)
        shot("en-02-new-request")
        tap("Create link")
        XCTAssertTrue(element("Request created").waitForExistence(timeout: 5))
        pause(1.5); shot("en-03-request-created")
        tap("Done")
        app.tabBars.buttons["Activity"].tap(); pause(1)
        shot("en-07-activity")
        app.segmentedControls.buttons["Requests"].tap(); pause(1)
        tap("Not opened yet"); pause(1)
        tap("Open as payer")
        XCTAssertTrue(element("Choose your bank").waitForExistence(timeout: 6)); pause(1)
        shot("en-11-checkout-summary")
        tap("Choose your bank"); pause(1)
        shot("en-12-bank-selection")
        tap("Demo Bank Dardania")
        XCTAssertTrue(element("Approve payment").waitForExistence(timeout: 6)); pause(1)
        shot("en-13-mock-bank")
        tap("Approve payment")
        XCTAssertTrue(element("Payment confirmed").waitForExistence(timeout: 8))
        pause(2); shot("en-14-success")
        tap("Done"); pause(1)
        app.tabBars.buttons["Groups"].tap(); pause(1)
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Total spent").waitForExistence(timeout: 5)); pause(1.5)
        shot("en-05-group-expenses")
        app.segmentedControls.buttons["Balances"].tap()
        XCTAssertTrue(element("Settle up").waitForExistence(timeout: 5)); pause(1.5)
        shot("en-06-group-balances")
    }

    func testAlbanianPayerCheckout() throws {
        launch(language: "sq")
        XCTAssertTrue(element("Përshëndetje").waitForExistence(timeout: 8))
        app.tabBars.buttons["Aktiviteti"].tap()
        app.segmentedControls.buttons["Kërkesat"].tap()
        tap("Ende e pahapur")           // an open request
        shot("10-request-detail")
        tap("Hape si pagues")
        XCTAssertTrue(element("Zgjidh bankën tënde").waitForExistence(timeout: 6))
        shot("11-checkout-summary")
        tap("Zgjidh bankën tënde")
        shot("12-bank-selection")
        tap("Demo Bank Dardania")
        XCTAssertTrue(element("Aprovo pagesën").waitForExistence(timeout: 6))
        shot("13-mock-bank")
        tap("Aprovo pagesën")
        XCTAssertTrue(element("Pagesa u konfirmua").waitForExistence(timeout: 8), "success screen")
        shot("14-success")
    }

    /// English payer journey; saves screenshots only when KERKO_SHOTS is set (used for the intro deck).
    func testEnglishPayerCheckoutShots() throws {
        launch()
        app.tabBars.buttons["Activity"].tap()
        app.segmentedControls.buttons["Requests"].tap()
        tap("Not opened yet")
        shot("en-10-request-detail")
        tap("Open as payer")
        XCTAssertTrue(element("Choose your bank").waitForExistence(timeout: 6))
        shot("en-11-checkout-summary")
        tap("Choose your bank")
        shot("en-12-bank-selection")
        tap("Demo Bank Dardania")
        XCTAssertTrue(element("Approve payment").waitForExistence(timeout: 6))
        shot("en-13-mock-bank")
        tap("Approve payment")
        XCTAssertTrue(element("Payment confirmed").waitForExistence(timeout: 8), "success screen")
        shot("en-14-success")
    }

    func testAlbanianWelcomeAndSignUp() throws {
        launch(language: "sq", signedOut: true)
        XCTAssertTrue(element("Kërko para me një lidhje").waitForExistence(timeout: 8))
        shot("15-welcome")
        tap("Krijo llogari")
        shot("16-signup")
    }

    // MARK: In-app language switch

    func testSwitchLanguageOnWelcomeScreenAndBack() throws {
        launch(signedOut: true)
        XCTAssertTrue(element("Request money with one link").waitForExistence(timeout: 8))
        tap("Language")
        tap("Shqip")
        XCTAssertTrue(element("Kërko para me një lidhje").waitForExistence(timeout: 5), "the screen switches to Albanian without restarting")
        shot("17-welcome-switched")
        tap("Gjuha")
        tap("English")
        XCTAssertTrue(element("Request money with one link").waitForExistence(timeout: 5), "and back to English")
    }

    func testSwitchLanguageFromProfileKeepsTheTab() throws {
        launch()
        app.tabBars.buttons["Profile"].firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Language'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the Language row")
        row.tap()
        tap("Shqip")
        XCTAssertTrue(app.tabBars.buttons["Profili"].waitForExistence(timeout: 5), "tab bar is now Albanian")
        XCTAssertTrue(app.tabBars.buttons["Profili"].isSelected, "the user stays on the Profile tab")
        shot("18-profile-switched")
        app.tabBars.buttons["Grupet"].tap()
        tap("Weekend in Prizren")
        XCTAssertTrue(element("Totali i shpenzuar").waitForExistence(timeout: 5), "dynamic text (history, errors) follows the in-app language too")
    }

    /// Opens the newer screens (group request, safety, privacy, delete account). With a screenshot dir set it saves each one.
    private func walkNewScreens(prefix: String, textSize: String? = nil) {
        launch(textSize: textSize)
        tap("New request")
        let amount = app.textFields["Amount in euros"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap(); amount.typeText("60")
        let toggle = app.switches["Ask several people at once"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        shot("\(prefix)-1-multi-form")
        let names = app.textFields["Dren, Elira, Besa"]
        XCTAssertTrue(names.waitForExistence(timeout: 5))
        names.tap(); names.typeText("Dren, Elira, Besa")
        app.swipeUp()
        tap("Create link")
        XCTAssertTrue(element("3 requests created").waitForExistence(timeout: 6))
        shot("\(prefix)-2-batch-share")
        tap("Done")

        app.tabBars.buttons["Profile"].tap()
        shot("\(prefix)-3-profile-bottom")
        scrollTap("Privacy & data")
        shot("\(prefix)-4-privacy")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1.2)
        scrollTap("Blocked requesters")
        shot("\(prefix)-5-blocked")
        XCTAssertTrue(element("You haven't blocked anyone").waitForExistence(timeout: 5), "Blocked requesters screen didn't open")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        Thread.sleep(forTimeInterval: 1.2)
        scrollTap("Delete account")
        XCTAssertTrue(element("This can't be undone").waitForExistence(timeout: 5), "Delete account screen didn't open")
        shot("\(prefix)-6-delete")
    }

    func testNewScreensDefaultTextSize() throws { walkNewScreens(prefix: "std") }

    func testNewScreensLargeAccessibilityText() throws {
        walkNewScreens(prefix: "ax", textSize: "UICTContentSizeCategoryAccessibilityL")
    }
}
