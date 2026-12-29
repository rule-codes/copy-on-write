# copy-on-write

Use this package when a struct is copied far more often than it is changed, and you want copies to share one heap allocation instead of duplicating every field.

Class: atom.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €2,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/copy-on-write", branch: "main")`
- `.product(name: "Copy on Write", package: "copy-on-write")`

Module `Tagged` here has the same name as the one of pointfreeco/swift-tagged; to use both, write:

`.product(name: "Tagged", package: "swift-tagged", moduleAliases: ["Tagged": "PointFreeTagged"])`

## Products

- `Copy on Write` (library)

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### Copy_on_Write

- `CoW()` (macro)
- `Copy on Write()` (macro)

### Copy_on_Write_Macro

- `Macro` (struct)
- `Macro.Property` (struct)
