extension `Object Code`.Allocation.Table {
    @frozen public enum Fragment {}
}

extension `Object Code`.Allocation.Table.Fragment {
    public static let allocating: [String] = [
        "8allocate", "_allocateUninitialized", "_allocateBufferUninitialized", "15reserveCapacity", "6appendyy",
        "6append10contentsOf", "06appendC0", "4growyySiF", "6resize8original", "4copy8original",
        "21_makeMutableAndUnique", "7cString", "11utf8CString", "18_fromUTF8Repairing", "18_uncheckedFromUTF8",
        "14_fromSubstring", "15minimumCapacity", "ToContiguousArray", "17dictionaryLiteral", "_copyToNewBuffer",
        "_createNewBuffer", "_consumeAndCreateNew", "6sorted", "6joined", "7flatMap", "9repeating5countS2S",
        "10reflecting", "9_typeName", "10validating2as", "5radix9uppercase", "SaySayxGqd__c",
        "ContiguousArrayVyAByxGqd__c", "ArraySliceVyAByxGqd__c", "ShyShyxGqd__nc",
        "SSySSxcs25LosslessStringConvertible", "5print_9separator", "15_print_unlocked",
    ]

    public static let unknown: [String] = [
        "KeyedEncodingContainer", "KeyedDecodingContainer", "UnkeyedEncodingContainer", "UnkeyedDecodingContainer",
        "SingleValueEncodingContainer", "SingleValueDecodingContainer", "13DecodingError", "13EncodingError",
    ]
}
