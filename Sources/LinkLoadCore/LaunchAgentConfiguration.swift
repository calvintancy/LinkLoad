import Foundation

public struct LaunchAgentConfiguration: Equatable, Sendable {
    public static let label = "app.linkload.LinkLoad"

    public enum Inspection: Equatable, Sendable {
        case current
        case executableMismatch(String)
        case malformed
    }

    public enum ConfigurationError: Error, Equatable {
        case executablePathMustBeAbsolute
    }

    public let executablePath: String

    public init(executablePath: String) {
        self.executablePath = executablePath
    }

    public func propertyListData() throws -> Data {
        guard (executablePath as NSString).isAbsolutePath else {
            throw ConfigurationError.executablePathMustBeAbsolute
        }

        let propertyList: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "AssociatedBundleIdentifiers": [Self.label],
        ]
        return try PropertyListSerialization.data(
            fromPropertyList: propertyList,
            format: .xml,
            options: 0
        )
    }

    public func writeAtomically(to fileURL: URL) throws {
        try propertyListData().write(to: fileURL, options: .atomic)
    }

    public func inspect(propertyListData data: Data) -> Inspection {
        let propertyList: Any
        do {
            propertyList = try PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: nil
            )
        } catch {
            return .malformed
        }

        guard let dictionary = propertyList as? [String: Any] else {
            return .malformed
        }
        guard dictionary["Label"] as? String == Self.label else {
            return .malformed
        }
        guard let arguments = dictionary["ProgramArguments"] as? [String],
              arguments.count == 1,
              let savedExecutablePath = arguments.first,
              (savedExecutablePath as NSString).isAbsolutePath
        else {
            return .malformed
        }
        guard savedExecutablePath == executablePath else {
            return .executableMismatch(savedExecutablePath)
        }
        guard dictionary["RunAtLoad"] as? Bool == true else {
            return .malformed
        }
        guard dictionary["ProcessType"] as? String == "Interactive" else {
            return .malformed
        }
        guard let bundleIdentifiers = dictionary["AssociatedBundleIdentifiers"] as? [String],
              bundleIdentifiers.contains(Self.label)
        else {
            return .malformed
        }
        guard dictionary["KeepAlive"] == nil,
              dictionary["LegacyTimers"] == nil
        else {
            return .malformed
        }
        return .current
    }
}
