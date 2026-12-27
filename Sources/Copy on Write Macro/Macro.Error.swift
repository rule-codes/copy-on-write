extension Macro {

    enum Error: Swift::Error, CustomStringConvertible {
        case onlyApplicableToStruct
        case noStoredProperties
        case noVarProperties
        case customInitializer
        case reservedName
        case suppressedConformance(String)
        case synthesizedCodable
        case opaqueType(property: String)
        case sharedDeclaration
        case modifier(String, property: String)
        case attribute(property: String)
        case sourceLocation(property: String)
        case unsupported(String)
    }
}

extension Macro.Error {
    var description: String {
        switch self {
        case .onlyApplicableToStruct:
            return
                "@CoW can only be applied to structs. Classes, enums, and actors are not supported."

        case .noStoredProperties:
            return
                "@CoW requires at least one stored property. Add a 'var' property to your struct."

        case .noVarProperties:
            return
                "@CoW requires at least one 'var' property. Change 'let' to 'var' or use 'private(set) var' for read-only properties."

        case .customInitializer:
            return "@CoW owns initialization of its backing storage; custom initializers are not supported."

        case .reservedName:
            return "@CoW stored properties collide with its generated storage members."

        case .suppressedConformance(let conformance):
            return "@CoW shares storage between copies, so it does not support `\(conformance)` structs."

        case .synthesizedCodable:
            return "@CoW cannot synthesize Codable over its storage; write the conformance by hand in an extension."

        case .opaqueType(let property):
            return "@CoW does not support the opaque type of stored property `\(property)`."

        case .sharedDeclaration:
            return "@CoW requires one `var` declaration for each stored property."

        case .modifier(let modifier, let property):
            return "@CoW does not support `\(modifier)` stored property `\(property)`."

        case .attribute(let property):
            return
                "@CoW does not support property wrappers, result builders or other attributes on stored property `\(property)`."

        case .sourceLocation(let property):
            return "@CoW does not support a source location literal as the default of stored property `\(property)`."

        case .unsupported(let reason):
            return "@CoW \(reason)"

        }
    }
}
