import Foundation

@main
enum Main {
    @MainActor static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--write-icon"), CommandLine.arguments.indices.contains(i + 1) {
            return IconArt.write(to: CommandLine.arguments[i + 1])
        }
        DotfilesApp.main()
    }
}
