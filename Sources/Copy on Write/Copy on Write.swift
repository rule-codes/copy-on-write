@attached(
    member,
    names: named(Storage),
    named(storage),
    named(unshare),
    named(init),
    named(isIdentical)
)
@attached(memberAttribute)
public macro `Copy on Write`() = #externalMacro(module: "Copy_on_Write_Macro", type: "Macro")

@attached(
    member,
    names: named(Storage),
    named(storage),
    named(unshare),
    named(init),
    named(isIdentical)
)
@attached(memberAttribute)
public macro CoW() = #externalMacro(module: "Copy_on_Write_Macro", type: "Macro")

@attached(accessor, names: named(_read), named(_modify))
public macro _CoWProperty() =
    #externalMacro(module: "Copy_on_Write_Macro", type: "Macro.Property")
