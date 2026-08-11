import Foundation

// この時点では `--version` (spec §5.2.1) のみを実装した暫定のエントリポイント。
// 本来の引数パースは後続 issue で実装し、ここを丸ごと置き換える。

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments == ["--version"] {
    print("recbox \(recboxVersion)")
    exit(0)
}

let message = "recbox: --version 以外の引数はまだ実装されていません\n"
FileHandle.standardError.write(Data(message.utf8))
exit(1)
