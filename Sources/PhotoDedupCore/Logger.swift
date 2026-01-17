import Foundation

// MARK: - Log Level

/// Log levels for the session logger.
public enum LogLevel: Int, Comparable, CustomStringConvertible {
    case debug = 0
    case info = 1
    case warning = 2
    case error = 3

    public var description: String {
        switch self {
        case .debug: return "DEBUG"
        case .info: return "INFO"
        case .warning: return "WARNING"
        case .error: return "ERROR"
        }
    }

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - Session Logger

/// File-based logger for session logging with rotation.
///
/// The SessionLogger provides:
/// - Log levels: debug, info, warning, error
/// - Thread-safe file writing
/// - Auto-creation of log directory
/// - Log rotation (keeps last 10 log files)
/// - Session-based logging with unique session IDs
///
/// ## Usage
/// ```swift
/// let logger = SessionLogger.shared
/// logger.info("Scan started")
/// logger.warning("iCloud photo detected, using thumbnail")
/// logger.error("Failed to hash photo: \(error)")
/// ```
public final class SessionLogger: @unchecked Sendable {

    // MARK: - Singleton

    /// Shared singleton instance.
    public static let shared = SessionLogger()

    // MARK: - Properties

    /// Directory for log files.
    private let logDirectory: URL

    /// Current log file URL.
    private var currentLogFile: URL?

    /// Unique session ID for this run.
    public let sessionId: String

    /// Minimum log level to write (defaults to info).
    public var minimumLevel: LogLevel = .info

    /// Maximum number of log files to keep.
    public static let maxLogFiles = 10

    /// File handle for current log file.
    private var fileHandle: FileHandle?

    /// Lock for thread-safe writing.
    private let lock = NSLock()

    /// Date formatter for timestamps.
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    /// Date formatter for log file names.
    private let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    // MARK: - Initialization

    /// Creates a SessionLogger with the default log directory.
    public convenience init() {
        let logDirectory = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs")
            .appendingPathComponent("photo-dedup")
        self.init(logDirectory: logDirectory)
    }

    /// Creates a SessionLogger with a custom log directory.
    /// - Parameter logDirectory: The directory to store log files.
    public init(logDirectory: URL) {
        self.logDirectory = logDirectory
        self.sessionId = UUID().uuidString
        setupLogging()
    }

    deinit {
        closeLogFile()
    }

    // MARK: - Setup

    /// Sets up the logging system.
    private func setupLogging() {
        do {
            // Create log directory if needed
            try FileManager.default.createDirectory(
                at: logDirectory,
                withIntermediateDirectories: true,
                attributes: nil
            )

            // Create log file
            let filename = "photo-dedup_\(filenameDateFormatter.string(from: Date()))_\(sessionId.prefix(8)).log"
            currentLogFile = logDirectory.appendingPathComponent(filename)

            // Create the file
            FileManager.default.createFile(atPath: currentLogFile!.path, contents: nil, attributes: nil)

            // Open file handle
            fileHandle = try FileHandle(forWritingTo: currentLogFile!)

            // Rotate old logs
            rotateLogsIfNeeded()

            // Write session header
            writeLogHeader()

        } catch {
            // If logging setup fails, we'll just not log to file
            print("[SessionLogger] Failed to setup logging: \(error.localizedDescription)")
        }
    }

    /// Writes the log file header.
    private func writeLogHeader() {
        let header = """
        ================================================================================
        Photo-Dedup Session Log
        Session ID: \(sessionId)
        Started: \(dateFormatter.string(from: Date()))
        Version: \(PhotoDedupCore.version)
        ================================================================================

        """
        writeRaw(header)
    }

    /// Rotates old log files, keeping only the most recent ones.
    private func rotateLogsIfNeeded() {
        do {
            let fileManager = FileManager.default
            let logFiles = try fileManager.contentsOfDirectory(at: logDirectory, includingPropertiesForKeys: [.creationDateKey])
                .filter { $0.pathExtension == "log" }
                .sorted { file1, file2 in
                    let date1 = (try? file1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
                    let date2 = (try? file2.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
                    return date1 > date2 // Most recent first
                }

            // Delete old logs beyond max count
            if logFiles.count > Self.maxLogFiles {
                for fileToDelete in logFiles.dropFirst(Self.maxLogFiles) {
                    try? fileManager.removeItem(at: fileToDelete)
                }
            }
        } catch {
            // Ignore rotation errors
        }
    }

    /// Closes the current log file.
    private func closeLogFile() {
        lock.lock()
        defer { lock.unlock() }

        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
    }

    // MARK: - Logging Methods

    /// Logs a debug message.
    /// - Parameters:
    ///   - message: The message to log.
    ///   - file: The source file (auto-populated).
    ///   - function: The function name (auto-populated).
    ///   - line: The line number (auto-populated).
    public func debug(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .debug, message: message, file: file, function: function, line: line)
    }

    /// Logs an info message.
    /// - Parameters:
    ///   - message: The message to log.
    ///   - file: The source file (auto-populated).
    ///   - function: The function name (auto-populated).
    ///   - line: The line number (auto-populated).
    public func info(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .info, message: message, file: file, function: function, line: line)
    }

    /// Logs a warning message.
    /// - Parameters:
    ///   - message: The message to log.
    ///   - file: The source file (auto-populated).
    ///   - function: The function name (auto-populated).
    ///   - line: The line number (auto-populated).
    public func warning(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .warning, message: message, file: file, function: function, line: line)
    }

    /// Logs an error message.
    /// - Parameters:
    ///   - message: The message to log.
    ///   - file: The source file (auto-populated).
    ///   - function: The function name (auto-populated).
    ///   - line: The line number (auto-populated).
    public func error(
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .error, message: message, file: file, function: function, line: line)
    }

    /// Logs a message at the specified level.
    /// - Parameters:
    ///   - level: The log level.
    ///   - message: The message to log.
    ///   - file: The source file.
    ///   - function: The function name.
    ///   - line: The line number.
    public func log(
        level: LogLevel,
        message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        guard level >= minimumLevel else { return }

        let timestamp = dateFormatter.string(from: Date())
        let filename = (file as NSString).lastPathComponent
        let logLine = "[\(timestamp)] [\(level)] [\(filename):\(line)] \(message)\n"

        writeRaw(logLine)
    }

    /// Logs scan start event.
    /// - Parameter mode: The detection mode.
    public func logScanStart(mode: DetectionMode) {
        info("Scan started with mode: \(mode.rawValue)")
    }

    /// Logs a scan progress milestone.
    /// - Parameters:
    ///   - processed: Number of photos processed.
    ///   - total: Total number of photos.
    ///   - phase: Current scan phase.
    public func logProgressMilestone(processed: Int, total: Int, phase: ScanProgress.Phase) {
        let percentage = total > 0 ? (processed * 100) / total : 0
        info("Progress: \(processed)/\(total) (\(percentage)%) - Phase: \(phase.rawValue)")
    }

    /// Logs scan completion.
    /// - Parameter result: The scan result.
    public func logScanComplete(result: ScanResult) {
        info("Scan completed in \(String(format: "%.1f", result.duration)) seconds")
        info("Results: \(result.duplicateGroupCount) groups, \(result.duplicatePhotoCount) duplicates")
        info("Estimated savings: \(formatBytes(result.estimatedSavings))")
    }

    /// Logs a photo processing error.
    /// - Parameters:
    ///   - photoId: The photo identifier.
    ///   - errorMessage: The error message.
    public func logPhotoError(photoId: String, errorMessage: String) {
        error("Failed to process photo \(photoId): \(errorMessage)")
    }

    /// Logs an iCloud photo warning.
    /// - Parameter photoId: The photo identifier.
    public func logICloudPhoto(photoId: String) {
        warning("iCloud-only photo detected: \(photoId), using thumbnail for hashing")
    }

    /// Logs a corrupted image.
    /// - Parameters:
    ///   - photoId: The photo identifier.
    ///   - errorMessage: The error message.
    public func logCorruptedImage(photoId: String, errorMessage: String) {
        warning("Corrupted image skipped: \(photoId) - \(errorMessage)")
    }

    // MARK: - Private Helpers

    /// Writes raw text to the log file.
    private func writeRaw(_ text: String) {
        lock.lock()
        defer { lock.unlock() }

        guard let data = text.data(using: .utf8),
              let handle = fileHandle else {
            return
        }

        do {
            try handle.write(contentsOf: data)
        } catch {
            // Ignore write errors
        }
    }

    /// Formats bytes as a human-readable string.
    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    // MARK: - Public Accessors

    /// Returns the path to the current log file.
    public var logFilePath: String? {
        currentLogFile?.path
    }

    /// Returns the URL to the log directory.
    public var logDirectoryURL: URL {
        logDirectory
    }

    /// Flushes any buffered log data to disk.
    public func flush() {
        lock.lock()
        defer { lock.unlock() }

        try? fileHandle?.synchronize()
    }
}

// MARK: - Error Report

/// A report of errors that occurred during processing.
public struct ErrorReport: Codable, Sendable {
    /// Number of corrupted images encountered.
    public var corruptedImageCount: Int = 0

    /// Number of iCloud-only images that used thumbnails.
    public var iCloudThumbnailCount: Int = 0

    /// Number of photos that failed to process.
    public var failedPhotoCount: Int = 0

    /// List of corrupted image IDs.
    public var corruptedImageIds: [String] = []

    /// List of failed photo IDs with error messages.
    public var failedPhotos: [String: String] = [:]

    /// Creates an empty error report.
    public init() {}

    /// Whether any errors occurred.
    public var hasErrors: Bool {
        corruptedImageCount > 0 || failedPhotoCount > 0
    }

    /// Total number of skipped photos.
    public var totalSkipped: Int {
        corruptedImageCount + failedPhotoCount
    }

    /// Returns a summary of the errors.
    public var summary: String {
        var lines: [String] = []

        if corruptedImageCount > 0 {
            lines.append("Corrupted images: \(corruptedImageCount)")
        }

        if iCloudThumbnailCount > 0 {
            lines.append("iCloud photos (used thumbnail): \(iCloudThumbnailCount)")
        }

        if failedPhotoCount > 0 {
            lines.append("Failed to process: \(failedPhotoCount)")
        }

        return lines.isEmpty ? "No errors" : lines.joined(separator: "\n")
    }
}

// MARK: - Thread-Safe Error Report

/// A thread-safe wrapper for ErrorReport.
public final class ThreadSafeErrorReport: @unchecked Sendable {
    private var report = ErrorReport()
    private let lock = NSLock()

    public init() {}

    /// Adds a corrupted image to the report.
    public func addCorruptedImage(id: String) {
        lock.lock()
        defer { lock.unlock() }

        report.corruptedImageCount += 1
        if report.corruptedImageIds.count < 100 { // Limit stored IDs
            report.corruptedImageIds.append(id)
        }
    }

    /// Adds an iCloud thumbnail usage to the report.
    public func addICloudThumbnail() {
        lock.lock()
        defer { lock.unlock() }

        report.iCloudThumbnailCount += 1
    }

    /// Adds a failed photo to the report.
    public func addFailedPhoto(id: String, error: String) {
        lock.lock()
        defer { lock.unlock() }

        report.failedPhotoCount += 1
        if report.failedPhotos.count < 100 { // Limit stored errors
            report.failedPhotos[id] = error
        }
    }

    /// Returns a copy of the current report.
    public var currentReport: ErrorReport {
        lock.lock()
        defer { lock.unlock() }
        return report
    }
}
