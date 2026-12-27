import Copy_on_Write
import Copy_on_Write_Macro
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import Testing

@CoW
private struct Account {
    static let kind = "account"
    let id: Int
    var balance: Int
    var owner: String
    var summary: String { "\(owner): \(balance)" }
}

@CoW
private struct Cell {
    var value: Int
}

@CoW
private struct Row {
    var cell: Cell
    var label: String
}

@Suite
enum `Storage Tests` {
    static func storage(of value: Any) -> ObjectIdentifier? {
        Mirror(reflecting: value).children.first { $0.label == "storage" }
            .flatMap { Mirror(reflecting: $0.value).children.first }
            .map { ObjectIdentifier($0.value as AnyObject) }
    }

    static func expansion(_ source: String) throws -> String {
        let declaration = try #require(Parser.parse(source: source).statements.first?.item.as(StructDeclSyntax.self))
        return try Macro.expansion(
            of: AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("CoW"))),
            providingMembersOf: declaration,
            conformingTo: [],
            in: BasicMacroExpansionContext()
        )
        .map(\.description)
        .joined(separator: "\n")
    }

    static func accessors(_ source: String) throws -> [String] {
        let declaration = try #require(Parser.parse(source: source).statements.first?.item.as(VariableDeclSyntax.self))
        return try Macro.Property.expansion(
            of: AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("_CoWProperty"))),
            providingAccessorsOf: declaration,
            in: BasicMacroExpansionContext()
        )
        .map(\.trimmedDescription)
    }

    static func attributes(_ source: String) throws -> Int {
        let declaration = try #require(Parser.parse(source: source).statements.first?.item.as(StructDeclSyntax.self))
        let member = try #require(declaration.memberBlock.members.first)
        return try Macro.expansion(
            of: AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("CoW"))),
            attachedTo: declaration,
            providingAttributesFor: member.decl,
            in: BasicMacroExpansionContext()
        )
        .count
    }
}

extension `Storage Tests` {
    @Suite
    struct `Copy on write storage` {
        @Test
        func `only stored var properties move into the shared storage`() {
            let account = Account(id: 7, balance: 10, owner: "Ada")
            let stored = Mirror(reflecting: account).children.compactMap(\.label)
            #expect(stored == ["id", "storage"])
            #expect(account.summary == "Ada: 10")
            #expect(Account.kind == "account")
        }

        @Test
        func `mutating a value whose storage nothing else shares copies nothing`() {
            var account = Account(id: 1, balance: 10, owner: "Ada")
            let before = `Storage Tests`.storage(of: account)
            account.balance += 5
            #expect(`Storage Tests`.storage(of: account) == before)
            #expect(account.balance == 15)
        }

        @Test
        func `the first mutation of a shared copy copies every var into storage for that copy only`() {
            let original = Account(id: 1, balance: 10, owner: "Ada")
            var copy = original
            #expect(`Storage Tests`.storage(of: copy) == `Storage Tests`.storage(of: original))
            copy.balance = 20
            #expect(`Storage Tests`.storage(of: copy) != `Storage Tests`.storage(of: original))
            #expect(copy.owner == "Ada")
            #expect(original.balance == 10)
            let unshared = `Storage Tests`.storage(of: copy)
            copy.owner = "Grace"
            #expect(`Storage Tests`.storage(of: copy) == unshared)
        }

        @Test
        func `a nested mutation in place goes straight through to the inner storage`() {
            var row = Row(cell: Cell(value: 1), label: "a")
            let before = `Storage Tests`.storage(of: row.cell)
            row.cell.value = 2
            #expect(`Storage Tests`.storage(of: row.cell) == before)
            #expect(row.cell.value == 2)
        }

        @Test
        func `values built apart with the same fields are not identical`() {
            let first = Cell(value: 1)
            let second = Cell(value: 1)
            #expect(!first.isIdentical(to: second))
        }

        @Test
        func `a copy stops being identical when either side is mutated`() {
            let source = Cell(value: 1)
            var copy = source
            #expect(copy.isIdentical(to: source))
            copy.value = 2
            #expect(!copy.isIdentical(to: source))
        }

        @Test(
            arguments: [
                ("public struct S { var a: Int }", "public init("),
                ("package struct S { var a: Int }", "package init("),
                ("private struct S { var a: Int }", "fileprivate init("),
                ("fileprivate struct S { var a: Int }", "fileprivate init("),
            ]
        )
        func `the initializer has the access level of the struct`(source: String, expected: String) throws {
            #expect(try `Storage Tests`.expansion(source).contains(expected))
        }

        @Test
        func `the initializer takes every var and every let without a default`() throws {
            let expansion = try `Storage Tests`.expansion(
                "struct S { let id: Int\n let kind: Int = 1\n var count: Int\n var step: Int = 2\n var note: String? }"
            )
            #expect(expansion.contains("init(id: Int, count: Int, step: Int = 2, note: String? = nil)"), "\(expansion)")
        }

        @Test(
            arguments: [
                "struct S { let a: Int }",
                "struct S { static var a = 0 }",
                "struct S { var a: Int\n init() { a = 0 } }",
                "struct S { var storage: Int }",
                "struct S { var _cowDefault0: Int }",
                "struct S { var a: Int, b: Int }",
                "struct S { weak var a: C? }",
                "struct S { unowned var a: C }",
                "@MainActor struct S { nonisolated var a: Int = 0 }",
                "struct S: ~Copyable { var a: Int }",
                "struct S { @W var a: Int }",
                "struct S { @B var a: Int }",
                "struct S { var a: some Equatable = 1 }",
                "struct S { var a: Int = #line }",
                "struct S { var a: String = \"at \\(#file)\" }",
                "struct S: Codable { var a: Int }",
                "struct S: Decodable { var a: Int }",
                "struct S: Swift.Encodable { var a: Int }",
                "struct S { var isIdentical: Int }",
                "enum S { case a }",
            ]
        )
        func `a struct without a stored var, with its own initializer or a reserved name is rejected`(source: String) {
            let declaration = Parser.parse(source: source).statements.first?.item.asProtocol((any DeclGroupSyntax).self)
            #expect(declaration != nil)
            guard let declaration else { return }
            #expect(throws: (any Swift.Error).self) {
                try Macro.expansion(
                    of: AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("CoW"))),
                    providingMembersOf: declaration,
                    conformingTo: [],
                    in: BasicMacroExpansionContext()
                )
            }
        }

        @Test
        func `a Sendable struct requires its stored fields to be Sendable`() throws {
            let sendable = try `Storage Tests`.expansion("struct S: Sendable { let id: Int\n var a: Int\n var b: [String] }")
            #expect(sendable.contains("struct _CoWFields: Swift::Sendable"), "\(sendable)")
            let unchecked = try `Storage Tests`.expansion("struct S: @unchecked Sendable { var a: C }")
            #expect(!unchecked.contains("Sendable"), "\(unchecked)")
            let plain = try `Storage Tests`.expansion("struct S { var a: Int }")
            #expect(!plain.contains("Sendable"))
        }

        @Test(
            arguments: [
                ("struct S: @unchecked Sendable { var a: C }", "struct _CoWFields {"),
                ("struct S: @preconcurrency @unchecked Sendable { var a: C }", "struct _CoWFields {"),
                ("struct S: @preconcurrency Sendable { var a: C }", "struct _CoWFields: Swift::Sendable {"),
            ]
        )
        func `an unchecked conformance asks nothing of the stored fields, in any order of attributes`(
            source: String,
            expected: String
        ) throws {
            #expect(try `Storage Tests`.expansion(source).contains(expected))
        }

        @Test
        func `the members and accessors are generated in full`() throws {
            #expect(
                try `Storage Tests`.expansion("public struct S: Hashable { public let id: Int\n public var a: Int = f() }") == """
                    private struct _CoWFields: Swift::Hashable {
                        var a: Int
                    }
                    private var storage: Ownership::Ownership.Box<Self._CoWFields>
                    @usableFromInline
                    static var _cowDefault1: Int {
                        f()
                    }
                    public init(id: Int, a: Int = Self._cowDefault1) {
                        self.storage = Ownership::Ownership.Box(Self._CoWFields(a: a))
                        self.id = id
                    }
                    public func isIdentical(to other: Self) -> Swift::Bool {
                        storage.identity == other.storage.identity
                    }
                    """
            )
            #expect(
                try `Storage Tests`.accessors("var a: Int") == [
                    "_read {\n    yield storage.value.a\n}", "_modify {\n    yield &storage.value.a\n}",
                ]
            )
            #expect(try `Storage Tests`.accessors("let a: Int") == ["_read {\n    yield storage.value.a\n}"])
            #expect(try `Storage Tests`.accessors("var (a, b): (Int, Int)").isEmpty)
        }

        @Test(
            arguments: [
                ("enum S { case a }", "@CoW can only be applied to structs. Classes, enums, and actors are not supported."),
                ("struct S { static var a = 0 }", "@CoW requires at least one stored property. Add a 'var' property to your struct."),
                (
                    "struct S { let a: Int }",
                    "@CoW requires at least one 'var' property. Change 'let' to 'var' or use 'private(set) var' for read-only properties."
                ),
                ("struct S { lazy var a: Int = 1 }", "@CoW does not support lazy stored property `a`"),
                (
                    "struct S { var a: Int\n init() { a = 0 } }",
                    "@CoW owns initialization of its backing storage; custom initializers are not supported."
                ),
                ("struct S { var storage: Int }", "@CoW stored properties collide with its generated storage members."),
                (
                    "struct S: ~Copyable { var a: Int }",
                    "@CoW shares storage between copies, so it does not support `~Copyable` structs."
                ),
                (
                    "struct S: Codable { var a: Int }",
                    "@CoW cannot synthesize Codable over its storage; write the conformance by hand in an extension."
                ),
                ("struct S { var a: some Equatable = 1 }", "@CoW does not support the opaque type of stored property `a`."),
                ("struct S { var a: Int, b: Int }", "@CoW requires one `var` declaration for each stored property."),
                ("struct S { weak var a: C? }", "@CoW does not support `weak` stored property `a`."),
                (
                    "struct S { @W var a: Int }",
                    "@CoW does not support property wrappers, result builders or other attributes on stored property `a`."
                ),
                (
                    "struct S { var a: Int = #line }",
                    "@CoW does not support a source location literal as the default of stored property `a`."
                ),
            ]
        )
        func `a rejected struct is told why`(source: String, message: String) throws {
            let declaration = try #require(
                Parser.parse(source: source).statements.first?.item.asProtocol((any DeclGroupSyntax).self)
            )
            let error = #expect(throws: (any Swift.Error).self) {
                try Macro.expansion(
                    of: AttributeSyntax(attributeName: IdentifierTypeSyntax(name: .identifier("CoW"))),
                    providingMembersOf: declaration,
                    conformingTo: [],
                    in: BasicMacroExpansionContext()
                )
            }
            #expect(error.map { String(describing: $0) } == message)
        }

        @Test
        func `a type written as Optional gets no nil default, as it may be the user's own type`() throws {
            let expansion = try `Storage Tests`.expansion("struct S { var x: Optional<Int> }")
            #expect(expansion.contains("init(x: Optional<Int>)"), "\(expansion)")
        }

        @Test
        func `an accessor is attached only where the struct is accepted`() throws {
            #expect(try `Storage Tests`.attributes("struct S { var a: Int }") == 1)
            #expect(try `Storage Tests`.attributes("struct S { weak var a: C? }") == 0)
            #expect(try `Storage Tests`.attributes("struct S { var a: Int { _read { yield 1 } }\n var b: Int }") == 0)
        }
    }
}
