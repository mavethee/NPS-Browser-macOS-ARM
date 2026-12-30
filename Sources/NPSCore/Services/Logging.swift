import Foundation
import OSLog

public enum NPSLog {
    private static let subsystem = "JK3Y.NPS-Browser"

    public static let general = Logger(subsystem: subsystem, category: "general")
    public static let network = Logger(subsystem: subsystem, category: "network")
    public static let download = Logger(subsystem: subsystem, category: "download")
    public static let extraction = Logger(subsystem: subsystem, category: "extraction")
    public static let storage = Logger(subsystem: subsystem, category: "storage")
}
