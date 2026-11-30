import Foundation

struct CLIArguments: Equatable, Sendable {
    var providerID: String?
    var force = false
    var showHelp = false
    var showVersion = false
    var runMCP = false
    var selfProviderID: String?

    static func parse(_ arguments: [String]) throws -> CLIArguments {
        var parsed = CLIArguments()
        var remaining = arguments.makeIterator()
        while let argument = remaining.next() {
            switch argument {
            case "--force": parsed.force = true
            case "-h", "--help": parsed.showHelp = true
            case "-v", "--version": parsed.showVersion = true
            case "--self":
                guard let value = remaining.next(), !value.hasPrefix("-") else {
                    throw CLIError.usage("--self needs a provider ID, e.g. --self claude.")
                }
                parsed.selfProviderID = value.lowercased()
            case "mcp" where parsed.providerID == nil && !parsed.runMCP: parsed.runMCP = true
            default:
                if argument.hasPrefix("-") {
                    throw CLIError.usage("Unknown option: \(argument)")
                }
                guard parsed.providerID == nil else {
                    throw CLIError.usage("Only one provider can be requested at a time.")
                }
                parsed.providerID = argument.lowercased()
            }
        }
        if parsed.runMCP && (parsed.providerID != nil || parsed.force) {
            throw CLIError.usage("'myusage mcp' takes no other arguments.")
        }
        if parsed.selfProviderID != nil && !parsed.runMCP {
            throw CLIError.usage("--self only applies to 'myusage mcp'.")
        }
        return parsed
    }
}

enum CLIError: Error, Equatable {
    case usage(String)
    case appDefaultsUnavailable
}
