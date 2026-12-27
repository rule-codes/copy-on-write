import SwiftSyntax
import SwiftSyntaxMacros

extension Macro {

    @frozen public struct Property {}
}

extension Macro.Property: AccessorMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingAccessorsOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AccessorDeclSyntax] {
        guard let varDecl = declaration.as(VariableDeclSyntax.self),
            let binding = varDecl.bindings.first,
            let identifier = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier.text
        else {
            return []
        }

        let read: AccessorDeclSyntax = parsed(
            """
            _read {
                yield storage.value.\(identifier)
            }
            """
        )
        guard varDecl.bindingSpecifier.tokenKind != .keyword(.let) else { return [read] }
        return [
            read,
            parsed(
                """
                _modify {
                    yield &storage.value.\(identifier)
                }
                """
            ),
        ]
    }
}
