import XCTest
@testable import MyUsageCLI

final class CLIArgumentsTests: XCTestCase {
    func testParsesProviderAndForce() throws {
        let parsed = try CLIArguments.parse(["Codex", "--force"])
        XCTAssertEqual(parsed.providerID, "codex")
        XCTAssertTrue(parsed.force)
    }

    func testRejectsUnknownOptionsAndMultipleProviders() {
        XCTAssertThrowsError(try CLIArguments.parse(["--json"]))
        XCTAssertThrowsError(try CLIArguments.parse(["claude", "codex"]))
    }

    func testParsesMCPSubcommandAlone() throws {
        XCTAssertTrue(try CLIArguments.parse(["mcp"]).runMCP)
        XCTAssertThrowsError(try CLIArguments.parse(["mcp", "codex"]))
        XCTAssertThrowsError(try CLIArguments.parse(["mcp", "--force"]))
        XCTAssertEqual(try CLIArguments.parse(["mcp", "--self", "Codex"]).selfProviderID, "codex")
        XCTAssertThrowsError(try CLIArguments.parse(["mcp", "--self"]))
        XCTAssertThrowsError(try CLIArguments.parse(["--self", "codex"]))
    }
}
