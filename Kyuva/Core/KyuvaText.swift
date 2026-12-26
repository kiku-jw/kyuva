import Foundation

/// Strings shared by the three app targets and the standalone Swift package.
func kyuvaText(_ key: String, _ arguments: CVarArg...) -> String {
    #if SWIFT_PACKAGE
    let bundle = Bundle.module
    #else
    let bundle = Bundle.main
    #endif
    let format = bundle.localizedString(forKey: key, value: nil, table: nil)
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: Locale.current, arguments: arguments)
}
