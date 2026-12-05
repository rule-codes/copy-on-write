extension Macro {

    enum Error: Swift::Error, CustomStringConvertible {
        case onlyApplicableToStruct
        case noStoredProperties
        case noVarProperties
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

        }
    }
}
