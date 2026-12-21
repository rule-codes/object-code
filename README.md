# object-code

Functions, calls and source lines of compiled object files, and which functions can reach a heap allocation.

Class: composition.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/object-code", branch: "main")`
- `.product(name: "Object Code", package: "object-code")`

## Products

- `Object Code` (library)

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### Object_Code

- `Object Code` (enum)
- `Object Code.Allocation` (enum)
- `Object Code.Allocation.Callee` (enum)
- `Object Code.Allocation.Table` (enum)
- `Object Code.Allocation.Table.Fragment` (enum)
- `Object Code.Allocation.Verdict` (enum)
- `Object Code.Call` (struct)
- `Object Code.Call.Target` (enum)
- `Object Code.Error` (enum)
- `Object Code.Function` (struct)
- `Object Code.Graph` (struct)
- `Object Code.Hidden` (enum)
- `Object Code.Hidden.Callee` (enum)
- `Object Code.Hidden.Source` (enum)
- `Object Code.Hidden.Verdict` (enum)
- `Object Code.Hop` (enum)
- `Object Code.Hop.Callee` (enum)
- `Object Code.Hop.Verdict` (enum)
- `Object Code.Line` (struct)
- `Object Code.Reference` (struct)
