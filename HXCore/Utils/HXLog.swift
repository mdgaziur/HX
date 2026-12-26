//
//  HXLog.swift
//  hx
//
//  Created by MD Gaziur Rahman Noor on 21/11/26.
//

import Foundation

private struct StandardError: TextOutputStream, Sendable {
    func write(_ string: String) {
        guard let data = string.data(using: .utf8) else { return }
        FileHandle.standardError.write(data)
    }
}

private var standardError = StandardError()

private func anyToStr(_ items: Any..., separator: String = " ") -> String {
    items.map { "\($0)" }.joined(separator: separator)
}

func hxLogGuestFatal(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    standardError.write(
        "\nHX: fatal[Guest:\(Date().timeIntervalSince1970)]: \(anyToStr(items, separator: separator))\(terminator)"
    )
}

func hxLogGuestError(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    standardError.write(
        "\nHX: error[Guest:\(Date().timeIntervalSince1970)]: \(anyToStr(items, separator: separator))\(terminator)"
    )
}

func hxLogGuestWarning(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    standardError.write(
        "\nHX: warning[Guest:\(Date().timeIntervalSince1970)]: \(anyToStr(items, separator: separator))\(terminator)"
    )
}

func hxLogGuestInfo(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    print(
        "info[Guest:\(Date().timeIntervalSince1970)]: \(anyToStr(items, separator: separator))\(terminator)"
    )
}
