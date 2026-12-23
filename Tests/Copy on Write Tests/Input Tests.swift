public import Copy_on_Write
import Testing

@CoW
@frozen public struct Frozen {
    public var x: Int = 1
}

@CoW
private struct Boxed<Value: Sendable>: Sendable {
    var value: Value
}

@CoW
private struct Storage {
    var x: Int
}

private enum Outside {
    static let value = 3
}

@CoW
public struct Defaulted {
    public var x: Int = Outside.value
    public var y: Int = Defaulted.hidden
    public var z: Int = Self.hidden
    private static let hidden = 4
}

@CoW
private struct Plain: Equatable {
    var x: Int
    var names: [String] = []
}

@CoW
private struct Keyed: Hashable {
    let id: Int
    var x: Int
}

@CoW
private struct Shared {
    var x: Int = 0
    static let shared = Shared()
}

@CoW
private struct Retroactive {
    var x: Int
}

extension Retroactive: Sendable {}

@CoW
private struct Failure: Swift.Error {
    var code: Int
}

@CoW
private struct Handler {
    var run: () -> Void
    var transform: @Sendable (Int) -> Int
}

struct Hidden {}

@CoW
public struct Exposed {
    var hidden: Hidden
}

@CoW
private struct UsesStorageName {
    var x: Storage
}

@CoW
private struct NestsStorageName {
    enum Storage { case none }
    var x: Storage
}

private final class Reference {}

private struct Unsendable {
    let reference = Reference()
}

@CoW
private struct Unchecked: @unchecked Sendable {
    var held: Unsendable
}

@CoW
private struct Coroutine {
    var n: Int
    var doubled: Int {
        _read { yield n * 2 }
    }
}

@CoW
private struct SelfMember {
    struct Nested { var n = 0 }
    var nested: Self.Nested?
    var count: Int = Self.initialCount
    static let initialCount = 9
}

@CoW
private struct ImplicitlyUnwrapped: Sendable {
    var x: Int!
}

@CoW
private struct Keyword {
    var `default`: Int = 2
    var `self`: Int = 3
}

@CoW
private struct OwnNames {
    var unshare: Int = 1
    var Storage: Int = 2
    var requireSendable: Int = 3
    func _cow() {}
}

@CoW
private struct DeclaresUnshare {
    var x: Int
    func unshare() {}
}

@CoW
private struct RequiresSendableName: Sendable {
    var requireSendable: Int
    var y: Int
}

@CoW
private struct Recursive: Sendable {
    var previous: Recursive?
    var x: Int
}

@MainActor
@CoW
private struct Isolated {
    var x: Int = 0
}

@Suite
struct `Input Tests` {
    @Test
    func `a frozen public struct compiles and copies on write`() {
        let first = Frozen()
        var second = first
        second.x = 2
        #expect(first.x == 1)
        #expect(second.x == 2)
    }

    @Test
    func `a generic parameter named Value keeps its meaning`() {
        #expect(Boxed(value: "a").value == "a")
    }

    @Test
    func `a struct named Storage compares with its own kind`() {
        let first = Storage(x: 1)
        #expect(first.isIdentical(to: first))
    }

    @Test
    func `a public initializer takes defaults that name hidden declarations`() {
        let value = Defaulted()
        #expect(value.x == 3)
        #expect(value.y == 4)
        #expect(value.z == 4)
    }

    @Test
    func `declared Equatable and Hashable compare the stored values`() {
        #expect(Plain(x: 1) == Plain(x: 1))
        #expect(Plain(x: 1) != Plain(x: 2))
        #expect(Set([Keyed(id: 1, x: 1), Keyed(id: 1, x: 1), Keyed(id: 2, x: 1)]).count == 2)
    }

    @Test
    func `a static value of the struct and an outside Sendable conformance are accepted`() {
        #expect(Shared.shared.x == 0)
        let sendable: any Sendable = Retroactive(x: 1)
        #expect(sendable is Retroactive)
        #expect(Failure(code: 1).code == 1)
    }

    @Test
    func `a function property is stored`() {
        var calls = 0
        let handler = Handler(run: { calls += 1 }, transform: { $0 + 1 })
        handler.run()
        #expect(calls == 1)
        #expect(handler.transform(1) == 2)
    }

    @Test
    func `a public struct with a hidden property type keeps an internal initializer`() {
        _ = Exposed(hidden: Hidden())
    }

    @Test
    func `user types named Storage do not collide`() {
        #expect(UsesStorageName(x: Storage(x: 5)).x.x == 5)
        #expect(NestsStorageName(x: .none).x == .none)
    }

    @Test
    func `an unchecked Sendable struct holds a reference`() {
        let held = Unsendable()
        #expect(Unchecked(held: held).held.reference === held.reference)
    }

    @Test
    func `a property with a read coroutine stays computed`() {
        #expect(Coroutine(n: 4).doubled == 8)
    }

    @Test
    func `Self names the struct in a property type and default`() {
        var value = SelfMember()
        #expect(value.count == 9)
        value.nested = .init()
        #expect(value.nested?.n == 0)
    }

    @Test
    func `an implicitly unwrapped property in a Sendable struct is stored`() {
        var value = ImplicitlyUnwrapped()
        #expect(value.x == nil)
        value.x = 1
        #expect(value.x == 1)
    }

    @Test
    func `keyword property names are stored`() {
        var value = Keyword(default: 5)
        value.`self` += 1
        #expect(value.`default` == 5)
        #expect(value.`self` == 4)
    }

    @Test
    func `names the macro no longer generates are free`() {
        #expect(OwnNames().unshare == 1)
        #expect(OwnNames().Storage == 2)
        DeclaresUnshare(x: 1).unshare()
        #expect(RequiresSendableName(requireSendable: 1, y: 2).y == 2)
    }

    @Test
    func `a recursive optional of the struct copies`() {
        let first = Recursive(x: 1)
        let second = Recursive(previous: first, x: 2)
        #expect(second.previous?.x == 1)
    }

    @Test @MainActor
    func `a main actor struct stores and copies`() {
        var value = Isolated()
        value.x = 1
        #expect(value.x == 1)
    }
}
