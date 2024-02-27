//
//  Logger+Extension.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 27.02.2024.
//

import OSLog

extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier!

    static let dev = Logger(subsystem: subsystem, category: "Development")
}
