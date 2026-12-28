// Linux CI only: Apple CryptoKit is not present in the Ubuntu Swift runtime.
// Exercise the exact archive/loader code against the same SHA-256 via system
// OpenSSL. This module is never included in the iOS app or its Xcode project.
import Foundation

public enum SHA256 {
    public static func hash(data: Data) -> [UInt8] {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = ["dgst", "-sha256", "-binary"]
        process.standardInput = input
        process.standardOutput = output
        try! process.run()
        input.fileHandleForWriting.write(data)
        try! input.fileHandleForWriting.close()
        let digest = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0 && digest.count == 32)
        return Array(digest)
    }
}
