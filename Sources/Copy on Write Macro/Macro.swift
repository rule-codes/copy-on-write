import Algebra_Shape_Syntax
import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxMacros

@frozen public struct Macro {}

extension Macro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {

        guard let structDecl = declaration.as(StructDeclSyntax.self) else {
            throw Macro.Error.onlyApplicableToStruct
        }

        let properties = try extractStoredProperties(from: structDecl)

        guard !properties.isEmpty else {
            throw Macro.Error.noStoredProperties
        }

        let varProperties = properties.filter { $0.isMutable }

        guard !varProperties.isEmpty else {
            throw Macro.Error.noVarProperties
        }

        let isFrozen = structDecl.attributes.contains { element in
            element.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "frozen"
        }

        let fields = generateFields(varProperties, in: structDecl, isFrozen: isFrozen)

        let storageProperty: DeclSyntax = "private var storage: Ownership::Ownership.Box<Self._CoWFields>"

        let initializer = try generateInitializer(properties: properties, in: structDecl)

        let structAccessLevel = extractAccessLevel(from: structDecl.modifiers)
        let isIdenticalAccess = structAccessLevel.map { "\($0) " } ?? ""
        let isIdentical: DeclSyntax = """
            \(raw: isIdenticalAccess)func isIdentical(to other: Self) -> Swift::Bool {
                storage.identity == other.storage.identity
            }
            """

        return [fields, storageProperty] + initializer + [isIdentical]
    }
}

extension Macro: MemberAttributeMacro {
    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingAttributesFor member: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AttributeSyntax] {

        guard let structDecl = declaration.as(StructDeclSyntax.self),
            let varDecl = member.as(VariableDeclSyntax.self),
            varDecl.bindingSpecifier.tokenKind == .keyword(.var),
            isStoredInstance(varDecl)
        else {
            return []
        }

        do throws(MacroExpansionErrorMessage) {
            _ = try extractStoredProperties(from: structDecl)
        } catch {
            return []
        }

        return [
            AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("_CoWProperty")))
        ]
    }
}

private func isStoredInstance(_ varDecl: VariableDeclSyntax) -> Bool {
    !varDecl.modifiers.contains { ["static", "class"].contains($0.name.text) }
        && !varDecl.bindings.contains { $0.accessorBlock != nil }
}

private func extractStoredProperties(
    from structDecl: StructDeclSyntax
) throws(MacroExpansionErrorMessage) -> [Algebra.Shape.Syntax.Properties.Field] {
    let analysis = Algebra.Shape.Syntax.Properties(structDecl)
    guard analysis.diagnostics.isEmpty else {
        throw MacroExpansionErrorMessage("@CoW " + analysis.diagnostics.joined(separator: "; "))
    }
    guard !analysis.hasCustomInitializer else {
        throw MacroExpansionErrorMessage("@CoW owns initialization of its backing storage; custom initializers are not supported.")
    }
    let reserved: Set<String> = ["storage", "isIdentical"]
    guard analysis.fields.allSatisfy({ !reserved.contains($0.name) && !$0.name.hasPrefix("_cow") }) else {
        throw MacroExpansionErrorMessage("@CoW stored properties collide with its generated storage members.")
    }
    try refuseUnsupported(conformancesOf: structDecl)
    for field in analysis.fields {
        try refuseUnsupported(field)
    }
    return analysis.fields
}

private func refuseUnsupported(
    conformancesOf structDecl: StructDeclSyntax
) throws(MacroExpansionErrorMessage) {
    for inherited in structDecl.inheritanceClause?.inheritedTypes ?? [] {
        if inherited.type.is(SuppressedTypeSyntax.self) {
            throw MacroExpansionErrorMessage(
                "@CoW shares storage between copies, so it does not support `\(inherited.type.trimmedDescription)` structs."
            )
        }
    }
    let encodes = structDecl.memberBlock.members.contains {
        $0.decl.as(FunctionDeclSyntax.self)?.name.text == "encode"
    }
    let synthesizes =
        conforms(structDecl, to: "Codable") || conforms(structDecl, to: "Decodable")
        || (conforms(structDecl, to: "Encodable") && !encodes)
    guard !synthesizes else {
        throw MacroExpansionErrorMessage(
            "@CoW cannot synthesize Codable over its storage; write the conformance by hand in an extension."
        )
    }
}

private func conforms(_ structDecl: StructDeclSyntax, to name: String) -> Bool {
    Algebra.Shape.Syntax.Conformance.contains(name, in: structDecl)
}

private func refuseUnsupported(
    _ field: Algebra.Shape.Syntax.Properties.Field
) throws(MacroExpansionErrorMessage) {
    let name = field.name
    guard !field.type.tokens(viewMode: .sourceAccurate).contains(where: { $0.tokenKind == .keyword(.some) }) else {
        throw MacroExpansionErrorMessage("@CoW does not support the opaque type of stored property `\(name)`.")
    }
    guard field.isMutable else { return }
    guard field.declaration.bindings.count == 1 else {
        throw MacroExpansionErrorMessage("@CoW requires one `var` declaration for each stored property.")
    }
    for modifier in field.declaration.modifiers where ["weak", "unowned", "nonisolated"].contains(modifier.name.text) {
        throw MacroExpansionErrorMessage("@CoW does not support `\(modifier.name.text)` stored property `\(name)`.")
    }
    let supported: Set<String> = ["available", "usableFromInline", "preconcurrency", "exclusivity", "MainActor"]
    for element in field.declaration.attributes {
        guard let attribute = element.as(AttributeSyntax.self),
            supported.contains(attribute.attributeName.trimmedDescription)
        else {
            throw MacroExpansionErrorMessage(
                "@CoW does not support property wrappers, result builders or other attributes on stored property `\(name)`."
            )
        }
    }
    if let initial = field.initial, readsSourceLocation(initial) {
        throw MacroExpansionErrorMessage(
            "@CoW does not support a source location literal as the default of stored property `\(name)`."
        )
    }
}

private func readsSourceLocation(_ expression: ExprSyntax) -> Bool {
    let locations: Set<String> = ["file", "fileID", "filePath", "line", "column", "function", "dsohandle"]
    if let macro = expression.as(MacroExpansionExprSyntax.self), locations.contains(macro.macroName.text) {
        return true
    }
    return expression.children(viewMode: .sourceAccurate).contains { child in
        readsSourceLocation(in: child, locations: locations)
    }
}

private func readsSourceLocation(in node: Syntax, locations: Set<String>) -> Bool {
    if let macro = node.as(MacroExpansionExprSyntax.self), locations.contains(macro.macroName.text) {
        return true
    }
    return node.children(viewMode: .sourceAccurate).contains { readsSourceLocation(in: $0, locations: locations) }
}

private func extractAccessLevel(from modifiers: DeclModifierListSyntax) -> String? {
    for modifier in modifiers where modifier.detail == nil {
        switch modifier.name.tokenKind {
        case .keyword(.public): return "public"
        case .keyword(.private): return "fileprivate"
        case .keyword(.fileprivate): return "fileprivate"
        case .keyword(.internal): return "internal"
        case .keyword(.package): return "package"
        default: continue
        }
    }
    return nil
}

private final class SelfReplacement: SyntaxRewriter {
    let name: TokenSyntax

    init(name: TokenSyntax) {
        self.name = name.trimmed
        super.init()
    }

    override func visit(_ node: IdentifierTypeSyntax) -> TypeSyntax {
        guard node.name.text == "Self" else { return super.visit(node) }
        return TypeSyntax(node.with(\.name, name))
    }
}

private func generateFields(
    _ properties: [Algebra.Shape.Syntax.Properties.Field],
    in structDecl: StructDeclSyntax,
    isFrozen: Bool
) -> DeclSyntax {
    let replacement = SelfReplacement(name: structDecl.name)
    let declarations = properties.map { property in
        "var \(property.name): \(replacement.rewrite(property.type).trimmedDescription)"
    }.joined(separator: "\n    ")

    let isUnchecked =
        structDecl.inheritanceClause?.inheritedTypes.contains {
            $0.type.trimmedDescription.hasPrefix("@unchecked")
        } ?? false
    var conformances: [String] = []
    if !isUnchecked && (conforms(structDecl, to: "Sendable") || conforms(structDecl, to: "Error")) {
        conformances.append("Swift::Sendable")
    }
    let functions = Set(
        structDecl.memberBlock.members.compactMap { $0.decl.as(FunctionDeclSyntax.self)?.name.text }
    )
    let isHashable = conforms(structDecl, to: "Hashable")
    if isHashable && !functions.contains("hash") {
        conformances.append("Swift::Hashable")
    } else if !functions.contains("==")
        && (isHashable || conforms(structDecl, to: "Equatable") || conforms(structDecl, to: "Comparable"))
    {
        conformances.append("Swift::Equatable")
    }
    let inheritance = conformances.isEmpty ? "" : ": " + conformances.joined(separator: ", ")
    let access = isFrozen ? "@usableFromInline\n" : "private "

    return """
        \(raw: access)struct _CoWFields\(raw: inheritance) {
            \(raw: declarations)
        }
        """
}

private func isStandardLibrary(_ node: Syntax, generics: Set<String>) -> Bool {
    let known: Set<String> = [
        "Any", "AnyHashable", "AnyObject", "Array", "Bool", "Character", "ClosedRange", "Dictionary", "Double",
        "Duration", "Error", "Float", "Float16", "Int", "Int8", "Int16", "Int32", "Int64", "Never", "Optional",
        "Range", "Result", "Sendable", "Set", "StaticString", "String", "Substring", "Swift", "UInt", "UInt8",
        "UInt16", "UInt32", "UInt64", "Unicode", "Void",
    ]
    if let member = node.as(MemberTypeSyntax.self) {
        return isStandardLibrary(Syntax(member.baseType), generics: generics)
    }
    if let identifier = node.as(IdentifierTypeSyntax.self),
        !known.contains(identifier.name.text), !generics.contains(identifier.name.text)
    {
        return false
    }
    return node.children(viewMode: .sourceAccurate).allSatisfy { isStandardLibrary($0, generics: generics) }
}

private func initializerAccessLevel(
    of structDecl: StructDeclSyntax,
    parameters: [Algebra.Shape.Syntax.Properties.Field]
) -> String? {
    let level = extractAccessLevel(from: structDecl.modifiers)
    guard level == "public" || level == "package" else { return level }
    let generics = Set(structDecl.genericParameterClause?.parameters.map(\.name.text) ?? [])
    let exposable = parameters.allSatisfy { property in
        extractAccessLevel(from: property.declaration.modifiers) != nil
            || isStandardLibrary(Syntax(property.type), generics: generics)
    }
    return exposable ? level : nil
}

private func isLiteral(_ expression: ExprSyntax) -> Bool {
    if expression.is(IntegerLiteralExprSyntax.self) || expression.is(FloatLiteralExprSyntax.self)
        || expression.is(BooleanLiteralExprSyntax.self) || expression.is(NilLiteralExprSyntax.self)
    {
        return true
    }
    if let string = expression.as(StringLiteralExprSyntax.self) {
        return string.segments.allSatisfy { $0.is(StringSegmentSyntax.self) }
    }
    if let negation = expression.as(PrefixOperatorExprSyntax.self) {
        return negation.operator.text == "-" && isLiteral(negation.expression)
    }
    if let array = expression.as(ArrayExprSyntax.self) {
        return array.elements.isEmpty
    }
    if let dictionary = expression.as(DictionaryExprSyntax.self) {
        return dictionary.content.is(TokenSyntax.self)
    }
    return false
}

private func isFunctionType(_ type: TypeSyntax) -> Bool {
    if type.is(FunctionTypeSyntax.self) {
        return true
    }
    if let attributed = type.as(AttributedTypeSyntax.self) {
        return isFunctionType(attributed.baseType)
    }
    if let tuple = type.as(TupleTypeSyntax.self), tuple.elements.count == 1, let element = tuple.elements.first {
        return isFunctionType(element.type)
    }
    return false
}

private func isOptionalType(_ type: TypeSyntax) -> Bool {
    type.is(OptionalTypeSyntax.self) || type.is(ImplicitlyUnwrappedOptionalTypeSyntax.self)
}

private func argumentLabel(of name: String) -> String {
    let bare = String(name.dropFirst().dropLast())
    guard name.hasPrefix("`"), !["inout", "var", "let"].contains(bare),
        bare.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), bare.first?.isNumber == false
    else { return name }
    return bare
}

private func generateInitializer(
    properties: [Algebra.Shape.Syntax.Properties.Field],
    in structDecl: StructDeclSyntax
) throws(MacroExpansionErrorMessage) -> [DeclSyntax] {

    let initialized = properties.filter { $0.isMutable || $0.initial == nil }
    let level = initializerAccessLevel(of: structDecl, parameters: initialized)
    let accessModifier = level.map { "\($0) " } ?? ""
    let isExposed = level == "public" || level == "package"

    var helpers: [DeclSyntax] = []
    var fields: [Algebra.Shape.Syntax.Record.Field] = []
    var bindings: [String: String] = [:]
    for (index, property) in initialized.enumerated() {
        let type = property.type.trimmedDescription
        var initial = property.initial?.trimmedDescription ?? (isOptionalType(property.type) ? "nil" : nil)
        if isExposed, let expression = property.initial, !isLiteral(expression) {
            let helper = "_cowDefault\(index)"
            helpers.append(
                """
                @usableFromInline
                static var \(raw: helper): \(raw: type) {
                    \(raw: expression.trimmedDescription)
                }
                """
            )
            initial = "Self.\(helper)"
        }
        let binding = property.name.hasPrefix("`") ? "_cowValue\(index)" : property.name
        bindings[property.name] = binding
        fields.append(
            .init(
                property.name,
                type: type,
                label: argumentLabel(of: property.name),
                binding: binding,
                argument: isFunctionType(property.type) ? "@escaping \(type)" : type,
                initial: initial
            )
        )
    }

    let parameters: String
    do {
        parameters = try Algebra.Shape.Syntax.Record(fields).parameters
    } catch {
        throw MacroExpansionErrorMessage(String(describing: error))
    }

    let construction = properties.filter(\.isMutable).map { property in
        "\(argumentLabel(of: property.name)): \(bindings[property.name] ?? property.name)"
    }.joined(separator: ", ")
    let constants = initialized.filter { !$0.isMutable }.map { property in
        "self.\(property.name) = \(bindings[property.name] ?? property.name)"
    }.joined(separator: "\n")

    let initializer: DeclSyntax = """
        \(raw: accessModifier)init(\(raw: parameters)) {
            self.storage = Ownership::Ownership.Box(Self._CoWFields(\(raw: construction)))
            \(raw: constants)
        }
        """
    return helpers + [initializer]
}
