//
//  String+Extension.swift
//  TatarBook
//
//  Created by Khalil Sabirov on 10.02.2024.
//

import Foundation

extension String {
    func readJSON<T: Decodable>() throws -> T {
        guard let bundlePath = Bundle.main.path(forResource: self, ofType: "json") else {
            fatalError("Invalid file name")
        }

        do {
            let jsonData = try String(contentsOfFile: bundlePath).data(using: .utf8)
            return try JSONDecoder().decode(T.self, from: jsonData!)
        } catch {
            fatalError("Failed on decoding. \(error.localizedDescription)")
        }
    }
}
