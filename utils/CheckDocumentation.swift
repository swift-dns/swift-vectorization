import Foundation
import SwiftParser
import SwiftParserDiagnostics
import SwiftSyntax

private func names(in pattern: PatternSyntax) -> [TokenSyntax] {
    switch pattern.as(PatternSyntaxEnum.self) {
    case .identifierPattern(let identifier):
        return [identifier.identifier]
    case .tuplePattern(let tuple):
        return tuple.elements.flatMap { names(in: $0.pattern) }
    case .valueBindingPattern(let binding):
        return names(in: binding.pattern)
    default:
        return []
    }
}

private func names(in declaration: DeclSyntax) -> [TokenSyntax] {
    if let named = declaration.asProtocol(NamedDeclSyntax.self) {
        return [named.name]
    }
    switch declaration.as(DeclSyntaxEnum.self) {
    case .variableDecl(let variable):
        return variable.bindings.flatMap { names(in: $0.pattern) }
    case .enumCaseDecl(let enumCase):
        return enumCase.elements.map(\.name)
    case .initializerDecl(let initializer):
        return [initializer.initKeyword]
    case .deinitializerDecl(let deinitializer):
        return [deinitializer.deinitKeyword]
    case .subscriptDecl(let subscriptDeclaration):
        return [subscriptDeclaration.subscriptKeyword]
    default:
        return []
    }
}

private func hasDocumentation(_ declaration: DeclSyntax) -> Bool {
    declaration.leadingTrivia.contains { piece in
        switch piece {
        case .docLineComment(let text):
            return !text.dropFirst(3).allSatisfy(\.isWhitespace)
        case .docBlockComment(let text):
            return !text.dropFirst(3).dropLast(2).allSatisfy { $0.isWhitespace || $0 == "*" }
        default:
            return false
        }
    }
}

private struct DocumentationCheck {
    let file: String
    let locations: SourceLocationConverter
    var declarationCount = 0
    var undocumentedCount = 0

    mutating func check(_ declarations: some Sequence<DeclSyntax>) {
        for declaration in declarations {
            if let conditional = declaration.as(IfConfigDeclSyntax.self) {
                for clause in conditional.clauses {
                    switch clause.elements {
                    case .statements(let statements):
                        check(statements.lazy.compactMap { $0.item.as(DeclSyntax.self) })
                    case .decls(let members):
                        check(members.lazy.map(\.decl))
                    default:
                        break
                    }
                }
                continue
            }

            let names = names(in: declaration)
            declarationCount += names.count
            if !names.isEmpty && !hasDocumentation(declaration) {
                for name in names {
                    let location = locations.location(for: name.positionAfterSkippingLeadingTrivia)
                    let position = "\(file):\(location.line):\(location.column)"
                    print("\(position): error: missing documentation for '\(name.text)'")
                }
                undocumentedCount += names.count
            }

            if let group = declaration.asProtocol(DeclGroupSyntax.self) {
                check(group.memberBlock.members.lazy.map(\.decl))
            }
        }
    }
}

let directory = CommandLine.arguments.dropFirst().first ?? "Sources/Vectorization"
let files = try FileManager.default.subpathsOfDirectory(atPath: directory)
    .filter { $0.hasSuffix(".swift") }
    .sorted()
guard !files.isEmpty else {
    print("error: no Swift files found in \(directory)")
    exit(EXIT_FAILURE)
}

var declarationCount = 0
var undocumentedCount = 0
var failedToParse = false
for path in files {
    let file = "\(directory)/\(path)"
    let source = try String(contentsOfFile: file, encoding: .utf8)
    let tree = Parser.parse(source: source)
    let locations = SourceLocationConverter(fileName: file, tree: tree)

    if tree.hasError {
        for diagnostic in ParseDiagnosticsGenerator.diagnostics(for: tree) {
            let location = locations.location(for: diagnostic.position)
            print("\(file):\(location.line):\(location.column): error: \(diagnostic.message)")
        }
        failedToParse = true
        continue
    }

    var check = DocumentationCheck(file: file, locations: locations)
    check.check(tree.statements.lazy.compactMap { $0.item.as(DeclSyntax.self) })
    declarationCount += check.declarationCount
    undocumentedCount += check.undocumentedCount
}

print("Checked \(declarationCount) declarations in \(files.count) Swift files.")
print("\(undocumentedCount) missing documentation.")
exit(failedToParse || undocumentedCount > 0 ? EXIT_FAILURE : EXIT_SUCCESS)
